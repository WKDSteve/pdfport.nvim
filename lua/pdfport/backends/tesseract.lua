---@module 'pdfport.backends.tesseract'
---@brief OCR fallback backend for scanned/image-only PDFs using tesseract.
---@description
--- Rasterizes each requested page via pdftoppm, then runs tesseract OCR on
--- the page image and concatenates the recognized text. Unlike the other
--- backends' capabilities.ocr = true (marker/docling/ollama/claude), this
--- one has no other extraction ability — it exists purely as an OCR
--- fallback for PDFs where the text-layer backends return nothing useful.
--- The recognition itself is images.nvim's when it is installed (`images.ocr`: one
--- tesseract wrapper in the ecosystem, with its binary lookup, language and
--- upscale settings); only without it does this backend spawn tesseract itself.
--- Install: apt install tesseract-ocr poppler-utils | brew install tesseract poppler | winget install tesseract poppler

local platform = require("pdfport.platform")
local spawn_capture = require("pdfport.util.spawn")

--- See the note on `Backend` in `@types/init.lua`: declared as a class so
--- the methods defined below the literal count as implementing it.
---@class PdfPort.Backend.Tesseract : PdfPort.Backend
local M = {
  id = "tesseract",
  name = "tesseract (OCR fallback)",
  programs = { "pdftoppm" },
  capabilities = {
    markdown = false,
    tables = false,
    ocr = true,
    remote = false,
    gpu_optional = false,
  },
}

---images.nvim's OCR when it is installed and finds tesseract, else nil. Soft:
---the plugin may be missing, or too old to have `ocr.run`.
---@return table|nil
local function images_ocr()
  local ok, mod = pcall(require, "images.ocr")
  if not ok or type(mod) ~= "table" then return nil end
  if type(mod.available) ~= "function" or type(mod.run) ~= "function" then return nil end
  local ok_found, found = pcall(mod.available)
  return ok_found and found == true and mod or nil
end

---Whether tesseract and pdftoppm are there.
---@return boolean
function M.available()
  -- images.nvim also finds a tesseract that is installed but not on PATH.
  return (images_ocr() ~= nil or platform.has("tesseract")) and platform.has("pdftoppm")
end

---Read the text. A result comes back at once or later through `opts.__callback`, never both.
---@param path string
---@param opts PdfPort.InternalExtractOpts
---@return PdfPort.Result|nil
function M.extract(path, opts)
  local dpi = 300
  local timeout_ms = opts.timeout_ms or 60000

  -- Two things at once. The default is the initialiser rather than a trailing
  -- `else`, because declared bare `pages` reads as maybe-nil inside
  -- `process_next` below -- a closure does not carry the narrowing the
  -- branches established. And `opts.pages` goes through a local, because
  -- narrowing a *field* does not carry into the assignment that follows it.
  ---@type integer[]
  local pages = { 1 }
  local implicit_first_page = false
  local bounded = false -- pages is 1..max_pages
  local requested = opts.pages
  if requested and #requested > 0 then
    pages = requested
  elseif not opts.max_pages then
    implicit_first_page = true
  else
    bounded = true
    pages = {}
    for i = 1, opts.max_pages do
      pages[i] = i
    end
  end

  local page_texts = {}
  local page_idx = 1

  ---@param msg string
  ---@return nil
  local function finish_error(msg)
    local result = {
      status = "error",
      text = nil,
      format = "plain",
      backend = "tesseract",
      pages_processed = page_idx - 2, -- page_idx already points past the failed page
      error = msg,
    }
    if type(opts.__callback) == "function" then opts.__callback(result) end
  end

  local process_next

  ---A page pdftoppm rejects in a max_pages run may only be the end of the document.
  ---@param page integer
  ---@param msg string
  ---@return nil
  local function fail_page(page, msg)
    if not bounded or page == 1 then
      finish_error(msg)
      return
    end
    require("pdfport.util.page_count").past_end(path, page, function(past)
      if not past then
        finish_error(msg)
        return
      end
      for i = #pages, page, -1 do
        pages[i] = nil
      end
      page_idx = page
      process_next()
    end)
  end

  function process_next()
    if page_idx > #pages then
      local result = {
        status = "ok",
        text = table.concat(page_texts, "\n\n"),
        format = "plain",
        backend = "tesseract",
        pages_processed = #pages,
        error = nil,
      }
      local cb = opts.__callback
      if type(cb) ~= "function" then return end
      if implicit_first_page then
        require("pdfport.util.page_count").annotate(result, path, "tesseract", cb)
      else
        cb(result)
      end
      return
    end

    local page = pages[page_idx]
    page_idx = page_idx + 1

    local tmp = vim.fn.tempname()
    local argv_raster = {
      "pdftoppm",
      "-png",
      "-r",
      tostring(dpi),
      "-f",
      tostring(page),
      "-l",
      tostring(page),
      "-singlefile",
      path,
      tmp,
    }

    spawn_capture(argv_raster, { timeout_ms = timeout_ms }, function(raster_result)
      if raster_result.timed_out then
        finish_error(string.format("tesseract: pdftoppm timed out on page %d", page))
        return
      end
      if not raster_result.ok then
        fail_page(
          page,
          string.format("tesseract: pdftoppm failed on page %d: %s", page, raster_result.stderr)
        )
        return
      end

      local png = tmp .. ".png"
      if vim.fn.filereadable(png) ~= 1 then
        finish_error(string.format("tesseract: rasterized PNG not found for page %d", page))
        return
      end

      local ocr = images_ocr()
      if ocr then
        ocr.run(png, nil, function(text, err)
          vim.fn.delete(png)
          if not text then
            finish_error(string.format("tesseract: OCR failed on page %d: %s", page, err or "?"))
            return
          end
          page_texts[#page_texts + 1] = text
          process_next()
        end)
        return
      end

      -- The fallback: images.nvim is not there, so this is the one tesseract call.
      spawn_capture(
        { "tesseract", png, "stdout" },
        { timeout_ms = timeout_ms },
        function(ocr_result)
          vim.fn.delete(png)
          if ocr_result.timed_out then
            finish_error(string.format("tesseract: OCR timed out on page %d", page))
            return
          end
          if not ocr_result.ok then
            finish_error(
              string.format("tesseract: OCR failed on page %d: %s", page, ocr_result.stderr)
            )
            return
          end
          page_texts[#page_texts + 1] = ocr_result.stdout
          process_next()
        end
      )
    end)
  end

  process_next()
  return nil
end

return M
