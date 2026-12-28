;;; -*- lexical-binding: t -*-

(defvar my/theme 'modus-vivendi "Default theme")
(defvar my/font-family "monospace" "Default font")
(defvar my/font-size 12 "Default font size")
(defvar my/cjk-font-family "monospace" "Default CJK font")
(defvar my/eglot-modes nil
  "List of major modes in which to start Eglot automatically.")

(setq custom-file (expand-file-name "custom.el" user-emacs-directory))
(when (file-exists-p custom-file)
  (load custom-file))

(load-theme my/theme t)

(setq inhibit-startup-screen t)
(savehist-mode 1)
(save-place-mode 1)
(setq scroll-conservatively 101)
(setq scroll-margin 8)
(global-auto-revert-mode 1)
(setq-default fill-column 80)
(global-display-fill-column-indicator-mode 1)
(global-display-line-numbers-mode 1)

(setq ring-bell-function 'ignore)
(setq make-backup-files nil)
(setq auto-save-default nil)
(setq use-short-answers t)

(set-language-environment "UTF-8")
(prefer-coding-system 'utf-8)
(set-default-coding-systems 'utf-8)
(set-terminal-coding-system 'utf-8)
(set-keyboard-coding-system 'utf-8)
(setq locale-coding-system 'utf-8)
(set-selection-coding-system (if (eq system-type 'windows-nt) 'utf-16-le 'utf-8))

(electric-pair-mode 1)

(add-to-list 'display-buffer-alist
             '("^\\*eldoc\\b" nil
               (body-function . select-window)))

(when (display-graphic-p)
  (menu-bar-mode -1)
  (tool-bar-mode -1)
  (scroll-bar-mode -1)
  (set-fringe-mode 10)
  (pixel-scroll-precision-mode 1)
  (set-face-attribute 'default nil
                      :family my/font-family
                      :height (* my/font-size 10))
  (dolist (charset '(han kana hangul symbol cjk-misc bopomofo))
    (set-fontset-font (frame-parameter nil 'font)
                      charset
                      (font-spec :family my/cjk-font-family))))

(require 'package)
(setq package-archives '(("melpa"  . "https://melpa.org/packages/")
                         ("gnu"    . "https://elpa.gnu.org/packages/")
                         ("nongnu" . "https://elpa.nongnu.org/nongnu/")))
(package-initialize)

(require 'use-package)

(use-package evil
  :ensure t
  :init
  (setq evil-want-keybinding nil)
  (setq evil-undo-system 'undo-redo)
  :config
  (evil-mode 1)
  (evil-set-leader '(normal visual) (kbd "SPC"))
  (evil-set-command-property 'comment-line :exclude-newline t)
  (evil-define-key 'normal 'global
    (kbd "M-h") 'windmove-left
    (kbd "M-j") 'windmove-down
    (kbd "M-k") 'windmove-up
    (kbd "M-l") 'windmove-right
    (kbd "<leader>bn") 'evil-next-buffer
    (kbd "<leader>bp") 'evil-prev-buffer
    (kbd "<leader>bd") 'evil-delete-buffer
    (kbd "<leader>bh") 'evil-ex-nohighlight
    (kbd "<leader>ff") 'find-file
    (kbd "<leader>fb") 'switch-to-buffer
    (kbd "<leader>gn") 'magit-status
    (kbd "<leader>gb") 'vc-annotate
    (kbd "<leader>op") 'dired-jump
    (kbd "<leader>ot") 'project-eshell
    (kbd "<leader>ou") 'find-file-at-point)
  (evil-define-key 'insert 'global
    (kbd "C-a") 'beginning-of-visual-line
    (kbd "C-e") 'end-of-visual-line
    (kbd "C-k") 'kill-line
    (kbd "C-n") 'next-line
    (kbd "C-p") 'previous-line)
  (evil-define-key '(normal visual) 'global
    (kbd "<leader>kc") 'comment-line))

(use-package evil-collection
  :ensure t
  :after evil
  :config
  (evil-collection-init))

(use-package vertico
  :ensure t
  :init
  (vertico-mode))

(use-package orderless
  :ensure t
  :custom
  (completion-styles '(orderless basic))
  (completion-category-overrides '((file (styles basic partial-completion)))))

(use-package magit
  :ensure t
  :bind ("C-x g" . magit-status))

(use-package corfu
  :ensure t
  :custom
  (corfu-auto t)
  (corfu-auto-delay 0.1)
  (corfu-auto-prefix 1)
  (corfu-quit-at-boundary 'separator)
  :init
  (global-corfu-mode))

(use-package eglot
  :init
  (dolist (mode my/eglot-modes)
    (add-hook (intern (format "%s-hook" mode)) #'eglot-ensure))
  :hook
  (eglot-managed-mode . (lambda () (eglot-inlay-hints-mode -1)))
  :config
  (evil-define-key 'normal eglot-mode-map
    (kbd "<leader>la") 'eglot-code-actions
    (kbd "<leader>li") 'eglot-find-implementation
    (kbd "<leader>ln") 'eglot-rename
    (kbd "<leader>lr") 'xref-find-references
    (kbd "<leader>lt") 'eglot-find-typeDefinition
    (kbd "<leader>ld") 'eglot-find-declaration
    (kbd "<leader>lf") 'xref-find-definitions
    (kbd "<leader>lm") 'eglot-format
    (kbd "<leader>ls") 'xref-find-apropos
    (kbd "<leader>l[") 'flymake-goto-prev-error
    (kbd "<leader>l]") 'flymake-goto-next-error
    (kbd "<leader>fa") 'imenu))
