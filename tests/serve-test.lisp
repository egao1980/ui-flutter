(in-package #:ui-flutter/tests)

;;; serve-shell: the web build and the wire of one endpoint on one port (cl-stack
;;; docs/capabilities/ui.md, "UFL web shell contract"). Real loopback sockets, port 0, and
;;; a small build the test makes; the built shell itself where it is there.

(defmacro with-small-site ((served port &rest keys) &body body)
  "BODY with the gallery's counter served from a small build: SERVED, and its PORT."
  (let ((run (gensym "RUN")) (endpoint (gensym "ENDPOINT")) (build (gensym "BUILD")))
    `(with-small-build (,build)
       (with-gallery-run (,run ,endpoint :counter)
         (ufl:with-served-shell (,served ,endpoint :build ,build ,@keys)
           (let ((,port (port-of ,served)))
             (declare (ignorable ,port))
             ,@body))))))

(defun same-directory-p (a b)
  (and a b (uiop:pathname-equal (truename (uiop:ensure-directory-pathname a))
                                (truename (uiop:ensure-directory-pathname b)))))

(defun attached-view (run url)
  "A wire view dialled to URL and its channel, once the view is connected and has a tree;
NIL and the channel when that did not happen."
  (let ((view (wire:make-wire-view))
        (channel (wws:wire-dial url)))
    (wire:wire-view-connect view channel)
    (values (and (run-until run (lambda ()
                                  (wire:wire-view-pump view)
                                  (and (eq :connected (wire:wire-view-link view))
                                       (wire:wire-view-tree view))))
                 view)
            channel)))

(deftest the-page-and-the-wire-on-one-port
  (with-small-build (build)
    (with-gallery-run (run endpoint :counter)
      (let ((served (ufl:serve-shell endpoint :build build)))
        (unwind-protect
             (let ((port (port-of served)))
               (ok (typep served 'ufl:served-shell))
               (ok (ufl:served-shell-running-p served) "it is started")
               (ok (plusp port) "port 0 became a real port")
               (ok (equal (format nil "http://127.0.0.1:~D/" port) (ufl:served-shell-url served)))
               (ok (equal (format nil "ws://127.0.0.1:~D/ws" port)
                          (ufl:served-shell-wire-url served)))
               (ok (equal (wws:wire-listener-url (ufl:served-shell-listener served))
                          (ufl:served-shell-wire-url served))
                   "the wire URL is the listener's")
               (ok (eq endpoint (wws:wire-listener-endpoint (ufl:served-shell-listener served))))
               (ok (same-directory-p build (ufl:served-shell-build served)))
               (let ((answer (http port "/")))
                 (ok (eql 200 (answer-status answer)))
                 (ok (equalp (small-build-octets "index.html") (answer-body answer))
                     "the page under /"))
               (ok (eql 426 (answer-status (http port "/ws")))
                   "the wire under /ws: a plain GET is told to upgrade")
               (multiple-value-bind (view channel)
                   (attached-view run (ufl:served-shell-wire-url served))
                 (unwind-protect
                      (progn
                        (ok view "a view that dials the wire URL attaches")
                        (ok (eql 1 (length (ui:ui-views run)))))
                   (wire:channel-close channel))))
          (ufl:stop-served-shell served))))))

(deftest the-files-of-the-build
  (with-small-site (served port)
    (loop for (name type) in '(("index.html" "text/html; charset=utf-8")
                               ("flutter_bootstrap.js" "text/javascript; charset=utf-8")
                               ("main.dart.js" "text/javascript; charset=utf-8")
                               ("version.json" "application/json; charset=utf-8")
                               ("manifest.json" "application/json; charset=utf-8")
                               ("canvaskit/canvaskit.wasm" "application/wasm")
                               ("canvaskit/chromium/canvaskit.wasm" "application/wasm")
                               ("icons/Icon-192.png" "image/png")
                               ("assets/FontManifest.json" "application/json; charset=utf-8")
                               ("assets/fonts/MaterialIcons-Regular.otf" nil))
          for answer = (http port (concatenate 'string "/" name))
          do (ok (eql 200 (answer-status answer)) name)
             (ok (equalp (small-build-octets name) (answer-body answer))
                 (format nil "~A: the octets of the file" name))
             (when type
               (ok (equal type (header answer "content-type")) (format nil "~A is ~A" name type))))
    (ok (equalp (small-build-octets "index.html") (answer-body (http port "/index.html?v=2")))
        "a query does not change the file")
    (ok (equal "text/html; charset=utf-8" (header (http port "/") "content-type")))))

(deftest what-a-browser-may-keep
  ;; No name of a Flutter build carries a hash of its content: the page, the loader, the
  ;; program, the renderer and the fonts (tree-shaken per build) change under the same
  ;; name, and a stale one beside a new one breaks the page. They are asked for again each
  ;; time (no-cache) and answered 304. Icons do not matter to the program.
  (with-small-site (served port)
    (loop for name in '("" "index.html" "flutter_bootstrap.js" "flutter_service_worker.js"
                        "version.json" "main.dart.js" "flutter.js" "manifest.json"
                        "canvaskit/canvaskit.js" "canvaskit/canvaskit.wasm"
                        "canvaskit/chromium/canvaskit.wasm"
                        "assets/FontManifest.json" "assets/fonts/MaterialIcons-Regular.otf")
          do (ok (equal "no-cache"
                        (header (http port (concatenate 'string "/" name)) "cache-control"))
                 (format nil "/~A is asked for again each time" name)))
    (loop for name in '("favicon.png" "icons/Icon-192.png")
          do (ok (equal "max-age=86400"
                        (header (http port (concatenate 'string "/" name)) "cache-control"))
                 (format nil "/~A may be kept for a day" name))))
  (loop for name in '("index.html" "flutter_bootstrap.js" "flutter_service_worker.js"
                      "version.json" "main.dart.js" "canvaskit/skwasm.wasm"
                      "assets/fonts/Roboto-Regular.ttf" "assets/AssetManifest.bin.json"
                      "assets/shaders/ink_sparkle.frag" "iconsx/a.png" "assets/favicon.png")
        do (ok (equal "no-cache" (ufl:shell-cache-control name)) name))
  (loop for name in '("favicon.png" "icons/Icon-512.png" "icons/Icon-maskable-192.png")
        do (ok (equal "max-age=86400" (ufl:shell-cache-control name)) name)))

(deftest validators-that-read-no-file
  (with-small-site (served port)
    (let* ((first (http port "/main.dart.js"))
           (etag (header first "etag")))
      (ok (and etag (uiop:string-prefix-p "W/\"" etag))
          "a weak ETag from the size and the time: the large files are not hashed per answer")
      (ok (header first "last-modified"))
      (ok (equal etag (header (http port "/main.dart.js") "etag")) "the same file, the same tag")
      (let ((again (http port "/main.dart.js"
                         :headers (list (format nil "If-None-Match: ~A" etag)))))
        (ok (eql 304 (answer-status again)) "asked again with the tag: not modified")
        (ok (zerop (length (answer-body again))))
        (ok (equal etag (header again "etag")))
        (ok (equal "no-cache" (header again "cache-control"))))
      (ok (eql 200 (answer-status (http port "/main.dart.js"
                                        :headers '("If-None-Match: W/\"0-0\""))))
          "another tag: the file"))))

(defun policy-directives (policy)
  "The directives of a Content-Security-Policy value: ((name source...) ...)."
  (loop for directive in (uiop:split-string policy :separator ";")
        for words = (remove "" (uiop:split-string directive :separator " ") :test #'string=)
        when words collect words))

(defun sources (directives name)
  (rest (assoc name directives :test #'string=)))

(defun same-set-p (a b)
  (and (subsetp a b :test #'string=) (subsetp b a :test #'string=)))

(deftest the-policy-of-the-page
  ;; What the page may load and whom it may ask: its own origin, which for a connection
  ;; includes the WebSocket of the same host and port. CanvasKit is WebAssembly, which a
  ;; script policy without 'wasm-unsafe-eval' does not compile; Flutter writes style
  ;; elements and attributes.
  (let ((directives (policy-directives ufl:*shell-content-security-policy*)))
    (ok (equal '("'self'") (sources directives "default-src")))
    (ok (same-set-p '("'self'" "'wasm-unsafe-eval'") (sources directives "script-src"))
        "scripts of the origin, and WebAssembly; no inline script, no eval")
    (ok (same-set-p '("'self'" "'unsafe-inline'") (sources directives "style-src")))
    (ok (equal '("'self'") (sources directives "connect-src"))
        "fetch and the WebSocket: the origin only")
    (ok (and (member "'self'" (sources directives "img-src") :test #'string=)
             (subsetp (sources directives "img-src") '("'self'" "data:" "blob:")
                      :test #'string=)))
    (ok (equal '("'none'") (sources directives "object-src")))
    (ok (equal '("'self'") (sources directives "base-uri")))
    (ok (equal '("'none'") (sources directives "form-action")))
    (ok (equal '("'none'") (sources directives "frame-ancestors")))
    (ok (loop for (nil . sources) in directives
              always (loop for source in sources
                           always (member source '("'self'" "'none'" "'wasm-unsafe-eval'"
                                                   "'unsafe-inline'" "data:" "blob:")
                                          :test #'string=)))
        "no directive names a host, a scheme with hosts behind it, or a wildcard")))

(deftest the-origins-of-the-assets
  ;; The page fetches an asset, so its origin is one of connect-src and of nothing else.
  (flet ((policy (port) (policy-directives (header (http port "/") "content-security-policy"))))
    (with-small-site (served port :asset-origins '("https://assets.example"
                                                   "http://127.0.0.1:8090" "http://[::1]:80"))
      (let ((directives (policy port))
            (default (policy-directives ufl:*shell-content-security-policy*)))
        (ok (equal '("'self'" "https://assets.example" "http://127.0.0.1:8090" "http://[::1]:80")
                   (sources directives "connect-src")))
        (ok (equal (remove "connect-src" default :key #'car :test #'string=)
                   (remove "connect-src" directives :key #'car :test #'string=))
            "every other directive is that of before")))
    (with-small-site (served port)
      (ok (equal '("'self'") (sources (policy port) "connect-src")) "without them: the origin"))
    (dolist (bad '("https://assets.example/" "https://assets.example/logo.png" "assets.example"
                   "https://*.example" "https:" "https://" "*" "ws://assets.example"
                   "https://assets.example; script-src *" "https://assets.example *"
                   "https://ada:s3cret@assets.example" "https://assets.example:"
                   "https://assets.example:8x" nil 7))
      (let ((seen nil))
        (handler-bind ((ufl:asset-origin-error
                         (lambda (condition) (setf seen condition) (continue condition))))
          (with-small-site (served port :asset-origins (list bad))
            (ok (equal '("'self'") (sources (policy port) "connect-src"))
                (format nil "~S is no origin; CONTINUE serves without it" bad))))
        (ok (and seen (equal bad (ufl:asset-origin-error-origin seen))))
        (ok (not (search "s3cret" (princ-to-string seen))) "the report does not repeat it")))))

(defun served-policy (assets &rest options)
  "The directives of the page's policy for an endpoint that declares ASSETS, served with
OPTIONS, and the assets the endpoint kept. What ui-wire or serve-shell refuses is left out."
  (handler-bind (((or wire:wire-asset-error ufl:asset-origin-error) #'continue))
    (with-small-build (build)
      (with-gallery-run (run endpoint :counter :assets assets)
        (let ((served (apply #'ufl:serve-shell endpoint :build build options)))
          (unwind-protect
               (values (policy-directives
                        (header (http (port-of served) "/") "content-security-policy"))
                       (wire:wire-endpoint-assets endpoint))
            (ufl:stop-served-shell served)))))))

(deftest the-origins-of-declared-assets
  ;; What the endpoint tells its views is what the page may fetch: nobody says it twice.
  (let ((assets '(("logo" . "https://assets.example/a/logo.png")
                  ("cup" . "HTTPS://Assets.example/cup.png")
                  ("local" . "http://127.0.0.1:8090/local.png")
                  ("six" . "http://[::1]:80/six.png")))
        (origins '("'self'" "https://assets.example" "http://127.0.0.1:8090" "http://[::1]:80")))
    (let ((directives (served-policy assets)))
      (ok (equal origins (sources directives "connect-src")) "each origin once, and no path")
      (ok (equal (remove "connect-src" (policy-directives ufl:*shell-content-security-policy*)
                         :key #'car :test #'string=)
                 (remove "connect-src" directives :key #'car :test #'string=))
          "every other directive is that of before"))
    (ok (equal (append origins '("https://more.example"))
               (sources (served-policy assets :asset-origins '("https://more.example"
                                                               "https://assets.example"))
                        "connect-src"))
        "those of :asset-origins are added")
    (ok (equal '("'self'") (sources (served-policy '()) "connect-src")) "no asset, no origin")))

(deftest a-declared-url-adds-no-directive
  (let ((default (policy-directives ufl:*shell-content-security-policy*))
        (kept 0))
    (dolist (url '("https://assets.example/a;script-src *" "https://assets.example/a; script-src *"
                   "https://assets.example/a,script-src *" "https://assets.example/'unsafe-inline'"
                   "https://assets.example/\"x\"" "https://assets.example/a b"
                   "https://assets.example;script-src/x" "https://assets.example;/x"
                   "https://assets.example,evil.example/x" "https://assets.example */x"
                   "https://assets.example'/x" "https://assets.example\"/x" "https://*.example/x"
                   "https://*/x" "https://assets.example:80;script-src/x"
                   "https://assets.example:*/x" "https://[::1];script-src/x"
                   "https://ada:s3cret@assets.example/x" "javascript://assets.example/x"
                   "data:text/html,x" "ftp://assets.example/x"))
      (testing url
        (multiple-value-bind (directives assets) (served-policy (list (cons "x" url)))
          (when assets (incf kept))
          (ok (member (sources directives "connect-src")
                      '(("'self'") ("'self'" "https://assets.example"))
                      :test #'equal)
              "at most the origin")
          (ok (equal (remove "connect-src" default :key #'car :test #'string=)
                     (remove "connect-src" directives :key #'car :test #'string=))
              "and no directive"))
        (ok (equal default (served-policy '() :asset-origins (list url)))
            "as an origin of its own it is refused")))
    (ok (plusp kept) "ui-wire takes some of them, so serve-shell was asked")))

(deftest the-headers-of-every-answer
  (with-small-site (served port)
    (let* ((etag (header (http port "/index.html") "etag"))
           (answers (list (list 200 (http port "/"))
                          (list 200 (http port "/main.dart.js"))
                          (list 200 (http port "/icons/Icon-192.png"))
                          (list 304 (http port "/index.html"
                                          :headers (list (format nil "If-None-Match: ~A" etag))))
                          (list 404 (http port "/nope.txt"))
                          (list 404 (http port "/../secret.txt"))
                          (list 405 (http port "/index.html" :method "POST"
                                                             :headers '("Content-Length: 0"))))))
      (loop for (status answer) in answers
            do (ok (eql status (answer-status answer)))
               (ok (equal ufl:*shell-content-security-policy*
                          (header answer "content-security-policy"))
                   (format nil "~D: the policy" status))
               (ok (equal "nosniff" (header answer "x-content-type-options"))
                   (format nil "~D: nosniff" status))
               (ok (equal "no-referrer" (header answer "referrer-policy"))
                   (format nil "~D: no referrer" status)))))
  (testing "the policy is the variable's value when serve-shell is called"
    (let ((ufl:*shell-content-security-policy* "default-src 'none'"))
      (with-small-site (served port)
        (ok (equal "default-src 'none'"
                   (header (http port "/") "content-security-policy")))))))

(defun call-with-file-held (pathname function)
  "Call FUNCTION while another process holds PATHNAME open and shares it with nobody, as a build
that writes it may. Windows only."
  (let ((holder (process:launch
                 (list "powershell.exe" "-NoProfile" "-NonInteractive" "-Command"
                       (format nil "$f = [IO.File]::Open('~A', 'Open', 'Read', 'None'); [Console]::Out.WriteLine('held'); [void][Console]::In.ReadLine(); $f.Close()"
                               (uiop:native-namestring pathname)))
                 :input :stream :output :stream :external-format :utf-8)))
    (unwind-protect
         (progn
           (loop for line = (read-line (process:stdout holder) nil)
                 while line
                 until (search "held" line)
                 finally (assert line () "The file could not be held open."))
           (funcall function))
      (close (process:stdin holder))
      (process:wait holder :timeout 30))))

(deftest a-file-that-cannot-be-read
  (if (not (uiop:os-windows-p))
      (skip "only Windows refuses to open a file another process holds")
      (with-small-site (served port)
        (let ((build (ufl:served-shell-build served))
              (large (make-array 200000 :element-type '(unsigned-byte 8) :initial-element 65)))
          ;; a file over 64 KiB is streamed: it is opened when the answer is written
          (write-octets (merge-pathnames "large.js" build) large)
          (loop for (name octets) in (list (list "flutter.js" (small-build-octets "flutter.js"))
                                           (list "large.js" large))
                for target = (concatenate 'string "/" name)
                do (testing name
                     (let ((answer (call-with-file-held (merge-pathnames name build)
                                                        (lambda () (http port target)))))
                       (ok (eql 500 (answer-status answer)))
                       (ok (equal ufl:*shell-content-security-policy*
                                  (header answer "content-security-policy"))
                           "the policy")
                       (ok (equal "nosniff" (header answer "x-content-type-options")) "nosniff")
                       (ok (equal "no-referrer" (header answer "referrer-policy"))
                           "no referrer")
                       (ok (equal "no-store" (header answer "cache-control")) "nobody keeps it")
                       (ok (equal "text/plain; charset=utf-8" (header answer "content-type")))
                       (ok (null (header answer "etag")))
                       (ok (equal "Internal Server Error" (answer-text answer))
                           "a fixed text: no name of the file, nothing of the condition"))
                     (let ((answer (http port target)))
                       (ok (eql 200 (answer-status answer)) "served once it can be read")
                       (ok (equalp octets (answer-body answer))))))))))

(defun leak-p (answer)
  "True when ANSWER holds the text of a file that is not served."
  (let ((text (answer-text answer)))
    (or (search *outside-marker* text) (search *hidden-marker* text))))

(deftest nothing-but-the-files-of-the-build
  ;; The static app is the listener's inner app: a path it refuses is a missing file, and
  ;; there is no app behind it to hand the raw path to.
  (with-small-site (served port)
    (dolist (target '("/../secret.txt" "/../../secret.txt" "/canvaskit/../../secret.txt"
                      "/%2e%2e/secret.txt" "/%2E%2E/secret.txt" "/.%2e/secret.txt"
                      "/..%2fsecret.txt" "/..%2Fsecret.txt" "/..%5csecret.txt"
                      "/..\\secret.txt" "/%252e%252e/secret.txt" "//secret.txt"
                      "/canvaskit/../index.html" "/./index.html" "/canvaskit/%2e%2e/index.html"
                      "/.hidden" "/%2ehidden" "/canvaskit/../.hidden"
                      "/index.html/" "/index.html%00" "/index.html." "/index.html%20"
                      "/index.html::$DATA" "/INDEX.HTML" "/C:/Windows/win.ini"
                      "/canvaskit" "/canvaskit/" "/assets/" "/icons"
                      "/nope.txt" "/ws/" "/ws/index.html"
                      "http://evil.example/index.html" "http://evil.example/../secret.txt"))
      (let ((answer (http port target)))
        (ok (eql 404 (answer-status answer)) (format nil "~A is not found" target))
        (ok (not (leak-p answer)) (format nil "~A: no octet of a file that is not served" target))
        (ok (null (header answer "etag")))
        (ok (null (header answer "location")) "no redirect, and no listing")))
    (ok (eql 200 (answer-status (http port "/index.html"))) "the site serves on")))

(deftest other-methods
  (with-small-site (served port)
    (let ((head (http port "/main.dart.js" :method "HEAD")))
      (ok (eql 200 (answer-status head)))
      (ok (zerop (length (answer-body head))) "HEAD: no body")
      (ok (equal (princ-to-string (length (small-build-octets "main.dart.js")))
                 (header head "content-length"))))
    (dolist (method '("POST" "PUT" "DELETE"))
      (let ((answer (http port "/index.html" :method method :headers '("Content-Length: 0"))))
        (ok (eql 405 (answer-status answer)) method)
        (ok (equal "GET, HEAD" (header answer "allow")))
        (ok (not (search "small" (answer-text answer))) "nothing of the file")))))

(deftest finding-the-build
  (with-small-build (build)
    (let ((ufl:*web-build* build))
      (ok (same-directory-p build (ufl:find-web-build)) "the variable's directory"))
    (let ((ufl:*web-build* (string-right-trim "/\\" (uiop:native-namestring build))))
      (ok (same-directory-p build (ufl:find-web-build)) "a string without the last slash")
      (ok (uiop:directory-pathname-p (ufl:find-web-build)) "a directory pathname"))
    (with-gallery-run (run endpoint :counter)
      (let ((ufl:*web-build* build))
        (ufl:with-served-shell (served endpoint)
          (ok (same-directory-p build (ufl:served-shell-build served))
              "serve-shell without :build serves the build found")
          (ok (eql 200 (answer-status (http (port-of served) "/"))))))))
  (let* ((ufl:*web-build* nil)
         (found (ufl:find-web-build)))
    (ok (or (null found)
            (and (same-directory-p found (repo-file "app/build/web/"))
                 (probe-file (merge-pathnames "index.html" found))))
        "without the variable: the build under the system when it has its page, else NIL")))

(deftest a-build-that-is-not-there
  (with-small-build (build)
    (with-gallery-run (run endpoint :counter)
      (let ((missing (merge-pathnames "nowhere/" build))
            (no-page (merge-pathnames "canvaskit/" build)))
        (ok (signals (setf *sink* (ufl:serve-shell endpoint :build missing))
                'ufl:web-build-not-found)
            "no such directory")
        (ok (signals (setf *sink* (ufl:serve-shell endpoint :build no-page))
                'ufl:web-build-not-found)
            "a directory without index.html")
        (let ((ufl:*web-build* missing))
          (ok (signals (setf *sink* (ufl:serve-shell endpoint)) 'ufl:web-build-not-found)
              "the variable's directory is checked too"))
        (let* ((seen '())
               (served (handler-bind ((ufl:web-build-not-found
                                        (lambda (condition)
                                          (push (ufl:web-build-error-directory condition) seen)
                                          (use-value (if (rest seen) build no-page)
                                                     condition))))
                         (ufl:serve-shell endpoint :build missing))))
          (unwind-protect
               (progn
                 (ok (equal (list missing no-page) (reverse seen))
                     "the directory given, then the one use-value gave: it is checked again")
                 (ok (same-directory-p build (ufl:served-shell-build served)))
                 (ok (eql 200 (answer-status (http (port-of served) "/")))))
            (ufl:stop-served-shell served))))))
  (ok (subtypep 'ufl:web-build-not-found 'ufl:web-build-error))
  (ok (subtypep 'ufl:web-build-error 'ufl:ui-flutter-error)))

(deftest a-build-that-is-not-self-contained
  (with-small-build (build)
    (ok (null (ufl:web-build-problems build)) "a build made with --no-web-resources-cdn"))
  (with-small-build (build :bootstrap *cdn-bootstrap-text*)
    (ok (equal '("useLocalCanvasKit") (ufl:web-build-problems build))
        "a default build: its configuration does not say to use the local CanvasKit")
    (with-gallery-run (run endpoint :counter)
      (ok (signals (setf *sink* (ufl:serve-shell endpoint :build build))
              'ufl:web-build-not-self-contained))
      (let* ((seen nil)
             (served (handler-bind ((ufl:web-build-not-self-contained
                                      (lambda (condition)
                                        (setf seen (list (ufl:web-build-error-directory condition)
                                                         (ufl:web-build-not-self-contained-problems
                                                          condition)))
                                        (continue condition))))
                       (ufl:serve-shell endpoint :build build))))
        (unwind-protect
             (progn
               (ok (same-directory-p build (first seen)))
               (ok (equal '("useLocalCanvasKit") (second seen)))
               (ok (eql 200 (answer-status (http (port-of served) "/")))
                   "continue serves it anyway"))
          (ufl:stop-served-shell served)))))
  (with-small-build (build :without '("canvaskit/canvaskit.wasm"))
    (ok (equal '("canvaskit/canvaskit.wasm") (ufl:web-build-problems build))
        "no CanvasKit beside the page"))
  (with-small-build (build :without '("main.dart.js" "flutter_bootstrap.js"))
    (ok (equal '("flutter_bootstrap.js" "main.dart.js") (ufl:web-build-problems build))
        "the files that are missing, in the order of the contract"))
  (with-small-build (build :without '("index.html") :bootstrap *cdn-bootstrap-text*)
    (with-gallery-run (run endpoint :counter)
      (ok (signals (setf *sink* (ufl:serve-shell endpoint :build build))
              'ufl:web-build-not-found)
          "no page comes before not self-contained")))
  (ok (subtypep 'ufl:web-build-not-self-contained 'ufl:web-build-error)))

(defun bootstrap-problems (local &optional (load "_flutter.loader.load();"))
  "WEB-BUILD-PROBLEMS of a small build whose bootstrap has the text LOCAL as the last member of
its configuration and LOAD after it."
  (with-small-build (build :bootstrap
                           (format nil "(()=>{var u=\"https://www.gstatic.com/flutter-canvaskit\",f=c=>c.canvasKitBaseUrl?c.canvasKitBaseUrl:u;})();~%_flutter.buildConfig = {\"engineRevision\":\"0\",~A};~%~A~%"
                                   local load))
    (ufl:web-build-problems build)))

(deftest a-bootstrap-that-asks-elsewhere
  (let ((local "\"useLocalCanvasKit\":true"))
    (ok (null (bootstrap-problems local)) "the loader's own code names the setting and the CDN")
    (testing "CanvasKit from an address of its own"
      (dolist (load '("_flutter.loader.load({config:{canvasKitBaseUrl:\"https://www.gstatic.com/flutter-canvaskit/0/\"}});"
                      "_flutter.loader.load({config: {renderer: 'canvaskit', \"canvasKitBaseUrl\" : '/elsewhere/'}});"
                      "const config = {}; config.canvasKitBaseUrl = base; _flutter.loader.load({config});"))
        (ok (member "canvasKitBaseUrl" (bootstrap-problems local load) :test #'equal) load)))
    (testing "another setting that names a host"
      (ok (equal '("https://fonts.example/s/")
                 (bootstrap-problems local "_flutter.loader.load({config:{fontFallbackBaseUrl:'https://fonts.example/s/'}});")))
      (ok (equal '("http://127.0.0.1:9/")
                 (bootstrap-problems local "_flutter.loader.load({config:{entrypointBaseUrl:\"http://127.0.0.1:9/\"}});"))))
    (testing "the flag in a comment says nothing"
      (dolist (comment '("// \"useLocalCanvasKit\":true" "/* \"useLocalCanvasKit\":true */"
                         "/* it's here:~% \"useLocalCanvasKit\":true */"))
        (ok (equal '("useLocalCanvasKit")
                   (bootstrap-problems "\"useLocalCanvasKit\":false" (format nil comment)))
            comment)))
    (testing "nor does an address in a comment"
      (ok (null (bootstrap-problems local (format nil "// canvasKitBaseUrl: \"https://cdn.example/\"~%_flutter.loader.load(); /* see https://docs.example/ */")))))
    (ok (null (bootstrap-problems "\"useLocalCanvasKit\" : true")) "blanks do not count")
    (ok (null (bootstrap-problems "\"note\":\"a \\\" // b\",\"useLocalCanvasKit\":true"))
        "two slashes in a string begin no comment")))

(deftest half-a-build
  (with-small-build (build :without '("flutter.js"))
    (ok (equal '("flutter.js") (ufl:web-build-problems build))))
  (let ((renderer '("canvaskit/canvaskit.wasm" "canvaskit/canvaskit.js"
                    "canvaskit/chromium/canvaskit.wasm" "canvaskit/chromium/canvaskit.js")))
    (with-small-build (build :without renderer)
      (ok (null (uiop:directory-exists-p (merge-pathnames "canvaskit/" build))))
      (ok (equal renderer (ufl:web-build-problems build)) "no directory canvaskit/ at all"))
    (with-small-build (build :without (cddr renderer))
      (ok (equal (cddr renderer) (ufl:web-build-problems build))
          "without the variant Chrome and Edge load"))))

(deftest stopping-what-is-served
  (with-small-build (build)
    (with-gallery-run (run endpoint :counter)
      (let* ((served (ufl:serve-shell endpoint :build build))
             (port (port-of served)))
        (multiple-value-bind (view channel)
            (attached-view run (ufl:served-shell-wire-url served))
          (unwind-protect
               (progn
                 (ok view)
                 (ok (serving-p port))
                 (ok (eq served (ufl:stop-served-shell served)) "stop returns what it stopped")
                 (ok (not (ufl:served-shell-running-p served)))
                 (ok (not (serving-p port)) "nothing listens on the port")
                 (ok (and view
                          (run-until run (lambda ()
                                           (wire:wire-view-pump view)
                                           (eq :away (wire:wire-view-link view)))))
                     "the view of the wire is away")
                 (ok (eq served (ufl:stop-served-shell served)) "stopped twice: quiet"))
            (wire:channel-close channel)
            (ufl:stop-served-shell served))))
      (let ((port nil))
        (ok (equal '(1 2)
                   (multiple-value-list
                    (ufl:with-served-shell (served endpoint :build build)
                      (setf port (port-of served))
                      (values 1 2))))
            "with-served-shell gives the values of its body")
        (ok (not (serving-p port)) "and stops at the end")
        (catch 'out
          (ufl:with-served-shell (served endpoint :build build)
            (setf port (port-of served))
            (throw 'out nil)))
        (ok (not (serving-p port)) "also when the body is left")))))

(deftest the-listener-of-the-wire-decides
  ;; Who may dial, and what a listener off loopback needs, are the rules of ui-wire/ws:
  ;; serve-shell passes its options on and adds none.
  (with-small-build (build)
    (with-gallery-run (run endpoint :counter)
      (ok (signals (setf *sink* (ufl:serve-shell endpoint :build build
                                                          :hosts '("shell.example")))
              'wws:wire-listener-open)
          "known by a name off loopback, in front of an endpoint that takes any hello")
      (ufl:with-served-shell (served endpoint :build build)
        (let ((port (port-of served)))
          (ok (eql 101 (handshake-status port)) "no Origin: not a browser")
          (ok (eql 101 (handshake-status port :origin (format nil "http://127.0.0.1:~D" port)))
              "the page this listener served")
          (ok (eql 403 (handshake-status port :origin "http://evil.example"))
              "another page")))
      (ufl:with-served-shell (served endpoint :build build :origins '("http://shell.example"))
        (ok (eql 101 (handshake-status (port-of served) :origin "http://shell.example"))
            ":origins is the listener's"))
      (let ((accepted '()))
        (ufl:with-served-shell (served endpoint :build build
                                                :on-accept (lambda (connection)
                                                             (push connection accepted)))
          (ok (eql 101 (handshake-status (port-of served))))
          (ok (run-until run (lambda () accepted) :timeout 5) ":on-accept is the listener's")))))
  (with-small-build (build)
    (with-gallery-run (run endpoint :counter :authenticate (constantly nil))
      (ufl:with-served-shell (served endpoint :build build
                                              :hosts '("shell.example" "127.0.0.1"))
        (ok (equal '("shell.example" "127.0.0.1")
                   (wws:wire-listener-hosts (ufl:served-shell-listener served)))
            "an endpoint that authenticates may be known by other names")
        (ok (eql 200 (answer-status (http (port-of served) "/"))))))))

(deftest a-shell-with-credentials-off-loopback-needs-tls
  ;; ui-wire#16. The listener is bound to loopback here and known by another name, as behind a
  ;; proxy, so that nothing listens on the network.
  (with-small-build (build)
    (with-gallery-run (run endpoint :counter :credentials (wire:make-credential-store))
      (let ((hosts '("shell.example" "127.0.0.1")) (told '()))
        (ok (signals (setf *sink* (ufl:serve-shell endpoint :build build :hosts hosts))
                     'wws:wire-listener-cleartext)
            "the page would get its token in clear")
        (handler-bind ((wws:wire-listener-cleartext
                         (lambda (condition)
                           (push (wws:wire-listener-cleartext-hosts condition) told)
                           (continue condition))))
          (ufl:with-served-shell (served endpoint :build build :hosts hosts)
            (ok (eql 200 (answer-status (http (port-of served) "/")))
                "CONTINUE, for a proxy that ends TLS, serves it")))
        (ok (equal '(("shell.example")) told))))
    (with-gallery-run (run endpoint :counter :credentials (wire:make-credential-store))
      (ufl:with-served-shell (served endpoint :build build)
        (ok (ufl:served-shell-running-p served) "on loopback nothing is signalled")))))

(deftest the-url-of-a-wildcard-bind
  ;; Listeners that are never started: on a wildcard address Windows asks its user about the
  ;; firewall. The URLs are composed of the host and the port asked for.
  (with-small-build (build)
    (with-gallery-run (run endpoint :counter :authenticate (constantly nil))
      (loop for (host authority) in '(("0.0.0.0" "127.0.0.1:7000") ("::" "[::1]:7000")
                                      ("127.0.0.1" "127.0.0.1:7000") ("::1" "[::1]:7000")
                                      ("10.0.0.0" "10.0.0.0:7000")
                                      ("shell.example" "shell.example:7000"))
            for served = (make-instance 'ufl:served-shell
                                        :build build
                                        :listener (wws:make-wire-listener
                                                   endpoint :host host :port 7000
                                                   :hosts '("localhost" "127.0.0.1")))
            do (testing host
                 (ok (equal (format nil "http://~A/" authority) (ufl:served-shell-url served)))
                 (ok (equal (format nil "ws://~A/ws" authority)
                            (ufl:served-shell-wire-url served))))))))

(deftest the-built-shell
  ;; The real build, where there is one: made with --no-web-resources-cdn, carrying its
  ;; font, and served whole, the large files too.
  (let ((build (ufl:find-web-build)))
    (if (null build)
        (skip "no web build of the shell: run flutter build web --release --no-web-resources-cdn in app/, or set ui-flutter:*web-build*")
        (with-gallery-run (run endpoint :counter)
          (ok (null (ufl:web-build-problems build)) "it is self-contained")
          (ufl:with-served-shell (served endpoint :build build)
            (let ((port (port-of served)))
              (loop for (name type) in '(("index.html" "text/html; charset=utf-8")
                                         ("flutter_bootstrap.js" "text/javascript; charset=utf-8")
                                         ("main.dart.js" "text/javascript; charset=utf-8")
                                         ("canvaskit/canvaskit.wasm" "application/wasm")
                                         ("canvaskit/chromium/canvaskit.wasm" "application/wasm")
                                         ("assets/FontManifest.json"
                                          "application/json; charset=utf-8")
                                         ("assets/fonts/Roboto-Regular.ttf" nil))
                    for answer = (http port (concatenate 'string "/" name))
                    do (ok (eql 200 (answer-status answer)) name)
                       (ok (equalp (raw-octets (merge-pathnames name build)) (answer-body answer))
                           (format nil "~A: every octet of the file" name))
                       (ok (equal "no-cache" (header answer "cache-control")))
                       (ok (uiop:string-prefix-p "W/\"" (or (header answer "etag") "")))
                       (when type (ok (equal type (header answer "content-type")))))
              (ok (search "Roboto" (answer-text (http port "/assets/FontManifest.json")))
                  "the font of the shell is an asset of the build")))))))
