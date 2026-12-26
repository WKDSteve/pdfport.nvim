-- TESTS/page_range_spec.lua — pdfport.util.page_range.parse
--
-- Pure string -> integer[] parsing, so it is fully testable without a PDF,
-- a backend, or any external tool.

return function(H)
  local parse = require("pdfport.util.page_range").parse

  -- ------------------------------------------------------------- empty input

  -- nil means "no explicit selection"; callers fall back to their own default,
  -- which is why an empty selection must not come back as an empty list.
  H.eq(parse(""), nil, "empty string yields nil, not an empty list")
  H.eq(parse("   "), nil, "whitespace-only yields nil")
  -- Deliberately invalid: answering nil rather than raising is the point.
  ---@diagnostic disable-next-line: param-type-mismatch
  H.eq(parse(nil), nil, "nil input yields nil")

  -- --------------------------------------------------------- single pages

  H.eq_list(parse("5"), { 5 }, "a single page parses")
  H.eq_list(parse("1,3,7"), { 1, 3, 7 }, "a comma list parses")
  H.eq_list(parse(" 1 , 3 "), { 1, 3 }, "surrounding whitespace is trimmed")

  -- ---------------------------------------------------------------- ranges

  H.eq_list(parse("1-3"), { 1, 2, 3 }, "a range expands inclusively")
  H.eq_list(parse("2 - 4"), { 2, 3, 4 }, "whitespace inside a range is tolerated")
  H.eq_list(parse("1-3,5"), { 1, 2, 3, 5 }, "ranges and singles mix")

  -- A reversed range is not silently reinterpreted as its mirror: "5-3" is
  -- most likely a typo, and expanding it to 3,4,5 would quietly extract pages
  -- the user never asked for.
  H.eq(parse("5-3"), nil, "a reversed range contributes nothing")

  -- ------------------------------------------------------ dedup and ordering

  H.eq_list(parse("3,1,2"), { 1, 2, 3 }, "output is sorted regardless of input order")
  H.eq_list(parse("2,2,2"), { 2 }, "repeated pages are de-duplicated")
  H.eq_list(parse("1-3,2-4"), { 1, 2, 3, 4 }, "overlapping ranges are de-duplicated")

  -- ------------------------------------------------------------ junk input

  H.eq(parse("abc"), nil, "non-numeric input yields nil")
  H.eq(parse(",,,"), nil, "separators alone yield nil")
  -- Partially-valid input keeps what parses rather than rejecting everything:
  -- the prompt is interactive, and dropping a typo'd fragment is friendlier
  -- than discarding a long, otherwise-correct range list.
  H.eq_list(parse("1,abc,3"), { 1, 3 }, "unparseable fragments are skipped, valid ones kept")

  -- ------------------------------------------------------ the fallback prompt

  -- Without ui.nvim the prompt is vim.ui.input, which answers <Esc> with nil.
  local orig_input, orig_loaded, orig_preload =
    vim.ui.input, package.loaded["ui.kit"], package.preload["ui.kit"]
  package.loaded["ui.kit"] = nil
  package.preload["ui.kit"] = function()
    error("not installed in this test")
  end
  local answer, calls, got = nil, 0, nil
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.input = function(_, on_confirm)
    on_confirm(answer)
  end
  local function ask(value)
    answer = value
    require("pdfport.util.page_range").prompt(function(pages)
      calls, got = calls + 1, pages
    end)
  end
  local ok, err = pcall(function()
    ask(nil)
    H.eq(calls, 0, "<Esc> opens nothing")
    ask("")
    H.eq(calls, 1, "a blank line goes on")
    H.eq(got, nil, "a blank line takes the default pages")
    ask("2-3")
    H.eq_list(got, { 2, 3 }, "a range is parsed")
  end)
  vim.ui.input, package.loaded["ui.kit"], package.preload["ui.kit"] =
    orig_input, orig_loaded, orig_preload
  if not ok then error(err, 0) end
end
