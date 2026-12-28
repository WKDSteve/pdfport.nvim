---@module 'pdfport.producers.img2pdf'
---@brief Image → PDF producer using the img2pdf CLI (Python).
---@description
--- First choice for images: lossless — embeds JPEG/PNG data unchanged
--- instead of recompressing it. Install: pip install img2pdf

local page_options = require("pdfport.util.page_options")
local platform = require("pdfport.platform")
local spawn_capture = require("pdfport.util.spawn")

--- See the note on `Producer` in `@types/init.lua`: declared as a class so
--- the methods defined below the literal count as implementing it.
---@class PdfPort.Producer.Img2pdf : PdfPort.Producer
local M = {
  id = "img2pdf",
  name = "img2pdf",
  programs = { "img2pdf" },
  accepts = { "image" },
  capabilities = {
    batch = true,
    lossless = true,
    toc = false,
    remote = false,
  },
  page_options = {
    page_size = true,
    margin = true,
    dpi = true,
    fit = true,
  },
}

---Whether `img2pdf` is installed.
---@return boolean
function M.available()
  return platform.has("img2pdf")
end

---The page settings as this program's arguments, and what it cannot do.
---@param layout PdfPort.PageLayout
---@return PdfPort.PageArgs
function M.page_args(layout)
  local args, ignored = {}, {}
  local size, margin, dpi = layout.page_size, layout.margin, layout.dpi
  local mm = function(value)
    return page_options.number(value) .. "mm"
  end

  if size then vim.list_extend(args, { "--pagesize", mm(size.width) .. "x" .. mm(size.height) }) end

  if size and layout.fit ~= "native" then
    -- The pixels are embedded as they are and scaled to the page, a resolution has no say in that.
    if dpi then
      ignored.dpi = 'with page_size img2pdf takes it only together with fit = "native"'
    end
    vim.list_extend(args, { "--fit", layout.fit == "fill" and "fill" or "into" })
    if margin and layout.fit == "fill" then
      ignored.margin = 'with fit = "fill" the image runs to the edge of the page'
      margin = nil
    end
  elseif dpi then
    vim.list_extend(args, { "--imgsize", ("%ddpix%ddpi"):format(dpi, dpi) })
  elseif size then
    vim.list_extend(args, { "--imgsize", "100%x100%" })
  end

  if margin and size and layout.fit == "native" then
    -- "If the --border option is given while both the --pagesize and --imgsize options are passed,
    -- then the --border option will be ignored" (img2pdf --help)
    ignored.margin = 'with fit = "native" the image keeps its size in the middle of the page'
    margin = nil
  end
  if margin then vim.list_extend(args, { "--border", mm(margin) }) end
  return { args = args, ignored = ignored }
end

---Start making the PDF; the result goes to `req.__callback`.
---@param req PdfPort.InternalCreateOpts
---@return PdfPort.CreateResult|nil
function M.create(req)
  local argv = { "img2pdf", "--output", req.output }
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
        producer = "img2pdf",
        pages = nil,
        error = string.format("img2pdf: timed out after %d ms", timeout_ms),
      }
    elseif spawn_result.ok then
      result = {
        status = "ok",
        path = req.output,
        producer = "img2pdf",
        pages = #req.inputs,
        error = nil,
      }
    else
      result = {
        status = "error",
        path = nil,
        producer = "img2pdf",
        pages = nil,
        error = string.format("img2pdf exited %d: %s", spawn_result.code, spawn_result.stderr),
      }
    end
    if type(req.__callback) == "function" then req.__callback(result) end
  end)

  return nil
end

return M
