---@module 'pdfport.bindings.usrcmds'
---@brief Registers :PdfPort <subcommand>, one verb built via lib.nvim's
---@brief composer (:Verb sub … + <Tab> completion + Markdown docgen).
---@description
--- Bare `:PdfPort [path]` opens the interactive mode picker; `text`/`float`/
--- `system`/`terminal` open directly in that mode. The write side: `create`
--- and `merge`. Diagnostics: `backends`/`producers` list the live registry,
--- `health` runs :checkhealth. All path-taking routes accept an optional path
--- argument; if omitted they fall back to <cfile> and then the current buffer
--- name. See docs/BINDINGS.md for the full cheatsheet.

local composer = require("lib.nvim.bindings.usercmd.composer")
local notify = require("pdfport.util.notify").create("[pdfport.usrcmds]")
local page_options = require("pdfport.util.page_options")
local page_range = require("pdfport.util.page_range")
local expand_path = require("lib.nvim.cross.fs.expand_path")

local M = {}

---@internal
---The file name under the cursor, or "". `expand("<cfile>")` raises E446 on
---newer Neovim (0.12) when nothing is under the cursor (an empty line, say),
---where it used to answer "", so the call is guarded.
---@return string
local function cursor_file()
  local ok, cfile = pcall(vim.fn.expand, "<cfile>")
  return ok and cfile --[[@as string]] or ""
end

---@internal
---@param arg_lead string
---@return string[]
local function complete_pdf_path(arg_lead)
  if arg_lead == "" then
    local cfile = cursor_file()
    if cfile ~= "" and vim.fn.filereadable(cfile) == 1 then return { cfile } end
    return {}
  end
  -- Names are literal there; a lib.nvim without the function offers nothing.
  local ok, complete_path = pcall(require, "lib.nvim.fs.complete_path")
  if not ok then return {} end
  local pdfs, rest = {}, {}
  for _, p in ipairs(complete_path(arg_lead, "file")) do
    if p:lower():match("%.pdf$") then
      pdfs[#pdfs + 1] = p
    else
      rest[#rest + 1] = p
    end
  end
  vim.list_extend(pdfs, rest)
  return pdfs
end

-- <cfile>-aware, .pdf-prioritized completion — meaningfully different from
-- composer's built-in PATH type (names in alphabetical order), so it's its
-- own registered type rather than a fallback to the built-in.
composer.register_type("PDF_PATH", {
  desc = "PDF file (default: file under the cursor, else current buffer)",
  validate = function(raw)
    return true, raw, nil
  end,
  complete = function(arg_lead)
    return complete_pdf_path(arg_lead)
  end,
})

---@internal
---@param explicit string|nil  Already-extracted positional arg, if any
---@return string|nil
local function resolve_path(explicit)
  -- vim.fn.expand() is Vim's filename expansion: a backtick span in `explicit`
  -- is a command substitution through &shell, and %/#/<cfile>/<cword> are
  -- specials -- all live risks on a path this plugin's own <Tab> completion
  -- (complete_pdf_path, above) can insert verbatim from a real filename.
  -- Only `~` and environment variables are wanted here.
  if explicit and explicit ~= "" then return expand_path(explicit) end
  local cfile = cursor_file()
  if cfile ~= "" then
    local abs = vim.fn.fnamemodify(cfile, ":p")
    if vim.fn.filereadable(abs) == 1 then return abs end
    if vim.fn.filereadable(cfile) == 1 then return cfile end
  end
  local buf_name = vim.api.nvim_buf_get_name(0)
  if buf_name and buf_name ~= "" then return buf_name end
  return nil
end

---@internal
---What `:PdfPort create` was given: the file and the page options.
---
---The composer binds `key=value` words too (`kv` of the route, for completion and help), but takes
---the last of two equal keys, leaves an unknown key as a file name and reads a file called
---`dpi=300.png` as an option. So the words are read here again, as typed.
---@param words string[]  the arguments after `create`
---@return string|nil path
---@return table|nil opts  nil when no page option was given
---@return string|nil error_msg
local function parse_create(words)
  local function exists(word)
    return vim.uv.fs_stat(expand_path(word)) ~= nil
  end

  local files, named = {}, {}
  for _, word in ipairs(words) do
    -- A folder in front of the "=" makes it a path, not the name of an option.
    local key, value = word:match("^([^=/\\~]+)=(.*)$")
    if key and vim.tbl_contains(page_options.KEYS, key) then
      named[#named + 1] = { word = word, key = key, value = value }
    elseif key and not exists(word) then
      return nil,
        nil,
        ("unknown option '%s' (known: %s)"):format(key, table.concat(page_options.KEYS, ", "))
    else
      files[#files + 1] = word
    end
  end

  local opts = {}
  for _, item in ipairs(named) do
    if #files == 0 and exists(item.word) then
      files[1] = item.word
    elseif opts[item.key] ~= nil then
      return nil, nil, ("option '%s' is given twice"):format(item.key)
    elseif item.value == "false" then
      opts[item.key] = false
    elseif item.key == "dpi" and item.value:match("^%d+$") then
      opts.dpi = tonumber(item.value)
    else
      opts[item.key] = item.value
    end
  end

  if next(opts) == nil then return files[1], nil end
  if #files > 1 then
    return nil,
      nil,
      ("unexpected argument '%s' (a blank inside a value is typed as \"\\ \", like page_size=A5\\ landscape)"):format(
        files[2]
      )
  end
  return files[1], opts
end

---@internal Values offered after `page_size=`; the blank is escaped, as it has to be typed.
---@return string[]
local function page_size_values()
  local values = vim.list_extend({}, page_options.SIZE_NAMES)
  for _, name in ipairs(page_options.SIZE_NAMES) do
    values[#values + 1] = name .. "\\ landscape"
  end
  values[#values + 1] = "false"
  return values
end

---@internal Shared by the "backends" and "producers" routes: both just show
---registry.diagnostics() (backends+producers together) in a titled scratch
---window, or notify with the plain text if lib.nvim's scratch helper is
---unavailable.
---@param title string
---@return nil
local function show_diagnostics(title)
  local registry = require("pdfport.core.registry")
  local ok_scratch, make_scratch = pcall(require, "lib.nvim.window.make_scratch")
  local lines = registry.diagnostics()
  if ok_scratch then
    make_scratch({
      lines = lines,
      filetype = "text",
      title = title,
      title_pos = "center",
      width = 0.6,
      height = 0.5,
      wo = { wrap = false },
      nice_quit = true,
    })
  else
    notify.info(table.concat(lines, "\n"))
  end
end

---@internal
---`:PdfPort merge`. The producers write over their output without a word, so a file that is there is replaced
---only after a question, or with `!`. With nobody to answer nothing is written.
---@param pdfport table
---@param inputs string[]
---@param output string
---@param force boolean|nil
---@return nil
local function merge_asking(pdfport, inputs, output, force)
  local stat = (vim.uv or vim.loop).fs_stat(output)
  if force or not stat or stat.type == "directory" then
    pdfport.merge({ inputs = inputs, output = output })
    return
  end
  -- The answer comes later, maybe after a `:cd`: the names have to stand for the same files then.
  local function pinned(path)
    return vim.fn.fnamemodify(path, ":p")
  end
  local target, sources = pinned(output), vim.tbl_map(pinned, inputs)
  if #vim.api.nvim_list_uis() == 0 then
    notify.warn(
      ("PdfPort merge: nothing merged, %s exists (:PdfPort! merge overwrites)"):format(target)
    )
    return
  end
  require("lib.nvim.ui.dialog").yesno(
    "Overwrite the existing file?\n" .. target,
    "overwrite",
    function(yes)
      if yes then pdfport.merge({ inputs = sources, output = target }) end
    end,
    { kind = "danger" }
  )
end

---Register `:PdfPort` and its subcommands.
---@param pdfport table  the pdfport public API module (for M.open())
---@return nil
function M.register(pdfport)
  local path_arg = { { name = "path", type = "PDF_PATH", optional = true } }

  -- `pages=1-3,5` as an alternative to the interactive prompt. The prompt is
  -- fine when a human is driving, but it makes `:PdfPort float` unusable from
  -- a script, a mapping, or another plugin -- there is no way to answer it
  -- non-interactively. Supplying the key skips the prompt entirely; omitting
  -- it keeps the old behaviour exactly.
  local pages_kv = {
    {
      key = "pages",
      type = "STRING",
      desc = "Pages to include, e.g. 1-3,5; skips the page prompt",
    },
  }

  ---Resolve the page range for a route that accepts `pages=`.
  ---
  --- An explicitly supplied `pages=` is used as-is; anything else prompts.
  --- A `pages=` that parses to nothing (`pages=`, `pages=abc`) is reported
  --- rather than silently falling through to the prompt: the caller asked for
  --- a specific range, and quietly opening the whole document instead is the
  --- kind of thing that goes unnoticed in a script.
  ---@param ctx table
  ---@param on_pages fun(pages: integer[]|nil)
  ---@return nil
  local function resolve_pages(ctx, on_pages)
    local raw = ctx.kv and ctx.kv.pages
    if raw == nil then
      page_range.prompt(on_pages)
      return
    end

    local pages = page_range.parse(raw)
    if not pages or #pages == 0 then
      notify.warn(("pages=%s did not parse to any page number"):format(tostring(raw)))
      return
    end
    on_pages(pages)
  end

  --- Shared "no path found" guard, mirroring the original per-command error text.
  ---@param ctx Lib.UserCmd.Composer.Ctx|{ args: { path: string|nil } }
  ---@param label string
  ---@return string|nil
  local function require_path(ctx, label)
    local path = resolve_path(ctx.args.path)
    if not path or path == "" then
      notify.error(label .. ": no file path (argument, cfile, or current buffer)")
      return nil
    end
    return path
  end

  composer.verb("PdfPort", {
    desc = "Open/preview a PDF (pluggable extraction backends)",
    routes = {
      -- Bare `:PdfPort [path]` — the interactive mode picker. `path = {}` is
      -- the verb's root route: it matches even with no literal subcommand.
      {
        path = {},
        args = path_arg,
        desc = "Open PDF (interactive mode picker)",
        run = function(ctx)
          local path = require_path(ctx, "PdfPort")
          if not path then return end

          -- Delegates to pdfport.util.picker (also `pdfport.pick_open()`) so
          -- there is exactly one choice list — and exactly one place that
          -- guarantees "system application" is always an option — instead of
          -- this command keeping its own hand-maintained copy that can drift
          -- from lua/pdfport/util/picker.lua's.
          pdfport.pick_open(path, { title = "pdfport – open as" })
        end,
      },

      {
        path = { "text" },
        args = path_arg,
        desc = "Extract PDF text to buffer",
        run = function(ctx)
          local path = require_path(ctx, "PdfPort text")
          if path then
            pdfport.open({ path = path, mode = "buffer", focus = true }, notify.error)
          end
        end,
      },

      {
        path = { "float" },
        args = path_arg,
        kv = pages_kv,
        desc = "Show PDF text in float window  :PdfPort float [path] [pages=1-3,5]",
        run = function(ctx)
          local path = require_path(ctx, "PdfPort float")
          if not path then return end
          resolve_pages(ctx, function(pages)
            pdfport.open({ path = path, mode = "float", focus = true, pages = pages }, notify.error)
          end)
        end,
      },

      {
        path = { "system" },
        args = path_arg,
        desc = "Open PDF with system application",
        run = function(ctx)
          local path = require_path(ctx, "PdfPort system")
          if path then pdfport.open({ path = path, mode = "system" }, notify.error) end
        end,
      },

      {
        path = { "terminal" },
        args = path_arg,
        kv = pages_kv,
        desc = "Render PDF as terminal image  :PdfPort terminal [path] [pages=1-3,5]",
        run = function(ctx)
          local path = require_path(ctx, "PdfPort terminal")
          if not path then return end
          resolve_pages(ctx, function(pages)
            pdfport.open({ path = path, mode = "terminal", pages = pages }, notify.error)
          end)
        end,
      },

      {
        path = { "health" },
        desc = "Run health check",
        run = function()
          vim.cmd("checkhealth pdfport")
        end,
      },

      {
        path = { "backends" },
        desc = "List all registered backends with live availability",
        run = function()
          show_diagnostics(" pdfport: backends ")
        end,
      },

      {
        path = { "create" },
        args = {
          {
            name = "path",
            type = "PDF_PATH",
            optional = true,
            desc = "File to convert: image, markdown, html, text or office document",
          },
        },
        kv = {
          {
            key = "page_size",
            type = "STRING",
            values = page_size_values(),
            desc = "Paper: A5, A5\\ landscape or 148mmx210mm; false: not the one of setup()",
          },
          {
            key = "margin",
            type = "STRING",
            values = { "10mm", "15mm", "20mm", "0.5in", "1in", "false" },
            desc = "Margin on all four sides, with a unit: 20mm; false: not the one of setup()",
          },
          {
            key = "dpi",
            type = "STRING",
            values = { "75", "150", "300", "600", "1200", "false" },
            desc = "Image resolution, 1 to 2400; false: not the one of setup()",
          },
          {
            key = "fit",
            type = "STRING",
            values = { "contain", "fill", "native", "false" },
            desc = "Image on the page: contain, fill or native; false: not the one of setup()",
          },
        },
        desc = "Create a PDF from a source file (path arg, cfile, or current buffer)",
        run = function(ctx)
          local explicit, opts, err = parse_create(vim.list_slice(ctx.raw.fargs, #ctx.path + 1))
          if err then
            notify.error("PdfPort create: " .. err)
            return
          end
          local path = require_path({ args = { path = explicit } }, "PdfPort create")
          if not path then return end
          pdfport.create({ inputs = { path }, opts = opts })
        end,
      },

      {
        path = { "producers" },
        desc = "List all registered creation producers with live availability",
        run = function()
          show_diagnostics(" pdfport: producers ")
        end,
      },

      {
        path = { "merge" },
        args = {
          {
            name = "output",
            type = "PDF_PATH",
            desc = "Merged PDF to write, followed by the PDFs to merge (two or more)",
          },
        },
        desc = "Merge PDFs  :PdfPort[!] merge <out.pdf> <a.pdf> <b.pdf> [...]",
        bang = true,
        run = function(ctx)
          local output = ctx.args.output
          local inputs = ctx.rest or {}
          if not output or output == "" then
            notify.error("PdfPort merge: no output path given")
            return
          end
          if #inputs < 2 then
            notify.error("PdfPort merge: need at least 2 input PDFs, got " .. #inputs)
            return
          end
          inputs = vim.tbl_map(expand_path, inputs)
          output = expand_path(output)
          -- A name with a blank typed as it is arrives in pieces: `my out.pdf` would write a file "my".
          for _, path in ipairs(vim.list_extend({ output }, inputs)) do
            if not path:lower():match("%.pdf$") then
              notify.error(
                ("PdfPort merge: nothing merged, '%s' is no .pdf (write the blanks of a name as `\\ `)"):format(
                  path
                )
              )
              return
            end
          end
          merge_asking(pdfport, inputs, output, ctx.bang)
        end,
      },
    },
  })
end

return M
