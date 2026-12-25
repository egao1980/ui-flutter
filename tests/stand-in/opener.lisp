;;; A stand-in for an opener of URLs that starts a process of its own, as one that starts a
;;; browser does, for launch-test. Not part of any system: the test runs it in a fresh image of
;;; this Lisp (SBCL), as
;;;   LISP... --load opener.lisp --end-toplevel-options RECORD ROLE URL
;;; ROLE "leave": start the child and end, exit code 0. ROLE "stay": start the child and stay
;;; until the file RECORD.stop is there, exit code 5. The child, ROLE "child", takes away every
;;; file RECORD.ping it sees, which shows that it is alive, until RECORD.stop is there; then it
;;; writes RECORD.ended. No role lives longer than 60 seconds.

(destructuring-bind (record role &rest more) (rest sb-ext:*posix-argv*)
  (declare (ignore more))
  (labels ((beside (suffix)
             (sb-ext:parse-native-namestring (concatenate 'string record suffix)))
           (leave (code) (sb-ext:exit :code code :abort t))
           (until-stopped (function)
             (loop repeat 1200
                   until (probe-file (beside ".stop"))
                   do (funcall function)
                      (sleep 0.05)))
           (take-ping ()
             ;; the test may still have it open: then the next round takes it
             (handler-case (when (probe-file (beside ".ping"))
                             (delete-file (beside ".ping")))
               (file-error () nil)))
           (start-child ()
             (sb-ext:run-program sb-ext:*runtime-pathname*
                                 (list "--core" (sb-ext:native-namestring sb-ext:*core-pathname*)
                                       "--noinform" "--no-sysinit" "--no-userinit"
                                       "--non-interactive"
                                       "--load" (sb-ext:native-namestring *load-truename*)
                                       "--end-toplevel-options" record "child")
                                 :wait nil :input nil :output nil :error nil)))
    (cond ((string= role "child")
           (until-stopped #'take-ping)
           (with-open-file (out (beside ".ended") :direction :output :if-exists :supersede)
             (write-line "ended" out))
           (leave 0))
          ((string= role "stay")
           (start-child)
           (until-stopped (lambda ()))
           (leave 5))
          (t (start-child)
             (leave 0)))))
