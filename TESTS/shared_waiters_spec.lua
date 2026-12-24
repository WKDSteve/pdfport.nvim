-- TESTS/shared_waiters_spec.lua -- callers that share one module probe each get their answer.
--
-- The interpreter is stubbed: `vim.system` only records the exit callback, no process is started.

return function(H)
  H.with_modules({ ["pdfport.platform"] = H.UNLOAD }, function()
    local platform = require("pdfport.platform")
    local dir = vim.fn.tempname() .. "-pdfport-shared-waiters"
    vim.fn.mkdir(dir, "p")
    platform._cache_dir = dir
    platform.python = function()
      return "python-stub"
    end

    local real_system, real_notify = vim.system, vim.notify
    local on_exit, probes, said = nil, 0, {}
    vim.system = function(_, _, cb)
      probes = probes + 1
      on_exit = cb
      return {}
    end
    vim.notify = function(msg, level)
      said[#said + 1] = { msg = tostring(msg), level = level }
    end

    local ok, err = pcall(function()
      local answers = {}
      local function record(result)
        answers[#answers + 1] = result
      end
      platform.probe_python_module("pdfport_shared_stub", function()
        error("first waiter is broken")
      end)
      platform.probe_python_module("pdfport_shared_stub", record)
      platform.probe_python_module("pdfport_shared_stub", record)
      H.eq(probes, 1, "the later callers share the running probe")

      on_exit({ code = 1, signal = 0, stdout = "", stderr = "" })
      vim.wait(1000, function()
        return #answers == 2 and #said > 0
      end, 5)
      H.eq(#answers, 2, "a waiter that raises does not take the answer from the others")
      H.eq(answers[2], false, "with the result of the probe")
      H.eq(#said, 1, "the failure is reported once")
      H.ok(said[1].msg:find("first waiter is broken", 1, true), "with its cause")
      H.eq(said[1].level, vim.log.levels.ERROR, "as an error")
    end)

    vim.system, vim.notify = real_system, real_notify
    vim.fn.delete(dir, "rf")
    H.ok(ok, tostring(err))
  end)
end
