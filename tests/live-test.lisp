(in-package #:ui-flutter/tests)

;;; The desktop shell of this machine on live runs, over real sockets of the loopback address:
;;; the built one, started with launch-shell, and the ones app/integration_test/ builds, whose
;;; gestures the Dart side makes. A window opens, so these tests run only where
;;; UI_FLUTTER_LIVE is set; the workflow desktop.yml sets it.

(defparameter *live-timeout* 1200
  "Seconds an integration test of the shell gets, its build included.")

(defmacro with-live-shell (() &body body)
  "BODY where a window may open; elsewhere the test is skipped, and says why. Where it was asked
for, a toolchain or a built shell that is missing is a failure and no reason to skip."
  `(cond ((not (uiop:getenvp "UI_FLUTTER_LIVE"))
          (skip "the shell opens a window: set UI_FLUTTER_LIVE=1 to run it"))
         ((not (ufl:find-flutter))
          (fail "UI_FLUTTER_LIVE is set, and there is no flutter"))
         ((not (let ((ufl:*shell-executable* nil)) (ufl:find-shell)))
          (fail (format nil "UI_FLUTTER_LIVE is set, and no shell is built at ~A"
                        (ufl:built-shell-pathname))))
         (t ,@body)))

(defun this-device ()
  "What flutter calls the desktop of this machine."
  (cond ((uiop:os-windows-p) "windows")
        ((uiop:os-macosx-p) "macos")
        (t "linux")))

(defun attached-p (run endpoint)
  "True once RUN has a view and its connection to ENDPOINT is attached."
  (and (ui:ui-views run)
       (some (lambda (connection) (eq :attached (wire:wire-connection-state connection)))
             (wire:wire-endpoint-connections endpoint))))

(defun file-tail (pathname)
  (tail (uiop:read-file-string pathname :external-format :utf-8) 60))

(defun play-on-device (file defines runs &key (on-line #'identity))
  "Run integration_test/FILE of the shell on this machine's desktop with the --dart-defines
DEFINES, conses of a name and a value, and step RUNS meanwhile. ON-LINE is called with every
line of its output, in this thread. Returns the exit code, NIL when it did not end in time,
and the output."
  (uiop:with-temporary-file (:pathname errors :prefix "ui-flutter-live" :type "txt")
    (let* ((process (process:launch
                     (list* (uiop:native-namestring (ufl:find-flutter))
                            "test" (format nil "integration_test/~A" file)
                            "-d" (this-device) "--reporter" "expanded"
                            (loop for (name . value) in defines
                                  collect (format nil "--dart-define=~A=~A" name value)))
                     :directory (repo-file "app/")
                     :output :stream :error-output errors
                     :external-format :utf-8 :process-group t))
           (output (process:stdout process))
           (lock (bt:make-lock "ui-flutter live"))
           (fresh '())
           (seen '())
           (deadline (+ (get-universal-time) *live-timeout*))
           (reader (bt:make-thread
                    (lambda ()
                      (loop for line = (ignore-errors (read-line output nil))
                            while line
                            do (bt:with-lock-held (lock)
                                 (push (string-right-trim '(#\Return) line) fresh))))
                    :name "ui-flutter live reader")))
      (flet ((take-lines ()
               (dolist (line (reverse (bt:with-lock-held (lock) (shiftf fresh '()))))
                 (push line seen)
                 (funcall on-line line))))
        (unwind-protect
             (loop while (and (process:alive-p process) (< (get-universal-time) deadline))
                   do (mapc #'headless:ui-step runs)
                      (take-lines)
                      (sleep 0.01))
          (when (process:alive-p process)
            (process:kill process :force t :tree t)))
        (let ((code (and (< (get-universal-time) deadline)
                         (process:wait process :timeout 30))))
          ;; A process left over could hold the pipe: what was read so far is worth more.
          (loop repeat 100 while (bt:thread-alive-p reader) do (sleep 0.1))
          (take-lines)
          (values code (format nil "~{~A~%~}~A" (reverse seen) (file-tail errors))))))))

(defun live-ok (description code output)
  "The Dart side ended with CODE 0; its OUTPUT is printed, for the log of the job."
  (format t "~&~A~%" output)
  (ok (eql 0 code) (format nil "~A~@[: exit code ~A~]" description (and (not (eql 0 code)) code))))

(deftest the-built-shell-on-a-live-run
  ;; What a user does: flutter build, launch-shell, stop-shell.
  (with-live-shell ()
    (let ((ufl:*shell-executable* nil)
          (hellos '())
          (token "a-token-for-the-live-test"))
      (with-gallery-run (run endpoint :counter
                             :authenticate (lambda (hello)
                                             (push (copy-list hello) hellos)
                                             (and (equal token (getf hello :token)) "Ada")))
        (wws:with-wire-listener (listener endpoint)
          (let ((shell (ufl:launch-shell (wws:wire-listener-url listener)
                                         :principal "Ada" :token (constantly token))))
            (unwind-protect
                 (progn
                   (ok (equal (uiop:native-namestring (ufl:built-shell-pathname))
                              (first (ufl:shell-command shell)))
                       "launch-shell starts the shell built in app/")
                   (ok (run-until run (lambda () (attached-p run endpoint)) :timeout 90)
                       "it dials and its view attaches")
                   (ok (equal "Ada" (getf (first hellos) :principal))
                       "it had its options")
                   (ok (equal token (getf (first hellos) :token))
                       "and the token, from its standard input")
                   (ok (ufl:shell-alive-p shell)))
              (stopped shell))
            (ok (not (ufl:shell-alive-p shell)) "stop-shell ends it")
            (ok (run-until run (lambda () (not (attached-p run endpoint))) :timeout 30)
                "and the run has no attached view any more")))))))

(deftest gestures-of-the-shell-reach-live-runs
  ;; live_run_test.dart: clicks, a form, a typed code, and a link that waits for Connect. A
  ;; code is good for two minutes and the build takes longer: the clocks of these stores stand
  ;; still.
  (with-live-shell ()
    (with-toolchain (dart flutter)
      (let* ((now (get-universal-time))
             (typed (wire:make-credential-store :clock (constantly now)))
             (link (wire:make-credential-store :clock (constantly now))))
        (with-gallery-run (counter counter-end :counter)
          (with-gallery-run (form form-end :form)
            (with-gallery-run (typed-run typed-end :counter :credentials typed)
              (with-gallery-run (link-run link-end :counter :credentials link)
                (wws:with-wire-listener (l1 counter-end)
                  (wws:with-wire-listener (l2 form-end)
                    (wws:with-wire-listener (l3 typed-end)
                      (wws:with-wire-listener (l4 link-end)
                        (multiple-value-bind (code output)
                            (play-on-device
                             "live_run_test.dart"
                             (list (cons "UI_WIRE_URL" (wws:wire-listener-url l1))
                                   (cons "UI_WIRE_FORM_URL" (wws:wire-listener-url l2))
                                   (cons "UI_WIRE_PAIR_URL" (wws:wire-listener-url l3))
                                   (cons "UI_WIRE_PAIR_CODE"
                                         (values (wire:issue-pairing-code typed "typed")))
                                   (cons "UI_WIRE_LINK_URL" (wws:wire-listener-url l4))
                                   (cons "UI_WIRE_LINK_CODE"
                                         (values (wire:issue-pairing-code link "link"))))
                             (list counter form typed-run link-run))
                          (live-ok "flutter test integration_test/live_run_test.dart"
                                   code output)
                          (ok (search "All tests passed" output))
                          (ok (not (search " ~" output)) "and none was skipped"))))))
                (ok (eql 1 (ui:ui-model counter)) "+, + and - reached the counter")
                (let ((saved (getf (ui:ui-model form) :saved)))
                  (ok (equal "Grace" (getf saved :name)) "the form was saved")
                  (ok (equal "green" (getf saved :color))))
                (loop for (name store run) in (list (list "typed" typed typed-run)
                                                    (list "link" link link-run))
                      do (testing name
                           (ok (equal (list name)
                                      (mapcar #'wire:credential-name
                                              (wire:list-credentials store)))
                               "the code gave one credential")
                           (ok (not (wire:pairing-code-live-p store)) "and is spent")
                           (ok (eql 1 (ui:ui-model run))
                               "a click of the paired view reached the run")))))))))))

(defun film-mark (film name)
  "Tell whoever films the screen: the file NAME appears in the directory UI_FLUTTER_FILM, with
the time in seconds of the Unix epoch. One FILM is made in a run, \"demo\" unless
UI_FLUTTER_FILM_OF names another."
  (let ((directory (uiop:getenvp "UI_FLUTTER_FILM")))
    (when (and directory (equal film (or (uiop:getenvp "UI_FLUTTER_FILM_OF") "demo")))
      (with-open-file (stream (merge-pathnames name (uiop:ensure-directory-pathname directory))
                              :direction :output :if-exists :supersede)
        (format stream "~D~%" (- (get-universal-time)
                                 (encode-universal-time 0 0 0 1 1 1970 0)))))))

(deftest pictures-and-drags-in-the-shell
  ;; pictures_and_drag_test.dart: a declared picture, a drag with a mouse, one with the keys.
  (with-live-shell ()
    (with-toolchain (dart flutter)
      (let ((picture (raw-octets (repo-file "app/web/icons/Icon-192.png")))
            (requests '()))
        (with-gallery-run (other other-end :counter)
          (wws:with-wire-listener (pictures other-end
                                            :app (picture-app picture
                                                              (lambda (headers)
                                                                (push headers requests))))
            (with-gallery-run (vocabulary vocabulary-end :vocabulary
                                          :assets (list (cons "logo.png"
                                                              (format nil "http://127.0.0.1:~D/logo.png"
                                                                      (wws:wire-listener-port pictures)))))
              (with-gallery-run (selection selection-end :selection)
                (wws:with-wire-listener (l1 vocabulary-end)
                  (wws:with-wire-listener (l2 selection-end)
                    (multiple-value-bind (code output)
                        (play-on-device
                         "pictures_and_drag_test.dart"
                         (list (cons "UI_WIRE_PICTURES_URL" (wws:wire-listener-url l1))
                               (cons "UI_WIRE_DRAG_URL" (wws:wire-listener-url l2)))
                         (list other vocabulary selection)
                         :on-line
                         (lambda (line)
                           (cond ((search "DEMO: ready" line) (film-mark "drag" "go"))
                                 ((search "DEMO: done" line) (film-mark "drag" "done")))))
                      (live-ok "flutter test integration_test/pictures_and_drag_test.dart"
                               code output)
                      (ok (search "All tests passed" output))
                      (ok (not (search " ~" output)) "and none was skipped"))))
                (ok (eql 1 (length requests)) "the picture was asked for once")
                (ok (equal '("a" "archive") (getf (ui:ui-model selection) :filed))
                    "the last drop, that of the keyboard, reached the run")))))))))

(deftest the-shell-returns-to-a-run-in-the-place-of-another
  ;; demo_recording_test.dart, slow enough to follow: the counter, then its listener stops and
  ;; another run, the form, takes its port. The shell comes back by itself. The film of the
  ;; demo is made of this.
  ;; Both listeners start after the process that dials them: on Windows a child inherits the
  ;; sockets that are open, and the port would stay taken as long as it lives.
  (with-live-shell ()
    (with-toolchain (dart flutter)
      (with-gallery-run (counter counter-end :counter)
        (with-gallery-run (form form-end :form)
          (let ((port (closed-port))
                (listener nil))
            (flet ((serve (endpoint)
                     (setf listener (wws:start-wire-listener
                                     (wws:make-wire-listener endpoint :port port))))
                   (stop ()
                     (when listener (wws:stop-wire-listener (shiftf listener nil)))))
              (unwind-protect
                   (multiple-value-bind (code output)
                       (play-on-device
                        "demo_recording_test.dart"
                        (list (cons "UI_WIRE_DEMO_URL"
                                    (format nil "ws://127.0.0.1:~D/ws" port)))
                        (list counter form)
                        :on-line (lambda (line)
                                   (cond ((search "DEMO: ready" line)
                                          (serve counter-end)
                                          (film-mark "demo" "go"))
                                         ((search "DEMO: replace the run" line)
                                          (stop)
                                          (sleep 2)
                                          (serve form-end))
                                         ((search "DEMO: done" line)
                                          (film-mark "demo" "done")))))
                     (live-ok "flutter test integration_test/demo_recording_test.dart"
                              code output)
                     (ok (search "All tests passed" output)))
                (stop)))
            (ok (eql 2 (ui:ui-model counter)) "the clicks reached the counter")
            (ok (equal "Grace" (getf (getf (ui:ui-model form) :saved) :name))
                "the form was saved from the shell that came back")))))))
