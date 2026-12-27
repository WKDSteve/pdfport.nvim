-- TESTS/ollama_pdftotext_encoding_spec.lua -- the text route of the ollama backend asks pdftotext
-- for UTF-8. The default of xpdf's pdftotext (the one Git for Windows ships) is Latin-1.

return function(H)
  local argv, calls = nil, 0
  local system = vim.system
  vim.system = function(cmd, _, on_exit)
    argv = cmd
    on_exit({ code = 0, stdout = "text", stderr = "" })
  end

  local ok, err = pcall(H.with_modules, {
    ai = {
      ask = function(_, cb)
        cb(true, { text = "answer" })
      end,
    },
    ["pdfport.platform"] = H.fake_platform({ pdftotext = true }),
    ["pdfport.backends.ollama"] = H.UNLOAD,
  }, function()
    require("pdfport.backends.ollama").extract("/d/a.pdf", {
      model = "llama3",
      pages = { 2 },
      __callback = function()
        calls = calls + 1
      end,
    })
    vim.wait(1000, function()
      return calls > 0
    end, 5)
  end)
  vim.system = system
  if not ok then error(err, 0) end

  local enc = H.index_of(argv, "-enc")
  H.ok(enc, "an encoding is asked for")
  H.eq(argv[enc + 1], "UTF-8")
  H.eq(argv[#argv - 1], "/d/a.pdf")
  H.eq(argv[#argv], "-")
end
