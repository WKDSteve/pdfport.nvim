-- TESTS/pandoc_resource_dir_spec.lua -- a buffer input resolves relative images next to
-- the buffer's file, not next to the temp copy pandoc reads.

return function(H)
  local source = H.tempfile("-note.md", { "![x](img.png)" })
  local buf = vim.fn.bufadd(source)
  vim.fn.bufload(buf)

  local rec = H.spawn_recorder()
  H.with_modules({
    ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
    ["pdfport.platform"] = H.fake_platform({ pandoc = true, typst = true }),
    ["pdfport.producers.pandoc"] = H.UNLOAD,
  }, function()
    local registry = require("pdfport.core.registry")
    local composer = require("pdfport.core.composer")
    registry.register_producer(require("pdfport.producers.pandoc"))
    composer._set_config({ create_chain = { markdown = { "pandoc" } } })

    local got
    composer.create(
      { bufnr = buf, from = "markdown", output = vim.fn.tempname() .. ".pdf" },
      function(result)
        got = result
      end
    )
    vim.wait(1000, function()
      return got ~= nil
    end, 5)
  end)

  local expected = "--resource-path=" .. vim.fn.fnamemodify(source, ":p:h")
  H.ok(H.index_of(H.last_argv(rec), expected), "the folder of the buffer's file")
end
