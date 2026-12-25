(in-package #:ui-flutter)

;;; The desktop shell as a child process. The token lives in the argument of LAUNCH-SHELL,
;;; or in what the function given there returns, and on the child's standard input, and
;;; nowhere else.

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
  (flet ((host-p (start)
           (let ((end (position-if (lambda (character) (find character "/:")) url :start start)))
             (< start (or end (length url)))))
         (refused-p (character)
           (let ((code (char-code character)))
             (or (find character "?#@") (< code 32) (<= 127 code 159)))))
    (and (stringp url)
         (notany #'refused-p url)
         (cond ((uiop:string-prefix-p "ws://" url) (host-p 5))
               ((uiop:string-prefix-p "wss://" url) (host-p 6))))))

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

(defun another-executable (name &optional cause)
  "Signal that NAME is no shell. Returns the executable USE-VALUE gave."
  (restart-case (error 'shell-not-found :name name :cause cause)
    (use-value (other)
      :report "Start another executable."
      other)))

(defun checked-shell-program (executable)
  (loop
    (multiple-value-bind (command name) (shell-program executable)
      (when command (return command))
      (setf executable (another-executable name)))))

(defun token-text-p (text)
  "True when TEXT can travel as one line of UTF-8."
  (and (stringp text)
       (notany (lambda (character)
                 (or (find character '(#\Newline #\Return))
                     (<= #xD800 (char-code character) #xDFFF)))
               text)))

(defun kill-shell-process (process)
  "Kill PROCESS and its children, on the way out of a launch that failed: the condition of the
launch is the one to see, not that of a kill."
  (handler-case (process-protocol:kill process :force t :tree t)
    (process-protocol:process-error () nil)))

(defun write-token (input text)
  "Write TEXT, unless it is NIL, as a line to INPUT and close it. A shell that is already gone
reads nothing: its exit code tells."
  (handler-case (progn (when text
                         (write-string text input)
                         (write-char #\Newline input))
                  (close input))
    (stream-error () (close input :abort t))))

(defun give-token (process token seconds)
  "Give PROCESS the TOKEN, NIL, a string or a function, on its standard input. Returns :GIVEN;
:NO-TOKEN when the function returned none; :NOT-READ when PROCESS did not take it within
SECONDS, and was killed. Signals nothing itself: its frame knows the text."
  (let ((input (process-protocol:stdin process))
        (text (if (functionp token) (funcall token) token)))
    (cond ((null token) (write-token input nil) :given)
          ((not (token-text-p text)) :no-token)
          (t
           ;; A pipe takes what it has room for, and then the write waits for the reader.
           (let* ((done (bt:make-semaphore))
                  (writer (bt:make-thread (lambda ()
                                            (unwind-protect (write-token input text)
                                              (bt:signal-semaphore done)))
                                          :name "ui-flutter token writer")))
             (cond ((bt:wait-on-semaphore done :timeout seconds)
                    (bt:join-thread writer)
                    :given)
                   (t
                    ;; the pipe breaks with the process, and the write ends
                    (kill-shell-process process)
                    (when (bt:wait-on-semaphore done :timeout 10)
                      (bt:join-thread writer))
                    :not-read)))))))

(defun start-shell-process (program arguments)
  "Start PROGRAM, a list, with ARGUMENTS. Returns the process and its command. A program the
system does not start: SHELL-NOT-FOUND, restart USE-VALUE."
  (loop
    (let ((command (append program arguments)))
      (handler-case
          (return (values (process-protocol:launch command
                                                   :input :stream
                                                   :output (uiop:null-device-pathname)
                                                   :error-output (uiop:null-device-pathname)
                                                   :external-format :utf-8
                                                   :process-group t)
                          command))
        (process-protocol:process-error (condition)
          (setf program (checked-shell-program
                         (another-executable (first program) condition))))))))

(defun launch-shell (url &key (executable (find-shell)) principal token (target :desktop)
                           (token-timeout 10))
  "Start the desktop shell on the listener at URL and return a SHELL.

EXECUTABLE: a pathname, a string, or a list of a program and leading arguments. PRINCIPAL:
the name the shell says in its hello. The shell's output is discarded.

TOKEN: a string of one line, or a function of no arguments that returns one. It is written to
the shell's standard input and kept nowhere. A string is an argument of this call, so a
backtrace taken below it shows it, in this frame and in the caller's own. A function is called
once, in this thread, when the shell is there to read: pass one to keep the token out of every
frame's arguments.

Checked before anything starts, in this order: TARGET (SHELL-TARGET-NOT-BUILT), URL
(SHELL-URL-ERROR, restart USE-VALUE), the program (SHELL-NOT-FOUND, restart USE-VALUE), and
that a string TOKEN is one line (a UI-FLUTTER-ERROR that does not show it). After that, with
the shell stopped again: a file that is no program (SHELL-NOT-FOUND with its cause, restart
USE-VALUE), what the function TOKEN returns is no such string (the same UI-FLUTTER-ERROR), and
a shell that does not read the token within TOKEN-TIMEOUT seconds (SHELL-TOKEN-TIMEOUT)."
  (unless (eq target :desktop)
    (error 'shell-target-not-built :target target))
  (let ((url (checked-shell-url url))
        (program (checked-shell-program executable)))
    (unless (or (null token) (functionp token) (token-text-p token))
      (error 'shell-token-error))
    (multiple-value-bind (process command)
        (start-shell-process program
                             (append (list (format nil "--url=~A" url) "--connect")
                                     (and principal (list (format nil "--principal=~A" principal)))
                                     (and token (list "--token-stdin"))))
      (let ((given nil))
        (unwind-protect
             (progn
               ;; signalled here, where no frame below has the text
               (ecase (give-token process token token-timeout)
                 (:given (setf given t))
                 (:no-token (error 'shell-token-error))
                 (:not-read (error 'shell-token-timeout :seconds token-timeout)))
               (make-instance 'shell :url url :command command :principal principal
                                     :process process))
          (unless given (kill-shell-process process)))))))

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
