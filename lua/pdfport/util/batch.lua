---@module 'pdfport.util.batch'
---@brief Visual-mode batch-open: resolve every line in the visual selection
---to a PDF path and open each one.
---@description
--- Reuses each file-tree integration's own cursor-based path resolver
--- unchanged: the selection is walked line by line, the window cursor is
--- moved to each line in turn, and the integration's existing
---`current_node_path()`-style function is called exactly as it already is
--- for the single-node keymaps — no new per-adapter "node at line N" API
--- is required.

local M = {}

---Open every PDF of the Visual selection in a file tree.
---@param resolve_path fun(): string|nil  cursor-based path resolver (same fn the integration's normal-mode actions already use)
---@return nil
function M.open_selected(resolve_path)
  local notify = require("pdfport.util.notify").create("[pdfport.batch]")

  -- Called from a Visual-mode mapping (the netrw/nvim-tree/oil `<leader>pb`)
  -- the selection is still active, and Neovim sets its marks '< and '> only
  -- when Visual mode ends: read now, they name the previous selection or
  -- nothing ("no visual selection"). End it first. A caller that already left
  -- Visual mode (neo-tree's command) is unaffected.
  if vim.api.nvim_get_mode().mode:match("^[vV\22]") then
    vim.cmd("normal! " .. vim.api.nvim_replace_termcodes("<Esc>", true, false, true))
  end

  local win = vim.api.nvim_get_current_win()
  local ok_cur, cur = pcall(vim.api.nvim_win_get_cursor, win)

  local start_line = vim.fn.line("'<")
  local end_line = vim.fn.line("'>")
  if start_line == 0 or end_line == 0 then
    notify.warn("no visual selection")
    return
  end
  if start_line > end_line then
    start_line, end_line = end_line, start_line
  end

  local found = {}
  for line = start_line, end_line do
    pcall(vim.api.nvim_win_set_cursor, win, { line, 0 })
    local ok_path, path = pcall(resolve_path)
    if ok_path and path then found[#found + 1] = path end
  end

  if ok_cur then pcall(vim.api.nvim_win_set_cursor, win, cur) end

  M.open_paths(found)
end

---Open every PDF among `candidates`, each once, and say how many were opened.
---@param candidates string[]  paths of any kind; only the PDFs are taken
---@return nil
function M.open_paths(candidates)
  local notify = require("pdfport.util.notify").create("[pdfport.batch]")

  local paths = {}
  local seen = {}
  for _, path in ipairs(candidates) do
    if not seen[path] and path:lower():match("%.pdf$") then
      seen[path] = true
      paths[#paths + 1] = path
    end
  end

  if #paths == 0 then
    notify.warn("no PDF files in selection")
    return
  end

  -- The summary used to read `opened %d PDF(s)` with `#paths` -- the number
  -- of files *attempted*. Opening is asynchronous and reports failures
  -- through its own error callback, so a selection where three of five failed
  -- still claimed all five had opened. Counting the settled outcomes instead
  -- means waiting for them, which is what `on_done` exists for.
  local pdfport = require("pdfport")
  local total = #paths
  local opened, failed, settled = 0, 0, 0

  for _, p in ipairs(paths) do
    pdfport.open(
      { path = p, mode = "buffer", split = "vsplit", focus = false },
      -- Per-file errors still surface immediately: a summary at the end is
      -- not a substitute for saying which file failed and why.
      notify.error,
      function(ok)
        if ok then
          opened = opened + 1
        else
          failed = failed + 1
        end

        settled = settled + 1
        if settled < total then return end

        if failed == 0 then
          notify.info(("opened %d PDF(s)"):format(opened))
        else
          notify.warn(("opened %d of %d PDF(s), %d failed"):format(opened, total, failed))
        end
      end
    )
  end
end

return M
