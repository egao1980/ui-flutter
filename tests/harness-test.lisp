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
