-- TESTS/netrw_double_blank_spec.lua -- a name with two blanks in a row is taken whole, not cut
-- there as if a column of netrw's long style began.

return function(H)
  local dir = vim.fn.fnamemodify(H.tempfile("", { "x" }), ":h")
  vim.fn.writefile({ "x" }, dir .. "/my  report.pdf")
  vim.fn.writefile({ "x" }, dir .. "/report.pdf")

  local opened
  H.with_modules({
    pdfport = {
      open = function(opts)
        opened = opts.path
      end,
    },
    ["pdfport.integrations.netrw"] = H.UNLOAD,
  }, function()
    require("pdfport.integrations.netrw").setup({ open_text = "gT" })
    local buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_set_current_buf(buf)
    vim.b[buf].netrw_curdir = dir
    vim.bo[buf].filetype = "netrw"

    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "my  report.pdf" })
    -- on the second word, where <cfile> is the other file
    vim.api.nvim_win_set_cursor(0, { 1, 6 })
    vim.cmd("normal gT")
    H.eq(opened, dir .. "/my  report.pdf")
  end)
end
