-- TESTS/autocmds_idempotent_spec.lua -- registering again (a second setup()) replaces the
-- autocommand: one mode picker per opened PDF, not one per setup() call.

return function(H)
  local autocmds = require("pdfport.bindings.autocmds")
  local function count(group)
    return #vim.api.nvim_get_autocmds({ group = group })
  end

  autocmds.register_bufreadcmd()
  autocmds.register_bufreadcmd()
  H.eq(count("pdfport_bufreadcmd"), 1, "one BufReadCmd")

  autocmds.on_filetype("oil", "pdfport_spec_ft", function() end)
  autocmds.on_filetype("oil", "pdfport_spec_ft", function() end)
  H.eq(count("pdfport_spec_ft"), 1, "one FileType autocommand")

  -- A later setup() with the option off takes the BufReadCmd of an earlier one away.
  local pdfport = require("pdfport")
  pdfport.setup({ auto_open_on_read = true, deps_popup = false })
  H.eq(count("pdfport_bufreadcmd"), 1, "setup() with auto_open_on_read registers it")
  pdfport.setup({ auto_open_on_read = false, deps_popup = false })
  H.eq(count("pdfport_bufreadcmd"), 0, "and a later setup() without it removes it")
end
