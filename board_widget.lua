local Blitbuffer    = require("ffi/blitbuffer")
local Font          = require("ui/font")
local Geom          = require("ui/geometry")
local GestureRange  = require("ui/gesturerange")
local RenderText    = require("ui/rendertext")
local UIManager     = require("ui/uimanager")

local gw_module        = require("grid_widget_base")
local GridWidgetBase   = gw_module.GridWidgetBase
local drawLine         = gw_module.drawLine
local drawDiagonalLine = gw_module.drawDiagonalLine

local NonogramBoardWidget = GridWidgetBase:extend{
    board      = nil,
    size_ratio = 0.70,
    max_width  = nil,   -- pixel budget for clues + grid (nil = size_ratio)
    max_height = nil,
}

function NonogramBoardWidget:init()
    local n = self.board.n
    self.cols = n
    self.rows = n
    GridWidgetBase.init(self)

    local max_row_clue_len = 0
    for r = 1, n do
        local l = #self.board.row_clues[r]
        if l > max_row_clue_len then max_row_clue_len = l end
    end
    local max_col_clue_len = 0
    for c = 1, n do
        local l = #self.board.col_clues[c]
        if l > max_col_clue_len then max_col_clue_len = l end
    end

    -- Each clue takes one cell-sized slot, so clues + grid span
    -- (n + longest row clue) cells across and (n + longest column clue)
    -- down. Given a budget, pick the one cell size that fits both ways;
    -- without one, keep the base's size_ratio sizing of the grid.
    local cell = math.min(self.cell_w, self.cell_h)
    if self.max_width or self.max_height then
        cell = math.huge
        if self.max_width then
            cell = math.min(cell, self.max_width / (n + max_row_clue_len))
        end
        if self.max_height then
            cell = math.min(cell, self.max_height / (n + max_col_clue_len))
        end
    end
    cell = math.max(8, math.floor(cell))
    -- The zoomed copy (common/board_zoom.lua) gets its cell size, and keeps
    -- the clue strips as thin as on screen: clue_slot is the depth of one
    -- clue across its strip (the cell size by default).
    if self.cell_size then cell = self.cell_size end
    local slot = self.clue_slot or cell
    self.clue_slot = slot
    self.size      = cell * n
    self.cell_w    = cell
    self.cell_h    = cell
    self.cell_w_px = cell
    self.cell_h_px = cell

    self.clue_w = max_row_clue_len * slot
    self.clue_h = max_col_clue_len * slot

    local total_w = self.clue_w + self.size
    local total_h = self.clue_h + self.size
    self.dimen      = Geom:new{ w = total_w, h = total_h }
    self.paint_rect = Geom:new{ x = 0, y = 0, w = total_w, h = total_h }

    self.grid_ox = self.clue_w
    self.grid_oy = self.clue_h

    -- Largest clue font whose widest number fits its slot. Measured with an
    -- unbounded width (sizeUtf8Text truncates at its width argument, which
    -- would make the width test always pass); ink height is y_top + y_bottom.
    local sample = tostring(n):gsub("%d", "8")
    local lo, hi, best = 6, math.max(6, slot), 6
    while lo <= hi do
        local mid  = math.floor((lo + hi) / 2)
        local m    = RenderText:sizeUtf8Text(0, math.huge, Font:getFace("cfont", mid), sample, true, false)
        if m.x <= slot * 0.8 and (m.y_top + m.y_bottom) <= slot * 0.6 then
            best, lo = mid, mid + 1
        else
            hi = mid - 1
        end
    end
    self.clue_face = Font:getFace("cfont", best)

    self.ges_events = {
        Tap = {
            GestureRange:new{
                ges   = "tap",
                range = function() return self.paint_rect end,
            }
        },
        HoldRelease = {
            GestureRange:new{
                ges   = "hold_release",
                range = function() return self.paint_rect end,
            }
        },
    }
end

function NonogramBoardWidget:getCellFromPoint(x, y)
    local local_x = x - self.paint_rect.x - self.grid_ox
    local local_y = y - self.paint_rect.y - self.grid_oy
    if local_x < 0 or local_y < 0 then return nil end
    local col = math.min(self.cols, math.floor(local_x / self.cell_w) + 1)
    local row = math.min(self.rows, math.floor(local_y / self.cell_h) + 1)
    if row < 1 or col < 1 then return nil end
    return row, col
end

function NonogramBoardWidget:onTap(_, ges)
    if not (ges and ges.pos) then return false end
    local row, col = self:getCellFromPoint(ges.pos.x, ges.pos.y)
    if not row then return false end
    if self.onCellAction then self.onCellAction(row, col, false) end
    return true
end

function NonogramBoardWidget:onHoldRelease(_, ges)
    if not (ges and ges.pos) then return false end
    local row, col = self:getCellFromPoint(ges.pos.x, ges.pos.y)
    if not row then return false end
    if self.onCellAction then self.onCellAction(row, col, true) end
    return true
end

function NonogramBoardWidget:refresh()
    local rect = self.paint_rect
    UIManager:setDirty(self, function()
        return "ui", Geom:new{ x = rect.x, y = rect.y, w = rect.w, h = rect.h }
    end)
end

function NonogramBoardWidget:paintTo(bb, x, y)
    if not self.board then return end

    self.paint_rect = Geom:new{ x = x, y = y, w = self.dimen.w, h = self.dimen.h }

    local n      = self.board.n
    local cw     = self.cell_w
    local ch     = self.cell_h
    local sl     = self.clue_slot or cw
    local ox     = x + self.grid_ox
    local oy     = y + self.grid_oy
    local gsize  = self.size

    bb:paintRect(x, y, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)

    local clue_bg = Blitbuffer.COLOR_GRAY_E
    bb:paintRect(x, y, self.clue_w, self.clue_h, clue_bg)
    bb:paintRect(x, y + self.clue_h, self.clue_w, gsize, clue_bg)
    bb:paintRect(x + self.clue_w, y, gsize, self.clue_h, clue_bg)

    local face      = self.clue_face
    local text_color = Blitbuffer.COLOR_BLACK

    for c = 1, n do
        local clue = self.board.col_clues[c]
        local num  = #clue
        local col_x = ox + math.floor((c - 1) * cw)
        for i = 1, num do
            local slot_from_bottom = num - i
            local slot_y = y + self.clue_h - math.floor((slot_from_bottom + 1) * sl)
            if slot_y < y then slot_y = y end
            local cell_cx = col_x + math.floor(cw / 2)
            local cell_cy = slot_y + math.floor(sl / 2)
            local txt = tostring(clue[i])
            local m = RenderText:sizeUtf8Text(0, math.huge, face, txt, true, false)
            local tx = cell_cx - math.floor(m.x / 2)
            local ty = cell_cy + math.floor((m.y_top - m.y_bottom) / 2)
            RenderText:renderUtf8Text(bb, tx, ty, face, txt, true, false, text_color)
        end
    end

    for r = 1, n do
        local clue = self.board.row_clues[r]
        local num  = #clue
        local row_y = oy + math.floor((r - 1) * ch)
        for i = 1, num do
            local slot_from_right = num - i
            local slot_x = x + self.clue_w - math.floor((slot_from_right + 1) * sl)
            if slot_x < x then slot_x = x end
            local cell_cx = slot_x + math.floor(sl / 2)
            local cell_cy = row_y + math.floor(ch / 2)
            local txt = tostring(clue[i])
            local m = RenderText:sizeUtf8Text(0, math.huge, face, txt, true, false)
            local tx = cell_cx - math.floor(m.x / 2)
            local ty = cell_cy + math.floor((m.y_top - m.y_bottom) / 2)
            RenderText:renderUtf8Text(bb, tx, ty, face, txt, true, false, text_color)
        end
    end

    for r = 1, n do
        for c = 1, n do
            local cx = ox + math.floor((c - 1) * cw)
            local cy = oy + math.floor((r - 1) * ch)
            local cew = math.ceil(cw)
            local ceh = math.ceil(ch)
            local state = self.board.user[r][c]

            if state == 1 then
                bb:paintRect(cx, cy, cew, ceh, Blitbuffer.COLOR_BLACK)
            else
                bb:paintRect(cx, cy, cew, ceh, Blitbuffer.COLOR_WHITE)
                if state == -1 then
                    local pad = math.max(2, math.floor(math.min(cew, ceh) / 8))
                    local dlen = math.max(0, math.floor(math.min(cew, ceh) - pad * 2))
                    local thick = math.max(1, math.floor(math.min(cew, ceh) / 12))
                    drawDiagonalLine(bb, cx + pad, cy + pad,        dlen, 1,  1, Blitbuffer.COLOR_BLACK, thick)
                    drawDiagonalLine(bb, cx + pad, cy + ceh - pad,  dlen, 1, -1, Blitbuffer.COLOR_BLACK, thick)
                end
            end

            if self.board.wrong_marks[r][c] then
                local dot = math.max(2, math.floor(math.min(cew, ceh) / 6))
                local pad = math.max(1, math.floor(math.min(cew, ceh) / 10))
                bb:paintRect(cx + cew - pad - dot, cy + pad, dot, dot, Blitbuffer.COLOR_GRAY_4)
            end
        end
    end

    local thin_line = self:lineWidth(1)
    local thick_line = self:lineWidth(math.max(2, math.floor(math.min(cw, ch) / 10)))

    for i = 0, n do
        local lw = (i == 0 or i == n) and thick_line or thin_line
        -- Clamp so the closing lines are drawn inside the widget, not past it.
        local px = ox + math.min(math.floor(i * cw), gsize - lw)
        local py = oy + math.min(math.floor(i * ch), gsize - lw)
        drawLine(bb, px, oy, lw, gsize, Blitbuffer.COLOR_BLACK)
        drawLine(bb, ox, py, gsize, lw, Blitbuffer.COLOR_BLACK)
    end

    local bthick = thick_line
    drawLine(bb, x,                   y,                    bthick, self.dimen.h, Blitbuffer.COLOR_BLACK)
    drawLine(bb, x + self.dimen.w - bthick, y,              bthick, self.dimen.h, Blitbuffer.COLOR_BLACK)
    drawLine(bb, x,                   y,                    self.dimen.w, bthick, Blitbuffer.COLOR_BLACK)
    drawLine(bb, x,                   y + self.dimen.h - bthick, self.dimen.w, bthick, Blitbuffer.COLOR_BLACK)
end

return NonogramBoardWidget
