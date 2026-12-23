-- Custom Hyprland layouts for the Tiling Presets plugin. Loaded by bin/tiling-preset (live, through
-- hyprctl eval) and by the per-workspace files it saves, so it is safe to load more than once.
--
-- tp_tiles: rows (or columns) of the sizes a preset lists, e.g. 25 / 50 / 25 from top to bottom.
-- Windows fill the tiles in the order they were opened. With fewer windows than tiles the tiles
-- that are used share the whole area in the same proportions; with more, the extra windows share
-- the last tile, side by side (one above the other for columns).
--
-- tp_widescreen: three columns (side / middle / side, e.g. 20 / 60 / 20). The first window opens
-- in the middle column, leaving both sides blank until more windows are opened; further windows
-- fill the right then left side columns and stack vertically within them.
--
-- The sizes are per workspace: TilingPresets.set("21", { axis = "y", tiles = { 25, 50, 25 } }),
-- or TilingPresets.set("21", { ratio = 0.6 }), or live with a layout message.
local existing = _G.TilingPresets ~= nil
local M = _G.TilingPresets or { state = {} }
_G.TilingPresets = M
M._registered = M._registered or (existing and { tp_tiles = true } or {})

local DEFAULT_TILES = { 25, 50, 25 }
local DEFAULT_WIDESCREEN_RATIO = 0.6

local function clamp(v, lo, hi)
  if v < lo then
    return lo
  end
  if v > hi then
    return hi
  end
  return v
end

function M.set(workspace, opts)
  local key = tostring(workspace)
  M.state[key] = M.state[key] or {}
  for name, value in pairs(opts) do
    M.state[key][name] = value
  end
end

local function workspace_key(ctx)
  for _, target in ipairs(ctx.targets) do
    local window = target.window
    if window and window.workspace then
      return tostring(window.workspace.id)
    end
  end
end

if not M._registered.tp_tiles then
  M._registered.tp_tiles = true
  hl.layout.register("tp_tiles", {
    recalculate = function(ctx)
      local count = #ctx.targets
      if count == 0 then
        return
      end

      local key = workspace_key(ctx)
      local state = (key and M.state[key]) or {}
      local sizes = state.tiles or DEFAULT_TILES
      local vertical = (state.axis or "y") == "y"
      local area = ctx.area

      local used = math.min(count, #sizes)
      local total = 0
      for i = 1, used do
        total = total + sizes[i]
      end

      local span = vertical and area.h or area.w
      local at = vertical and area.y or area.x

      for i = 1, used do
        local length = span * sizes[i] / total
        local box = vertical and { x = area.x, y = at, w = area.w, h = length }
          or { x = at, y = area.y, w = length, h = area.h }

        if i < used then
          ctx.targets[i]:place(box)
        else
          -- the last tile in use takes every window that has no tile of its own
          local rest = count - i + 1
          for j = 0, rest - 1 do
            ctx.targets[i + j]:place(vertical
              and { x = box.x + box.w * j / rest, y = box.y, w = box.w / rest, h = box.h }
              or { x = box.x, y = box.y + box.h * j / rest, w = box.w, h = box.h / rest })
          end
        end

        at = at + length
      end
    end,

    layout_msg = function(ctx, msg)
      local axis, list = msg:match("^set%s+([xy])%s+([%d,%.]+)")
      local key = workspace_key(ctx)

      if axis and key then
        local tiles = {}
        for number in list:gmatch("[^,]+") do
          table.insert(tiles, tonumber(number) or 0)
        end
        if #tiles > 0 then
          M.set(key, { axis = axis, tiles = tiles })
          return true
        end
      end

      return "tp_tiles: expected  set <x|y> <size,size,...>"
    end,
  })
end

if not M._registered.tp_widescreen then
  M._registered.tp_widescreen = true
  hl.layout.register("tp_widescreen", {
    recalculate = function(ctx)
      local count = #ctx.targets
      if count == 0 then
        return
      end

      local key = workspace_key(ctx)
      local state = (key and M.state[key]) or {}
      local ratio = clamp(tonumber(state.ratio) or DEFAULT_WIDESCREEN_RATIO, 0.1, 0.9)
      local area = ctx.area

      local mid_w = area.w * ratio
      local side_w = (area.w - mid_w) / 2

      -- First window always sits in the middle column, leaving sides blank until more open.
      ctx.targets[1]:place({
        x = area.x + side_w,
        y = area.y,
        w = mid_w,
        h = area.h,
      })

      if count == 1 then
        return
      end

      local right_targets = {}
      local left_targets = {}
      for i = 2, count do
        if (i % 2) == 0 then
          table.insert(right_targets, ctx.targets[i])
        else
          table.insert(left_targets, ctx.targets[i])
        end
      end

      local function place_column(targets, col_x)
        local n = #targets
        if n == 0 then
          return
        end
        local h = area.h / n
        for i = 1, n do
          targets[i]:place({
            x = col_x,
            y = area.y + h * (i - 1),
            w = side_w,
            h = h,
          })
        end
      end

      place_column(right_targets, area.x + side_w + mid_w)
      place_column(left_targets, area.x)
    end,

    layout_msg = function(ctx, msg)
      local r = msg:match("^ratio%s+([%d%.]+)")
      local key = workspace_key(ctx)
      if r and key then
        local val = tonumber(r)
        if val then
          M.set(key, { ratio = clamp(val, 0.1, 0.9) })
          return true
        end
      end

      return "tp_widescreen: expected  ratio <0.1..0.9>"
    end,
  })
end

return M
