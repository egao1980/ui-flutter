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

(defun script-code (text)
  "TEXT, a script, without its comments and without the blanks outside its strings. It knows no
regular expressions: a quote in one hides what is after it up to the end of the line."
  (with-output-to-string (code)
    (loop with end = (length text) and quote = nil and index = 0
          while (< index end)
          do (let ((character (char text index))
                   (next (if (< (1+ index) end) (char text (1+ index)) #\Space)))
               (cond (quote
                      (write-char character code)
                      (cond ((char= character #\\)
                             (write-char next code)
                             (incf index))
                            ((or (char= character quote)
                                 (and (char= character #\Newline) (char/= quote #\`)))
                             (setf quote nil))))
                     ((and (char= character #\/) (char= next #\/))
                      (setf index (or (position #\Newline text :start index) end)))
                     ((and (char= character #\/) (char= next #\*))
                      (setf index (1+ (or (search "*/" text :start2 (+ index 2)) end))))
                     ((member character '(#\Space #\Tab #\Newline #\Return)))
                     (t (when (find character "\"'`") (setf quote character))
                        (write-char character code)))
               (incf index)))))

(defun sets-property-p (name code)
  "True when CODE, of SCRIPT-CODE, has NAME as a member of an object or assigns to it; to read
it, as the loader does, is neither."
  (loop for start = (search name code) then (search name code :start2 (1+ start))
        while start
        thereis (let* ((before (string-right-trim "\"'" (subseq code (max 0 (- start 2)) start)))
                       (end (+ start (length name)))
                       (after (string-left-trim "\"']" (subseq code end (min (+ end 4)
                                                                             (length code))))))
                  (or (uiop:string-suffix-p before "{")
                      (uiop:string-suffix-p before ",")
                      (and (uiop:string-prefix-p "=" after)
                           (not (uiop:string-prefix-p "==" after)))))))

(defun addresses-named (code)
  "The http: and https: URLs in CODE, of SCRIPT-CODE, from the build's configuration on. The
loader before it names the CDN in every build."
  (let ((from (search "_flutter.buildConfig=" code)))
    (when from
      (loop for start = (search "http" code :start2 from :test #'char-equal)
            while start
            when (or (eql start (search "http://" code :start2 start :test #'char-equal))
                     (eql start (search "https://" code :start2 start :test #'char-equal)))
              collect (subseq code start
                              (position-if (lambda (character) (find character "\"'`")) code
                                           :start start))
            do (setf from (+ start (length "http")))))))

(defun web-build-problems (directory)
  "What keeps the build in DIRECTORY from being self-contained, a list of strings, NIL for
none: the files that are missing; \"useLocalCanvasKit\" when the loader is not told to take
CanvasKit from the build (flutter build web without --no-web-resources-cdn);
\"canvasKitBaseUrl\" when flutter_bootstrap.js sets where CanvasKit comes from; and each http:
or https: URL it names from the build's configuration on.

A look at the text, outside comments, that finds the usual mistakes. The proof that a page
asks no other host is the requests it makes."
  (let* ((directory (directory-designated directory))
         (bootstrap (web-build-file directory "flutter_bootstrap.js"))
         ;; Latin-1 decodes any octets, and the text looked for is ASCII.
         (code (and bootstrap
                    (script-code (uiop:read-file-string bootstrap :external-format :latin-1)))))
    (append (remove-if (lambda (name) (web-build-file directory name))
                       '("flutter_bootstrap.js" "main.dart.js" "flutter.js"
                         "canvaskit/canvaskit.wasm" "canvaskit/canvaskit.js"
                         ;; the variant Chrome and Edge load
                         "canvaskit/chromium/canvaskit.wasm" "canvaskit/chromium/canvaskit.js"))
            (when code
              (append (unless (search "\"useLocalCanvasKit\":true" code)
                        (list "useLocalCanvasKit"))
                      (when (sets-property-p "canvasKitBaseUrl" code)
                        (list "canvasKitBaseUrl"))
                      (addresses-named code))))))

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

(defun url-origin (url)
  "The origin of URL, scheme, host and port in lower case, when it is http:// or https://
with a host, at most a port, and then nothing or a path; else NIL. What it returns has no
character that ends a source or a directive of a Content-Security-Policy."
  (let* ((scheme (and (stringp url)
                      (find-if (lambda (scheme)
                                 (let ((end (mismatch scheme url :test #'char-equal)))
                                   (or (null end) (= end (length scheme)))))
                               '("http://" "https://"))))
         (host-end (and scheme (url-host-end url (length scheme))))
         (end (and host-end (or (position #\/ url :start host-end) (length url)))))
    (and end
         (or (= host-end end)
             (and (char= #\: (char url host-end))
                  (< (1+ host-end) end)
                  (every (lambda (character) (find character "0123456789"))
                         (subseq url (1+ host-end) end))))
         (string-downcase (subseq url 0 end)))))

(defun checked-asset-origins (endpoint origins)
  "The origins of the assets ENDPOINT declares and ORIGINS, each once. ASSET-ORIGIN-ERROR for
a URL that has none and for one of ORIGINS that is more or less than an origin; CONTINUE
leaves it out."
  (flet ((checked (value origin)
           (if origin
               (list origin)
               (cerror "Serve without this origin." 'asset-origin-error :origin value))))
    (remove-duplicates
     (append (loop for (nil . url) in (ui-wire:wire-endpoint-assets endpoint)
                   append (checked url (url-origin url)))
             (loop for value in origins
                   for origin = (url-origin value)
                   append (checked value (and origin (string-equal origin value) origin))))
     :test #'string= :from-end t)))

(defun policy-with-origins (policy origins)
  "The Content-Security-Policy POLICY with ORIGINS among the sources of its connect-src: the
page fetches an asset. A policy without a connect-src is left as it is."
  (format nil "~{~A~^;~}"
          (loop for directive in (uiop:split-string policy :separator ";")
                for name = (string-left-trim " " directive)
                collect (if (uiop:string-prefix-p "connect-src " name)
                            (format nil "~A~{ ~A~}" directive origins)
                            directive))))

(defun failed-answer (request condition)
  "The answer when a file could not be read, such as one a build is writing. CONDITION goes to
whoever runs the server, as a warning; the client gets a fixed text."
  (declare (ignore request))
  (warn "A file of the web shell could not be served: ~A" condition)
  (list 500
        (list :content-type "text/plain; charset=utf-8" :cache-control "no-store")
        (list "Internal Server Error")))

(defun web-build-app (build asset-origins)
  "The Clack app of the files of BUILD, a checked directory, with the headers of every answer,
that of a failure too. The page may fetch from ASSET-ORIGINS, checked ones."
  (middleware-backend-clack:clack-app
   (middleware-protocol:make-handler
    '(middleware-headers:response-headers-handler middleware-protocol:error-handler
      middleware-backend-clack:clack-handler)
    :app (middleware-static:static-files-app build :cache-control #'shell-cache-control
                                                   :etag :stat)
    :error-function #'failed-answer
    :response-headers (list :content-security-policy
                            (policy-with-origins *shell-content-security-policy* asset-origins)
                            :x-content-type-options "nosniff"
                            :referrer-policy "no-referrer"))))

;;; ---- Serving ----

(defclass served-shell ()
  ((listener :initarg :listener :reader served-shell-listener)
   (build :initarg :build :reader served-shell-build))
  (:documentation "What SERVE-SHELL started: the listener of ui-wire/ws, and the directory whose
files it serves beside the wire."))

(defun served-shell-wire-url (served)
  "The URL of the wire, ws://HOST:PORT/ws. For a listener on every address of the machine
(0.0.0.0 or ::) HOST is the loopback address, since nobody can dial the other; the wire is
opened to it when the listener's HOSTS name it."
  (let ((url (ui-wire.ws:wire-listener-url (served-shell-listener served))))
    (loop for (every-address loopback) in '(("ws://0.0.0.0:" "ws://127.0.0.1:")
                                            ("ws://[::]:" "ws://[::1]:"))
          when (uiop:string-prefix-p every-address url)
            return (concatenate 'string loopback (subseq url (length every-address)))
          finally (return url))))

(defun served-shell-url (served)
  "The URL of the page, http://HOST:PORT/: the wire's with another scheme and no path."
  (let ((wire (served-shell-wire-url served)))
    (format nil "http~A" (subseq wire (length "ws") (- (length wire) (length "ws"))))))

(defun served-shell-running-p (served)
  "True while SERVED listens."
  (ui-wire.ws:wire-listener-running-p (served-shell-listener served)))

(defun serve-shell (endpoint &rest options &key (build (find-web-build)) asset-origins
                                             host port hosts origins on-accept backend)
  "Serve the web build in BUILD under / and the wire of ENDPOINT under /ws, on one port, and
return a started SERVED-SHELL. The page may fetch from its own origin and from those of the
assets ENDPOINT declares; ASSET-ORIGINS are more, such as \"https://assets.example\". Whoever
can ask for the page can read these origins in its policy, before any sign-in. A server on
another origin also has to allow the page's (CORS). The other keys are those of
UI-WIRE.WS:MAKE-WIRE-LISTENER, with its defaults (HOST \"127.0.0.1\", PORT 0: any free one).

Checked in this order: BUILD is a directory with an index.html (WEB-BUILD-NOT-FOUND, restart
USE-VALUE), it is self-contained (WEB-BUILD-NOT-SELF-CONTAINED, restart CONTINUE), each
declared asset has an origin and each of ASSET-ORIGINS is one (ASSET-ORIGIN-ERROR, restart
CONTINUE), then what the listener checks and the bind, whose conditions pass through: off
loopback UI-WIRE.WS:WIRE-LISTENER-OPEN for an endpoint that authenticates nobody, and
WIRE-LISTENER-CLEARTEXT for one with a credential store, since this server has no TLS (both
with the restart CONTINUE). Nothing is left listening when this does not return."
  (declare (ignore host port hosts origins on-accept backend))
  (let* ((build (checked-web-build build))
         (asset-origins (checked-asset-origins endpoint asset-origins))
         ;; The listener tells an option not given from NIL, so it gets the ones given. The
         ;; page looks for its wire under /ws and nowhere else.
         (listener (apply #'ui-wire.ws:make-wire-listener endpoint
                          :app (web-build-app build asset-origins) :path "/ws"
                          (uiop:remove-plist-keys '(:build :asset-origins) options)))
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
