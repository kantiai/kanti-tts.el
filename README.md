# Emacs, read aloud

Your compile is done. Emacs tells you, out loud, while you look at something else.

![Emacs after a compilation: the voice says that it finished](preview.png)

A small English voice for Emacs. 254 KB, on your computer, with no account and no network request when it speaks.

**[Hear it first](https://kantiai.com/?utm_source=emacs&utm_medium=listing)**: type a sentence and listen in your browser.

## Install

Emacs 29 or newer. Paste this into `*scratch*` and press `C-x C-e` after the last bracket:

```elisp
(package-vc-install "https://github.com/kantiai/kanti-tts.el")
```

Then `M-x kanti-tts-speak RET Your coffee is ready. RET`

That is all: the voice program for Linux, macOS and Windows is in the package.

Emacs 27 and 28: clone this repository, add its folder to `load-path` and `(require 'kanti-tts)`.

## Set it up

```elisp
(kanti-tts-compilation-mode 1)                       ; say when a long compile is done
(global-set-key (kbd "C-c v") #'kanti-tts-read-dwim) ; read the region or paragraph, press again to stop
(global-set-key (kbd "C-c e") #'kanti-tts-read-error); read the error on this line
```

| Command | What it does |
|---|---|
| `kanti-tts-read-dwim` | Reads the region, or the paragraph at point. Again: stops |
| `kanti-tts-read-error` | Reads the Flymake or Flycheck errors of this line |
| `kanti-tts-compilation-mode` | "Compilation finished after 42 seconds." |
| `kanti-tts-speak` | Speaks what you type. From Lisp: `(kanti-tts-speak "Done.")` |
| `kanti-tts-write-wav` | Writes the region to a WAV file, 24 kHz mono |
| `kanti-tts-stop` | Stops |

A hook for Org timers:

```elisp
(add-hook 'org-timer-done-hook (lambda () (kanti-tts-speak "Time is up.")))
```

English only. On Linux it plays through `paplay`, `pw-play`, `aplay` or `ffplay`.

## Tested

[Every change runs in the real Emacs](.github/workflows/test.yml): 27.2, 28.2, 29.4 and 30.2 on Linux, and 30.2 on macOS and Windows. 50 sentences are compared sample for sample.

## Licence

Apache-2.0. The voice comes from the [Kanti SDK](https://github.com/kantiai/kanti-sdk), with `NOTICE` and `CMUDICT-LICENSE`.
