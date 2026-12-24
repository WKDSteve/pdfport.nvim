-- TESTS/netrw_spaces_spec.lua -- the netrw keymaps take a file name with spaces whole,
-- wherever on the line the cursor is.

return function(H)
  local dir = vim.fn.fnamemodify(H.tempfile("", { "x" }), ":h")
  vim.fn.writefile({ "x" }, dir .. "/my report.pdf")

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

    for _, line in ipairs({ "my report.pdf", "my report.pdf    12 01/01/2026", "| my report.pdf" }) do
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line })
      vim.api.nvim_win_set_cursor(0, { 1, 3 })
      opened = nil
      vim.cmd("normal gT")
      H.eq(opened, dir .. "/my report.pdf", line)
    end
  end)
end
