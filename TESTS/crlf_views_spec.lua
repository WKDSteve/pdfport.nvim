-- TESTS/crlf_views_spec.lua -- CRLF text (pdftotext on Windows) shows without ^M in the
-- float, the fzf preview and the telescope hook.

return function(H)
  local api = vim.api
  local result = { status = "ok", text = "one\r\ntwo\r\n", format = "plain", backend = "x" }

  local function has_cr(buf)
    return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n"):find("\r") ~= nil
  end

  local seen
  H.with_modules({
    ["lib.nvim.window.make_scratch"] = function(opts)
      seen = opts.lines
    end,
    ["pdfport.renderers.float"] = H.UNLOAD,
  }, function()
    require("pdfport.renderers.float").render(result, { path = "a.pdf" })
  end)
  H.eq(seen[1], "one", "float: no carriage return")

  H.with_modules({
    pdfport = {
      extract = function(opts)
        opts.__callback(result)
      end,
    },
    ["pdfport.integrations.fzf"] = H.UNLOAD,
    ["pdfport.integrations.telescope"] = H.UNLOAD,
  }, function()
    local buf = api.nvim_create_buf(false, true)
    require("pdfport.integrations.fzf").preview_fn()("a.pdf", buf, {})
    H.falsy(has_cr(buf), "fzf preview: no carriage return")

    buf = api.nvim_create_buf(false, true)
    require("pdfport.integrations.telescope").filetype_hook("a.pdf", buf, {})
    H.falsy(has_cr(buf), "telescope hook: no carriage return")
  end)
end
