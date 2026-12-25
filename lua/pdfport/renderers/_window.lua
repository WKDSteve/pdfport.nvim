---@module 'pdfport.renderers._window'
---@brief Window helpers shared by the renderers that open their own window.
---@description
--- `buffer` shows a scratch buffer in a split/tab/the current window, `terminal` runs a display job
--- in a fresh split; both need the same three steps: open a window for a layout, give focus back
--- to where the user was, and close a window only if it still exists. The float renderer opens its
--- window through `lib.nvim.window.make_scratch` and does not use this module.

local api = vim.api

local M = {}

---@alias PdfPort.WindowLayout "current"|"split"|"vsplit"|"tab"|"new"

--- Open a window for `layout` and make it current. `current` reuses the current window; `new` is
--- an empty split below (`:new`), for a terminal job to fill. With `bufnr` the window shows it.
---@param layout PdfPort.WindowLayout
---@param bufnr? integer
---@return integer win
function M.open(layout, bufnr)
  if layout == "tab" then
    vim.cmd("tabnew")
  elseif layout == "split" then
    vim.cmd("split")
  elseif layout == "vsplit" then
    vim.cmd("vsplit")
  elseif layout == "new" then
    vim.cmd("new")
  end
  local win = api.nvim_get_current_win()
  if bufnr then api.nvim_win_set_buf(win, bufnr) end
  return win
end

--- Where something was asked for whose answer comes later.
---@class PdfPort.Asked
---@field win integer
---@field buf integer
---@field mode string

--- The window, buffer and mode the user is in now.
---@return PdfPort.Asked
function M.asked_here()
  return {
    win = api.nvim_get_current_win(),
    buf = api.nvim_get_current_buf(),
    mode = api.nvim_get_mode().mode:sub(1, 1),
  }
end

--- Is the user still where `asked` was, and not typing? Being in a window whose buffer has the
--- variable `own` (an earlier result of the same request, which took the focus itself) is no
--- moving on, as long as the window of `asked` in the same tab page still shows its buffer. Terminal
--- mode there is none either: a user's `TermOpen` autocommand may have started it (`startinsert`).
---@param asked PdfPort.Asked
---@param own? string
---@return boolean
function M.still_here(asked, own)
  if not api.nvim_win_is_valid(asked.win) or api.nvim_win_get_buf(asked.win) ~= asked.buf then
    return false
  end
  local mode = api.nvim_get_mode().mode:sub(1, 1)
  if api.nvim_get_current_win() == asked.win then
    return mode == "n" or (mode == asked.mode and not mode:find("[iR]"))
  end
  return own ~= nil
    and vim.b[own] == true
    and (mode == "n" or mode == "t")
    and api.nvim_win_get_tabpage(asked.win) == api.nvim_get_current_tabpage()
end

--- Show `bufnr` in a split that does not take the focus: below the window of `asked` if that still
--- shows its buffer, else at the bottom of the current tab page.
---@param bufnr integer
---@param asked PdfPort.Asked
---@return integer win
function M.open_beside(bufnr, asked)
  if api.nvim_win_is_valid(asked.win) and api.nvim_win_get_buf(asked.win) == asked.buf then
    -- raises when the window is too low to be split
    local ok, win = pcall(api.nvim_open_win, bufnr, false, { split = "below", win = asked.win })
    if ok then return win end
  end
  return api.nvim_open_win(bufnr, false, { split = "below", win = -1 })
end

--- Give focus back to `win` (where the user was) or, when it is gone, to the previous window.
---@param win? integer
---@return nil
function M.restore_focus(win)
  if win and win ~= 0 and api.nvim_win_is_valid(win) then
    api.nvim_set_current_win(win)
  else
    vim.cmd("wincmd p")
  end
end

--- Close `win` if it still exists and is not `keep` (the window to leave alone, usually the one the
--- user started in). Returns whether a window was closed.
---@param win? integer
---@param keep? integer
---@return boolean
function M.close(win, keep)
  if not win or win == keep or not api.nvim_win_is_valid(win) then return false end
  return pcall(api.nvim_win_close, win, true)
end

return M
