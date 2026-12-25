# Configuration

```lua
require("pdfport").setup({
  default_backend = "auto",          -- "auto" | backend id
  fallback_chain  = {                -- order tried when default_backend = "auto"
    "pdftotext", "pdfplumber", "marker", "docling", "ollama", "tesseract", "claude", "gemini"
  },
  extract_opts = {
    max_pages  = nil,                -- nil = all pages (ollama/tesseract: page 1 only, see BACKENDS.md)
    pages      = nil,                -- page list, e.g. { 1, 2 }, for every extraction that names none
    prompt     = nil,                -- extraction prompt of claude/gemini/ollama; nil = the backend's own
    model      = nil,                -- model of claude/gemini/ollama, whichever runs; before ollama_model
    timeout_ms = nil,                -- nil = each backend's own default (30 s / 60 s / 120 s)
    cache      = true,               -- cache successful extractions across sessions (mtime-invalidated)
  },
  render_opts = {
    mode                = "buffer",  -- "buffer"|"float"|"terminal"|"system"
    split               = "vsplit",  -- "vsplit"|"split"|"tab"|"current"
    focus               = true,
    pages               = nil,       -- pages terminal mode shows when the call names none; nil = page 1
    float_opts          = nil,       -- float mode: width/height/row/col/border/title/title_pos
    terminal_tool       = nil,       -- "chafa"|"kitty"|"imgcat"; nil = the best one found
    terminal_dpi        = 216,       -- pdftoppm rasterization DPI (terminal mode)
    terminal_size_ratio = {          -- fraction of the editor size used by the image
      width  = 0.9,
      height = 0.8,
    },
  },
  create_opts = {
    page_size  = nil,               -- "A5"|"A5 landscape"|"148mm x 210mm"|...; see "Page options"
    margin     = nil,               -- one length for all sides: "20mm" (mm, cm, in, pt)
    dpi        = nil,               -- whole number, 1 to 2400
    fit        = nil,               -- "contain"|"fill"|"native", with page_size
    title      = nil,               -- pandoc only (markdown/text): document title
    toc        = nil,               -- pandoc only: true adds a table of contents
    template   = nil,               -- pandoc only: template file (--template)
    timeout_ms = 60000,             -- creation can run longer than extraction
  },
  create_chain = {                  -- per input-kind producer fallback chain
    image    = { "img2pdf", "magick" },
    markdown = { "pandoc" },
    text     = { "pandoc" },
    html     = { "weasyprint", "chromium" },
    office   = { "soffice" },
    pdf      = { "qpdf", "pdftk", "ghostscript" },  -- merge chain, used by pdfport.merge()
  },
  pdf_engine     = "auto",          -- pandoc --pdf-engine preference:
                                     -- "auto"|"tectonic"|"typst"|"xelatex"|"lualatex"|"pdflatex"
  claude_api_key = nil,              -- or set ANTHROPIC_API_KEY env var
                                     -- passed to ai.nvim per request; never exported
  gemini_api_key = nil,              -- or set GEMINI_API_KEY env var; same handling
  ollama_host    = "http://localhost:11434",
  ollama_model   = "llava",
  auto_open_on_read = false,        -- opt-in BufReadCmd *.pdf: `:e file.pdf` invokes the mode picker
  progress_style = "auto",          -- indicator while a backend extracts; see below
  debug          = false,          -- one trace line per dispatch and per create: path, backend or producer chain, answer, cache hit or miss, ms

  -- One-time "which CLI tools does this plugin want, and why" popup on first
  -- setup() after install (via lib.nvim.deps). false disables it here, in the
  -- spec passed to setup() — no vim.g needed. See the root README.
  deps_popup = true,
})
```

### Validation

Unknown top-level keys and unknown keys inside `extract_opts`/`render_opts`/
`create_opts` (to any nesting depth those tables declare, e.g.
`render_opts.terminal_size_ratio.width`) are rejected before the merge, with
a "did you mean…" hint when one is a plausible typo of a real option; the
corresponding default is kept in force. A value that must be a table
(`fallback_chain`, `extract_opts`, …) but was not is rejected the same way.
So is a value of the right type but out of range -- currently
`render_opts.terminal_dpi` (must be a positive number) and
`render_opts.terminal_size_ratio.width`/`.height` (must be a number in
`(0, 1]`, since they scale `vim.o.columns`/`vim.o.lines`), and the four
[page options](#page-options). Every rejection
is reported once via `vim.notify` and stays visible afterwards under
`:checkhealth pdfport`'s `pdfport: config` section.

Keys that describe one call (`extract_opts.path`, `render_opts.path` and
`.backend_id`, and `create_opts.inputs`, `.text`, `.bufnr`, `.output`,
`.from`, `.producer_id`, `.on_conflict`, `.opts`) have no effect in
`setup()`. They are dropped without a notification; only the health section
names them.

### Page options

`create_opts.page_size`, `.margin`, `.dpi` and `.fit` have no default: unset,
every tool decides as it does without this plugin. A call sets them in its own
`opts`, `false` there switches off the value of `setup()`:

```lua
require("pdfport").create({
  inputs = { "scan.png" },
  opts = { page_size = "A4", margin = "15mm", fit = "contain" },
})
```

The command takes them too, see
[commands.md](commands.md): `:PdfPort create scan.png page_size=A4 margin=15mm`.

- `page_size`: A0 to A6, B4, B5 (ISO), Letter, Legal, Tabloid, in any case and
  optionally followed by `landscape`; or width x height with units, like
  `148mm x 210mm`.
- `margin`: one length for all four sides.
- `fit`: `contain` (the default with `page_size`) shows the whole image, `fill`
  covers the page and cuts the rest off, `native` keeps the image's size.

An invalid value in a call is an error and nothing is started; in `setup()` it is
reported and left out. An option the chosen producer cannot apply is named in a
warning and the PDF is made without it: every time when the call set it, once
per session when it came from `setup()`. Which producer applies what is in
[PRODUCERS.md](FEATURES/PRODUCERS.md#page-options).

### Progress indicator

An extraction is not instant: `marker`, `docling`, `ollama` and `tesseract` run
an OCR/AI pipeline that can take minutes on a large PDF, and
`timeout_ms` is unset by default, so each backend applies its own ceiling (30 s for
`pdftotext`/`pdfplumber`, 60 s for `tesseract`/`ollama`/`claude`/`gemini`, 120 s for
`marker`/`docling`); set it to override all of them. Because extraction is
asynchronous, nothing was on screen while it ran — indistinguishable from a
command that silently did nothing.

`progress_style` picks how that is reported, via
[`lib.nvim.progress`](https://github.com/WKDSteve/lib.nvim/blob/main/lua/lib/nvim/progress/README.md):
`"auto"` (default; prefers fidget.nvim, else `vim.notify`), `"notify"`,
`"statusline"`, `"fidget"`, `"float"`, `"kit"`.

`lib.nvim` is a required dependency of pdfport, so this always works. Two
details worth knowing:

- **It lives in the dispatcher**, not in the backends — so all eight get it,
  and a backend you register yourself does too, for free.
- **It cannot be cancelled.** Backends spawn through `spawn_capture`, which
  does not expose a killable handle, so `"float"`/`"kit"`'s abort prompt would
  close the indicator while the process kept running. `timeout_ms` is the only
  real bound on a runaway extraction. Prefer `"notify"` or `"statusline"` here.

A cache hit starts no indicator at all (it returns immediately), and the
~150ms delay guard means a fast `pdftotext` run never flashes any UI.

See [lua/pdfport/config/DEFAULTS.lua](../lua/pdfport/config/DEFAULTS.lua) for the
authoritative default values and [lua/pdfport/@types/init.lua](../lua/pdfport/@types/init.lua)
for full field types (LSP completion works out of the box via `---@type PdfPort.Config`).

Backends are registered lazily: `setup()` only registers lightweight proxies for the
builtins below, and the real module for a given backend is only `require`d the first time
the resolver actually calls `available()`/`extract()` on it.

## Backends

| ID          | Requires                                    | Output   |
|-------------|---------------------------------------------|----------|
| pdftotext   | `pdftotext` (poppler-utils)                 | plain    |
| pdfplumber  | Python + `pip install pdfplumber`           | plain    |
| marker      | `pip install marker-pdf`                    | Markdown |
| docling     | `pip install docling`                       | Markdown |
| ollama      | ai.nvim, `ollama`, `pdftoppm`, `curl`       | Markdown |
| tesseract   | `tesseract`, `pdftoppm` (OCR fallback)      | plain    |
| claude      | ai.nvim, `curl`, `ANTHROPIC_API_KEY`, `vim.base64` (Neovim 0.10+) | Markdown |
| gemini      | ai.nvim, `curl`, `GEMINI_API_KEY`, `vim.base64` (Neovim 0.10+) | Markdown |

## Creation producers

The reverse direction: something → PDF, via `pdfport.create()`/`:PdfPort create`.

| ID          | Accepts          | Requires                          | Notes                              |
|-------------|------------------|------------------------------------|-------------------------------------|
| img2pdf     | image            | `pip install img2pdf`              | First choice: lossless, embeds source data unchanged |
| magick      | image            | ImageMagick (`magick` on PATH)     | Pragmatic default; recompresses    |
| pandoc      | markdown, text   | `pandoc` + one PDF engine          | Engine auto-detected: tectonic → typst → xelatex → lualatex → pdflatex, or pin one via `pdf_engine` |
| weasyprint  | html             | `pip install weasyprint`           | First choice for HTML: CSS Paged Media |
| chromium    | html             | a Chromium-family browser on PATH or in its default install folder | Fallback: Chrome/Chromium/Brave/Edge |
| soffice     | office           | LibreOffice (`soffice` on PATH, or in its default install folder) | docx/odt/xlsx/pptx in one call     |
| qpdf        | pdf (merge)      | `qpdf` on PATH                     | First choice for `pdfport.merge()` |
| pdftk       | pdf (merge)      | `pdftk` on PATH                    | Merge fallback #2                  |
| ghostscript | pdf (merge)      | `gs`/`gswin64c`/`gswin32c` on PATH | Merge fallback #3, last resort     |

`inputs` (file paths) covers the common case; `text`/`bufnr` (with required `from` + `output`)
are materialized to a temp file via `util/tmpfile.lua` first and cleaned up again once the
producer's result is in — producers only ever see a real path either way.

Producers are registered lazily, the same way as backends: `setup()` only registers
lightweight proxies, and the real module is only `require`d the first time the composer
actually calls `available()`/`create()` on it.

## Caching

Successful extractions are cached across Neovim restarts (`lib.nvim.cache.disk`), keyed by
path + backend id + page-range and invalidated by the source file's mtime — editing the PDF
on disk transparently invalidates its cache entry. A `prompt` or `model` is part of the key
too, because `claude`, `gemini` and `ollama` answer differently when either changes. The path is canonicalized first (absolute,
`..`-free, symlinks resolved), so opening the same file by a relative path, from a file tree
and from its own buffer all hit the one entry. Disable per `setup()` call with
`extract_opts.cache = false`, or clear everything with
`require("pdfport.util.cache").clear()`.

mtime invalidation makes a *stale* entry unreadable but does not remove it, so the store is
capped at 500 entries, evicted oldest-cached-first once exceeded — deleted, renamed and
superseded (path, backend, variant) combinations do not accumulate forever. A loaded entry's
fields are re-validated by type before being trusted; a corrupt one (a hand-edited store, for
instance) is treated as a miss and dropped.
