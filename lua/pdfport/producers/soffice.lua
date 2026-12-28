---@module 'pdfport.producers.soffice'
---@brief Office (docx/odt/xlsx/pptx) → PDF producer using LibreOffice's
---@brief headless CLI.
---@description
--- The only realistic option for office formats. Heavyweight and slow on
--- its first start (LibreOffice spins up a full user profile), but one
--- invocation covers docx/odt/xlsx/pptx alike. Install: LibreOffice. The binary is
--- resolved through `lib.nvim.deps` like the browser of the chromium producer: on the PATH,
--- else at one of the `paths` that `docs/install.json` declares for `soffice` (the Windows
--- installer does not put LibreOffice on the PATH).
---
--- `--convert-to pdf --outdir <dir>` always writes `<stem>.pdf` next to the
--- input inside `<dir>` — soffice does not accept an explicit output
--- filename — so this producer converts into a scratch dir and renames the
--- result to `req.output` itself.

local uv = vim.uv or vim.loop
local platform = require("pdfport.platform")
local spawn_capture = require("pdfport.util.spawn")

--- See the note on `Producer` in `@types/init.lua`: declared as a class so
--- the methods defined below the literal count as implementing it.
---@class PdfPort.Producer.Soffice : PdfPort.Producer
local M = {
  id = "soffice",
  name = "soffice (LibreOffice)",
  accepts = { "office" },
  capabilities = {
    batch = false,
    lossless = false,
    toc = false,
    remote = false,
  },
  page_options = {
    page_size = "LibreOffice prints the page the document defines",
    margin = "LibreOffice prints the page the document defines",
    dpi = true,
    fit = "LibreOffice prints the page the document defines",
  },
}

---@internal
--- `fs_rename` cannot leave a file system (EXDEV), and the cache directory and the target often are on two: a USB
--- stick, a network mount, `/tmp` as tmpfs. Then a copy beside the target is renamed over it, so the target is never
--- half written.
---@param from string
---@param to string
---@return boolean moved
local function move(from, to)
  if uv.fs_rename(from, to) then return true end
  local part = to .. ".part"
  if uv.fs_copyfile(from, part) and uv.fs_rename(part, to) then return true end
  uv.fs_unlink(part)
  return false
end

---@internal
--- The binary, resolved through `lib.nvim.deps.require_tool`: this plugin's own `soffice` declaration in
--- `docs/install.json` is the single source of truth that `M.available()`, `M.create()` and
--- `pdfport.health` all resolve through. `silent`: a miss is reported by the callers (the result's
--- `error`, `:checkhealth pdfport`).
---@return string|nil
local function resolve_soffice()
  local ok, deps = pcall(require, "lib.nvim.deps")
  if not ok then
    -- a lib.nvim without `deps` (an old one): the PATH, as before this producer used the declared paths
    return platform.has("soffice") and "soffice" or nil
  end
  return deps.require_tool("pdfport.nvim", "soffice", { silent = true })
end

--- The binary `M.create()` would run, or nil -- the same probe, not a second copy of it. Public so
--- `:checkhealth pdfport` can name the exact binary this producer would use.
---@return string|nil
function M.resolved_binary()
  return resolve_soffice()
end

---The program this producer starts, for the check of its arguments.
---@return string[]
function M.programs()
  return { resolve_soffice() }
end

---LibreOffice writes to a folder of its own, the output path is never on its line.
---@param paths string[]
---@return string[]
function M.path_words(paths)
  return vim.list_slice(paths, 2)
end

---Whether LibreOffice was found.
---@return boolean
function M.available()
  return resolve_soffice() ~= nil
end

---@internal The PDF export filter of each kind of document.
local FILTER = {
  docx = "writer_pdf_Export",
  odt = "writer_pdf_Export",
  xlsx = "calc_pdf_Export",
  pptx = "impress_pdf_Export",
}

---@internal The values `MaxImageResolution` knows.
local RESOLUTIONS = { [75] = true, [150] = true, [300] = true, [600] = true, [1200] = true }

---`dpi` is the highest resolution of the images in the PDF. The one word is what `--convert-to` gets.
---@param layout PdfPort.PageLayout
---@param inputs string[]
---@return PdfPort.PageArgs
function M.page_args(layout, inputs)
  if not layout.dpi then return { args = {}, ignored = {} } end
  if not RESOLUTIONS[layout.dpi] then
    return { args = {}, ignored = { dpi = "LibreOffice knows only 75, 150, 300, 600 and 1200" } }
  end
  local ext = vim.fn.fnamemodify(inputs[1], ":e"):lower()
  if not FILTER[ext] then
    return { args = {}, ignored = { dpi = "only for docx, odt, xlsx and pptx" } }
  end
  local word = 'pdf:%s:{"ReduceImageResolution":{"type":"boolean","value":"true"},'
    .. '"MaxImageResolution":{"type":"long","value":"%d"}}'
  return { args = { word:format(FILTER[ext], layout.dpi) }, ignored = {} }
end

---Start making the PDF; the result goes to `req.__callback`.
---@param req PdfPort.InternalCreateOpts
---@return PdfPort.CreateResult|nil
function M.create(req)
  local binary = resolve_soffice()
  if not binary then
    local result = {
      status = "error",
      path = nil,
      producer = "soffice",
      pages = nil,
      error = "soffice: LibreOffice not found (soffice on the PATH, or installed in its default folder)",
    }
    if type(req.__callback) == "function" then req.__callback(result) end
    return nil
  end

  local input = req.inputs[1]
  local stem = vim.fn.fnamemodify(input, ":t:r")

  local outdir = vim.fn.stdpath("cache") .. "/pdfport.nvim/tmp/soffice-" .. tostring(uv.hrtime())
  vim.fn.mkdir(outdir, "p")

  local argv = {
    binary,
    "--headless",
    "--convert-to",
    req.page_args and req.page_args[1] or "pdf",
    "--outdir",
    outdir,
    input,
  }

  local timeout_ms = req.timeout_ms or 60000

  local function cleanup()
    pcall(vim.fn.delete, outdir, "rf")
  end

  spawn_capture(argv, { timeout_ms = timeout_ms }, function(spawn_result)
    local result
    if spawn_result.timed_out then
      result = {
        status = "error",
        path = nil,
        producer = "soffice",
        pages = nil,
        error = string.format("soffice: timed out after %d ms", timeout_ms),
      }
    elseif not spawn_result.ok then
      result = {
        status = "error",
        path = nil,
        producer = "soffice",
        pages = nil,
        error = string.format("soffice exited %d: %s", spawn_result.code, spawn_result.stderr),
      }
    else
      local produced = outdir .. "/" .. stem .. ".pdf"
      if uv.fs_stat(produced) == nil then
        result = {
          status = "error",
          path = nil,
          producer = "soffice",
          pages = nil,
          error = "soffice: conversion reported success but no output file was found",
        }
      else
        if move(produced, req.output) then
          result =
            { status = "ok", path = req.output, producer = "soffice", pages = nil, error = nil }
        else
          result = {
            status = "error",
            path = nil,
            producer = "soffice",
            pages = nil,
            error = string.format("soffice: could not move output to %s", req.output),
          }
        end
      end
    end
    cleanup()
    if type(req.__callback) == "function" then req.__callback(result) end
  end)

  return nil
end

return M
