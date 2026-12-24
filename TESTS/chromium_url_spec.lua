-- TESTS/chromium_url_spec.lua -- the file:// URL handed to the browser is percent-encoded.

return function(H)
  local input = H.tempfile("-a #1.html", { "<p>x</p>" })
  local rec = H.spawn_recorder()

  H.with_modules({
    ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
    ["lib.nvim.deps"] = {
      require_tool = function()
        return "chromium"
      end,
    },
    ["pdfport.producers.chromium"] = H.UNLOAD,
  }, function()
    require("pdfport.producers.chromium").create({ inputs = { input }, output = "out.pdf" })
  end)

  local url = H.last_argv(rec)[#H.last_argv(rec)]
  H.match(url, "^file:///", "a file URL")
  H.falsy(url:find("#", 1, true), "no raw '#'")
  H.falsy(url:find(" ", 1, true), "no raw space")
  H.match(url, "%%20%%231%.html$", "both encoded")
end
