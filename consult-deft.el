;;; consult-deft.el --- Consult-based notes search like deft  -*- lexical-binding: t; -*-

;; This file implements a deft-like notes search using consult's async
;; infrastructure.  It ripgreps the contents of a notes directory, but
;; displays each matched file as a single candidate whose title is the
;; file's first line.

(require 'consult)

;;; Customization

(defgroup consult-deft nil
  "Consult-based notes search."
  :group 'consult)

(defcustom consult-deft-directory "~/Notes"
  "Directory containing notes files."
  :type 'directory)

(defcustom consult-deft-file-pattern nil
  "Glob pattern(s) to filter files by name before searching content.
Can be a single string like \"*.md\" or a list of strings like
'(\"*.org\" \"*.md\").  Passed to ripgrep as multiple -g flags.
If nil, search all files."
  :type '(choice (const :tag "All files" nil)
                 string
                 (repeat string)))

(defun consult-deft--default-new-file (title)
  "Default function to generate a new note file name and first line.
Called with TITLE.  Returns a cons cell (FILENAME . FIRST-LINE).
FILENAME should not include a directory."
  (cons (format-time-string "%Y%m%d-%H%M%S.md")
        (if (length> title 0)
            (concat "# " title "\n\n")
          title)))

(defcustom consult-deft-new-file-function
  #'consult-deft--default-new-file
  "Function to generate a new note file name and first line.
Called with TITLE.  Should return a cons cell (FILENAME . FIRST-LINE).
FILENAME should not include a directory — the caller will prepend the
notes directory."
  :type 'function)

(defcustom consult-deft-args
  '("rg" "--line-buffered" "--color=never" "--smart-case" "-l"
    "--sortr" "modified" "--path-separator" "/")
  "Command line arguments for ripgrep in `consult-deft'.
The flag `-l' (or `--files-with-matches') is required so that ripgrep
outputs one file name per match instead of individual match lines.
`--sortr modified' ensures the newest files appear first."
  :type '(choice string (repeat (choice string sexp))))

;;; Builder

(defun consult-deft--builder (paths)
  "Create a command line builder for searching notes across PATHS."
  (let* ((cmd (consult--build-args consult-deft-args))
         (globs (when consult-deft-file-pattern
                  (mapcan (lambda (g) (list "-g" g))
                          (if (listp consult-deft-file-pattern)
                              consult-deft-file-pattern
                            (list consult-deft-file-pattern))))))
    (lambda (input)
      (pcase-let* ((`(,arg . ,opts) (consult--command-split input))
                   (flags (append cmd opts)))
        (let ((arg (or arg ""))
              (base-cmd (append cmd globs)))
          (if (string= arg "")
              (append (remove "-l" base-cmd) (list "--files") opts paths)
            (if (or (member "-F" flags) (member "--fixed-strings" flags))
                (append base-cmd (list "-F" "-e" arg) opts paths)
              (pcase-let ((`(,re . _) (consult--compile-regexp arg 'extended nil)))
                (when re
                  (append base-cmd
                          (list "-e" (consult--join-regexps re 'extended))
                          opts
                          paths))))))))))

;;; Transform

(defun consult-deft--read-file (file)
  "Read FILE and return a cons cell (TITLE . CONTENT).
TITLE is the first line with leading # stripped.
CONTENT is the remainder flattened into a single line.
If the file cannot be read, TITLE falls back to the file name."
  (let ((file (expand-file-name file)))
    (with-temp-buffer
      (condition-case nil
          (progn
            (insert-file-contents file nil 0 4096)
            (goto-char (point-min))
            (let ((title (string-trim
                          (buffer-substring-no-properties
                           (point) (line-end-position)))))
              (setq title (replace-regexp-in-string "^#+\\s-*" "" title))
              (when (string= title "")
                (setq title (file-name-nondirectory file)))
              (forward-line 1)
              (skip-chars-forward " \t\n\r")
              (let ((content (string-trim
                              (replace-regexp-in-string
                               "[\n\r\t]+" " "
                               (buffer-substring-no-properties (point) (point-max))))))
                (cons title content))))
        (error (cons (file-name-nondirectory file) ""))))))

(defun consult-deft--transform ()
  "Return an async transformer that maps file names to date + title + content.
The original file name is stored in the `consult--candidate' property."
  (consult--async-map
   (lambda (file)
     (let* ((file-info (consult-deft--read-file file))
            (title (car file-info))
            (content (cdr file-info))
            (mtime (nth 5 (file-attributes (expand-file-name file))))
            (date (if mtime (format-time-string "%Y-%m-%d" mtime) "????-??-??")))
       (when (string= title "")
         (setq title (file-name-nondirectory file)))
       (propertize
        (concat
         (propertize date 'face 'consult-line-number)
         "  "
         (propertize title 'face 'consult-file)
         "  "
         (propertize content 'face 'consult-grep-context))
        'consult--candidate file)))))

(defun consult-deft--lookup (selected candidates &rest _)
  "Lookup SELECTED in CANDIDATES, returning the file path or a new-note marker."
  (or (consult--lookup-candidate selected candidates)
      (cons 'new (string-trim selected "[# ]+" "[# ]+"))))

(defun consult-deft--preview-state ()
  "Return a Consult-compatible preview state function for notes."
  (let ((preview (consult--file-preview)))
    (lambda (action cand)
      (funcall preview action
               (and (stringp cand)
                    (or (get-text-property 0 'consult--candidate cand)
                        ;; Async preview may hand us the raw rg output
                        ;; before/without the transformed display string.
                        cand))))))

;;; Command

;;;###autoload
(defun consult-deft (&optional dir initial)
  "Search notes with ripgrep, showing the first line of each file as its title.

Press RET to open the selected existing note.
Type new text and press RET to create a new note.
The file name is generated by `consult-deft-new-file-function'.

With no prefix argument, search `consult-deft-directory'.
With a prefix argument, prompt for a directory first.
INITIAL is optional initial input for the minibuffer."
  (interactive
   (list (if current-prefix-arg
             nil
           (or consult-deft-directory default-directory))))
  (pcase-let* ((`(,prompt ,paths ,dir) (consult--directory-prompt "Notes" dir))
               (default-directory dir)
               (builder (consult-deft--builder paths)))
    (let ((result (consult--read
                   (consult--process-collection builder
                     :transform (consult-deft--transform)
                     :min-input 0
                     :file-handler t)
                   :prompt prompt
                   :initial initial
                   :require-match nil
                   :lookup #'consult-deft--lookup
                   :state (consult-deft--preview-state)
                   :category 'file
                   :sort nil)))
      (pcase result
        ((pred stringp)
         (find-file result))
        (`(new . ,title)
         (let* ((name+line (funcall consult-deft-new-file-function title))
                (filename (car name+line))
                (first-line (cdr name+line))
                (new-file (expand-file-name filename dir)))
           (find-file new-file)
           (unless (file-exists-p new-file)
             (insert first-line))))))))

(provide 'consult-deft)
;;; consult-deft.el ends here
