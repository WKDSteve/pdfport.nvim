-- TESTS/page_range_invalid_spec.lua -- what is not a page number is left out of a
-- page range, without raising.

return function(H)
  local parse = require("pdfport.util.page_range").parse

  for _, input in ipairs({ "nan", "inf", "-3", "0", "0-2", "1.5" }) do
    local ok, pages = pcall(parse, input)
    H.ok(ok, input .. " does not raise")
    H.eq(pages, nil, input .. " names no page")
  end
  H.eq_list(parse("0, 2, nan, 4-5"), { 2, 4, 5 }, "the valid parts stay")
end
