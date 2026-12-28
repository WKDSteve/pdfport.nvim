-- TESTS/chromium_url_spec.lua -- the file:// URL handed to the browser is percent-encoded, and comes from the API this Neovim has.

return function(H)
  local input = H.tempfile("-a #1.html", { "<p>x</p>" })
  local rec = H.spawn_recorder()
  -- Neovim 0.13 has `vim.uri` and reports a call of `vim.uri_from_fname` as deprecated.
  -- It loads the module on the first access, so `rawget` would miss it.
  local from_fname, uri = vim.uri_from_fname, vim.uri
  local old_calls = 0
  vim.uri = uri or { from_fname = from_fname }
  vim.uri_from_fname = function(...)
    old_calls = old_calls + 1
    return from_fname(...)
  end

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
  vim.uri, vim.uri_from_fname = uri, from_fname

  local url = H.last_argv(rec)[#H.last_argv(rec)]
  H.match(url, "^file:///", "a file URL")
  H.falsy(url:find("#", 1, true), "no raw '#'")
  H.falsy(url:find(" ", 1, true), "no raw space")
  H.eq(old_calls, 0, "the deprecated function is not called")
  H.match(url, "%%20%%231%.html$", "both encoded")
end
