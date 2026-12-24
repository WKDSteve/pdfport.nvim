-- TESTS/terminal_config_spec.lua -- setup({ render_opts = { terminal_* } }) reaches the
-- terminal renderer, and a per-call value still wins.

return function(H)
  local registry = require("pdfport.core.registry")
  local dispatcher = require("pdfport.core.dispatcher")
  local pdf = H.tempfile("-terminal-config.pdf", { "%PDF-1.4 fake" })

  local seen
  registry.register_renderer("terminal", function(_, opts)
    seen = opts
  end)
  dispatcher._set_config({
    render_opts = {
      terminal_dpi = 96,
      terminal_tool = "chafa",
      terminal_size_ratio = { width = 0.5, height = 0.4 },
    },
  })

  local function run(opts)
    seen = nil
    dispatcher.dispatch(opts, function() end)
    vim.wait(2000, function()
      return seen ~= nil
    end, 5)
    return seen
  end

  local got = run({ path = pdf, mode = "terminal" })
  H.eq(got.terminal_dpi, 96, "the configured dpi")
  H.eq(got.terminal_tool, "chafa", "the configured tool")
  H.eq(got.terminal_size_ratio.width, 0.5, "the configured size")
  H.eq(got.path, pdf, "and the path of the call")

  H.eq(
    run({ path = pdf, mode = "terminal", terminal_dpi = 300 }).terminal_dpi,
    300,
    "per call wins"
  )
end
