-- TESTS/config_no_effect_spec.lua — setup() keys of the option tables that never had an effect:
-- an old config loads without a warning, the keys stay out of the config, health can name them.

return function(H)
  local config = require("pdfport.config")

  local warned = {}
  local notify = vim.notify
  vim.notify = function(msg)
    warned[#warned + 1] = msg
  end

  local old = {
    extract_opts = { path = "a.pdf", max_pages = 3 },
    render_opts = { path = "a.pdf", backend_id = "marker", split = "tab" },
    create_opts = {
      inputs = { "a.md" },
      text = "x",
      bufnr = 1,
      output = "a.pdf",
      from = "markdown",
      producer_id = "pandoc",
      on_conflict = "error",
      opts = { dpi = 1 },
      page_size = "A5",
      margin = "10mm",
      dpi = 150,
      fit = "fill",
      toc = true,
    },
  }
  local passed = vim.deepcopy(old)
  local ran, err = pcall(function()
    config.setup(old)
    vim.wait(100)
  end)
  vim.notify = notify
  H.ok(ran, "setup() with the old keys does not fail: " .. tostring(err))
  H.eq(#warned, 0, "and does not notify: " .. table.concat(warned, " | "))
  H.ok(vim.deep_equal(old, passed), "the caller's table is left alone")

  local cfg = config.get()
  H.eq(cfg.extract_opts.path, nil, "extract_opts.path stays out")
  H.eq(cfg.extract_opts.max_pages, 3, "its sibling is applied")
  H.eq(cfg.render_opts.path, nil, "render_opts.path stays out")
  H.eq(cfg.render_opts.backend_id, nil, "render_opts.backend_id stays out")
  H.eq(cfg.render_opts.split, "tab", "its sibling is applied")
  H.eq(cfg.create_opts.toc, true, "create_opts.toc is applied")
  for key in pairs(old.create_opts) do
    if key ~= "toc" then H.eq(cfg.create_opts[key], nil, "create_opts." .. key .. " stays out") end
  end

  local issues = table.concat(config.issues(), "\n")
  H.eq(#config.issues(), 15, "one line per ignored key: " .. issues)
  H.ok(issues:find("'render_opts.backend_id' has no effect", 1, true), "named: " .. issues)

  config.setup({})
  H.eq(#config.issues(), 0, "the next setup() starts clean")
  for _, key in ipairs({ "page_size", "margin", "dpi", "fit" }) do
    H.eq(config.get().create_opts[key], nil, "create_opts." .. key .. " has no default")
  end
end
