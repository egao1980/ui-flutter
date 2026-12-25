(in-package #:ui-flutter/tests)

;;; The golden sessions: the generator, the files in the repository, and check 2 of "What a
;;; Lisp-side test checks without Flutter" (the files are what the generator writes now).

(defun steps-of (session)
  (items (member-of session "steps")))

(defun step-kind (step)
  (first (member-names step)))

(defun gestures (session)
  "The do steps of SESSION, in order."
  (remove-if-not (lambda (step) (member-of step "do")) (steps-of session)))

(defun last-states (session)
  "The two state steps that end SESSION: the one of the checks and the one of the tree."
  (let ((steps (steps-of session)))
    (values (member-of (elt steps (- (length steps) 2)) "state")
            (member-of (elt steps (- (length steps) 1)) "state"))))

(defun tree-node (tree path)
  "The node at PATH, a list of keys as JSON, in the TREE of a state; or NIL."
  (let ((node nil) (level tree))
    (dolist (key path node)
      (setf node (find-if (lambda (candidate) (same-json-p key (member-of candidate "key")))
                          (items level)))
      (unless node (return nil))
      (setf level (member-of node "children")))))

(defun tree-prop (node name)
  "The value of the prop NAME of NODE; :null when it has none."
  (loop with props = (member-of node "props")
        for i from 0 below (length props) by 2
        when (string= name (elt props i)) return (elt props (1+ i))
        finally (return :null)))

(defun class-of-name (wire-name)
  "The class name (a symbol) a wire class name stands for."
  (wire:wire-datum (list (cons "$sym" wire-name))))

(defun expected-reported (session)
  "The rows the setup of SESSION must name: for each class the session creates and each
event ui-protocol says reports a prop, when a created node of the class has the handler
prop of that event; by class name, then by event name."
  (let ((rows '()))
    (maphash (lambda (class recorded)
               (loop for (event prop) in (ui:ui-reported-props (class-of-name class))
                     when (member (format nil "on-~(~A~)" event) (recorded-props recorded)
                                  :test #'string=)
                       do (push (vector class (wire:wire-name event) (wire:wire-name prop))
                                rows)))
             (recorded-classes (list session)))
    (coerce (sort rows (lambda (a b)
                         (or (string< (elt a 0) (elt b 0))
                             (and (string= (elt a 0) (elt b 0)) (string< (elt a 1) (elt b 1))))))
            'vector)))

;;; ---- Names, and where the files are ----

(deftest the-sessions-of-the-contract
  (ok (equal (ufl:golden-session-names) *golden-names*))
  (ok (equal (ufl:golden-session-names) (ufl:golden-session-names))
      "a fresh list each time, the same names"))

(deftest where-the-sessions-are
  (ok (equal (ufl:golden-sessions-directory) (repo-file "packages/ui_wire/test/golden/")))
  (ok (equal (ufl:golden-session-pathname :counter)
             (repo-file "packages/ui_wire/test/golden/counter.json")))
  (ok (equal (ufl:golden-session-pathname :selection (repo-file "tests/"))
             (repo-file "tests/selection.json"))
      "in another directory when one is given"))

(deftest an-unknown-session
  (ok (signals (setf *sink* (ufl:record-golden-session :no-such-program))
          'ufl:golden-session-unknown))
  (ok (subtypep 'ufl:golden-session-unknown 'ufl:ui-flutter-error))
  (ok (subtypep 'ufl:ui-flutter-error 'error))
  (let ((seen nil))
    (let ((session (handler-bind ((ufl:golden-session-unknown
                                    (lambda (condition)
                                      (setf seen (ufl:golden-session-unknown-name condition))
                                      (use-value :counter condition))))
                     (ufl:record-golden-session :no-such-program))))
      (ok (eq seen :no-such-program) "the condition has the name")
      (ok (equal "counter" (member-of session "name"))
          "use-value records the session of the name it is given"))))

;;; ---- The shape ----

(deftest the-shape-of-a-session
  (let* ((session (ufl:record-golden-session :counter))
         (steps (steps-of session)))
    (ok (equal (member-names session) '("name" "end" "about" "setup" "steps"))
        "the members of a script of ui-wire's suite, in this order")
    (ok (equal "counter" (member-of session "name")))
    (ok (equal "view" (member-of session "end")))
    (ok (stringp (member-of session "about")))
    (ok (equal (member-names (member-of session "setup")) '("reported")))
    (ok (same-json-p (first steps)
                     (list (cons "expect" (list (cons "type" "hello")
                                                (cons "versions" (vector 1))))))
        "it begins with the hello pattern of the suite's scripts")
    (let ((welcome (member-of (second steps) "send")))
      (ok (equal "welcome" (member-of welcome "type")))
      (ok (equal "golden" (member-of welcome "run")) "the run id is fixed")
      (ok (eql 1 (member-of welcome "view"))))
    (ok (every (lambda (step)
                 (member (step-kind step) '("send" "expect" "do" "state") :test #'string=))
               steps)
        "only send, expect, do and state steps")
    (ok (every (lambda (step) (equal "fire" (member-of step "do"))) (gestures session))
        "every do is a fire")
    (multiple-value-bind (checks tree) (last-states session)
      (ok (equal (sort (member-names checks) #'string<)
                 '("commit" "link" "missing" "outbox" "values")))
      (ok (equal "connected" (member-of checks "link")))
      (ok (integerp (member-of checks "commit")))
      (ok (same-json-p (vector) (member-of checks "outbox")))
      (ok (equal (member-names tree) '("tree")))
      (ok (= 1 (length (member-of tree "tree"))) "the counter has one root"))
    (ok (= 2 (count "state" steps :key #'step-kind :test #'string=))
        "the two state steps are the last two")))

(deftest frames-and-results-of-the-run-are-all-there
  ;; :counter clicks five times: five results, a tree and four frames of ops (the first
  ;; click is refused: the button is disabled).
  (let* ((session (ufl:record-golden-session :counter))
         (sent (remove nil (mapcar (lambda (step) (member-of step "send")) (steps-of session))))
         (types (mapcar (lambda (message) (member-of message "type")) sent)))
    (ok (= 1 (count "welcome" types :test #'string=)))
    (ok (= 5 (count "results" types :test #'string=)))
    (ok (= 5 (count "frame" types :test #'string=)))
    (ok (equal "tree" (member-of (first (session-frames session)) "kind")))
    (let ((first-result (elt (member-of (find "results" sent
                                              :key (lambda (m) (member-of m "type"))
                                              :test #'string=)
                                        "results")
                             0)))
      (ok (equal "refused" (member-of first-result "status")))
      (ok (equal "disabled" (member-of first-result "reason"))))))

;;; ---- Determinism, and the text ----

(deftest a-session-is-the-same-each-time
  (dolist (name *golden-names*)
    (ok (string= (ufl:golden-session-text (ufl:record-golden-session name))
                 (ufl:golden-session-text (ufl:record-golden-session name)))
        (format nil "~(~S~) recorded twice" name))))

(deftest nothing-of-the-moment-is-in-a-session
  (dolist (name *golden-names*)
    (let ((welcomes (loop for step in (steps-of (ufl:record-golden-session name))
                          for message = (member-of step "send")
                          when (and message (equal "welcome" (member-of message "type")))
                            collect message)))
      (ok (and (= 1 (length welcomes))
               (equal "golden" (member-of (first welcomes) "run")))
          (format nil "~(~S~): one welcome, of the run \"golden\"" name)))))

(deftest the-text-of-a-session
  (let* ((session (ufl:record-golden-session :form))
         (text (ufl:golden-session-text session))
         (lines (uiop:split-string text :separator '(#\Newline)))
         (steps (steps-of session)))
    (ok (not (find #\Return text)) "LF line ends")
    (ok (char= #\Newline (char text (1- (length text)))) "a line end after the last brace")
    (ok (same-json-p (json:decode text) session) "it is the session")
    ;; {, name, end, about, setup, "steps": [, one line per step, ], }, and the empty
    ;; string after the last line end
    (ok (= (length lines) (+ (length steps) 9)))
    (ok (equal (subseq lines 0 3) '("{" "  \"name\": \"form\"," "  \"end\": \"view\",")))
    (ok (string= (fourth lines)
                 (format nil "  \"about\": ~A," (json:encode (member-of session "about")))))
    (ok (string= (fifth lines)
                 (format nil "  \"setup\": ~A,"
                         (json:encode (json:decode (json:encode (member-of session "setup")))))))
    (ok (string= (sixth lines) "  \"steps\": ["))
    (ok (equal (last lines 3) '("  ]" "}" "")))
    (ok (loop for step in steps
              for line in (nthcdr 6 lines)
              for number from 1
              always (string= line
                              (format nil "    ~A~:[,~;~]"
                                      ;; compact, the keys of every object in code point
                                      ;; order: what json-protocol writes for a decoded text
                                      (json:encode (json:decode (json:encode step)))
                                      (= number (length steps)))))
        "one step per line, compact, keys in code point order, a comma between steps")))

;;; ---- Check 2 ----

(deftest the-committed-sessions-are-what-the-generator-writes
  (dolist (name *golden-names*)
    (testing (format nil "~(~S~)" name)
      (let ((pathname (ufl:golden-session-pathname name)))
        (ok (probe-file pathname) "the file is in the repository")
        (when (probe-file pathname)
          (let ((octets (raw-octets pathname)))
            (ok (not (find 13 octets)) "it has LF line ends, no carriage return")
            (ok (equalp octets
                        (encoding:encode-utf-8
                         (ufl:golden-session-text (ufl:record-golden-session name))))
                "it is the generator's text, byte for byte")))))))

(deftest the-directory-holds-the-sessions-and-nothing-else
  (ok (equal (sort (mapcar #'pathname-name
                           (uiop:directory-files (ufl:golden-sessions-directory) "*.*"))
                   #'string<)
             (sort (mapcar #'string-downcase *golden-names*) #'string<))))

(deftest writing-the-sessions
  (let ((directory (uiop:ensure-directory-pathname
                    (uiop:with-temporary-file (:pathname pathname :prefix "ui-flutter-golden")
                      pathname))))
    ;; the name of a file that is gone again: a directory nobody else has
    (unwind-protect
         (progn
           (let ((written (ufl:write-golden-sessions :directory directory
                                                     :names '(:counter :clock))))
             (ok (equal written (list (ufl:golden-session-pathname :counter directory)
                                      (ufl:golden-session-pathname :clock directory)))
                 "it makes the directory and returns the pathnames, in the order of the names")
             (ok (string= (file-text (first written))
                          (ufl:golden-session-text (ufl:record-golden-session :counter))))
             (ok (not (find 13 (with-open-file (in (first written)
                                                   :element-type '(unsigned-byte 8))
                                 (let ((octets (make-array (file-length in)
                                                           :element-type '(unsigned-byte 8))))
                                   (read-sequence octets in)
                                   octets))))
                 "the file has LF line ends on every system"))
           (ok (= (length *golden-names*)
                  (length (ufl:write-golden-sessions :directory directory)))
               "without names: every session")
           (ok (signals (ufl:write-golden-sessions :directory directory :names '(:nope))
                   'ufl:golden-session-unknown)))
      (uiop:delete-directory-tree directory :validate t :if-does-not-exist :ignore))))

;;; ---- Gestures ----

(deftest each-fire-of-the-script-on-a-node-is-a-gesture
  (dolist (name *golden-names*)
    (let ((fires (remove-if-not (lambda (step) (and (eq :fire (first step)) (second step)))
                                (gallery:gallery-script name)))
          (gestures (gestures (ufl:record-golden-session name))))
      (ok (and (= (length fires) (length gestures))
               (every (lambda (fire gesture)
                        (and (same-json-p (wire:wire-value (second fire))
                                          (member-of gesture "path"))
                             (equal (wire:wire-name (third fire)) (member-of gesture "event"))))
                      fires gestures))
          (format nil "~(~S~): ~D gestures, the paths and events of the script"
                  name (length fires))))))

(deftest a-payload-of-the-script-is-the-payload-of-the-gesture
  (let ((gestures (gestures (ufl:record-golden-session :selection))))
    (ok (same-json-p (member-of (first gestures) "payload")
                     (wire:wire-value '(("a" "c"))))
        "(:fire (\"main\" \"files\") :select (\"a\" \"c\"))")
    (ok (same-json-p (member-of (elt gestures 6) "payload")
                     (wire:wire-value '((:file "a") :on nil)))
        "keywords travel as wire values"))
  (let ((click (first (gestures (ufl:record-golden-session :counter)))))
    (ok (equal (sort (member-names click) #'string<) '("do" "event" "path"))
        "a gesture without a payload has no payload member")))

(deftest a-submit-carries-what-the-view-holds
  ;; The script fires :submit with no payload: a backend collects it, so the generator does.
  (let ((submit (find "submit" (gestures (ufl:record-golden-session :form))
                      :key (lambda (step) (member-of step "event")) :test #'equal)))
    (ok (same-json-p (member-of submit "payload")
                     (wire:wire-value '((:name "Ada" :age "36" :news "on" :color "green"))))
        "a form: the field plist, a checked checkbox by its value"))
  (let ((submit (find "submit" (gestures (ufl:record-golden-session :todo))
                      :key (lambda (step) (member-of step "event")) :test #'equal)))
    (ok (same-json-p (member-of submit "payload") (vector "b"))
        "a text input: the text the view typed last")))

(deftest a-switch-that-is-off-is-no-field
  ;; As a browser does with a checkbox, which is what the HTML backends make of a switch.
  (flet ((fields (&rest nodes)
           (ufl:form-fields
            (loop for node in nodes
                  collect (list (type-of node) (ui:node-key node) (ui:node-props node) '())))))
    (ok (equal '(:name "Ada") (fields (ui:text-input "name" :value "Ada")
                                      (ui:switch "dark" :label "Dark")))
        "off: it is left out")
    (ok (equal '(:dark "on" :name "") (fields (ui:switch "dark" :label "Dark" :checked t)
                                              (ui:text-input "name")))
        "on: its value")
    (ok (equal '(:news "on") (fields (ui:checkbox "news" :checked t) (ui:checkbox "other")))
        "a checkbox the same")))

(deftest what-happens-on-the-run-is-no-gesture
  ;; :clock: two :advance steps and two app events (key path NIL), one click.
  (let ((session (ufl:record-golden-session :clock)))
    (ok (= 1 (length (gestures session))))
    (ok (> (length (session-frames session)) 1) "the frames they cause are sent all the same")))

;;; ---- The setup ----

(deftest the-setup-names-what-each-class-reports
  (dolist (name *golden-names*)
    (let ((session (ufl:record-golden-session name)))
      (ok (same-json-p (member-of (member-of session "setup") "reported")
                       (expected-reported session))
          (format nil "~(~S~): the rows of ui-reported-props for the handlers it has" name))))
  (let ((rows (items (member-of (member-of (ufl:record-golden-session :form) "setup")
                                "reported"))))
    (ok (find-if (lambda (row) (same-json-p row (vector "ui-protocol:checkbox" "change" "checked")))
                 rows))
    (ok (find-if (lambda (row) (same-json-p row (vector "ui-protocol:text-input" "change" "value")))
                 rows))))

;;; ---- The states ----

(deftest the-last-states-are-the-checks-of-the-gallery
  (dolist (name *golden-names*)
    (testing (format nil "~(~S~)" name)
      (let ((checks (gallery:gallery-checks name)))
        (multiple-value-bind (state tree) (last-states (ufl:record-golden-session name))
          (ok (same-json-p (member-of state "values")
                           (coerce (loop for (kind path prop value) in checks
                                         when (eq kind :prop)
                                           collect (vector (wire:wire-value path)
                                                           (wire:wire-name prop)
                                                           (wire:wire-value value)))
                                   'vector))
              "values: its :prop checks, in order")
          (ok (same-json-p (member-of state "missing")
                           (coerce (loop for (kind path) in checks
                                         when (eq kind :absent)
                                           collect (wire:wire-value path))
                                   'vector))
              "missing: its :absent checks, in order")
          ;; the tree is what a view that shows what it reports ends with: the checks hold
          (let ((tree (member-of tree "tree")))
            (ok (loop for (kind path prop value) in checks
                      always (case kind
                               (:prop (let ((node (tree-node tree (items (wire:wire-value path)))))
                                        (and node
                                             (same-json-p (tree-prop node (wire:wire-name prop))
                                                          (wire:wire-value value)))))
                               (:absent (null (tree-node tree (items (wire:wire-value path)))))
                               (:children
                                (let ((node (tree-node tree (items (wire:wire-value path)))))
                                  (and node
                                       (same-json-p
                                        (map 'vector (lambda (child) (member-of child "key"))
                                             (member-of node "children"))
                                        (wire:wire-value prop)))))
                               (t t)))
                "the tree of the last step passes every check")))))))

(deftest the-tree-shows-a-value-the-view-reported
  ;; The run sends no set for a value the view itself reported, so the frames alone leave
  ;; \"\" in the field. The tree of the last step has what the view typed.
  (let* ((session (ufl:record-golden-session :form))
         (tree (member-of (nth-value 1 (last-states session)) "tree"))
         (name (tree-node tree '("main" "profile" "name"))))
    (ok (equal "Ada" (tree-prop name "value")))
    (ok (notany (lambda (frame)
                  (some (lambda (op)
                          (and (equal "set" (elt op 0)) (equal "value" (elt op 2))
                               (equal "Ada" (elt op 3))))
                        (items (member-of frame "ops"))))
                (session-frames session))
        "and no frame set it")))

;;; ---- A session is a script of ui-wire's suite ----

(deftest the-messages-of-a-session-pass-ui-wire-s-player
  ;; Against the reference view of this image. Its state steps are left out: ui-wire's
  ;; view takes what an event reports per event, not per class (the setup's reported).
  (dolist (name *golden-names*)
    (let ((report (conf:run-conformance-script
                   (json:decode (json:encode (without-states (ufl:record-golden-session name)))))))
      (ok (conf:conformance-report-passed-p report)
          (format nil "~(~S~): ~S" name (conf:conformance-report-failures report))))))

(deftest a-session-without-reported-values-passes-with-its-states
  ;; No event of these three reports a prop, so the reference view ends as the session says.
  (dolist (name '(:counter :windows :catalog))
    (let ((report (conf:run-conformance-script
                   (json:decode (ufl:golden-session-text (ufl:record-golden-session name))))))
      (ok (conf:conformance-report-passed-p report)
          (format nil "~(~S~): ~S" name (conf:conformance-report-failures report))))))
