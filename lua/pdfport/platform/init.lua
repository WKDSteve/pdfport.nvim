---@module 'pdfport.platform'
---@brief OS detection and external tool availability for pdfport.nvim.
---@description
--- Cached runtime checks for OS type and binary availability.
--- All checks are memoized after first evaluation.

local M = {}

-- OS/WSL detection delegates to lib.nvim.cross.platform (uname + env-var +
-- /proc fallback chain — more robust than a single sysname match / a single
-- /proc/version read, and cached internally there too).
local lib_is_windows = require("lib.nvim.cross.platform.is_windows")
local lib_is_macos = require("lib.nvim.cross.platform.is_macos")
local lib_is_linux = require("lib.nvim.cross.platform.is_linux")
local lib_is_wsl = require("lib.nvim.cross.platform.is_wsl")
local notify = require("pdfport.util.notify").create("[pdfport.platform]")

---@type table<string, boolean>
local _exe_cache = {}

---The system Neovim runs on. WSL is "linux".
---@return "windows"|"macos"|"linux"|"unknown"
function M.os()
  if lib_is_windows() then return "windows" end
  if lib_is_macos() then return "macos" end
  if lib_is_linux() or lib_is_wsl() then return "linux" end
  return "unknown"
end

---Whether Neovim runs inside WSL.
---@return boolean
function M.is_wsl()
  return lib_is_wsl()
end

-- has/first_available delegate to lib.nvim.core, which memoizes per binary
-- name internally (this module's own version re-checked vim.fn.executable
-- every call for names not yet in _exe_cache). _exe_cache itself stays —
-- it's still used below for has_python_module's "pymod:<module>" checks,
-- a different kind of probe (spawns `python -c "import module"`).

---Whether this program is on the PATH; the answer is remembered.
---@param exe string
---@return boolean
function M.has(exe)
  return require("lib.nvim.core").has_exec(exe)
end

---The first of these programs that is on the PATH, or nil.
---@param executables string[]
---@return string|nil
function M.first_available(executables)
  return require("lib.nvim.core").first_available(executables)
end

---@type string|nil
local _python_cache = nil
---@type boolean
local _python_resolved = false

---The Python interpreter on the PATH, or nil; looked up once.
---@return string|nil
function M.python()
  if _python_resolved then return _python_cache end
  _python_resolved = true
  _python_cache = M.first_available({ "python3", "python", "py" })
  return _python_cache
end

--- What is started for the program `name` (a name on the PATH, or a path): `name` itself, except on Windows when it is
--- a batch file there (pyenv-win has `python.bat` on the PATH and a `.bat` for every pip tool, no `.exe`).
--- `vim.system` and `has` find that one (`exepath`), a bare libuv spawn looks for `.com` and `.exe` only: the check
--- said yes and the run ended with ENOENT. So a batch file is started by its full path. A script without extension
--- beside it (for Git Bash) is what `exepath` may name; Windows cannot start it.
---@param name string
---@return string program
---@return boolean is_batch
function M.program(name)
  if not lib_is_windows() then return name, false end
  local full = require("lib.nvim.cross.executable").path(name) or name
  local is_batch = require("lib.nvim.cross.batch_argv").is_batch
  if is_batch(full) then return full, true end
  if vim.fs.basename(full:gsub("\\", "/")):find(".", 1, true) then return name, false end
  for _, ext in ipairs({ ".com", ".exe", ".bat", ".cmd" }) do
    if vim.uv.fs_stat(full .. ext) then
      if is_batch(ext) then return full .. ext, true end
      return name, false
    end
  end
  return name, false
end

--- The command line to start for `argv`: `argv` itself, or with the full path when its program is a batch file. nil
--- and the reason when cmd.exe would read a word of such a line as more than a name (a `&` in a folder starts a
--- second command, and no quoting is safe): it must not be started then.
---@param argv string[]
---@return string[]|nil argv
---@return string|nil reason
function M.argv(argv)
  local program, is_batch = M.program(argv[1])
  if not is_batch then return argv end
  local line = vim.list_extend({ program }, argv, 2)
  local ok, why = require("lib.nvim.cross.batch_argv").check(line)
  if not ok then return nil, ("%s is a batch file and was not started: %s"):format(argv[1], why) end
  return line
end

--- Why the backend or producer `tool` cannot take the files `paths`, nil when it can (or does not say what it
--- starts). Asked while the chain is walked, so that a tool that would be refused is passed over like one that is not
--- installed.
---@param tool PdfPort.Backend|PdfPort.Producer
---@param paths string[]  the PDF; for a producer the output path, then the inputs
---@return string|nil reason
function M.refusal(tool, paths)
  if not lib_is_windows() then return nil end
  local programs = tool.programs
  if type(programs) == "function" then programs = programs() end
  local words = tool.path_words and tool.path_words(paths) or paths
  for _, name in ipairs(programs or {}) do
    local line, reason = M.argv(vim.list_extend({ name }, words))
    if not line then return reason end
  end
  return nil
end

--- The command line that starts the interpreter with `args`, the same program for the probe and for a run (see
--- `argv`).
---@param args string[]
---@return string[]|nil argv
---@return string|nil reason
function M.python_argv(args)
  local py = M.python()
  if not py then return nil, "no python interpreter found on PATH" end
  return M.argv(vim.list_extend({ py }, args))
end

-- Upper bound for one `python -c "import X"` probe. A timeout counts as "module
-- not available" (and is cached as such): a heavy import that needs longer than
-- this is not something the backend chain should wait for.
local PROBE_TIMEOUT_MS = 5000

---@type integer  # bumped by reset_cache() so a probe finishing afterwards cannot refill the cache
local _probe_generation = 0
---@type table<string, fun(ok: boolean)[]>
local _probe_waiting = {}

-- Persistent memory of positive probe results (survives restarts). Only a module
-- that WAS importable is stored, so a freshly installed module is found at once.
-- An entry is valid while the interpreter (resolved path + mtime), the mtime of the
-- module's parent directory (site-packages: changes on pip install/uninstall) and
-- a TTL all still match.
local DISK_TTL_S = 7 * 24 * 3600

---@type string|nil  # overrides stdpath("cache") (specs redirect it; never write the real one)
M._cache_dir = nil

---@return string
local function disk_file()
  return (M._cache_dir or vim.fn.stdpath("cache")) .. "/pdfport-pymod.json"
end

---@return table<string, table>
local function disk_read()
  local f = io.open(disk_file(), "rb")
  if not f then return {} end
  local raw = f:read("a")
  f:close()
  local ok, data = pcall(vim.json.decode, raw)
  return (ok and type(data) == "table") and data or {}
end

---@param data table<string, table>
local function disk_write(data)
  local file = disk_file()
  pcall(vim.fn.mkdir, vim.fn.fnamemodify(file, ":h"), "p")
  local f = io.open(file, "wb")
  if not f then return end
  f:write(vim.json.encode(data))
  f:close()
end

---@param p string
---@return integer|nil
local function mtime_of(p)
  local st = vim.uv.fs_stat(p)
  return st and st.mtime.sec or nil
end

--- The resolved interpreter and its mtime. The Python of the Microsoft Store is an app execution alias: it can be
--- started, but neither `exepath()` nor `fs_stat()` read it, only the link itself is readable. Its target names the
--- version, so an update changes it.
---@return string|nil exe, integer|nil mtime
local function interpreter_identity()
  local py = M.python()
  local full = py and require("lib.nvim.cross.executable").path(py)
  if not full then return nil end
  local real = vim.uv.fs_realpath(full)
  local mt = real and mtime_of(real)
  if real and mt then return real, mt end
  local link = vim.uv.fs_lstat(full)
  if not link then return nil end
  return vim.uv.fs_readlink(full) or full, link.mtime.sec
end

---@param module string
---@param site string|nil  # parent directory of the module (from the probe)
local function disk_remember(module, site)
  local exe, mt = interpreter_identity()
  local site_mt = site and mtime_of(site)
  if not exe or not site_mt then return end
  local data = disk_read()
  data[module] = { exe = exe, exe_mtime = mt, site = site, site_mtime = site_mt, at = os.time() }
  disk_write(data)
end

---@param module string
---@return boolean
local function disk_known(module)
  local entry = disk_read()[module]
  if type(entry) ~= "table" then return false end
  local exe, mt = interpreter_identity()
  local valid = exe ~= nil
    and entry.exe == exe
    and entry.exe_mtime == mt
    and type(entry.site) == "string"
    and mtime_of(entry.site) == entry.site_mtime
    and type(entry.at) == "number"
    and os.time() - entry.at < DISK_TTL_S
  if not valid then
    M.forget_python_module(module)
    return false
  end
  return true
end

--- Drop a module from the in-memory and the persistent cache (e.g. a remembered
--- module turned out to be gone).
---@param module string
function M.forget_python_module(module)
  _exe_cache["pymod:" .. module] = nil
  local data = disk_read()
  if data[module] ~= nil then
    data[module] = nil
    disk_write(data)
  end
end

--- Call with a backend's failed-run stderr: when it says the module is missing,
--- the remembered hit is dropped and a clear message is returned.
---@param module string
---@param stderr string|nil
---@return string|nil
function M.note_python_failure(module, stderr)
  if type(stderr) ~= "string" then return nil end
  if
    not (stderr:find("ModuleNotFoundError", 1, true) or stderr:find("No module named", 1, true))
  then
    return nil
  end
  M.forget_python_module(module)
  return ("Python module `%s` is no longer installed; the remembered result was dropped (reinstall it, e.g. `pip install %s`)"):format(
    module,
    module
  )
end

--- Probe script: argv[1] is the module. Prints the module's parent directory.
local PROBE_CODE = "import importlib.util,os,sys;m=sys.argv[1];s=importlib.util.find_spec(m);"
  .. "__import__(m);d=os.path.dirname(getattr(s,'origin',None) or '');"
  .. "print(os.path.dirname(d) if s.submodule_search_locations else d)"

---@param module string
---@return string[]|nil argv
---@return string|nil reason  why the interpreter cannot be started safely
local function probe_argv(module)
  return M.python_argv({ "-c", PROBE_CODE, module })
end

--- Why the interpreter on the PATH cannot be used, for :checkhealth; nil when it can (or there is none).
---@return string|nil
function M.python_refusal()
  if not M.python() then return nil end
  local argv, reason = probe_argv("x")
  return not argv and reason or nil
end

---@param res {code: integer, signal: integer|nil, stdout: string|nil}|nil
---@return boolean  # true once the interpreter exited 0 by itself (libuv: a signal is code 0 plus the signal)
local function probe_ok(res)
  return res ~= nil and res.code == 0 and (res.signal or 0) == 0
end

--- Record a finished probe: positive results go to disk, nothing else does.
---@param module string
---@param res {code: integer, signal: integer|nil, stdout: string|nil}|nil
local function probe_record(module, res)
  if res == nil or not probe_ok(res) then return end
  local site = type(res.stdout) == "string" and vim.trim(res.stdout) or ""
  pcall(disk_remember, module, site ~= "" and site or nil)
end

--- Synchronous probe, bounded by PROBE_TIMEOUT_MS. For explicit, user-requested
--- checks (`:checkhealth`) where blocking is acceptable; the backends' hot path
--- uses `python_module_cached()` / `probe_python_module()` instead.
---@param module string
---@return boolean
function M.has_python_module(module)
  local cache_key = "pymod:" .. module
  if _exe_cache[cache_key] ~= nil then return _exe_cache[cache_key] end
  if not M.python() then
    _exe_cache[cache_key] = false
    return false
  end
  if disk_known(module) then
    _exe_cache[cache_key] = true
    return true
  end
  local argv = probe_argv(module)
  if not argv then
    _exe_cache[cache_key] = false
    return false
  end
  local ok, res = pcall(function()
    return vim
      .system(require("pdfport.util.start_argv")(argv), { timeout = PROBE_TIMEOUT_MS })
      :wait()
  end)
  local result = ok and probe_ok(res)
  if ok then probe_record(module, res) end
  _exe_cache[cache_key] = result
  return result
end

--- What is already known about a module: true/false once probed, nil while
--- nothing has been probed yet. Never spawns anything.
---@param module string
---@return boolean|nil
function M.python_module_cached(module)
  local known = _exe_cache["pymod:" .. module]
  if known == nil and M.python() and disk_known(module) then
    _exe_cache["pymod:" .. module] = true
    return true
  end
  return known
end

--- Probe a module without blocking the editor. The result is cached (a timeout
--- or spawn failure counts as "absent"); concurrent calls for the same module
--- share one interpreter process. `on_done` runs on the main loop.
---@param module string
---@param on_done? fun(ok: boolean)
function M.probe_python_module(module, on_done)
  local cache_key = "pymod:" .. module
  local known = _exe_cache[cache_key]
  if known ~= nil then
    if on_done then on_done(known) end
    return
  end
  if not M.python() then
    _exe_cache[cache_key] = false
    if on_done then on_done(false) end
    return
  end
  local argv = probe_argv(module)
  if not argv then
    _exe_cache[cache_key] = false
    if on_done then on_done(false) end
    return
  end
  if _probe_waiting[module] then
    if on_done then table.insert(_probe_waiting[module], on_done) end
    return
  end
  local waiting = {}
  if on_done then waiting[1] = on_done end
  _probe_waiting[module] = waiting
  local generation = _probe_generation

  local function finish(result)
    if generation ~= _probe_generation then return end
    _exe_cache[cache_key] = result
    _probe_waiting[module] = nil
    -- One caller that raises must not take the answer from those behind it.
    for _, cb in ipairs(waiting) do
      local ok, err = pcall(cb, result)
      if not ok then
        notify.error(("probe callback for %s failed: %s"):format(module, tostring(err)))
      end
    end
  end

  local started = pcall(
    vim.system,
    require("pdfport.util.start_argv")(argv),
    { timeout = PROBE_TIMEOUT_MS },
    function(res)
      vim.schedule(function()
        if generation == _probe_generation then probe_record(module, res) end
        finish(probe_ok(res))
      end)
    end
  )
  if not started then finish(false) end
end

--- `available()` for a backend that needs a Python module: the cached answer, or
--- (while unknown) false plus a background probe, so the first resolution of the
--- fallback chain skips the backend instead of blocking on the interpreter start.
---@param module string
---@return boolean
function M.python_module_ready(module)
  if not M.python() then return false end
  local known = M.python_module_cached(module)
  if known == nil then
    M.probe_python_module(module)
    return false
  end
  return known
end

--- What opens a path/URL with the OS default handler, for display.
--- Informational only — the `system` renderer dispatches through
--- lib.nvim.cross.open_default, not this string; :checkhealth shows it. On
--- Windows and WSL lib.nvim decides which program does it, so none is named;
--- `open` on macOS, xdg-open elsewhere.
---@return string|nil
function M.open_cmd()
  local os = M.os()
  if os == "macos" then
    return "open"
  elseif os == "windows" or M.is_wsl() then
    return "chosen by lib.nvim (cross.open_default)"
  else
    return M.first_available({ "xdg-open", "wsl-open" })
  end
end

--- Which terminal image tool to use for the page preview.
---
--- ueberzug/ueberzugpp is deliberately not a candidate: it is not a
--- "render into this pty" tool like the three below. It is a daemon that
--- draws a separate X11/Wayland child window over the terminal, positioned
--- by absolute cell coordinates and fed JSON over a FIFO — it cannot be
--- driven from a `:terminal` split at all, and the old `"ueberzug"` return
--- here was silently remapped to chafa anyway. In-Neovim overlay rendering
--- is `lib.nvim.image_preview`'s job (Kitty/OSC-1337 graphics protocols),
--- not this renderer's.
---@return "chafa"|"kitty"|"imgcat"|nil
function M.best_terminal_renderer()
  local term = vim.env.TERM or ""
  local term_prog = vim.env.TERM_PROGRAM or ""
  if term == "xterm-kitty" or term_prog == "kitty" then
    if M.has("kitten") or M.has("kitty") then return "kitty" end
  end
  if M.has("imgcat") then return "imgcat" end
  if M.has("chafa") then return "chafa" end
  return nil
end

---Forget what was found out about programs and Python modules in this session.
function M.reset_cache()
  _exe_cache = {}
  _probe_generation = _probe_generation + 1
  _probe_waiting = {}
  _python_cache = nil
  _python_resolved = false
end

return M
