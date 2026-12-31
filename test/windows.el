;;; windows.el --- What can run without a sound card and a POSIX shell -*- lexical-binding: t; -*-
;;; Code:
(ert-run-tests-batch-and-exit '(not (or "kanti-plays" "kanti-compilation")))
;;; windows.el ends here
