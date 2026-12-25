(defpackage #:ui-flutter/tests
  (:use #:cl #:rove)
  (:import-from #:rove-fixtures #:deffixture #:with-fixtures #:yield)
  (:local-nicknames (#:ufl #:ui-flutter)
                    (#:wire #:ui-wire) (#:conf #:ui-wire.conformance)
                    (#:ui #:ui-protocol) (#:gallery #:stack-ui-gallery)
                    (#:json #:json-protocol) (#:yaml #:yaml-protocol)
                    (#:crypto #:crypto-protocol) (#:process #:process-protocol)
                    (#:encoding #:encoding-protocol) (#:bt #:bordeaux-threads)))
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
