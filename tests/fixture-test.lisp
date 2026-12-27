(in-package #:ui-flutter/tests)

;;; Checks 1 and 4 of "What a Lisp-side test checks without Flutter": the copy of ui-wire's
;;; conformance suite in packages/ui_wire is the suite of the ui-wire that is loaded, and
;;; the repository has one version.

(defun manifest-entries ()
  "((path . sha256) ...) of packages/ui_wire/test/conformance/MANIFEST.sha256, in its order.
A line is 64 hex digits, two spaces and a path; a line that begins with # is a comment."
  (loop for line in (uiop:split-string
                     (file-text (repo-file "packages/ui_wire/test/conformance/MANIFEST.sha256"))
                     :separator '(#\Newline))
        unless (or (zerop (length line)) (char= (char line 0) #\#))
          collect (cons (subseq line 66) (subseq line 0 64))))

(defun suite-paths ()
  "The files of the suite a view end needs, as the manifest names them."
  (cons "protocol.json"
        (mapcar (lambda (name) (format nil "view/~A.json" name)) *view-scripts*)))

(deftest the-manifest-names-the-suite-of-a-view-end
  (let ((entries (manifest-entries)))
    (ok (equal (sort (mapcar #'car entries) #'string<)
               (sort (suite-paths) #'string<))
        "protocol.json and the 25 view scripts, nothing else")
    (ok (every (lambda (entry)
                 (and (= 64 (length (cdr entry)))
                      (every (lambda (ch) (digit-char-p ch 16)) (cdr entry))
                      (string= (cdr entry) (string-downcase (cdr entry)))))
               entries)
        "each sum is 64 lower-case hex digits")))

(deftest the-installed-ui-wire-has-these-scripts
  (ok (equal (sort (mapcar #'pathname-name (conf:conformance-scripts :end :view)) #'string<)
             (sort (copy-list *view-scripts*) #'string<))
      "the view scripts of the loaded ui-wire are the 25 of its 0.7.0"))

(deftest the-copy-is-the-installed-suite
  (dolist (entry (manifest-entries))
    (destructuring-bind (path . sum) entry
      (testing path
        (let* ((installed (installed-conformance-file path))
               (copy (repo-file (format nil "packages/ui_wire/test/conformance/~A" path)))
               (protocols (and (string= path "protocol.json")
                               (list (file-json installed) (file-json copy)))))
          (ok (string= sum (sha256 copy)) "the copy has the sum of the manifest")
          (if (and protocols
                   (not (apply #'same-json-p
                               (mapcar (lambda (json) (member-of json "version")) protocols))))
              ;; A later minor only adds optional keys: what an end does stays the same.
              (ok (apply #'same-json-p
                         (mapcar (lambda (json) (member-of json "admission")) protocols))
                  "the loaded ui-wire is of another minor, with the same admission table")
              (ok (string= sum (sha256 installed))
                  "the manifest has the sum of the file of the loaded ui-wire")))))))

(deftest the-copy-holds-nothing-else
  (ok (equal (sort (mapcar #'pathname-name
                           (uiop:directory-files
                            (repo-file "packages/ui_wire/test/conformance/view/") "*.json"))
                   #'string<)
             (sort (copy-list *view-scripts*) #'string<))
      "view/ of the copy has these scripts and no other"))

(defun pubspec-version (relative)
  (member-of (yaml:decode (file-text (repo-file relative))) "version"))

(deftest one-version
  (let ((version (asdf:component-version (asdf:find-system "ui-flutter"))))
    (ok (stringp version))
    (dolist (pubspec '("packages/ui_wire/pubspec.yaml" "packages/ui_flutter/pubspec.yaml"
                       "app/pubspec.yaml"))
      (ok (equal version (pubspec-version pubspec))
          (format nil "~A has the version of ui-flutter.asd" pubspec)))))
