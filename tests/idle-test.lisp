(in-package #:ui-flutter/tests)

;;; Views that say nothing for longer than two of the server's limits: 20 seconds, after
;;; which ws-backend-websocket-driver 0.11.0 to 0.12.0 ended every silent WebSocket, and 60,
;;; after which 0.13.0 ends one that does not answer its pings. One view is the page in a
;;; browser, the other ui_wire in Dart, whose socket is that of the desktop shell. Both wait
;;; at the same time.

(defparameter *idle-seconds* 70
  "How long the views say nothing.")

(deftest a-view-that-says-nothing-stays
  (with-toolchain (dart)
    (with-page-prerequisites (build browsers)
      (call-with-page
       :counter (first browsers)
       (lambda (page)
         (let ((run (page-run page))
               (url (ufl:served-shell-wire-url (page-served page))))
           (flet ((attached ()
                    (count :attached (wire:wire-endpoint-connections (page-endpoint page))
                           :key #'wire:wire-connection-state)))
             (ok (page-until page (lambda () (page-attached-p page))))
             (ok (enable-semantics page))
             (ok (page-shows page "Count: 0"))
             (let* ((result nil)
                    (thread (bt:make-thread
                             (lambda ()
                               (setf result (multiple-value-list
                                             (tool-run dart "packages/ui_wire/" "run"
                                                       "test/support/idle_view.dart" url
                                                       (princ-to-string *idle-seconds*)
                                                       "main" "inc"))))
                             :name "idle view")))
               (ok (page-until page (lambda () (= 2 (attached)))) "both views are attached")
               (ok (page-until page (lambda () (not (bt:thread-alive-p thread)))
                               :timeout (+ *idle-seconds* 60)))
               (bt:join-thread thread)
               (ok (eql 0 (first result))
                   (format nil "the Dart view: ~A" (second result))))
             (ok (eql 1 (ui:ui-model run)) "its click arrived")
             (ok (page-shows page "Count: 1"))
             (ok (= 1 (wire-dials page)) "the page never dialled again")
             (ok (tap page "[role=button]" "+"))
             (ok (page-until page (lambda () (eql 2 (ui:ui-model run))))
                 "the page's click arrives"))))))))
