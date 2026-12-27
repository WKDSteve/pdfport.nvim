-- TESTS/merge_command_blanks_spec.lua -- a name with a blank is not cut into an output and inputs of its own.
--
-- `:PdfPort merge my out.pdf a.pdf b.pdf` must not write a file "my": a word that is no .pdf refuses the whole
-- line. Driven through the real `:PdfPort` command; the merge API is a recorder, so no program is started and no
-- file is written.

return function(H)
  local merged = {} ---@type table[]
  require("pdfport.bindings.usrcmds").register({
    merge = function(opts)
      merged[#merged + 1] = opts
    end,
  })
  local notify = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function() end

  ---@param cmd string
  local function run(cmd)
    merged = {}
    pcall(vim.cmd, cmd)
    return #merged
  end

  local ok, err = pcall(function()
    for _, cmd in ipairs({
      "PdfPort merge my out.pdf a.pdf b.pdf",
      "PdfPort merge out.pdf my file.pdf b.pdf",
      "PdfPort merge out.pdf a.pdf b.pdf now",
      "PdfPort merge out a.pdf b.pdf",
    }) do
      H.eq(run(cmd), 0, "nothing is merged: " .. cmd)
    end
    H.eq(run("PdfPort merge my\\ out.PDF my\\ file.pdf b.pdf"), 1, "control: escaped blanks")
    H.ok(merged[1].output:find("my out.PDF", 1, true), "the output is whole")
    H.ok(merged[1].inputs[1]:find("my file.pdf", 1, true), "and the input")
  end)

  vim.notify = notify
  pcall(vim.api.nvim_del_user_command, "PdfPort")
  H.ok(ok, tostring(err))
end
