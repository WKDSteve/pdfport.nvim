# Health

```vim
:checkhealth pdfport
```

Eleven sections. Every backend/producer/renderer is independently `warn` (not
`error`) when its tool is missing — pdfport degrades to whatever chain
member *is* installed, so one missing tool is never fatal on its own.

| Section | Checks |
|---|---|
| `pdfport: core` | Core modules load (`pdfport.platform`, `pdfport.core.registry`, and the rest of the module list) |
| `pdfport: config` | Unknown keys and mistyped option tables the last `setup()` call had to drop (e.g. a misspelled `extract_opts.max_page`, or `fallback_chain` given as a string instead of a list) and keys without effect in `setup()` (e.g. `render_opts.path`) — `ok` if `setup()` accepted everything |
| `pdfport: extraction backends` | First whether [ai.nvim](https://github.com/WKDSteve/ai.nvim) is installed — the HTTP path for `claude`, `gemini` and `ollama`, optional, and reported as info since the other five backends never touch it. Then each entry in `fallback_chain`, in order: `pdftotext` (poppler-utils), `pdfplumber`/`docling` (needs a python3/python/py interpreter first, then the pip package; on Windows an interpreter that is a batch file, as pyenv-win installs it, is named with the reason when it cannot be started safely), `marker` (`marker_single`), `ollama` (binary **and** the daemon actually running on `localhost:11434`), `tesseract` (+ `pdftoppm`), `claude` (a key set via `setup({ claude_api_key = ... })` **or** `ANTHROPIC_API_KEY`, and `vim.base64.encode` — Neovim 0.10+), `gemini` (same, `gemini_api_key`/`GEMINI_API_KEY`) — never the key value itself, only its length |
| `pdfport: creation producers` | `img2pdf`, `magick`, `pandoc` (found **and** a PDF engine — tectonic/typst/xelatex/lualatex/pdflatex — on PATH), `weasyprint`, `chromium` (any Chromium-family browser), `soffice` |
| `pdfport: merge producers` | `qpdf`, `pdftk`, `ghostscript` (`gs`/`gswin64c`/`gswin32c`) — `pdfport.merge()`'s own chain, separate from the creation producers above |
| `pdfport: renderers` | `buffer`/`float` (always `ok`, built in), `system` (the resolved system PDF opener) |
| `pdfport: terminal image renderer` | The best available of `chafa`, `kitten`, `imgcat` — `warn` plus an install list if none is found |
| `pdfport: integrations` | Each optional host plugin: `ok` if loaded, `info` (not `warn`) if not — inactive is not a problem. `netrw` is always `ok` (built-in). `lib.nvim` itself is checked here too (required for `:PdfPort`), and separately [ui.nvim](https://github.com/WKDSteve/ui.nvim)'s `ui.kit` (enhanced mode picker vs. `vim.ui.select` fallback) |
| `pdfport: declared tools (lib.nvim.deps)` | Cross-check against [install.json](install.json) — the same list `:Lib deps show pdfport.nvim` reads |
| `pdfport: registered backends` | The **live** registry from the running `setup()` — an `info` line if `setup()` was never called, otherwise one `ok`/`warn` line per registered backend's actual availability |
| `pdfport: registered producers` | Same, for producers |

On Windows a tool that is a batch file (`.bat`, `.cmd`; pyenv-win installs every pip tool so) is named as one: cmd.exe
reads its command line again, so a file with ``& | < > ^ % ! "`` in its path is not handed to it. The chain goes on with
the next backend or producer then, and says why when none is left. A tool in a folder cmd.exe would take apart is a
warning, it is not started at all.

The two "registered" sections (backends/producers) are the ones that
actually reflect *this session*: the earlier "extraction backends" /
"creation producers" sections probe the filesystem/PATH directly and are
true regardless of whether `setup()` ran, while these two read the live
registry and only say so (`info`) if it's empty.
