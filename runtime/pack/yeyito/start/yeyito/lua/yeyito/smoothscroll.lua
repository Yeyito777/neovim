-- Smooth scrolling in st, the way the Exocortex TUI does it: st's
-- app-driven smooth scrolling (mode 2032, ~/Config/st
-- docs/app-smooth-scroll.md). When a window's view scrolls, its rows are drawn
-- where they were and glide into place over 100 ms, timed by st at the
-- display's refresh rate; inputs mid-glide add up.
--
-- Both sides now live in C: drawscreen.c (win_update / win_scroll_lines_glide)
-- marks view scrolls directly before emitting grid_scroll, and tui.c (glide_*)
-- turns mode 2032 on when st supports it and glides those scrolls. Doing the
-- marking in win_update instead of a WinScrolled autocmd avoids missed glides
-- in visual mode, incsearch, recursive redraws, and multi-frame flushes. The
-- file sidebar only glides with g:yeyito_sidebar_smooth_scroll (off by
-- default, options.lua).
local M = {}

local api = vim.api

-- A closed float never reaches win_update() again. Its old rectangle would
-- stay fixed until the glide ends, with the newly uncovered text in it.
local function closing(args)
  local win = tonumber(args.match)
  if not win or not api.nvim_win_is_valid(win) or api.nvim_win_get_tabpage(win) ~= api.nvim_get_current_tabpage() then
    return
  end
  local cfg = api.nvim_win_get_config(win)
  if cfg.relative == "" or cfg.hide then
    return
  end
  local pos = api.nvim_win_get_position(win)
  local top, left = pos[1], pos[2]
  local bot, right = top + cfg.height, left + cfg.width
  -- The position includes the border, the size excludes it.
  if type(cfg.border) == "table" then
    local function edge(i)
      local char = cfg.border[i]
      if type(char) == "table" then char = char[1] end
      return char ~= "" and 1 or 0
    end
    bot = bot + edge(2) + edge(6)
    right = right + edge(4) + edge(8)
  end
  api.nvim_ui_send(("\27_nvim-glide-snap;%d;%d;%d;%d\27\\"):format(top, bot, left, right))
end

function M.setup()
  api.nvim_create_autocmd("WinClosed", {
    group = api.nvim_create_augroup("yeyito.smoothscroll", { clear = true }),
    callback = closing,
  })
end

return M
