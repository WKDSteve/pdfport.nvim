---@module 'pdfport.producers.chromium'
---@brief HTML → PDF producer using a Chromium-family browser's headless
---@brief print-to-pdf.
---@description
--- Fallback behind weasyprint: no Python dependency, but a heavier process
--- and a gruesome CLI (fixed default margins, no CSS Paged Media). Tries
--- every name `docs/install.json`'s `chrome` entry declares (chromium,
--- chromium-browser, google-chrome, chrome, msedge, ...) on PATH, then that
--- entry's declared `paths` fallback -- a headless browser is not something
--- users typically add to PATH themselves, and PATH alone reports "missing"
--- on a machine that has one plainly installed (measured for the identical
--- tool in hover.nvim/casedesk.nvim; same fix here via `lib.nvim.deps`,
--- rather than a hand-rolled search this module used to keep in sync with
--- `docs/install.json` by hand).

local spawn_capture = require("pdfport.util.spawn")

--- See the note on `Producer` in `@types/init.lua`: declared as a class so
--- the methods defined below the literal count as implementing it.
---@class PdfPort.Producer.Chromium : PdfPort.Producer
local M = {
  id = "chromium",
  name = "chromium (headless print-to-pdf)",
  accepts = { "html" },
  capabilities = {
    batch = false,
    lossless = false,
    toc = false,
    remote = false,
  },
  page_options = {
    page_size = "the browser has no switch for it, use @page in the HTML's own CSS",
    margin = "the browser has no switch for it, use @page in the HTML's own CSS",
    dpi = "the browser has no switch for it",
    fit = "the browser has no switch for it",
  },
}

---@internal
--- The browser, resolved through `lib.nvim.deps.require_tool`: this plugin's
--- own `chrome` declaration in `docs/install.json` -- the single source of
--- truth `M.available()`/`M.create()` and `pdfport.health`'s browser check all
--- resolve through -- is read and memoized there, with a PATH-only search for
--- a bare `chrome` when no spec can be found. `silent`: a miss is reported by
--- the callers (the result's `error`, `:checkhealth pdfport`). (Until
--- 2026-10-02 this module kept its own copy of the read-and-memoize step, as
--- did hover.nvim and casedesk.nvim.)
---@return string|nil
local function resolve_browser()
  local ok, deps = pcall(require, "lib.nvim.deps")
  if not ok then return nil end
  return deps.require_tool("pdfport.nvim", "chrome", { silent = true })
end
--- The browser `M.create()` would run, or nil -- same probe, not a second
--- copy of it. Public so `pdfport.health`'s `:checkhealth pdfport` line can
--- report on and name the exact binary this producer would actually use.
---@return string|nil
function M.resolved_browser()
  return resolve_browser()
end

---The program this producer starts, for the check of its arguments.
---@return string[]
function M.programs()
  return { resolve_browser() }
end

---@param input string
---@return string
local function input_url_of(input)
  return require("lib.nvim.uri").from_fname(vim.fn.fnamemodify(input, ":p"))
end

---The input is on its line as a URL: a blank is `%20` there, which cmd.exe reads as a variable.
---@param paths string[]
---@return string[]
function M.path_words(paths)
  return { paths[1], paths[2] and input_url_of(paths[2]) }
end

---Whether a Chromium browser was found.
---@return boolean
function M.available()
  return resolve_browser() ~= nil
end

---Start making the PDF; the result goes to `req.__callback`.
---@param req PdfPort.InternalCreateOpts
---@return PdfPort.CreateResult|nil
function M.create(req)
  local browser = resolve_browser()
  if not browser then
    local result = {
      status = "error",
      path = nil,
      producer = "chromium",
      pages = nil,
      error = "chromium: no Chromium-family browser found (chromium/google-chrome/chrome/msedge)",
    }
    if type(req.__callback) == "function" then req.__callback(result) end
    return nil
  end

  -- file:// URL, not a bare path — headless Chrome only reliably resolves a
  -- bare filesystem path to a page on some platforms; the URL form works
  -- everywhere the same way.
  -- Percent-encoded: a "#" or "?" in a file name would otherwise start the
  -- fragment or query of the URL, and Chrome would print a different page.
  local input_url = input_url_of(req.inputs[1])

  -- Absolute like the input: the browser resolves a relative path against a folder of its own, may
  -- not write there, says so on stderr only and still exits 0.
  local output = require("pdfport.util.path").absolute(req.output)

  local argv = {
    browser,
    "--headless",
    "--disable-gpu",
    "--no-pdf-header-footer",
    "--print-to-pdf=" .. output,
    input_url,
  }

  local timeout_ms = req.timeout_ms or 60000

  spawn_capture(argv, { timeout_ms = timeout_ms }, function(spawn_result)
    local result
    if spawn_result.timed_out then
      result = {
        status = "error",
        path = nil,
        producer = "chromium",
        pages = nil,
        error = string.format("chromium: timed out after %d ms", timeout_ms),
      }
    elseif spawn_result.ok then
      result = {
        status = "ok",
        path = output,
        producer = "chromium",
        pages = nil,
        error = nil,
        stderr = spawn_result.stderr,
      }
    else
      result = {
        status = "error",
        path = nil,
        producer = "chromium",
        pages = nil,
        error = string.format("chromium exited %d: %s", spawn_result.code, spawn_result.stderr),
      }
    end
    if type(req.__callback) == "function" then req.__callback(result) end
  end)

  return nil
end

return M
