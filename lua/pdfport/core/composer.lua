---@module 'pdfport.core.composer'
---@brief Central creation ("write") coordination for pdfport.nvim.
---@description
--- The mirror image of core/dispatcher.lua: dispatcher resolves a *backend*
--- for PDF → text, composer resolves a *producer* for something → PDF.
--- Flow: validate inputs → guess/accept input kind → resolve output path
--- (on_conflict) → resolve producer chain → create (async or sync).
---
--- `opts.inputs` (file paths) is the common case. `opts.text`/`opts.bufnr`
--- are materialized to a real file via util/tmpfile.lua first (producers
--- only ever see a path, same interface either way) and cleaned up again
--- once the result callback has fired.

local uv = vim.uv or vim.loop
local registry = require("pdfport.core.registry")
local notify = require("pdfport.util.notify").create("[pdfport]")
local page_options = require("pdfport.util.page_options")

local M = {}

---@type PdfPort.Config|nil
local _config = nil

---@internal What was said about values from `setup()`: once per session, not once per file.
---@type table<string, boolean>
local _told = {}

---Take over the settings of `setup()`. What was warned about before may be said again.
---@param config PdfPort.Config
---@return nil
function M._set_config(config)
  _config = config
  _told = {}
end

---@internal Extension → input kind guesser, consulted when `opts.from` is absent.
---@type table<string, PdfPort.InputKind>
local EXT_KIND = {
  png = "image",
  jpg = "image",
  jpeg = "image",
  gif = "image",
  bmp = "image",
  webp = "image",
  tiff = "image",
  tif = "image",
  md = "markdown",
  markdown = "markdown",
  html = "html",
  htm = "html",
  txt = "text",
  docx = "office",
  odt = "office",
  xlsx = "office",
  pptx = "office",
}

---@internal
---@param path string
---@return PdfPort.InputKind|nil
local function guess_kind(path)
  local ext = path:match("%.([%w]+)$")
  return ext and EXT_KIND[ext:lower()] or nil
end

---@internal
---@param msg string
---@param producer_id? PdfPort.ProducerId
---@return PdfPort.CreateResult
local function err_result(msg, producer_id)
  return {
    status = "error",
    path = nil,
    producer = producer_id or "none",
    pages = nil,
    error = msg,
  }
end

---@internal Applies `on_conflict` to a candidate output path.
---
---"suffix" claims its candidate with `O_CREAT|O_EXCL` rather than
---stat-then-return: the gap between finding a free name here and the
---producer (soffice, pandoc+LaTeX, headless Chromium) actually writing to it
---is seconds to minutes, not microseconds, so a plain `fs_stat` check leaves
---a real window for something else to create the same name and have the
---producer overwrite it. `EEXIST` on the claim means another writer won it;
---try the next suffix. A claimed candidate is left as an empty file, which
---every producer here overwrites unconditionally via its own output flag.
---@param path string
---@param on_conflict "overwrite"|"suffix"|"error"
---@return string|nil path
---@return string|nil error_msg
---@return boolean claimed  true if `path` is a freshly claimed empty placeholder
local function resolve_conflict(path, on_conflict)
  local exists = uv.fs_stat(path) ~= nil
  if not exists or on_conflict == "overwrite" then return path, nil, false end
  if on_conflict == "error" then
    return nil, string.format("pdfport: output already exists: %s", path), false
  end

  -- "suffix": insert -1, -2, ... before the extension until a free path is claimed.
  local stem, ext = path:match("^(.*)(%.[^./\\]+)$")
  stem = stem or path
  ext = ext or ""
  for i = 1, 9999 do
    local candidate = string.format("%s-%d%s", stem, i, ext)
    local fd, open_err = uv.fs_open(candidate, "wx", 420) -- O_CREAT|O_EXCL, mode 0644
    if fd then
      uv.fs_close(fd)
      return candidate, nil, true
    end
    if type(open_err) ~= "string" or not open_err:match("^EEXIST") then
      return nil,
        string.format("pdfport: could not claim output path %s: %s", candidate, tostring(open_err)),
        false
    end
  end
  return nil, "pdfport: could not find a free suffixed output path", false
end

---@internal
---@param inputs string[]
---@param explicit_output string|nil
---@return string
local function default_output(inputs, explicit_output)
  if explicit_output and explicit_output ~= "" then return explicit_output end
  local first = inputs[1]
  local stem = first:match("^(.*)%.[^./\\]+$") or first
  return stem .. ".pdf"
end

---@internal Whether `path` holds a file this run wrote. An exit code alone does not say so: Chrome
---exits 0 when it may not write the output. `before` is the stat from before the run; a file that
---is still exactly that one is the result of an earlier run (or somebody else's), not of this one.
---@param path string
---@param before uv.fs_stat.result|nil
---@return boolean
local function was_written(path, before)
  local now = uv.fs_stat(path)
  if not now or now.size == 0 then return false end
  return not before
    or now.size ~= before.size
    or now.ino ~= before.ino
    or now.mtime.sec ~= before.mtime.sec
    or now.mtime.nsec ~= before.mtime.nsec
end

---@internal Per-kind producer fallback chain, mirroring resolver.build_chain.
---@param kind PdfPort.InputKind
---@param requested PdfPort.ProducerId|nil
---@return PdfPort.ProducerId[]
local function build_chain(kind, requested)
  local cfg = _config or {}
  local kind_chain = (cfg.create_chain and cfg.create_chain[kind]) or {}

  local chain = {}
  if requested then chain[1] = requested end
  for i = 1, #kind_chain do
    if kind_chain[i] ~= requested then chain[#chain + 1] = kind_chain[i] end
  end
  return chain
end

---The ordered list of producer ids `resolve` tries for `kind` (for the debug trace).
---@param kind PdfPort.InputKind
---@param requested? PdfPort.ProducerId
---@return PdfPort.ProducerId[]
function M.chain(kind, requested)
  return build_chain(kind, requested)
end

---The first producer of the chain that takes this kind, is available and may be given these paths.
---@param kind PdfPort.InputKind
---@param requested? PdfPort.ProducerId
---@param paths? string[]  The output, then the inputs: a producer whose program must not get these is passed over
---@return PdfPort.Producer|nil producer
---@return string|nil error_msg
function M.resolve(kind, requested, paths)
  local chain, refused = build_chain(kind, requested), {}
  for i = 1, #chain do
    local producer = registry.get_producer(chain[i])
    if producer and vim.tbl_contains(producer.accepts, kind) then
      local ok, avail = pcall(producer.available)
      if ok and avail then
        local reason = paths and require("pdfport.platform").refusal(producer, paths)
        if not reason then return producer, nil end
        refused[#refused + 1] = "; " .. reason
      end
    end
  end
  return nil,
    string.format(
      "pdfport: no available producer for %q. Tried: [%s]",
      kind,
      table.concat(chain, ", ")
    ) .. table.concat(refused)
end

---Whether some available producer can make a PDF from this kind of input.
---@param kind PdfPort.InputKind
---@return boolean
function M.can_create(kind)
  return (M.resolve(kind)) ~= nil
end

---@internal
---What `producer` does with the layout of this call, and a warning for every option it cannot apply.
---@param producer PdfPort.Producer
---@param layout PdfPort.PageLayout
---@param inputs string[]
---@param per_call table  the options of the call itself
---@return PdfPort.PageArgs
local function plan_page(producer, layout, inputs, per_call)
  local able = producer.page_options or {}
  local usable, ignored = {}, {}
  for _, key in ipairs(page_options.KEYS) do
    if layout[key] ~= nil then
      if able[key] ~= true then
        ignored[key] = able[key] or "the producer does not declare it"
      elseif key == "fit" and not layout.page_size then
        ignored[key] = "it needs page_size"
      else
        usable[key] = layout[key]
      end
    end
  end

  local plan = { args = {}, ignored = {} }
  if producer.page_args and next(usable) ~= nil then plan = producer.page_args(usable, inputs) end

  local said = {}
  for _, key in ipairs(page_options.KEYS) do
    local reason = ignored[key] or plan.ignored[key]
    if reason then
      local line = ("%s not applied by %s: %s"):format(key, producer.id, reason)
      if per_call[key] ~= nil or not _told[line] then said[#said + 1] = line end
      if per_call[key] == nil then _told[line] = true end
    end
  end
  if #said > 0 then notify.warn(table.concat(said, "\n")) end
  return plan
end

---Mirror shape, opposite arrow (something → PDF).
---@see pdfport.core.dispatcher.dispatch
---@param opts PdfPort.CreateOpts|table  # inputs/output/from/producer_id/on_conflict + opts.*
---@param callback fun(result: PdfPort.CreateResult): nil
---@return nil
function M.create(opts, callback)
  assert(type(opts) == "table", "opts must be a table")
  assert(type(callback) == "function", "callback must be a function")

  local has_inputs = type(opts.inputs) == "table" and #opts.inputs > 0
  local has_text = type(opts.text) == "string" and opts.text ~= ""
  local has_bufnr = type(opts.bufnr) == "number"

  local given = (has_inputs and 1 or 0) + (has_text and 1 or 0) + (has_bufnr and 1 or 0)
  if given ~= 1 then
    vim.schedule(function()
      callback(err_result("pdfport.create: pass exactly one of opts.inputs, opts.text, opts.bufnr"))
    end)
    return
  end

  -- text/bufnr need opts.from — there is no extension to guess a kind from,
  -- and no meaningful default output path either.
  if (has_text or has_bufnr) and not opts.from then
    vim.schedule(function()
      callback(err_result("pdfport.create: opts.from is required with opts.text/opts.bufnr"))
    end)
    return
  end
  if (has_text or has_bufnr) and not (opts.output and opts.output ~= "") then
    vim.schedule(function()
      callback(err_result("pdfport.create: opts.output is required with opts.text/opts.bufnr"))
    end)
    return
  end

  local tmp_path = nil
  ---@type string[]
  local inputs
  if has_inputs then
    inputs = opts.inputs --[[@as string[] ]]
  elseif has_text then
    local tmpfile = require("pdfport.util.tmpfile")
    tmp_path = tmpfile.write_text(opts.text, opts.from)
    inputs = { tmp_path }
  else
    local tmpfile = require("pdfport.util.tmpfile")
    tmp_path = tmpfile.write_buffer(opts.bufnr, opts.from)
    inputs = { tmp_path }
  end

  -- Wrap the caller's callback so a materialized tmpfile is always removed
  -- again, on every exit path (validation error, resolve error, producer
  -- result) — not just the success path.
  if tmp_path then
    local inner_callback = callback
    callback = function(result)
      require("pdfport.util.tmpfile").cleanup(tmp_path)
      inner_callback(result)
    end
  end

  local kind = opts.from or guess_kind(inputs[1])
  if not kind then
    vim.schedule(function()
      callback(
        err_result(
          string.format(
            "pdfport.create: could not guess input kind for %q; pass opts.from",
            inputs[1]
          )
        )
      )
    end)
    return
  end

  local per_call = opts.opts or {}
  local layout, layout_err = page_options.parse(
    vim.tbl_extend("force", (_config and _config.create_opts) or {}, per_call),
    per_call
  )
  for _, key in ipairs(page_options.KEYS) do
    if opts[key] ~= nil then layout_err = ("option '%s' belongs in opts.opts"):format(key) end
  end
  if layout_err then
    vim.schedule(function()
      callback(err_result("pdfport.create: " .. layout_err))
    end)
    return
  end

  local wanted = require("pdfport.util.path").absolute(default_output(inputs, opts.output))
  local paths = vim.list_extend({ wanted }, inputs)
  local producer, resolve_err = M.resolve(kind, opts.producer_id, paths)
  if not producer then
    vim.schedule(function()
      callback(err_result(resolve_err or "pdfport: no producer resolved"))
    end)
    return
  end

  -- One debug line per create, written when the call settles. The wrapper is only installed with
  -- `debug` on, so a normal run pays nothing for it.
  if _config and _config.debug then
    local trace = require("pdfport.util.trace")
    local t0 = uv.hrtime()
    local inner_callback = callback
    callback = function(result)
      trace.emit(_config, function()
        return string.format(
          "create %s: kind %s, chain [%s] -> %s, %s, %.1f ms",
          trace.short(inputs[1]),
          kind,
          table.concat(M.chain(kind, opts.producer_id), ", "),
          producer.id,
          (result and result.status) or "?",
          trace.ms_since(t0)
        )
      end)
      inner_callback(result)
    end
  end

  local output, conflict_err, claimed = resolve_conflict(wanted, opts.on_conflict or "overwrite")
  if not output then
    vim.schedule(function()
      callback(err_result(conflict_err or "pdfport: output path conflict", producer.id))
    end)
    return
  end

  -- No producer can read a file while writing it: qpdf and pdftk refuse,
  -- Ghostscript empties the output (that is, the input) before reading it.
  local canonical = require("pdfport.util.path").canonical
  local target = canonical(output)
  for _, input in ipairs(inputs) do
    if canonical(input) == target then
      vim.schedule(function()
        callback(
          err_result(
            string.format("pdfport: output is also an input, refusing to overwrite: %s", output),
            producer.id
          )
        )
      end)
      return
    end
  end

  local planned, plan = true, nil
  if layout then
    planned, plan = pcall(plan_page, producer, layout, inputs, per_call)
  end
  if not planned then
    vim.schedule(function()
      if claimed then uv.fs_unlink(output) end
      callback(
        err_result(
          string.format("pdfport: page options of '%s' failed: %s", producer.id, tostring(plan)),
          producer.id
        )
      )
    end)
    return
  end
  if plan and plan.file then
    local inner_callback = callback
    callback = function(result)
      require("pdfport.util.tmpfile").cleanup(plan.file)
      inner_callback(result)
    end
  end

  -- The claimed placeholder is meant to be overwritten by the producer; if
  -- the producer never gets that far, remove the empty file rather than
  -- leaving it behind to clutter future "suffix" resolutions.
  if claimed then
    local inner_callback = callback
    callback = function(result)
      if not result or result.status ~= "ok" then
        local st = uv.fs_stat(output)
        if st and st.size == 0 then uv.fs_unlink(output) end
      end
      inner_callback(result)
    end
  end

  -- Installed last, so it sees the producer's answer first: for every producer, a success without
  -- a written file is an error.
  local before = uv.fs_stat(output)
  local settled_callback = callback
  callback = function(result)
    if result then
      local said = vim.trim(result.stderr or "")
      result.stderr = nil
      if result.status == "ok" and not was_written(output, before) then
        local message =
          string.format("pdfport: %s reported success but did not write %s", producer.id, output)
        if said ~= "" then message = message .. ": " .. said end
        result = err_result(message, producer.id)
      end
    end
    settled_callback(result)
  end

  local cfg_create = (_config and _config.create_opts) or {}

  -- A cast on the result rather than a `---@type` on the binding:
  -- `tbl_deep_extend` types its return as the union of what went in, so the
  -- annotation was being checked against `PdfPort.Config|PdfPort.CreateOpts|nil`
  -- instead of describing what comes out.
  local create_opts = vim.tbl_deep_extend("force", cfg_create, opts.opts or {}, {
    inputs = inputs,
    output = output,
    on_conflict = opts.on_conflict or "overwrite",
  })
  ---@cast create_opts PdfPort.InternalCreateOpts

  create_opts.__callback = callback
  create_opts.page_layout = layout
  create_opts.page_args = plan and plan.args or nil

  -- A buffer is compiled from a temp copy; relative links in it (images) are
  -- meant relative to the buffer's own file.
  if has_bufnr then
    local name = vim.api.nvim_buf_get_name(opts.bufnr)
    if name ~= "" then create_opts.resource_dir = vim.fn.fnamemodify(name, ":p:h") end
  end

  ---@type fun(req: PdfPort.InternalCreateOpts): PdfPort.CreateResult|nil
  local create_fn = producer.create

  vim.schedule(function()
    local ok, result = pcall(create_fn, create_opts)

    if not ok then
      callback(
        err_result(
          string.format("pdfport: producer '%s' threw: %s", producer.id, tostring(result)),
          producer.id
        )
      )
      return
    end

    if result ~= nil then callback(result) end
  end)
end

return M
