---@module 'pdfport.util.page_options'
---@brief Checks `page_size`, `margin`, `dpi` and `fit` and turns them into numbers.
---@description
--- The values end up on a command line, in a stylesheet or in a LaTeX/Typst variable. Nothing of
--- the given text gets there: every producer works from the numbers and the three fit names of the
--- layout that `M.parse()` returns.

local M = {}

---The four options, in the order messages name them.
---@type string[]
M.KEYS = { "page_size", "margin", "dpi", "fit" }

---@internal Width and height in mm, portrait. A and B are the ISO sizes.
---@type table<string, number[]>
local SIZES = {
  a0 = { 841, 1189 },
  a1 = { 594, 841 },
  a2 = { 420, 594 },
  a3 = { 297, 420 },
  a4 = { 210, 297 },
  a5 = { 148, 210 },
  a6 = { 105, 148 },
  b4 = { 250, 353 },
  b5 = { 176, 250 },
  letter = { 215.9, 279.4 },
  legal = { 215.9, 355.6 },
  tabloid = { 279.4, 431.8 },
}

---The names `page_size` knows, in the order completion offers them.
---@type string[]
M.SIZE_NAMES =
  { "A4", "A5", "A3", "A6", "A2", "A1", "A0", "B4", "B5", "Letter", "Legal", "Tabloid" }

---@internal
local MM_PER = { mm = 1, cm = 10, ["in"] = 25.4, pt = 25.4 / 72 }

---@internal The longest side a PDF page can have without a user unit: 200 inches.
local MAX_MM = 5080

---@internal
local MAX_DPI = 2400

---@internal
local FITS = { contain = true, fill = true, native = true }

---@internal
---@param text string
---@return number|nil mm
local function length(text)
  local number, unit = text:match("^(%d+%.?%d*)%s*(%a%a)$")
  local factor = unit and MM_PER[unit:lower()]
  return factor and tonumber(number) * factor or nil
end

---A number for a command line or a stylesheet: at most three decimals, no trailing zeros, never an exponent.
---@param value number
---@return string
function M.number(value)
  local text = ("%.3f"):format(value):gsub("0+$", ""):gsub("%.$", "")
  return text
end

---Read a paper size from the options.
---@param value any
---@return PdfPort.PageSize|nil
---@return string? reason
function M.page_size(value)
  local reason = "must be a paper size (A0-A6, B4, B5, Letter, Legal, Tabloid, optionally followed by"
    .. ' "landscape") or width x height with units, like "148mm x 210mm"'
  if type(value) ~= "string" then return nil, reason end
  local text = vim.trim(value):lower()

  local name, turn = text:match("^(%w+)%s*(%a*)$")
  local size = name and SIZES[name]
  if size and (turn == "" or turn == "portrait" or turn == "landscape") then
    if turn == "landscape" then
      return { width = size[2], height = size[1], name = name, landscape = true }
    end
    return { width = size[1], height = size[2], name = name, landscape = false }
  end

  local w, h = text:match("^([%d%.]+%s*%a%a)%s*x%s*([%d%.]+%s*%a%a)$")
  local width, height = w and length(w), h and length(h)
  if not width or not height then return nil, reason end
  if width < 1 or height < 1 or width > MAX_MM or height > MAX_MM then
    return nil, ("must be between 1mm and %dmm on each side"):format(MAX_MM)
  end
  return { width = width, height = height }
end

---Read a margin from the options.
---@param value any
---@return number|nil mm
---@return string? reason
function M.margin(value)
  local mm = type(value) == "string" and length(vim.trim(value)) or nil
  if not mm or mm > MAX_MM then
    return nil, 'must be one length with a unit (mm, cm, in, pt), like "20mm"'
  end
  return mm
end

---Read a resolution from the options.
---@param value any
---@return integer|nil dpi
---@return string? reason
function M.dpi(value)
  if type(value) ~= "number" or value < 1 or value > MAX_DPI or value % 1 ~= 0 then
    return nil, ("must be a whole number from 1 to %d"):format(MAX_DPI)
  end
  return value
end

---Read how a picture is to fill its page.
---@param value any
---@return "contain"|"fill"|"native"|nil fit
---@return string? reason
function M.fit(value)
  if type(value) ~= "string" or not FITS[value] then
    return nil, 'must be "contain", "fill" or "native"'
  end
  return value
end

---The layout of one call, nil when none of the options is set. `false` counts as not set, so that
---a call can switch off a value from `setup()`.
---@param opts table  the options of the call over those of `setup()`
---@param per_call? table  the options of the call alone, so that a message can say what comes from `setup()`
---@return PdfPort.PageLayout|nil layout
---@return string? error_msg
function M.parse(opts, per_call)
  local layout = {}
  for _, key in ipairs(M.KEYS) do
    local value = opts[key]
    if value ~= nil and value ~= false then
      local parsed, reason = M[key](value)
      if parsed == nil then
        return nil, ("option '%s' %s, got %s"):format(key, reason, vim.inspect(value))
      end
      layout[key] = parsed
    end
  end
  if next(layout) == nil then return nil end

  local size, margin = layout.page_size, layout.margin
  if size and margin and 2 * margin >= math.min(size.width, size.height) then
    local function named(key)
      local origin = per_call and per_call[key] == nil and " from setup()" or ""
      return ("%s = %s%s"):format(key, vim.inspect(opts[key]), origin)
    end
    return nil, ("%s leaves no room on the page (%s)"):format(named("margin"), named("page_size"))
  end
  return layout
end

return M
