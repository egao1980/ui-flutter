(in-package #:ui-flutter/tests)

;;; launch-shell, against a real process: a stand-in for the shell (tests/stand-in/shell.lisp)
;;; that writes down its arguments and its standard input. What the stand-in saw is what the
;;; shell would see, so the record shows where the token went.

(defparameter *url* "ws://127.0.0.1:7000/ws")
(defparameter *token* "s3cret-token-41")

(defmacro with-shell-stand-in ((command record) &body body)
  "BODY with COMMAND, the command of the stand-in shell, and RECORD, the file it writes."
  `(with-fixtures ((,record shell-record))
     (with-stand-in (,command "shell" (uiop:native-namestring ,record))
       ,@body)))

(defun stopped (shell)
  "Stop SHELL whatever the test did. Returns its exit code."
  (ufl:stop-shell shell))

(deftest the-token-goes-on-standard-input
  (with-shell-stand-in (command record)
    (let ((shell (ufl:launch-shell *url* :executable command :principal "Ada" :token *token*)))
      (unwind-protect
           (progn
             (ok (eql 0 (ufl:shell-wait shell :timeout 60)) "the stand-in read to the end of its input")
             (let ((lines (record-lines record)))
               (ok (equal (lines-of "arg:" lines)
                          (list (format nil "--url=~A" *url*) "--connect" "--principal=Ada"
                                "--token-stdin"))
                   "the arguments of the shell, in this order")
               (ok (equal (lines-of "stdin:" lines) (list *token*))
                   "standard input: the token, one line, then the end")
               (ok (notany (lambda (argument) (search *token* argument)) (lines-of "arg:" lines))
                   "no argument holds the token")
               (ok (equal "end" (first (last lines))))))
        (stopped shell)))))

(deftest without-a-token-nothing-is-written
  (with-shell-stand-in (command record)
    (let ((shell (ufl:launch-shell *url* :executable command)))
      (unwind-protect
           (progn
             (ok (eql 0 (ufl:shell-wait shell :timeout 60))
                 "standard input is closed at once: the stand-in saw its end")
             (let ((lines (record-lines record)))
               (ok (equal (lines-of "arg:" lines) (list (format nil "--url=~A" *url*) "--connect"))
                   "no --token-stdin and no --principal")
               (ok (null (lines-of "stdin:" lines)))))
        (stopped shell)))))

(deftest the-handle-does-not-know-the-token
  (with-shell-stand-in (command record)
    (let ((shell (ufl:launch-shell *url* :executable command :principal "Ada" :token *token*)))
      (unwind-protect
           (progn
             (ok (typep shell 'ufl:shell))
             (ok (equal *url* (ufl:shell-url shell)))
             (ok (equal "Ada" (ufl:shell-principal shell)))
             (ok (equal (ufl:shell-command shell)
                        (append command
                                (list (format nil "--url=~A" *url*) "--connect" "--principal=Ada"
                                      "--token-stdin")))
                 "the command as it was started")
             (ok (typep (ufl:shell-process shell) 'process:process-handle)
                 "the handle of process-protocol")
             (ok (not (search *token* (prin1-to-string shell))) "not in its printed form")
             (ok (not (search *token* (princ-to-string shell))))
             (ok (not (search *token* (ufl:shell-url shell)))))
        (stopped shell)))))

(deftest the-exit-code-of-the-shell
  (with-shell-stand-in (command record)
    (let ((shell (ufl:launch-shell "ws://127.0.0.1:7000/exit7" :executable command)))
      (unwind-protect
           (progn
             (ok (eql 7 (ufl:shell-wait shell :timeout 60)))
             (ok (not (ufl:shell-alive-p shell)))
             (ok (eql 7 (ufl:shell-exit-code shell)))
             (ok (eql 7 (ufl:shell-wait shell :timeout 1)) "waiting again gives it again")
             (ok (eql 7 (ufl:stop-shell shell)) "stopping a shell that is gone gives its code"))
        (stopped shell)))))

(deftest stopping-a-shell
  (with-shell-stand-in (command record)
    (let ((shell (ufl:launch-shell "ws://127.0.0.1:7000/stay" :executable command
                                                                :token *token*)))
      (unwind-protect
           (progn
             (ok (ufl:shell-alive-p shell))
             (ok (null (ufl:shell-exit-code shell)) "no exit code while it runs")
             (multiple-value-bind (code seconds)
                 (seconds (lambda () (ufl:shell-wait shell :timeout 1)))
               (ok (null code) "a wait that times out returns NIL")
               (ok (< seconds 20)))
             (ok (ufl:shell-alive-p shell) "and leaves it running")
             (multiple-value-bind (code seconds) (seconds (lambda () (ufl:stop-shell shell)))
               (ok (integerp code) "stop returns the exit code")
               (ok (< seconds 30))
               (ok (not (ufl:shell-alive-p shell)))
               (ok (eql code (ufl:shell-exit-code shell)))
               (ok (eql code (ufl:stop-shell shell)) "stopping twice is the same")))
        (stopped shell)))))

(deftest a-shell-that-is-not-there
  (ok (signals (setf *sink* (ufl:launch-shell *url* :executable "/no/such/place/ui_flutter_shell.exe"))
          'ufl:shell-not-found))
  (ok (subtypep 'ufl:shell-not-found 'ufl:tool-not-found))
  (with-shell-stand-in (command record)
    (let* ((name nil)
           (shell (handler-bind ((ufl:shell-not-found
                                   (lambda (condition)
                                     (setf name (ufl:tool-not-found-name condition))
                                     (use-value command condition))))
                    (ufl:launch-shell *url* :executable "/no/such/place/ui_flutter_shell.exe"
                                            :token *token*))))
      (unwind-protect
           (progn
             (ok (equal "/no/such/place/ui_flutter_shell.exe" name)
                 "the condition names what was looked for")
             (ok (eql 0 (ufl:shell-wait shell :timeout 60))
                 "use-value starts the executable it is given")
             (ok (equal (lines-of "stdin:" (record-lines record)) (list *token*))))
        (stopped shell)))))

(deftest a-token-may-be-a-function
  (with-shell-stand-in (command record)
    (let* ((calls 0)
           (shell (ufl:launch-shell *url* :executable command
                                          :token (lambda () (incf calls) *token*))))
      (unwind-protect
           (progn
             (ok (eql 0 (ufl:shell-wait shell :timeout 60)))
             (ok (= 1 calls) "it is called once")
             (ok (equal (lines-of "stdin:" (record-lines record)) (list *token*))
                 "what it returns is the line on standard input")
             (ok (member "--token-stdin" (ufl:shell-command shell) :test #'equal))
             (ok (notany (lambda (argument) (search *token* argument))
                         (append (ufl:shell-command shell) (lines-of "arg:" (record-lines record)))))
             (ok (not (search *token* (prin1-to-string shell)))))
        (stopped shell)))))

(defun backtrace-text ()
  "The frames of the caller with their arguments, printed; \"\" where this Lisp has no way."
  #+sbcl (let ((*print-length* nil) (*print-level* nil) (*print-readably* nil))
           (prin1-to-string (sb-debug:list-backtrace)))
  #-sbcl "")

(deftest a-failure-does-not-show-the-token
  (with-shell-stand-in (command record)
    (let ((calls 0))
      (flet ((shown (type url &rest options)
               ;; the report, the printed condition and the backtrace at the signal
               (let ((text nil))
                 (handler-case
                     (handler-bind ((error (lambda (condition)
                                             (setf text (format nil "~A ~S ~A" condition condition
                                                                (backtrace-text)))
                                             (ok (eq type (type-of condition))))))
                       (setf *sink* (apply #'ufl:launch-shell url
                                           :token (lambda () (incf calls) *token*) options)))
                   (error () nil))
                 text)))
        (dolist (text (list (shown 'ufl:shell-not-found *url* :executable "/no/such/shell.exe")
                            (shown 'ufl:shell-url-error "http://h/ws" :executable command)
                            (shown 'ufl:shell-target-not-built *url* :executable command
                                                                     :target :android)))
          (ok (stringp text))
          #+sbcl (ok (search "LAUNCH-SHELL" text) "the frame of launch-shell is in the backtrace")
          (ok (not (search *token* text)) "the token is not"))
        (ok (eql 0 calls) "a start that fails never asks for the token")
        (ok (null (record-lines record)) "nothing was started")))))

(deftest a-function-that-gives-no-token
  ;; found out only when the shell is there to take it: it is stopped again
  (with-shell-stand-in (command record)
    (dolist (token (list (format nil "~A~%second" *token*) nil 5
                         (format nil "~A~C" *token* (code-char #xD800))))
      (let* ((text nil)
             (calls 0)
             (got (handler-case
                      (handler-bind ((ufl:ui-flutter-error
                                       (lambda (condition)
                                         (setf text (format nil "~A ~S ~A" condition condition
                                                            (backtrace-text))))))
                        (ufl:launch-shell "ws://127.0.0.1:7000/stay"
                                          :executable command
                                          :token (lambda () (incf calls) token)))
                    (error (condition) condition))))
        (ok (= 1 calls) "the function was asked")
        (ok (typep got 'ufl:ui-flutter-error))
        (if (typep got 'ufl:shell)
            (stopped got)
            (ok (not (search *token* text)) "neither the report nor a frame shows it"))))))

(deftest a-file-that-is-no-program
  (let ((file (uiop:native-namestring (repo-file "README.md"))))
    (let ((got (within 30 (lambda () (ufl:launch-shell *url* :executable file :token *token*)))))
      (ok (eq 'ufl:shell-not-found (type-of got)))
      (when (typep got 'ufl:shell-not-found)
        (ok (equal file (ufl:tool-not-found-name got)))
        (ok (typep (ufl:shell-not-found-cause got) 'process:process-error)
            "it carries what the system said")
        (ok (not (search *token* (princ-to-string got))))))
    (with-shell-stand-in (command record)
      (let ((shell (handler-case
                       (handler-bind ((ufl:shell-not-found
                                        (lambda (condition) (use-value command condition))))
                         (ufl:launch-shell *url* :executable file :token *token*))
                     (error (condition) condition))))
        (ok (typep shell 'ufl:shell) "use-value gives another executable")
        (when (typep shell 'ufl:shell)
          (unwind-protect
               (progn
                 (ok (eql 0 (ufl:shell-wait shell :timeout 60)))
                 (ok (equal (ufl:shell-command shell)
                            (append command
                                    (list (format nil "--url=~A" *url*) "--connect"
                                          "--token-stdin"))))
                 (ok (equal (lines-of "stdin:" (record-lines record)) (list *token*))))
            (stopped shell)))))))

(deftest a-shell-that-does-not-read-its-token
  (with-shell-stand-in (command record)
    (multiple-value-bind (got seconds)
        (seconds (lambda ()
                   (within 30 (lambda ()
                                (ufl:launch-shell "ws://127.0.0.1:7000/deaf"
                                                  :executable command
                                                  ;; more than a pipe holds
                                                  :token (make-string 1000000 :initial-element #\t)
                                                  :allow-other-keys t :token-timeout 1)))))
      (ok (eq 'ufl:shell-token-timeout (type-of got)))
      (ok (< seconds 20))
      (when (typep got 'ufl:shell-token-timeout)
        (ok (typep got 'ufl:ui-flutter-error))
        (ok (eql 1 (ufl:shell-token-timeout-seconds got)))
        (ok (not (search "tttttttt" (princ-to-string got))))))
    (ok (notany (lambda (thread) (search "ui-flutter token" (or (bt:thread-name thread) "")))
                (bt:all-threads))
        "no writer is left")))

(deftest the-shell-of-the-variable
  (with-shell-stand-in (command record)
    (let ((ufl:*shell-executable* command))
      (ok (equal command (ufl:find-shell)) "find-shell: the variable first")
      (let ((shell (ufl:launch-shell *url*)))
        (unwind-protect
             (progn
               (ok (eql 0 (ufl:shell-wait shell :timeout 60)))
               (ok (equal (lines-of "arg:" (record-lines record))
                          (list (format nil "--url=~A" *url*) "--connect"))))
          (stopped shell))))))

(deftest where-the-built-shell-is
  ;; The names of flutter's own build directories, per platform.
  (flet ((under-the-root (system)
           (let ((pathname (ufl:built-shell-pathname system)))
             (and pathname
                  (uiop:unix-namestring
                   (uiop:enough-pathname pathname (repo-file "")))))))
    (ok (equal "app/build/windows/x64/runner/Release/ui_flutter_shell.exe"
               (under-the-root :windows)))
    (ok (equal "app/build/macos/Build/Products/Release/ui_flutter_shell.app/Contents/MacOS/ui_flutter_shell"
               (under-the-root :macos)))
    (ok (equal "app/build/linux/x64/release/bundle/ui_flutter_shell"
               (under-the-root :linux)))
    (ok (null (ufl:built-shell-pathname :android)) "no shell is built there"))
  (ok (equal (ufl:built-shell-pathname)
             (ufl:built-shell-pathname (cond ((uiop:os-windows-p) :windows)
                                             ((uiop:os-macosx-p) :macos)
                                             (t :linux))))
      "this machine's by default")
  (let ((ufl:*shell-executable* nil))
    (ok (equal (uiop:file-exists-p (ufl:built-shell-pathname)) (ufl:find-shell))
        "find-shell: the built one when it is there, else nil")))

(deftest no-shell-says-where-it-was-looked-for
  (let ((ufl:*shell-executable* nil))
    (if (ufl:find-shell)
        (skip "this checkout has a built shell")
        (let* ((condition (handler-case (ufl:launch-shell *url*)
                            (ufl:shell-not-found (condition) condition)))
               (report (princ-to-string condition)))
          (ok (search (uiop:native-namestring (ufl:built-shell-pathname)) report)
              "the place of this machine's build")
          (ok (search "*SHELL-EXECUTABLE*" report))
          (ok (search "published" report) "and that a published package holds none")))))

(deftest a-url-the-shell-does-not-take
  (with-shell-stand-in (command record)
    (dolist (url (list "http://127.0.0.1:7000/ws"
                       (format nil "~A?token=~A" *url* *token*)
                       (format nil "~A#~A" *url* *token*)
                       (format nil "ws://ada:~A@127.0.0.1:7000/ws" *token*)
                       ""
                       nil))
      (ok (signals (setf *sink* (ufl:launch-shell url :executable command :token *token*))
              'ufl:shell-url-error)
          (format nil "~S" url)))
    (ok (null (record-lines record)) "nothing was started")
    (let* ((seen nil)
           (shell (handler-bind ((ufl:shell-url-error
                                   (lambda (condition)
                                     (setf seen (ufl:shell-url-error-url condition))
                                     (use-value *url* condition))))
                    (ufl:launch-shell "http://127.0.0.1:7000/ws" :executable command))))
      (unwind-protect
           (progn
             (ok (equal "http://127.0.0.1:7000/ws" seen))
             (ok (equal *url* (ufl:shell-url shell)) "use-value gives another URL")
             (ok (eql 0 (ufl:shell-wait shell :timeout 60))))
        (stopped shell)))
    (ok (subtypep 'ufl:shell-url-error 'ufl:ui-flutter-error))))

(deftest a-url-with-no-host-or-a-control-character
  (with-shell-stand-in (command record)
    (dolist (url (list "ws://" "wss://" "ws:///ws" "ws://:7000/ws"
                       (format nil "~A~C" *url* #\Newline)
                       (format nil "ws://h~C/ws" #\Tab)
                       (format nil "ws://h/~C" (code-char 0))
                       (format nil "ws://h/~C" (code-char 127))
                       (format nil "ws://h/~C" (code-char 133))))
      (let ((got (handler-case (ufl:launch-shell url :executable command)
                   (error (condition) condition))))
        (ok (typep got 'ufl:shell-url-error) (format nil "~S" url))
        (when (typep got 'ufl:shell) (stopped got))))
    (ok (null (record-lines record)) "nothing was started")
    (let ((shell (ufl:launch-shell "ws://[::1]:7000/ws" :executable command)))
      (unwind-protect (ok (eql 0 (ufl:shell-wait shell :timeout 60))
                          "an address in brackets is a host")
        (stopped shell)))))

(deftest a-wss-url-is-taken
  (with-shell-stand-in (command record)
    (let ((shell (ufl:launch-shell "wss://shell.example/ws" :executable command)))
      (unwind-protect
           (progn (ok (eql 0 (ufl:shell-wait shell :timeout 60)))
                  (ok (equal (first (lines-of "arg:" (record-lines record)))
                             "--url=wss://shell.example/ws")))
        (stopped shell)))))

(deftest targets-that-are-not-built
  (with-shell-stand-in (command record)
    (let ((seen nil))
      (ok (eq :not-built
              (handler-case (ufl:launch-shell *url* :executable command :target :android)
                (ufl:shell-target-not-built (condition)
                  (setf seen (ufl:shell-target-not-built-target condition))
                  :not-built))))
      (ok (eq :android seen))
      (ok (null (record-lines record)) "nothing was started"))
    (let ((shell (ufl:launch-shell *url* :executable command :target :desktop)))
      (unwind-protect (ok (eql 0 (ufl:shell-wait shell :timeout 60)) ":desktop is the default")
        (stopped shell)))
    (ok (subtypep 'ufl:shell-target-not-built 'ufl:ui-flutter-error))))

;;; :target :web (0.2.0): the page of a served shell in the user's own browser. The
;;; program is the system's opener of URLs; here the stand-in records what it is given.

(defparameter *page-url* "http://127.0.0.1:7000/")

(defun wait-until (predicate seconds)
  "The value of PREDICATE once it is true, or NIL after SECONDS."
  (loop with end = (+ (get-internal-real-time) (* seconds internal-time-units-per-second))
        thereis (funcall predicate)
        until (> (get-internal-real-time) end)
        do (sleep 0.05)))

(defun page-lines (record)
  "The lines of RECORD once the stand-in opener has ended: OPEN-URL need not wait for it."
  (wait-until (lambda () (equal "end" (first (last (record-lines record))))) 60)
  (record-lines record))

(deftest the-web-target-opens-the-page
  (with-shell-stand-in (command record)
    (let ((process-protocol:*url-opener* command))
      (ok (eq t (ufl:launch-shell *page-url* :target :web))))
    (let ((lines (page-lines record)))
      (ok (equal (list *page-url*) (lines-of "arg:" lines))
          "the opener is given the URL of the page and nothing else")
      (ok (null (lines-of "stdin:" lines)) "nothing is written to it")
      (ok (equal "end" (first (last lines))) "its input is closed"))))

(deftest the-web-target-takes-no-token-and-no-principal
  ;; A browser has no standard input, and a URL is no place for either.
  (with-shell-stand-in (command record)
    (let ((process-protocol:*url-opener* command))
      (flet ((refused (&rest options)
               (handler-case (progn (setf *sink* (apply #'ufl:launch-shell *page-url*
                                                        :target :web options))
                               :launched)
                 (ufl:shell-option-error (condition)
                   (list (ufl:shell-option-error-option condition)
                         (ufl:shell-option-error-target condition)
                         (princ-to-string condition))))))
        (let ((answer (refused :token *token*)))
          (ok (equal '(:token :web) (subseq answer 0 2)))
          (ok (not (search *token* (third answer))) "the report does not show the token"))
        (ok (equal '(:token :web) (subseq (refused :token (lambda () *token*)) 0 2))
            "a function is a token too, and is not called")
        (ok (equal '(:principal :web) (subseq (refused :principal "Ada") 0 2)))
        (let ((answer (refused :executable command)))
          (ok (equal '(:executable :web) (subseq answer 0 2)))
          (ok (search "*url-opener*" (third answer) :test #'char-equal) "what to set")))
      (ok (null (record-lines record)) "nothing was started")
      (ok (eq t (handler-bind ((ufl:shell-option-error #'continue))
                  (ufl:launch-shell *page-url* :target :web :token *token* :principal "Ada")))))
    (let ((lines (page-lines record)))
      (ok (equal (list *page-url*) (lines-of "arg:" lines))
          "continue opens the page without them")
      (ok (null (lines-of "stdin:" lines)))
      (ok (notany (lambda (line) (search *token* line)) lines)))
    (ok (subtypep 'ufl:shell-option-error 'ufl:ui-flutter-error))))

(deftest a-refused-url-reaches-no-opener
  (let* ((opened '())
         (process-protocol:*url-opener* (lambda (url) (push url opened))))
    (dolist (url (list *url*
                       "wss://127.0.0.1:7000/ws"
                       (format nil "~A?token=~A" *page-url* *token*)
                       (format nil "~A#~A" *page-url* *token*)
                       (format nil "http://ada:~A@127.0.0.1:7000/" *token*)
                       "http:///index.html"
                       (format nil "http://127.0.0.1:7000/~C" (code-char 10))
                       "file:///C:/index.html"
                       ""
                       nil))
      (ok (signals (setf *sink* (ufl:launch-shell url :target :web)) 'ufl:shell-url-error)
          (format nil "~S" url)))
    (ok (null opened) "nothing was opened")
    (let ((seen nil))
      (ok (handler-bind ((ufl:shell-url-error
                           (lambda (condition)
                             (setf seen (ufl:shell-url-error-url condition))
                             (use-value "https://shell.example/" condition))))
            (ufl:launch-shell *url* :target :web)))
      (ok (equal *url* seen) "the wire's URL is not the page's")
      (ok (equal '("https://shell.example/") opened)
          "use-value gives another URL; https is taken"))))

(deftest the-url-is-the-only-argument-added-to-the-opener
  (with-shell-stand-in (command record)
    (let ((process-protocol:*url-opener* (append command (list "--new-window"))))
      (ok (eq t (ufl:launch-shell *page-url* :target :web))))
    (ok (equal (list "--new-window" *page-url*) (lines-of "arg:" (page-lines record))))))

(deftest a-missing-opener
  (let ((process-protocol:*url-opener* "ui-flutter-no-such-opener.exe")
        (opened '()))
    (ok (signals (setf *sink* (ufl:launch-shell *page-url* :target :web))
                 'process-protocol:url-opener-error))
    (ok (eq t (handler-bind ((process-protocol:url-opener-error
                               (lambda (condition)
                                 (use-value (lambda (url) (push url opened)) condition))))
                (ufl:launch-shell *page-url* :target :web))))
    (ok (equal (list *page-url*) opened) "use-value takes another opener")))

(defun urls-with-verdict (verdict scheme target rests)
  "Those of RESTS that LAUNCH-SHELL for TARGET finds, after SCHEME, to be VERDICT: :REFUSED
(SHELL-URL-ERROR) or :TAKEN, when it gets as far as the program. Nothing starts: the shell is
not there, and the opener is a function."
  (remove verdict rests
          :test-not #'eq
          :key (lambda (rest)
                 (handler-case
                     (let ((process-protocol:*url-opener* #'identity))
                       (apply #'ufl:launch-shell (format nil "~A://~A" scheme rest)
                              :target target
                              (and (eq target :desktop)
                                   (list :executable "/no/such/place/shell")))
                       :taken)
                   (ufl:shell-url-error () :refused)
                   (ufl:shell-not-found () :taken)))))

(deftest a-url-that-would-be-quoted-is-no-page
  ;; rundll32 hands on the rest of its command line as it stands: with a character that has
  ;; to be quoted there, what it opens is not the URL that was checked.
  (loop for (target scheme) in '((:web "http") (:web "https") (:desktop "ws") (:desktop "wss"))
        do (flet ((taken (&rest rests) (urls-with-verdict :taken scheme target rests)))
             (testing (format nil "~A, ~A" target scheme)
               (ok (null (taken "127.0.0.1:8080/a b\" --incognito \"x"
                                "127.0.0.1:8080/%TEMP%&calc|x^y"
                                "a\\b/c" "h/\\..\\..\\x"))
                   "the URLs of the review")
               (ok (null (taken " /x" "  " "%20/x" "/x" ":80/" "" "." "[]/x" "[::1/x" "[::1]x/"))
                   "no host, or none but blanks")
               (ok (null (taken (format nil "h~C.example/" (code-char #x202E))
                                (format nil "b~Ccher.example/" (code-char 252))
                                (format nil "h/~C" (code-char 233))
                                (format nil "h/~C" (code-char #x661))))
                   "a character that is not ASCII")
               (ok (null (taken "h/a b" "h/\"" "h/'" "h/\\" "h/^" "h/|" "h/&" "h/<" "h/>" "h/`"
                                "h/{" "h/}"))
                   "a character a command line has a use for")
               (ok (null (taken "h/%" "h/%4" "h/%zz" "h/%PATH%")) "a % that is no escape")
               (ok (null (urls-with-verdict
                          :refused scheme target
                          '("127.0.0.1:8080/" "127.0.0.1:8080" "localhost" "[::1]:8080/ws" "[::1]"
                            "shell.example/a/b.html" "xn--bcher-kva.example/" "h/%C3%A9%20x"
                            "h/-._~!$()*+,;=:")))
                   "what is a URL is taken")))))
