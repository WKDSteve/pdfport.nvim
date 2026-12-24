# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in pdfport.nvim and where to read
more. How to use the command is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Concepts and architecture](#concepts-and-architecture)
- [Neovim](#neovim)
- [Tools and libraries](#tools-and-libraries)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Backend** | A tool or service that reads a PDF and returns text or Markdown (`pdftotext`, `marker`, a model, ...). The read direction. | [FEATURES/BACKENDS.md](FEATURES/BACKENDS.md) |
| **Producer** | A tool that writes a PDF, from an image, Markdown, text, HTML or an Office file, or from several PDFs. The write direction. | [FEATURES/PRODUCERS.md](FEATURES/PRODUCERS.md) |
| **Renderer** / mode | How a result reaches the screen: `buffer`, `float`, `system` or `terminal`. `system` and `terminal` extract no text and need no backend. | [FEATURES/RENDERING.md](FEATURES/RENDERING.md) |
| **Fallback chain** | The order in which backends are tried; the first available one is used (`fallback_chain`). Producers have one chain per input kind (`create_chain`). | [FEATURES/CORE.md](FEATURES/CORE.md#resolver-read-side) |
| **Input kind** | What a new PDF is made from: `image`, `markdown`, `text`, `html`, `office`, or `pdf` (merge). Guessed from the file extension. | [FEATURES/CORE.md](FEATURES/CORE.md#composer-write-side) |
| **Merge** | Joining two or more PDFs into one (`:PdfPort merge`), with qpdf, pdftk or Ghostscript. | [commands.md](commands.md) |
| **Mode picker** | The "Open PDF as…" choice that `:PdfPort` shows without a subcommand. | [commands.md](commands.md) |
| **Page range** | The pages to read, such as `1-3,5` (`pages=`). `marker`, `docling`, `claude` and `gemini` cannot select pages. | [commands.md](commands.md) |
| **Partial result** | Text was extracted, but not everything asked for, for example a page range the backend ignores. The reason is notified. | [FEATURES/CORE.md](FEATURES/CORE.md#dispatcher-read-side) |

## Concepts and architecture

| Term | Meaning here | More |
| --- | --- | --- |
| **Text layer** | Text stored in the PDF itself. `pdftotext` reads it; a scanned PDF has none and needs OCR or a model. | [FEATURES/BACKENDS.md](FEATURES/BACKENDS.md#pdftotext-extraction-backend) |
| **OCR** | Recognising text in page images, here with `tesseract` as the last local resort. | [FEATURES/BACKENDS.md](FEATURES/BACKENDS.md#tesseract-ocr-fallback-backend) |
| **Rasterize** | Turning a page into a PNG image with `pdftoppm`, for the terminal renderer, OCR and the Ollama backend. | [FEATURES/CORE.md](FEATURES/CORE.md#rasterization) |
| **Extraction cache** | Results kept across restarts, renewed when the file changes. `extract_opts.cache = false` turns it off. | [FEATURES/CORE.md](FEATURES/CORE.md#caching) |
| **PDF engine** | The program pandoc needs behind it to write a PDF (tectonic, typst or a LaTeX engine). pandoc alone is not enough. | [FEATURES/PRODUCERS.md](FEATURES/PRODUCERS.md#pandoc-creation-producer) |
| **AI backend** | `claude`, `gemini` or `ollama`: extraction through a model, sent by ai.nvim. `claude` and `gemini` send the document to a remote API, `ollama` to the configured host (local by default). | [FEATURES/BACKENDS.md](FEATURES/BACKENDS.md#the-three-ai-backends-and-ainvim) |

## Neovim

| Term | Meaning here | More |
| --- | --- | --- |
| **Health check** | `:checkhealth pdfport`: which backends, producers and renderers can run on this machine. | [health.md](health.md) |

## Tools and libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **poppler** (`pdftotext`, `pdftoppm`) | The usual first tool to install: `pdftotext` is the first backend, `pdftoppm` rasterizes pages. | [requirements.md](requirements.md) |
| **ai.nvim** | Optional: the HTTP path of the three AI backends. Without it they report themselves unavailable. | [ai.nvim](https://github.com/WKDSteve/ai.nvim) |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **ui.nvim** | Optional here: its `ui.kit` draws the mode picker and the page-range prompt; without it `vim.ui.select` and `vim.ui.input` are used. | [ui.nvim](https://github.com/WKDSteve/ui.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
