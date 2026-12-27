(defpackage #:ui-flutter
  (:use #:cl)
  (:nicknames #:stack-ui-flutter)
  (:documentation "The Lisp side of the Flutter view end (slice UFL): the golden sessions, the
conformance harness that puts the Dart end under ui-wire's player, the launcher of the
desktop shell, and the web shell served beside the wire. Contract: cl-stack
docs/capabilities/ui.md, sections UFL Lisp side contract and UFL web shell contract.")
  (:export
   ;; the toolchain
   #:*flutter-root* #:find-dart #:find-flutter
   ;; golden sessions
   #:golden-session-names #:record-golden-session #:golden-session-text
   #:golden-sessions-directory #:golden-session-pathname #:write-golden-sessions
   #:form-fields
   ;; the Dart end under ui-wire's player
   #:+harness-protocol+
   #:harness-process #:start-harness-process #:stop-harness-process #:with-harness-process
   #:harness-process-command #:harness-process-alive-p #:harness-process-exit-code
   #:harness-process-stderr
   #:dart-harness #:make-dart-harness #:dart-harness-process
   ;; the shell
   #:*shell-executable* #:find-shell #:launch-shell
   #:shell #:shell-url #:shell-command #:shell-principal #:shell-process
   #:shell-alive-p #:shell-exit-code #:shell-wait #:stop-shell
   ;; the web shell (0.2.0)
   #:*web-build* #:find-web-build #:web-build-problems
   #:serve-shell #:stop-served-shell #:with-served-shell
   #:served-shell #:served-shell-listener #:served-shell-build
   #:served-shell-url #:served-shell-wire-url #:served-shell-running-p
   #:shell-cache-control #:*shell-content-security-policy*
   ;; conditions
   #:ui-flutter-error
   #:tool-not-found #:tool-not-found-name #:dart-not-found
   #:shell-not-found #:shell-not-found-cause
   #:golden-session-unknown #:golden-session-unknown-name
   #:harness-error #:harness-error-process
   #:harness-process-died #:harness-error-exit-code #:harness-error-stderr
   #:harness-malformed-line #:harness-error-line
   #:harness-timeout #:harness-error-seconds
   #:harness-refused #:harness-error-text
   #:harness-request-unwritable #:harness-error-cause
   #:harness-not-stopped
   #:shell-url-error #:shell-url-error-url
   #:shell-target-not-built #:shell-target-not-built-target
   #:shell-token-timeout #:shell-token-timeout-seconds
   #:shell-option-error #:shell-option-error-option #:shell-option-error-target
   #:web-build-error #:web-build-error-directory
   #:web-build-not-found
   #:web-build-not-self-contained #:web-build-not-self-contained-problems #:built-shell-pathname #:harness-directory #:harness-copy-error #:harness-copy-error-directory #:harness-copy-error-cause))
