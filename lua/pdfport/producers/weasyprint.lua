---@module 'pdfport.producers.weasyprint'
---@brief HTML → PDF producer using the weasyprint CLI (Python).
---@description
--- First choice for HTML: clean CSS Paged Media support. Install:
--- pip install weasyprint

local page_options = require("pdfport.util.page_options")
local platform = require("pdfport.platform")
local spawn_capture = require("pdfport.util.spawn")

--- See the note on `Producer` in `@types/init.lua`: declared as a class so
--- the methods defined below the literal count as implementing it.
---@class PdfPort.Producer.Weasyprint : PdfPort.Producer
local M = {
  id = "weasyprint",
  name = "weasyprint",
  programs = { "weasyprint" },
  accepts = { "html" },
  capabilities = {
    batch = false,
    lossless = false,
    toc = false,
    remote = false,
  },
  page_options = {
    page_size = true,
    margin = true,
    dpi = true,
    fit = "HTML flows onto the page, there is nothing to fit",
  },
}

---Whether `weasyprint` is installed.
---@return boolean
function M.available()
  return platform.has("weasyprint")
end

---Size and margin have no switch of their own, they go through a user stylesheet. The page's own
---CSS stands above such a stylesheet, except for what is `!important`.
---@param layout PdfPort.PageLayout
---@return PdfPort.PageArgs
function M.page_args(layout)
  local args, rules, file = {}, {}, nil
  local size = layout.page_size
  if size then
    rules[#rules + 1] = ("size: %smm %smm !important;"):format(
      page_options.number(size.width),
      page_options.number(size.height)
    )
  end
  if layout.margin then
    rules[#rules + 1] = ("margin: %smm !important;"):format(page_options.number(layout.margin))
  end
  if #rules > 0 then
    local css = "@page { " .. table.concat(rules, " ") .. " }\n"
    file = require("pdfport.util.tmpfile").write_page_file(css, "css")
    vim.list_extend(args, { "--stylesheet", file })
  end
  if layout.dpi then vim.list_extend(args, { "--dpi", tostring(layout.dpi) }) end
  return { args = args, ignored = {}, file = file }
end

---Start making the PDF; the result goes to `req.__callback`.
---@param req PdfPort.InternalCreateOpts
---@return PdfPort.CreateResult|nil
function M.create(req)
  local argv = { "weasyprint" }
  vim.list_extend(argv, req.page_args or {})
  -- A buffer is compiled from a temp copy; its relative links are meant next to its own file.
  if req.resource_dir then
    argv[#argv + 1] = "--base-url"
    argv[#argv + 1] = (req.resource_dir:gsub("[/\\]+$", "")) .. "/"
  end
  vim.list_extend(argv, { req.inputs[1], req.output })

  local timeout_ms = req.timeout_ms or 60000

  spawn_capture(argv, { timeout_ms = timeout_ms }, function(spawn_result)
    local result
    if spawn_result.timed_out then
      result = {
        status = "error",
        path = nil,
        producer = "weasyprint",
        pages = nil,
        error = string.format("weasyprint: timed out after %d ms", timeout_ms),
      }
    elseif spawn_result.ok then
      result = {
        status = "ok",
        path = req.output,
        producer = "weasyprint",
        pages = nil,
        error = nil,
      }
    else
      result = {
        status = "error",
        path = nil,
        producer = "weasyprint",
        pages = nil,
        error = string.format("weasyprint exited %d: %s", spawn_result.code, spawn_result.stderr),
      }
    end
    if type(req.__callback) == "function" then req.__callback(result) end
  end)

  return nil
end

return M
