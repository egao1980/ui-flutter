;;; A stand-in for the Flutter shell, for launch-test. Not part of any system: the test
;;; runs it in a fresh image of this Lisp (SBCL), as
;;;   LISP... --load shell.lisp --end-toplevel-options RECORD ARGUMENT...
;;; It writes RECORD, UTF-8, one line each: "arg:TEXT" per ARGUMENT in order, "stdin:TEXT"
;;; per line of its standard input up to the end of input, then "end". Then, by the URL
;;; of --url=: a URL that ends in /stay keeps it alive (60 s at most, exit code 3), one
;;; that ends in /exit7 exits with code 7, any other with code 0. With a URL that ends in
;;; /deaf it never reads its input: it stays alive as /stay does, RECORD holds the arguments.

(let* ((rest (rest sb-ext:*posix-argv*))
       (record (first rest))
       (arguments (rest rest))
       (url (let ((argument (find-if (lambda (text)
                                       (and (> (length text) 6) (string= "--url=" text :end2 6)))
                                     arguments)))
              (and argument (subseq argument 6)))))
  (flet ((ends-in (suffix)
           (and url (>= (length url) (length suffix))
                (string= suffix url :start2 (- (length url) (length suffix)))))
         (leave (code) (sb-ext:exit :code code :abort t)))
    (with-open-file (out record :direction :output :if-exists :supersede
                                :external-format :utf-8)
      (dolist (argument arguments) (format out "arg:~A~%" argument))
      (unless (ends-in "/deaf")
        (loop for line = (read-line *standard-input* nil)
              while line
              do (format out "stdin:~A~%" (string-right-trim '(#\Return) line)))
        (format out "end~%")))
    (cond ((or (ends-in "/stay") (ends-in "/deaf")) (sleep 60) (leave 3))
          ((ends-in "/exit7") (leave 7))
          (t (leave 0)))))
