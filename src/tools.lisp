(in-package #:ui-flutter)

;;; Where things are: the files of the system, and the programs of the Flutter SDK.

(defun system-file (relative)
  "The pathname of RELATIVE under the root of the repository."
  (asdf:system-relative-pathname "ui-flutter" relative))

(defun variable-directory (name)
  "The directory the environment variable NAME holds, or NIL when it is unset or empty."
  (let ((value (process-protocol:environment-variable name)))
    (and value
         (plusp (length value))
         (uiop:parse-native-namestring value :ensure-directory t))))

(defvar *flutter-root* (variable-directory "FLUTTER_ROOT")
  "NIL, or the directory of a Flutter SDK. Initially what FLUTTER_ROOT says.")

(defun file-designated (designator)
  "The pathname of the file DESIGNATOR (a pathname or a native namestring), or NIL when it
is no designator or no such file is there."
  (let ((pathname (typecase designator
                    (pathname designator)
                    (string (uiop:parse-native-namestring designator)))))
    (and pathname
         (not (wild-pathname-p pathname))
         (uiop:file-exists-p pathname))))

(defun directory-designated (designator)
  "DESIGNATOR (a pathname or a native namestring, with or without the last slash) as a
directory pathname, there or not; NIL when it is no designator of one directory."
  (let ((pathname (typecase designator
                    (pathname designator)
                    (string (and (plusp (length designator))
                                 (uiop:parse-native-namestring designator
                                                               :ensure-directory t))))))
    (and pathname
         (not (wild-pathname-p pathname))
         (uiop:ensure-directory-pathname pathname))))

(defun search-path ()
  "The directories of PATH, in order."
  (loop for entry in (uiop:split-string (or (process-protocol:environment-variable "PATH") "")
                                        :separator (if (process-protocol:windows-p) ";" ":"))
        for text = (string-trim "\" " entry)
        when (plusp (length text))
          collect (uiop:parse-native-namestring text :ensure-directory t)))

(defun find-tool (name)
  "The program NAME of the Flutter SDK: under *FLUTTER-ROOT*, else on PATH, else NIL. On
Windows bin/NAME is a script for a Unix shell, so only NAME.bat and NAME.exe count."
  (let ((files (if (process-protocol:windows-p)
                   (list (concatenate 'string name ".bat") (concatenate 'string name ".exe"))
                   (list name))))
    (loop for directory in (append (and *flutter-root*
                                        (list (uiop:subpathname
                                               (uiop:ensure-directory-pathname *flutter-root*)
                                               "bin/")))
                                   (search-path))
            thereis (loop for file in files
                            thereis (file-designated
                                     (merge-pathnames (uiop:parse-native-namestring file)
                                                      directory))))))

(defun find-dart ()
  "The pathname of dart under *FLUTTER-ROOT*, else on PATH, else NIL."
  (find-tool "dart"))

(defun find-flutter ()
  "The pathname of flutter under *FLUTTER-ROOT*, else on PATH, else NIL."
  (find-tool "flutter"))
