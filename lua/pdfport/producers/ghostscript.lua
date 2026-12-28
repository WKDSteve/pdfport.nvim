---@module 'pdfport.producers.ghostscript'
---@brief PDF + PDF → one PDF producer using Ghostscript (merge, last resort).
---@description
--- Last choice behind qpdf/pdftk: rewrites/recompresses every page through
--- its own PDF interpreter instead of copying page content unchanged, so
--- output can be larger or subtly different. Kept as a fallback because it's
--- the most commonly pre-installed of the three. Executable name varies by
--- platform: `gs` (Unix), `gswin64c`/`gswin32c` (Windows).

local page_options = require("pdfport.util.page_options")
local platform = require("pdfport.platform")
local spawn_capture = require("pdfport.util.spawn")

--- See the note on `Producer` in `@types/init.lua`: declared as a class so
--- the methods defined below the literal count as implementing it.
---@class PdfPort.Producer.Ghostscript : PdfPort.Producer
local M = {
  id = "ghostscript",
  name = "Ghostscript",
  accepts = { "pdf" },
  capabilities = {
    batch = true,
    lossless = false,
    toc = false,
    remote = false,
  },
  page_options = {
    page_size = true,
    margin = "Ghostscript has no switch for it",
    dpi = true,
    fit = true,
  },
}

---@internal
local EXE_CHAIN = { "gs", "gswin64c", "gswin32c" }

---@return string|nil
local function resolve_exe()
  return platform.first_available(EXE_CHAIN)
end

---The program this producer starts, for the check of its arguments.
---@return string[]
function M.programs()
  return { resolve_exe() }
end

---Whether Ghostscript was found under one of its names.
---@return boolean
function M.available()
  return resolve_exe() ~= nil
end

---The page settings as this program's arguments, and what it cannot do.
---@param layout PdfPort.PageLayout
---@return PdfPort.PageArgs
function M.page_args(layout)
  local args, ignored = {}, {}
  local size, dpi = layout.page_size, layout.dpi
  if size then
    vim.list_extend(args, {
      "-dDEVICEWIDTHPOINTS=" .. page_options.number(size.width / 25.4 * 72),
      "-dDEVICEHEIGHTPOINTS=" .. page_options.number(size.height / 25.4 * 72),
      "-dFIXEDMEDIA",
      "-dPDFFitPage",
      -- without it the CropBox of the input stays, and a viewer shows that instead of the new page
      "-dModifiesPageSize=true",
    })
    if layout.fit and layout.fit ~= "contain" then
      ignored.fit = 'Ghostscript knows only "contain", the pages are fitted that way'
    end
  end
  if dpi then
    for _, kind in ipairs({ "Color", "Gray", "Mono" }) do
      vim.list_extend(args, {
        ("-dDownsample%sImages=true"):format(kind),
        ("-d%sImageResolution=%d"):format(kind, dpi),
        ("-d%sImageDownsampleThreshold=1.0"):format(kind),
      })
    end
  end
  return { args = args, ignored = ignored }
end

---Start making the PDF; the result goes to `req.__callback`.
---@param req PdfPort.InternalCreateOpts
---@return PdfPort.CreateResult|nil
function M.create(req)
  local exe = resolve_exe()
  if not exe then
    local result = {
      status = "error",
      path = nil,
      producer = "ghostscript",
      pages = nil,
      error = "ghostscript: no gs/gswin64c/gswin32c found on PATH",
    }
    if type(req.__callback) == "function" then req.__callback(result) end
    return nil
  end

  local argv = {
    exe,
    "-dBATCH",
    "-dNOPAUSE",
    "-q",
    "-sDEVICE=pdfwrite",
    -- Ghostscript reads "%" here as a page number template; "%%" is a literal one.
    "-sOutputFile=" .. (req.output:gsub("%%", "%%%%")),
  }
  vim.list_extend(argv, req.page_args or {})
  for _, input in ipairs(req.inputs) do
    argv[#argv + 1] = input
  end

  local timeout_ms = req.timeout_ms or 60000

  spawn_capture(argv, { timeout_ms = timeout_ms }, function(spawn_result)
    local result
    if spawn_result.timed_out then
      result = {
        status = "error",
        path = nil,
        producer = "ghostscript",
        pages = nil,
        error = string.format("ghostscript: timed out after %d ms", timeout_ms),
      }
    elseif spawn_result.ok then
      result = {
        status = "ok",
        path = req.output,
        producer = "ghostscript",
        pages = nil,
        error = nil,
      }
    else
      result = {
        status = "error",
        path = nil,
        producer = "ghostscript",
        pages = nil,
        error = string.format("ghostscript exited %d: %s", spawn_result.code, spawn_result.stderr),
      }
    end
    if type(req.__callback) == "function" then req.__callback(result) end
  end)

  return nil
end

return M
