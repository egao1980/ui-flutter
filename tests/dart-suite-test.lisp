(in-package #:ui-flutter/tests)

;;; The Dart suites, run from Lisp: `dart test` in packages/ui_wire and `flutter test` in
;;; packages/ui_flutter end with code 0, the analyzer and the formatter have nothing to say,
;;; and the suites hold the tests of the golden sessions. Without the toolchain each test
;;; is skipped and says so. Packages come from the pub cache (PUB_CACHE), offline.

(defparameter *suite-timeout* 900
  "Seconds a command of the toolchain gets.")

(defun tool-run (program directory &rest arguments)
  "Run PROGRAM with ARGUMENTS in DIRECTORY (relative to the repository). Returns the exit
code and the output, standard error after standard output."
  (multiple-value-bind (code output error-output)
      (process:run (cons (uiop:native-namestring program) arguments)
                   :directory (repo-file directory)
                   :output :string :error-output :string
                   :timeout *suite-timeout*)
    (values code (format nil "~A~%~A" output error-output))))

(defun tail (text &optional (lines 30))
  "The last LINES lines of TEXT, for the message of a failed check."
  (let ((all (uiop:split-string text :separator '(#\Newline))))
    (format nil "~{~A~^~%~}" (last all lines))))

(defmacro tool-ok (description (program directory &rest arguments))
  "PROGRAM with ARGUMENTS in DIRECTORY ends with code 0; a failure shows the end of its output."
  (let ((code (gensym "CODE")) (output (gensym "OUTPUT")))
    `(multiple-value-bind (,code ,output) (tool-run ,program ,directory ,@arguments)
       (ok (eql 0 ,code)
           (if (eql 0 ,code)
               ,description
               (format nil "~A: exit code ~A~%~A" ,description ,code (tail ,output)))))))

(deftest the-tools-are-found
  ;; No skip here: where a toolchain is, find-dart and find-flutter find it.
  (let ((root (uiop:getenv "FLUTTER_ROOT")))
    (if (and root (plusp (length root)))
        (let ((ufl:*flutter-root* (uiop:ensure-directory-pathname root)))
          (ok (ufl:find-dart) "dart under FLUTTER_ROOT")
          (ok (ufl:find-flutter) "flutter under FLUTTER_ROOT"))
        (ok (or (null (ufl:find-dart)) (probe-file (ufl:find-dart)))
            "NIL, or a file that is there")))
  (let* ((ufl:*flutter-root* (repo-file "tests/"))
         (dart (ufl:find-dart)))
    (ok (or (null dart) (not (uiop:subpathp dart (repo-file "tests/"))))
        "a root without bin/dart is not where dart is found")))

(deftest the-dart-files-of-the-contract
  (dolist (file '("packages/ui_wire/bin/conformance_harness.dart"
                  "packages/ui_wire/test/golden_test.dart"
                  "packages/ui_wire/test/conformance_harness_test.dart"
                  "packages/ui_flutter/test/golden_widget_test.dart"))
    (ok (probe-file (repo-file file)) file)))

(deftest ui-wire-dart
  (with-toolchain (dart)
    (tool-ok "dart pub get --offline" (dart "packages/ui_wire/" "pub" "get" "--offline"))
    (tool-ok "dart format has nothing to change"
             (dart "packages/ui_wire/" "format" "--output=none" "--set-exit-if-changed" "."))
    (tool-ok "dart analyze is clean" (dart "packages/ui_wire/" "analyze" "--fatal-infos"))
    (tool-ok "dart test" (dart "packages/ui_wire/" "test"))))

(deftest the-golden-sessions-in-dart
  ;; One test per session, named `golden NAME`: the expanded reporter prints the names.
  (with-toolchain (dart)
    (multiple-value-bind (code output)
        (tool-run dart "packages/ui_wire/" "test" "--reporter" "expanded" "--no-color"
                  "test/golden_test.dart")
      (ok (eql 0 code) (if (eql 0 code) "dart test test/golden_test.dart" (tail output)))
      (dolist (name *golden-names*)
        (ok (search (format nil "golden ~(~A~)" name) output)
            (format nil "a test named golden ~(~A~) ran" name))))))

(deftest ui-flutter-dart
  (with-toolchain (dart flutter)
    (tool-ok "flutter pub get --offline" (flutter "packages/ui_flutter/" "pub" "get" "--offline"))
    (tool-ok "dart format has nothing to change"
             (dart "packages/ui_flutter/" "format" "--output=none" "--set-exit-if-changed" "."))
    (tool-ok "flutter analyze is clean" (flutter "packages/ui_flutter/" "analyze"))
    (tool-ok "flutter test" (flutter "packages/ui_flutter/" "test"))))

(deftest the-shell-in-dart
  (with-toolchain (dart flutter)
    (tool-ok "flutter pub get --offline"
             (flutter "app/" "pub" "get" "--offline" "--enforce-lockfile"))
    (tool-ok "dart format has nothing to change"
             (dart "app/" "format" "--output=none" "--set-exit-if-changed"
                   "lib" "test" "integration_test"))
    (tool-ok "flutter analyze is clean" (flutter "app/" "analyze"))
    (tool-ok "flutter test" (flutter "app/" "test"))))

(deftest the-golden-sessions-under-the-widgets
  (with-toolchain (dart flutter)
    (multiple-value-bind (code output)
        (tool-run flutter "packages/ui_flutter/" "test" "--reporter" "expanded" "--no-color"
                  "test/golden_widget_test.dart")
      (ok (eql 0 code)
          (if (eql 0 code) "flutter test test/golden_widget_test.dart" (tail output)))
      (dolist (name *golden-names*)
        (ok (search (format nil "golden ~(~A~)" name) output)
            (format nil "a test named golden ~(~A~) ran" name))))))
