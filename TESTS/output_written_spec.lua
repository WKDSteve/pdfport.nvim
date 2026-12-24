-- TESTS/output_written_spec.lua -- "created" is only said of a file that is really there: a
-- producer may exit 0 without having written anything (Chrome does when it may not write the
-- path), and a relative output path means the editor's folder, never the program's own.

return function(H)
  local uv = vim.uv or vim.loop
  local composer = require("pdfport.core.composer")
  local registry = require("pdfport.core.registry")

  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir, "p")
  local input = dir .. "/page.html"
  vim.fn.writefile({ "<p>x</p>" }, input)

  local write, seen
  registry.register_producer({
    id = "spec_written",
    name = "spec",
    accepts = { "html" },
    available = function()
      return true
    end,
    create = function(req)
      seen = req.output
      if write then write(req.output) end
      return {
        status = "ok",
        path = req.output,
        producer = "spec_written",
        stderr = "Failed to write file: access denied\n",
      }
    end,
  })
  composer._set_config({ create_chain = { html = { "spec_written" } } })

  local function create(output, on_conflict)
    local got
    seen = nil
    composer.create({ inputs = { input }, output = output, on_conflict = on_conflict }, function(r)
      got = r
    end)
    H.ok(
      vim.wait(2000, function()
        return got ~= nil
      end, 5),
      "the callback came"
    )
    return got
  end

  -- Nothing written: no success.
  local missing = create(dir .. "/missing.pdf")
  H.eq(missing.status, "error", "a success without a file is an error")
  H.eq(missing.path, nil, "and names no path")
  H.match(missing.error, "missing%.pdf", "the message says which file")
  H.match(missing.error, "access denied$", "and what the program said about it")

  -- A file from an earlier run is not this run's result.
  local old = dir .. "/old.pdf"
  vim.fn.writefile({ "%PDF-1.4 old" }, old)
  H.eq(create(old).status, "error", "an untouched older file is no success")
  H.eq(vim.fn.readfile(old)[1], "%PDF-1.4 old", "and it is left alone")

  -- The placeholder claimed for "suffix" is empty: also no result, and it goes away.
  H.eq(create(old, "suffix").status, "error", "the empty placeholder is no success")
  H.eq(uv.fs_stat(dir .. "/old-1.pdf"), nil, "the placeholder is removed")

  -- Written for real: success, for a new file and for an overwritten one.
  write = function(path)
    vim.fn.writefile({ "%PDF-1.4 new content" }, path)
  end
  local new = create(dir .. "/new.pdf")
  H.eq(new.status, "ok", "a written file is a success")
  H.eq(new.stderr, nil, "without the program's chatter")
  H.eq(create(old).status, "ok", "so is an overwritten one")

  -- A relative output: the producer gets, and the result names, the absolute path.
  local cwd = vim.fn.getcwd()
  vim.cmd("cd " .. vim.fn.fnameescape(dir))
  local ok, err = pcall(function()
    local got = create("relative.pdf")
    H.eq(got.status, "ok", "a relative output works")
    H.ok(seen ~= "relative.pdf", "the producer does not get the relative spelling")
    H.eq(got.path, seen, "the result names what the producer got")
  end)
  vim.cmd("cd " .. vim.fn.fnameescape(cwd))
  assert(ok, err)
  H.eq(vim.fn.filereadable(seen), 1, "the path still leads there from another folder")
  H.ok(uv.fs_stat(dir .. "/relative.pdf"), "and the file is in the folder of the call")

  -- Called directly, the Chromium producer does the same: the browser has a folder of its own.
  local rec = H.spawn_recorder()
  rec.result = H.spawn_result({ ok = true, code = 0, stderr = "ERROR: access denied" })
  local direct
  H.with_modules({
    ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
    ["lib.nvim.deps"] = {
      require_tool = function()
        return "chromium"
      end,
    },
    ["pdfport.producers.chromium"] = H.UNLOAD,
  }, function()
    require("pdfport.producers.chromium").create({
      inputs = { input },
      output = "out.pdf",
      __callback = function(r)
        direct = r
      end,
    })
  end)
  H.eq(direct.stderr, "ERROR: access denied", "the browser's words reach the composer")
  local flag
  for _, arg in ipairs(H.last_argv(rec)) do
    flag = arg:match("^%-%-print%-to%-pdf=(.*)$") or flag
  end
  H.eq(
    vim.fs.normalize(flag),
    vim.fs.normalize(vim.fn.getcwd()) .. "/out.pdf",
    "--print-to-pdf is absolute"
  )
end
