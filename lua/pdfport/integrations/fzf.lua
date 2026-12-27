---@module 'pdfport.integrations.fzf'
---@brief fzf-lua previewer integration for pdfport.nvim.
---@description
--- Usage:
---
---   local pdfport_fzf = require("pdfport.integrations.fzf")
---   require("fzf-lua").files({
---     preview = pdfport_fzf.preview_fn({ max_pages = 3 }),
---   })

local path = require("pdfport.util.path")

local M = {}

---@type table<string, string>
local _cache = {}

---A different `preview_fn({ backend_id = ..., max_pages = ... })` call is a
---different extraction of the same file — the key has to carry both, or one
---picker's config silently serves another's cached result. Same shape as
---`util/cache.lua`'s `path::backend::variant`.
---
---`filepath` is canonicalized first: this module's `_cache` is its own,
---separate from `util/cache.lua`'s disk cache, and fzf-lua hands the
---previewer whatever spelling its own file listing produced -- not
---necessarily the canonical one `core.dispatcher` keys the disk cache on.
---Without this, the same document could extract twice under two spellings
---(wasteful) or, worse, two different documents sharing a relative name in
---different cwds could serve each other's cached text -- the exact
---path-spelling hazard `util/cache.lua`'s own fix (fea0623) closed for the
---disk cache, left open here for this module's in-memory one.
---@param filepath string
---@param backend_id string|nil
---@param max_pages integer
---@return string
local function cache_key(filepath, backend_id, max_pages)
  return string.format("%s::%s::%s", path.canonical(filepath), backend_id or "auto", max_pages)
end

---The file an entry of fzf-lua stands for: without colours and icons, a relative name under the folder of the list.
---@param entry string
---@return string
local function entry_file(entry)
  local ok_utils, utils = pcall(require, "fzf-lua.utils")
  local winobj = ok_utils and utils.fzf_winobj and utils.fzf_winobj() or nil
  local cwd = winobj and winobj._o and winobj._o.cwd or nil

  local ok_path, fzf_path = pcall(require, "fzf-lua.path")
  if ok_path then
    local file = fzf_path.entry_to_file(entry, { cwd = cwd })
    if file and file.path then return file.path end
  end

  -- what stands before the last no-break space (U+2002) is an icon
  local name = entry:gsub("\27%[[%d;]*m", ""):gsub("^.*\226\128\130", "")
  return name
end

---The preview function for `preview =` of fzf-lua or for a previewer that fills a buffer.
---
--- * fzf-lua calls it with the list of the entries under the cursor (and the size of the preview) and shows what it
---   returns. It must not wait, so a document that is not read yet is extracted in the background and shows its text
---   the next time the cursor comes to it.
--- * With `(filepath, bufnr)` it writes the text into that buffer, when it is there.
---@param opts? { backend_id?: string, max_pages?: integer }
---@return fun(entry: string|string[], bufnr?: integer, extra?: any): string?
function M.preview_fn(opts)
  opts = opts or {}
  local pdfport = require("pdfport")
  local max_pages = opts.max_pages or 5
  local running, failed = {}, {} ---@type table<string, true>, table<string, string>

  ---@param filepath string
  ---@param done fun(result: table)
  local function extract(filepath, done)
    pdfport.extract({
      path = filepath,
      backend_id = opts.backend_id,
      max_pages = max_pages,
      __callback = done,
    })
  end

  ---@param items string[]
  ---@return string
  local function for_fzf(items)
    local filepath = items[1] and entry_file(items[1])
    if not filepath or not filepath:lower():match("%.pdf$") then
      return "pdfport: no preview for this file (PDF files only)"
    end

    local key = cache_key(filepath, opts.backend_id, max_pages)
    if not _cache[key] and not failed[key] and not running[key] then
      running[key] = true
      extract(filepath, function(result)
        running[key] = nil
        if result.text then
          _cache[key] = result.text
        else
          failed[key] = "error: " .. (result.error or "")
        end
      end)
    end
    if _cache[key] then return (_cache[key]:gsub("\r\n", "\n")) end
    -- An error is not remembered: shown once, the next preview tries again.
    local message = failed[key]
    failed[key] = nil
    return message or "pdfport: extracting... (come back to this entry to read it)"
  end

  return function(entry, bufnr, _)
    if type(entry) == "table" then return for_fzf(entry) end

    local filepath = entry
    if not filepath or not filepath:lower():match("%.pdf$") then return end
    if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then return end

    local function write(text, ft)
      local lines = vim.split((text:gsub("\r\n", "\n")), "\n", { plain = true })
      vim.bo[bufnr].modifiable = true
      vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
      vim.bo[bufnr].filetype = ft or "text"
      vim.bo[bufnr].modifiable = false
    end

    local key = cache_key(filepath, opts.backend_id, max_pages)
    if _cache[key] then
      write(_cache[key], "markdown")
      return
    end

    write("pdfport: extracting...", "text")

    extract(filepath, function(result)
      if not vim.api.nvim_buf_is_valid(bufnr) then return end
      local text = result.text or ("error: " .. (result.error or ""))
      -- An error is not remembered: the next preview tries again.
      if result.text then _cache[key] = text end
      write(text, result.format == "markdown" and "markdown" or "text")
    end)
  end
end

return M
