-- TESTS/page_options_spec.lua -- page_size, margin, dpi and fit: the check of the values, setup() and a call.

return function(H)
  local page_options = require("pdfport.util.page_options")
  local config = require("pdfport.config")

  -- ---------------------------------------------------------------- values
  local function size(text)
    local s = page_options.page_size(text)
    return s and ("%sx%s"):format(page_options.number(s.width), page_options.number(s.height))
  end
  H.eq(size("A4"), "210x297", "a name")
  H.eq(size("letter Landscape"), "279.4x215.9", "in any case, turned")
  H.eq(size("148mm x 210mm"), "148x210", "a size in mm")
  H.eq(size("10cmx4in"), "100x101.6", "each side with its own unit")
  H.eq(size("72pt x 144pt"), "25.4x50.8", "points")

  local BAD = {
    page_size = {
      "A9",
      "",
      "148x210",
      "-S",
      "A4 --output /tmp/x",
      "A4; }",
      "148mm x -1mm",
      "148mm x 210mm x",
      "0mm x 0mm",
      "9999mm x 1mm",
      "1.2.3mm x 10mm",
      42,
      {},
      true,
    },
    margin = { "20", "-20mm", "20px", "20mm 10mm", "10mm}", "10mm,showframe", "1e3mm", 20, true },
    dpi = { 0, -1, 1.5, 2401, 1 / 0, 0 / 0, "300", true },
    fit = { "cover", "", "--fit", "Fill", 1, true },
  }

  -- ----------------------------------------------------------------- setup
  local warned = {}
  local real_notify = vim.notify
  vim.notify = function(msg)
    warned[#warned + 1] = msg
  end
  local ok, err = pcall(function()
    config.setup({})
    for _, key in ipairs(page_options.KEYS) do
      H.eq(config.get().create_opts[key], nil, "create_opts." .. key .. " has no default")
    end

    local good = { page_size = "A5", margin = "10mm", dpi = 150, fit = "fill" }
    config.setup({ create_opts = good })
    vim.wait(20)
    H.eq(#config.issues(), 0, "setup() takes them: " .. table.concat(config.issues(), " | "))
    H.eq(#warned, 0, "without a word")
    for key, value in pairs(good) do
      H.eq(config.get().create_opts[key], value, "create_opts." .. key .. " is applied")
    end

    for key, values in pairs(BAD) do
      for _, value in ipairs(values) do
        config.setup({ create_opts = { [key] = value } })
        local label = key .. " = " .. vim.inspect(value)
        H.eq(config.get().create_opts[key], nil, label .. " stays out of the config")
        H.match(table.concat(config.issues(), "\n"), "create_opts%." .. key, label .. " is named")
      end
    end
  end)
  vim.notify = real_notify
  config.setup({})
  if not ok then error(err, 0) end

  -- ---------------------------------------------------------------- a call
  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir, "p")
  local said = {}
  H.with_modules({
    ["pdfport.util.notify"] = {
      create = function()
        return {
          warn = function(msg)
            said[#said + 1] = msg
          end,
        }
      end,
    },
    ["pdfport.core.registry"] = H.UNLOAD,
    ["pdfport.core.composer"] = H.UNLOAD,
  }, function()
    local composer = require("pdfport.core.composer")
    local runs = {}
    local function producer(id, page_opts)
      require("pdfport.core.registry").register_producer({
        id = id,
        accepts = { "image" },
        page_options = page_opts,
        available = function()
          return true
        end,
        create = function(req)
          runs[#runs + 1] = req
          -- every run writes a longer file: the composer tells a write of this run from the file of the one before by
          -- size, inode and mtime, and two quick rewrites of one size can carry the same mtime
          vim.fn.writefile({ "pdf " .. string.rep("#", #runs) }, req.output)
          req.__callback({ status = "ok", path = req.output, producer = id })
        end,
      })
    end
    producer("able", { page_size = true, margin = true, dpi = true, fit = true })
    producer("silent", nil)

    local function create(id, opts, top)
      said = {}
      local result
      local call = { inputs = { "a.png" }, output = dir .. "/o.pdf", producer_id = id, opts = opts }
      composer.create(vim.tbl_extend("force", call, top or {}), function(res)
        result = res
      end)
      vim.wait(2000, function()
        return result ~= nil
      end, 5)
      return result
    end

    composer._set_config({ create_opts = {}, create_chain = {} })
    H.eq(create("able").status, "ok", "without options")
    H.eq(runs[#runs].page_layout, nil, "the producer gets no layout")

    H.eq(create("able", { page_size = "A5", margin = "1cm" }).status, "ok", "with options")
    H.eq(runs[#runs].page_layout.page_size.width, 148, "the producer gets numbers")
    H.eq(runs[#runs].page_layout.margin, 10, "in mm")
    H.eq(#said, 0, "and nothing is said")

    for key, values in pairs(BAD) do
      for _, value in ipairs(values) do
        local before = #runs
        local result = create("able", { [key] = value })
        local label = key .. " = " .. vim.inspect(value)
        H.eq(result.status, "error", label .. " is an error")
        H.match(result.error, "'" .. key .. "'", label .. " is named")
        H.eq(#runs, before, label .. " starts nothing")
      end
    end
    local before = #runs
    H.match(
      create("able", { page_size = "A5", margin = "80mm" }).error,
      "no room",
      "a margin as wide as the page"
    )
    H.match(
      create("able", nil, { page_size = "A5" }).error,
      "belongs in opts%.opts",
      "beside opts instead of in it"
    )
    H.eq(#runs, before, "neither starts anything")

    H.eq(
      create("silent", { dpi = 150 }).status,
      "ok",
      "a producer that declares nothing still runs"
    )
    H.match(table.concat(said), "dpi not applied by silent", "and the option is named")

    require("pdfport.core.registry").register_producer({
      id = "raises",
      accepts = { "image" },
      page_options = { dpi = true },
      page_args = function()
        error("boom")
      end,
      available = function()
        return true
      end,
      create = function() end,
    })
    local raised = create("raises", { dpi = 150 }, { on_conflict = "suffix" })
    H.eq(raised.status, "error", "a producer whose page_args raises is an error result")
    H.match(raised.error, "boom", "with its message")
    H.eq(vim.uv.fs_stat(dir .. "/o-1.pdf"), nil, "and the claimed name is free again")

    -- a margin and a page that do not go together: the message says which of them comes from setup()
    composer._set_config({ create_opts = { margin = "80mm" }, create_chain = {} })
    local clash = create("able", { page_size = "A6" }).error
    H.match(clash, 'margin = "80mm" from setup%(%)', "the margin of setup() is named as such")
    H.match(clash, '%(page_size = "A6"%)', "the size of the call without it")
    composer._set_config({ create_opts = { page_size = "A6" }, create_chain = {} })
    clash = create("able", { margin = "80mm" }).error
    H.match(clash, 'margin = "80mm" leaves', "the other way round")
    H.match(clash, 'page_size = "A6" from setup%(%)', "the size of setup() is named")

    -- from setup(): applied, switched off by false, named once when it cannot be applied
    composer._set_config({ create_opts = { page_size = "A5" }, create_chain = {} })
    create("able")
    H.eq(runs[#runs].page_layout.page_size.height, 210, "the value of setup() counts")
    create("able", { page_size = "A4" })
    H.eq(runs[#runs].page_layout.page_size.height, 297, "the value of the call wins")
    create("able", { page_size = false })
    H.eq(runs[#runs].page_layout, nil, "false switches it off")
    create("silent")
    H.eq(#said, 1, "a value from setup() is named")
    create("silent")
    H.eq(#said, 0, "once")
    create("silent", { page_size = "A5" })
    H.eq(#said, 1, "a value of the call every time")
  end)
  vim.fn.delete(dir, "rf")

  -- every builtin says something about each option, and `styling` is gone
  for _, id in ipairs({
    "img2pdf",
    "magick",
    "pandoc",
    "weasyprint",
    "chromium",
    "soffice",
    "qpdf",
    "pdftk",
    "ghostscript",
  }) do
    local producer = require("pdfport.producers." .. id)
    H.eq(producer.capabilities.styling, nil, id .. ": no `styling`, page_options says it")
    for _, key in ipairs(page_options.KEYS) do
      local answer = (producer.page_options or {})[key]
      H.ok(answer == true or (type(answer) == "string" and answer ~= ""), id .. " answers " .. key)
    end
  end
end
