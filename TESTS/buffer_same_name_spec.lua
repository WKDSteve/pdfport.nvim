-- TESTS/buffer_same_name_spec.lua -- two PDFs with the same file name in different folders
-- get a result buffer each; opening one again reuses its own.

return function(H)
  local renderer = require("pdfport.renderers.buffer")
  local api = vim.api

  local function render(path, text)
    renderer.render(
      { status = "ok", text = text, format = "plain", backend = "x" },
      { path = path, split = "current" }
    )
    return api.nvim_get_current_buf()
  end

  local a = render("/one/report.pdf", "first document")
  local b = render("/two/report.pdf", "second document")
  H.falsy(a == b, "two documents, two buffers")
  H.eq(api.nvim_buf_get_lines(a, 2, 3, false)[1], "first document", "the first one is untouched")
  H.eq(api.nvim_buf_get_lines(b, 2, 3, false)[1], "second document", "the second has its own text")

  H.eq(render("/one/report.pdf", "first again"), a, "reopening reuses the buffer")
  H.eq(render("/two/report.pdf", "second again"), b, "for the numbered one too")

  api.nvim_set_current_buf(api.nvim_create_buf(true, true))
  vim.cmd("bdelete! " .. b)
  H.eq(render("/two/report.pdf", "after bdelete"), b, "also after :bdelete")
end
