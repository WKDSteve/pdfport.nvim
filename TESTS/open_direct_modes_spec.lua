-- TESTS/open_direct_modes_spec.lua -- M.open settles `on_done` for the two modes that
-- extract nothing ("system", "terminal") too.

return function(H)
  local registry = require("pdfport.core.registry")
  local dispatcher = require("pdfport.core.dispatcher")
  local pdf = H.tempfile("-direct-modes.pdf", { "%PDF-1.4 fake" })
  dispatcher._set_config({})

  local function open(mode)
    local calls, ok, errors = 0, nil, {}
    dispatcher.open({ path = pdf, mode = mode }, function(msg)
      errors[#errors + 1] = msg
    end, function(done_ok)
      calls, ok = calls + 1, done_ok
    end)
    vim.wait(1000, function()
      return calls > 0
    end, 5)
    return calls, ok, errors
  end

  for _, mode in ipairs({ "system", "terminal" }) do
    registry.register_renderer(mode, function() end)
    local calls, ok, errors = open(mode)
    H.eq(calls, 1, mode .. ": on_done is called once")
    H.eq(ok, true, mode .. ": as a success")
    H.eq(#errors, 0, mode .. ": without an error")

    registry.register_renderer(mode, function()
      error("boom")
    end)
    calls, ok, errors = open(mode)
    H.eq(calls, 1, mode .. ": a raising renderer still settles")
    H.eq(ok, false, mode .. ": as a failure")
    H.match(errors[1], "boom", mode .. ": and says why")
  end
end
