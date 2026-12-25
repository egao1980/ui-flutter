(defpackage #:ui-flutter
  (:use #:cl)
  (:nicknames #:stack-ui-flutter)
  (:documentation "The Lisp side of the Flutter view end (slice UFL): the golden sessions, the
conformance harness that puts the Dart end under ui-wire's player, and the launcher of the
desktop shell. Contract: cl-stack docs/capabilities/ui.md, section UFL Lisp side contract.")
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
   #:shell-token-timeout #:shell-token-timeout-seconds))
