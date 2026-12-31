-- VIMRUNTIME=$PWD/runtime build/bin/nvim --headless -u NORC -c 'luafile test/yeyito/test_statusline.lua'
local api = vim.api
local dir = vim.fn.tempname()
vim.fn.mkdir(dir)
local function git(...)
  local result = vim.system({ "git", "-C", dir, ... }):wait()
  assert(result.code == 0, result.stderr)
end
git("init", "-q", "-b", "progress-50%f")
local file = dir .. "/[id].txt"
vim.fn.writefile({ "original" }, file)
vim.fn.writefile({ "other" }, dir .. "/i.txt")
git("add", ".")
vim.fn.writefile({ "original", "next" }, file)
vim.fn.writefile({ "other", "next", "another" }, dir .. "/i.txt")

-- Hold completions so we can finish the first diff after the second.
local system, pending = vim.system, {}
vim.system = function(cmd, opts, cb)
  if cmd[1] == "git" and vim.tbl_contains(cmd, "diff") then
    local result = system(cmd, opts):wait()
    pending[#pending + 1] = function()
      cb(result)
    end
    return
  end
  return system(cmd, opts, cb)
end
local function line()
  return api.nvim_eval_statusline(vim.o.statusline, { maxwidth = 120 }).str
end
vim.cmd.edit(vim.fn.fnameescape(file))
vim.cmd.doautocmd("FocusGained")
assert(#pending == 1, #pending)
vim.fn.writefile({ "changed" }, file)
vim.cmd.doautocmd("FocusGained")
assert(#pending == 2, #pending)
pending[2]()
local latest = line()
pending[1]()
local late = line()
vim.system = system

vim.fn.assert_match("progress-50%f", latest)
vim.fn.assert_match(" [~]1 ", latest)
vim.fn.assert_notmatch(" +2 ", latest)
vim.fn.assert_equal(latest, late)
for _, error in ipairs(vim.v.errors) do
  io.stdout:write(error .. "\n")
end
vim.cmd(#vim.v.errors == 0 and "qa!" or "cq!")
