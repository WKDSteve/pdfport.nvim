-- Live check: `:PdfPort merge` with the real programs of this machine (task pdfport.nvim/abnahme-handlaeufe-der-
-- feature-sheets-mit-echten-programmen, the merge point). `pdfport.merge` hands the files to recording stand-ins; here
-- qpdf, pdftk and Ghostscript write for real, and poppler reads what came out: the pages of both, the first file's
-- first, in the order that was typed. One name has a blank. Without one of the programs a reported skip (n/a).
local S = 'dofile(vim.fn.getcwd() .. "/TESTS/support/sheet.lua")'
return {
  id = "pdfport.merge-real",
  title = "pdfport: :PdfPort merge writes one PDF with the pages of both, with the real qpdf, pdftk and Ghostscript",
  task = "pdfport.nvim/abnahme-handlaeufe-der-feature-sheets-mit-echten-programmen",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = 'vim.fn.executable("pdfinfo") == 1 and vim.fn.executable("pdftotext") == 1',
      reason = "pdfinfo or pdftotext (poppler) is not installed here",
    },
    { lua = 'vim.fn.executable("qpdf") == 1', reason = "qpdf is not installed here" },
    { lua = 'vim.fn.executable("pdftk") == 1', reason = "pdftk is not installed here" },
    { lua = 'vim.fn.executable("gs") == 1', reason = "Ghostscript (gs) is not installed here" },
  },
  steps = {
    {
      lua = S .. [[.project()
      _G.sheet.write_pdf("a.pdf", { "Alpha page one", "Alpha page two" })
      _G.sheet.write_pdf("two b.pdf", { "Beta page one" })
      _G.sheet.setup()]],
      note = "a.pdf with two pages and 'two b.pdf' with one; the default chain (qpdf)",
    },
    { keys = ":PdfPort merge all.pdf a.pdf two\\ b.pdf<CR>", ignore_errmsg = true },
    {
      wait = [[(function()
        if vim.fn.filereadable("all.pdf") == 0 or vim.fn.system({ "pdfinfo", "all.pdf" }):find("Pages:%s+3%s") == nil then return false end
        local text = vim.fn.system({ "pdftotext", "all.pdf", "-" })
        local a, b = text:find("Alpha page two", 1, true), text:find("Beta page one", 1, true)
        return a ~= nil and b ~= nil and a < b
      end)()]],
      timeout = 60000,
      note = "all.pdf has three pages, a.pdf's first",
    },
    {
      keys = ":PdfPort merge turned.pdf two\\ b.pdf a.pdf<CR>",
      ignore_errmsg = true,
      note = "the other way round",
    },
    {
      wait = [[(function()
        if vim.fn.filereadable("turned.pdf") == 0 or vim.fn.system({ "pdfinfo", "turned.pdf" }):find("Pages:%s+3%s") == nil then return false end
        local text = vim.fn.system({ "pdftotext", "turned.pdf", "-" })
        local a, b = text:find("Beta page one", 1, true), text:find("Alpha page one", 1, true)
        return a ~= nil and b ~= nil and a < b
      end)()]],
      timeout = 60000,
      note = "the order is the typed one, not that of the names",
    },
    {
      lua = [[_G.sheet.setup({ create_chain = { pdf = { "pdftk" } } })]],
      note = "the user prefers pdftk",
    },
    { keys = ":PdfPort merge with_pdftk.pdf a.pdf two\\ b.pdf<CR>", ignore_errmsg = true },
    {
      wait = [[(function()
        if vim.fn.filereadable("with_pdftk.pdf") == 0 or vim.fn.system({ "pdfinfo", "with_pdftk.pdf" }):find("Pages:%s+3%s") == nil then return false end
        local text = vim.fn.system({ "pdftotext", "with_pdftk.pdf", "-" })
        local a, b = text:find("Alpha page two", 1, true), text:find("Beta page one", 1, true)
        return a ~= nil and b ~= nil and a < b
      end)()]],
      timeout = 60000,
      note = "pdftk joins them the same way",
    },
    {
      lua = [[_G.sheet.setup({ create_chain = { pdf = { "ghostscript" } } })]],
      note = "the user prefers Ghostscript",
    },
    { keys = ":PdfPort merge with_gs.pdf a.pdf two\\ b.pdf<CR>", ignore_errmsg = true },
    {
      wait = [[(function()
        if vim.fn.filereadable("with_gs.pdf") == 0 or vim.fn.system({ "pdfinfo", "with_gs.pdf" }):find("Pages:%s+3%s") == nil then return false end
        local text = vim.fn.system({ "pdftotext", "with_gs.pdf", "-" })
        local a, b = text:find("Alpha page two", 1, true), text:find("Beta page one", 1, true)
        return a ~= nil and b ~= nil and a < b
      end)()]],
      timeout = 60000,
      note = "Ghostscript joins them the same way",
    },
    {
      expect = [[vim.fn.system({ "pdfinfo", "a.pdf" }):find("Pages:%s+2%s") ~= nil and vim.fn.system({ "pdfinfo", "two b.pdf" }):find("Pages:%s+1%s") ~= nil]],
      note = "the inputs are as they were",
    },
  },
  judge = {},
}
