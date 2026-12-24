-- TESTS/soffice_cross_device_spec.lua -- the converted file reaches an output on another
-- drive than the cache, where a rename fails with EXDEV.

return function(H)
  local uv = vim.uv
  local input = H.tempfile("-doc.docx", { "x" })
  local output = vim.fn.tempname() .. "-out.pdf"

  local rec = H.spawn_recorder()
  rec.on_call = function(argv)
    local outdir = argv[6]
    local stem = vim.fn.fnamemodify(argv[7], ":t:r")
    vim.fn.writefile({ "converted" }, outdir .. "/" .. stem .. ".pdf")
  end

  local rename = uv.fs_rename
  uv.fs_rename = function(from, to, ...)
    -- two drives: only a rename inside one folder stays on one
    if vim.fs.dirname(from) == vim.fs.dirname(to) then return rename(from, to, ...) end
    return nil, "EXDEV: cross-device link not permitted", "EXDEV"
  end

  local got
  local ok, err = pcall(H.with_modules, {
    ["lib.nvim.cross.uv.spawn_capture"] = rec.fn,
    ["lib.nvim.deps"] = {
      require_tool = function()
        return "soffice"
      end,
    },
    ["pdfport.producers.soffice"] = H.UNLOAD,
  }, function()
    require("pdfport.producers.soffice").create({
      inputs = { input },
      output = output,
      __callback = function(result)
        got = result
      end,
    })
  end)
  uv.fs_rename = rename
  if not ok then error(err, 0) end

  H.eq(got.status, "ok", "the conversion succeeded")
  H.eq(vim.fn.readfile(output)[1], "converted", "and the output is there")
  vim.fn.delete(output)
end
