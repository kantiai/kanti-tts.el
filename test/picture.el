;;; picture.el --- What a person sees -*- lexical-binding: t; -*-
;;; Code:
(setq inhibit-startup-screen t)
(menu-bar-mode -1) (tool-bar-mode -1) (scroll-bar-mode -1)
(set-face-attribute 'default nil :height 170)
(load-theme 'modus-vivendi t)
(setq kanti-tts-compilation-seconds 1 default-directory "/tmp/coffee/")
(make-directory default-directory t)
(with-temp-file "coffee.c" (insert "#include <stdio.h>\n\nint main(void) {\n    puts(\"Your coffee is ready.\");\n    return 0;\n}\n"))
(with-temp-file "Makefile" (insert "coffee: coffee.c\n\tsleep 3\n\tcc -Wall -o coffee coffee.c\n"))
(find-file "coffee.c")
(advice-add 'kanti-tts-speak :before (lambda (text) (run-at-time 0.3 nil #'message "Kanti says: %s" text)))
(kanti-tts-compilation-mode 1)
(run-at-time 1 nil (lambda () (compile "make")))
;;; picture.el ends here
