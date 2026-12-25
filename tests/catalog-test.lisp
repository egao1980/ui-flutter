(in-package #:ui-flutter/tests)

;;; Check 3 of "What a Lisp-side test checks without Flutter": catalog.json of ui_flutter
;;; against the golden sessions in the repository and against ui-protocol.
;;;
;;; The catalog, as far as this check reads it:
;;;   "common":      [PROP, ...]            props every widget reads
;;;   "classes":     {CLASS: ENTRY, ...}    CLASS is a wire class name, "ui-protocol:button"
;;;   "degraded":    {CLASS: RULE, ...}     RULE is "stack", "placeholder" or "nothing"
;;;   "unsupported": {CLASS: {"on-EVENT": REASON, ...}, ...}
;;;                                         the handlers nothing in the view fires, of mapped
;;;                                         and degraded classes, each with its reason
;;; and an ENTRY:
;;;   "props":   [PROP, ...]             the props its widget reads
;;;   "ignored": [PROP, ...]             props it does not read, on purpose; never a handler
;;;                                      (optional)
;;;   "events":  {EVENT: {"gesture": G, "reports": PROP}, ...}   (optional; reports too)
;;;   "role":    ROLE                    the role of ui-protocol, as a wire name

(defun catalog ()
  (file-json (repo-file "packages/ui_flutter/lib/catalog.json")))

(defun catalog-entries (catalog)
  "((class . entry) ...) of the classes CATALOG maps."
  (json:json-members (member-of catalog "classes" '())))

(defun catalog-degraded (catalog)
  "((class . rule) ...) of the classes CATALOG names as degraded."
  (json:json-members (member-of catalog "degraded" '())))

(defun entry-events (entry)
  "((event . row) ...) of ENTRY."
  (json:json-members (member-of entry "events" '())))

(defun catalog-unsupported (catalog)
  "((class handler-prop reason) ...), sorted by class and prop."
  (sort (loop for (class . handlers) in (json:json-members (member-of catalog "unsupported" '()))
              append (loop for (prop . reason) in (json:json-members handlers)
                           collect (list class prop reason)))
        #'string< :key (lambda (row) (format nil "~A ~A" (first row) (second row)))))

(defun committed-sessions ()
  "The golden sessions in the repository, or NIL when one is not there."
  (and (every (lambda (name) (probe-file (ufl:golden-session-pathname name))) *golden-names*)
       (mapcar #'committed-session *golden-names*)))

(defun recorded ()
  "The RECORDED of each class of the committed sessions, sorted by class name."
  (let ((all '()))
    (maphash (lambda (class recorded) (declare (ignore class)) (push recorded all))
             (recorded-classes (committed-sessions)))
    (sort all #'string< :key #'recorded-class)))

(defun handler-prop-p (prop)
  (and (> (length prop) 3) (string= "on-" prop :end2 3)))

(defun read-p (prop entry catalog)
  "True when CATALOG says what the widget of ENTRY does with PROP, which is no handler."
  (flet ((in (list) (find prop (items list) :test #'equal)))
    (or (in (member-of catalog "common"))
        (in (member-of entry "props"))
        (in (member-of entry "ignored")))))

(defun reported-prop (class event)
  "The wire name of the prop ui-protocol says EVENT of a node of CLASS (a wire class name)
reports, or NIL."
  (let ((row (find event (ui:ui-reported-props (class-of-name class))
                   :key (lambda (row) (wire:wire-name (first row))) :test #'string=)))
    (and row (wire:wire-name (second row)))))

(defun handler-initarg-p (class event)
  "True when a node of CLASS (a wire class name) takes a handler of EVENT."
  (handler-case
      (progn (make-instance (class-of-name class)
                            (intern (format nil "ON-~:@(~A~)" event) :keyword) nil)
             t)
    (error () nil)))

(deftest the-sessions-the-catalog-is-held-against
  (ok (committed-sessions) "every golden session is in the repository")
  (ok (>= (length (recorded)) 40) "they create the classes of the vocabulary"))

(deftest the-catalog-is-recorded-not-guessed
  (let ((catalog (catalog)))
    (ok (not (member-of catalog "provisional"))
        "the mark of the hand-written catalog is gone")
    (ok (every #'stringp (items (member-of catalog "common"))))
    (ok (catalog-entries catalog))
    (ok (every (lambda (pair) (find-class (class-of-name (car pair)) nil))
               (append (catalog-entries catalog) (catalog-degraded catalog)))
        "every name is a node class of the loaded ui-protocol")))

(deftest every-recorded-class-is-mapped-or-degraded
  (let* ((catalog (catalog))
         (entries (catalog-entries catalog))
         (degraded (catalog-degraded catalog)))
    (ok (recorded))
    (dolist (recorded (recorded))
      (let ((class (recorded-class recorded)))
        (ok (not (eq (null (assoc class entries :test #'string=))
                     (null (assoc class degraded :test #'string=))))
            (format nil "~A is in classes or in degraded, not in both" class))))))

(deftest every-recorded-prop-is-read-or-ignored
  (let* ((catalog (catalog))
         (entries (catalog-entries catalog)))
    (ok (recorded))
    (dolist (recorded (recorded))
      (let ((entry (cdr (assoc (recorded-class recorded) entries :test #'string=))))
        (when entry
          ;; the handlers are the next test's
          (let ((unread (remove-if (lambda (prop)
                                     (or (handler-prop-p prop) (read-p prop entry catalog)))
                                   (recorded-props recorded))))
            (ok (null unread)
                (format nil "~A: ~:[every prop is read or ignored~;the catalog says nothing of ~:*~{~A~^, ~}~]"
                        (recorded-class recorded) (sort unread #'string<)))))))))

(defparameter *unsupported*
  '(("ui-protocol:tray" "on-click") ("ui-protocol:tree-item" "on-drop")
    ("ui-protocol:window" "on-drop"))
  "The recorded handlers the view does nothing for. One more is a decision, not a repair.")

(deftest every-recorded-handler-is-fired-or-unsupported-with-a-reason
  (let* ((catalog (catalog))
         (entries (catalog-entries catalog))
         (unsupported (catalog-unsupported catalog))
         (recorded (recorded)))
    (flet ((fired-p (class prop)
             (assoc (subseq prop 3)
                    (entry-events (cdr (assoc class entries :test #'string=))) :test #'string=))
           (unsupported-p (class prop)
             (find (list class prop) unsupported
                   :key (lambda (row) (subseq row 0 2)) :test #'equal)))
      (dolist (seen recorded)
        (dolist (prop (remove-if-not #'handler-prop-p (recorded-props seen)))
          (let ((class (recorded-class seen)))
            (ok (or (fired-p class prop) (unsupported-p class prop))
                (format nil "~A ~A: a gesture fires it, or it is unsupported" class prop)))))
      (ok (= 3 (length unsupported)) (format nil "~D handler~:P unsupported" (length unsupported)))
      (ok (equal *unsupported* (mapcar (lambda (row) (subseq row 0 2)) unsupported))
          (format nil "they are ~{~{~A ~A~*~}~^, ~}" unsupported))
      (loop for (class prop reason) in unsupported
            for seen = (find class recorded :key #'recorded-class :test #'string=)
            do (ok (and (stringp reason) (> (length reason) 20))
                   (format nil "~A ~A: ~A" class prop reason))
               (ok (and seen (find prop (recorded-props seen) :test #'string=))
                   (format nil "~A: a recorded node has ~A" class prop))
               (ok (not (fired-p class prop)) (format nil "~A does not also fire it" class))))))

(deftest a-handler-is-not-listed-among-the-props
  (let ((catalog (catalog)))
    (loop for (class . entry) in (catalog-entries catalog)
          for listed = (remove-if-not #'handler-prop-p
                                      (append (items (member-of entry "props"))
                                              (items (member-of entry "ignored"))))
          do (ok (null listed) (format nil "~A~@[ lists ~{~A~^, ~}~]" class listed)))
    (ok (notany #'handler-prop-p (items (member-of catalog "common"))))))

(deftest a-prop-of-state-is-not-ignored
  (loop for (class . entry) in (catalog-entries (catalog))
        for lost = (intersection '("error" "read-only" "required" "busy" "enabled")
                                 (items (member-of entry "ignored")) :test #'equal)
        do (ok (null lost) (format nil "~A~@[ ignores ~{~A~^, ~}~]" class lost))))

(deftest a-degraded-class-names-its-rule
  (let ((degraded (catalog-degraded (catalog)))
        (recorded (recorded)))
    (dolist (pair degraded)
      (destructuring-bind (class . rule) pair
        (let ((seen (find class recorded :key #'recorded-class :test #'string=)))
          (ok (member rule '("stack" "placeholder" "nothing") :test #'equal)
              (format nil "~A: ~S is a rule" class rule))
          (when (and seen (equal rule "stack"))
            (ok (recorded-parent-p seen)
                (format nil "~A is a stack: a recorded node of it has children" class)))
          (when (and seen (equal rule "placeholder"))
            (ok (not (recorded-parent-p seen))
                (format nil "~A is a placeholder: no recorded node of it has children"
                        class))))))))

(deftest every-event-of-an-entry-has-a-handler
  (let ((recorded (recorded)))
    (dolist (pair (catalog-entries (catalog)))
      (destructuring-bind (class . entry) pair
        (let ((seen (find class recorded :key #'recorded-class :test #'string=)))
          (dolist (event (mapcar #'car (entry-events entry)))
            (if seen
                (ok (find (format nil "on-~A" event) (recorded-props seen) :test #'string=)
                    (format nil "~A fires ~A: a recorded node has on-~A" class event event))
                (ok (handler-initarg-p class event)
                    (format nil "~A fires ~A: no session has the class, ui-protocol takes :on-~A"
                            class event event)))))))))

(deftest an-event-reports-the-prop-ui-protocol-names
  (dolist (pair (catalog-entries (catalog)))
    (destructuring-bind (class . entry) pair
      (dolist (event-row (entry-events entry))
        (destructuring-bind (event . row) event-row
          (ok (equal (member-of row "reports") (reported-prop class event))
              (format nil "~A ~A reports ~:[nothing~;~:*~A~]" class event
                      (reported-prop class event))))))))

(deftest the-setup-of-a-session-and-the-catalog-agree
  ;; What a golden session tells a wire view to report is what the catalog tells the widgets.
  (let ((entries (catalog-entries (catalog))))
    (ok (committed-sessions))
    (dolist (session (committed-sessions))
      (dolist (row (items (member-of (member-of session "setup") "reported")))
        (let ((entry (cdr (assoc (elt row 0) entries :test #'string=))))
          (when entry
            (ok (equal (elt row 2)
                       (member-of (cdr (assoc (elt row 1) (entry-events entry) :test #'string=))
                                  "reports"))
                (format nil "~A: ~A ~A reports ~A" (member-of session "name")
                        (elt row 0) (elt row 1) (elt row 2)))))))))

(deftest every-role-is-ui-protocol-s
  (dolist (pair (catalog-entries (catalog)))
    (destructuring-bind (class . entry) pair
      (let ((role (wire:wire-name (ui:node-role (make-instance (class-of-name class))))))
        (ok (equal role (member-of entry "role"))
            (format nil "~A has the role ~A" class role))))))
