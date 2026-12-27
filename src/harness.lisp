(in-package #:ui-flutter)

;;; The Dart view end under ui-wire's script player: a process that speaks the line protocol
;;; of `dart run ui_wire:conformance_harness`, and a harness on it.
;;;
;;; One thread per process pumps the lines of its standard output into a memory channel of
;;; ui-wire. Everything else runs in the thread that calls: it takes the lines in the order
;;; they were written, puts each `wire` and `closed` line on its channel, and stops at the
;;; answer it waits for. The process writes all a request caused before the answer to it, so
;;; when a request returns, what it caused is on the channels. The end of the output comes
;;; after every line, so a process that dies loses none. A last line without a line end is
;;; none: the process died in the middle of it.
;;;
;;; A line that is no UTF-8 ends the reading: the output is not what this side takes it for.
;;; The wait that meets the end signals the line, a later one the end of the process.
;;;
;;; Nothing here waits without a bound for a process to go. What outlives a kill is a
;;; HARNESS-NOT-STOPPED.
;;;
;;; One thread at a time may receive from the channels of a process or wait for an answer.
;;; CHANNEL-SEND may be called from any thread.

(defconstant +harness-protocol+ 1
  "The number of the line protocol the harness process says in its ready.")

(defun json-object-p (tree)
  (eq (json-protocol:json-kind tree) :object))

(defun json-member (object name)
  "The value of the member NAME of the JSON OBJECT; NIL when there is none."
  (cdr (assoc name (json-protocol:json-members object) :test #'string=)))

(defclass harness-process ()
  ((command :initarg :command :reader harness-process-command)
   (handle :initarg :handle :reader process-handle)
   (lines :initarg :lines :reader process-lines
          :documentation "The channel the reader thread feeds: a text per line, then :EOF.")
   (reader :accessor process-reader)
   (reader-done :initform (bt:make-semaphore) :reader process-reader-done
                :documentation "Signalled once, as the last thing the reader thread does.")
   (undecoded :initform nil :accessor process-undecoded
              :documentation "The line that was no UTF-8 and ended the reading, until a wait
signals it. Set by the reader before it closes LINES.")
   (output :initform (bt:make-lock "ui-flutter harness input") :reader process-output-lock
           :documentation "Held while a line is written to the process, and for nothing else.")
   (stopped :initform nil :accessor process-stopped-p)
   (stderr-file :initarg :stderr-file :accessor process-stderr-file)
   (stderr-text :initform "" :accessor process-stderr-text
                :documentation "What STDERR-FILE held, once it is deleted.")
   (last-id :initform 0 :accessor process-last-id)
   (channels :initform '() :accessor process-channels
             :documentation "The HARNESS-CHANNELs, by number, that anything was said of.")
   (malformed :initform '() :accessor process-malformed
              :documentation "Bad lines met while no answer was awaited, oldest first."))
  (:documentation "A process that speaks the line protocol. See START-HARNESS-PROCESS."))

(defclass harness-channel (ui-wire:wire-channel)
  ((process :initarg :process :reader channel-process)
   (number :initarg :number :reader channel-number)
   (texts :initform '() :accessor channel-texts :documentation "What came, oldest first.")
   (open :initform t :accessor channel-open)
   (timeout :initform 10 :accessor channel-timeout
            :documentation "Seconds a break waits for its answer."))
  (:documentation "The suite's end of a channel to the view of a harness process."))

(defmethod print-object ((process harness-process) stream)
  (print-unreadable-object (process stream :type t :identity t)
    (format stream "~:[ended~;running~]" (harness-process-alive-p process))))

;;; ---- Lines ----

(defun parse-line (line)
  "What LINE says, as a kind and up to two values: :WIRE number text, :CLOSED number,
:READY protocol, :ANSWER id ctl, :FAULT text; :MALFORMED line for anything else."
  (let* ((tree (handler-case (json-protocol:decode line)
                 (json-protocol:json-error () nil)))
         (object (and (json-object-p tree) tree))
         (text (and object (json-member object "wire")))
         (ctl (and object (json-member object "ctl")))
         (event (and (json-object-p ctl) (json-member ctl "event"))))
    (cond ((and text ctl) (values :malformed line))
          ((and (stringp text) (integerp (json-member object "channel")))
           (values :wire (json-member object "channel") text))
          ((not (json-object-p ctl)) (values :malformed line))
          ((and (equal event "closed") (integerp (json-member ctl "channel")))
           (values :closed (json-member ctl "channel")))
          ((and (equal event "ready") (integerp (json-member ctl "protocol")))
           (values :ready (json-member ctl "protocol")))
          ((equal event "error") (values :fault (json-member ctl "error")))
          ((and (null event) (integerp (json-member ctl "id")))
           (values :answer (json-member ctl "id") ctl))
          (t (values :malformed line)))))

(defun read-output-line (output)
  "The next line of OUTPUT, without its line end, and whether it was all UTF-8; NIL at the end.
What follows the last line end is no line."
  (let ((utf-8-p t))
    (multiple-value-bind (line cut-p)
        (handler-bind ((encoding-protocol:encoding-transcode-error
                         (lambda (condition)
                           (setf utf-8-p nil)
                           (use-value encoding-protocol:+replacement-character+ condition))))
          (read-line output nil))
      (and line (not cut-p) (values (string-right-trim '(#\Return) line) utf-8-p)))))

(defun pump-lines (process output feed)
  "The reader thread of PROCESS: every line of OUTPUT to the channel FEED, which is closed at
the end, or at the first line that is no UTF-8."
  (unwind-protect
       (handler-case (loop
                       (multiple-value-bind (line utf-8-p) (read-output-line output)
                         (cond ((null line) (return))
                               (utf-8-p (ui-wire:channel-send feed line))
                               (t (setf (process-undecoded process) line)
                                  (return)))))
         ;; a pipe that breaks is the end of what the process said
         (stream-error () nil)
         ;; a stream that offers no restart for a bad byte
         (encoding-protocol:encoding-transcode-error (condition)
           (setf (process-undecoded process) (princ-to-string condition))))
    (ui-wire:channel-close feed)
    (bt:signal-semaphore (process-reader-done process))))

(defun harness-line (process object)
  "The JSON OBJECT as the text of a line, or HARNESS-REQUEST-UNWRITABLE."
  (handler-case (json-protocol:encode object)
    (json-protocol:json-error (condition)
      (error 'harness-request-unwritable :process process :cause condition))))

(defun write-harness-line (process line)
  "Write the text LINE and a line end to PROCESS. A STREAM-ERROR when it is gone."
  (let ((input (process-protocol:stdin (process-handle process))))
    (handler-case (bt:with-lock-held ((process-output-lock process))
                    (write-string line input)
                    (write-char #\Newline input)
                    (finish-output input))
      (encoding-protocol:encoding-transcode-error (condition)
        (error 'harness-request-unwritable :process process :cause condition)))))

;;; ---- Waiting ----

(defun deadline-in (seconds)
  (+ (get-internal-real-time) (ceiling (* seconds internal-time-units-per-second))))

(defun seconds-left (deadline)
  (max 0 (/ (- deadline (get-internal-real-time)) internal-time-units-per-second)))

(defun numbered-channel (process number)
  "The channel NUMBER of PROCESS, made at its first mention: a hello comes before the answer
that names its channel."
  (or (find number (process-channels process) :key #'channel-number)
      (let ((channel (make-instance 'harness-channel :process process :number number)))
        (push channel (process-channels process))
        channel)))

(defun next-event (process seconds)
  "Take the next line of PROCESS, waiting SECONDS at most, and put it on its channel when it
is of one. Returns what PARSE-LINE does; :EOF at the end of the output, NIL when none came."
  (let ((line (ui-wire:channel-receive (process-lines process) :timeout seconds)))
    (case line
      ((nil) nil)
      (:eof (dolist (channel (process-channels process) :eof)
              (setf (channel-open channel) nil)))
      (t (multiple-value-bind (kind value more) (parse-line line)
           (case kind
             (:wire (let ((channel (numbered-channel process value)))
                      (setf (channel-texts channel)
                            (append (channel-texts channel) (list more)))))
             (:closed (setf (channel-open (numbered-channel process value)) nil)))
           (values kind value more))))))

(defun signal-death (process)
  "The output of PROCESS is at its end: see it off and signal HARNESS-PROCESS-DIED."
  (let ((code (stop-harness-process process)))
    (error 'harness-process-died :process process :exit-code code
                                 :stderr (harness-process-stderr process))))

(defun signal-malformed (process line)
  (restart-case (error 'harness-malformed-line :process process :line line)
    (continue () :report "Drop the line and wait on.")))

(defun await (process seconds wanted)
  "Take the lines of PROCESS until WANTED, a function of what PARSE-LINE returns, is true of
one, and return its value. No such line within SECONDS: HARNESS-TIMEOUT. A line that is no
UTF-8: HARNESS-MALFORMED-LINE. A process that ended: HARNESS-PROCESS-DIED."
  (loop with deadline = (deadline-in seconds)
        do (multiple-value-bind (kind value more) (next-event process (seconds-left deadline))
             (case kind
               ((nil) (restart-case (error 'harness-timeout :process process :seconds seconds)
                        (continue ()
                          :report "Wait as long again."
                          (setf deadline (deadline-in seconds)))))
               (:eof (let ((line (shiftf (process-undecoded process) nil)))
                       (if line
                           (signal-malformed process line)
                           (signal-death process))))
               (t (let ((found (funcall wanted kind value more)))
                    (when found (return found))))))))

(defun await-ready (process seconds)
  "Wait for the ready of PROCESS. What comes before it is not the protocol."
  (let ((protocol (await process seconds
                         (lambda (kind value more)
                           (declare (ignore more))
                           (and (eq kind :ready) value)))))
    (unless (eql protocol +harness-protocol+)
      (error 'harness-refused :process process
                              :text (format nil "it speaks protocol ~A, not ~A"
                                            protocol +harness-protocol+)))))

(defun await-answer (process id seconds)
  "The ctl object that answers request ID of PROCESS. An answer to an earlier request is late:
whoever asked has left."
  (loop while (process-malformed process)
        do (signal-malformed process (pop (process-malformed process))))
  (await process seconds
         (lambda (kind value more)
           (case kind
             (:answer (cond ((= value id) more)
                            ((> value id)
                             (signal-malformed process (json-protocol:encode more)))))
             (:malformed (signal-malformed process value))
             (:ready (signal-malformed process "a second ready"))))))

(defun request (process seconds op &rest members)
  "Ask PROCESS for OP with MEMBERS, conses of a name and a JSON value, and return the ctl
object of the answer. An answer that says no: HARNESS-REFUSED."
  (let* ((id (1+ (process-last-id process)))
         (line (harness-line process
                             (list (cons "ctl" (list* (cons "id" id) (cons "op" op) members))))))
    (setf (process-last-id process) id)
    ;; A process that is gone cannot be written to. The wait finds that out, with the code.
    (handler-case (write-harness-line process line)
      (stream-error () nil))
    (let ((answer (await-answer process id seconds)))
      (unless (json-protocol:true-p (json-member answer "ok"))
        (error 'harness-refused :process process
                                :text (let ((text (json-member answer "error")))
                                        (if (stringp text) text "no reason given"))))
      answer)))

;;; ---- The process ----

(defun dart-command (dart arguments)
  "The command of the Dart harness: the program DART with ARGUMENTS."
  (loop
    (let ((file (file-designated dart)))
      (when file
        (return (cons (uiop:native-namestring file) arguments))))
    (setf dart (restart-case (error 'dart-not-found :name (or dart "dart"))
                 (use-value (other)
                   :report "Use the dart at another path."
                   other)))))

(defun temporary-file ()
  "The pathname of a new empty file."
  (uiop:with-temporary-file (:pathname pathname :prefix "ui-flutter-harness" :keep t)
    pathname))

(defun launch-harness (command directory)
  "A HARNESS-PROCESS that runs COMMAND in DIRECTORY. It has not said ready."
  (let ((stderr (temporary-file))
        (handle nil)
        (launched nil))
    (unwind-protect
         (multiple-value-bind (feed lines) (ui-wire:make-memory-channel-pair)
           (setf handle (process-protocol:launch command :directory directory
                                                         :input :stream :output :stream
                                                         :error-output stderr
                                                         :external-format :utf-8
                                                         :process-group t))
           (let ((output (process-protocol:stdout handle))
                 (process (make-instance 'harness-process
                                         :command command :handle handle :lines lines
                                         :stderr-file stderr)))
             (setf (process-reader process)
                   (bt:make-thread (lambda () (pump-lines process output feed))
                                   :name "ui-flutter harness reader")
                   launched t)
             process))
      (unless launched
        (when handle (process-protocol:kill handle :force t :tree t))
        (uiop:delete-file-if-exists stderr)))))

(defun start-harness-process (&key (dart (find-dart)) command directory (timeout 60))
  "Start the Dart harness and return a HARNESS-PROCESS once it said ready.

It runs in a copy in the user's cache directory (HARNESS-DIRECTORY), as `DART
bin/conformance_harness.dart`; the files of this system are only read. With a DIRECTORY, a
package of the caller's, it is `DART run ui_wire:conformance_harness` there, and pub writes
its files into it. COMMAND, a list of a program and its arguments, replaces the command.

No dart: DART-NOT-FOUND, restart USE-VALUE. No copy: HARNESS-COPY-ERROR. No ready within
TIMEOUT seconds: HARNESS-TIMEOUT, restart CONTINUE. The process ends first:
HARNESS-PROCESS-DIED. Output that is no UTF-8 before it is ready: HARNESS-MALFORMED-LINE.
Another protocol: HARNESS-REFUSED. However this is left, but by its value, the process is
stopped."
  (let* ((command (or command
                      (dart-command dart (if directory
                                             '("run" "ui_wire:conformance_harness")
                                             '("bin/conformance_harness.dart")))))
         (process (launch-harness command (or directory (harness-directory))))
         (ready nil))
    (unwind-protect (progn (await-ready process timeout)
                      (setf ready t)
                      process)
      (unless ready (stop-harness-process process :timeout 2)))))

(defun harness-process-alive-p (process)
  "True while PROCESS runs."
  (and (process-protocol:alive-p (process-handle process)) t))

(defun harness-process-exit-code (process)
  "The exit code of PROCESS, or NIL while it runs."
  (process-protocol:exit-code (process-handle process)))

(defun harness-process-stderr (process)
  "What PROCESS wrote on standard error so far, a string."
  (let ((file (process-stderr-file process)))
    (if file
        (uiop:read-file-string file :external-format '(:utf-8 :replacement #\?))
        (process-stderr-text process))))

(defun drop-stderr-file (process)
  "Keep what the file of standard error of PROCESS holds, and delete it."
  (let ((file (process-stderr-file process)))
    (when file
      (setf (process-stderr-text process) (harness-process-stderr process)
            (process-stderr-file process) nil)
      ;; A child of the process may hold the file a moment longer than the process: then one
      ;; file stays in the temporary directory.
      (handler-case (delete-file file)
        (file-error () nil)))))

(defparameter *kill-seconds* 10
  "Seconds a harness process and its children have to be gone once they are killed.")

(defun ended-p (handle seconds)
  "True when the process of HANDLE ends within SECONDS."
  (handler-case (progn (process-protocol:wait handle :timeout seconds) t)
    (process-protocol:process-timeout-error () nil)))

(defun kill-harness (process)
  "Kill PROCESS and its children. True when, within *KILL-SECONDS*, it ended and its reader met
the end of its output, which a child that lives on would hold open."
  (let ((handle (process-handle process))
        (deadline (deadline-in *kill-seconds*)))
    (handler-case (process-protocol:kill handle :force t :tree t)
      ;; whether it went is what the waits say
      (process-protocol:process-error () nil))
    (and (ended-p handle *kill-seconds*)
         (or (not (bt:thread-alive-p (process-reader process)))
             (bt:wait-on-semaphore (process-reader-done process)
                                   :timeout (seconds-left deadline))))))

(defun stop-harness-process (process &key (timeout 10))
  "Close the input of PROCESS, which ends it, and wait; after TIMEOUT seconds kill it and its
children. Idempotent. Returns the exit code. One of them is still there some seconds after the
kill: HARNESS-NOT-STOPPED, restart CONTINUE; a later call tries again."
  (let ((handle (process-handle process)))
    (unless (process-stopped-p process)
      (let ((input (process-protocol:stdin handle)))
        (handler-case (close input)
          (stream-error () (close input :abort t))))
      (ended-p handle timeout)
      ;; Also after an end of its own: a child left behind would hold the pipe open, and the
      ;; reader would wait for it.
      (loop until (kill-harness process)
            do (restart-case (error 'harness-not-stopped :process process
                                                         :seconds *kill-seconds*)
                 (continue () :report "Kill it again and wait as long again.")))
      (setf (process-stopped-p process) t)
      (close (process-protocol:stdout handle))
      (drop-stderr-file process))
    (process-protocol:exit-code handle)))

(defmacro with-harness-process ((var &rest options) &body body)
  "BODY with VAR bound to a process started with OPTIONS (see START-HARNESS-PROCESS), which is
stopped when BODY is left. The values of BODY."
  `(let ((,var (start-harness-process ,@options)))
     (unwind-protect (progn ,@body)
       (stop-harness-process ,var))))

;;; ---- The channel ----

(defun absorb (process)
  "File every line of PROCESS that is there. A bad one is kept for the next wait."
  (loop
    (multiple-value-bind (kind value) (next-event process 0)
      (case kind
        ((nil :eof) (return))
        (:malformed (setf (process-malformed process)
                          (append (process-malformed process) (list value))))))))

(defmethod ui-wire:channel-open-p ((channel harness-channel))
  (absorb (channel-process channel))
  (channel-open channel))

(defmethod ui-wire:channel-send ((channel harness-channel) text)
  (flet ((closed () (error 'ui-wire:wire-channel-closed :channel channel)))
    (unless (channel-open channel) (closed))
    (let ((process (channel-process channel)))
      (handler-case (write-harness-line
                     process
                     (harness-line process (list (cons "wire" text)
                                                 (cons "channel" (channel-number channel)))))
        (stream-error () (closed))))))

(defmethod ui-wire:channel-receive ((channel harness-channel) &key (timeout 0))
  (let ((process (channel-process channel))
        (deadline (deadline-in (or timeout 0))))
    (absorb process)
    (loop
      (cond ((channel-texts channel) (return (pop (channel-texts channel))))
            ((not (channel-open channel)) (return :eof)))
      (let ((left (seconds-left deadline)))
        (when (zerop left) (return nil))
        (multiple-value-bind (kind value) (next-event process left)
          (when (eq kind :malformed)
            (setf (process-malformed process)
                  (append (process-malformed process) (list value)))))))))

(defmethod ui-wire:channel-close ((channel harness-channel))
  (when (ui-wire:channel-open-p channel)
    (setf (channel-open channel) nil)
    (request (channel-process channel) (channel-timeout channel) "break"
             (cons "channel" (channel-number channel))))
  nil)

;;; ---- The harness ----

(defclass dart-harness ()
  ((process :initarg :process :reader dart-harness-process)
   (timeout :initarg :timeout :reader harness-timeout-seconds)
   (channel :initform nil :accessor harness-channel))
  (:documentation "The view of a harness process as the end under test of one script."))

(defun harness-request (harness op &rest members)
  (apply #'request (dart-harness-process harness) (harness-timeout-seconds harness) op members))

(defun release-view (harness op &rest members)
  "Ask for OP, after which the view of before is gone, and its channels with it: they are
closed, whether the process said so of each (ours does) or not."
  (apply #'harness-request harness op members)
  (dolist (channel (process-channels (dart-harness-process harness)))
    (setf (channel-open channel) nil)))

(defun make-dart-harness (process &key setup (timeout 10))
  "A DART-HARNESS on PROCESS for one script: a new view made from SETUP, the script's setup (a
JSON object, or NIL). TIMEOUT: the seconds each request waits for its answer. One process
serves any number of harnesses, one after the other: the view before this one is released, and
its channels are closed."
  (let ((harness (make-instance 'dart-harness :process process :timeout timeout)))
    (release-view harness "make" (cons "setup" (or setup (make-hash-table :test 'equal))))
    harness))

(defmethod ui-wire.conformance:conformance-connect ((harness dart-harness))
  (let ((number (json-member (harness-request harness "connect") "channel"))
        (process (dart-harness-process harness)))
    (unless (integerp number)
      (error 'harness-refused :process process
                              :text "the answer to connect names no channel"))
    (let ((channel (numbered-channel process number)))
      (setf (channel-timeout channel) (harness-timeout-seconds harness)
            (harness-channel harness) channel))))

(defmethod ui-wire.conformance:conformance-break ((harness dart-harness))
  (when (harness-channel harness)
    (ui-wire:channel-close (harness-channel harness))))

(defmethod ui-wire.conformance:conformance-do ((harness dart-harness) op step)
  (declare (ignore op))
  (harness-request harness "do" (cons "step" step))
  nil)

(defmethod ui-wire.conformance:conformance-state ((harness dart-harness))
  (json-member (harness-request harness "state") "state"))

(defmethod ui-wire.conformance:conformance-settle ((harness dart-harness))
  (harness-request harness "settle")
  nil)

(defmethod ui-wire.conformance:conformance-close ((harness dart-harness))
  ;; A process that is gone holds no view.
  (handler-case (release-view harness "close")
    (harness-process-died () nil))
  nil)
