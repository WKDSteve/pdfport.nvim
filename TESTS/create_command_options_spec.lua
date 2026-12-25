-- TESTS/create_command_options_spec.lua -- the page options of `:PdfPort create`.
--
-- The real command, composer.create() and img2pdf producer; only the spawn is a recorder, so "nothing is started" is
-- what the recorder saw. The files are real, in a temp directory that is the working directory meanwhile.

return function(H)
  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir, "p")
  for _, name in ipairs({ "x.png", "with space.png", "a=b.png", "dpi=300.png", "page_size=A5" }) do
    vim.fn.writefile({ "x" }, dir .. "/" .. name)
  end

  local rec = H.spawn_recorder()
  rec.on_call = function(argv)
    vim.fn.writefile({ "%PDF-1.4 fake" }, argv[3])
  end
  local said, calls = {}, {}
  local cwd = vim.uv.cwd()
  local function log(level)
    return function(msg)
      said[#said + 1] = level .. ": " .. msg
    end
  end

  local passed, err = pcall(H.with_modules, {
    ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
    ["lib.nvim.notify"] = {
      create = function()
        return {
          info = log("info"),
          warn = log("warn"),
          error = log("error"),
          debug = function() end,
        }
      end,
    },
    ["pdfport.platform"] = H.fake_platform({ img2pdf = true }),
    ["pdfport.util.spawn"] = H.UNLOAD,
    ["pdfport.util.notify"] = H.UNLOAD,
    ["pdfport.core.registry"] = H.UNLOAD,
    ["pdfport.core.composer"] = H.UNLOAD,
    ["pdfport.producers.img2pdf"] = H.UNLOAD,
    ["pdfport.bindings.usrcmds"] = H.UNLOAD,
  }, function()
    vim.cmd.cd({ dir, magic = { file = false, bar = false } })
    local composer = require("pdfport.core.composer")
    require("pdfport.core.registry").register_producer(require("pdfport.producers.img2pdf"))
    local config = { create_opts = {}, create_chain = { image = { "img2pdf" } } }
    composer._set_config(config)

    local settled
    require("pdfport.bindings.usrcmds").register({
      create = function(opts)
        calls[#calls + 1] = vim.deepcopy(opts)
        settled = false
        composer.create(opts, function(result)
          settled = true
          if result.status ~= "ok" then said[#said + 1] = "error: " .. result.error end
        end)
      end,
    })

    ---@param line string  as typed after `:PdfPort create`
    ---@return string[]|nil argv  nil when nothing was started
    ---@return string messages
    ---@return table|nil call  what the command handed to create()
    local function run(line)
      rec.calls, said, calls, settled = {}, {}, {}, true
      vim.cmd("PdfPort create" .. (line ~= "" and " " .. line or ""))
      H.ok(
        vim.wait(2000, function()
          return settled
        end, 5),
        line .. ": answered"
      )
      vim.wait(10) -- the composer reports on the next tick
      return rec.calls[1] and rec.calls[1].argv, table.concat(said, "\n"), calls[1]
    end

    ---The words between the output and the input.
    local function words(line, input)
      local argv, messages = run(line)
      H.ok(argv, line .. ": img2pdf is started: " .. messages)
      argv = argv or {}
      H.eq(vim.fs.basename(argv[#argv] or ""), input or "x.png", line .. ": the input")
      return table.concat(vim.list_slice(argv, 4, #argv - 1), " ")
    end

    -- ------------------------------------------------- as before the options
    H.eq(words("x.png"), "", "without options the line is unchanged")
    H.ok(vim.deep_equal(calls[1], { inputs = { "x.png" } }), "and so is the call")
    H.eq(words("with\\ space.png", "with space.png"), "", "a path with a blank")
    H.eq(words("x.png more"), "", "a further argument alone is left alone, as before")

    -- -------------------------------------------------------------- applied
    local A5 = "--pagesize 148mmx210mm --fit into"
    H.eq(words("x.png page_size=A5"), A5, "page_size")
    H.eq(words("page_size=A5 margin=10mm x.png"), A5 .. " --border 10mm", "options before the file")
    H.eq(words("x.png dpi=150"), "--imgsize 150dpix150dpi", "dpi")
    H.eq(calls[1].opts.dpi, 150, "dpi is a number")
    H.eq(words("x.png page_size=A5 fit=fill"), "--pagesize 148mmx210mm --fit fill", "fit")
    H.eq(
      words("x.png page_size=A5\\ landscape"),
      "--pagesize 210mmx148mm --fit into",
      "a blank in a name"
    )
    H.eq(words("x.png page_size=148mm\\ x\\ 210mm"), A5, "blanks in a size")
    H.eq(words("x.png page_size=148mmx210mm"), A5, "a size without blanks")

    -- ------------------------------------------------- reported, not started
    for line, message in pairs({
      ["x.png page_size=A9"] = "'page_size' must be",
      ["x.png page_size="] = "'page_size' must be",
      ["x.png margin=20"] = "'margin' must be",
      ["x.png dpi=abc"] = "'dpi' must be",
      ["x.png dpi=0"] = "'dpi' must be",
      ["x.png dpi=0x10"] = "'dpi' must be",
      ["x.png fit=cover"] = "'fit' must be",
      ["x.png pagesize=A5"] = "unknown option 'pagesize'",
      ["x.png --dpi=72"] = "unknown option '--dpi'",
      ["x.png Dpi=72"] = "unknown option 'Dpi'",
      ["pagesize=A5"] = "unknown option 'pagesize'",
      ["x.png dpi=150 dpi=300"] = "'dpi' is given twice",
      ["x.png dpi=false dpi=300"] = "'dpi' is given twice",
      ["x.png page_size=A5 landscape"] = "unexpected argument 'landscape'",
      ['x.png page_size="A5 landscape"'] = "unexpected argument",
    }) do
      local argv, messages = run(line)
      H.eq(argv, nil, line .. ": nothing is started")
      H.ok(messages:find(message, 1, true), line .. ": is reported, got: " .. messages)
    end

    -- ------------------------------------------------ files with a "=" inside
    H.eq(words("a=b.png", "a=b.png"), "", "an existing file is the input")
    H.eq(words("a=b.png dpi=150", "a=b.png"), "--imgsize 150dpix150dpi", "together with an option")
    H.eq(words("dpi=300.png", "dpi=300.png"), "", "also when it starts like an option")
    H.eq(
      words("dpi=300.png dpi=150", "dpi=300.png"),
      "--imgsize 150dpix150dpi",
      "with that option behind it"
    )
    H.eq(words("./dpi=300.png", "dpi=300.png"), "", "with a folder in front")
    H.eq(words("x.png page_size=A5"), A5, "beside another file it is the option")

    -- ------------------------------------------------------------- setup()
    config.create_opts = { page_size = "A5", margin = "80mm" }
    H.eq(words("x.png page_size=false margin=false"), "", "false leaves out the values of setup()")
    local argv, messages = run("x.png page_size=A6")
    H.eq(argv, nil, "a margin of setup() that is too wide starts nothing")
    H.match(messages, 'margin = "80mm" from setup%(%)', "and the message says where it comes from")

    -- ----------------------------------------------------------- completion
    local function complete(line)
      return vim.fn.getcompletion("PdfPort create " .. line, "cmdline")
    end
    H.eq_list(complete("x.png "), { "page_size=", "margin=", "dpi=", "fit=" }, "the names")
    H.eq_list(complete("x.png m"), { "margin=" }, "a started name")
    H.eq_list(
      complete("x.png fit="),
      { "fit=contain", "fit=fill", "fit=native", "fit=false" },
      "the fits"
    )
    H.ok(vim.tbl_contains(complete("x.png dpi="), "dpi=300"), "resolutions")
    H.eq_list(
      complete("x.png page_size=A5"),
      { "page_size=A5", "page_size=A5\\ landscape" },
      "paper sizes, the blank escaped"
    )
    H.eq_list(
      complete("x.png page_size=A5\\ l"),
      { "page_size=A5\\ landscape" },
      "also behind the escaped blank"
    )
    H.ok(vim.tbl_contains(complete("x"), "x.png"), "the file is still completed")
    for _, key in ipairs({ "page_size", "margin", "dpi", "fit" }) do
      for _, candidate in ipairs(complete("x.png " .. key .. "=")) do
        if not candidate:find("=false", 1, true) then
          config.create_opts = {}
          local line = "x.png " .. (key == "fit" and "page_size=A5 " or "") .. candidate
          H.ok(run(line), candidate .. ": what completion offers is accepted")
        end
      end
    end
  end)

  vim.cmd.cd({ cwd, magic = { file = false, bar = false } })
  vim.fn.delete(dir, "rf")
  if not passed then error(err, 0) end
end
