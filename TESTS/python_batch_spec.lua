-- TESTS/python_batch_spec.lua -- the interpreter on Windows is a batch file (pyenv-win: `python.bat`, no `python.exe`).
--
-- The probe went through `vim.system`, which finds the batch file, the run through a bare libuv spawn, which looks for
-- `.com` and `.exe` only: the backend was offered and then failed with ENOENT. Both must start the same program. And
-- since cmd.exe reads the line of a batch file again, a word with a `&` must never get there. Windows is played by the
-- answers of lib.nvim.cross.platform and of the lookup; no process is started.

return function(H)
  local SPAWN = "lib.nvim.cross.uv.spawn_capture"
  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir .. "/a b", "p")

  ---@param windows boolean
  ---@param files string[]  what lies in the folder of the PATH, below `dir`
  ---@param found string  what the lookup of `python` answers, below `dir`
  ---@param fn fun(platform: table, rec: table, probes: string[][], load: fun(name: string): table)
  local function with(windows, files, found, fn)
    for _, name in ipairs(files) do
      vim.fn.writefile({ "" }, dir .. "/" .. name)
    end
    local rec, probes = H.spawn_recorder(), {}
    local mods = {
      ["lib.nvim.cross.platform.is_windows"] = function()
        return windows
      end,
      ["lib.nvim.cross.executable"] = {
        path = function()
          return dir .. "/" .. found
        end,
      },
      ["lib.nvim.core"] = {
        has_exec = function(exe)
          return exe == "python"
        end,
        first_available = function()
          return "python"
        end,
      },
      ["lib.nvim.cross.batch_argv"] = H.UNLOAD, -- it keeps the platform it was loaded with
      [SPAWN] = rec.fn,
      ["pdfport.platform"] = H.UNLOAD,
      ["pdfport.backends.pdfplumber"] = H.UNLOAD,
      ["pdfport.backends.docling"] = H.UNLOAD,
    }
    local real_system = vim.system
    H.with_modules(mods, function()
      local platform = require("pdfport.platform")
      platform._cache_dir = dir
      vim.system = function(argv)
        probes[#probes + 1] = argv
        return {
          wait = function()
            return { code = 0, signal = 0, stdout = "" }
          end,
        }
      end
      local ok, err = pcall(fn, platform, rec, probes, require)
      vim.system = real_system
      if not ok then error(err, 0) end
    end)
    for _, name in ipairs(files) do
      vim.fn.delete(dir .. "/" .. name)
    end
  end

  ---@param backend table
  ---@return table result
  local function run(backend)
    local got
    local answer = backend.extract("/docs/a & b.pdf", {
      __callback = function(result)
        got = result
      end,
    })
    return got or answer
  end

  -- ------------------------------------------------- probe and run mean the same program

  for label, case in pairs({
    ["a batch file"] = {
      files = { "python.bat" },
      found = "python.bat",
      program = dir .. "/python.bat",
    },
    ["a shell script beside it, which the lookup names"] = {
      files = { "python", "python.bat" },
      found = "python",
      program = dir .. "/python.bat",
    },
    ["an .exe"] = { files = { "python.exe" }, found = "python.exe", program = "python" },
    ["an .exe beside a batch file"] = {
      files = { "python", "python.exe", "python.bat" },
      found = "python",
      program = "python",
    },
  }) do
    with(true, case.files, case.found, function(platform, rec, probes, load)
      H.ok(platform.has_python_module("pdfplumber"), label .. ": the module is found")
      H.eq(probes[1][1], case.program, label .. ": the probe starts it")
      for _, id in ipairs({ "pdfplumber", "docling" }) do
        H.eq(run(load("pdfport.backends." .. id)).status, "ok", label .. ": " .. id .. " runs")
        local argv = H.last_argv(rec)
        H.eq(argv[1], case.program, label .. ": " .. id .. " starts the same program")
        H.eq(#argv, 2, label .. ": ... with its script only")
        H.falsy(argv[2]:find("&", 1, true), label .. ": ... the name of the PDF is not on the line")
      end
      H.eq(platform.python_refusal(), nil, label .. ": nothing to report")
    end)
  end

  -- ------------------------------------------------- cmd.exe never reads a word as a command

  with(true, { "python.bat" }, "python.bat", function(_, rec, _, load)
    local real_tempname = vim.fn.tempname
    local ok, err = pcall(function()
      for _, id in ipairs({ "pdfplumber", "docling" }) do
        local backend = load("pdfport.backends." .. id)
        for i, char in ipairs({ "&", "^", "%", "!" }) do
          local script = ("%s/t%s%s%d"):format(dir, char, id, i)
          vim.fn.tempname = function()
            return script
          end
          local result = run(backend)
          H.eq(result.status, "error", id .. ": a temp folder with " .. char .. " is refused")
          H.ok(
            result.error:find("python is a batch file and was not started", 1, true),
            id .. ": and says why: " .. result.error
          )
          H.eq(vim.uv.fs_stat(script .. ".py"), nil, id .. ": the script is gone")
        end
      end
    end)
    vim.fn.tempname = real_tempname
    H.ok(ok, tostring(err))
    H.eq(#rec.calls, 0, "nothing was started")
  end)

  -- ------------------------------------------------- an interpreter that cannot be started safely

  -- cmd.exe drops the quotes when the program and an argument (the code of the probe) both have a blank
  with(true, { "a b/python.bat" }, "a b/python.bat", function(platform, _, probes)
    H.falsy(platform.has_python_module("pdfplumber"), "a blank in its folder: not usable")
    local answered
    platform.probe_python_module("docling", function(ok)
      answered = ok
    end)
    H.eq(answered, false, "the background probe says so too")
    H.falsy(platform.python_module_ready("docling"), "and the backend is not offered")
    H.eq(#probes, 0, "nothing was started")
    H.ok(
      (platform.python_refusal() or ""):find("batch file", 1, true),
      "the reason is there for :checkhealth"
    )
  end)

  -- ------------------------------------------------- elsewhere the name is what is started

  with(false, { "python", "python.bat" }, "python", function(platform, rec, probes, load)
    H.ok(platform.has_python_module("pdfplumber"), "not Windows: the module is found")
    H.eq(probes[1][1], "python", "not Windows: the probe starts the name")
    run(load("pdfport.backends.pdfplumber"))
    H.eq(H.last_argv(rec)[1], "python", "not Windows: so does the run")
  end)

  vim.fn.delete(dir, "rf")
end
