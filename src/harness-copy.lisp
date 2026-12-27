(in-package #:ui-flutter)

;;; Where the harness process runs: a copy of what it needs of packages/ui_wire/, in the
;;; user's cache directory. The system may be an installed package, whose files stay as they
;;; were installed, or one that cannot be written to at all.
;;;
;;; The copy brings its own package_config.json: ui_wire needs no other package to run, so
;;; pub has nothing to resolve, nothing is fetched, and dart writes nothing there.
;;;
;;; Its name holds the version and a digest of what is in it, so another version or an edited
;;; checkout has another one. Nobody starts from half a copy: whoever wants it goes through
;;; all files first and writes each one that is missing or different, under a name of its own
;;; that is then renamed. Two processes at once do the same work, with the same outcome.

(defparameter *package-config*
  "{\"configVersion\":2,\"packages\":[{\"name\":\"ui_wire\",\"rootUri\":\"../\",\"packageUri\":\"lib/\",\"languageVersion\":\"3.14\"}]}"
  "How dart finds package:ui_wire in the copy. The version is that of the sdk in pubspec.yaml.")

(defun harness-files ()
  "What the copy holds, (name . octets), in the order of the names."
  (let ((package (system-file "packages/ui_wire/")))
    (sort (cons (cons ".dart_tool/package_config.json"
                      (encoding-protocol:encode-utf-8 *package-config*))
                (loop for part in '("bin/" "lib/")
                      append (loop for file in (stack-pathlib:rglob
                                                (uiop:subpathname package part) "*.dart")
                                   collect (cons (stack-pathlib:as-posix
                                                  (stack-pathlib:relative-to file package))
                                                 (stack-pathlib:read-bytes file)))))
          #'string< :key #'car)))

(defun files-digest (files)
  "16 hex digits for the names and contents of FILES."
  (let ((hash (stack-pathlib:octets-hash
               (encoding-protocol:encode-utf-8
                (format nil "~:{~A ~A~%~}"
                        (loop for (name . octets) in files
                              collect (list name (stack-pathlib:octets-hash octets))))))))
    ;; "sha256:" and the digits
    (subseq hash 7 23)))

(defun ensure-files (root files)
  "Make every file of FILES, (name . octets), hold its octets under the directory ROOT, unless
it does. Each has them all or is as it was."
  (stack-pathlib:mkdir root)
  (loop for (name . octets) in files
        for file = (stack-pathlib:join root name)
        unless (and (stack-pathlib:file-p file)
                    (equal (stack-pathlib:octets-hash octets) (stack-pathlib:content-hash file)))
          do (stack-pathlib:write-bytes-beneath root name octets)))

(defun harness-directory ()
  "The directory START-HARNESS-PROCESS runs the harness in: a copy of its program, whole when
this returns. It is ui-flutter/VERSION-DIGEST/ in the user's cache directory: XDG_CACHE_HOME,
else what UIOP takes for it (~/.cache/, on Windows cache/ of the local application data). It
can be deleted at any time no harness runs. HARNESS-COPY-ERROR when it cannot be made."
  (let* ((files (harness-files))
         (directory (uiop:xdg-cache-home
                     "ui-flutter"
                     (format nil "~A-~A/"
                             (asdf:component-version (asdf:find-system "ui-flutter"))
                             (files-digest files)))))
    ;; Several may start at once, and one can fail over what another is just making: the
    ;; directory, or on Windows a file. So a failure is tried again for two seconds.
    (loop for tries-left downfrom 40
          do (handler-case (progn (ensure-files directory files)
                             (return directory))
               (error (condition)
                 (when (zerop tries-left)
                   (error 'harness-copy-error :directory directory :cause condition))
                 (sleep 0.05))))))
