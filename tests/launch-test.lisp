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
              (handler-case (ufl:launch-shell *url* :executable command :target :web)
                (ufl:shell-target-not-built (condition)
                  (setf seen (ufl:shell-target-not-built-target condition))
                  :not-built))))
      (ok (eq :web seen))
      (ok (null (record-lines record)) "nothing was started"))
    (let ((shell (ufl:launch-shell *url* :executable command :target :desktop)))
      (unwind-protect (ok (eql 0 (ufl:shell-wait shell :timeout 60)) ":desktop is the default")
        (stopped shell)))
    (ok (subtypep 'ufl:shell-target-not-built 'ufl:ui-flutter-error))))
