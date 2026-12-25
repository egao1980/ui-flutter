(in-package #:ui-flutter)

;;; The desktop shell as a child process. The token lives in the argument of LAUNCH-SHELL
;;; and on the child's standard input, and nowhere else.

(defvar *shell-executable* nil
  "NIL, or the shell LAUNCH-SHELL starts: a pathname, a string, or a list of a program and
its leading arguments.")

(defun find-shell ()
  "The shell to start: *SHELL-EXECUTABLE*, else the Windows shell built in app/, else NIL."
  (or *shell-executable*
      (uiop:file-exists-p
       (system-file "app/build/windows/x64/runner/Release/ui_flutter_shell.exe"))))

(defclass shell ()
  ((url :initarg :url :reader shell-url)
   (command :initarg :command :reader shell-command)
   (principal :initarg :principal :reader shell-principal)
   (process :initarg :process :reader shell-process))
  (:documentation "A shell LAUNCH-SHELL started: its URL, the command as started (a list of
strings), the principal and the handle of process-protocol. It does not know the token."))

(defmethod print-object ((shell shell) stream)
  (print-unreadable-object (shell stream :type t :identity t)
    (princ (shell-url shell) stream)))

(defun shell-url-p (url)
  (and (stringp url)
       (or (uiop:string-prefix-p "ws://" url) (uiop:string-prefix-p "wss://" url))
       (notany (lambda (character) (find character url)) "?#@")))

(defun checked-shell-url (url)
  (loop until (shell-url-p url)
        do (setf url (restart-case (error 'shell-url-error :url url)
                       (use-value (other)
                         :report "Start the shell on another URL."
                         other))))
  url)

(defun shell-program (executable)
  "The command EXECUTABLE stands for as a list of strings, or NIL when its program is no
file. Second value: what was looked for."
  (destructuring-bind (&optional program &rest arguments) (uiop:ensure-list executable)
    (let ((file (file-designated program)))
      (values (and file (cons (if (stringp program) program (uiop:native-namestring file))
                              arguments))
              (or program "ui_flutter_shell")))))

(defun checked-shell-program (executable)
  (loop
    (multiple-value-bind (command name) (shell-program executable)
      (when command (return command))
      (setf executable (restart-case (error 'shell-not-found :name name)
                         (use-value (other)
                           :report "Start another executable."
                           other))))))

(defun check-token (token)
  "Signal SHELL-TOKEN-ERROR unless TOKEN is NIL or a string of one line. No restart: one
would have to say what the token is."
  (unless (or (null token)
              (and (stringp token)
                   (not (find #\Newline token))
                   (not (find #\Return token))))
    (error 'shell-token-error)))

(defun give-token (process token)
  "Write TOKEN, when there is one, as a line to the standard input of PROCESS and close it.
A shell that is already gone reads nothing: its exit code tells."
  (let ((input (process-protocol:stdin process)))
    (handler-case (progn (when token
                           (write-string token input)
                           (write-char #\Newline input))
                         (close input))
      (stream-error () (close input :abort t)))))

(defun launch-shell (url &key (executable (find-shell)) principal token (target :desktop))
  "Start the desktop shell on the listener at URL and return a SHELL.

EXECUTABLE: a pathname, a string, or a list of a program and leading arguments. PRINCIPAL:
the name the shell says in its hello. TOKEN: a string of one line, written to the shell's
standard input and kept nowhere. The shell's output is discarded.

Checked before anything starts, in this order: TARGET (SHELL-TARGET-NOT-BUILT), URL
(SHELL-URL-ERROR, restart USE-VALUE), the program (SHELL-NOT-FOUND, restart USE-VALUE), and
that TOKEN has no line end (a UI-FLUTTER-ERROR that does not show it)."
  (unless (eq target :desktop)
    (error 'shell-target-not-built :target target))
  (let* ((url (checked-shell-url url))
         (program (checked-shell-program executable))
         (command (append program
                          (list (format nil "--url=~A" url) "--connect")
                          (and principal (list (format nil "--principal=~A" principal)))
                          (and token (list "--token-stdin")))))
    (check-token token)
    (let ((process (process-protocol:launch command
                                            :input :stream
                                            :output (uiop:null-device-pathname)
                                            :error-output (uiop:null-device-pathname)
                                            :process-group t))
          (given nil))
      (unwind-protect
           (progn (give-token process token)
                  (setf given t)
                  (make-instance 'shell :url url :command command :principal principal
                                        :process process))
        (unless given
          (process-protocol:kill process :force t :tree t))))))

(defun shell-alive-p (shell)
  "True while SHELL runs."
  (and (process-protocol:alive-p (shell-process shell)) t))

(defun shell-exit-code (shell)
  "The exit code of SHELL, or NIL while it runs."
  (process-protocol:exit-code (shell-process shell)))

(defun shell-wait (shell &key timeout)
  "Wait for SHELL to end. Returns its exit code, or NIL after TIMEOUT seconds: it runs on."
  (handler-case (process-protocol:wait (shell-process shell) :timeout timeout)
    (process-protocol:process-timeout-error () nil)))

(defun stop-shell (shell &key (timeout 5))
  "Kill SHELL and its children and wait for the end, TIMEOUT seconds at most (then
process-protocol's PROCESS-TIMEOUT-ERROR). Idempotent. Returns the exit code."
  (process-protocol:kill (shell-process shell) :force t :tree t)
  (process-protocol:wait (shell-process shell) :timeout timeout))
