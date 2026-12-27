-- Indent guides ("│" in a barely-visible blue), drawn the way
-- indent-blankline did with scope off: a guide at each open indent level,
-- capped so continuation lines don't sprout extra guides, and blank lines
-- borrow the guides of the next line.
local M = {}

local api = vim.api
local ns = api.nvim_create_namespace("yeyito.indent_guides")
local CHAR = "│"

local INDENT, SPACE, TAB = 1, 2, 3

local exclude_ft = {
  [""] = true, lspinfo = true, packer = true, checkhealth = true, help = true, man = true,
  gitcommit = true, TelescopePrompt = true, TelescopeResults = true,
}
local exclude_bt = { terminal = true, nofile = true, quickfix = true, prompt = true }

local end_reg = vim.regex([[^\s*\(}\|]\|)\|end\)]])

-- indent-blankline's indent.get(): one entry per visible leading-whitespace column.
-- `state.stack` holds the widths of the enclosing (open) indents.
local byte = string.byte

-- The length of `line`'s leading whitespace (what "^%s*" matches; a byte
-- loop, since patterns with classes aren't compiled by LuaJIT).
local function leading(line)
  local n = 0
  while true do
    local b = byte(line, n + 1)
    if not b or not (b == 32 or (b >= 9 and b <= 13)) then
      return n
    end
    n = n + 1
  end
end

local function contains(list, x)
  for i = 1, #list do
    if list[i] == x then return true end
  end
  return false
end

local function classify(ws, sw, ts, state)
  local tbl = {}
  local left, right = state.left, state.right
  local spaces, tabs, extra, since_tab = 0, 0, 0, 0
  local cap = state.stack[#state.stack] or 0
  if state.cap then
    cap = state.stack[1] or 0
    state.cap = false
  end
  for i = 1, #ws do
    local col = spaces + tabs
    if byte(ws, i) == 9 then
      local width = ts - ((since_tab + extra - ts) % ts)
      tabs = tabs + width
      if col >= left and col < right then tbl[#tbl + 1] = TAB end
      for _ = math.max(left, col + 1), math.min(right, col + width) - 1 do
        tbl[#tbl + 1] = SPACE
      end
      since_tab = 0
    else
      local mod = (col + extra) % sw
      local kind = SPACE
      if contains(state.stack, col) then
        kind = INDENT
        extra = extra + mod
      elseif mod == 0 then
        if col < cap then
          kind = INDENT
        else
          state.cap = true
        end
      end
      if col >= left and col < right then tbl[#tbl + 1] = kind end
      spaces = spaces + 1
      since_tab = since_tab + 1
    end
  end
  return tbl, spaces + tabs
end

local function push(state, width, whitespace_only)
  local stack, n = state.stack, 0
  for i = 1, #stack do
    if stack[i] < width then
      n = n + 1
      stack[n] = stack[i]
    end
  end
  for i = #stack, n + 1, -1 do
    stack[i] = nil
  end
  if not whitespace_only then
    stack[n + 1] = width
  end
end

-- Virtual text per row (0-based) for the rows about to be drawn.
local function compute(win, buf, toprow, botrow)
  local ts = vim.bo[buf].tabstop
  local sw = vim.bo[buf].shiftwidth
  if sw == 0 then
    sw = ts
  end
  local leftcol = api.nvim_win_call(win, vim.fn.winsaveview).leftcol
  -- Track the full width for the indent stack but store only what fits.
  -- A closing block after a blank may consult the preceding column.
  local left = math.max(0, leftcol - 1)
  local right = leftcol + api.nvim_win_get_width(win)
  local last = api.nvim_buf_line_count(buf) - 1

  -- Start from an unindented line above the view so the stack is right, and
  -- read a little past the bottom so blank lines can see the next line.
  local first = math.max(0, toprow - 300)
  local stop = math.min(last, botrow + 100)
  local all = api.nvim_buf_get_lines(buf, first, stop + 1, false)
  local s = toprow - first + 1
  while s > 1 and not (all[s] and all[s] ~= "" and leading(all[s]) == 0) do
    s = s - 1
  end
  local start = first + s - 1
  local lines = vim.list_slice(all, s)

  local state = { stack = {}, cap = false, left = left, right = right }
  local rows, prev_tbl, blank_tbl, blanks_left = {}, {}, nil, 0
  for i = 1, math.min(#lines, botrow - start + 1) do
    local line = lines[i]
    local tbl
    if line ~= "" then
      local ws = line:sub(1, leading(line))
      local width
      tbl, width = classify(ws, sw, ts, state)
      push(state, width, ws == line)
    elseif blanks_left > 0 then
      blanks_left = blanks_left - 1
      tbl = blank_tbl
    elseif i == #lines and start + i - 1 == last then
      tbl = {}
    else
      -- Use the next non-blank line's guides; one level more if it closes a block.
      local j = i + 1
      while j < #lines and lines[j] == "" do
        blanks_left = blanks_left + 1
        j = j + 1
      end
      local ws = lines[j]:sub(1, leading(lines[j]))
      local width
      tbl, width = classify(ws, sw, ts, state)
      push(state, width, false)
      if width >= left and width < right and end_reg:match_str(lines[j]) then
        local top = width - left
        local trail, trail_ws = prev_tbl[top + 1], prev_tbl[top]
        if trail then
          tbl[#tbl + 1] = trail
        elseif trail_ws then
          tbl[#tbl + 1] = trail_ws == TAB and TAB or INDENT
        end
      end
      blank_tbl = tbl
    end
    if line == "" then
      tbl = vim.list_slice(tbl, 1, #tbl)
      while #tbl > 0 and tbl[#tbl] == SPACE do
        tbl[#tbl] = nil
      end
    end
    prev_tbl = tbl

    local row = start + i - 1
    if row >= toprow and #tbl > leftcol - left then
      local vt, any = {}, false
      for k = leftcol - left + 1, #tbl do
        if tbl[k] == SPACE then
          vt[#vt + 1] = { " " }
        else
          vt[#vt + 1] = { CHAR, "IblIndent" }
          any = true
        end
      end
      rows[row] = any and vt or nil
    end
  end
  return rows
end

local drawing = {} ---@type table<integer, table<integer, table>>
local drawn_key = {} ---@type table<integer, string> what `drawing` was computed for

-- Edits ({row, old_rows, new_rows}) since the guides were last checked, per
-- buffer followed; false: followed, none.
local edits = {} ---@type table<integer, table[]|false>

local function follow(buf)
  if edits[buf] ~= nil then return end
  edits[buf] = false
  api.nvim_buf_attach(buf, false, {
    on_bytes = function(_, b, _, row, _, _, old_rows, _, _, new_rows)
      if edits[b] == nil then return true end
      edits[b] = edits[b] or {}
      table.insert(edits[b], { row, old_rows, new_rows })
    end,
    on_detach = function(_, b) edits[b] = nil end,
  })
end

local function same(a, b)
  if a == nil or b == nil then return a == b end
  if #a ~= #b then return false end
  for i = 1, #a do
    if a[i][1] ~= b[i][1] then return false end
  end
  return true
end

-- The rows (first, last) of `win` whose guides the edits changed besides the
-- lines they changed, which are drawn again anyway.
local function stale_rows(win, buf, changes)
  local old = drawing[win]
  if not old then return end
  for _, e in ipairs(changes) do
    local row, old_rows, new_rows = e[1], e[2], e[3]
    local moved = {}
    for r, vt in pairs(old) do
      if r < row then
        moved[r] = vt
      elseif r > row + old_rows then
        moved[r + new_rows - old_rows] = vt
      end
    end
    old = moved
  end
  local top, bot = vim.fn.line("w0", win) - 1, vim.fn.line("w$", win) - 1
  local now = compute(win, buf, top, bot)
  local first, last
  for r = top, bot do
    if not same(now[r], old[r]) then
      first, last = first or r, r
    end
  end
  return first, last
end

function M.setup()
  local colors = require("yeyito.colors")
  local function highlights()
    colors.set_hl(0, "IblIndent", { fg = colors.palette.cursorline, nocombine = true })
  end
  highlights()
  local group = api.nvim_create_augroup("yeyito.indent_guides", { clear = true })
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = highlights })

  api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(args)
      local win = tonumber(args.match)
      drawing[win], drawn_key[win] = nil, nil
    end,
  })

  -- A line's guides depend on the lines around it, but Neovim only redraws
  -- the lines that changed: before the screen is drawn, work out which other
  -- lines' guides an edit changed and have those drawn too, in the same
  -- frame. (Redrawing the window once it was drawn was a second frame per
  -- change, and a whole window drawn again.)
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP" }, {
    group = group,
    callback = function(args)
      local buf = args.buf
      if exclude_ft[vim.bo[buf].filetype] or exclude_bt[vim.bo[buf].buftype] then
        return
      end
      local changes = edits[buf]
      if changes == false then return end
      if changes == nil then
        -- Not followed yet: what changed is unknown.
        follow(buf)
        vim.schedule(function()
          if api.nvim_buf_is_valid(buf) then
            api.nvim__redraw({ buf = buf, valid = false })
          end
        end)
        return
      end
      edits[buf] = false
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        if api.nvim_win_get_buf(win) == buf then
          local first, last = stale_rows(win, buf, changes)
          if first then
            api.nvim__redraw({ win = win, range = { first, last + 1 }, flush = false })
          end
        end
      end
    end,
  })

  api.nvim_set_decoration_provider(ns, {
    on_win = function(_, win, buf, toprow, botrow)
      if exclude_ft[vim.bo[buf].filetype] or exclude_bt[vim.bo[buf].buftype] then
        return false
      end
      follow(buf)
      if edits[buf] then
        edits[buf] = false -- drawn with them (another buffer's edits get no TextChanged)
      end
      -- The guides only depend on the text and the view: a cursor move draws
      -- the same ones again.
      local key = ("%d:%d:%d:%d:%d:%d:%d"):format(buf, api.nvim_buf_get_changedtick(buf), toprow, botrow,
        api.nvim_win_get_width(win), api.nvim_win_call(win, vim.fn.winsaveview).leftcol,
        vim.bo[buf].tabstop * 1000 + vim.bo[buf].shiftwidth)
      if drawn_key[win] ~= key then
        drawn_key[win] = key
        drawing[win] = compute(win, buf, toprow, botrow)
      end
    end,
    on_line = function(_, win, buf, row)
      local vt = drawing[win] and drawing[win][row]
      if vt then
        api.nvim_buf_set_extmark(buf, ns, row, 0, {
          virt_text = vt,
          virt_text_pos = "overlay",
          hl_mode = "combine",
          priority = 1,
          ephemeral = true,
        })
      end
    end,
  })
end

return M
