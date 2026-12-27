(in-package #:ui-flutter/tests)

;;; The approvals of ui-protocol/commands in the built page, from the key to the command
;;; the program gets (#39, #40).

(cmd:define-command-group wiping () (:label "Wiping"))

(cmd:define-command wipe ((what string))
  (:groups wiping) (:effect :destructive))

(defstruct (wiper-model (:conc-name wiper-))
  "WIPED: what the program was told to wipe, the last first."
  (commands nil) (wiped '()))

(defmethod cmd:context-facts ((model wiper-model)) '())
(defmethod cmd:context-groups ((model wiper-model)) '(wiping))
(defmethod ui-cmd:model-command-state ((model wiper-model)) (wiper-commands model))
(defmethod ui-cmd:model-with-command-state ((model wiper-model) state)
  (let ((new (copy-wiper-model model)))
    (setf (wiper-commands new) state)
    new))

(defclass wiper (ui-cmd:command-program)
  ()
  (:documentation "Wipes what a command says, once a person has said yes."))

(defmethod ui:ui-init ((program wiper)) (make-wiper-model))

(defmethod ui:ui-update ((program wiper) model message)
  (let ((new (copy-wiper-model model)))
    (push (getf (rest message) :what) (wiper-wiped new))
    new))

(defmethod ui:ui-view ((program wiper) model)
  (list (ui:window (append (list (ui:text-input "name" :key "name" :label "Name")
                                 (ui:text (format nil "wiped: ~{~A~^ ~}" (reverse (wiper-wiped model)))
                                          :key "wiped"))
                           (ui-cmd:command-surfaces model))
                   :key "main" :title "Wiper")))

(defun call-with-program-page (program executable function)
  "CALL-WITH-PAGE for PROGRAM, a program that is not of the gallery."
  (let* ((run (headless:make-headless-ui program))
         (endpoint (wire:make-wire-endpoint run)))
    (unwind-protect
         (ufl:with-served-shell (served endpoint)
           (call-with-served-page served run endpoint executable function))
      (ui:ui-stop run))))

(deftest approvals-in-the-page
  (with-page-prerequisites (build browsers)
    (dolist (executable browsers)
      (testing (pathname-name executable)
        (call-with-program-page
         (make-instance 'wiper) executable
         (lambda (page)
           (let ((run (page-run page)))
             (labels ((wiped () (reverse (wiper-wiped (ui:ui-model run))))
                      (tab () (press page "Tab" "Tab" 9))
                      (enter () (press page "Enter" "Enter" 13 :text (string #\Return)))
                      (ask (what) (ui:ui-send (list 'wipe :what what) run))
                      (shown (what)
                        (page-shows page (format nil ":what ~S" what))))
               (ok (page-until page (lambda () (page-attached-p page))))
               (ok (enable-semantics page))
               (mapc #'ask '("one" "two" "same" "same"))
               (ok (shown "one"))
               (ok (page-shows page "Do not run"))
               (tab)
               (enter)
               (ok (page-until page (lambda () (equal '("one") (wiped))))
                   "Tab and Enter say yes, and the program gets the command")
               (ok (shown "two"))
               (enter)
               (ok (shown "same") "the next question is answered too")
               (ok (equal '("one") (wiped)) "with its first button")
               ;; Two questions in the same words, and Enter pressed twice at once.
               (tab)
               (enter)
               (enter)
               (ok (page-until page (lambda () (equal '("one" "same") (wiped)))))
               (sleep 0.5)
               (page-until page (constantly nil) :timeout 1)
               (ok (equal '("one" "same") (wiped)) "the second Enter is no yes to the last one")
               (save-screenshot page (page-name page "approval"))
               (ok (null (page-errors page)))))))))))
