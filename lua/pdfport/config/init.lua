---@module 'pdfport.config'
---@brief Configuration management for pdfport.nvim.
---@description
--- See config/DEFAULTS.lua for every configurable key and its default value.

local M = {}

local defaults = require("pdfport.config.DEFAULTS")
local page_options = require("pdfport.util.page_options")
local notify = require("pdfport.util.notify").create("[pdfport.config]")

---@internal
---@param value any
---@return boolean ok
---@return string? reason
local function is_positive_number(value)
  if type(value) ~= "number" or value <= 0 then return false, "must be a positive number" end
  return true
end

---@internal
---`terminal_size_ratio.width`/`.height` are a fraction of `vim.o.columns`/
---`vim.o.lines` (see `@types/init.lua`'s `PdfPort.TerminalSizeRatio`) --
---anything outside (0, 1] is either meaningless or, for a non-number,
---crashes `renderers/terminal.lua`'s `vim.o.columns * size_ratio.width`
---(ERR-22: that arithmetic runs inside an async callback with nothing
---above it to catch the error).
---@param value any
---@return boolean ok
---@return string? reason
local function is_unit_fraction(value)
  if type(value) ~= "number" or value <= 0 or value > 1 then
    return false, "must be a number in (0, 1]"
  end
  return true
end

---@internal
---The check `pdfport.create()` applies to the same option.
---@param key "page_size"|"margin"|"dpi"|"fit"
---@return fun(value: any): boolean, string?
local function checked(key)
  return function(value)
    local parsed, reason = page_options[key](value)
    return parsed ~= nil, reason
  end
end

---Keys `setup()` accepts and, for the option tables among them, their own
---keys -- those of `@types/init.lua`'s `PdfPort.ExtractOpts`/`RenderOpts`/
---`CreateOpts` that work as a configured default (the rest: `NO_EFFECT`). A spec
---is one of three shapes: `true` accepts any value
---unchanged (arrays and opaque nested maps like `create_chain`, where no
---fixed set of sub-keys exists to check against); a nested table recurses
---into that field's own known sub-keys -- to whatever depth this table
---declares, not just one level, so `render_opts.terminal_size_ratio.width`
---is checked exactly like a top-level key; a function validates the leaf
---value itself (`ok, reason = fn(value)`), for a field whose type is right
---but whose range is not (ERR-22).
---@alias PdfPort.Config.KnownSpec true|table<string, PdfPort.Config.KnownSpec>|fun(value: any): boolean, string?
---@type table<string, PdfPort.Config.KnownSpec>
local KNOWN = {
  default_backend = true,
  fallback_chain = true,
  extract_opts = {
    pages = true,
    max_pages = true,
    prompt = true,
    model = true,
    timeout_ms = true,
    cache = true,
  },
  render_opts = {
    mode = true,
    split = true,
    float_opts = true,
    terminal_tool = true,
    terminal_dpi = is_positive_number,
    terminal_size_ratio = {
      width = is_unit_fraction,
      height = is_unit_fraction,
    },
    focus = true,
    pages = true,
  },
  create_opts = {
    page_size = checked("page_size"),
    margin = checked("margin"),
    dpi = checked("dpi"),
    fit = checked("fit"),
    title = true,
    toc = true,
    template = true,
    timeout_ms = true,
  },
  create_chain = true,
  pdf_engine = true,
  claude_api_key = true,
  gemini_api_key = true,
  ollama_host = true,
  ollama_model = true,
  auto_open_on_read = true,
  progress_style = true,
  deps_popup = true,
  debug = true,
}

---Keys of the option tables that name one call, not a default: nothing ever read them from
---`setup()`, the call's own value always decided. Earlier versions accepted them, so an old
---config keeps loading without a warning; `:checkhealth pdfport` names what it still carries.
---@type table<string, string[]>
local NO_EFFECT = {
  extract_opts = { "path" },
  render_opts = { "path", "backend_id" },
  create_opts = {
    "inputs",
    "text",
    "bufnr",
    "output",
    "from",
    "producer_id",
    "on_conflict",
    "opts",
  },
}

---@type string[]  the `NO_EFFECT` keys the last `setup()` was given
local ignored = {}

---@internal
---Take the `NO_EFFECT` keys out of `opts` and record them in `ignored`.
---@param opts table  a private copy at its top level; a section is replaced, never edited
---@return nil
local function strip_no_effect(opts)
  for section, keys in pairs(NO_EFFECT) do
    if type(opts[section]) == "table" then
      local rest = vim.tbl_extend("force", {}, opts[section])
      for _, key in ipairs(keys) do
        if rest[key] ~= nil then
          ignored[#ignored + 1] =
            string.format("option '%s.%s' has no effect in setup() and is ignored", section, key)
          rest[key] = nil
        end
      end
      opts[section] = rest
    end
  end
end

local describe_unknown = require("lib.lua.config.schema").describe_unknown

---@internal
---Drop what cannot be merged, and say so, at whatever depth `known`
---declares -- not just one or two levels. A misspelled or out-of-range leaf
---would otherwise land in `_cfg` as a dead or dangerous field with the
---default silently still in force: `vim.tbl_deep_extend("force", ...)`
---accepts anything, and a downstream consumer trusting an unchecked value
---is the other half of ERR-22 (an invalid VALUE, not just an invalid key).
---
---`spec_defaults` mirrors `known` one field at a time and is only consulted
---for a `true` spec (any value goes): when the default at this path is
---itself a table (`fallback_chain`, `create_chain`, ...) a non-table value
---is still rejected, the same as a field with its own known sub-keys --
---`true` means "do not check what is inside", never "any type at all".
---@param opts table
---@param known table<string, PdfPort.Config.KnownSpec>
---@param spec_defaults table|nil  the default value at this same path, for the `true`-spec table check
---@param prefix string  dotted path so far (e.g. `"render_opts."`, or `""` at the top)
---@return table clean  the accepted subset, nested option tables copied
---@return string[] issues
local function sanitize(opts, known, spec_defaults, prefix)
  local clean, issues = {}, {}
  for key, value in pairs(opts) do
    local spec = known[key]
    local default_value = type(spec_defaults) == "table" and spec_defaults[key] or nil
    if spec == nil then
      issues[#issues + 1] = describe_unknown(key, known, prefix)
    elseif type(default_value) == "table" and type(value) ~= "table" then
      issues[#issues + 1] = string.format(
        "option '%s%s' must be a table, got %s -- using the default",
        prefix,
        key,
        type(value)
      )
    elseif type(spec) == "function" then
      local ok, reason = spec(value)
      if ok then
        clean[key] = value
      else
        issues[#issues + 1] = string.format(
          "option '%s%s' %s -- using the default",
          prefix,
          key,
          reason or "is invalid"
        )
      end
    elseif type(spec) == "table" then
      -- `value` is a table here: either default_value was a table too (just
      -- checked above) or this path has no default of its own (e.g. a
      -- render_opts sub-key absent from DEFAULTS.render_opts) and the
      -- check above never fired -- guard it again for that case.
      if type(value) ~= "table" then
        issues[#issues + 1] = string.format(
          "option '%s%s' must be a table, got %s -- using the default",
          prefix,
          key,
          type(value)
        )
      else
        local nested, nested_issues = sanitize(value, spec, default_value, prefix .. key .. ".")
        clean[key] = nested
        for _, issue in ipairs(nested_issues) do
          issues[#issues + 1] = issue
        end
      end
    else
      clean[key] = value
    end
  end
  return clean, issues
end

--- To the schema that `lib.lua.config` infers from the defaults, the sections and values `KNOWN`
--- checks (or deliberately leaves unchecked) are open: it does not second-guess a value `KNOWN` has
--- accepted. Unknown top-level keys are still caught there. The two API keys are `nil` by default,
--- so they are declared by hand.
local ANY = "boolean|number|string|table|function"
---@type table<string, string|table>
local SCHEMA = {}
for key, spec in pairs(KNOWN) do
  SCHEMA[key] = (type(spec) == "table" and { "table" }) or ANY
end

local cfg = require("lib.lua.config").new(defaults(), {
  name = "pdfport",
  schema = SCHEMA,
  optional = { claude_api_key = ANY, gemini_api_key = ANY },
  -- The checks of KNOWN, before the merge: a wrong value is dropped so the default underneath
  -- applies. `opts` is a private copy, so it is rewritten in place.
  normalize = function(opts, issues)
    strip_no_effect(opts)
    local clean, found = sanitize(opts, KNOWN, defaults(), "")
    for key in pairs(opts) do
      opts[key] = nil
    end
    for key, value in pairs(clean) do
      opts[key] = value
    end
    vim.list_extend(issues, found)
  end,
  notify = function(message)
    notify.warn(message)
  end,
})

---Unknown keys, mistyped option tables, and out-of-range values are
---reported once here and again by `:checkhealth pdfport` (see `M.issues()`);
---none of them reach the merge. Every call starts from the defaults.
---@param opts? PdfPort.Config
---@return nil
function M.setup(opts)
  ignored = {}
  cfg.setup(type(opts) == "table" and opts or nil)
end

---The settings in force: the defaults with those of `setup()` over them.
---@return PdfPort.Config
function M.get()
  return cfg.get()
end

---What the last `setup()` ignored: unknown keys, option tables of the wrong type and keys
---without effect (`NO_EFFECT`, not notified), one human-readable line each. Empty when
---everything was accepted (or `setup()` has not run yet).
---@return string[]
function M.issues()
  return vim.list_extend(vim.list_extend({}, cfg.issues()), ignored)
end

return M
