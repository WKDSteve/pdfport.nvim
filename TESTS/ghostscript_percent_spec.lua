-- TESTS/ghostscript_percent_spec.lua -- Ghostscript reads `%` in -sOutputFile as a page number
-- template (`%d`), so a literal one has to be doubled.

return function(H)
  local rec = H.spawn_recorder()
  H.with_modules({
    ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
    ["pdfport.platform"] = H.fake_platform({ gs = true }),
    ["pdfport.producers.ghostscript"] = H.UNLOAD,
  }, function()
    require("pdfport.producers.ghostscript").create({
      inputs = { "/d/100% a.pdf", "/d/b.pdf" },
      output = "/d/50%done %d.pdf",
    })
    local argv = H.last_argv(rec)
    H.ok(H.index_of(argv, "-sOutputFile=/d/50%%done %%d.pdf"), "the output name is literal")
    H.ok(H.index_of(argv, "/d/100% a.pdf"), "an input is a plain argument and stays as it is")
  end)
end
