-- TESTS/batch_tools_spec.lua -- a tool on Windows is a batch file (pyenv-win: `img2pdf.bat`, `marker_single.bat`).
--
-- `platform.has` found it, a bare libuv spawn looks for `.com` and `.exe` only: the tool was offered and then failed
-- with ENOENT. It is started by its full path now. cmd.exe reads that line again, so a path with a `&` must never be
-- on it: such a file goes to the next one of the chain, and never to the batch file. Windows is played by the answers
-- of lib.nvim.cross.platform and of the lookup; no process is started.

return function(H)
  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir, "p")

  -- What starts each tool, and what it is asked to do. `tool`: the program whose name the batch file has.
  local BACKENDS = {
    pdftotext = "pdftotext",
    marker = "marker_single",
    tesseract = "pdftoppm",
  }
  local PRODUCERS = {
    img2pdf = { tool = "img2pdf", input = "a.png" },
    magick = { tool = "magick", input = "a.png" },
    weasyprint = { tool = "weasyprint", input = "a.html" },
    chromium = { tool = "chrome", input = "a.html" },
    pandoc = { tool = "pandoc", input = "a.md" },
    soffice = { tool = "soffice", input = "a.docx", own_output = true },
    qpdf = { tool = "qpdf", input = "a.pdf" },
    pdftk = { tool = "pdftk", input = "a.pdf" },
    ghostscript = { tool = "gs", input = "a.pdf" },
  }

  ---@param windows boolean
  ---@param ext string  of every tool the lookup finds
  ---@param fn fun(rec: table)
  ---@param extra table|nil
  local function with(windows, ext, fn, extra)
    local rec = H.spawn_recorder()
    local mods = {
      ["lib.nvim.cross.platform.is_windows"] = function()
        return windows
      end,
      ["lib.nvim.cross.executable"] = {
        path = function(name)
          return dir .. "/" .. name .. ext
        end,
      },
      ["lib.nvim.core"] = {
        has_exec = function()
          return true
        end,
        first_available = function(list)
          return list[1]
        end,
      },
      ["lib.nvim.deps"] = {
        require_tool = function(_, name)
          return name
        end,
      },
      ["lib.nvim.cross.batch_argv"] = H.UNLOAD, -- it keeps the platform it was loaded with
      ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
      ["pdfport.platform"] = H.UNLOAD,
      ["pdfport.health"] = H.UNLOAD,
      ["pdfport.util.page_count"] = H.UNLOAD,
    }
    for id in pairs(BACKENDS) do
      mods["pdfport.backends." .. id] = H.UNLOAD
    end
    for id in pairs(PRODUCERS) do
      mods["pdfport.producers." .. id] = H.UNLOAD
    end
    for k, v in pairs(extra or {}) do
      mods[k] = v
    end
    H.with_modules(mods, function()
      fn(rec)
    end)
  end

  ---Wait for the one answer of `start(callback)`.
  ---@param start fun(callback: fun(result: table))
  ---@return table
  local function answer(start)
    local got
    start(function(result)
      got = result
    end)
    vim.wait(2000, function()
      return got ~= nil
    end, 5)
    H.ok(got, "it answers")
    return got
  end

  ---@param id string
  ---@param path string
  ---@return table result
  local function extract(id, path)
    return answer(function(cb)
      require("pdfport.backends." .. id).extract(path, { __callback = cb })
    end)
  end

  ---@param id string
  ---@param input string
  ---@param output string
  ---@return table result
  local function create(id, input, output)
    return answer(function(cb)
      require("pdfport.producers." .. id).create({
        inputs = { input },
        output = output,
        __callback = cb,
      })
    end)
  end

  -- ------------------------------------------------- the program that is started

  for label, case in pairs({
    ["a batch file"] = { true, ".bat", dir .. "/%s.bat" },
    ["an .exe"] = { true, ".exe", "%s" },
    ["not Windows"] = { false, ".bat", "%s" },
  }) do
    with(case[1], case[2], function(rec)
      for id, tool in pairs(BACKENDS) do
        rec.calls = {}
        extract(id, "/docs/a.pdf")
        H.eq(rec.calls[1].argv[1], case[3]:format(tool), label .. ": " .. id)
      end
      for id, spec in pairs(PRODUCERS) do
        rec.calls = {}
        create(id, "/docs/" .. spec.input, "/docs/out.pdf")
        H.eq(rec.calls[1].argv[1], case[3]:format(spec.tool), label .. ": " .. id)
      end
    end)
  end

  -- ------------------------------------------------- cmd.exe never reads a path as a command

  with(true, ".cmd", function(rec)
    for id, tool in pairs(BACKENDS) do
      local result = extract(id, "/docs/a&b.pdf")
      H.eq(result.status, "error", id .. ": a PDF with a & is refused")
      H.ok(
        result.error:find(tool .. " is a batch file and was not started", 1, true),
        id .. ": and says why: " .. result.error
      )
    end
    for id, spec in pairs(PRODUCERS) do
      for what, paths in pairs({
        input = { "/docs/a%b" .. spec.input, "/docs/out.pdf" },
        output = { "/docs/" .. spec.input, "/docs/o&t.pdf" },
      }) do
        -- LibreOffice writes to a folder of its own, its line never has the output
        if not (what == "output" and spec.own_output) then
          local result = create(id, paths[1], paths[2])
          H.eq(result.status, "error", id .. ": the " .. what .. " is refused")
          H.ok(
            result.error:find("is a batch file and was not started", 1, true),
            id .. ": and says why: " .. result.error
          )
        end
      end
    end
    H.eq(#rec.calls, 0, "nothing was started")
  end)

  with(true, ".exe", function(rec)
    H.eq(extract("marker", "/docs/a&b.pdf").status, "error", "marker.exe wrote no file here")
    H.eq(rec.calls[1].argv[2], "/docs/a&b.pdf", "an .exe gets every path")
  end)

  -- `vim.system` found the batch file before and handed it the path unchecked
  with(true, ".cmd", function()
    local real_system, started = vim.system, {}
    vim.system = function(argv, _, cb)
      started[#started + 1] = argv
      cb({ code = 0, signal = 0, stdout = "Pages: 3\n" })
    end
    local count = require("pdfport.util.page_count").count
    local ok, err = pcall(function()
      local results = {}
      for i, path in ipairs({ "/docs/a.pdf", "/docs/a&b.pdf" }) do
        results[i] = "pending"
        count(path, function(n)
          results[i] = n or "unknown"
        end)
        vim.wait(2000, function()
          return results[i] ~= "pending"
        end, 5)
      end
      H.eq_list(results, { 3, "unknown" }, "pdfinfo: counts, and leaves the other file alone")
    end)
    vim.system = real_system
    H.ok(ok, tostring(err))
    H.eq(#started, 1, "pdfinfo was started once")
    H.eq(started[1][1], dir .. "/pdfinfo.cmd", "by its full path")
  end)

  -- ------------------------------------------------- the chain goes on

  with(true, ".bat", function(rec)
    local registry = {
      get_backend = function(id)
        if id == "free" then return H.fake_backend("free", true) end
        return require("pdfport.backends." .. id)
      end,
      backend_ids = function()
        return {}
      end,
      get_producer = function(id)
        if id == "free" then return H.fake_producer("free", true, { "image" }) end
        return require("pdfport.producers." .. id)
      end,
    }
    H.with_modules({
      ["pdfport.core.registry"] = registry,
      ["pdfport.core.resolver"] = H.UNLOAD,
      ["pdfport.core.composer"] = H.UNLOAD,
    }, function()
      local resolver, composer = require("pdfport.core.resolver"), require("pdfport.core.composer")
      resolver._set_config({ fallback_chain = { "marker", "free" } })
      H.eq(resolver.resolve("auto", "/docs/a.pdf").id, "marker", "a plain path: the first one")
      H.eq(resolver.resolve("auto", "/docs/a&b.pdf").id, "free", "a & in it: the next one")
      H.eq(resolver.resolve("auto").id, "marker", "without a path nothing is passed over")
      resolver._set_config({ fallback_chain = { "marker" } })
      local none, why = resolver.resolve("auto", "/docs/a&b.pdf")
      H.eq(none, nil, "none left")
      H.ok(why:find("marker_single is a batch file", 1, true), "and it says why: " .. why)

      composer._set_config({ create_chain = { image = { "img2pdf", "free" } } })
      H.eq(
        composer.resolve("image", nil, { "/o.pdf", "/a.png" }).id,
        "img2pdf",
        "create: a plain path"
      )
      H.eq(composer.resolve("image", nil, { "/o&.pdf", "/a.png" }).id, "free", "create: the next")
      composer._set_config({ create_chain = { office = { "soffice" }, html = { "chromium" } } })
      H.eq(
        (composer.resolve("office", nil, { "/o&.pdf", "/a.docx" }) or {}).id,
        "soffice",
        "create: the output is not on LibreOffice's line"
      )
      H.eq(
        (composer.resolve("office", nil, { "/o.pdf", "/a&.docx" })),
        nil,
        "create: but its input is"
      )
      H.eq(
        (composer.resolve("html", nil, { "/o.pdf", "/a.html" }) or {}).id,
        "chromium",
        "create: the browser takes a plain path"
      )
      H.eq(
        (composer.resolve("html", nil, { "/o.pdf", "/a b.html" })),
        nil,
        "create: a blank is %20 in the browser's URL"
      )
      composer._set_config({ create_chain = { image = { "img2pdf" } } })
      local result = answer(function(cb)
        composer.create({ inputs = { dir .. "/a.png" }, output = dir .. "/o&.pdf" }, cb)
      end)
      H.eq(result.status, "error", "create: none left is an error")
      H.ok(result.error:find("img2pdf is a batch file", 1, true), "with the reason")
    end)
    H.eq(#rec.calls, 0, "nothing was started on the way")
  end)

  -- ------------------------------------------------- :checkhealth

  ---@param ext string
  ---@return string[] lines  "<kind> <text>"
  local function health(ext)
    local lines, saved = {}, vim.health
    local function record(kind)
      return function(msg)
        lines[#lines + 1] = kind .. " " .. tostring(msg)
      end
    end
    vim.health = {
      ok = record("ok"),
      warn = record("warn"),
      error = record("error"),
      info = record("info"),
      start = function() end,
    }
    local real_system, real_fn_system = vim.system, vim.fn.system
    vim.system = function()
      return {
        wait = function()
          return { code = 1, signal = 0, stdout = "" }
        end,
      }
    end
    vim.fn.system = function()
      return ""
    end
    local ok, err = pcall(with, true, ext, function()
      require("pdfport.platform")._cache_dir = dir
      require("pdfport.health").check()
    end)
    vim.system, vim.fn.system, vim.health = real_system, real_fn_system, saved
    H.ok(ok, tostring(err))
    return lines
  end

  ---@param lines string[]
  ---@param text string
  ---@return boolean
  local function has(lines, text)
    return vim.iter(lines):any(function(l)
      return l:find(text, 1, true) ~= nil
    end)
  end

  local bat = health(".bat")
  H.falsy(has(bat, "or a blank"), "health: a blank is no problem in a plain folder")
  for _, tool in ipairs({ "marker_single", "weasyprint", "img2pdf", "gs", "soffice", "chrome" }) do
    H.ok(has(bat, "info " .. tool .. " is a batch file"), "health names " .. tool)
  end
  H.ok(has(bat, "ok img2pdf producer: ready"), "health: it is usable")
  H.falsy(has(health(".exe"), "is a batch file"), "health: nothing about an .exe")

  local plain = dir
  dir = plain .. "/my tools"
  H.ok(has(health(".bat"), '! " or a blank in its path'), "health: a blank on both sides is")

  -- a folder cmd.exe would take apart
  dir = plain .. "/a&b"
  local bad = health(".bat")
  dir = plain
  H.ok(
    has(bad, "warn img2pdf is a batch file and was not started"),
    "health: unusable is a warning"
  )
  H.falsy(has(bad, "ok img2pdf"), "health: and not ready")
  H.falsy(has(bad, "img2pdf producer: not on PATH"), "health: nor missing")

  vim.fn.delete(dir, "rf")
end
