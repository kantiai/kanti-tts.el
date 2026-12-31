;;; kanti-tts.el --- Speak text with a small offline voice -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Kanti AI

;; Author: Kanti AI <desk@kantiai.com>
;; Assisted-by: Claude:claude-opus-5-6
;; URL: https://github.com/kantiai/kanti-tts.el
;; Version: 1.0.1
;; Package-Requires: ((emacs "27.1"))
;; Keywords: multimedia, convenience
;; SPDX-License-Identifier: Apache-2.0

;;; Commentary:

;; Emacs reads aloud: a region, a paragraph, the error at point, and
;; "Compilation finished in 42 seconds" when you have looked away.
;; The voice is Kanti Tiny.  It is 254 KB, speaks English and runs on
;; your computer, with no account and no network request.
;;
;;   M-x kanti-tts-read-dwim          region, or the paragraph at point
;;   M-x kanti-tts-read-error         the Flymake or Flycheck error here
;;   M-x kanti-tts-stop               be quiet
;;   M-x kanti-tts-compilation-mode   say when a long compile is done
;;
;; A package installed from the repository finds the voice program in its
;; own folder.  From MELPA, install it with: npm install -g kanti-tts

;;; Code:

(require 'subr-x)
(require 'thingatpt)

(declare-function flymake-diagnostics "flymake" (&optional beg end))
(declare-function flymake-diagnostic-text "flymake" (diag &rest parts))
(declare-function flycheck-overlay-errors-at "flycheck" (pos))
(declare-function flycheck-error-message "flycheck" (err))

(defvar w32-ansi-code-page)

(defgroup kanti-tts nil
  "Speak text with a small offline voice."
  :group 'multimedia
  :prefix "kanti-tts-")

(defcustom kanti-tts-program nil
  "The voice program, or nil to find it.
Nil means the program in this package's folder, then `kanti-tts' on PATH."
  :type '(choice (const :tag "Find it" nil) file))

(defcustom kanti-tts-player nil
  "Command that plays a WAV file, as a list of strings, or nil to find one.
The name of the file is added at the end."
  :type '(choice (const :tag "Find one" nil) (repeat string)))

(defcustom kanti-tts-seed nil
  "A number for another way of saying the same words, or nil.
The same number always gives the same sound."
  :type '(choice (const :tag "Default" nil) integer))

(defcustom kanti-tts-compilation-seconds 5
  "Say that a compilation is done only if it took this many seconds."
  :type 'number)

(defconst kanti-tts--folder
  (file-name-directory (or load-file-name buffer-file-name default-directory))
  "Where this package is installed.")

(defvar kanti-tts--queue nil "Pieces of text that wait.")
(defvar kanti-tts--process nil "The process that speaks now.")

(defun kanti-tts--program ()
  "Return the voice program or signal an error that says what to do."
  (let* ((arm (string-match-p "\\`\\(aarch64\\|arm64\\)" system-configuration))
         (own (expand-file-name
               (pcase system-type
                 ('darwin (if arm "bin/darwin-arm64/kanti-tts" "bin/darwin-x86_64/kanti-tts"))
                 ('windows-nt "bin/windows-x86_64/kanti-tts.exe")
                 (_ (if arm "bin/linux-aarch64/kanti-tts" "bin/linux-x86_64/kanti-tts")))
               kanti-tts--folder)))
    (or (and kanti-tts-program (executable-find kanti-tts-program))
        (and (not kanti-tts-program) (file-executable-p own) own)
        (and (not kanti-tts-program) (executable-find "kanti-tts"))
        (user-error "No voice program found.  Run: npm install -g kanti-tts"))))

(defun kanti-tts--player (wav)
  "Return the command that plays WAV."
  (cond
   (kanti-tts-player (append kanti-tts-player (list wav)))
   ((eq system-type 'darwin) (list "afplay" wav))
   ((eq system-type 'windows-nt)
    (list "powershell" "-NoProfile" "-NonInteractive" "-Command"
          (format "(New-Object System.Media.SoundPlayer '%s').PlaySync()"
                  (replace-regexp-in-string "'" "''" wav t t))))
   ((executable-find "paplay") (list "paplay" wav))
   ((executable-find "pw-play") (list "pw-play" wav))
   ((executable-find "aplay") (list "aplay" "-q" wav))
   ((executable-find "ffplay") (list "ffplay" "-nodisp" "-autoexit" "-loglevel" "quiet" wav))
   (t (user-error "No sound player found.  Set `kanti-tts-player'"))))

(defun kanti-tts--pieces (text)
  "Cut TEXT into pieces of whole sentences, so a long text starts at once."
  (let (pieces)
    (with-temp-buffer
      (insert (string-trim (replace-regexp-in-string "[ \t\n\r\f]+" " " text)))
      (goto-char (point-min))
      (while (not (eobp))
        (let ((from (point)))
          (forward-char (min 300 (- (point-max) (point))))
          (unless (eobp)
            (cond ((re-search-backward "[.!?;] " from t) (forward-char 2))
                  ((re-search-backward " " (1+ from) t) (forward-char 1))))
          (push (string-trim (buffer-substring-no-properties from (point))) pieces))))
    (delete "" (nreverse pieces))))

(defun kanti-tts--command (text wav)
  "Return the command that writes TEXT, spoken, to the file WAV."
  ;; A leading space keeps a text such as "-5 degrees" from looking like an option.
  (append (list (kanti-tts--program)
                (if (string-prefix-p "-" text) (concat " " text) text)
                wav)
          (and kanti-tts-seed (list "--seed" (number-to-string kanti-tts-seed)))))

(defun kanti-tts--run (command wav next)
  "Run COMMAND, then call NEXT.  Delete WAV if it goes wrong."
  (let ((errors (generate-new-buffer " *kanti-tts*"))
        (coding-system-for-write (kanti-tts--coding)))
    (setq kanti-tts--process
          (make-process
           :name "kanti-tts" :command command :buffer errors :connection-type 'pipe :noquery t
           :sentinel
           (lambda (process _event)
             (unless (process-live-p process)
               (let ((problem (and (/= 0 (process-exit-status process))
                                   (with-current-buffer errors (string-trim (buffer-string))))))
                 (kill-buffer errors)
                 (cond
                  ((not (eq process kanti-tts--process)) (delete-file wav)) ; stopped
                  (problem
                   (delete-file wav)
                   (setq kanti-tts--process nil kanti-tts--queue nil)
                   (message "Kanti could not speak: %s" problem))
                  (t (setq kanti-tts--process nil)
                     (funcall next))))))))))

(defun kanti-tts--next ()
  "Speak the next piece that waits."
  (when (and kanti-tts--queue (not kanti-tts--process))
    (let ((wav (make-temp-file "kanti-tts-" nil ".wav")))
      (kanti-tts--run (kanti-tts--command (pop kanti-tts--queue) wav) wav
                      (lambda ()
                        (kanti-tts--run (kanti-tts--player wav) wav
                                        (lambda ()
                                          (delete-file wav)
                                          (kanti-tts--next))))))))

(defun kanti-tts--coding ()
  "Return how a program gets its arguments: Windows wants its own code page."
  (if (boundp 'w32-ansi-code-page) (intern (format "cp%d" w32-ansi-code-page)) 'utf-8))

;;;###autoload
(defun kanti-tts-speak (text)
  "Speak TEXT.  Emacs stays free while it speaks."
  (interactive "sSpeak: ")
  (let ((pieces (kanti-tts--pieces text)))
    (unless pieces (user-error "There is no text to speak"))
    (kanti-tts--program)
    (setq kanti-tts--queue (append kanti-tts--queue pieces))
    (kanti-tts--next)))

;;;###autoload
(defun kanti-tts-write-wav (text file)
  "Write TEXT, spoken, to FILE: a WAV file, 24 kHz mono."
  (interactive
   (list (if (use-region-p)
             (buffer-substring-no-properties (region-beginning) (region-end))
           (read-string "Speak: "))
         (read-file-name "Write to WAV file: ")))
  (setq file (expand-file-name file))
  (when (string-empty-p (string-trim text)) (user-error "There is no text to speak"))
  (with-temp-buffer
    (let* ((coding-system-for-write (kanti-tts--coding))
           (command (kanti-tts--command (string-trim text) file))
           (status (apply #'call-process (car command) nil t nil (cdr command))))
      (unless (eq status 0)
        (error "Kanti could not speak: %s" (string-trim (buffer-string))))))
  file)

;;;###autoload
(defun kanti-tts-stop ()
  "Stop speaking and forget what waits."
  (interactive)
  (setq kanti-tts--queue nil)
  (let ((process kanti-tts--process))
    (setq kanti-tts--process nil)
    (when (process-live-p process) (delete-process process))))

;;;###autoload
(defun kanti-tts-read-dwim ()
  "Read the region aloud, or the paragraph at point.  Stop if it already speaks."
  (interactive)
  (if kanti-tts--process
      (kanti-tts-stop)
    (kanti-tts-speak (if (use-region-p)
                         (buffer-substring-no-properties (region-beginning) (region-end))
                       (or (thing-at-point 'paragraph t) "")))))

;;;###autoload
(defun kanti-tts-read-error ()
  "Read the Flymake or Flycheck errors of this line aloud."
  (interactive)
  (let ((errors
         (append
          (and (bound-and-true-p flymake-mode)
               (mapcar #'flymake-diagnostic-text
                       (flymake-diagnostics (line-beginning-position) (line-end-position))))
          (and (bound-and-true-p flycheck-mode)
               (delq nil (mapcar #'flycheck-error-message (flycheck-overlay-errors-at (point))))))))
    (kanti-tts-speak (if errors
                         (format "Line %d. %s" (line-number-at-pos) (string-join errors ". "))
                       "No error on this line."))))

(defvar-local kanti-tts--compilation-start nil)

(defun kanti-tts--compilation-start (_process)
  "Remember when the compilation began."
  (setq kanti-tts--compilation-start (float-time)))

(defun kanti-tts--compilation-finish (buffer status)
  "Say how the compilation in BUFFER went.  STATUS is what Emacs says of it."
  (let* ((start (buffer-local-value 'kanti-tts--compilation-start buffer))
         (seconds (if start (- (float-time) start) 0)))
    ;; Grep and friends also run as compilations: only speak for real ones.
    (when (and start (>= seconds kanti-tts-compilation-seconds)
               (with-current-buffer buffer (eq major-mode 'compilation-mode)))
      (kanti-tts-speak (format "Compilation %s after %s."
                               (if (string-prefix-p "finished" status) "finished" "failed")
                               (format-seconds "%H, %M, %z%S" (max 1 (round seconds))))))))

;;;###autoload
(define-minor-mode kanti-tts-compilation-mode
  "Say when a long compilation is done, and whether it worked."
  :global t
  (if kanti-tts-compilation-mode
      (progn
        (add-hook 'compilation-start-hook #'kanti-tts--compilation-start)
        (add-hook 'compilation-finish-functions #'kanti-tts--compilation-finish))
    (remove-hook 'compilation-start-hook #'kanti-tts--compilation-start)
    (remove-hook 'compilation-finish-functions #'kanti-tts--compilation-finish)))

(provide 'kanti-tts)
;;; kanti-tts.el ends here
