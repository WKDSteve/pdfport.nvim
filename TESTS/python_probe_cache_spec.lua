-- TESTS/python_probe_cache_spec.lua -- the Python module probe is remembered across restarts.
--
-- A positive probe result is written to a JSON file under stdpath("cache"); the key is the resolved
-- interpreter, its mtime and the mtime of the module's parent directory (site-packages), plus a 7 day
-- TTL. A negative result is never stored. The cache directory is redirected to a temp dir
-- (`platform._cache_dir`): this spec never writes the real stdpath("cache").

return function(H)
  local exe = vim.fn.exepath("python3")
  if exe == "" then exe = vim.fn.exepath("python") end
  if exe == "" then
    print("n/a  no python interpreter on PATH")
    return
  end

  local dir = vim.fn.tempname() .. "-pdfport-probe-cache"
  vim.fn.mkdir(dir, "p")
  local file = dir .. "/pdfport-pymod.json"

  ---@return table
  local function disk()
    local f = io.open(file, "rb")
    if not f then return {} end
    local raw = f:read("a")
    f:close()
    return vim.json.decode(raw) --[[@as table]]
  end

  ---@param data table
  local function disk_set(data)
    local f = assert(io.open(file, "wb"))
    f:write(vim.json.encode(data))
    f:close()
  end

  ---@param fn fun(platform: table)
  local function with_platform(fn)
    H.with_modules({ ["pdfport.platform"] = H.UNLOAD }, function()
      local platform = require("pdfport.platform")
      platform._cache_dir = dir
      fn(platform)
    end)
  end

  -- `json` is importable in every interpreter; its parent directory is the stdlib dir.
  with_platform(function(platform)
    H.ok(platform.has_python_module("json"), "the real probe finds a standard module")
    local entry = disk().json
    H.ok(entry, "a positive result is written to the cache file")
    H.ok(
      entry.site and entry.site_mtime and entry.exe_mtime,
      "with the interpreter and site mtimes"
    )

    H.falsy(platform.has_python_module("pdfport_no_such_module_zz"), "a missing module is absent")
    H.eq(disk().pdfport_no_such_module_zz, nil, "and a negative result is never stored")
  end)

  -- A new session (module state reset) answers from the file without spawning anything.
  with_platform(function(platform)
    local real_system = vim.system
    local spawned = 0
    vim.system = function(...)
      spawned = spawned + 1
      return real_system(...)
    end
    local ok, err = pcall(function()
      H.eq(platform.python_module_cached("json"), true, "a remembered hit is known after a restart")
      H.ok(platform.python_module_ready("json"), "and the backend sees it ready at once")
      H.ok(platform.has_python_module("json"), "also for the synchronous check")
      H.eq(spawned, 0, "without starting the interpreter")
      H.eq(platform.python_module_cached("pdfport_no_such_module_zz"), nil, "unknown stays unknown")
    end)
    vim.system = real_system
    H.ok(ok, tostring(err))
  end)

  --- Invalidate one field of the stored entry and check the next session drops it.
  ---@param field string
  ---@param value any
  ---@param msg string
  local function invalidated_by(field, value, msg)
    with_platform(function(platform)
      platform.has_python_module("json") -- (re)writes a valid entry if none is left
      local data = disk()
      data.json[field] = value
      disk_set(data)
    end)
    with_platform(function(platform)
      H.eq(platform.python_module_cached("json"), nil, msg)
      H.eq(disk().json, nil, msg .. " (entry removed)")
    end)
  end

  invalidated_by("exe_mtime", 1, "a changed interpreter mtime discards the entry")
  invalidated_by("exe", dir .. "/other-python", "a different interpreter discards the entry")
  invalidated_by(
    "site_mtime",
    1,
    "a changed site-packages mtime (pip install/uninstall) discards it"
  )
  invalidated_by("at", os.time() - 8 * 24 * 3600, "an entry older than the 7 day TTL is discarded")

  -- A remembered module that is gone: the backend's failure text drops it and says why.
  with_platform(function(platform)
    platform.has_python_module("json")
    H.ok(disk().json, "entry present before the failure")
    H.eq(
      platform.note_python_failure("json", "some other error"),
      nil,
      "an unrelated error is left alone"
    )
    H.ok(disk().json, "and keeps the entry")
    local msg = platform.note_python_failure("json", "ModuleNotFoundError: No module named 'json'")
    H.match(msg or "", "no longer installed", "a vanished module gets a readable message")
    H.eq(disk().json, nil, "and is dropped from the cache file")
    H.eq(platform.python_module_cached("json"), nil, "and from memory")
  end)

  -- An interpreter that starts but cannot be followed to a file, as the Store's Python on Windows (an app execution
  -- alias). A link to nowhere looks the same: no stat, no realpath, only the link itself.
  local alias = dir .. "/alias-python"
  local function point_to(target)
    vim.uv.fs_unlink(alias)
    return vim.uv.fs_symlink(dir .. "/" .. target, alias)
  end
  if point_to("python-3.13") then
    local executable = require("lib.nvim.cross.executable")
    local real_path = executable.path
    executable.path = function()
      return alias
    end
    local ok, err = pcall(function()
      with_platform(function(platform)
        platform.has_python_module("json")
        local entry = disk().json
        H.ok(entry, "a hit of an alias is remembered")
        H.match(entry and entry.exe or "", "python%-3%.13$", "under the target of the link")
      end)
      with_platform(function(platform)
        H.eq(platform.python_module_cached("json"), true, "and known after a restart")
      end)
      point_to("python-3.14")
      with_platform(function(platform)
        H.eq(platform.python_module_cached("json"), nil, "another version behind it discards it")
      end)
    end)
    executable.path = real_path
    H.ok(ok, tostring(err))
  else
    print("note: no right to make symlinks, the alias part is not checked")
  end

  vim.fn.delete(dir, "rf")
end
