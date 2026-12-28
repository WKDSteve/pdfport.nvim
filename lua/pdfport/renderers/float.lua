---@module 'pdfport.renderers.float'
---@brief Renders extracted PDF text in a centered floating window.
---@description
--- Delegates window/buffer creation to lib.nvim.window.make_scratch (same
--- 80% centered float, rounded border, nofile/read-only scratch buffer,
--- q/<Esc>-to-close via nice_quit). opts.float_opts (`render_opts.float_opts`
--- in setup(), or per call) is merged onto the make_scratch opts for the
--- fields it directly supports (width/height/row/col/border/title/title_pos);
--- it is not an arbitrary nvim_open_win override passthrough.

local make_scratch = require("lib.nvim.window.make_scratch")

local M = {}

---Show the text in a floating window.
---@param result PdfPort.Result
---@param opts PdfPort.OpenOpts
---@return nil
function M.render(result, opts)
  -- pdftotext and the Python backends end lines with CRLF on Windows.
  local lines = vim.split(((result.text or ""):gsub("\r\n", "\n")), "\n", { plain = true })
  local ft = (result.format == "markdown") and "markdown" or "text"

  local window = require("pdfport.renderers._window")
  local asked = opts._asked
  if asked and not window.still_here(asked) then
    -- a float would take the focus, or lie over what the user does now: a split beside instead
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype = ft
    window.open_beside(buf, asked)
    return
  end

  local scratch_opts = vim.tbl_extend("force", {
    lines = lines,
    filetype = ft,
    title = string.format(" pdfport: %s ", vim.fn.fnamemodify(opts.path or "", ":t")),
    title_pos = "center",
    width = 0.8,
    height = 0.8,
    wo = { wrap = true, linebreak = true },
    nice_quit = true,
  }, opts.float_opts or {})

  make_scratch(scratch_opts)
end

return M
