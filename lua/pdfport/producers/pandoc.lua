---@module 'pdfport.producers.pandoc'
---@brief Markdown/text → PDF producer using the pandoc CLI.
---@description
--- pandoc is a converter, not a PDF engine — it always needs one behind it.
--- Engine search order (unless `pdf_engine` is set to something other than
--- "auto"): tectonic (self-fetches TeX packages, no 4GB TeXLive) → typst
--- (pandoc >= 3.1.11 supports --pdf-engine=typst) → xelatex → lualatex →
--- pdflatex. Install: apt/brew/winget install pandoc, plus one engine.

local page_options = require("pdfport.util.page_options")
local platform = require("pdfport.platform")
local spawn_capture = require("pdfport.util.spawn")
local spawn_env = require("pdfport.util.spawn_env")

--- See the note on `Producer` in `@types/init.lua`: declared as a class so
--- the methods defined below the literal count as implementing it.
---@class PdfPort.Producer.Pandoc : PdfPort.ConfigurableProducer
local M = {
  id = "pandoc",
  name = "pandoc",
  programs = { "pandoc" },
  accepts = { "markdown", "text" },
  capabilities = {
    batch = false,
    lossless = false,
    toc = true,
    remote = false,
  },
  page_options = {
    page_size = true,
    margin = true,
    dpi = true,
    fit = "text flows onto the page, there is nothing to fit",
  },
}

---@type PdfPort.Config|nil
local _config = nil

---Take over the settings of `setup()`.
---@param cfg PdfPort.Config
---@return nil
function M._set_config(cfg)
  _config = cfg
end

---@internal Order matters: earlier engines are cheaper/lighter to have installed.
local ENGINE_CHAIN = { "tectonic", "typst", "xelatex", "lualatex", "pdflatex" }

---@internal
---@return string|nil
local function resolve_engine()
  local preferred = _config and _config.pdf_engine
  if preferred and preferred ~= "auto" then return platform.has(preferred) and preferred or nil end
  for _, engine in ipairs(ENGINE_CHAIN) do
    if platform.has(engine) then return engine end
  end
  return nil
end

---Whether pandoc and an engine that writes PDF are there.
---@return boolean
function M.available()
  return platform.has("pandoc") and resolve_engine() ~= nil
end

---@internal The names typst has for the paper sizes that are not just the lower-case name.
local TYPST_PAPER = {
  b4 = "iso-b4",
  b5 = "iso-b5",
  letter = "us-letter",
  legal = "us-legal",
  tabloid = "us-tabloid",
}

---LaTeX takes the page from the geometry package. Pandoc's typst template has a paper name and a
---dictionary of margins; `-V` cannot build a dictionary, so the margin goes through a defaults file.
---@param layout PdfPort.PageLayout
---@return PdfPort.PageArgs
function M.page_args(layout)
  local args, ignored, file = {}, {}, nil
  local size = layout.page_size
  local margin = layout.margin and page_options.number(layout.margin) .. "mm"
  local variable = function(text)
    vim.list_extend(args, { "--variable", text })
  end

  if resolve_engine() == "typst" then
    if size and size.name and not size.landscape then
      variable("papersize=" .. (TYPST_PAPER[size.name] or size.name))
    elseif size then
      ignored.page_size = "with typst pandoc takes only a paper name in portrait"
    end
    if margin then
      local text = ("variables:\n  margin:\n    x: %s\n    y: %s\n"):format(margin, margin)
      file = require("pdfport.util.tmpfile").write_page_file(text, "yaml")
      vim.list_extend(args, { "--defaults", file })
    end
  else
    if size then
      variable("geometry:paperwidth=" .. page_options.number(size.width) .. "mm")
      variable("geometry:paperheight=" .. page_options.number(size.height) .. "mm")
    end
    if margin then variable("geometry:margin=" .. margin) end
  end
  if layout.dpi then args[#args + 1] = "--dpi=" .. layout.dpi end
  return { args = args, ignored = ignored, file = file }
end

---Start making the PDF; the result goes to `req.__callback`.
---@param req PdfPort.InternalCreateOpts
---@return PdfPort.CreateResult|nil
function M.create(req)
  local engine = resolve_engine()
  if not engine then
    local result = {
      status = "error",
      path = nil,
      producer = "pandoc",
      pages = nil,
      error = "pandoc: no PDF engine found (tectonic/typst/xelatex/lualatex/pdflatex)",
    }
    if type(req.__callback) == "function" then req.__callback(result) end
    return nil
  end

  local input = req.inputs[1]
  -- Relative image paths in the source break once pandoc compiles from a
  -- temp dir (text/bufnr inputs) — anchor resource resolution back to the
  -- source file's own directory.
  local resource_dir = req.resource_dir or vim.fn.fnamemodify(input, ":h")

  local argv = {
    "pandoc",
    input,
    "-o",
    req.output,
    "--pdf-engine=" .. engine,
    "--resource-path=" .. resource_dir,
  }
  vim.list_extend(argv, req.page_args or {})
  if req.toc then argv[#argv + 1] = "--toc" end
  if req.title and req.title ~= "" then
    argv[#argv + 1] = "--metadata"
    argv[#argv + 1] = "title=" .. req.title
  end
  if req.template and req.template ~= "" then
    argv[#argv + 1] = "--template"
    argv[#argv + 1] = req.template
  end

  local timeout_ms = req.timeout_ms or 60000

  spawn_capture(argv, { timeout_ms = timeout_ms, env = spawn_env.array() }, function(spawn_result)
    local result
    if spawn_result.timed_out then
      result = {
        status = "error",
        path = nil,
        producer = "pandoc",
        pages = nil,
        error = string.format("pandoc: timed out after %d ms", timeout_ms),
      }
    elseif spawn_result.ok then
      result = {
        status = "ok",
        path = req.output,
        producer = "pandoc",
        pages = nil,
        error = nil,
      }
    else
      result = {
        status = "error",
        path = nil,
        producer = "pandoc",
        pages = nil,
        error = string.format("pandoc exited %d: %s", spawn_result.code, spawn_result.stderr),
      }
    end
    if type(req.__callback) == "function" then req.__callback(result) end
  end)

  return nil
end

return M
