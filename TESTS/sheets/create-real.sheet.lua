-- Live check: `:PdfPort create` with the real converters of this machine (task pdfport.nvim/abnahme-handlaeufe-der-
-- feature-sheets-mit-echten-programmen, the create point). `pdfport.create` hands each file to recording stand-ins;
-- here the producers run for real: a picture goes through img2pdf (the default producer) and through ImageMagick (the
-- user's own `create_chain`), and each PDF that comes out is opened by poppler's pdfinfo. The other producers (pandoc
-- with an engine, weasyprint, soffice, a Chromium browser) are not on every machine and stay by hand. Without
-- img2pdf, ImageMagick or poppler the sheet is a reported skip (n/a).
local S = 'dofile(vim.fn.getcwd() .. "/TESTS/support/sheet.lua")'
return {
  id = "pdfport.create-real",
  title = "pdfport: :PdfPort create writes a PDF that opens, with the real img2pdf and ImageMagick",
  task = "pdfport.nvim/abnahme-handlaeufe-der-feature-sheets-mit-echten-programmen",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = 'vim.fn.executable("pdfinfo") == 1',
      reason = "pdfinfo (poppler) is not installed here",
    },
    { lua = 'vim.fn.executable("img2pdf") == 1', reason = "img2pdf is not installed here" },
    {
      lua = 'vim.fn.executable("magick") == 1',
      reason = "ImageMagick (magick) is not installed here",
    },
  },
  steps = {
    {
      lua = S
        .. [[.project()
      local out = vim.fn.system({ "magick", "-size", "300x200", "xc:white", "-fill", "black", "-pointsize", "40",
        "-annotate", "+20+110", "CREATE", "picture.png" })
      assert(vim.v.shell_error == 0, "magick could not make the picture: " .. out)
      _G.sheet.setup()]],
      note = "a project with a real picture.png; the default producer chain",
    },
    {
      keys = ":PdfPort create picture.png<CR>",
      ignore_errmsg = true,
      note = "a PDF from the image (img2pdf)",
    },
    {
      wait = [[vim.fn.filereadable("picture.pdf") == 1 and vim.fn.system({ "pdfinfo", "picture.pdf" }):find("Pages:%s+1") ~= nil]],
      timeout = 60000,
      note = "picture.pdf exists and has one page that pdfinfo opens",
    },
    {
      lua = [[vim.fn.delete("picture.pdf")
      _G.sheet.setup({ create_chain = { image = { "magick" } } })]],
      note = "the user's own chain: images through ImageMagick; the first PDF is gone",
    },
    { keys = ":PdfPort create picture.png<CR>", ignore_errmsg = true, note = "the image again" },
    {
      wait = [[vim.fn.filereadable("picture.pdf") == 1 and vim.fn.system({ "pdfinfo", "picture.pdf" }):find("Pages:%s+1") ~= nil]],
      timeout = 60000,
      note = "ImageMagick wrote a PDF that opens too",
    },
  },
  judge = {},
  manual = {
    "pandoc with an engine, weasyprint, soffice and a Chromium browser installed: each :PdfPort create writes a PDF that opens",
  },
}
