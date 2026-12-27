(defpackage #:ui-flutter/tests
  (:use #:cl #:rove)
  (:import-from #:rove-fixtures #:deffixture #:with-fixtures #:yield)
  (:local-nicknames (#:ufl #:ui-flutter)
                    (#:wire #:ui-wire) (#:conf #:ui-wire.conformance) (#:wws #:ui-wire.ws)
                    (#:ui #:ui-protocol) (#:gallery #:stack-ui-gallery)
                    (#:headless #:stack-ui-headless)
                    (#:json #:json-protocol) (#:yaml #:yaml-protocol)
                    (#:crypto #:crypto-protocol) (#:process #:process-protocol)
                    (#:encoding #:encoding-protocol) (#:bt #:bordeaux-threads)
                    (#:browser #:stack-browser)))
(in-package #:ui-flutter/tests)

;;; The contract of the Lisp side of slice UFL (cl-stack docs/capabilities/ui.md, "UFL Lisp
;;; side contract (`ui-flutter` 0.1.0)"). Only exported names of ui-flutter and of the
;;; libraries below it are used. Where the contract is about a process the test starts a
;;; real one: a fresh image of this Lisp that loads a stand-in (tests/stand-in/), or, when
;;; the toolchain is on the machine, `dart` and `flutter` themselves. Every wait is
;;; bounded, and every process a test starts is gone when the test returns.

(defvar *sink* nil
  "Where a form under SIGNALS puts its value, so the compiler keeps the call.")

;;; ---- Files of the repository ----

(defun repo-file (relative)
  "The pathname of RELATIVE under the root of the repository."
  (asdf:system-relative-pathname "ui-flutter" relative))

(defun file-octets (pathname)
  "The bytes of PATHNAME with every carriage return left out: a checkout may have turned
the line ends, the files are LF in the repository."
  (with-open-file (in pathname :element-type '(unsigned-byte 8))
    (let ((octets (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence octets in)
      (remove 13 octets))))

(defun file-text (pathname)
  "The text of PATHNAME, UTF-8, with every carriage return left out."
  (remove #\Return (uiop:read-file-string pathname :external-format :utf-8)))

(defun raw-octets (pathname)
  "The bytes of PATHNAME as they are, line ends included."
  (with-open-file (in pathname :element-type '(unsigned-byte 8))
    (let ((octets (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence octets in)
      octets)))

(defun file-json (pathname)
  (json:decode (file-text pathname)))

(defun sha256 (pathname)
  "The SHA-256 of FILE-OCTETS of PATHNAME, 64 lower-case hex digits."
  (format nil "~(~{~2,'0x~}~)" (coerce (crypto:digest (file-octets pathname) :algorithm :sha256)
                                      'list)))

;;; ---- JSON trees, as json-protocol decodes them ----

(defun member-of (object name &optional default)
  "The value of the member NAME of the JSON object OBJECT, or DEFAULT."
  (let ((member (assoc name (json:json-members object) :test #'string=)))
    (if member (cdr member) default)))

(defun member-names (object)
  (mapcar #'car (json:json-members object)))

(defun items (array)
  "The elements of a JSON array as a list; none for a null or a missing one."
  (if (vectorp array) (coerce array 'list) '()))

(defun same-json-p (a b)
  "True when A and B are the same JSON, whatever Lisp objects hold them and whatever the
order of the members of their objects."
  (flet ((canonical (tree) (json:encode (json:decode (json:encode tree)))))
    (string= (canonical a) (canonical b))))

(defun without-states (session)
  "SESSION, a decoded golden session, without its state steps and without its setup."
  (list (cons "name" (member-of session "name"))
        (cons "end" (member-of session "end"))
        (cons "steps" (remove-if (lambda (step) (member "state" (member-names step)
                                                         :test #'string=))
                                 (member-of session "steps")))))

;;; ---- The conformance scripts ----

(defparameter *view-scripts*
  '("away-outbox" "connecting-drop" "end" "fire-ack" "gap-resync" "held-set" "hello"
    "link-detached" "new-run" "no-echo" "refused-version" "reports" "return-replay"
    "tree-then-ops" "unknown-message")
  "The 15 scripts of ui-wire's suite for a view end.")

(defun copied-script (name)
  "The pathname of the copy of the view script NAME in packages/ui_wire."
  (repo-file (format nil "packages/ui_wire/test/conformance/view/~A.json" name)))

(defun installed-conformance-file (relative)
  "The pathname of RELATIVE (protocol.json, view/NAME.json) in the suite of the ui-wire
that is loaded."
  (asdf:system-relative-pathname "ui-wire/conformance"
                                 (format nil "tests/conformance/~A" relative)))

;;; ---- The golden sessions ----

(defparameter *golden-names*
  '(:counter :form :todo :browser :windows :clock :unlabelled :catalog :vocabulary :selection)
  "The sessions of the contract, in order.")

(defun committed-session (name)
  "The decoded golden session NAME as it is in the repository."
  (file-json (ufl:golden-session-pathname name)))

(defun session-frames (session)
  "The frames the run sent in SESSION, in order."
  (loop for step in (items (member-of session "steps"))
        for message = (member-of step "send")
        when (and message (equal (member-of message "type") "frame"))
          collect message))

(defstruct (recorded (:constructor make-recorded (class)))
  "What the golden sessions show of a node class: its wire name, every prop name a create
or a set of a node of the class carries, and whether a node of the class got a child."
  class (props '()) (parent-p nil))

(defun recorded-classes (sessions)
  "A hash table from the wire name of each class SESSIONS create to its RECORDED."
  (let ((table (make-hash-table :test 'equal)))
    (flet ((entry (class)
             (or (gethash class table) (setf (gethash class table) (make-recorded class)))))
      (dolist (session sessions table)
        (let ((classes (make-hash-table)))
          (dolist (frame (session-frames session))
            (dolist (op (items (member-of frame "ops")))
              (let ((kind (elt op 0)))
                (cond ((string= kind "create")
                       (setf (gethash (elt op 1) classes) (elt op 2))
                       (loop with props = (elt op 3)
                             for i from 0 below (length props) by 2
                             do (pushnew (elt props i) (recorded-props (entry (elt op 2)))
                                         :test #'string=)))
                      ((string= kind "set")
                       (pushnew (elt op 2)
                                (recorded-props (entry (gethash (elt op 1) classes)))
                                :test #'string=))
                      ((and (string= kind "insert") (gethash (elt op 1) classes))
                       (setf (recorded-parent-p (entry (gethash (elt op 1) classes)))
                             t)))))))))))

;;; ---- The toolchain, and the stand-ins ----

(defmacro with-toolchain ((dart &optional flutter) &body body)
  "BODY with DART (and FLUTTER) bound to the programs of the toolchain. Where the machine
has none the test is skipped, and says why."
  `(let ((,dart (ufl:find-dart))
         ,@(and flutter `((,flutter (ufl:find-flutter)))))
     (declare (ignorable ,dart))
     (if (and ,dart ,@(and flutter (list flutter)))
         (progn ,@body)
         (skip ,(format nil "the Dart toolchain is not on this machine: neither FLUTTER_ROOT nor PATH leads to dart~:[~; and flutter~]"
                        flutter)))))

(defun stand-in-command (script &rest arguments)
  "The command that runs the stand-in SCRIPT (tests/stand-in/SCRIPT.lisp) with ARGUMENTS
in a fresh image of this Lisp, or NIL where there is no way to (the stand-ins are
written for SBCL)."
  (let ((lisp #+sbcl (process:fresh-image-command) #-sbcl nil))
    (and lisp
         (append lisp
                 (list "--load"
                       (uiop:native-namestring
                        (repo-file (format nil "tests/stand-in/~A.lisp" script)))
                       "--end-toplevel-options")
                 arguments))))

(defmacro with-stand-in ((command script &rest arguments) &body body)
  "BODY with COMMAND bound to the command of the stand-in SCRIPT. Where this Lisp cannot
start a fresh image of itself the test is skipped, and says why."
  `(let ((,command (stand-in-command ,script ,@arguments)))
     (if ,command
         (progn ,@body)
         (skip "no fresh image of this Lisp to run the stand-in in (process-protocol:fresh-image-command, SBCL)"))))

(deffixture shell-record ()
  "The pathname of an empty file the stand-in shell writes its record to."
  (let ((record (uiop:with-temporary-file (:pathname pathname :keep t
                                           :prefix "ui-flutter-shell" :type "txt")
                  pathname)))
    (yield record)
    (uiop:delete-file-if-exists record)))

(defun record-lines (record)
  "The lines of the record the stand-in shell wrote."
  (uiop:read-file-lines record :external-format :utf-8))

(defun lines-of (prefix lines)
  "The texts of the LINES that begin with PREFIX, without it."
  (loop for line in lines
        when (and (>= (length line) (length prefix))
                  (string= prefix line :end2 (length prefix)))
          collect (subseq line (length prefix))))

(defun seconds (thunk)
  "The value of THUNK and the seconds it took."
  (let* ((start (get-internal-real-time))
         (value (funcall thunk)))
    (values value (/ (- (get-internal-real-time) start) internal-time-units-per-second))))

(defun within (seconds thunk)
  "The value of THUNK, run on a thread of its own; the condition when it signalled an error;
:HUNG when it did not come back within SECONDS."
  (let* ((done (bt:make-semaphore))
         (value :hung)
         (thread (bt:make-thread
                  (lambda ()
                    (let ((got (handler-case (funcall thunk)
                                 (error (condition) condition))))
                      (setf value got)
                      (bt:signal-semaphore done)))
                  :name "ui-flutter/tests within")))
    (if (bt:wait-on-semaphore done :timeout seconds)
        (bt:join-thread thread)
        (bt:destroy-thread thread))
    value))

;;; ---- The web shell (cl-stack docs/capabilities/ui.md, "UFL web shell contract") ----
;;; A small build made by the test, raw requests on a real socket, a gallery run in this
;;; thread, and the built page in a headless browser driven over CDP.

(defparameter *outside-marker* "outside-the-build-7c1d"
  "The text of the file beside the small build: no answer may hold it.")

(defparameter *hidden-marker* "hidden-in-the-build-52ae"
  "The text of the dot-file in the small build: no answer may hold it.")

(defparameter *bootstrap-text*
  (format nil "(()=>{var u=\"https://www.gstatic.com/flutter-canvaskit\";})();~%_flutter.buildConfig = {\"engineRevision\":\"0\",\"builds\":[{\"compileTarget\":\"dart2js\",\"renderer\":\"canvaskit\",\"mainJsPath\":\"main.dart.js\"}],\"useLocalCanvasKit\":true};~%_flutter.loader.load();~%")
  "flutter_bootstrap.js of a build made with --no-web-resources-cdn, in small: the loader's
code names the CDN in every build, the build's configuration says to use the local files.")

(defparameter *cdn-bootstrap-text*
  (format nil "(()=>{var u=\"https://www.gstatic.com/flutter-canvaskit\";})();~%_flutter.buildConfig = {\"engineRevision\":\"0\",\"builds\":[{\"compileTarget\":\"dart2js\",\"renderer\":\"canvaskit\",\"mainJsPath\":\"main.dart.js\"}]};~%_flutter.loader.load();~%")
  "flutter_bootstrap.js of a default build: CanvasKit comes from the CDN.")

(defun ascii-octets (text)
  (map '(vector (unsigned-byte 8)) #'char-code text))

(defun octets-text (octets &key (start 0) end)
  (map 'string #'code-char (subseq octets start end)))

(defun small-build-files (bootstrap)
  "(name . text) of every file of the small build, names relative to it."
  `(("index.html" . "<!DOCTYPE html><html><head><base href=\"/\"><title>small</title></head><body><script src=\"flutter_bootstrap.js\" async></script></body></html>")
    ("flutter_bootstrap.js" . ,bootstrap)
    ("flutter_service_worker.js" . "'use strict';")
    ("flutter.js" . "(()=>{})();")
    ("main.dart.js" . "(function dartProgram(){})();")
    ("version.json" . "{\"app_name\":\"small\",\"version\":\"0.2.0\"}")
    ("manifest.json" . "{\"name\":\"small\"}")
    ("favicon.png" . "not really a png")
    ("icons/Icon-192.png" . "not really a png either")
    ("canvaskit/canvaskit.js" . "export default function(){}")
    ("canvaskit/canvaskit.wasm" . "not really wasm")
    ("canvaskit/chromium/canvaskit.js" . "export default function(){}")
    ("canvaskit/chromium/canvaskit.wasm" . "not really wasm, chromium")
    ("assets/FontManifest.json" . "[]")
    ("assets/fonts/MaterialIcons-Regular.otf" . "not really a font")
    (".hidden" . ,*hidden-marker*)))

(defun write-octets (pathname octets)
  (ensure-directories-exist pathname)
  (with-open-file (out pathname :direction :output :element-type '(unsigned-byte 8)
                                :if-exists :supersede)
    (write-sequence octets out))
  pathname)

(defun call-with-cache-home (function)
  (let ((home (merge-pathnames (format nil "ui-flutter-cache-~36R/"
                                       (random (expt 36 10) (make-random-state t)))
                               (uiop:temporary-directory)))
        (before (uiop:getenv "XDG_CACHE_HOME")))
    (ensure-directories-exist home)
    (setf home (truename home))
    (unwind-protect
         (progn (setf (uiop:getenv "XDG_CACHE_HOME") (uiop:native-namestring home))
           (funcall function home))
      ;; an empty one is none, by the rule of XDG
      (setf (uiop:getenv "XDG_CACHE_HOME") (or before ""))
      (uiop:delete-directory-tree
       home :validate (lambda (directory)
                        (uiop:subpathp directory (truename (uiop:temporary-directory))))
       :if-does-not-exist :ignore))))

(defmacro with-cache-home ((home) &body body)
  "BODY with XDG_CACHE_HOME naming HOME, a new empty directory that is removed at the end."
  `(call-with-cache-home (lambda (,home) (declare (ignorable ,home)) ,@body)))

(defun directory-files (directory)
  "(name . octets) of every file under DIRECTORY, names relative to it, sorted."
  (let ((files '()))
    (labels ((walk (directory prefix)
               (dolist (file (uiop:directory-files directory))
                 (push (cons (concatenate 'string prefix (file-namestring file))
                             (raw-octets file))
                       files))
               (dolist (sub (uiop:subdirectories directory))
                 (walk sub (format nil "~A~A/" prefix
                                   (first (last (pathname-directory sub))))))))
      (walk directory ""))
    (sort files #'string< :key #'car)))

(defun make-small-build (&key (bootstrap *bootstrap-text*) without)
  "A new temporary directory BASE holding web/, a small web build, and secret.txt beside
it. WITHOUT: names of files left out. Returns the build's directory and BASE."
  (let* ((base (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "ui-flutter-serve-~36R"
                                         (random (expt 36 10) (make-random-state t)))
                                 (uiop:temporary-directory))))
         (build (merge-pathnames "web/" base)))
    (loop for (name . text) in (small-build-files bootstrap)
          unless (member name without :test #'string=)
            do (write-octets (merge-pathnames name build) (ascii-octets text)))
    (write-octets (merge-pathnames "secret.txt" base) (ascii-octets *outside-marker*))
    (values (truename build) (truename base))))

(defun call-with-small-build (function &rest options)
  (multiple-value-bind (build base) (apply #'make-small-build options)
    (unwind-protect (funcall function build)
      (uiop:delete-directory-tree
       base :validate (lambda (directory)
                        (uiop:subpathp directory (truename (uiop:temporary-directory))))
       :if-does-not-exist :ignore))))

(defmacro with-small-build ((build &rest options) &body body)
  "BODY with BUILD the directory of a small web build, removed at the end. OPTIONS:
:BOOTSTRAP, the text of flutter_bootstrap.js; :WITHOUT, names of files left out."
  `(call-with-small-build (lambda (,build) ,@body) ,@options))

(defun small-build-octets (name)
  "The octets of the file NAME of the small build."
  (ascii-octets (cdr (assoc name (small-build-files *bootstrap-text*) :test #'string=))))

;;; A gallery program on a headless run. A run belongs to the thread that made it: the
;;; test makes it, steps it and stops it.

(defun call-with-gallery-run (program function &rest endpoint-options)
  (let* ((run (headless:make-headless-ui (gallery:gallery-program program)))
         (endpoint (apply #'wire:make-wire-endpoint run endpoint-options)))
    (unwind-protect (funcall function run endpoint)
      (ui:ui-stop run))))

(defmacro with-gallery-run ((run endpoint program &rest endpoint-options) &body body)
  "BODY with the gallery's PROGRAM on a headless RUN behind ENDPOINT, stopped at the end."
  `(call-with-gallery-run ,program (lambda (,run ,endpoint)
                                     (declare (ignorable ,run ,endpoint))
                                     ,@body)
                          ,@endpoint-options))

(defun run-until (run predicate &key (timeout 20))
  "Step RUN until PREDICATE is true: its value, or NIL after TIMEOUT seconds."
  (loop with deadline = (+ (get-internal-real-time)
                           (* timeout internal-time-units-per-second))
        do (headless:ui-step run)
           (let ((value (funcall predicate)))
             (when value (return value)))
           (when (> (get-internal-real-time) deadline) (return nil))
           (sleep 0.01)))

;;; One raw HTTP/1.1 request on a connection of its own: the request line goes out as
;;; written, which no client library does for a path with dots in it.

(defstruct answer status headers body)

(defun crlf-lines (&rest lines)
  (format nil "~{~A~C~C~}~C~C"
          (loop for line in lines append (list line #\Return #\Newline))
          #\Return #\Newline))

(defun read-to-end (stream)
  (let ((buffer (make-array 65536 :element-type '(unsigned-byte 8)))
        (parts '()))
    (loop for n = (read-sequence buffer stream)
          do (push (subseq buffer 0 n) parts)
          while (= n (length buffer)))
    (apply #'concatenate '(vector (unsigned-byte 8)) (nreverse parts))))

(defun call-with-socket (port function)
  (let ((stream (io-socket:socket-connect "127.0.0.1" port :connect-timeout 10
                                                           :read-timeout 30
                                                           :write-timeout 10)))
    (unwind-protect (funcall function stream)
      (close stream))))

(defun dechunk (octets)
  (let ((parts '()) (at 0))
    (loop
      (let* ((eol (search #(13 10) octets :start2 at))
             (size (and eol (parse-integer (octets-text octets :start at :end eol)
                                           :radix 16 :junk-allowed t))))
        (when (or (null size) (zerop size)) (return))
        (push (subseq octets (+ eol 2) (+ eol 2 size)) parts)
        (setf at (+ eol 2 size 2))))
    (apply #'concatenate '(vector (unsigned-byte 8)) (nreverse parts))))

(defun parse-answer (octets)
  (let* ((end (search #(13 10 13 10) octets))
         (head (uiop:split-string (remove #\Return (octets-text octets :end end))
                                  :separator '(#\Newline)))
         (headers (loop for line in (rest head)
                        for colon = (position #\: line)
                        when colon
                          collect (cons (string-downcase (subseq line 0 colon))
                                        (string-trim " " (subseq line (1+ colon))))))
         (body (subseq octets (+ end 4))))
    (make-answer :status (parse-integer (first head) :start 9 :end 12)
                 :headers headers
                 :body (if (search "chunked" (or (cdr (assoc "transfer-encoding" headers
                                                             :test #'string=))
                                                 ""))
                           (dechunk body)
                           body))))

(defun http (port target &key (method "GET") headers (host (format nil "127.0.0.1:~D" port)))
  "The ANSWER to one request for TARGET, sent as written, to 127.0.0.1:PORT. HEADERS:
header lines."
  (parse-answer
   (call-with-socket
    port
    (lambda (stream)
      (write-sequence (ascii-octets (apply #'crlf-lines
                                           (format nil "~A ~A HTTP/1.1" method target)
                                           (format nil "Host: ~A" host)
                                           "Connection: close"
                                           headers))
                      stream)
      (finish-output stream)
      (read-to-end stream)))))

(defun header (answer name)
  "The value of the header NAME, lower case, of ANSWER, or NIL."
  (cdr (assoc name (answer-headers answer) :test #'string=)))

(defun answer-text (answer)
  (octets-text (answer-body answer)))

(defun handshake-status (port &key origin (path "/ws"))
  "The status a WebSocket handshake for PATH gets, as a page of ORIGIN sends it. Only the
status line is read: after a 101 the server says no more."
  (call-with-socket
   port
   (lambda (stream)
     (write-sequence
      (ascii-octets (apply #'crlf-lines
                           (format nil "GET ~A HTTP/1.1" path)
                           (format nil "Host: 127.0.0.1:~D" port)
                           "Upgrade: websocket"
                           "Connection: Upgrade"
                           "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ=="
                           "Sec-WebSocket-Version: 13"
                           "Sec-WebSocket-Protocol: ui-wire.1"
                           (and origin (list (format nil "Origin: ~A" origin)))))
      stream)
     (finish-output stream)
     (let ((line (make-array 12 :element-type '(unsigned-byte 8))))
       (read-sequence line stream)
       (parse-integer (octets-text line) :start 9 :end 12)))))

(defun port-of (served)
  (wws:wire-listener-port (ufl:served-shell-listener served)))

(defun serving-p (port)
  "True when something accepts a connection on 127.0.0.1:PORT."
  (handler-case (call-with-socket port (constantly t))
    (error () nil)))

;;; The built page in a browser. Chrome, Chromium and Edge speak CDP; browser-protocol
;;; starts the one it is given, headless and with a profile of its own, and stops it.

(defun installed-browsers ()
  "The browsers of this machine that browser-protocol can drive, one per program name:
what FIND-BROWSER-EXECUTABLE finds first, then every candidate path that is there."
  (let ((names '()) (found '()))
    (dolist (candidate (cons (browser:find-browser-executable)
                             browser:*browser-executable-candidates*))
      (let ((file (and candidate (probe-file candidate))))
        (when (and file (not (member (pathname-name file) names :test #'string-equal)))
          (push (pathname-name file) names)
          (push file found))))
    (nreverse found)))

(defmacro with-installed-browsers ((browsers) &body body)
  "BODY with BROWSERS, the installed ones. Without one the test is skipped, and says why."
  `(let ((,browsers (installed-browsers)))
     (if (null ,browsers)
         (skip "no Chrome, Chromium or Edge on this machine (browser-protocol finds none)")
         (progn ,@body))))

(defmacro with-page-prerequisites ((build browsers) &body body)
  "BODY with BUILD, the web build of the shell, and BROWSERS, the installed ones. Without
either the test is skipped, and says why."
  `(let ((,build (ufl:find-web-build)))
     (declare (ignorable ,build))
     (if (null ,build)
         (skip "no web build of the shell: run flutter build web --release --no-web-resources-cdn in app/, or set ui-flutter:*web-build*")
         (with-installed-browsers (,browsers) ,@body))))

(defstruct page
  browser executable run endpoint served
  (requests '())                        ; every URL the page asked for, newest first
  (console '())                         ; (kind text): console calls and log entries
  (exceptions '()))                     ; uncaught exceptions, their texts

(defvar *last-browser-process* nil
  "The process of the browser the last CALL-WITH-PAGE started.")

(defvar *last-browser-profile* nil
  "The profile directory of that browser.")

(defun watch-page (page)
  "Collect what the page asks for, what it logs and what it throws."
  (let ((b (page-browser page)))
    (browser:cdp-call b "Network.enable")
    (browser:cdp-call b "Runtime.enable")
    (browser:cdp-call b "Log.enable")
    (browser:on-cdp-event b "Network.requestWillBeSent"
                          (lambda (params)
                            (push (gethash "url" (gethash "request" params))
                                  (page-requests page))))
    (browser:on-cdp-event b "Network.webSocketCreated"
                          (lambda (params)
                            (push (gethash "url" params) (page-requests page))))
    (browser:on-cdp-event b "Runtime.consoleAPICalled"
                          (lambda (params)
                            (push (list (gethash "type" params)
                                        (format nil "~{~A~^ ~}"
                                                (map 'list
                                                     (lambda (argument)
                                                       (or (gethash "value" argument)
                                                           (gethash "description" argument)))
                                                     (gethash "args" params))))
                                  (page-console page))))
    (browser:on-cdp-event b "Log.entryAdded"
                          (lambda (params)
                            (let ((entry (gethash "entry" params)))
                              (push (list (gethash "level" entry) (gethash "text" entry))
                                    (page-console page)))))
    (browser:on-cdp-event b "Runtime.exceptionThrown"
                          (lambda (params)
                            (let* ((details (gethash "exceptionDetails" params))
                                   (exception (gethash "exception" details)))
                              (push (format nil "~A~@[ ~A~]" (gethash "text" details)
                                            (and exception (gethash "description" exception)))
                                    (page-exceptions page)))))))

(defun call-with-served-page (served run endpoint executable function)
  "Call FUNCTION with a PAGE: the page of SERVED, behind which is ENDPOINT of RUN, open in the
browser EXECUTABLE, headless, which is closed at the end."
  (browser:with-browser (b :executable executable :timeout 30)
    (setf *last-browser-process* (browser:chrome-browser-process b)
          *last-browser-profile* (browser:chrome-browser-profile b))
    (let ((page (make-page :browser b :executable executable :run run
                           :endpoint endpoint :served served)))
      (watch-page page)
      (browser:navigate b (ufl:served-shell-url served))
      (funcall function page))))

(defun call-with-page (program executable function &rest endpoint-options)
  "Call FUNCTION with a PAGE: the gallery's PROGRAM on a run of this thread, served with
SERVE-SHELL, and the served page open in the browser EXECUTABLE, headless. At the end the
browser is closed, the listener stopped and the run stopped, whatever FUNCTION did."
  (apply #'call-with-gallery-run program
         (lambda (run endpoint)
           (ufl:with-served-shell (served endpoint)
             (call-with-served-page served run endpoint executable function)))
         endpoint-options))

(defun page-until (page predicate &key (timeout 30))
  "Step the run of PAGE until PREDICATE is true: its value, or NIL after TIMEOUT seconds."
  (run-until (page-run page) predicate :timeout timeout))

(defun page-js (page expression)
  (browser:eval-js (page-browser page) expression))

(defun page-attached-p (page)
  "True once the run of PAGE has a view and its connection is attached."
  (and (ui:ui-views (page-run page))
       (some (lambda (connection) (eq :attached (wire:wire-connection-state connection)))
             (wire:wire-endpoint-connections (page-endpoint page)))))

(defun enable-semantics (page)
  "Make Flutter build its semantics tree in the DOM: the engine puts a placeholder button
in the document (flt-semantics-placeholder, 'Enable accessibility') and builds the tree
when it is clicked. True once that was done."
  (and (page-until page (lambda ()
                          (page-js page "!!document.querySelector('flt-semantics-placeholder')")))
       (page-js page "document.querySelector('flt-semantics-placeholder').click(); true")))

(defun page-text (page)
  "The text of the semantics tree of PAGE: what the page shows, in tree order."
  (page-js page "(document.querySelector('flt-semantics-host') || {textContent: ''}).textContent"))

(defun page-shows (page text &key (timeout 30))
  "True once the semantics tree of PAGE holds TEXT."
  (page-until page (lambda () (and (search text (page-text page)) t)) :timeout timeout))

(defun node-centre (page selector label)
  "The centre (x y), in CSS pixels, of the semantics node under SELECTOR whose text or
aria-label is LABEL, or NIL."
  (let ((centre (page-js page (format nil "(() => { const e = [...document.querySelectorAll('flt-semantics-host ' + ~S)].find(e => e.textContent.trim() === ~S || e.getAttribute('aria-label') === ~S); if (!e) return null; const r = e.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()"
                                      selector label label))))
    (and (vectorp centre) (coerce centre 'list))))

(defun tap (page selector label)
  "A mouse click, through CDP's input, at the centre of the semantics node LABEL under
SELECTOR, once it is there. The centre, or NIL when the node did not show."
  (let ((centre (page-until page (lambda () (node-centre page selector label)))))
    (when centre
      (destructuring-bind (x y) centre
        (loop for (type button count) in '(("mouseMoved" "none" 0)
                                           ("mousePressed" "left" 1)
                                           ("mouseReleased" "left" 1))
              do (browser:cdp-call (page-browser page) "Input.dispatchMouseEvent"
                                   (list :type type :x x :y y :button button
                                         :click-count count)))))
    centre))

(defun focused-label (page)
  "The aria-label of the element of PAGE that has the focus, or \"\"."
  (page-js page "document.activeElement ? (document.activeElement.getAttribute('aria-label') || '') : ''"))

(defun type-into (page label text)
  "Click the text field LABEL of PAGE and, once it takes text, type TEXT. True when the field
took the focus and was made ready."
  (and (tap page "input" label)
       (page-until page (lambda () (equal label (focused-label page))))
       ;; Flutter sets the field up after it has the focus, its font with the rest, and empties
       ;; it then: what is typed before that is lost.
       (page-until page (lambda ()
                          (eq t (page-js page "document.activeElement.style.fontSize !== ''"))))
       (progn (browser:cdp-call (page-browser page) "Input.insertText" (list :text text))
         t)))

(defun page-origin (page)
  "The origin of PAGE with a slash after it: the URL of the served shell."
  (ufl:served-shell-url (page-served page)))

(defun foreign-requests (page)
  "The URLs PAGE asked for that are not of its own origin: neither under the page's URL nor
the wire's. data: and blob: URLs name no host."
  (let ((own (page-origin page))
        (wire (ufl:served-shell-wire-url (page-served page))))
    (remove-if (lambda (url)
                 (or (uiop:string-prefix-p own url)
                     (string= wire url)
                     (uiop:string-prefix-p "data:" url)
                     (uiop:string-prefix-p "blob:" url)))
               (reverse (page-requests page)))))

(defun requested-p (page name)
  "True when PAGE asked for the file NAME of its own origin."
  (and (member (concatenate 'string (page-origin page) name) (page-requests page)
               :test #'string=)
       t))

(defun page-errors (page)
  "What PAGE logged as an error (console.error, a failed assertion, a log entry of level
error such as a refused request or a Content-Security-Policy violation) and what it threw."
  (append (remove-if-not (lambda (entry) (member (first entry) '("error" "assert")
                                                 :test #'string=))
                         (reverse (page-console page)))
          (mapcar (lambda (text) (list "exception" text)) (reverse (page-exceptions page)))))

(defun screenshot-pathname (name)
  "Where the screenshot NAME of a page run is written: the demo copies it from there."
  (merge-pathnames (format nil "ui-flutter-page-~A.png" name) (uiop:temporary-directory)))

(defun page-name (page what)
  "A name for a file about PAGE: WHAT and the browser's program, as in counter-chrome."
  (format nil "~A-~(~A~)" what (pathname-name (page-executable page))))

(defun save-screenshot (page name)
  "Write a PNG of PAGE to (SCREENSHOT-PATHNAME NAME). The pathname."
  (write-octets (screenshot-pathname name) (browser:screenshot (page-browser page))))

(defun png-file-p (pathname)
  "True when PATHNAME begins as a PNG does."
  (let ((octets (raw-octets pathname)))
    (and (> (length octets) 8)
         (equalp (subseq octets 0 8) #(137 80 78 71 13 10 26 10)))))
