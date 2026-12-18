-- Live check: real Tesseract reads a scanned page (task pdfport.nvim/abnahme-handlaeufe-der-feature-sheets-mit-echten-
-- programmen, the OCR point). `pdfport.ocr` runs the same path with a recording stand-in; here nothing is a stand-in:
-- ImageMagick draws a line of text into a picture and writes it as a PDF without a text layer (a "scan"), pdftoppm
-- rasterizes page 1, Tesseract reads it, and `:PdfPort text` shows the words. Without ImageMagick, poppler or Tesseract
-- the sheet is a reported skip (n/a).
local S = 'dofile(vim.fn.getcwd() .. "/TESTS/support/sheet.lua")'
return {
  id = "pdfport.ocr-real",
  title = "pdfport: with the tesseract backend a scanned PDF comes out as readable text (real Tesseract)",
  task = "pdfport.nvim/abnahme-handlaeufe-der-feature-sheets-mit-echten-programmen",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = 'vim.fn.executable("pdftoppm") == 1 and vim.fn.executable("pdfinfo") == 1',
      reason = "pdftoppm and pdfinfo (poppler) are not installed here",
    },
    { lua = 'vim.fn.executable("tesseract") == 1', reason = "tesseract is not installed here" },
    {
      lua = 'vim.fn.executable("magick") == 1',
      reason = "ImageMagick (magick) is not installed here",
    },
  },
  steps = {
    {
      lua = S
        .. [[.project()
      local out = vim.fn.system({ "magick", "-size", "1200x300", "xc:white", "-fill", "black", "-pointsize", "90",
        "-annotate", "+40+180", "SCANNED PAGE 2468", "-units", "PixelsPerInch", "-density", "150", "scan.pdf" })
      assert(vim.v.shell_error == 0, "magick could not make the scan: " .. out)
      _G.sheet.setup({ default_backend = "tesseract", extract_opts = { cache = false } })]],
      note = "a project with scan.pdf, a picture of text in a PDF without a text layer; tesseract is the backend",
    },
    {
      expect = [[vim.fn.system({ "pdftotext", "scan.pdf", "-" }):gsub("%s", "") == ""]],
      note = "the PDF really has no text layer",
    },
    { keys = ":PdfPort text scan.pdf<CR>", note = "extract the scan" },
    {
      wait = [[_G.sheet.window_with("2468", false) ~= nil]],
      timeout = 60000,
      note = "real Tesseract read the number from the rasterized page",
    },
    {
      expect = [[_G.sheet.text(vim.api.nvim_win_get_buf(_G.sheet.window_with("2468", false))):upper():find("SCANNED", 1, true) ~= nil]],
      note = "with the words next to it",
    },
  },
  judge = {},
  manual = {},
}
