-- TESTS/cache_per_call_spec.lua -- `cache = false` given to one call (a field of
-- PdfPort.ExtractOpts) keeps that call away from the extraction cache.

return function(H)
  local registry = require("pdfport.core.registry")
  local resolver = require("pdfport.core.resolver")
  local dispatcher = require("pdfport.core.dispatcher")
  local pdf = H.tempfile("-per-call.pdf", { "%PDF-1.4 fake" })

  local reads, writes = 0, 0
  H.with_modules({
    ["pdfport.util.cache"] = {
      get = function()
        reads = reads + 1
        return { status = "ok", text = "stale", format = "plain", backend = "per_call" }
      end,
      set = function()
        writes = writes + 1
      end,
    },
    ["lib.nvim.progress"] = H.UNLOAD,
  }, function()
    registry.register_backend(H.fake_backend("per_call", true))
    resolver._set_config({ fallback_chain = { "per_call" } })
    dispatcher._set_config({ extract_opts = { cache = true } })

    local got
    dispatcher.dispatch({ path = pdf, cache = false }, function(result)
      got = result
    end)
    vim.wait(2000, function()
      return got ~= nil
    end, 5)

    H.eq(got.text, "text from per_call", "the backend ran")
    H.eq(reads, 0, "the cache was not read")
    H.eq(writes, 0, "nor written")
  end)
end
