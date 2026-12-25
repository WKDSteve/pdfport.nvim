---@module 'pdfport.util.spawn'
---@brief `lib.nvim.cross.uv.spawn_capture` for a program that may be a batch file on Windows.
---@description
--- spawn_capture starts what libuv finds, and for a bare name that is a `.com` or `.exe` only, while
--- `platform.has` finds a `.bat` and a `.cmd` too (pyenv-win puts every pip tool on the PATH as a `.bat`): the
--- tool was offered and then failed with ENOENT. Here the argv goes through `platform.argv` first: the full
--- path of the batch file, or a refusal when cmd.exe would read a word of the line as more than a name.
---
--- A refusal arrives like any other start that failed: `on_done` gets code -1 with the reason as stderr.

---@param argv string[]
---@param opts table  options of spawn_capture
---@param on_done fun(result: Lib.Cross.Uv.SpawnCapture.Result)
---@return nil
return function(argv, opts, on_done)
  local checked, reason = require("pdfport.platform").argv(argv)
  if checked then
    require("lib.nvim.cross.uv.spawn_capture")(checked, opts, on_done)
    return
  end
  vim.schedule(function()
    on_done({
      ok = false,
      code = -1,
      signal = 0,
      stdout = "",
      stderr = reason or "not started",
      timed_out = false,
    })
  end)
end
