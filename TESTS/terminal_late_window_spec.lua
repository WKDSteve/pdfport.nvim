-- TESTS/terminal_late_window_spec.lua — the page of `:PdfPort terminal` is rasterized first. When the
-- user has gone on by then, its split opens beside the window it was asked in and leaves the focus alone.

return function(H)
  local api = vim.api
  local asked_buf = api.nvim_get_current_buf()
  local asked = api.nvim_get_current_win()

  local answers, jobs = {}, {}
  local saved_jobstart, saved_defer = vim.fn.jobstart, vim.defer_fn
  -- the job is recorded with the buffer it would fill, never run
  vim.fn.jobstart = function(_, opts)
    jobs[#jobs + 1] = { buf = api.nvim_get_current_buf(), on_exit = opts.on_exit }
    return 7
  end
  vim.defer_fn = function(fn)
    fn()
  end

  local function answer()
    table.remove(answers, 1)(H.tempfile("-page.png"), nil)
  end
  --- Answer while the user is in `mode`.
  local function answer_in(mode)
    local get_mode = api.nvim_get_mode
    api.nvim_get_mode = function()
      return { mode = mode, blocking = false }
    end
    local answered, why = pcall(answer)
    api.nvim_get_mode = get_mode
    if not answered then error(why, 0) end
  end
  local function reset()
    if not api.nvim_win_is_valid(asked) then
      vim.cmd("botright new")
      asked = api.nvim_get_current_win()
      api.nvim_win_set_buf(asked, asked_buf)
    end
    api.nvim_set_current_win(asked)
    vim.cmd("silent! only")
    answers, jobs = {}, {}
  end

  local ok, err = pcall(H.with_modules, {
    ["pdfport.core.rasterize"] = {
      render_page = function(_, _, _, cb)
        answers[#answers + 1] = cb
      end,
      args = function() end,
    },
    ["lib.nvim.cross.uv.wait_until"] = function(_, _, cb)
      cb(true)
    end,
    ["pdfport.platform"] = H.fake_platform({ chafa = true }),
    ["pdfport.renderers.terminal"] = H.UNLOAD,
  }, function()
    local terminal = require("pdfport.renderers.terminal")

    -- still there: the split takes the focus, as before, and so does the one of the next page
    terminal.render({}, { path = "/docs/a.pdf", pages = { 1, 2 } })
    answer()
    H.ok(api.nvim_get_current_win() ~= asked, "the page takes the focus of who waited for it")
    H.eq(api.nvim_get_current_buf(), jobs[1].buf, "and its window is the current one")
    answer()
    H.eq(api.nvim_get_current_buf(), jobs[2].buf, "page 1 having the focus is no moving on")

    -- a `TermOpen` autocommand with `startinsert` leaves the user in terminal mode in page 1
    reset()
    terminal.render({}, { path = "/docs/a.pdf", pages = { 1, 2 } })
    answer()
    H.eq(api.nvim_get_current_buf(), jobs[1].buf)
    answer_in("t")
    H.eq(api.nvim_get_current_buf(), jobs[2].buf, "nor is terminal mode in page 1")

    -- terminal mode in a window that is not a page of the request is moving on
    reset()
    vim.cmd("botright vnew")
    local elsewhere = api.nvim_get_current_win()
    api.nvim_set_current_win(asked)
    terminal.render({}, { path = "/docs/a.pdf" })
    api.nvim_set_current_win(elsewhere)
    answer_in("t")
    H.eq(api.nvim_get_current_win(), elsewhere, "terminal mode elsewhere keeps the focus")

    -- gone to another window
    reset()
    vim.cmd("botright vnew")
    local other = api.nvim_get_current_win()
    api.nvim_set_current_win(asked)
    terminal.render({}, { path = "/docs/a.pdf" })
    api.nvim_set_current_win(other)
    answer()
    H.eq(api.nvim_get_current_win(), other, "the focus stays in the window gone to")
    H.eq(#jobs, 1, "the page is shown all the same")
    local win = vim.fn.bufwinid(jobs[1].buf)
    H.eq(
      api.nvim_win_get_position(win)[2],
      api.nvim_win_get_position(asked)[2],
      "below the window it was asked in"
    )

    -- another buffer in the window it was asked in
    reset()
    terminal.render({}, { path = "/docs/a.pdf" })
    local shown = api.nvim_create_buf(true, false)
    api.nvim_win_set_buf(asked, shown)
    answer()
    H.eq(api.nvim_get_current_buf(), shown, "nor does it leave another buffer")
    H.ok(vim.fn.bufwinid(jobs[1].buf) ~= -1, "which has the page beside it")
    api.nvim_win_set_buf(asked, asked_buf)

    -- the window is closed
    reset()
    vim.cmd("botright new")
    other = api.nvim_get_current_win()
    api.nvim_set_current_win(asked)
    terminal.render({}, { path = "/docs/a.pdf" })
    api.nvim_win_close(asked, true)
    api.nvim_set_current_win(other)
    answer()
    H.eq(api.nvim_get_current_win(), other, "a closed window takes no focus either")
    H.ok(vim.fn.bufwinid(jobs[1].buf) ~= -1, "and the page is in the current tab page")

    -- typing in the window it was asked in
    reset()
    terminal.render({}, { path = "/docs/a.pdf" })
    answer_in("i")
    H.eq(api.nvim_get_current_win(), asked, "who is typing keeps the focus")
  end)

  for _, job in ipairs(jobs) do
    job.on_exit()
  end
  vim.fn.jobstart, vim.defer_fn = saved_jobstart, saved_defer
  reset()
  if not ok then error(err, 0) end
end
