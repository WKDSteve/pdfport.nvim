# Producers

The write direction: `pdfport.create()`/`:PdfPort create` (and
`pdfport.merge()`/`:PdfPort merge`) resolve a **producer** through a
per-input-kind fallback chain (`create_chain`) and write a PDF. Mirrors the
read side's shape exactly — `registry.register_producer`,
`core/composer.lua`, lazy-loaded `producers/*.lua` via `make_lazy_producer`
in `producers/init.lua` — so the same mental model applies to both
directions. `setup()` only wires up a lightweight stand-in per producer; the
real module is `require`d the first time the composer's resolver walk
actually calls `available()`/`create()` on it.

Nine builtins across two groups: six **creation** producers (accept an
input kind, write a new PDF — img2pdf, magick, pandoc, weasyprint, chromium,
soffice) and three **merge** producers (accept `"pdf"`, combine several into
one — qpdf, pdftk, ghostscript).

## Page options

What each producer does with `page_size`, `margin`, `dpi` and `fit` (values:
[configuration.md](../configuration.md#page-options)). "no": the option is named
in a warning and the PDF is made without it.

| Producer | `page_size` | `margin` | `dpi` | `fit` |
| --- | --- | --- | --- | --- |
| img2pdf | `--pagesize` | `--border` | `--imgsize`: pixels per inch on the page | `--fit into`/`fill`; `native`: `--imgsize` |
| magick | `-extent` | `-extent`/`-border` | `-density`: pixels per inch on the page | `-resize`, `-extent` |
| pandoc, LaTeX engine | `geometry:paperwidth`/`paperheight` | `geometry:margin` | `--dpi`: inches from pixel sizes | no |
| pandoc, typst | `papersize`: only a name, portrait | `margin`, through a defaults file | `--dpi`, as above | no |
| weasyprint | `@page { size }`, user stylesheet | `@page { margin }`, user stylesheet | `--dpi`: highest resolution of the images | no |
| chromium | no | no | no | no |
| soffice | no | no | `MaxImageResolution`: 75, 150, 300, 600 or 1200 | no |
| qpdf, pdftk | no | no | no | no |
| ghostscript | `-dDEVICEWIDTHPOINTS`/`-dDEVICEHEIGHTPOINTS`, `-dPDFFitPage` | no | `-d...ImageResolution`: highest resolution of the images | `contain` only |

- **`fit` needs `page_size`.** Without a page there is nothing to fit into.
- **img2pdf** embeds the pixels unchanged. With `page_size` it takes `dpi` only
  together with `fit = "native"`, and `margin` only with `contain`. A photo that
  is turned by its EXIF data turns its page too: A5 comes out as A5 landscape.
- **magick** resamples to `dpi`, 300 when only `page_size` is set. `margin`
  needs `page_size` or `dpi`, `native` needs `dpi`.
- **pandoc** with a `template` of your own: size and margin are the template
  variables above, a template that does not use them ignores them.
- **weasyprint**: the two rules are `!important`, so they win over the `@page`
  of the document. `--dpi` needs a weasyprint that has the switch.
- **chromium** follows the `@page { size; margin }` of the HTML; its command
  line has no switch for the page. **soffice** prints the page the document
  defines. The JSON form of the export filter needs LibreOffice 7.4 or later.
- **ghostscript** turns a landscape page to fit a portrait one.
- **On Windows, when the tool is a batch file** (`.bat`, `.cmd`), a word with
  `%`, `^` or `"` is not handed to it, because cmd.exe would read it. That
  concerns img2pdf with `fit = "native"` without `dpi`, magick with
  `fit = "fill"` and soffice with `dpi`. The call ends with the error "... is a
  batch file and was not started: ...", no PDF is made and the next producer of
  the chain is not tried. What helps: the tool's `.exe` on the PATH before the
  batch file, or another setting: `dpi` along with `native` for img2pdf,
  `contain` for magick, no `dpi` for soffice.

## img2pdf creation producer

Wraps `img2pdf` (`pip install img2pdf`) — lossless, no recompression. First
choice for image inputs in the default `create_chain.image`.

- **Module:** `lua/pdfport/producers/img2pdf.lua`
- **Accepts:** `image`
- **Requires:** `pip install img2pdf`

## magick creation producer

Wraps ImageMagick's `magick` CLI. Pragmatic default/fallback for image
inputs when img2pdf isn't installed; recompresses rather than staying
lossless.

- **Module:** `lua/pdfport/producers/magick.lua`
- **Accepts:** `image`
- **Requires:** ImageMagick (`magick` on PATH)

## pandoc creation producer

Wraps `pandoc`, auto-detecting a PDF engine in priority order: tectonic ->
typst -> xelatex -> lualatex -> pdflatex (`platform.first_available`). The
only producer registered for markdown and text inputs in the default
`create_chain`.

- **Module:** `lua/pdfport/producers/pandoc.lua`
- **Accepts:** `markdown`, `text`
- **Requires:** `pandoc` + one of the PDF engines above on PATH

## weasyprint creation producer

Wraps `weasyprint` (`pip install weasyprint`) for HTML input — first choice
in `create_chain.html`: clean CSS Paged Media support without needing a
browser installed.

- **Module:** `lua/pdfport/producers/weasyprint.lua`
- **Accepts:** `html`
- **Requires:** `pip install weasyprint`

## chromium creation producer

Fallback HTML producer when weasyprint isn't available: headless
print-to-pdf via any Chromium-family browser (Chrome, Chromium, Brave, Edge),
resolved through `lib.nvim.deps` with the names and default install paths that
[`install.json`](../install.json) declares for `chrome`.

A browser that may not write the output still exits 0. For every producer a
success therefore needs the file: when it is missing, empty, or unchanged
since before the run, `create()` and `merge()` answer with an error.

- **Module:** `lua/pdfport/producers/chromium.lua`
- **Accepts:** `html`
- **Requires:** a Chromium-family browser on PATH or in its default install folder

## soffice creation producer

Wraps LibreOffice's `soffice` CLI. The only producer registered for
`office` inputs — handles docx/odt/xlsx/pptx in one call, converting via a
scratch directory.

- **Module:** `lua/pdfport/producers/soffice.lua`
- **Accepts:** `office`
- **Requires:** LibreOffice (`soffice` on PATH, or in its default install folder)

**Also used from outside this plugin.**
[hover.nvim](https://github.com/WKDSteve/hover.nvim) calls
`can_create("office")` and then `create()` to preview an office document:
there is no way to show a `.docx` in a float, but there is a way to show a
PDF, so it converts one into the other and rasterizes page 1 through
`render_page()`. That path is opt-in there (`:Hover office on`) precisely
because this producer starts LibreOffice, which is seconds on a first run —
worth knowing if a bug report says "the hover freezes on Word documents".

`can_create("office")` is asked *first*, which is why "LibreOffice is not
installed" arrives there as a sentence in the float rather than as a failed
conversion.

## qpdf merge producer

First choice in `create_chain.pdf` (used by `pdfport.merge()`): exact
concatenation, no re-encoding of page content.

- **Module:** `lua/pdfport/producers/qpdf.lua`
- **Accepts:** `pdf`
- **Requires:** `qpdf` on PATH

## pdftk merge producer

Merge fallback #2, tried after qpdf.

- **Module:** `lua/pdfport/producers/pdftk.lua`
- **Accepts:** `pdf`
- **Requires:** `pdftk` on PATH

## ghostscript merge producer

Merge fallback #3, last resort — recompresses page content rather than
concatenating exactly.

- **Module:** `lua/pdfport/producers/ghostscript.lua`
- **Accepts:** `pdf`
- **Requires:** `gs`/`gswin64c`/`gswin32c` (`platform.first_available`) on PATH

## Custom producer registration

Any Lua table shaped like `{ id, accepts, available(), create(req) }` can be
registered via `pdfport.register_producer()`, participating in the same
per-kind fallback chain as the nine builtins.

A producer that applies page options says so with
`page_options = { page_size = true, margin = "why not", ... }`. It finds the
checked values in `req.page_layout` (sizes in mm); an option that is not `true`
is named in a warning. The optional `page_args(layout, inputs)` returns
`{ args, ignored, file }`: words for the command line (handed to `create` as
`req.page_args`), reasons for a combination it cannot apply, and a temporary
file to remove after the run.

- **Module:** `lua/pdfport/init.lua` (`M.register_producer`), `lua/pdfport/core/registry.lua` (`M.register_producer`), `lua/pdfport/producers/init.lua` (`M.load_custom`)
