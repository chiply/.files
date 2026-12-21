# bash-lsp

Gives Claude Code the Bash language server, the way the official
`pyright-lsp` and `typescript-lsp` plugins give it theirs: diagnostics
after each edit (shellcheck's, through the server) and symbol lookup in
`.sh` and `.bash` files.  The plugin is only its entry in this
marketplace's `marketplace.json`; this directory is there because a
plugin needs one.

Needs `bash-language-server` on PATH (Brewfile) and, for its
diagnostics, `shellcheck`.  Installed by `install_claude_plugins.sh`.
