-- TESTS/weasyprint_base_url_spec.lua -- an HTML buffer is rendered from a temp copy, so relative
-- images and style sheets are resolved against the folder of the buffer's file.

return function(H)
  local rec = H.spawn_recorder()
  H.with_modules({
    ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
    ["pdfport.platform"] = H.fake_platform({ weasyprint = true }),
    ["pdfport.producers.weasyprint"] = H.UNLOAD,
  }, function()
    local weasyprint = require("pdfport.producers.weasyprint")

    weasyprint.create({
      inputs = { "/tmp/1.html" },
      output = "/d/out.pdf",
      resource_dir = "/d/my site",
    })
    local argv = H.last_argv(rec)
    local at = H.index_of(argv, "--base-url")
    H.ok(at, "the buffer's folder is named as the base")
    -- with the separator: without it the last part is taken for a file name
    H.eq(argv[at + 1], "/d/my site/")

    weasyprint.create({ inputs = { "/d/page.html" }, output = "/d/out.pdf" })
    H.falsy(H.index_of(H.last_argv(rec), "--base-url"), "a file input is its own base")
  end)
end
