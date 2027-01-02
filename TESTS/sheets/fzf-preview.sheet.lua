-- Live check in a real terminal (engine "pty"): pdfport's preview function in a real fzf-lua file list
-- (task pdfport.nvim/abnahme-handlaeufe-der-feature-sheets-mit-echten-programmen, the fzf point). fzf must not wait, so
-- the first look at a PDF says that it is being read, and the text stands there when the cursor comes back; another file
-- says that there is no preview. The name of the PDF has a blank. Needs fzf, fzf-lua and poppler: no `feature`.
return {
  id = "pdfport.fzf-preview",
  title = "pdfport: the preview of a PDF in fzf-lua's file list",
  task = "pdfport.nvim/abnahme-handlaeufe-der-feature-sheets-mit-echten-programmen",
  engine = "pty",
  sizes = { { rows = 30, cols = 140 } },
  requires = {
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the fzf program is not on PATH" },
    {
      lua = [[vim.fn.executable("pdftotext") == 1]],
      reason = "pdftotext (poppler) is not installed here",
    },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/support/sheet.lua").plugin_dir("fzf-lua") ~= nil]],
      reason = "fzf-lua is not installed here",
    },
  },
  steps = {
    {
      lua = [[local sheet = dofile(vim.fn.getcwd() .. "/TESTS/support/sheet.lua")
      vim.opt.rtp:append(sheet.plugin_dir("fzf-lua"))
      sheet.project()
      vim.fn.delete("doc.pdf")
      vim.fn.rename("notes.md", "b.txt")
      vim.cmd("enew")
      sheet.write_pdf("a b.pdf", sheet.PAGES)
      sheet.setup()
      -- fzf-lua hands the editor's server to fzf's helper; a pty child may only have one by a relative name on POSIX
      -- (testing.nvim docs/SHEETS.md, Pty sheets), so it gets a short one, which the last step removes
      if vim.fn.has("win32") == 0 then
        vim.g.fzf_lua_server = vim.fn.serverstart("/tmp/pdfport-fzf-" .. vim.fn.getpid())
      end
      _G.extracted = 0
      local pdfport = require("pdfport")
      local extract = pdfport.extract
      pdfport.extract = function(...)
        _G.extracted = _G.extracted + 1
        return extract(...)
      end]],
      note = "a folder with 'a b.pdf' and b.txt",
    },
    {
      lua = [[vim.schedule(function()
        require("fzf-lua").fzf_exec({ "a b.pdf", "b.txt" }, {
          prompt = "Files> ",
          cwd = vim.fn.getcwd(),
          preview = require("pdfport").fzf().preview_fn({ max_pages = 3 }),
          winopts = { preview = { layout = "horizontal", hidden = false } },
        })
      end)]],
      note = "the list, with pdfport's preview",
    },
    { see = "Files>", timeout = 15000, note = "fzf runs in a terminal of the editor" },
    {
      see = "extracting... (come back",
      timeout = 15000,
      note = "the PDF is read in the background, fzf does not wait",
    },
    { wait = "_G.extracted == 1", timeout = 15000 },
    { lua = "vim.wait(1500)", timeout = 5000, note = "poppler is done meanwhile" },
    { keys = "<Down>", note = "on to b.txt" },
    { see = "no preview for this file", timeout = 10000, note = "it says so" },
    { keys = "<Up>", note = "and back" },
    { see = "Alpha page one", timeout = 10000, note = "the text of the PDF" },
    { see = "Beta page two", timeout = 10000, note = "of both pages" },
    { expect = "_G.extracted == 1", note = "it was read once" },
    { keys = "<Esc>" },
    { wait = [[vim.bo.filetype ~= "fzf"]], timeout = 10000 },
    {
      lua = [[if vim.g.fzf_lua_server then vim.fn.serverstop(vim.g.fzf_lua_server) end]],
      note = "the socket goes",
    },
  },
}
