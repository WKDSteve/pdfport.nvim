-- TESTS/fzf_preview_spec.lua — the preview function as fzf-lua calls it: a list of entries, lines and columns in, the
-- text of the preview out (lua/fzf-lua/shell.lua, `stringify_data`).

return function(H)
  local pdf = "docs/a b.pdf"
  -- an entry as fzf-lua lists files: a coloured icon, the no-break space U+2002, the name
  local entry = "\27[38;2;1;2;3mP\27[0m\226\128\130" .. pdf

  ---@param modules table<string, any>
  ---@param answers table[]  what the extraction answers, or nothing to leave it running
  ---@param fn fun(preview: function, asked: string[], answer: fun())
  local function with_preview(modules, answers, fn)
    local asked, waiting = {}, {}
    local replacements = {
      ["pdfport.integrations.fzf"] = H.UNLOAD,
      ["fzf-lua.path"] = false,
      ["fzf-lua.utils"] = false,
      ["pdfport"] = {
        extract = function(opts)
          asked[#asked + 1] = opts.path
          waiting[#waiting + 1] = opts.__callback
        end,
      },
    }
    for k, v in pairs(modules) do
      replacements[k] = v
    end
    H.with_modules(replacements, function()
      fn(require("pdfport.integrations.fzf").preview_fn(), asked, function()
        table.remove(waiting, 1)(table.remove(answers, 1))
      end)
    end)
  end

  with_preview({}, { { text = "one\r\ntwo" } }, function(preview, asked, answer)
    local first = preview({ entry }, 20, 80)
    H.ok(
      first:find("extracting", 1, true),
      "fzf form: says that it is extracting, and returns at once"
    )
    H.eq(asked[1], pdf, "fzf form: the name without colours and icon")
    preview({ entry }, 20, 80)
    H.eq(#asked, 1, "fzf form: a running extraction is not started again")
    answer()
    H.eq(preview({ entry }, 20, 80), "one\ntwo", "fzf form: the text the next time")
  end)

  with_preview(
    {},
    { { error = "no backend" }, { text = "later" } },
    function(preview, asked, answer)
      preview({ entry }, 20, 80)
      answer()
      H.eq(preview({ entry }, 20, 80), "error: no backend", "fzf form: an error is shown")
      preview({ entry }, 20, 80)
      H.eq(#asked, 2, "fzf form: and the next preview tries again")
    end
  )

  with_preview({}, {}, function(preview, asked)
    H.ok(
      preview({ "notes.txt" }, 20, 80):find("PDF files only", 1, true),
      "fzf form: says why another file shows nothing"
    )
    H.eq(#asked, 0)
  end)

  with_preview({
    ["fzf-lua.utils"] = {
      fzf_winobj = function()
        return { _o = { cwd = "/work" } }
      end,
    },
    ["fzf-lua.path"] = {
      entry_to_file = function(text, o)
        return { path = o.cwd .. "/" .. text }
      end,
    },
  }, {}, function(preview, asked)
    preview({ "x.pdf" }, 20, 80)
    H.eq(asked[1], "/work/x.pdf", "fzf form: a relative name is that of the folder of the list")
  end)
end
