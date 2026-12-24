-- TESTS/health_targets_spec.lua -- :checkhealth looks where the backends look: the
-- configured ollama host, and whichever python interpreter was found for docling.

return function(H)
  local lines, asked = {}, nil
  local function collect(msg)
    lines[#lines + 1] = tostring(msg)
  end
  local health = vim.health
  vim.health = { ok = collect, warn = collect, error = collect, info = collect, start = collect }

  local system = vim.fn.system
  vim.fn.system = function(argv)
    asked = argv[#argv]
    return "{}\n200"
  end

  local platform = H.fake_platform({ ollama = true, ["pymod:docling"] = true }, "py")
  local ok, err = pcall(H.with_modules, {
    ["pdfport.platform"] = platform,
    ["pdfport.health"] = H.UNLOAD,
  }, function()
    require("pdfport.config").setup({ ollama_host = "http://gpu-box:11434" })
    require("pdfport.health").check()
    require("pdfport.config").setup()
  end)
  vim.fn.system = system
  vim.health = health
  if not ok then error(err, 0) end

  local report = table.concat(lines, "\n")
  H.eq(asked, "http://gpu-box:11434/api/tags", "the configured daemon is asked")
  H.match(report, "running on http://gpu%-box:11434", "and named")
  H.match(report, "docling: available", "docling is checked with `py` too")
end
