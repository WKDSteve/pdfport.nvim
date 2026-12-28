---@module 'pdfport.integrations.netrw'
---@brief netrw integration for pdfport.nvim.
---@description
--- Registers buffer-local keymaps whenever netrw opens.
--- netrw does not provide a Lua API -- paths are derived from vim.b.netrw_curdir
--- and the word under cursor.
---
--- Usage:
---
---   require("pdfport.integrations.netrw").setup()
---
--- Pass `false` for any action to disable that default keymap, e.g.:
---
---   require("pdfport.integrations.netrw").setup({ open_system = false })
---
--- What each key does lives in `pdfport.bindings.keymaps`, shared with the
--- other file trees: the only thing that differs here is how the path under
--- the cursor is found.

local M = {}

local notify = require("pdfport.util.notify").create("[pdfport.netrw]")
local autocmds = require("pdfport.bindings.autocmds")
local keymaps = require("pdfport.bindings.keymaps")

---@internal
---The PDF the cursor line names, or nil. `<cfile>` stops at a space, so the
---listing's line is read: thin and tree styles hold the name alone, the long
---and wide styles pad the next column with blanks.
---@param dir string  ends in a separator
---@return string|nil
local function line_file(dir)
  local line = vim.api.nvim_get_current_line():gsub("^[|%s]*", ""):gsub("\t.*$", "")
  ---@param name string
  ---@return boolean
  local function is_listed_pdf(name)
    return name:lower():match("%.pdf$") ~= nil and vim.fn.filereadable(dir .. name) == 1
  end
  -- the line as a whole first: a name may hold two blanks in a row itself
  local whole = line:gsub("%s+$", "")
  if is_listed_pdf(whole) then return whole end
  local name = line:gsub("%s%s+.*$", ""):gsub("%s+$", "")
  if is_listed_pdf(name) then return name end
end

---@internal
---Same-shaped helper, filetype-specific.
---@see pdfport.integrations.nvim_tree, pdfport.integrations.oil
---@return string|nil
local function current_node_path()
  local dir = vim.b.netrw_curdir
  if not dir or dir == "" then return nil end
  local sep = (dir:sub(-1) == "/" or dir:sub(-1) == "\\") and "" or "/"
  -- <cfile> raises E446 on an empty line in newer Neovim.
  local ok, cfile = pcall(vim.fn.expand, "<cfile>")
  local file = line_file(dir .. sep) or (ok and cfile)
  if not file or file == "" then return nil end
  return dir .. sep .. file
end

---Bind the pdfport keys in every netrw buffer.
---@param opts? PdfPort.KeymapOpts
---@return nil
function M.setup(opts)
  autocmds.on_filetype("netrw", "pdfport_netrw", function(buf)
    keymaps.bind(buf, "netrw", current_node_path, notify, opts)
  end)
end

return M
