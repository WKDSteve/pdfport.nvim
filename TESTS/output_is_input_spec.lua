-- TESTS/output_is_input_spec.lua -- an output that is one of the inputs never reaches a
-- producer: Ghostscript would empty it before reading it.

return function(H)
  local registry = require("pdfport.core.registry")
  local composer = require("pdfport.core.composer")

  local a = H.tempfile("-a.pdf", { "%PDF-1.4 a" })
  local b = H.tempfile("-b.pdf", { "%PDF-1.4 b" })

  local ran = 0
  local producer = H.fake_producer("spec_merge", true, { "pdf" })
  local create = producer.create
  producer.create = function(req)
    ran = ran + 1
    return create(req)
  end
  registry.register_producer(producer)
  composer._set_config({ create_chain = { pdf = { "spec_merge" } } })

  local function merge(output, on_conflict)
    local got
    composer.create(
      { inputs = { a, b }, output = output, from = "pdf", on_conflict = on_conflict },
      function(result)
        got = result
      end
    )
    vim.wait(1000, function()
      return got ~= nil
    end, 5)
    return got
  end

  local got = merge(a)
  H.eq(got.status, "error", "merging into an input is refused")
  H.match(got.error, "also an input", "saying why")
  H.eq(ran, 0, "the producer never ran")

  H.eq(merge(a, "suffix").status, "ok", "a suffixed output is a new file")
  vim.fn.delete((a:gsub("%.pdf$", "-1.pdf")))
end
