;;; A stand-in for `dart run ui_wire:conformance_harness`, for harness-test. Not part of
;;; any system: the test runs it in a fresh image of this Lisp (SBCL), as
;;;   LISP... --load harness.lisp --end-toplevel-options MODE
;;; It speaks the line protocol of the contract with canned lines and no view behind it.
;;; It relies on what the contract says of the Lisp side: one JSON object per line, UTF-8;
;;; the ids of the ctl requests count from 1 and go up by one.
;;;
;;; MODE        after "ready"
;;; ok          answers every request; a wire line comes back as it is; connect is
;;;             answered after a hello on the new channel; the do step close says bye,
;;;             then that the channel is closed
;;; noise       two lines that are no protocol before "ready", then as ok
;;; old         says "ready" with protocol 0
;;; silent      reads and never answers
;;; never-ready writes nothing at all
;;; die         answers the first request; at the second it writes a line on standard
;;;             error and exits with code 3
;;; garbage     answers the first request; before the second answer it writes a line
;;;             that is no protocol
;;; refuse      answers the first request; every later one with "ok": false
;;; bad-bytes   answers the first request; before the second answer it writes a line of
;;;             bytes that are no UTF-8 (FF FE 41)
;;; bad-note    writes that line before "ready", then as ok
;;; bad-end     answers the first request; at the second it writes those bytes with no
;;;             line end and exits with code 4
;;; cut         answers the first request; at the second it writes the beginning of an
;;;             answer and exits with code 4
;;; no-line-end answers the first request; at the second it writes a whole answer with no
;;;             line end and exits with code 4
;;; Every mode exits with code 0 at the end of its input.

(let* ((mode (second sb-ext:*posix-argv*))
       (in (sb-sys:make-fd-stream (sb-sys:fd-stream-fd sb-sys:*stdin*) :input t
                                                                       :external-format :utf-8 :buffering :line))
       (out (sb-sys:make-fd-stream (sb-sys:fd-stream-fd sb-sys:*stdout*) :output t
                                                                         :external-format :utf-8 :buffering :line))
       (octets-out (sb-sys:make-fd-stream (sb-sys:fd-stream-fd sb-sys:*stdout*)
                                          :output t :element-type '(unsigned-byte 8)))
       (requests 0)
       (channel 0))
  (labels ((say (control &rest arguments)
             (apply #'format out control arguments)
             (terpri out)
             (finish-output out))
           (say-octets (&rest octets)
             (dolist (octet octets) (write-byte octet octets-out))
             (finish-output octets-out))
           (mode-p (&rest names) (member mode names :test #'string=))
           (has (line text) (search text line))
           (request-p (line) (search "\"ctl\"" line :end2 (min 12 (length line))))
           (ok (&optional (more ""))
             (say "{\"ctl\":{\"id\":~D,\"ok\":true~A}}" requests more))
           (answer (line)
             (cond ((has line "\"step\"")
                    (when (has line "\"close\"")
                      (say "{\"wire\":\"{\\\"type\\\":\\\"bye\\\"}\",\"channel\":~D}" channel)
                      (say "{\"ctl\":{\"event\":\"closed\",\"channel\":~D}}" channel))
                    (ok))
                   ((has line "\"connect\"")
                    (incf channel)
                    (say "{\"wire\":\"{\\\"type\\\":\\\"hello\\\",\\\"versions\\\":[1]}\",\"channel\":~D}"
                         channel)
                    (ok (format nil ",\"channel\":~D" channel)))
                   ((has line "\"state\"")
                    (ok ",\"state\":{\"link\":\"connecting\",\"tree\":[]}"))
                   (t (ok))))
           (leave (code)
             (finish-output out)
             (sb-ext:exit :code code :abort t)))
    (when (mode-p "noise")
      (say "Resolving dependencies...")
      (say "{\"not\":\"a protocol line\"}"))
    (when (mode-p "bad-note") (say-octets #xFF #xFE #x41 10))
    (unless (mode-p "never-ready")
      (say "{\"ctl\":{\"event\":\"ready\",\"protocol\":~D}}" (if (mode-p "old") 0 1)))
    (loop for line = (read-line in nil)
          while line
          do (cond ((not (request-p line))
                    (when (mode-p "ok" "noise") (say "~A" line)))
                   (t
                    (incf requests)
                    (cond ((mode-p "silent" "never-ready"))
                          ((and (mode-p "die") (> requests 1))
                           (format *error-output* "stand-in: dying on purpose~%")
                           (finish-output *error-output*)
                           (leave 3))
                          ((and (mode-p "garbage") (= requests 2))
                           (say "this is not a protocol line")
                           (ok))
                          ((and (mode-p "refuse") (> requests 1))
                           (say "{\"ctl\":{\"id\":~D,\"ok\":false,\"error\":\"no such step\"}}"
                                requests))
                          ((and (mode-p "bad-bytes") (= requests 2))
                           (say-octets #xFF #xFE #x41 10)
                           (ok))
                          ((and (mode-p "bad-end") (= requests 2))
                           (say-octets #xFF #xFE #x41)
                           (leave 4))
                          ((and (mode-p "cut" "no-line-end") (= requests 2))
                           (format out "{\"ctl\":{\"id\":2,\"ok~:[~;\":true}}~]"
                                   (mode-p "no-line-end"))
                           (leave 4))
                          (t (answer line))))))
    (leave 0)))
