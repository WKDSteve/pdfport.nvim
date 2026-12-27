-- TESTS/page_count_timeout_spec.lua -- pdfinfo gets a time limit: the ollama and tesseract
-- backends wait for its answer before they go on.

return function(H)
  local spawn_opts, got, answered
  local system = vim.system
  vim.system = function(_, opts, on_exit)
    spawn_opts = opts
    -- what vim.system reports after it killed the child at its limit
    on_exit({ code = 124, signal = 9, stdout = "Pages: 3", stderr = "" })
  end

  local ok, err = pcall(H.with_modules, {
    ["pdfport.platform"] = H.fake_platform({ pdfinfo = true }),
    ["pdfport.util.page_count"] = H.UNLOAD,
  }, function()
    require("pdfport.util.page_count").count("/d/a.pdf", function(pages)
      got, answered = pages, true
    end)
    vim.wait(1000, function()
      return answered
    end, 5)
  end)
  vim.system = system
  if not ok then error(err, 0) end

  H.ok(type(spawn_opts.timeout) == "number" and spawn_opts.timeout > 0, "pdfinfo has a limit")
  H.ok(answered, "the caller is answered")
  H.eq(got, nil, "a killed pdfinfo gives no page count")
end
