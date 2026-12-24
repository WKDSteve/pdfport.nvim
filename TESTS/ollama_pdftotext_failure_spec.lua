-- TESTS/ollama_pdftotext_failure_spec.lua -- the text route of the ollama backend reports a
-- pdftotext that fails or cannot start, instead of asking the model about nothing.

return function(H)
  local function run(fake_system)
    local asked, got, calls = 0, nil, 0
    local system = vim.system
    vim.system = fake_system
    local ok, err = pcall(H.with_modules, {
      ai = {
        ask = function(_, cb)
          asked = asked + 1
          cb(true, { text = "invented" })
        end,
      },
      ["pdfport.backends.ollama"] = H.UNLOAD,
    }, function()
      require("pdfport.backends.ollama").extract("a.pdf", {
        model = "llama3",
        pages = { 1 },
        __callback = function(result)
          calls, got = calls + 1, result
        end,
      })
      vim.wait(1000, function()
        return calls > 0
      end, 5)
    end)
    vim.system = system
    if not ok then error(err, 0) end
    return got, asked
  end

  local got, asked = run(function(_, _, on_exit)
    on_exit({ code = 1, stdout = "", stderr = "Syntax Error: broken" })
  end)
  H.eq(got.status, "error", "a failing pdftotext is an error")
  H.match(got.error, "broken", "with its message")
  H.eq(asked, 0, "and the model is not asked")

  got, asked = run(function()
    error("ENOENT: pdftotext")
  end)
  H.ok(got, "a missing pdftotext still answers")
  H.eq(got and got.status, "error", "as an error")
  H.eq(asked, 0, "without asking the model")
end
