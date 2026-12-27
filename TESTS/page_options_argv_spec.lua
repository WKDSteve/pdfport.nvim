-- TESTS/page_options_argv_spec.lua -- page_size, margin, dpi and fit on the command line of every producer.
--
-- Through pdfport.core.composer with the real producer modules; only the spawn is a recorder. Each case names the
-- words between the program and the files, so "without options" is the line as it was before the options existed.

return function(H)
  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir, "p")
  local out = dir .. "/out.pdf"

  ---@param id string
  ---@param input string
  ---@param opts table|nil
  ---@param engine string|nil
  ---@return string[] argv, string warning, table result, string|nil page_file  content of the generated file
  local function run(id, input, opts, engine)
    local rec = H.spawn_recorder()
    local module = "pdfport.producers." .. id
    local tool = { ghostscript = "gs" }
    local present = { [tool[id] or id] = true, [engine or "xelatex"] = true }
    local warned, result, content, file = {}, nil, nil, nil
    rec.on_call = function(argv)
      for i, word in ipairs(argv) do
        if word == "--stylesheet" or word == "--defaults" then
          file = argv[i + 1]
          content = table.concat(vim.fn.readfile(file), "\n")
        end
      end
      vim.fn.writefile({ "%PDF-1.4 fake" }, out)
    end
    -- Every case writes the same bytes to the same name. On a fast machine size, inode and time of the new file can be
    -- those of the one before, and the composer then takes it for the old result.
    os.remove(out)
    H.with_modules({
      ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
      ["lib.nvim.deps"] = {
        require_tool = function(_, name)
          return name
        end,
      },
      ["pdfport.platform"] = H.fake_platform(present),
      ["pdfport.util.spawn"] = H.UNLOAD,
      ["pdfport.util.notify"] = {
        create = function()
          return {
            warn = function(msg)
              warned[#warned + 1] = msg
            end,
          }
        end,
      },
      ["pdfport.core.registry"] = H.UNLOAD,
      ["pdfport.core.composer"] = H.UNLOAD,
      [module] = H.UNLOAD,
    }, function()
      require("pdfport.core.registry").register_producer(require(module))
      require("pdfport.core.composer").create({
        inputs = { input },
        from = require(module).accepts[1],
        output = out,
        producer_id = id,
        opts = opts,
      }, function(res)
        result = res
      end)
      vim.wait(2000, function()
        return result ~= nil
      end, 5)
    end)
    H.ok(result, id .. " answered")
    if file then
      H.ok(
        vim.wait(2000, function()
          return vim.uv.fs_stat(file) == nil
        end, 5),
        id .. " leaves no page file behind"
      )
    end
    local argv = rec.calls[1] and rec.calls[1].argv or {}
    if id == "soffice" and result.status == "error" then result.status = "ok" end -- the recorder converts nothing
    return argv, table.concat(warned, "\n"), result, content
  end

  ---The words the options added, `before`/`after` being the line without them.
  local function added(id, input, opts, before, after, engine)
    local argv, warning, result, content = run(id, input, opts, engine)
    H.eq(result.status, "ok", id .. ": " .. tostring(result.error))
    H.eq_list(vim.list_slice(argv, 1, #before), before, id .. ": the line starts as before")
    H.eq_list(vim.list_slice(argv, #argv - #after + 1), after, id .. ": and ends as before")
    return vim.list_slice(argv, #before + 1, #argv - #after), warning, content
  end

  local LINES = {
    img2pdf = { "a.png", { "img2pdf", "--output", out }, { "a.png" } },
    magick = { "a.png", { "magick", "a.png" }, { out } },
    pandoc = {
      "a.md",
      { "pandoc", "a.md", "-o", out, "--pdf-engine=xelatex", "--resource-path=." },
      {},
    },
    weasyprint = { "a.html", { "weasyprint" }, { "a.html", out } },
    qpdf = { "a.pdf", { "qpdf", "--empty", "--pages", "a.pdf", "--", out }, {} },
    pdftk = { "a.pdf", { "pdftk", "a.pdf", "cat", "output", out }, {} },
    ghostscript = {
      "a.pdf",
      { "gs", "-dBATCH", "-dNOPAUSE", "-q", "-sDEVICE=pdfwrite", "-sOutputFile=" .. out },
      { "a.pdf" },
    },
  }

  ---@param id string
  ---@param opts table|nil
  ---@param want string[]
  ---@param ignored string[]|nil  options the warning has to name; the others must not be in it
  local function case(id, opts, want, ignored)
    local line = LINES[id]
    local words, warning = added(id, line[1], opts, line[2], line[3])
    local label = id .. " " .. vim.inspect(opts or {}):gsub("%s+", " ")
    H.eq_list(words, want, label)
    for _, key in ipairs({ "page_size", "margin", "dpi", "fit" }) do
      local named = warning:find(key .. " not applied by " .. id, 1, true) ~= nil
      H.eq(named, vim.tbl_contains(ignored or {}, key), label .. ": warning about " .. key)
    end
  end

  -- Without options every line is the one from before.
  local ids = vim.tbl_keys(LINES)
  table.sort(ids)
  for _, id in ipairs(ids) do
    case(id, nil, {})
    case(id, { page_size = false, margin = false, dpi = false, fit = false }, {})
  end

  local A5 = "148mmx210mm"
  case("img2pdf", { page_size = "A5" }, { "--pagesize", A5, "--fit", "into" })
  case("img2pdf", { page_size = "a5 landscape" }, { "--pagesize", "210mmx148mm", "--fit", "into" })
  case("img2pdf", { page_size = "4in x 15cm" }, { "--pagesize", "101.6mmx150mm", "--fit", "into" })
  case(
    "img2pdf",
    { page_size = "A5", margin = "1cm", fit = "contain" },
    { "--pagesize", A5, "--fit", "into", "--border", "10mm" }
  )
  case("img2pdf", { page_size = "A5", fit = "fill" }, { "--pagesize", A5, "--fit", "fill" })
  case(
    "img2pdf",
    { page_size = "A5", fit = "native" },
    { "--pagesize", A5, "--imgsize", "100%x100%" }
  )
  case(
    "img2pdf",
    { page_size = "A5", fit = "native", dpi = 150 },
    { "--pagesize", A5, "--imgsize", "150dpix150dpi" }
  )
  case(
    "img2pdf",
    { dpi = 150, margin = "10mm" },
    { "--imgsize", "150dpix150dpi", "--border", "10mm" }
  )
  case("img2pdf", { margin = "10mm" }, { "--border", "10mm" })
  case("img2pdf", { page_size = "A5", dpi = 150 }, { "--pagesize", A5, "--fit", "into" }, { "dpi" })
  case(
    "img2pdf",
    { page_size = "A5", margin = "10mm", fit = "fill" },
    { "--pagesize", A5, "--fit", "fill" },
    { "margin" }
  )
  case(
    "img2pdf",
    { page_size = "A5", margin = "10mm", fit = "native" },
    { "--pagesize", A5, "--imgsize", "100%x100%" },
    { "margin" }
  )
  case("img2pdf", { fit = "fill" }, {}, { "fit" })

  local function units(dpi)
    return "-units", "PixelsPerInch", "-density", dpi
  end
  local WHITE = { "-background", "white", "-gravity", "center" }
  local function magick(first, extents, dpi)
    local words = vim.list_extend(vim.deepcopy(first), WHITE)
    for _, extent in ipairs(extents) do
      vim.list_extend(words, { "-extent", extent })
    end
    return vim.list_extend(words, { units(dpi) })
  end
  case("magick", { dpi = 150 }, { units("150") })
  case("magick", { page_size = "A5" }, magick({ "-resize", "1748x2480" }, { "1748x2480" }, "300"))
  case(
    "magick",
    { page_size = "A5", margin = "10mm", dpi = 150 },
    magick({ "-resize", "756x1122" }, { "756x1122", "874x1240" }, "150")
  )
  case(
    "magick",
    { page_size = "A5", fit = "fill", dpi = 150 },
    magick({ "-resize", "874x1240^" }, { "874x1240" }, "150")
  )
  case("magick", { page_size = "A5", fit = "native", dpi = 150 }, magick({}, { "874x1240" }, "150"))
  case(
    "magick",
    { page_size = "A5", fit = "native" },
    magick({ "-resize", "1748x2480" }, { "1748x2480" }, "300"),
    { "fit" }
  )
  case(
    "magick",
    { margin = "1in", dpi = 150 },
    { "-bordercolor", "white", "-border", "150x150", units("150") }
  )
  case("magick", { margin = "1in" }, {}, { "margin" })

  case("pandoc", { page_size = "A5", margin = "10mm", dpi = 150 }, {
    "--variable",
    "geometry:paperwidth=148mm",
    "--variable",
    "geometry:paperheight=210mm",
    "--variable",
    "geometry:margin=10mm",
    "--dpi=150",
  })
  case("pandoc", { page_size = "A5", fit = "fill" }, {
    "--variable",
    "geometry:paperwidth=148mm",
    "--variable",
    "geometry:paperheight=210mm",
  }, { "fit" })

  -- typst: a paper name, and the margins as a dictionary in a defaults file
  local typst = vim.deepcopy(LINES.pandoc[2])
  typst[5] = "--pdf-engine=typst"
  local words, warning, content = added(
    "pandoc",
    "a.md",
    { page_size = "Letter", margin = "10mm" },
    typst,
    {},
    "typst"
  )
  H.eq_list(vim.list_slice(words, 1, 3), { "--variable", "papersize=us-letter", "--defaults" })
  H.eq(content, "variables:\n  margin:\n    x: 10mm\n    y: 10mm\n", "typst: the defaults file")
  H.eq(warning, "", "typst: nothing is left out")
  for _, size in ipairs({ "A5 landscape", "100mm x 100mm" }) do
    words, warning = added("pandoc", "a.md", { page_size = size }, typst, {}, "typst")
    H.eq(#words, 0, "typst: no word for " .. size)
    H.match(warning, "page_size not applied by pandoc", "typst: and it says so")
  end

  words, warning, content = added(
    "weasyprint",
    "a.html",
    { page_size = "A5", margin = "0.5in", dpi = 150 },
    { "weasyprint" },
    { "a.html", out }
  )
  H.eq(words[1], "--stylesheet", "weasyprint: size and margin go through a stylesheet")
  H.eq_list(vim.list_slice(words, 3), { "--dpi", "150" }, "weasyprint: the resolution has a switch")
  H.eq(
    vim.trim(content),
    "@page { size: 148mm 210mm !important; margin: 12.7mm !important; }",
    "weasyprint: the stylesheet"
  )
  H.eq(warning, "", "weasyprint: nothing is left out")
  case("weasyprint", { fit = "fill", page_size = false, dpi = 96 }, { "--dpi", "96" }, { "fit" })

  local ALL = { page_size = "A5", margin = "10mm", dpi = 150, fit = "contain" }
  local KEYS = { "page_size", "margin", "dpi", "fit" }
  case("qpdf", ALL, {}, KEYS)
  case("pdftk", ALL, {}, KEYS)
  local gs_size = {
    "-dDEVICEWIDTHPOINTS=419.528",
    "-dDEVICEHEIGHTPOINTS=595.276",
    "-dFIXEDMEDIA",
    "-dPDFFitPage",
    "-dModifiesPageSize=true",
  }
  case("ghostscript", { page_size = "A5", margin = "10mm" }, gs_size, { "margin" })
  case("ghostscript", { page_size = "A5", fit = "fill" }, gs_size, { "fit" })
  case("ghostscript", { dpi = 150 }, {
    "-dDownsampleColorImages=true",
    "-dColorImageResolution=150",
    "-dColorImageDownsampleThreshold=1.0",
    "-dDownsampleGrayImages=true",
    "-dGrayImageResolution=150",
    "-dGrayImageDownsampleThreshold=1.0",
    "-dDownsampleMonoImages=true",
    "-dMonoImageResolution=150",
    "-dMonoImageDownsampleThreshold=1.0",
  })

  -- chromium: nothing on the line, everything in the warning
  local plain = run("chromium", dir .. "/a.html")
  local line
  line, warning = run("chromium", dir .. "/a.html", ALL)
  H.eq_list(line, plain, "chromium: the line does not change")
  for _, key in ipairs(KEYS) do
    H.match(warning, key .. " not applied by chromium", "chromium: " .. key .. " is named")
  end

  -- soffice: the filter word after --convert-to
  local function filter(input, opts)
    local argv, said = run("soffice", input, opts)
    return argv[H.index_of(argv, "--convert-to") + 1], said
  end
  H.eq(filter("a.docx"), "pdf", "soffice: without options as before")
  local word = '{"ReduceImageResolution":{"type":"boolean","value":"true"},'
    .. '"MaxImageResolution":{"type":"long","value":"150"}}'
  for ext, name in pairs({ docx = "writer", odt = "writer", xlsx = "calc", pptx = "impress" }) do
    local got, said = filter("a." .. ext, { dpi = 150 })
    H.eq(got, ("pdf:%s_pdf_Export:%s"):format(name, word), "soffice: the filter of " .. ext)
    H.eq(said, "", "soffice: nothing is left out")
  end
  local got
  got, warning = filter("a.docx", { dpi = 200, page_size = "A5", margin = "10mm", fit = "fill" })
  H.eq(got, "pdf", "soffice: a resolution it does not know is not handed on")
  for _, key in ipairs(KEYS) do
    H.match(warning, key .. " not applied by soffice", "soffice: " .. key .. " is named")
  end

  vim.fn.delete(dir, "rf")
end
