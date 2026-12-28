---@module 'pdfport.producers.magick'
---@brief Image → PDF producer using ImageMagick's `magick` CLI.
---@description
--- Pragmatic default: already assumed present in this setup (images.nvim's
--- own `convert.lua` builds on `magick`), handles multi-image → multi-page
--- PDF natively. Recompresses (larger, minimally lossier PDFs than img2pdf).
---
--- Always `magick`, never `convert` — `convert.exe` collides with Windows'
--- own `convert` on PATH. See platform.has("magick") below.

local platform = require("pdfport.platform")
local spawn_capture = require("pdfport.util.spawn")

--- See the note on `Producer` in `@types/init.lua`: declared as a class so
--- the methods defined below the literal count as implementing it.
---@class PdfPort.Producer.Magick : PdfPort.Producer
local M = {
  id = "magick",
  name = "magick (ImageMagick)",
  programs = { "magick" },
  accepts = { "image" },
  capabilities = {
    batch = true,
    lossless = false,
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

---Whether `magick` is installed.
---@return boolean
function M.available()
  return platform.has("magick")
end

---@internal Used with `page_size` when no `dpi` is set.
local DEFAULT_DPI = 300

---The page settings as this program's arguments, and what it cannot do.
---@param layout PdfPort.PageLayout
---@return PdfPort.PageArgs
function M.page_args(layout)
  local args, ignored = {}, {}
  local size, margin, fit = layout.page_size, layout.margin, layout.fit
  local dpi = layout.dpi or DEFAULT_DPI
  local px = function(mm)
    return math.max(1, math.floor(mm / 25.4 * dpi + 0.5))
  end

  if size then
    local border = margin and px(margin) or 0
    if margin == 0 then border = 0 end
    local page_w, page_h = px(size.width), px(size.height)
    local w, h = math.max(1, page_w - 2 * border), math.max(1, page_h - 2 * border)
    if fit == "native" and not layout.dpi then
      ignored.fit = '"native" needs dpi with ImageMagick, the image is fitted into the page'
      fit = nil
    end
    if fit ~= "native" then
      vim.list_extend(args, { "-resize", ("%dx%d%s"):format(w, h, fit == "fill" and "^" or "") })
    end
    vim.list_extend(args, { "-background", "white", "-gravity", "center" })
    -- The first -extent cuts what is larger than the room inside the margins, the second adds them.
    vim.list_extend(args, { "-extent", ("%dx%d"):format(w, h) })
    if border > 0 then vim.list_extend(args, { "-extent", ("%dx%d"):format(page_w, page_h) }) end
  elseif margin and not layout.dpi then
    ignored.margin = "ImageMagick needs page_size or dpi for it"
    return { args = args, ignored = ignored }
  elseif margin and margin > 0 then
    vim.list_extend(
      args,
      { "-bordercolor", "white", "-border", ("%dx%d"):format(px(margin), px(margin)) }
    )
  end
  if size or layout.dpi then
    vim.list_extend(args, { "-units", "PixelsPerInch", "-density", tostring(dpi) })
  end
  return { args = args, ignored = ignored }
end

---Start making the PDF; the result goes to `req.__callback`.
---@param req PdfPort.InternalCreateOpts
---@return PdfPort.CreateResult|nil
function M.create(req)
  local argv = { "magick" }
  for _, input in ipairs(req.inputs) do
    argv[#argv + 1] = input
  end
  vim.list_extend(argv, req.page_args or {})
  argv[#argv + 1] = req.output

  local timeout_ms = req.timeout_ms or 60000

  spawn_capture(argv, { timeout_ms = timeout_ms }, function(spawn_result)
    local result
    if spawn_result.timed_out then
      result = {
        status = "error",
        path = nil,
        producer = "magick",
        pages = nil,
        error = string.format("magick: timed out after %d ms", timeout_ms),
      }
    elseif spawn_result.ok then
      result = {
        status = "ok",
        path = req.output,
        producer = "magick",
        pages = #req.inputs,
        error = nil,
      }
    else
      result = {
        status = "error",
        path = nil,
        producer = "magick",
        pages = nil,
        error = string.format("magick exited %d: %s", spawn_result.code, spawn_result.stderr),
      }
    end
    if type(req.__callback) == "function" then req.__callback(result) end
  end)

  return nil
end

return M
