-- TESTS/open_late_window_spec.lua — the text of `:PdfPort buffer` / `float` comes after the extraction.
-- When the user has gone on by then, it opens beside the window it was asked in and takes neither that
-- window's place nor the focus.

return function(H)
  local api = vim.api
  local pdfport = require("pdfport")
  pdfport.setup({})

  local answers = {}
  local pdf = H.tempfile("-late.pdf")

  local function answer()
    table.remove(answers, 1)({
      status = "ok",
      text = "late text",
      format = "plain",
      backend = "late",
    })
  end

  local function reset()
    vim.cmd("silent! only")
    vim.cmd("enew!")
    answers = {}
  end

  --- Ask in one window, go to another, then let the answer come.
  local function moved_on(mode)
    reset()
    local asked, asked_buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
    vim.cmd("botright vnew")
    local other, other_buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
    api.nvim_set_current_win(asked)
    pdfport.open({ path = pdf, mode = mode, focus = true, cache = false })
    vim.wait(1000, function()
      return #answers == 1
    end)
    api.nvim_set_current_win(other)
    local wins = #api.nvim_tabpage_list_wins(0)
    answer()

    H.eq(api.nvim_get_current_win(), other, mode .. ": the focus stays in the window gone to")
    H.eq(api.nvim_win_get_buf(other), other_buf, mode .. ": which keeps its buffer")
    H.eq(api.nvim_win_get_buf(asked), asked_buf, mode .. ": as does the window it was asked in")
    H.eq(#api.nvim_tabpage_list_wins(0), wins + 1, mode .. ": the text has a window of its own")
  end

  local ok, err = pcall(H.with_modules, {
    ["pdfport.core.resolver"] = {
      resolve = function()
        return {
          id = "late",
          extract = function(_, o)
            answers[#answers + 1] = o.__callback
          end,
        }
      end,
      chain = function()
        return { "late" }
      end,
    },
    ["pdfport.core.dispatcher"] = H.UNLOAD,
  }, function()
    -- still there: the result takes the window, as before
    reset()
    local asked = api.nvim_get_current_win()
    -- cache = false: the fake answers through `__callback` alone
    pdfport.open({ path = pdf, mode = "buffer", focus = true, cache = false })
    vim.wait(1000, function()
      return #answers == 1
    end)
    answer()
    H.eq(api.nvim_get_current_win(), asked)
    H.match(api.nvim_buf_get_name(0), "pdfport://", "shown where it was asked for")

    moved_on("buffer")
    moved_on("float")
  end)

  reset()
  vim.fn.delete(pdf)
  if not ok then error(err, 0) end
end
