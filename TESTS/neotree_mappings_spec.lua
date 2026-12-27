-- TESTS/neotree_mappings_spec.lua -- neo-tree takes `window.mappings` as lhs -> command name: a
-- per-mode sub-table makes its renderer raise "mapping needs to be either a function or a valid
-- name of a command". Visual mode is the `<name>_visual` command, called with the selected nodes.

return function(H)
  local opened = {}
  H.with_modules({
    pdfport = {
      open = function(opts)
        opened[#opened + 1] = opts.path
      end,
    },
    ["lib.nvim.bindings.keymap.which_key"] = { add_group = function() end },
    ["pdfport.util.batch"] = H.UNLOAD,
    ["pdfport.integrations.neotree"] = H.UNLOAD,
  }, function()
    local neotree = require("pdfport.integrations.neotree")
    local commands, map = neotree.commands(), neotree.keymaps()

    for lhs, name in pairs(map) do
      H.eq(type(name), "string", lhs .. " maps to a command name")
      H.ok(commands[name], lhs .. " names a command of commands()")
    end
    H.eq(map["<leader>pb"], "pdfport_batch", "the batch key is mapped")

    local function node(path)
      return {
        get_id = function()
          return path
        end,
      }
    end
    H.ok(commands.pdfport_batch_visual, "the batch command has its visual-mode variant")
    commands.pdfport_batch_visual(
      {},
      { node("/d/a b.pdf"), node("/d/notes.txt"), node("/d/C.PDF"), node("/d/a b.pdf") }
    )
    H.eq_list(opened, { "/d/a b.pdf", "/d/C.PDF" }, "every selected PDF is opened once")
  end)
end
