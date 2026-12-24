-- TESTS/merge_command_paths_spec.lua -- `:PdfPort merge` expands `~` and variables in the
-- inputs, not only in the output.

return function(H)
  local saved = vim.env.PDFPORT_SPEC_DIR
  vim.env.PDFPORT_SPEC_DIR = "/tmp/pdfport-spec"

  local got
  require("pdfport.bindings.usrcmds").register({
    merge = function(opts)
      got = opts
    end,
  })
  vim.cmd("PdfPort merge out.pdf $PDFPORT_SPEC_DIR/a.pdf ~/b.pdf")
  vim.env.PDFPORT_SPEC_DIR = saved

  H.eq(got.inputs[1], "/tmp/pdfport-spec/a.pdf", "the variable is expanded")
  H.eq(got.inputs[2], vim.uv.os_homedir() .. "/b.pdf", "and the home folder")
end
