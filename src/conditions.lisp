(in-package #:ui-flutter)

;;; Every condition of the system. No report, slot or restart holds the token of a shell,
;;; and the report of SHELL-URL-ERROR does not show the URL: a credential may ride in it.

(define-condition ui-flutter-error (error)
  ()
  (:documentation "Base of the errors of ui-flutter."))

;;; ---- Programs that are not there ----

(define-condition tool-not-found (ui-flutter-error)
  ((name :initarg :name :reader tool-not-found-name))
  (:documentation "A program is not there. NAME is what was looked for: the path given, else
the name of the tool.")
  (:report (lambda (condition stream)
             (format stream "There is no program ~A." (tool-not-found-name condition)))))

(define-condition dart-not-found (tool-not-found)
  ()
  (:documentation "START-HARNESS-PROCESS has no dart. Restart USE-VALUE: the path of one.")
  (:report (lambda (condition stream)
             (format stream "There is no dart at ~A. Set *FLUTTER-ROOT* (or FLUTTER_ROOT), or give :DART."
                     (tool-not-found-name condition)))))

(define-condition shell-not-found (tool-not-found)
  ()
  (:documentation "The program of LAUNCH-SHELL is not there. Restart USE-VALUE: another
executable.")
  (:report (lambda (condition stream)
             (format stream "There is no shell at ~A. Build it (flutter build windows, in app/), or set *SHELL-EXECUTABLE*."
                     (tool-not-found-name condition)))))

;;; ---- Golden sessions ----

(define-condition golden-session-unknown (ui-flutter-error)
  ((name :initarg :name :reader golden-session-unknown-name))
  (:documentation "NAME is no golden session. Restart USE-VALUE: another name.")
  (:report (lambda (condition stream)
             (format stream "~S is no golden session (see GOLDEN-SESSION-NAMES)."
                     (golden-session-unknown-name condition)))))

;;; ---- The harness process ----

(define-condition harness-error (ui-flutter-error)
  ((process :initarg :process :reader harness-error-process))
  (:documentation "Something went wrong with the harness process PROCESS."))

(define-condition harness-process-died (harness-error)
  ((exit-code :initarg :exit-code :reader harness-error-exit-code)
   (stderr :initarg :stderr :reader harness-error-stderr))
  (:documentation "The process ended while an answer, or its ready, was awaited.")
  (:report (lambda (condition stream)
             (format stream "The harness process ended with exit code ~A.~@[ It wrote:~%~A~]"
                     (harness-error-exit-code condition)
                     (let ((text (harness-error-stderr condition)))
                       (and (plusp (length text)) text))))))

(define-condition harness-malformed-line (harness-error)
  ((line :initarg :line :reader harness-error-line))
  (:documentation "A line of the process that is none of the protocol. Restart CONTINUE: drop
it and wait on.")
  (:report (lambda (condition stream)
             (format stream "The harness process wrote a line that is no protocol: ~S"
                     (harness-error-line condition)))))

(define-condition harness-timeout (harness-error)
  ((seconds :initarg :seconds :reader harness-error-seconds))
  (:documentation "No answer, or no ready, in time. Restart CONTINUE: wait as long again.")
  (:report (lambda (condition stream)
             (format stream "The harness process said nothing for ~A second~:P."
                     (harness-error-seconds condition)))))

(define-condition harness-refused (harness-error)
  ((text :initarg :text :reader harness-error-text))
  (:documentation "The process answered that a request failed, or speaks another protocol.")
  (:report (lambda (condition stream)
             (format stream "The harness process refused: ~A" (harness-error-text condition)))))

;;; ---- The shell ----

(define-condition shell-url-error (ui-flutter-error)
  ((url :initarg :url :reader shell-url-error-url))
  (:documentation "URL is none a shell is started on. Restart USE-VALUE: another URL.")
  (:report "The URL of a shell is a string that begins with ws:// or wss:// and has no query, no fragment and no user info (no ?, # or @)."))

(define-condition shell-target-not-built (ui-flutter-error)
  ((target :initarg :target :reader shell-target-not-built-target))
  (:documentation "TARGET is no target LAUNCH-SHELL can start.")
  (:report (lambda (condition stream)
             (format stream "The target ~S is not built; :DESKTOP is."
                     (shell-target-not-built-target condition)))))

(define-condition shell-token-error (ui-flutter-error)
  ()
  (:documentation "The token of LAUNCH-SHELL cannot travel as one line. Knows no more than
that: the token is not in it.")
  (:report "The token of a shell is a string of one line: it has no line end in it."))
