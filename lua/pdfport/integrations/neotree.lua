---@module 'pdfport.integrations.neotree'
---@brief Neo-tree integration for pdfport.nvim.
---@description
--- Usage in neotree config:
---
---   local pdfport_neo = require("pdfport.integrations.neotree")
---   opts.commands = vim.tbl_extend("force", opts.commands, pdfport_neo.commands())
---   opts.filesystem.window.mappings = vim.tbl_extend(
---     "force", opts.filesystem.window.mappings, pdfport_neo.keymaps()
---   )
---
--- Pass `false` for any action to disable that default keymap, e.g.:
---
---   pdfport_neo.keymaps({ open_system = false })

local M = {}

local notify = require("pdfport.util.notify").create("[pdfport.neotree]")
local picker = require("pdfport.util.picker")
local keymaps = require("pdfport.bindings.keymaps")

---@internal
---@param state table
---@return string|nil
local function node_path(state)
  if not state then return nil end
  local tree = state.tree
  if not tree then return nil end
  local node = tree:get_node()
  if not node then return nil end
  return node:get_id()
end

---@internal
---Same check, duplicated per-tree.
---@see pdfport.integrations.netrw, pdfport.integrations.nvim_tree, pdfport.integrations.oil
---@param path string
---@return boolean
local function is_pdf(path)
  if not path or path == "" then return false end
  return path:lower():match("%.pdf$") ~= nil
end

---The commands for neo-tree's `commands` option.
---@return table<string, fun(state: table): nil>
function M.commands()
  return {
    pdfport_open = function(state)
      local path = node_path(state)
      if not path or not is_pdf(path) then
        notify.warn("not a PDF file")
        return
      end
      picker.open_via_picker(path)
    end,

    pdfport_text = function(state)
      local path = node_path(state)
      if not path or not is_pdf(path) then return end
      require("pdfport").open({ path = path, mode = "buffer", split = "vsplit", focus = true })
    end,

    pdfport_system = function(state)
      local path = node_path(state)
      if not path or not is_pdf(path) then return end
      require("pdfport").open({ path = path, mode = "system" })
    end,

    pdfport_terminal = function(state)
      local path = node_path(state)
      if not path or not is_pdf(path) then return end
      require("pdfport").open({ path = path, mode = "terminal" })
    end,

    pdfport_batch = function(state)
      require("pdfport.util.batch").open_selected(function()
        return node_path(state)
      end)
    end,

    -- neo-tree runs `<name>_visual` for a mapping pressed in Visual mode.
    pdfport_batch_visual = function(_, selected_nodes)
      local paths = {}
      for _, node in ipairs(selected_nodes or {}) do
        paths[#paths + 1] = node:get_id()
      end
      require("pdfport.util.batch").open_paths(paths)
    end,
  }
end

---@type table<string, string>
local COMMAND_NAMES = {
  open = "pdfport_open",
  open_text = "pdfport_text",
  open_system = "pdfport_system",
  open_terminal = "pdfport_terminal",
  open_batch = "pdfport_batch",
}

---The keys for those commands.
---@param opts? PdfPort.KeymapOpts
---@return table<string, string>  lhs -> command name, the shape of neo-tree's `window.mappings`
function M.keymaps(opts)
  -- "bind nothing at all", as on the other trees: no mappings, no which-key group.
  if type(opts) == "table" and opts.preset == false then return {} end

  local resolved = keymaps.resolve(opts)
  keymaps.register_which_key(resolved)

  local map = {}
  for action, lhs in pairs(resolved) do
    if lhs then map[lhs] = COMMAND_NAMES[action] end
  end
  return map
end

return M
