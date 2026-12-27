(in-package #:ui-flutter/tests)

;;; Where the harness process runs (#8): in a copy under the user's cache directory, so that
;;; the installed package stays as it was installed.

(defun package-files ()
  (directory-files (repo-file "packages/ui_wire/")))

(defun same-files-p (a b)
  (and (equal (mapcar #'car a) (mapcar #'car b))
       (every #'equalp (mapcar #'cdr a) (mapcar #'cdr b))))

(deftest the-copy-of-the-harness
  (with-cache-home (home)
    (let* ((before (package-files))
           (directory (ufl:harness-directory))
           (copy (directory-files directory)))
      (ok (uiop:subpathp (truename directory) home) "it is under XDG_CACHE_HOME")
      (ok (search (asdf:component-version (asdf:find-system "ui-flutter"))
                  (uiop:native-namestring directory))
          "its name has the version")
      (ok (assoc "bin/conformance_harness.dart" copy :test #'string=))
      (ok (loop for (name . octets) in copy
                always (or (string= name ".dart_tool/package_config.json")
                           (equalp octets (cdr (assoc name before :test #'string=)))))
          "what is in it is what the package holds")
      (ok (loop for (name) in before
                always (or (not (uiop:string-prefix-p "lib/" name))
                           (assoc name copy :test #'string=)))
          "with all of lib/")
      (ok (equal directory (ufl:harness-directory)) "the same one the next time")
      (ok (same-files-p before (package-files)) "the package is as it was"))))

(deftest the-copy-names-its-package-as-the-pubspec-does
  (with-cache-home (home)
    (let* ((config (file-json (merge-pathnames ".dart_tool/package_config.json"
                                               (ufl:harness-directory))))
           (packages (items (member-of config "packages")))
           (pubspec (file-text (repo-file "packages/ui_wire/pubspec.yaml"))))
      (ok (eql 1 (length packages)) "ui_wire needs no other package to run")
      (ok (equal "ui_wire" (member-of (first packages) "name")))
      (ok (search (format nil "sdk: ^~A.0" (member-of (first packages) "languageVersion")) pubspec)
          "the language version is the one the package is written for"))))

(deftest a-copy-that-is-not-whole-is-made-whole
  (with-cache-home (home)
    (let* ((directory (ufl:harness-directory))
           (whole (directory-files directory)))
      (delete-file (merge-pathnames "bin/conformance_harness.dart" directory))
      (write-octets (merge-pathnames "lib/ui_wire.dart" directory) (ascii-octets "half"))
      (ok (equal directory (ufl:harness-directory)))
      (ok (same-files-p whole (directory-files directory))))))

(deftest several-that-start-at-once-share-a-copy
  (with-cache-home (home)
    (let* ((count 8)
           (results (make-array count :initial-element nil))
           (threads (loop for i below count
                          collect (let ((i i))
                                    (bt:make-thread
                                     (lambda ()
                                       (setf (aref results i)
                                             (handler-case (ufl:harness-directory)
                                               (error (condition) (princ-to-string condition))))))))))
      (mapc #'bt:join-thread threads)
      (ok (every (lambda (result) (equal result (aref results 0))) results))
      (let ((copy (and (pathnamep (aref results 0)) (directory-files (aref results 0)))))
        (ok copy (format nil "~A" (aref results 0)))
        (ok (loop for (name . octets) in copy
                  always (and (plusp (length octets))
                              (or (uiop:string-suffix-p name ".dart")
                                  (string= name ".dart_tool/package_config.json"))))
            "no file is half there, and nothing is left beside them")))))

(deftest a-cache-that-cannot-be-written
  (with-cache-home (home)
    ;; a file where the directory would be
    (write-octets (merge-pathnames "ui-flutter" home) (ascii-octets "x"))
    (let ((condition (handler-case (ufl:harness-directory)
                       (error (condition) condition))))
      (ok (typep condition 'ufl:harness-copy-error))
      (ok (typep condition 'ufl:ui-flutter-error))
      (ok (search "XDG_CACHE_HOME" (princ-to-string condition)) "it says how to name another place"))))

(deftest a-harness-leaves-the-package-as-it-was
  (let ((before (package-files)))
    (with-stand-in (command "harness" "ok")
      (with-cache-home (home)
        (ufl:with-harness-process (process :command command)
          (ok (ufl:harness-process-alive-p process)))))
    (with-toolchain (dart)
      (with-cache-home (home)
        (ufl:with-harness-process (one :dart dart)
          ;; another while the first runs: the copy is shared
          (ufl:with-harness-process (two :dart dart)
            (ok (and (ufl:harness-process-alive-p one) (ufl:harness-process-alive-p two)))))
        (let ((copy (directory-files (ufl:harness-directory))))
          (ok (notany (lambda (file) (search "pubspec.lock" (car file))) copy)
              "no pub ran: nothing was resolved or fetched"))))
    (ok (same-files-p before (package-files)))))
