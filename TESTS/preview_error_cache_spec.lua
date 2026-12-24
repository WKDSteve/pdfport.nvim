-- TESTS/preview_error_cache_spec.lua -- a failed extraction (a timeout, say) is not
-- remembered by the previewers: the next preview of that file tries again.

return function(H)
  local api = vim.api
  local runs = 0
  local fake = {
    extract = function(opts)
      runs = runs + 1
      opts.__callback({ status = "error", error = "timed out", format = "plain", backend = "x" })
    end,
  }
  local telescope_previewers = {
    new_buffer_previewer = function(spec)
      return spec
    end,
  }

  H.with_modules({
    pdfport = fake,
    ["telescope.previewers"] = telescope_previewers,
    ["pdfport.integrations.fzf"] = H.UNLOAD,
    ["pdfport.integrations.telescope"] = H.UNLOAD,
  }, function()
    local buf = api.nvim_create_buf(false, true)

    local preview = require("pdfport.integrations.fzf").preview_fn()
    preview("a.pdf", buf, {})
    preview("a.pdf", buf, {})
    H.eq(runs, 2, "fzf: the error was not cached")

    runs = 0
    local previewer = require("pdfport.integrations.telescope").previewer()
    local self = { state = { bufnr = buf } }
    previewer.define_preview(self, { path = "a.pdf" })
    previewer.define_preview(self, { path = "a.pdf" })
    H.eq(runs, 2, "telescope: the error was not cached")
  end)
end
