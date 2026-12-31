-- VIMRUNTIME=$PWD/runtime build/bin/nvim --headless -u NORC -c 'luafile test/yeyito/test_file_history.lua'
local files = require("yeyito.files")
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
files.trash_root = dir .. "/trash"
local function at(name)
  return dir .. "/" .. name
end
local function write(name, contents)
  assert(vim.fn.writefile({ contents }, at(name)) == 0)
end
local function expect(name, contents)
  vim.fn.assert_equal(contents, vim.fn.readfile(at(name))[1], name)
end

-- A shell command has reused a name. Fixing the conflict must permit
-- another u even if one sibling was already restored.
write("a", "one")
write("b", "two")
assert(files.delete({ { path = at("a") }, { path = at("b") } }))
write("a", "conflict")
assert(not files.undo())
expect("a", "conflict")
assert(os.remove(at("a")))
assert(files.undo())
expect("a", "one")
expect("b", "two")
-- A failed redo must leave files recreated at already-processed paths
-- alone. The original is still recoverable when its name is free.
assert(os.remove(at("b")))
assert(not files.redo())
write("a", "replacement")
write("b", "two")
assert(files.redo())
expect("a", "replacement")
assert(os.remove(at("a")))
assert(files.undo())
expect("a", "one")
expect("b", "two")

-- The same conflict during a move, in both directions.
assert(files.move({ { from = at("a"), to = at("c") }, { from = at("b"), to = at("d") } }))
write("a", "conflict")
assert(not files.undo())
expect("a", "conflict")
assert(os.remove(at("a")))
assert(files.undo())
write("d", "conflict")
assert(not files.redo())
expect("d", "conflict")
assert(os.remove(at("d")))
assert(files.redo())
expect("c", "one")
expect("d", "two")

-- Filing into a new folder combines create and move. Undo can move
-- the file back but can't remove a folder now holding another file.
assert(files.create(at("done"), true))
assert(files.move({ { from = at("c"), to = at("done/c") } }))
files.combine(2)
write("done/other", "keep")
assert(not files.undo())
expect("done/other", "keep")
assert(os.remove(at("done/other")))
assert(files.undo())
assert(not vim.uv.fs_stat(at("done")))
expect("c", "one")
assert(files.redo())
expect("done/c", "one")
vim.fn.delete(dir, "rf")
for _, error in ipairs(vim.v.errors) do
  io.stdout:write(error .. "\n")
end
vim.cmd(#vim.v.errors == 0 and "qa!" or "cq!")
