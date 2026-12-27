-- TESTS/merge_overwrite_spec.lua -- `:PdfPort merge` asks before it replaces a file that is there.
--
-- Driven through the real `:PdfPort` command. The merge API is a fake that writes its output the way a producer
-- does, so no program is started; the dialog and the list of UIs are replaced.

return function(H)
  local dir = vim.fs.normalize(vim.fn.tempname() .. "-pdfport-ask")
  vim.fn.mkdir(dir, "p")
  local out, fresh = dir .. "/report.pdf", dir .. "/new.pdf"

  local asked, answer, merged = {}, false, 0
  local saved_dialog = package.loaded["lib.nvim.ui.dialog"]
  package.loaded["lib.nvim.ui.dialog"] = {
    yesno = function(question, _, cb)
      asked[#asked + 1] = question
      cb(answer)
    end,
  }
  local uis = vim.api.nvim_list_uis
  local attached = { {} }
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.api.nvim_list_uis = function()
    return attached
  end
  local notify = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function() end

  require("pdfport.bindings.usrcmds").register({
    merge = function(opts)
      merged = merged + 1
      vim.fn.writefile({ "merged" }, opts.output)
    end,
  })

  ---@param path string
  ---@return string
  local function read(path)
    return table.concat(vim.fn.readfile(path), "\n")
  end
  ---@param verb string
  ---@param output string
  local function run(verb, output)
    asked, merged = {}, 0
    vim.fn.writefile({ "keep me" }, out)
    vim.cmd(("%s merge %s %s/a.pdf %s/b.pdf"):format(verb, output, dir, dir))
  end

  local ok, err = pcall(function()
    run("PdfPort", out)
    H.eq(#asked, 1, "no: asked once")
    H.eq(merged, 0, "no: nothing merged")
    H.eq(read(out), "keep me", "no: the file is as it was")

    answer = true
    run("PdfPort", out)
    H.eq(read(out), "merged", "yes: written")

    answer = false
    run("PdfPort!", out)
    H.eq(#asked, 0, "bang: not asked")
    H.eq(read(out), "merged", "bang: written")

    attached = {}
    run("PdfPort", out)
    H.eq(#asked, 0, "no UI: nobody to ask")
    H.eq(read(out), "keep me", "no UI: the file is as it was")
    attached = { {} }

    run("PdfPort", fresh)
    H.eq(#asked, 0, "a new file: not asked")
    H.eq(merged, 1, "a new file: merged")
  end)

  vim.notify = notify
  vim.api.nvim_list_uis = uis
  package.loaded["lib.nvim.ui.dialog"] = saved_dialog
  pcall(vim.api.nvim_del_user_command, "PdfPort")
  vim.fn.delete(dir, "rf")
  H.ok(ok, tostring(err))
end
