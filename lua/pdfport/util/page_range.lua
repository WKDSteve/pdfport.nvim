---@module 'pdfport.util.page_range'
---@brief Page-range picker for terminal/float modes.
---@description
--- Prompts for a page-range string ("1-3,5,7") and parses it into an
--- explicit page list, so terminal/float open-flows can offer the same
--- page-selection ability extract_opts.pages already supports programmatically.

local M = {}

---Read a page list like `1-3,5`: sorted, each page once.
---@param input string
---@return integer[]|nil  nil = no explicit selection (caller falls back to its own default)
function M.parse(input)
  input = vim.trim(input or "")
  if input == "" then return nil end

  local pages = {}
  local seen = {}
  for part in input:gmatch("[^,]+") do
    part = vim.trim(part)
    local a, b = part:match("^(%d+)%s*-%s*(%d+)$")
    if a and b then
      a, b = tonumber(a), tonumber(b)
      if a and b and a >= 1 and a <= b then
        for p = a, b do
          if not seen[p] then
            seen[p] = true
            pages[#pages + 1] = p
          end
        end
      end
    else
      -- Digits only: tonumber() also reads "nan" (which cannot key a table),
      -- "inf" and "-3", none of them a page.
      local n = part:match("^%d+$") and tonumber(part)
      if n and n >= 1 then
        if not seen[n] then
          seen[n] = true
          pages[#pages + 1] = n
        end
      end
    end
  end

  if #pages == 0 then return nil end
  table.sort(pages)
  return pages
end

---Ask for a page list.
---@param callback fun(pages: integer[]|nil): nil  called with nil if the prompt was left blank; not called
---if it was cancelled
---@return nil
function M.prompt(callback)
  local title = "pdfport pages (e.g. 1-3,5 — blank = default): "

  -- ui.nvim is a soft dependency (see docs/requirements.md and
  -- util/picker.lua's own pcall around the same module) — a bare require
  -- here would make it hard for exactly this one prompt.
  local kit_ok, kit = pcall(require, "ui.kit")
  if kit_ok and type(kit.input) == "function" then
    kit.input({
      title = title,
      on_submit = function(input)
        callback(M.parse(input))
      end,
    })
    return
  end

  vim.ui.input({ prompt = title }, function(input)
    -- nil is <Esc>: nothing is opened, as with the kit prompt. A blank line is "".
    if input == nil then return end
    callback(M.parse(input))
  end)
end

return M
