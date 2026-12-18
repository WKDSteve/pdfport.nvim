-- Feature sheet: a Python module the first session found is remembered across a restart. The first
-- `:PdfPort text` asks the real interpreter whether pdfplumber imports (a stub module of that name, put on
-- PYTHONPATH, answers yes) and writes the hit to `pdfport-pymod.json`; after the editor is quit and started
-- again, the same module is known from that file and the interpreter is not asked a second time. The cache
-- dir (XDG_CACHE_HOME and pdfport's own override) and the stub live below the project, so the real
-- `stdpath("cache")` is never written. Needs a real Python (n/a without) and pdftotext (poppler) for the
-- text that is shown while the probe runs.
local S = 'dofile(vim.fn.getcwd() .. "/TESTS/support/sheet.lua")'
local PROJECT = 'vim.fn.stdpath("data") .. "/project"'

-- Same start of both sessions: redirected cache, the stub module on PYTHONPATH, a count of the probe starts
-- (the probe is the `-c` script that calls find_spec; a backend run would be another argv).
local START = S
  .. ".project("
  .. PROJECT
  .. [[)
  local root = _G.sheet_root
  vim.fn.mkdir(root .. "/stub", "p")
  vim.fn.mkdir(root .. "/cache", "p")
  local f = assert(io.open(root .. "/stub/pdfplumber.py", "wb"))
  f:write("class _Page:\n  def extract_text(self):\n    return \"Beta page two (stub)\"\n")
  f:write("class _Pdf:\n  pages = [_Page()]\n  def __enter__(self):\n    return self\n  def __exit__(self, *a):\n    return False\n")
  f:write("def open(path):\n  return _Pdf()\n")
  f:close()
  vim.env.PYTHONPATH = root .. "/stub"
  vim.env.XDG_CACHE_HOME = root .. "/cache"
  _G.probes = 0
  local real = vim.system
  vim.system = function(cmd, ...)
    if type(cmd) == "table" and cmd[2] == "-c" and (cmd[3] or ""):find("find_spec", 1, true) then
      _G.probes = _G.probes + 1
    end
    return real(cmd, ...)
  end
  _G.sheet.setup({ fallback_chain = { "pdfplumber", "pdftotext" } })
  require("pdfport.platform")._cache_dir = root .. "/cache"]]

return {
  id = "pdfport.python-probe-cache",
  feature = "pdfport.text",
  title = "pdfport: a Python module probe hit is read from the cache file after a restart",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = 'vim.fn.executable("pdftotext") == 1',
      reason = "pdftotext (poppler) is not installed here",
    },
    {
      lua = 'vim.fn.executable("python3") == 1 or vim.fn.executable("python") == 1',
      reason = "no Python interpreter on the PATH",
    },
  },
  steps = {
    {
      lua = START,
      note = "a project with a stub pdfplumber module on PYTHONPATH, the cache dir redirected, pdfplumber first in the chain",
    },
    { keys = ":PdfPort text doc.pdf<CR>", note = "the first extraction starts the probe" },
    {
      wait = [[_G.sheet.window_with("Beta page two", false) ~= nil]],
      timeout = 10000,
      note = "pdftotext's text is shown (pdfplumber is not known yet, so it is skipped)",
    },
    {
      wait = [[require("pdfport.platform").python_module_cached("pdfplumber") == true]],
      timeout = 10000,
      note = "the interpreter found the module",
    },
    { expect = [[_G.probes == 1]], note = "one probe of the interpreter was started" },
    {
      expect = [[vim.fn.filereadable(_G.sheet_root .. "/cache/pdfport-pymod.json") == 1]],
      note = "the hit is in the redirected cache file",
    },
    {
      expect = [[require("pdfport.platform")._cache_dir == _G.sheet_root .. "/cache"]],
      note = "pdfport writes its cache file to the redirected dir, never to the real cache dir",
    },
    { restart = true, note = "quit and start the editor again" },
    {
      lua = START,
      note = "the same project, stub and cache dir",
    },
    {
      expect = [[require("pdfport.platform").python_module_cached("pdfplumber") == true and _G.probes == 0]],
      note = "the module is known from the cache file, the interpreter was not asked",
    },
    { keys = ":PdfPort text doc.pdf<CR>", note = "extract the PDF again" },
    {
      wait = [[_G.sheet.window_with("Beta page two", false) ~= nil]],
      timeout = 10000,
      note = "the text is shown",
    },
    {
      expect = [[_G.probes == 0]],
      note = "still no probe call of the interpreter in this session",
    },
  },
  judge = {},
  manual = {},
}
