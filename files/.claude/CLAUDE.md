# Links

I read your output in terminals inside Emacs as well as in Ghostty. There a link's hidden target is lost: only the text on screen can be followed. So whenever you point me to something, write its address out in full:

- Web pages: the bare URL (`https://example.com/page`), not a Markdown link with a label. Name the page in the words around it.
- Files: the absolute path, or one starting with `~/`, with `:LINE` after it when a line matters (`/Users/me/project/file.el:42`). No Markdown link, no path relative to a directory I have to guess.
- Leave a space or a line break after the address. Put a long one on a line of its own, so that it does not wrap.

This is for links meant to be followed. A file you only mention can keep its short name, and documents you write for others keep their own link style.

# Code intelligence

In Python, TypeScript and JavaScript you have a language server (the LSP tool) and the `chiasmus` MCP server. Use the LSP tool to find definitions and references, not grep. Before you rename, move or delete a function, or change its signature, run `chiasmus_graph` with `impact` (or `callers`) on the files involved, and deal with every caller it finds. `chiasmus_map` gives an outline of a codebase you do not know yet. After an edit, a hook reports lint problems in the lines you wrote: fix those before you go on.
