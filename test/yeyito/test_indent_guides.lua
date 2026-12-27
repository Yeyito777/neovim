-- VIMRUNTIME=$PWD/runtime build/bin/nvim --headless -u NORC -c 'luafile test/yeyito/test_indent_guides.lua'
local api = vim.api
local guides = api.nvim_get_namespaces()["yeyito.indent_guides"]
local set_mark = api.nvim_buf_set_extmark
local seen = setmetatable({}, { __mode = "v" })
local longest = 0

-- Observe actual overlay allocations, without keeping the tables alive.
api.nvim_buf_set_extmark = function(buf, ns, row, col, opts)
  if ns == guides and row == 1 then
    seen[buf] = opts.virt_text
    longest = math.max(longest, #opts.virt_text)
  end
  return set_mark(buf, ns, row, col, opts)
end

local function run()
  vim.bo.filetype = "text"
  vim.cmd("set nowrap nonumber norelativenumber signcolumn=no")
  api.nvim_buf_set_lines(0, 0, -1, false, { "root", ("\t"):rep(10000) .. "end", "after" })
  vim.cmd("redraw!")
  local original = api.nvim_get_current_buf()
  assert(seen[original], "no guides drawn")
  local width = api.nvim_win_get_width(0)
  vim.cmd.vnew()
  local split = api.nvim_get_current_buf()
  vim.bo.filetype = "text"
  api.nvim_buf_set_lines(0, 0, -1, false, { "root", "\tentry" })
  vim.cmd("redraw!")
  assert(seen[split], "no guides in the split")
  vim.cmd.close()
  vim.cmd("redraw!")
  collectgarbage("collect")
  print("widest overlay", longest, "closed window retained", seen[split] ~= nil)
  assert(not seen[split], "closed window retained its guides")
  assert(longest <= width, "guide overlay extends beyond the window")
  assert(vim.fn.screenstring(2, width - 1) == "│", "missing guides after widening")
  vim.cmd("normal! 2G20zl")
  vim.cmd("redraw!")
  assert(vim.fn.screenstring(2, width - 1) == "│", "missing guides after horizontal scroll")

  -- A million display columns, with the view far from the start. The
  -- temporary classification must be bounded too, not just the extmark.
  vim.bo.tabstop = 32
  api.nvim_buf_set_lines(0, 1, 2, false, { ("\t"):rep(32768) .. "end" })
  vim.fn.winrestview({ lnum = 2, col = 4096, leftcol = 4096 * 32 })
  collectgarbage("collect")
  collectgarbage("stop")
  local before = collectgarbage("count")
  vim.cmd("redraw!")
  local kib = collectgarbage("count") - before
  collectgarbage("restart")
  print("redraw KiB", kib)
  assert(kib < 4096, "classified off-screen columns")
  local first = (-vim.fn.winsaveview().leftcol) % 32 + 1
  assert(vim.fn.screenstring(2, first) == "│", "missing guide after distant horizontal scroll")
end

local ok, err = pcall(run)
api.nvim_buf_set_extmark = set_mark
if not ok then
  print(err)
  vim.cmd("cquit")
end
vim.cmd("qa!")
