-- TESTS/max_pages_clamp_spec.lua -- max_pages is an upper bound: a shorter document is
-- extracted whole by the page-by-page backends instead of failing on a missing page.

return function(H)
  local system = vim.system
  -- pdfinfo: a two-page document; pdftotext: the text of the page asked for.
  local function fake_system(argv, _, on_exit)
    if argv[1]:find("pdfinfo", 1, true) then
      on_exit({ code = 0, stdout = "Pages:          2\n" })
    elseif tonumber(argv[3]) <= 2 then
      on_exit({ code = 0, stdout = "text " .. argv[3] })
    else
      on_exit({ code = 99, stdout = "", stderr = "Wrong page range given" })
    end
  end

  -- pdftoppm through spawn_capture (tesseract): page 3 does not exist.
  local rec = H.spawn_recorder()
  local function spawn(argv, _, on_done)
    if argv[1] == "pdftoppm" then
      if tonumber(argv[6]) > 2 then
        return on_done(H.spawn_result({ ok = false, code = 99, stderr = "Wrong page range" }))
      end
      vim.fn.writefile({ "png" }, argv[#argv] .. ".png")
    end
    on_done(H.spawn_result({ stdout = "ocr" }))
  end
  rec.fn = spawn

  local function run(id, opts)
    local got
    opts.__callback = function(result)
      got = result
    end
    vim.system = fake_system
    local ok, err = pcall(H.with_modules, {
      ai = {
        ask = function(req, cb)
          cb(true, { text = req.prompt:match("text %d") or "?" })
        end,
      },
      ["images.ocr"] = {},
      ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
      ["pdfport.backends." .. id] = H.UNLOAD,
    }, function()
      require("pdfport.backends." .. id).extract("a.pdf", opts)
      vim.wait(1000, function()
        return got ~= nil
      end, 5)
    end)
    vim.system = system
    if not ok then error(err, 0) end
    return got
  end

  local got = run("ollama", { model = "llama3", max_pages = 5 })
  H.eq(got.status, "ok", "ollama: five of two pages is the whole document")
  H.eq(got.pages_processed, 2, "ollama: two pages processed")

  got = run("tesseract", { max_pages = 5 })
  H.eq(got.status, "ok", "tesseract: the same")
  H.eq(got.pages_processed, 2, "tesseract: two pages processed")
end
