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
  ((cause :initarg :cause :initform nil :reader shell-not-found-cause
          :documentation "What process-protocol signalled, or NIL when there is no file."))
  (:documentation "The shell of LAUNCH-SHELL is not there, or is there and is no program: then
CAUSE says why it did not start. NAME is the path given, else the place of this machine's build
(BUILT-SHELL-PATHNAME). Restart USE-VALUE: another executable.")
  (:report (lambda (condition stream)
             (format stream "There is no shell at ~A.~@[ It did not start: ~A~] Set *SHELL-EXECUTABLE* to one, or build it in a checkout (flutter build windows, macos or linux, in app/): the published package holds no build."
                     (tool-not-found-name condition)
                     (shell-not-found-cause condition)))))

;;; ---- The harness process ----

(define-condition harness-copy-error (ui-flutter-error)
  ((directory :initarg :directory :reader harness-copy-error-directory)
   (cause :initarg :cause :reader harness-copy-error-cause
          :documentation "What the file system signalled."))
  (:documentation "The copy of the harness START-HARNESS-PROCESS runs could not be made in
DIRECTORY, in the user's cache directory.")
  (:report (lambda (condition stream)
             (format stream "The conformance harness could not be copied to ~A: ~A Another cache directory is named with XDG_CACHE_HOME."
                     (uiop:native-namestring (harness-copy-error-directory condition))
                     (harness-copy-error-cause condition)))))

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
it and wait on. After a line that is no UTF-8 (LINE has U+FFFD for the bytes that are none)
nothing more is read of the process: a wait that goes on ends in HARNESS-PROCESS-DIED.")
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

(define-condition harness-request-unwritable (harness-error)
  ((cause :initarg :cause :reader harness-error-cause))
  (:documentation "What was to be sent to the process has no form as a line of JSON in UTF-8.
CAUSE says why. Nothing was written; the process serves on.")
  (:report (lambda (condition stream)
             (format stream "This cannot be written to the harness process: ~A"
                     (harness-error-cause condition)))))

(define-condition harness-not-stopped (harness-error)
  ((seconds :initarg :seconds :reader harness-error-seconds))
  (:documentation "The process, or a child of it that holds its output, is still there SECONDS
after it was killed. Restart CONTINUE: kill it again and wait as long again.")
  (:report (lambda (condition stream)
             (format stream "The harness process, or a child of it, is still there ~A second~:P after it was killed."
                     (harness-error-seconds condition)))))

;;; ---- The shell ----

(define-condition shell-url-error (ui-flutter-error)
  ((url :initarg :url :reader shell-url-error-url))
  (:documentation "URL is none a shell is started on. Restart USE-VALUE: another URL.")
  (:report "The URL of a shell is a string that begins with ws:// or wss:// (of a page, for the target :WEB: http:// or https://), names a host, has no query, no fragment and no user info (no ?, # or @), and is written in the ASCII characters of a URL: no space, no quote, no backslash, no & and no % but before two hex digits. A host in another script is given in its xn-- form."))

(define-condition shell-target-not-built (ui-flutter-error)
  ((target :initarg :target :reader shell-target-not-built-target))
  (:documentation "TARGET is no target LAUNCH-SHELL can start.")
  (:report (lambda (condition stream)
             (format stream "The target ~S is not built; :DESKTOP and :WEB are."
                     (shell-target-not-built-target condition)))))

(define-condition shell-token-error (ui-flutter-error)
  ()
  (:documentation "The token of LAUNCH-SHELL cannot travel as one line. Knows no more than
that: the token is not in it.")
  (:report "The token of a shell is a string of one line, or a function that returns one: it has no line end in it and can be written in UTF-8."))

(define-condition shell-token-timeout (ui-flutter-error)
  ((seconds :initarg :seconds :reader shell-token-timeout-seconds))
  (:documentation "The shell did not take its token from its standard input within SECONDS. It
was killed.")
  (:report (lambda (condition stream)
             (format stream "The shell did not read its token within ~A second~:P."
                     (shell-token-timeout-seconds condition)))))

(define-condition shell-option-error (ui-flutter-error)
  ((option :initarg :option :reader shell-option-error-option)
   (target :initarg :target :reader shell-option-error-target))
  (:documentation "TARGET takes no OPTION (:TOKEN, :PRINCIPAL or :EXECUTABLE): the page of a web
shell gets nothing but its URL. Knows the option's name and not its value. Restart CONTINUE:
launch without it.")
  (:report (lambda (condition stream)
             (format stream "The target ~S takes no ~S: ~A"
                     (shell-option-error-target condition)
                     (shell-option-error-option condition)
                     (if (eq :executable (shell-option-error-option condition))
                         "set process-protocol's *URL-OPENER* to the program that opens URLs."
                         "all it is given is a URL, which is no place for one.")))))

;;; ---- The web build ----

(define-condition web-build-error (ui-flutter-error)
  ((directory :initarg :directory :reader web-build-error-directory))
  (:documentation "DIRECTORY is no web build SERVE-SHELL serves as it is."))

(define-condition web-build-not-found (web-build-error) ()
  (:documentation "There is no build: DIRECTORY, what was given, is NIL, no directory, or holds no
index.html. Restart USE-VALUE: another directory.")
  (:report (lambda (condition stream)
             (format stream "There is no web build of the shell~@[ in ~A~]. Build it (flutter build web --release --no-web-resources-cdn, in app/), or set *WEB-BUILD*."
                     (web-build-error-directory condition)))))

(define-condition web-build-not-self-contained (web-build-error)
  ((problems :initarg :problems :reader web-build-not-self-contained-problems))
  (:documentation "The build in DIRECTORY is half a build, or one that asks a CDN. PROBLEMS: what
WEB-BUILD-PROBLEMS found. Restart CONTINUE: serve it anyway.")
  (:report (lambda (condition stream)
             (format stream "The web build in ~A is not self-contained (~{~A~^, ~}). Build it with flutter build web --release --no-web-resources-cdn."
                     (web-build-error-directory condition)
                     (web-build-not-self-contained-problems condition)))))

(define-condition asset-origin-error (ui-flutter-error)
  ((origin :initarg :origin :reader asset-origin-error-origin))
  (:documentation "ORIGIN, of the :ASSET-ORIGINS of SERVE-SHELL, is no origin: http:// or
https://, a host and, if need be, a port, with nothing after it. Or it is the URL of an asset
the endpoint declares, and does not begin with one. The report does not repeat it. Restart
CONTINUE: serve without it.")
  (:report "An asset origin is http:// or https:// with a host and, if need be, a port, and nothing after it; the URL of a declared asset begins with one."))
