(in-package #:ui-flutter)

;;; The desktop shell as a child process, or the page of a web shell in the user's browser.
;;; The token of the desktop shell lives in the argument of LAUNCH-SHELL, or in what the
;;; function given there returns, and on the child's standard input, and nowhere else. The
;;; page is given none.

(defvar *shell-executable* nil
  "NIL, or the shell LAUNCH-SHELL starts: a pathname, a string, or a list of a program and
its leading arguments.")

(defun built-shell-pathname (&optional (system (cond ((uiop:os-windows-p) :windows)
                                                     ((uiop:os-macosx-p) :macos)
                                                     ((uiop:os-unix-p) :linux))))
  "Where flutter build --release puts the desktop shell of SYSTEM, :WINDOWS, :MACOS or :LINUX
(this machine's by default), in app/. NIL for another system. The file need not be there.
Windows and Linux: the build for x86-64."
  (let ((relative (case system
                    (:windows "windows/x64/runner/Release/ui_flutter_shell.exe")
                    (:macos "macos/Build/Products/Release/ui_flutter_shell.app/Contents/MacOS/ui_flutter_shell")
                    (:linux "linux/x64/release/bundle/ui_flutter_shell"))))
    (and relative (system-file (concatenate 'string "app/build/" relative)))))

(defun find-shell ()
  "The shell to start: *SHELL-EXECUTABLE*, else this machine's shell built in app/ (its
BUILT-SHELL-PATHNAME), else NIL."
  (or *shell-executable*
      (let ((built (built-shell-pathname)))
        (and built (uiop:file-exists-p built)))))

(defvar *url-opener* nil
  "NIL, or the program that opens a URL in the user's browser: a pathname (a file), a string (a
file, or without a directory a name looked up on PATH), or a list of such a program and its
leading arguments.")

(defun from-the-root (pathname)
  "PATHNAME, absolute: merged with *DEFAULT-PATHNAME-DEFAULTS*, and with the current directory
when those are relative too."
  (uiop:ensure-absolute-pathname
   pathname (uiop:ensure-absolute-pathname *default-pathname-defaults* #'uiop:getcwd)))

(defun find-url-opener ()
  "The command that opens the URL put after it, a list of strings: *URL-OPENER*, else this
system's own. A program given as a pathname is named from the root, so that it stays a file and
is no name looked up on PATH."
  (cond (*url-opener*
         (destructuring-bind (program &rest arguments) (uiop:ensure-list *url-opener*)
           (mapcar (lambda (word) (if (pathnamep word) (uiop:native-namestring word) word))
                   (cons (if (pathnamep program) (from-the-root program) program)
                         arguments))))
        ((uiop:os-windows-p) (list "rundll32.exe" "url.dll,FileProtocolHandler"))
        ((uiop:os-macosx-p) (list "open"))
        (t (list "xdg-open"))))

(defclass shell ()
  ((url :initarg :url :reader shell-url)
   (command :initarg :command :reader shell-command)
   (principal :initarg :principal :reader shell-principal)
   (process :initarg :process :reader shell-process))
  (:documentation "A shell LAUNCH-SHELL started: its URL, the command as started (a list of
strings), the principal and the handle of process-protocol. It does not know the token."))

(defclass opened-page (shell) ()
  (:documentation "What :TARGET :WEB returns. Its process is the opener's, which hands the URL
to the browser and ends by itself."))

(defmethod print-object ((shell shell) stream)
  (print-unreadable-object (shell stream :type t :identity t)
    (princ (shell-url shell) stream)))

(defun ascii-alphanumeric-p (character)
  (and (< (char-code character) 128) (alphanumericp character)))

(defun url-host-end (url start)
  "The end of the host at START of URL, a name or an address in brackets, or NIL when there is
none. A name is in ASCII: an internationalized one in its xn-- form."
  (if (eql start (position #\[ url :start start))
      (let ((end (position #\] url :start start)))
        (and end
             (find #\: url :start start :end end)
             (loop for index from (1+ start) below end
                   always (find (char url index) "0123456789abcdefABCDEF:."))
             (1+ end)))
      (let* ((end (or (position-if (lambda (character) (find character "/:")) url :start start)
                      (length url)))
             (name (subseq url start end)))
        (and (some #'ascii-alphanumeric-p name)
             (every (lambda (character)
                      (or (ascii-alphanumeric-p character) (find character "-._~")))
                    name)
             end))))

(defun url-text-p (text)
  "True when TEXT, the port and path of a URL, holds only characters of RFC 3986 that mean
nothing on a command line: no & and no ', which it allows, and % only before two hex digits."
  (loop with length = (length text)
        for index from 0 below length
        for character = (char text index)
        always (if (char= character #\%)
                   (and (< (+ index 2) length)
                        (digit-char-p (char text (+ index 1)) 16)
                        (digit-char-p (char text (+ index 2)) 16))
                   (or (ascii-alphanumeric-p character)
                       (find character "-._~!$()*+,;=:/")))))

(defun shell-url-p (url schemes)
  "True when URL is a string that begins with one of SCHEMES and has a host, with nothing after
it that could carry a credential (a query, a fragment, user info) or that a command line would
quote or expand. rundll32 hands on the rest of its command line as it stands, so a URL that
had to be quoted would not be the one it opens."
  (let* ((scheme (and (stringp url)
                      (find-if (lambda (scheme) (uiop:string-prefix-p scheme url)) schemes)))
         (end (and scheme (url-host-end url (length scheme)))))
    (and end
         (or (= end (length url)) (find (char url end) ":/"))
         (url-text-p (subseq url end)))))

(defun checked-shell-url (url schemes)
  (loop until (shell-url-p url schemes)
        do (setf url (restart-case (error 'shell-url-error :url url)
                       (use-value (other)
                         :report "Start the shell on another URL."
                         other))))
  url)

(defun shell-program (executable)
  "The command EXECUTABLE stands for as a list of strings, or NIL when its program is no
file. A relative one is named from the root: it was looked for from
*DEFAULT-PATHNAME-DEFAULTS*, and the process need not be there. Second value: what was looked
for."
  (destructuring-bind (&optional program &rest arguments) (uiop:ensure-list executable)
    (let ((file (file-designated program)))
      (values (and file
                   (cons (if (and (stringp program)
                                  (uiop:absolute-pathname-p (uiop:parse-native-namestring program)))
                             program
                             (uiop:native-namestring (from-the-root file)))
                         arguments))
              (or program "ui_flutter_shell")))))

(defun another-executable (name &key cause (target :desktop))
  "Signal that NAME is no program for TARGET. Returns the executable USE-VALUE gave."
  (restart-case (error 'shell-not-found :name name :cause cause :target target)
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
                         (another-executable (first program) :cause condition))))))))

(defun opener-command (executable)
  "The command EXECUTABLE, an opener of URLs, stands for as a list of strings, or NIL. Its
program may be a bare name, which process-protocol looks up on PATH: the system's own is one."
  (destructuring-bind (&optional program &rest arguments) (uiop:ensure-list executable)
    (if (and (stringp program)
             (plusp (length program))
             (notany (lambda (character) (find character "/\\:")) program))
        (cons program arguments)
        (values (shell-program executable)))))

(defun open-page (url executable)
  "Start the opener EXECUTABLE on URL and return an OPENED-PAGE. An opener that is not there or
does not start: SHELL-NOT-FOUND, restart USE-VALUE."
  (loop
    (let ((opener (opener-command executable))
          (cause nil))
      (when opener
        (let ((command (append opener (list url))))
          (handler-case
              (return
               (make-instance 'opened-page
                              :url url :command command :principal nil
                              ;; No :process-group: a browser the opener starts would be in it.
                              :process (process-protocol:launch
                                        command
                                        :input (uiop:null-device-pathname)
                                        :output (uiop:null-device-pathname)
                                        :error-output (uiop:null-device-pathname))))
            (process-protocol:process-error (condition) (setf cause condition)))))
      (setf executable
            (another-executable (or (first (uiop:ensure-list executable)) "url-opener")
                                :cause cause :target :web)))))

(defun launch-shell (url &key (target :desktop)
                           (executable (if (eq target :web) (find-url-opener) (find-shell)))
                           principal token (token-timeout 10))
  "Start the shell of TARGET on URL and return a SHELL.

TARGET :DESKTOP: the desktop shell, on the listener at URL (ws:// or wss://). EXECUTABLE: a
pathname, a string, or a list of a program and leading arguments. PRINCIPAL: the name the
shell says in its hello. The shell's output is discarded.

TARGET :WEB: the page at URL (http:// or https://, a SERVED-SHELL-URL) in the user's browser.
EXECUTABLE is the program that opens a URL, by default (FIND-URL-OPENER); its program may be a
name on PATH. It is given URL and nothing else, and ends by itself: STOP-SHELL closes no
browser. A page takes no TOKEN and no PRINCIPAL (SHELL-OPTION-ERROR, restart CONTINUE: open it
without): a run that authenticates asks on the page.

TOKEN: a string of one line, or a function of no arguments that returns one. It is written to
the shell's standard input and kept nowhere. A string is an argument of this call, so a
backtrace taken below it shows it, in this frame and in the caller's own. A function is called
once, in this thread, when the shell is there to read: pass one to keep the token out of every
frame's arguments.

Checked before anything starts, in this order: TARGET (SHELL-TARGET-NOT-BUILT), for :WEB that
there is no TOKEN and no PRINCIPAL, URL (SHELL-URL-ERROR, restart USE-VALUE), the program
(SHELL-NOT-FOUND, restart USE-VALUE), and that a string TOKEN is one line (a UI-FLUTTER-ERROR
that does not show it). After that, with the shell stopped again: a file that is no program
(SHELL-NOT-FOUND with its cause, restart USE-VALUE), what the function TOKEN returns is no such
string (the same UI-FLUTTER-ERROR), and a shell that does not read the token within
TOKEN-TIMEOUT seconds (SHELL-TOKEN-TIMEOUT)."
  (unless (member target '(:desktop :web))
    (error 'shell-target-not-built :target target))
  (when (eq target :web)
    ;; the conditions get the name of the option, never its value
    (when token
      (cerror "Open the page without the token."
              'shell-option-error :option :token :target target))
    (when principal
      (cerror "Open the page without the principal."
              'shell-option-error :option :principal :target target))
    (return-from launch-shell
      (open-page (checked-shell-url url '("http://" "https://")) executable)))
  (let ((url (checked-shell-url url '("ws://" "wss://")))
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

(defgeneric stop-shell (shell &key timeout)
  (:documentation "Stop SHELL and return its exit code. Idempotent. TIMEOUT: the seconds to wait
for the end, 5 by default.

A desktop shell is killed with its children; one still there after TIMEOUT is
process-protocol's PROCESS-TIMEOUT-ERROR. For the page of :TARGET :WEB nothing is killed, since
the opener may be the browser itself: an opener still there after TIMEOUT runs on, and the
value is NIL.")
  (:method ((shell shell) &key (timeout 5))
    (process-protocol:kill (shell-process shell) :force t :tree t)
    (process-protocol:wait (shell-process shell) :timeout timeout))
  (:method ((shell opened-page) &key (timeout 5))
    (shell-wait shell :timeout timeout)))
