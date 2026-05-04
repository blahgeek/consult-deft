# consult-deft

> **Vibe-coded**

A [deft](https://jblevins.org/projects/deft/)-like notes search for Emacs,
built on [consult](https://github.com/minad/consult).

Searches your notes directory with ripgrep and shows one line per file:
`DATE  TITLE  CONTENT_PREVIEW`, sorted by most recently modified.

## Install

Requires Emacs 28+, `consult`, and `ripgrep` (`rg`).

```elisp
(use-package consult-deft
  :load-path "~/path/to/consult-deft"
  :bind ("C-c n" . consult-deft)
  :custom
  (consult-deft-directory "~/notes")
  (consult-deft-file-pattern '("*.md" "*.org")))
```

## Usage

`M-x consult-deft`

| In the minibuffer | Result |
|---|---|
| Type to filter | ripgrep searches file contents live |
| `RET` on existing candidate | Open that note |
| Type new text + `RET` | **Create a new note** |
| `C-g` | Cancel |

## Creating new notes

When your input doesn't match any file, `RET` creates one.
Default file name is `%Y%m%d-%H%M%S.md` with `# Title` as the first line.

Customize with `consult-deft-new-file-function`:

```elisp
(setq consult-deft-new-file-function
      (lambda (title)
        (cons (concat (format-time-string "%Y-%m-%d-") title ".org")
              (concat "* " title "\n\n"))))
```

The function receives the user's input and returns `(FILENAME . FIRST-LINE)`.

## Customization

| Variable | Default | Description |
|---|---|---|
| `consult-deft-directory` | `~/Notes` | Notes directory |
| `consult-deft-file-pattern` | `nil` | Glob filter(s), e.g. `'("*.md")` |
| `consult-deft-new-file-function` | `consult-deft--default-new-file` | New note filename + content generator |
| `consult-deft-args` | `...` | ripgrep arguments |
