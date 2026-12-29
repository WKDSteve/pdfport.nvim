-- TESTS/planted_program_spec.lua -- a program this plugin starts is never a file of the current folder, which Windows
-- looks at before $PATH: every direct start asks `pdfport.util.start_argv` (the others go through lib.nvim's
-- spawn_capture, which asks itself). Nothing is started.

return function(H)
  local LIB = "lib.nvim.cross.executable"
  local start_argv = require("pdfport.util.start_argv")

  -- what the helper answers with, with a new and an old lib.nvim
  H.with_modules({
    [LIB] = {
      argv = function(argv)
        return vim.list_extend({ "P:/" .. argv[1] }, argv, 2)
      end,
    },
  }, function()
    H.eq(
      table.concat(start_argv({ "pdfinfo", "a.pdf" }), "|"),
      "P:/pdfinfo|a.pdf",
      "the path of lib.nvim"
    )
  end)
  H.with_modules({ [LIB] = {} }, function()
    H.eq(start_argv({ "pdfinfo", "a.pdf" })[1], "pdfinfo", "an older lib.nvim leaves the name")
  end)

  -- one start for real, with a stand-in for vim.system
  local system, started = vim.system, nil
  vim.system = function(argv)
    started = argv
  end
  local ok, err = pcall(H.with_modules, {
    [LIB] = {
      argv = function(argv)
        return vim.list_extend({ "P:/" .. argv[1] }, argv, 2)
      end,
    },
    ["pdfport.platform"] = H.fake_platform({ pdfinfo = true }),
    ["pdfport.util.page_count"] = H.UNLOAD,
  }, function()
    require("pdfport.util.page_count").count("/d/a.pdf", function() end)
  end)
  vim.system = system
  if not ok then error(err, 0) end
  H.eq(started and started[1], "P:/pdfinfo", "pdfinfo starts by its path")

  -- no direct start without the helper on its lines
  local helper = vim.fs.normalize(debug.getinfo(start_argv, "S").source:sub(2))
  local root = helper:match("^(.*/lua/pdfport)/")
  local past, starts = {}, 0
  for name, kind in vim.fs.dir(root, { depth = 10 }) do
    if kind == "file" and name:find("%.lua$") then
      local lines = vim.fn.readfile(root .. "/" .. name)
      for i, line in ipairs(lines) do
        local code = line:gsub("%-%-.*$", "")
        if
          code:find("vim%.system[(,]")
          or code:find("vim%.fn%.system[(,l]")
          or code:find("vim%.fn%.jobstart[(,]")
          or code:find("vim%.fn%.termopen[(,]")
          or code:find("uv%.spawn[(,]")
        then
          starts = starts + 1
          local near = table.concat(lines, "\n", math.max(1, i - 5), math.min(#lines, i + 2))
          if not near:find("start_argv", 1, true) then past[#past + 1] = name .. ":" .. i end
        end
      end
    end
  end
  H.ok(starts >= 8, "the search finds the starts: " .. starts)
  H.eq(table.concat(past, " "), "", "every start asks")
end
