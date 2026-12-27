(in-package #:ui-flutter/tests)

;;; The built page, served by serve-shell and driven from Lisp over CDP (cl-stack
;;; docs/capabilities/ui.md, "UFL web shell contract"): the web build of the shell in a
;;; headless Chrome and a headless Edge, both where both are installed, against a gallery
;;; run of this thread. Without a build or without a browser a test is skipped and says
;;; why; with both it runs. The pages shown hold Latin text only: for another script
;;; Flutter asks fonts.gstatic.com for a font (the stated limit of the contract).

(defun for-each-browser (program function &rest endpoint-options)
  "Call FUNCTION with a PAGE of the gallery's PROGRAM in every installed browser, each
under a TESTING block that names it; skip without a build or a browser."
  (with-page-prerequisites (build browsers)
    (dolist (executable browsers)
      (testing (pathname-name executable)
        (apply #'call-with-page program executable function endpoint-options)))))

(defun counter-shown (page)
  "What PAGE shows as the count: the text after 'Count: ', up to the '+' of the button."
  (let* ((text (page-text page))
         (start (search "Count: " text)))
    (and start
         (subseq text (+ start 7) (position #\+ text :start start)))))

(deftest the-page-attaches-by-itself
  ;; Nothing is typed: the page takes the wire from its own address and says hello.
  (for-each-browser
   :counter
   (lambda (page)
     (ok (page-until page (lambda () (page-attached-p page)))
         "the run has a view, attached over the wire")
     (ok (eql 1 (length (ui:ui-views (page-run page)))) "one view")
     (ok (enable-semantics page))
     (ok (page-shows page "Counter") "the page shows the window's title")
     (ok (page-shows page "Count: 0") "and the text of the run")
     (ok (member (ufl:served-shell-wire-url (page-served page)) (page-requests page)
                 :test #'string=)
         "the WebSocket is /ws of the page's own origin")
     (ok (equal (page-origin page) (page-js page "location.href"))
         "the address of the page holds nothing but the origin"))))

(deftest the-page-asks-no-other-host
  (for-each-browser
   :counter
   (lambda (page)
     (ok (page-until page (lambda () (page-attached-p page))))
     (ok (enable-semantics page))
     (ok (page-shows page "Count: 0"))
     (ok (tap page "[role=button]" "+"))
     (ok (page-shows page "Count: 1"))
     (ok (null (foreign-requests page))
         (format nil "every request is of the page's origin~@[, but: ~{~A~^ ~}~]"
                 (foreign-requests page)))
     (dolist (name '("" "flutter_bootstrap.js" "main.dart.js" "assets/FontManifest.json"
                     "assets/fonts/Roboto-Regular.ttf"))
       (ok (requested-p page name) (format nil "/~A was asked of the listener" name)))
     (ok (some (lambda (url)
                 (and (uiop:string-prefix-p (concatenate 'string (page-origin page) "canvaskit/")
                                            url)
                      (uiop:string-suffix-p url ".wasm")))
               (page-requests page))
         "the renderer came from the listener, not from a CDN"))))

(deftest the-page-logs-no-error
  ;; A refused request, a violation of the page's Content-Security-Policy and a failed
  ;; load are log entries of level error; an uncaught exception is its own event.
  (for-each-browser
   :counter
   (lambda (page)
     (ok (page-until page (lambda () (page-attached-p page))))
     (ok (enable-semantics page))
     (ok (page-shows page "Count: 0"))
     (ok (tap page "[role=button]" "+"))
     (ok (page-shows page "Count: 1"))
     (ok (null (page-errors page))
         (format nil "no error in the console and no uncaught exception~@[, but: ~S~]"
                 (page-errors page))))))

(defun closed-port ()
  "A port of the loopback address where nothing listens any more."
  (with-small-site (served port) port))

(defun offending-bootstrap (elsewhere)
  "A flutter_bootstrap.js that does what the policy forbids, an inline script and a request to
the URL ELSEWHERE, and logs and throws an error."
  (format nil "var _flutter = {loader: {load() {}}};~%~A
const inline = document.createElement('script');
inline.textContent = 'window.inlineRan = true;';
document.head.appendChild(inline);
fetch('~A').catch(() => {});
console.error('logged on purpose');
setTimeout(() => { throw new Error('thrown on purpose'); }, 0);~%"
          *bootstrap-text* elsewhere))

(deftest what-a-page-does-wrong-is-seen
  ;; The control of the two tests above: a small page under the same headers that breaks the
  ;; policy. What it asks for is a closed port of this machine.
  (with-installed-browsers (browsers)
    (dolist (executable browsers)
      (testing (pathname-name executable)
        (let ((elsewhere (format nil "http://127.0.0.1:~D/elsewhere.json" (closed-port)))
              (problems nil))
          (with-small-build (build :bootstrap (offending-bootstrap elsewhere))
            (with-gallery-run (run endpoint :counter)
              (handler-bind ((ufl:web-build-not-self-contained
                               (lambda (condition)
                                 (setf problems (ufl:web-build-not-self-contained-problems
                                                 condition))
                                 (continue condition))))
                (ufl:with-served-shell (served endpoint :build build)
                  (ok (equal (list elsewhere) problems) "the check of the build sees the address")
                  (call-with-served-page
                   served run endpoint executable
                   (lambda (page)
                     (flet ((seen-p (&rest texts)
                              (page-until page
                                          (lambda ()
                                            (some (lambda (entry)
                                                    (every (lambda (text)
                                                             (search text (format nil "~{~A~^ ~}" entry)))
                                                           texts))
                                                  (page-errors page)))
                                          :timeout 10)))
                       (ok (seen-p "script-src" "inline") "an inline script")
                       (ok (seen-p "connect-src" elsewhere) "a request to another origin")
                       (ok (seen-p "logged on purpose") "console.error")
                       (ok (seen-p "exception" "thrown on purpose") "an uncaught exception")
                       (ok (equal "undefined" (page-js page "typeof window.inlineRan"))
                           "the inline script did not run")))))))))))))

(deftest a-click-reaches-the-run-and-comes-back
  (for-each-browser
   :counter
   (lambda (page)
     (let ((run (page-run page)))
       (ok (page-until page (lambda () (page-attached-p page))))
       (ok (eql 0 (ui:ui-model run)) "the run starts at 0")
       (ok (enable-semantics page))
       (ok (page-shows page "Count: 0"))
       (ok (tap page "[role=button]" "+") "a mouse click on the + of the page")
       (ok (page-until page (lambda () (eql 1 (ui:ui-model run))))
           "view to run: the model of the run is 1")
       (ok (page-shows page "Count: 1") "run to view: the page shows the new count")
       (ok (tap page "[role=button]" "+"))
       (ok (page-until page (lambda () (eql 2 (ui:ui-model run)))))
       (ok (page-shows page "Count: 2"))
       (ok (tap page "[role=button]" "-") "the - of the page")
       (ok (page-until page (lambda () (eql 1 (ui:ui-model run)))))
       (ok (page-shows page "Count: 1"))
       (ok (equal "1" (counter-shown page)))
       (let ((file (save-screenshot page (page-name page "counter"))))
         (ok (png-file-p file) (format nil "a screenshot for the demo: ~A" file)))))))

(deftest a-form-filled-in-the-page-reaches-the-run
  (for-each-browser
   :form
   (lambda (page)
     (let ((run (page-run page)))
       (flet ((model (key) (getf (ui:ui-model run) key)))
         (ok (page-until page (lambda () (page-attached-p page))))
         (ok (enable-semantics page))
         (ok (page-shows page "Not saved"))
         (ok (type-into page "Name" "Ada") "typed into the field Name")
         (ok (page-until page (lambda () (equal "Ada" (model :name))))
             "the run has the text")
         (ok (tap page "[role=checkbox]" "Newsletter"))
         (ok (page-until page (lambda () (model :news))) "and the checkbox")
         (ok (tap page "[role=button]" "Save"))
         (ok (page-until page (lambda () (model :saved))) "the form was submitted to the run")
         (ok (equal "Ada" (getf (model :saved) :name)) "with the name as a field of the form")
         (ok (page-shows page "Saved Ada") "and the page shows what the run answered")
         (ok (null (foreign-requests page)))
         (ok (null (page-errors page)))
         (let ((file (save-screenshot page (page-name page "form"))))
           (ok (png-file-p file) (format nil "a screenshot for the demo: ~A" file))))))))

(defun picture-app (octets seen)
  "A Clack app that answers /logo.png with the PNG OCTETS, for a page of any origin, and hands
the headers of each request to SEEN."
  (lambda (env)
    (funcall seen (getf env :headers))
    (if (string= "/logo.png" (getf env :path-info))
        (list 200 '(:content-type "image/png" :access-control-allow-origin "*") octets)
        (list 404 '(:content-type "text/plain") '("no")))))

(defun picture-shown-p (page label)
  "True when PAGE shows a picture called LABEL. The placeholder is no picture."
  (eq t (page-js page (format nil "[...document.querySelectorAll('flt-semantics-host [role=img]')].some(e => e.getAttribute('aria-label') === '~A')"
                              label))))

(defun call-with-picture-page (build executable allowed-p function)
  "Call FUNCTION with a PAGE of the gallery's vocabulary, whose image is an asset on another
port; with the URL of the picture, and a function that returns the headers of the requests the
other port got. Unless ALLOWED-P, the policy has no connect-src, so the page may ask its own
origin alone."
  (let ((requests '())
        (picture (raw-octets (merge-pathnames "icons/Icon-192.png" build)))
        (ufl:*shell-content-security-policy*
          (if allowed-p
              ufl:*shell-content-security-policy*
              "default-src 'self' 'wasm-unsafe-eval' 'unsafe-inline'; img-src 'self' data: blob:")))
    (with-gallery-run (other other-endpoint :counter)
      (wws:with-wire-listener (pictures other-endpoint
                                        :app (picture-app picture
                                                          (lambda (headers) (push headers requests))))
        (let ((url (format nil "http://127.0.0.1:~D/logo.png" (wws:wire-listener-port pictures))))
          (with-gallery-run (run endpoint :vocabulary :assets (list (cons "logo.png" url)))
            (ufl:with-served-shell (served endpoint :build build)
              (call-with-served-page
               served run endpoint executable
               (lambda (page) (funcall function page url (lambda () requests)))))))))))

(deftest a-declared-picture-in-the-page
  (with-page-prerequisites (build browsers)
    (dolist (executable browsers)
      (testing (pathname-name executable)
        (call-with-picture-page
         build executable t
         (lambda (page url requests)
           (ok (page-until page (lambda () (page-attached-p page))))
           (ok (enable-semantics page))
           (ok (page-until page (lambda () (picture-shown-p page "Logo")))
               "the image shows the declared picture")
           (ok (equal (list url) (foreign-requests page)) "one request of another origin")
           (let ((headers (first (funcall requests))))
             (ok headers "it reached the other origin")
             (dolist (name '("cookie" "authorization" "referer"))
               (ok (null (gethash name headers)) (format nil "it has no ~A" name))))
           (ok (null (page-errors page)) (format nil "no error: ~S" (page-errors page)))
           (save-screenshot page (page-name page "picture"))))
        (call-with-picture-page
         build executable nil
         (lambda (page url requests)
           (declare (ignore url))
           (ok (page-until page (lambda () (page-attached-p page))))
           (ok (enable-semantics page))
           (ok (page-shows page "Logo") "an origin the server did not allow: the placeholder")
           (ok (page-until page (lambda () (page-errors page))) "the policy refused the request")
           (ok (not (picture-shown-p page "Logo")))
           (ok (null (funcall requests)) "nothing was asked of the other origin")))))))

(defun centre-of (page label)
  "The x and y of the middle of the smallest semantics node of PAGE called LABEL, or NIL."
  (let ((at (page-js page (format nil "(() => { const rects = [...document.querySelectorAll('flt-semantics-host flt-semantics')].filter(e => (e.getAttribute('aria-label') || e.innerText || '').trim() === '~A').map(e => e.getBoundingClientRect()).filter(r => r.width > 0).sort((a, b) => a.width * a.height - b.width * b.height); return rects.length ? [rects[0].x + rects[0].width / 2, rects[0].y + rects[0].height / 2].map(Math.round).join(' ') : ''; })()"
                                  label))))
    (when (plusp (length at))
      (mapcar #'parse-integer (uiop:split-string at :separator " ")))))

(defun drag (page from to)
  "Drag the node of PAGE called FROM to the node called TO with the mouse. True when both are
there."
  (let ((from (page-until page (lambda () (centre-of page from))))
        (to (page-until page (lambda () (centre-of page to)))))
    (flet ((mouse (type point buttons)
             (browser:cdp-call (page-browser page) "Input.dispatchMouseEvent"
                               (list :type type :x (first point) :y (second point)
                                     :button "left" :buttons buttons :click-count 1))))
      (when (and from to)
        (mouse "mouseMoved" from 0)
        (mouse "mousePressed" from 1)
        (loop for step from 1 to 8
              do (mouse "mouseMoved"
                        (mapcar (lambda (a b) (round (+ a (* (- b a) (/ step 8))))) from to)
                        1))
        (mouse "mouseReleased" to 0)
        t))))

(deftest a-drag-in-the-page-reaches-the-run
  (for-each-browser
   :selection
   (lambda (page)
     (ok (page-until page (lambda () (page-attached-p page))))
     (ok (enable-semantics page))
     (ok (page-shows page "nothing filed"))
     (ok (drag page "a.txt" "Archive") "a file is dragged to the archive")
     (ok (page-until page (lambda () (not (search "nothing filed" (page-text page)))))
         "the run filed it, and the page shows that")
     (save-screenshot page (page-name page "dropped")))))

(defclass article ()
  ()
  (:documentation "A text that wraps, as wide as its container, and a line right under it."))

(defparameter *article-words*
  "A text of some length wraps where the window is narrow, and then it needs more lines and so more height than it needs in a window that is wide enough to hold all of it at once, which this one is not when it is resized.")

(defmethod ui:ui-init ((program article)) nil)

(defmethod ui:ui-update ((program article) model message)
  (declare (ignore message))
  model)

(defmethod ui:ui-view ((program article) model)
  (declare (ignore model))
  (ui:window (list (layout:constrained
                    (list (ui:text *article-words* :key "words") (ui:text "The end" :key "end"))
                    :key "box"
                    :constraints '((= (layout:left "words") 0) (= (layout:top "words") 0)
                                   (= (layout:right "words") (layout:width :self))
                                   (= (layout:left "end") 40)
                                   (= (layout:top "end") (+ (layout:bottom "words") 8)))))
             :key "main" :title "Article"))

(defun call-with-laid-out-page (program executable function)
  "Call FUNCTION with a PAGE of PROGRAM, whose run solves its constraints for each view, and
with a function that returns the messages of rectangles so far, the newest first."
  (let* ((run (headless:make-headless-ui program))
         (layouts nil)
         (sent '())
         (endpoint (wire:make-wire-endpoint
                    run :after-turn (lambda (lost)
                                      (dolist (view lost)
                                        (layout:repeat-view-layouts layouts view))
                                      (layout:update-view-layouts layouts)))))
    (setf layouts (layout:make-view-layouts
                   run (lambda (view commit rectangles)
                         (push rectangles sent)
                         (wire:wire-send-layout endpoint view commit rectangles))))
    (unwind-protect
         (ufl:with-served-shell (served endpoint)
           (call-with-served-page served run endpoint executable
                                  (lambda (page) (funcall function page (lambda () sent)))))
      (ui:ui-stop run))))

(defun resize-page (page width height)
  (browser:cdp-call (page-browser page) "Emulation.setDeviceMetricsOverride"
                    (list :width width :height height :device-scale-factor 1 :mobile nil)))

(defun quiet-p (page sent)
  "True when the run of PAGE, a second after a resize, has nothing more to say about places.
The height of a text that wraps comes one answer after its width."
  (page-until page (constantly nil) :timeout 1)
  (let ((before (length (funcall sent))))
    (page-until page (constantly nil) :timeout 1.5)
    (= before (length (funcall sent)))))

(deftest the-run-places-what-wraps-in-the-page
  (with-page-prerequisites (build browsers)
    (dolist (executable browsers)
      (testing (pathname-name executable)
        (call-with-laid-out-page
         (make-instance 'article) executable
         (lambda (page sent)
           (flet ((end-at (width)
                    (resize-page page width 600)
                    (page-until page (lambda () (funcall sent)))
                    (let ((before (length (funcall sent))))
                      (page-until page (lambda () (> (length (funcall sent)) before)) :timeout 3)
                      (ok (quiet-p page sent) (format nil "~D wide: it comes to rest" width))
                      (ok (<= (- (length (funcall sent)) before) 5)
                          (format nil "~D wide: ~D messages of places" width
                                  (- (length (funcall sent)) before))))
                    (centre-of page "The end")))
             (ok (page-until page (lambda () (page-attached-p page))))
             (ok (enable-semantics page))
             (ok (page-shows page "The end"))
             (let* ((wide (end-at 1100)) (narrow (end-at 420)) (again (end-at 1100)))
               (ok (> (second narrow) (+ (second wide) 20))
                   "in a narrow window the text wraps, and the line under it goes down")
               (ok (equal wide again) "and back")
               (save-screenshot page (page-name page "laid-out")))
             (ok (null (page-exceptions page)) "the page threw nothing"))))))))

(deftest the-layout-gallery-in-the-page
  (with-page-prerequisites (build browsers)
    (dolist (executable browsers)
      (loop for (name . label) in '((:workbench . "Editor") (:dialog . "Cancel"))
            do (testing (format nil "~A, ~(~A~)" (pathname-name executable) name)
                 (call-with-laid-out-page
                  (layout-gallery:gallery-program name) executable
                  (lambda (page sent)
                    (ok (page-until page (lambda () (page-attached-p page))))
                    (ok (enable-semantics page))
                    (ok (page-shows page label))
                    (dolist (width '(1100 300 900))
                      (resize-page page width 600)
                      (page-until page (constantly nil) :timeout 1)
                      (ok (quiet-p page sent) (format nil "~D wide: it comes to rest" width)))
                    (ok (funcall sent) "the run said places")
                    (ok (> (first (centre-of page label)) 200) "in a row, not in a stack")
                    (ok (null (page-exceptions page)) "the page threw nothing")
                    (save-screenshot page (page-name page (string-downcase name))))))))))

(defun press (page key code number &key ctrl text)
  "Press and release the key of PAGE's keyboard that is KEY and CODE in the DOM, NUMBER its
virtual-key code, with TEXT what it types."
  (flet ((event (type key code number modifiers &rest more)
           (browser:cdp-call (page-browser page) "Input.dispatchKeyEvent"
                             (list* :type type :key key :code code
                                    :windows-virtual-key-code number
                                    :modifiers modifiers more))))
    (let ((modifiers (if ctrl 2 0)))
      (when ctrl (event "rawKeyDown" "Control" "ControlLeft" 17 2))
      (if text
          (event "keyDown" key code number modifiers :text text)
          (event "rawKeyDown" key code number modifiers))
      (event "keyUp" key code number modifiers)
      (when ctrl (event "keyUp" "Control" "ControlLeft" 17 0)))))

(defun page-says (page words)
  "True once an element of PAGE has a label that begins with WORDS. What can be adjusted has its
words in the label, not in the text."
  (page-until page
              (lambda ()
                (page-js page (format nil "[...document.querySelectorAll('flt-semantics-host [aria-label]')]
  .some(e => e.getAttribute('aria-label').startsWith(~S))" words)))
              :timeout 10))

(deftest a-file-is-filed-with-the-keyboard-alone
  (for-each-browser
   :selection
   (lambda (page)
     (let ((run (page-run page)))
       (ok (page-until page (lambda () (page-attached-p page))))
       (ok (enable-semantics page))
       (ok (page-shows page "nothing filed"))
       ;; The first stop of the page is the first file.
       (press page "Tab" "Tab" 9)
       (press page "x" "KeyX" 88 :ctrl t)
       (ok (page-says page "Holding a.txt. On Archive.") "the page says what is held, and where")
       (save-screenshot page (page-name page "held"))
       (press page "Escape" "Escape" 27)
       (ok (page-shows page "Let go of a.txt."))
       (ok (null (getf (ui:ui-model run) :filed)) "Escape files nothing")
       (press page "x" "KeyX" 88 :ctrl t)
       (ok (page-says page "Holding a.txt.") "the focus was back on the file")
       (press page "Enter" "Enter" 13 :text (string #\Return))
       (ok (page-shows page "a.txt was put down on Archive."))
       (ok (equal '("a" "archive") (getf (ui:ui-model run) :filed)) "the run filed it")
       (ok (null (page-errors page)))))))

(defparameter *page-token* "s3cret-of-the-page-test")

(deftest a-run-that-asks-for-a-token
  ;; The page says hello without a token, is refused, and shows its connect screen with
  ;; the reason; the token typed there travels in the next hello and nowhere else.
  (let ((hellos '()))
    (for-each-browser
     :counter
     (lambda (page)
       (let ((run (page-run page)))
         (ok (enable-semantics page))
         (ok (page-shows page "Refused") "the connect screen says the hello was refused")
         (ok (null (ui:ui-views run)) "the run has no view")
         (ok (and hellos (null (getf (first hellos) :token)))
             "the page had no token to say")
         (ok (type-into page "Token (if the run asks for one)" *page-token*))
         (ok (tap page "[role=button]" "Connect"))
         (ok (page-until page (lambda () (page-attached-p page)))
             "with the token typed, the view attaches")
         (ok (equal *page-token* (getf (first hellos) :token)) "the token was in the hello")
         (ok (page-shows page "Count: 0"))
         (ok (not (search *page-token* (page-text page))) "the page does not show the token")
         (ok (notany (lambda (url) (search *page-token* url)) (page-requests page))
             "no URL the page asked for holds the token")
         (ok (and (notany (lambda (entry) (search *page-token* (second entry))) (page-console page))
                  (notany (lambda (text) (search *page-token* text)) (page-exceptions page)))
             "nothing the page logged or threw holds the token")
         (ok (equal (page-origin page) (page-js page "location.href"))
             "nor does the page's address")
         (ok (equal "[[],[],\"\"]"
                    (page-js page "JSON.stringify([Object.keys(localStorage), Object.keys(sessionStorage), document.cookie])"))
             "the browser's storage and cookies are empty")
         (setf hellos '())))
     :authenticate (lambda (hello)
                     (push (copy-list hello) hellos)
                     (and (equal *page-token* (getf hello :token)) "Ada")))))

(defun nowhere-in-page-p (page secret)
  "True when SECRET is not in what PAGE shows, asked for, logged, threw or keeps, nor in its
address."
  (flet ((clean (text) (not (search secret text))))
    (and (clean (page-text page))
         (every #'clean (page-requests page))
         (every (lambda (entry) (clean (second entry))) (page-console page))
         (every #'clean (page-exceptions page))
         (equal (page-origin page) (page-js page "location.href"))
         (equal "[[],[],\"\"]"
                (page-js page "JSON.stringify([Object.keys(localStorage), Object.keys(sessionStorage), document.cookie])")))))

(defun end-credential (page store)
  "Revoke the live credential of STORE. True when PAGE, which nobody touches, says that it was
revoked: the run looks at the credential of a served connection four times a second."
  (let ((live (remove :live (wire:list-credentials store)
                      :key #'wire:credential-state :test-not #'eq)))
    (and (= 1 (length live))
         (wire:revoke-credential store (first live))
         (page-shows page "Credential revoked"))))

(defun wire-dials (page)
  "How often PAGE has opened the wire."
  (count (ufl:served-shell-wire-url (page-served page)) (page-requests page) :test #'string=))

(defun open-link (page url)
  "Open URL in the tab of PAGE as a new page, one that shows its semantics."
  (browser:navigate (page-browser page) "about:blank")
  (browser:navigate (page-browser page) url)
  (enable-semantics page))

(deftest a-link-sends-nothing-by-itself
  ;; A page opened by a pairing link waits for Connect: whoever wrote the link may want a try
  ;; of the live code wasted, or the person in a view under another's name.
  (let ((store (wire:make-credential-store)))
    (for-each-browser
     :counter
     (lambda (page)
       (let ((code (wire:issue-pairing-code store "link"))
             (idle (lambda ()           ; a while in which the run listens
                     (page-until page (constantly nil) :timeout 3)))
             (dials 0))
         (flet ((quiet-p ()
                  (funcall idle)
                  (and (= dials (wire-dials page))
                       (null (ui:ui-views (page-run page)))
                       (null (wire:list-credentials store))
                       (wire:pairing-code-live-p store))))
           (ok (enable-semantics page))
           (ok (page-shows page "Refused") "without a link the page dials by itself")
           (setf dials (wire-dials page))
           (testing "a code"
             (ok (open-link page (wire:pairing-url (page-origin page) code)))
             (ok (page-shows page "Nothing is sent until you press Connect"))
             (ok (equal (page-origin page) (page-js page "location.href"))
                 "the code has left the address")
             (ok (quiet-p) "no dial, no hello, no view, and the code is not spent"))
           (testing "a reload does not bring it back"
             (page-js page "location.reload()")
             (page-until page (lambda () (< dials (wire-dials page))))
             (ok (enable-semantics page))
             (ok (page-shows page "Refused") "it is a page without a link again")
             (ok (nowhere-in-page-p page code))
             (setf dials (wire-dials page))
             (ok (quiet-p)))
           (testing "what is no code"
             (dolist (fragment '("pairing=" "pairing=HELLO" "/pairing=K7QX-2M9D"))
               (testing fragment
                 (ok (open-link page (format nil "~A#~A" (page-origin page) fragment)))
                 (ok (page-shows page "The link holds no pairing code that can be read"))
                 (ok (equal (page-origin page) (page-js page "location.href")))
                 (ok (quiet-p))))))
         (wire:revoke-pairing-code store)))
     :credentials store)))

(deftest a-page-that-pairs
  ;; Wire 1.1 in the built page, over a real listener: a code in the fragment of the address
  ;; the page is opened with, one that is typed, and one in the fragment of a page that is
  ;; there already.
  (let ((store (wire:make-credential-store)))
    (for-each-browser
     :counter
     (lambda (page)
       (flet ((attached-with (code)
                (ok (page-until page (lambda () (page-attached-p page))) "the view attaches")
                (ok (page-shows page "Count: 0"))
                (ok (nowhere-in-page-p page code)
                    "the code is not in the address, the storage, the requests or the console")))
         (testing "a code in the fragment"
           (let ((code (wire:issue-pairing-code store "fragment")))
             (ok (open-link page (wire:pairing-url (page-origin page) code)))
             (ok (page-shows page "Connect to a run") "the code waits on the connect screen")
             (ok (tap page "[role=button]" "Connect"))
             (attached-with code)
             (ok (end-credential page store) "revoked: the view ends and says so")))
         (testing "a typed code"
           (let ((code (wire:issue-pairing-code store "typed")))
             (ok (tap page "[role=button]" "Connect again"))
             (ok (page-shows page "Connect to a run"))
             (ok (type-into page "Pairing code (if the run shows one)" code))
             (ok (tap page "[role=button]" "Connect"))
             (attached-with code)
             (ok (end-credential page store))))
         (testing "a code that comes to a page that is there"
           (let ((code (wire:issue-pairing-code store "later")))
             (page-js page (format nil "location.hash = 'pairing=~A'" code))
             (ok (page-shows page "Connect to a run") "the code waits on the connect screen")
             (ok (equal (page-origin page) (page-js page "location.href"))
                 "and is out of the address before it is used")
             (ok (tap page "[role=button]" "Connect"))
             (attached-with code)
             (ok (end-credential page store))))))
     :credentials store)))

(deftest the-browser-is-gone-after-a-page-run
  (with-page-prerequisites (build browsers)
    (dolist (executable browsers)
      (testing (pathname-name executable)
        (setf *last-browser-process* nil
              *last-browser-profile* nil)
        (let ((port nil))
          (call-with-page :counter executable
                          (lambda (page)
                            (setf port (port-of (page-served page)))
                            (ok (process:alive-p *last-browser-process*)
                                "the browser runs while the page is open")
                            (ok (uiop:directory-exists-p *last-browser-profile*)
                                "in a profile of its own")))
          (ok (not (process:alive-p *last-browser-process*)) "the browser has ended")
          (ok (not (uiop:directory-exists-p *last-browser-profile*)) "its profile is removed")
          (ok (not (serving-p port)) "and the listener is stopped"))))))

(deftest without-a-browser-the-page-tests-say-so
  ;; Each on a report of its own, with no browser to find.
  (let ((browser:*browser-executable-candidates* '())
        (browser:*browser-executable-names* '())
        (rove:*enable-colors* nil))
    (ok (null (browser:installed-browsers)))
    (dolist (name '(what-a-page-does-wrong-is-seen the-page-attaches-by-itself))
      (when (or (eq name 'what-a-page-does-wrong-is-seen) (ufl:find-web-build))
        (let ((report (with-output-to-string (rove:*report-stream*)
                        (rove:run-test name :style :spec))))
          (ok (search "- no Chrome, Chromium or Edge" report)
              (format nil "~(~A~) is reported as skipped" name)))))))
