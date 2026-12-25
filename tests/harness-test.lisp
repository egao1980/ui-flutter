(in-package #:ui-flutter/tests)

;;; The Lisp player against the Dart end: a process that speaks the line protocol of the
;;; contract, and the harness class that answers ui-wire's six generic functions on it.
;;; The first part runs everywhere: the process is a stand-in (tests/stand-in/harness.lisp)
;;; with canned lines. The second part needs `dart`: `dart run ui_wire:conformance_harness`
;;; under ui-wire's player.

(defun hello-step ()
  (list (cons "do" "fire") (cons "path" (vector "w")) (cons "event" "click")))

(defun drain (channel)
  "Every message that waits on CHANNEL, then what ends them: NIL or :EOF."
  (loop for got = (wire:channel-receive channel)
        while (stringp got) collect got into texts
        finally (return (values texts got))))

;;; ---- The process ----

(deftest the-protocol-has-a-number
  (ok (eql 1 ufl:+harness-protocol+)))

(deftest a-process-starts-and-ends-with-its-input
  (with-stand-in (command "harness" "ok")
    (let ((process (ufl:start-harness-process :command command)))
      (unwind-protect
           (progn
             (ok (typep process 'ufl:harness-process))
             (ok (ufl:harness-process-alive-p process) "it runs once it said ready")
             (ok (null (ufl:harness-process-exit-code process)) "no exit code while it runs")
             (ok (equal command (ufl:harness-process-command process)))
             (ok (stringp (ufl:harness-process-stderr process)))
             (ok (eql 0 (ufl:stop-harness-process process))
                 "stop closes its input: it exits by itself, with code 0")
             (ok (not (ufl:harness-process-alive-p process)))
             (ok (eql 0 (ufl:harness-process-exit-code process)))
             (ok (eql 0 (ufl:stop-harness-process process)) "stopping twice is the same"))
        (ufl:stop-harness-process process)))))

(deftest with-harness-process-leaves-no-process
  (with-stand-in (command "harness" "ok")
    (let ((kept nil))
      (ok (eq :done (ufl:with-harness-process (process :command command)
                      (setf kept process)
                      (and (ufl:harness-process-alive-p process) :done)))
          "the values of the body")
      (ok (not (ufl:harness-process-alive-p kept)) "stopped after the body")
      (ok (eq :out (catch 'out
                     (ufl:with-harness-process (process :command command)
                       (setf kept process)
                       (throw 'out :out)))))
      (ok (not (ufl:harness-process-alive-p kept)) "stopped when the body is left"))))

(deftest lines-before-ready-are-not-the-protocol
  (with-stand-in (command "harness" "noise")
    (ufl:with-harness-process (process :command command)
      (ok (ufl:harness-process-alive-p process))
      (let ((harness (ufl:make-dart-harness process)))
        (ok (stringp (wire:channel-receive (conf:conformance-connect harness)))
            "and the protocol works after them")))))

(deftest a-process-that-never-says-ready
  (with-stand-in (command "harness" "never-ready")
    (let ((condition nil))
      (multiple-value-bind (value seconds)
          (seconds (lambda ()
                     (handler-case (ufl:start-harness-process :command command :timeout 1)
                       (ufl:harness-timeout (c) (setf condition c) :timeout))))
        (ok (eq :timeout value) "harness-timeout after :timeout seconds")
        (ok (< seconds 20)))
      (when condition
        (ok (eql 1 (ufl:harness-error-seconds condition)))
        (ok (typep (ufl:harness-error-process condition) 'ufl:harness-process))
        (ok (not (ufl:harness-process-alive-p (ufl:harness-error-process condition)))
            "the process is stopped when the error is not handled in place")))))

(deftest a-timeout-can-wait-again
  (with-stand-in (command "harness" "never-ready")
    (let ((times 0))
      (ok (eq :gave-up
              (catch 'enough
                (handler-bind ((ufl:harness-timeout
                                 (lambda (condition)
                                   (incf times)
                                   (if (< times 3)
                                       (continue condition)
                                       (throw 'enough :gave-up)))))
                  (ufl:start-harness-process :command command :timeout 1)))))
      (ok (= 3 times) "continue waits :timeout seconds more, each time"))))

(deftest a-process-of-another-protocol
  (with-stand-in (command "harness" "old")
    (let ((seen nil))
      (ok (eq :refused
              (handler-case (ufl:start-harness-process :command command)
                (ufl:harness-refused (condition) (setf seen condition) :refused)))
          "ready with a protocol number that is not +harness-protocol+")
      (when seen
        (ok (not (ufl:harness-process-alive-p (ufl:harness-error-process seen)))
            "the process is stopped")))))

(deftest dart-that-is-not-there
  (let ((restart nil) (name nil))
    (ok (eq :not-found
            (catch 'out
              (handler-bind ((ufl:dart-not-found
                               (lambda (condition)
                                 (setf restart (find-restart 'use-value condition)
                                       name (ufl:tool-not-found-name condition))
                                 (throw 'out :not-found))))
                (ufl:start-harness-process :dart "/no/such/place/dart")))))
    (ok restart "use-value takes the path of a dart")
    (ok (equal "/no/such/place/dart" name) "the condition names what was looked for"))
  (ok (subtypep 'ufl:dart-not-found 'ufl:tool-not-found))
  (ok (subtypep 'ufl:tool-not-found 'ufl:ui-flutter-error)))

(deftest the-conditions-of-a-harness
  (dolist (name '(ufl:harness-process-died ufl:harness-malformed-line ufl:harness-timeout
                  ufl:harness-refused))
    (ok (subtypep name 'ufl:harness-error)))
  (ok (subtypep 'ufl:harness-error 'ufl:ui-flutter-error)))

;;; ---- The six generic functions, on canned lines ----

(deftest a-harness-on-a-process
  (with-stand-in (command "harness" "ok")
    (ufl:with-harness-process (process :command command)
      (let ((harness (ufl:make-dart-harness process :setup (list (cons "token" "t")))))
        (ok (typep harness 'ufl:dart-harness))
        (ok (eq process (ufl:dart-harness-process harness)))
        (let ((channel (conf:conformance-connect harness)))
          (ok (typep channel 'wire:wire-channel))
          (ok (wire:channel-open-p channel))
          (let ((hello (wire:channel-receive channel)))
            (ok (and (stringp hello) (equal "hello" (member-of (json:decode hello) "type")))
                "the hello is there when connect returns"))
          (ok (null (wire:channel-receive channel)) "then nothing waits")
          (multiple-value-bind (got seconds)
              (seconds (lambda () (wire:channel-receive channel :timeout 0.2)))
            (ok (null got))
            (ok (< seconds 5) "a receive with a timeout comes back"))
          ;; a wire message goes to the process as it is, also outside ASCII
          (let ((text (format nil "{\"type\":\"ping\",\"text\":\"gr~Cn \\\"x\\\"\"}"
                              (code-char 252))))
            (wire:channel-send channel text)
            (conf:conformance-settle harness)
            (ok (equal text (wire:channel-receive channel))
                "what the end wrote before it answered settle is there after settle"))
          (wire:channel-send channel "this is not JSON")
          (conf:conformance-settle harness)
          (ok (equal "this is not JSON" (wire:channel-receive channel))
              "a text that is no JSON travels too")
          (ok (equal "connecting" (member-of (conf:conformance-state harness) "link"))
              "the state is the JSON object the process answered")
          ;; the end closes the channel
          (conf:conformance-do harness "close" (list (cons "do" "close")))
          (conf:conformance-settle harness)
          (multiple-value-bind (texts end) (drain channel)
            (ok (and (= 1 (length texts))
                     (equal "bye" (member-of (json:decode (first texts)) "type"))))
            (ok (eq :eof end) ":eof once what came before the close is read"))
          (ok (not (wire:channel-open-p channel)))
          (ok (signals (wire:channel-send channel "{}") 'wire:wire-channel-closed))
          ;; a new channel
          (let ((second (conf:conformance-connect harness)))
            (ok (not (eq second channel)))
            (ok (wire:channel-open-p second))
            (ok (not (wire:channel-open-p channel)) "the first one stays closed")
            (ok (stringp (wire:channel-receive second)) "the view said hello again")
            ;; the suite drops it
            (conf:conformance-break harness)
            (ok (not (wire:channel-open-p second)))
            (ok (eq :eof (nth-value 1 (drain second))))))
        (conf:conformance-close harness)
        (ok (ufl:harness-process-alive-p process)
            "closing a harness releases its view; the process is its owner's")
        ;; the next harness on the same process
        (let ((next (ufl:make-dart-harness process)))
          (ok (wire:channel-open-p (conf:conformance-connect next))))))))

(deftest a-process-that-does-not-answer
  (with-stand-in (command "harness" "silent")
    (ufl:with-harness-process (process :command command)
      (let ((seen nil) (restart nil))
        (multiple-value-bind (value seconds)
            (seconds (lambda ()
                       (catch 'out
                         (handler-bind ((ufl:harness-timeout
                                          (lambda (condition)
                                            (setf seen condition
                                                  restart (find-restart 'continue condition))
                                            (throw 'out :timeout))))
                           (ufl:make-dart-harness process :timeout 1)))))
          (ok (eq :timeout value))
          (ok (< seconds 20)))
        (ok restart "continue waits again")
        (when seen
          (ok (eql 1 (ufl:harness-error-seconds seen)))
          (ok (eq process (ufl:harness-error-process seen))))))))

(deftest a-process-that-dies-in-a-step
  (with-stand-in (command "harness" "die")
    (ufl:with-harness-process (process :command command)
      (let ((harness (ufl:make-dart-harness process))
            (seen nil))
        (ok (eq :died (handler-case (conf:conformance-connect harness)
                        (ufl:harness-process-died (condition) (setf seen condition) :died))))
        (when seen
          (ok (eql 3 (ufl:harness-error-exit-code seen)) "the exit code of the process")
          (ok (search "dying on purpose" (ufl:harness-error-stderr seen))
              "what it wrote on standard error")
          (ok (eq process (ufl:harness-error-process seen)))
          (ok (search "dying on purpose" (princ-to-string seen))
              "the report shows it"))
        (ok (not (ufl:harness-process-alive-p process)))
        (ok (eql 3 (ufl:harness-process-exit-code process)))
        (ok (search "dying on purpose" (ufl:harness-process-stderr process)))))))

(deftest a-process-that-dies-is-the-failure-of-that-step
  (with-stand-in (command "harness" "die")
    (ufl:with-harness-process (process :command command)
      (let* ((report (conf:run-conformance-script (copied-script "hello")
                                                  :harness (ufl:make-dart-harness process)))
             (failures (conf:conformance-report-failures report)))
        (ok (not (conf:conformance-report-passed-p report)))
        (ok (= 1 (length failures)) "one failure: closing a harness whose process is gone is none")
        (ok (eql 0 (getf (first failures) :step)) "at the step that asked for the channel")
        (ok (stringp (getf (first failures) :got)) "with the text of the condition")))))

(deftest a-line-that-is-no-protocol
  (with-stand-in (command "harness" "garbage")
    (ufl:with-harness-process (process :command command)
      (let ((harness (ufl:make-dart-harness process))
            (line nil))
        (ok (eq :settled
                (handler-bind ((ufl:harness-malformed-line
                                 (lambda (condition)
                                   (setf line (ufl:harness-error-line condition))
                                   (continue condition))))
                  (conf:conformance-settle harness)
                  :settled))
            "continue drops the line and goes on waiting for the answer")
        (ok (equal "this is not a protocol line" line))))
    (ufl:with-harness-process (process :command command)
      (let ((harness (ufl:make-dart-harness process)))
        (ok (signals (conf:conformance-settle harness) 'ufl:harness-malformed-line)
            "unhandled, it is an error of the call")))))

(deftest a-request-the-process-refuses
  (with-stand-in (command "harness" "refuse")
    (ufl:with-harness-process (process :command command)
      (let ((harness (ufl:make-dart-harness process))
            (seen nil))
        (ok (eq :refused (handler-case (conf:conformance-do harness "fire" (hello-step))
                           (ufl:harness-refused (condition) (setf seen condition) :refused))))
        (when seen
          (ok (equal "no such step" (ufl:harness-error-text seen)))
          (ok (search "no such step" (princ-to-string seen))))
        (ok (ufl:harness-process-alive-p process) "the process goes on")))))

;;; ---- Output that is no line, or no text ----

(defun settle-outcome (harness)
  "What a settle of HARNESS comes to within 30 s: :SETTLED, the condition, or :HUNG."
  (within 30 (lambda () (conf:conformance-settle harness) :settled)))

(defun reader-threads ()
  (remove "ui-flutter harness reader" (bt:all-threads)
          :key #'bt:thread-name :test-not #'equal))

(deftest a-line-that-is-no-utf-8
  (with-stand-in (command "harness" "bad-bytes")
    (let* ((process (ufl:start-harness-process :command command))
           (harness (ufl:make-dart-harness process))
           (got (settle-outcome harness)))
      (ok (eq 'ufl:harness-malformed-line (type-of got))
          "the request that waits signals the line")
      (when (typep got 'ufl:harness-malformed-line)
        (ok (search "A" (ufl:harness-error-line got))
            "the line is there, with a mark for each byte that is none")
        (ok (eq process (ufl:harness-error-process got))))
      (ok (ufl:harness-process-alive-p process) "it killed nothing")
      (ok (eq 'ufl:harness-process-died (type-of (settle-outcome harness)))
          "nothing more is read of the process: the next request sees its end")
      (ok (integerp (within 30 (lambda () (ufl:stop-harness-process process))))
          "stopping it returns")
      (ok (not (ufl:harness-process-alive-p process))))
    (ok (eq :dropped
            (within 40 (lambda ()
                         (handler-case
                             (handler-bind ((ufl:harness-malformed-line #'continue))
                               (ufl:with-harness-process (process :command command)
                                 (conf:conformance-settle (ufl:make-dart-harness process))))
                           (ufl:harness-process-died () :dropped)))))
        "continue drops the line; with-harness-process is left all the same")
    (ok (null (reader-threads)) "no reader is left")))

(deftest a-note-that-is-no-utf-8
  (with-stand-in (command "harness" "bad-note")
    (let ((got (within 40 (lambda () (ufl:start-harness-process :command command)))))
      (ok (eq 'ufl:harness-malformed-line (type-of got))
          "start says what came in the place of ready")
      (when (typep got 'ufl:harness-malformed-line)
        (ok (not (ufl:harness-process-alive-p (ufl:harness-error-process got)))
            "and leaves no process")))
    (ok (null (reader-threads)))))

(deftest a-process-that-dies-in-the-middle-of-a-line
  ;; the beginning of an answer, a whole answer, bytes that are no UTF-8: each the last of
  ;; the output, with no line end
  (dolist (mode '("cut" "no-line-end" "bad-end"))
    (testing mode
      (with-stand-in (command "harness" mode)
        (let* ((process (ufl:start-harness-process :command command))
               (got (settle-outcome (ufl:make-dart-harness process))))
          (ok (eq 'ufl:harness-process-died (type-of got)) "it is the death that is reported")
          (when (typep got 'ufl:harness-process-died)
            (ok (eql 4 (ufl:harness-error-exit-code got)) "with its exit code"))
          (ok (integerp (within 30 (lambda () (ufl:stop-harness-process process))))))))))

(deftest a-request-that-cannot-be-written
  (with-stand-in (command "harness" "ok")
    (ufl:with-harness-process (process :command command)
      (let ((harness (ufl:make-dart-harness process :timeout 5)))
        (multiple-value-bind (got seconds)
            (seconds (lambda ()
                       (within 30 (lambda ()
                                    (conf:conformance-do harness "fire"
                                                         (list (cons "do" #'car)))))))
          (ok (eq 'ufl:harness-request-unwritable (type-of got)))
          (ok (< seconds 4) "no wait for an answer that cannot come")
          (when (typep got 'ufl:harness-request-unwritable)
            (ok (typep (ufl:harness-error-cause got) 'json:json-error))))
        (ok (eq :settled (settle-outcome harness)) "nothing was written: the process serves on")))))

;;; ---- A released view ----

(defun check-released (channel harness process)
  "The rules of a closed channel, for CHANNEL of a view that was released."
  (ok (not (wire:channel-open-p channel)) "it is not open")
  (multiple-value-bind (texts end) (drain channel)
    (ok (and (= 1 (length texts))
             (equal "hello" (member-of (json:decode (first texts)) "type")))
        "what was sent before is still read")
    (ok (eq :eof end) "then :eof"))
  (ok (signals (wire:channel-send channel "{}") 'wire:wire-channel-closed))
  (ok (null (within 20 (lambda () (wire:channel-close channel)))) "closing it again is quiet")
  (ok (null (within 20 (lambda () (conf:conformance-break harness) nil))) "so is a break")
  (ok (ufl:harness-process-alive-p process)))

(defun check-releases (process)
  "A close and a make, each with a channel open whose hello was not read."
  (testing "close"
    (let* ((harness (ufl:make-dart-harness process))
           (channel (conf:conformance-connect harness)))
      (conf:conformance-close harness)
      (check-released channel harness process)))
  (testing "a make that replaces the view"
    (let* ((harness (ufl:make-dart-harness process))
           (channel (conf:conformance-connect harness))
           (next (ufl:make-dart-harness process)))
      (check-released channel harness process)
      (ok (wire:channel-open-p (conf:conformance-connect next)) "the next view has its own"))))

(deftest a-released-view-closes-its-channels
  ;; the stand-in says nothing of the channels: the answer to close or make is enough
  (with-stand-in (command "harness" "ok")
    (ufl:with-harness-process (process :command command)
      (check-releases process))))

;;; ---- A process that does not go ----

(defclass survivor-backend (process:process-backend)
  ((inner :initarg :inner :reader inner-backend)
   (exited-p :initarg :exited-p :reader exited-p)
   (handle :initform nil :accessor survivor-handle))
  (:documentation "Starts processes with INNER that a kill does not reach."))

(defclass survivor (process:process-handle)
  ((real :initarg :real :reader real-handle)
   (exited-p :initarg :exited-p :accessor exited-p
             :documentation "True: it says it has ended, but a child holds its output."))
  (:documentation "A process that no kill and no end of input reaches."))

(defmethod process:backend-supports-p ((backend survivor-backend) capability)
  (process:backend-supports-p (inner-backend backend) capability))

(defmethod process:backend-launch ((backend survivor-backend) command &rest keys
                                   &key &allow-other-keys)
  (setf (survivor-handle backend)
        (make-instance 'survivor
                       :real (apply #'process:backend-launch (inner-backend backend) command keys)
                       :exited-p (exited-p backend))))

(defmethod process:process-stdin ((handle survivor)) (make-broadcast-stream))
(defmethod process:process-stdout ((handle survivor))
  (process:process-stdout (real-handle handle)))
(defmethod process:process-alive-p ((handle survivor)) (not (exited-p handle)))
(defmethod process:process-exit-code ((handle survivor)) (and (exited-p handle) 0))
(defmethod process:process-kill ((handle survivor) &key &allow-other-keys) t)
(defmethod process:process-wait ((handle survivor) &key timeout &allow-other-keys)
  (if (exited-p handle)
      0
      (error 'process:process-timeout-error :process handle :timeout timeout)))

(deftest a-process-that-survives-a-kill
  (dolist (exited-p '(nil t))
    (testing (if exited-p "its child holds the output" "it runs on")
      (with-stand-in (command "harness" "ok")
        (let* ((backend (make-instance 'survivor-backend
                                       :inner process:*process-backend* :exited-p exited-p))
               (process (let ((process:*process-backend* backend))
                          (ufl:start-harness-process :command command)))
               (handle (survivor-handle backend)))
          (unwind-protect
               (let ((got (within 60 (lambda ()
                                       (ufl:stop-harness-process process :timeout 0.2)))))
                 (ok (eq 'ufl:harness-not-stopped (type-of got))
                     "stop comes back and says so, with a condition of ours")
                 (when (typep got 'ufl:harness-not-stopped)
                   (ok (typep got 'ufl:harness-error))
                   (ok (eq process (ufl:harness-error-process got)))
                   (ok (realp (ufl:harness-error-seconds got)))))
            (process:kill (real-handle handle) :force t :tree t)
            (setf (exited-p handle) t))
          (ok (eql 0 (within 30 (lambda () (ufl:stop-harness-process process))))
              "once it is gone a second stop ends it"))))))

;;; ---- With the toolchain: the Dart end ----

(deftest dart-is-found
  (with-toolchain (dart)
    (ok (probe-file dart))
    (ok (handler-bind ((ufl:dart-not-found (lambda (condition) (use-value dart condition))))
          (ufl:with-harness-process (process :dart "/no/such/place/dart")
            (ufl:harness-process-alive-p process)))
        "use-value with the path of a dart starts the harness")))

(deftest the-dart-harness-ends-with-its-input
  (with-toolchain (dart)
    (let ((process (ufl:start-harness-process :dart dart)))
      (unwind-protect
           (progn (ok (ufl:harness-process-alive-p process))
                  (ok (eql 0 (ufl:stop-harness-process process)) "exit code 0 at the end of input"))
        (ufl:stop-harness-process process)))))

(deftest the-dart-end-closes-the-channels-of-a-released-view
  (with-toolchain (dart)
    (ufl:with-harness-process (process :dart dart)
      (check-releases process))))

(deftest the-view-scripts-against-the-dart-end
  (with-toolchain (dart)
    (ufl:with-harness-process (process :dart dart)
      (dolist (name *view-scripts*)
        (let* ((script (file-json (copied-script name)))
               (report (conf:run-conformance-script
                        script
                        :harness (ufl:make-dart-harness process
                                                        :setup (member-of script "setup")))))
          (ok (conf:conformance-report-passed-p report)
              (format nil "~A: ~S" name (conf:conformance-report-failures report)))))
      (ok (ufl:harness-process-alive-p process) "one process played the 15 scripts"))))

(deftest the-player-sees-what-the-dart-end-does
  ;; hello.json with an ack expected where the view owes none: it fails there, nothing came.
  (with-toolchain (dart)
    (ufl:with-harness-process (process :dart dart)
      (let* ((script (file-json (copied-script "hello")))
             (steps (items (member-of script "steps")))
             (wrong (list (cons "name" "hello") (cons "end" "view")
                          (cons "steps"
                                (coerce (list* (first steps)
                                               (list (cons "expect" (list (cons "type" "ack"))))
                                               (rest steps))
                                        'vector))))
             (report (conf:run-conformance-script wrong
                                                  :harness (ufl:make-dart-harness process :setup (member-of script "setup"))))
             (failure (first (conf:conformance-report-failures report))))
        (ok (not (conf:conformance-report-passed-p report)))
        (ok (eql 1 (getf failure :step)))
        (ok (null (getf failure :got)))))))

(deftest the-golden-sessions-against-the-dart-end
  ;; With their state steps: the Dart view takes the setup's reported, per class.
  (with-toolchain (dart)
    (ok (every (lambda (name) (probe-file (ufl:golden-session-pathname name))) *golden-names*)
        "every golden session is in the repository")
    (ufl:with-harness-process (process :dart dart)
      (dolist (name *golden-names*)
        (when (probe-file (ufl:golden-session-pathname name))
          (let* ((session (committed-session name))
                 (report (conf:run-conformance-script
                          session
                          :harness (ufl:make-dart-harness process
                                                          :setup (member-of session "setup")))))
            (ok (conf:conformance-report-passed-p report)
                (format nil "~(~S~): ~S" name (conf:conformance-report-failures report)))))))))
