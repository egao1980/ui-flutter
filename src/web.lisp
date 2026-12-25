(in-package #:ui-flutter)

;;; The web shell: the built page and the wire of one endpoint on one origin and one port.
;;; The files are middleware-static's, the three headers middleware-headers', the listener is
;;; ui-wire/ws's.

;;; ---- The build ----

(defvar *web-build* nil
  "NIL, or the directory of the web build SERVE-SHELL serves: a pathname or a string.")

(defun web-build-file (directory name)
  "The file NAME of the build in DIRECTORY, a directory pathname or NIL; NIL when it is not there."
  (and directory (uiop:file-exists-p (uiop:subpathname directory name))))

(defun find-web-build ()
  "The directory of the web build: *WEB-BUILD* when it is not NIL (not checked), else the one
built in app/ when it has its page, else NIL."
  (if *web-build*
      ;; What names no directory is handed on as it is: SERVE-SHELL's condition shows it.
      (or (directory-designated *web-build*) *web-build*)
      (let ((built (system-file "app/build/web/")))
        (and (web-build-file built "index.html") built))))

(defun web-build-problems (directory)
  "What keeps the build in DIRECTORY from being self-contained, a list of strings, NIL for
none: the files that are missing, and \"useLocalCanvasKit\" when the loader is not told to take
CanvasKit from the build (flutter build web without --no-web-resources-cdn)."
  (let* ((directory (directory-designated directory))
         (missing (remove-if (lambda (name) (web-build-file directory name))
                             '("flutter_bootstrap.js" "main.dart.js" "canvaskit/canvaskit.wasm")))
         (bootstrap (web-build-file directory "flutter_bootstrap.js"))
         ;; Latin-1 decodes any octets, and the text looked for is ASCII.
         (local (and bootstrap
                     (search "\"useLocalCanvasKit\":true"
                             (uiop:read-file-string bootstrap :external-format :latin-1)))))
    (if (and bootstrap (not local))
        (append missing (list "useLocalCanvasKit"))
        missing)))

(defun checked-web-build (build)
  "The directory of BUILD, absolute, once it is there with its page and self-contained."
  (loop
    (let ((directory (directory-designated build)))
      (when (web-build-file directory "index.html")
        ;; absolute: the threads of the server have other defaults
        (setf build (uiop:directory-exists-p directory))
        (return))
      (setf build (restart-case (error 'web-build-not-found :directory build)
                    (use-value (other)
                      :report "Serve the build in another directory."
                      other)))))
  (let ((problems (web-build-problems build)))
    (when problems
      (cerror "Serve it anyway." 'web-build-not-self-contained
              :directory build :problems problems)))
  build)

;;; ---- The files ----

(defun shell-cache-control (name)
  "The Cache-Control of the file NAME of a build (root-relative, / between its parts). No name
of a Flutter build carries a hash of the content, so a browser asks again for each file each
time; only the icons may be a day old."
  (if (or (string= name "favicon.png") (uiop:string-prefix-p "icons/" name))
      "max-age=86400"
      "no-cache"))

(defvar *shell-content-security-policy*
  "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'none'"
  "The Content-Security-Policy of the files, read when SERVE-SHELL is called. 'wasm-unsafe-eval'
is for CanvasKit, 'unsafe-inline' for the style elements the engine writes; connect-src 'self'
takes in the WebSocket of the same host and port.")

(defun failed-answer (request condition)
  "The answer when a file could not be read, such as one a build is writing. CONDITION goes to
whoever runs the server, as a warning; the client gets a fixed text."
  (declare (ignore request))
  (warn "A file of the web shell could not be served: ~A" condition)
  (list 500
        (list :content-type "text/plain; charset=utf-8" :cache-control "no-store")
        (list "Internal Server Error")))

(defun web-build-app (build)
  "The Clack app of the files of BUILD, a checked directory, with the headers of every answer,
that of a failure too."
  (middleware-backend-clack:clack-app
   (middleware-protocol:make-handler
    '(middleware-headers:response-headers-handler middleware-protocol:error-handler
      middleware-backend-clack:clack-handler)
    :app (middleware-static:static-files-app build :cache-control #'shell-cache-control
                                                   :etag :stat)
    :error-function #'failed-answer
    :response-headers (list :content-security-policy *shell-content-security-policy*
                            :x-content-type-options "nosniff"
                            :referrer-policy "no-referrer"))))

;;; ---- Serving ----

(defclass served-shell ()
  ((listener :initarg :listener :reader served-shell-listener)
   (build :initarg :build :reader served-shell-build))
  (:documentation "What SERVE-SHELL started: the listener of ui-wire/ws, and the directory whose
files it serves beside the wire."))

(defun served-shell-wire-url (served)
  "The URL of the wire, ws://HOST:PORT/ws."
  (ui-wire.ws:wire-listener-url (served-shell-listener served)))

(defun served-shell-url (served)
  "The URL of the page, http://HOST:PORT/: the wire's with another scheme and no path."
  (let ((wire (served-shell-wire-url served)))
    (format nil "http~A" (subseq wire (length "ws") (- (length wire) (length "ws"))))))

(defun served-shell-running-p (served)
  "True while SERVED listens."
  (ui-wire.ws:wire-listener-running-p (served-shell-listener served)))

(defun serve-shell (endpoint &rest options &key (build (find-web-build))
                                             host port hosts origins on-accept backend)
  "Serve the web build in BUILD under / and the wire of ENDPOINT under /ws, on one port, and
return a started SERVED-SHELL. The other keys are those of UI-WIRE.WS:MAKE-WIRE-LISTENER, with
its defaults (HOST \"127.0.0.1\", PORT 0: any free one).

Checked in this order: BUILD is a directory with an index.html (WEB-BUILD-NOT-FOUND, restart
USE-VALUE), it is self-contained (WEB-BUILD-NOT-SELF-CONTAINED, restart CONTINUE), then what
the listener checks and the bind, whose conditions pass through. Nothing is left listening
when this does not return."
  (declare (ignore host port hosts origins on-accept backend))
  (let* ((build (checked-web-build build))
         ;; The listener tells an option not given from NIL, so it gets the ones given. The
         ;; page looks for its wire under /ws and nowhere else.
         (listener (apply #'ui-wire.ws:make-wire-listener endpoint
                          :app (web-build-app build) :path "/ws"
                          (uiop:remove-plist-key :build options)))
         (served nil))
    (unwind-protect
         (progn (ui-wire.ws:start-wire-listener listener)
                (setf served (make-instance 'served-shell :listener listener :build build)))
      (unless served (ui-wire.ws:stop-wire-listener listener)))))

(defun stop-served-shell (served)
  "Stop listening; each attached view is away. Idempotent. Returns SERVED."
  (ui-wire.ws:stop-wire-listener (served-shell-listener served))
  served)

(defmacro with-served-shell ((var endpoint &rest keys) &body body)
  "BODY with VAR bound to (SERVE-SHELL ENDPOINT KEYS...), stopped on every way out. The values
of BODY."
  `(let ((,var (serve-shell ,endpoint ,@keys)))
     (unwind-protect (progn ,@body)
       (stop-served-shell ,var))))
