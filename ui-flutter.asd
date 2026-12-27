(defsystem "ui-flutter"
  :version "0.8.0"
  :author "Nikolai Matiushev"
  :license "MIT"
  :description "A Flutter view end for ui-protocol over ui-wire: the Lisp side (the golden sessions, the conformance harness for the Dart end, launching the shell, serving the web shell beside the wire)."
  :homepage "https://github.com/egao1980/ui-flutter"
  :depends-on ((:version "ui-wire" "0.6.0")
               "ui-wire/conformance"
               "ui-wire/ws"
               (:version "ui-protocol" "0.14.0")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               (:version "canvas-protocol" "0.11.0")
               (:version "encoding-protocol" "0.21.0")
               (:version "json-protocol" "0.17.0")
               (:version "process-protocol" "0.19.0")
               (:version "process-backend-uiop" "0.8.0")
               (:version "middleware-static" "0.1.0")
               (:version "middleware-headers" "0.2.0")
               (:version "middleware-protocol" "0.4.0")
               (:version "middleware-backend-clack" "0.2.0")
               "bordeaux-threads"
               (:version "cl-stack-pathlib" "0.29.2"))
  :pathname "src"
  :serial t
  ;; A skeleton: the solver adds files after "package" (the web shell: after "launch").
  :components ((:file "package")
               (:file "conditions")
               (:file "tools")
               (:file "golden")
               (:file "harness-copy")
               (:file "harness")
               (:file "launch")
               (:file "web"))
  :in-order-to ((test-op (test-op "ui-flutter/tests"))))

;;; The contract of the Lisp side (cl-stack ui.md, "UFL Lisp side contract").
;;; The component list is final. tests/stand-in/ holds two programs the tests run
;;; in a fresh image of this Lisp: they are data here, never loaded.
(defsystem "ui-flutter/tests"
  :depends-on ("ui-flutter"
               (:version "ui-wire" "0.7.0")
               (:version "ui-wire" "0.6.0")
               "ui-wire/conformance"
               "ui-wire/ws"
               (:version "ui-protocol" "0.14.0")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               (:version "encoding-protocol" "0.21.0")
               (:version "json-protocol" "0.17.0")
               (:version "yaml-protocol" "0.11.0")
               (:version "crypto-protocol" "0.11.0")
               (:version "process-protocol" "0.19.0")
               (:version "process-backend-uiop" "0.8.0")
               (:version "io-socket" "0.13.0")
               (:version "browser-protocol" "0.5.0")
               "browser-protocol/launch"
               "bordeaux-threads"
               (:version "rove" "0.15.1")
               (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "fixture-test")
               (:file "golden-test")
               (:file "catalog-test")
               (:file "harness-test")
               (:file "harness-copy-test")
               (:file "launch-test")
               (:file "serve-test")
               (:file "page-test")
               (:file "dart-suite-test")
               (:file "live-test")
               (:module "stand-in"
                :components ((:static-file "harness.lisp")
                             (:static-file "shell.lisp"))))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run-suite :ui-flutter/tests)
                      (error "tests failed for ~A" (component-name c)))))
