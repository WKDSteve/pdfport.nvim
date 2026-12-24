-- TESTS/python_stdout_encoding_spec.lua -- pdfplumber and docling print the text they
-- extract, so their interpreter is told to write UTF-8 (Windows defaults to cp1252).

return function(H)
  for _, id in ipairs({ "pdfplumber", "docling" }) do
    local rec = H.spawn_recorder()
    H.with_modules({
      ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
      ["pdfport.platform"] = H.fake_platform({ ["pymod:" .. id] = true }, "python"),
      ["pdfport.backends." .. id] = H.UNLOAD,
    }, function()
      require("pdfport.backends." .. id).extract("a.pdf", {})
    end)

    local env = rec.calls[1].opts.env or {}
    H.ok(H.index_of(env, "PYTHONIOENCODING=utf-8"), id .. ": stdout is UTF-8")
    H.ok(#env > 1, id .. ": on top of the inherited environment")
  end
end
