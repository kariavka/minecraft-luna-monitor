local unicode = require("unicode")
local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local C = config.colors
local widgets = {}
local ui

function widgets.bind(context)
    ui = context
end

-- SCREEN MANAGEMENT

function widgets.clear()
    ui.gpu.setBackground(C.black)
    ui.gpu.setForeground(C.white)

    ui.gpu.fill(1, 1, ui.width, ui.height, " ")

    ui.cache = {}
end

function widgets.line(y, text, fg, bg)
    if y < 1 or y > ui.height then
        return
    end

    fg = fg or C.white
    bg = bg or C.black

    text = unicode.sub(tostring(text), 1, ui.width)

    text = text .. string.rep(" ", math.max(0, ui.width - unicode.len(text)))

    local key = text .. ":" .. fg .. ":" .. bg

    if ui.cache[y] == key then
        return
    end

    ui.gpu.setBackground(bg)
    ui.gpu.setForeground(fg)
    ui.gpu.set(1, y, text)

    ui.cache[y] = key
end

function widgets.section(y, text)
    widgets.line(y, " " .. text, C.white, C.blue)
end

function widgets.field(y, label, value, color)
    if y < 1 or y > ui.height then
        return
    end

    local w = ui.width

    color = color or C.white

    value = unicode.sub(tostring(value), 1, math.max(1, w - 3))

    local valueLength = unicode.len(value)

    label = unicode.sub(tostring(label), 1, math.max(0, w - valueLength - 3))

    local labelLength = unicode.len(label)

    local text = " " .. label .. string.rep(" ", math.max(0, w - labelLength - valueLength - 2)) .. value .. " "

    local key = "FIELD:" .. text .. ":" .. color

    if ui.cache[y] == key then
        return
    end

    ui.gpu.setBackground(C.black)
    ui.gpu.setForeground(C.cyan)
    ui.gpu.set(1, y, text)

    ui.gpu.setForeground(color)
    ui.gpu.set(w - valueLength, y, value)

    ui.cache[y] = key
end

function widgets.bar(y, ratio, color, showPercent)
    if y < 1 or y > ui.height then
        return
    end

    ratio = tonumber(ratio) or 0
    ratio = core.clamp(ratio, 0, 1)

    showPercent = showPercent ~= false

    local w = ui.width
    local width = showPercent and w - 7 or w - 2
    local filled = math.floor(width * ratio)

    local percent = showPercent and string.format("%3d%%", math.floor(ratio * 100)) or ""

    local key = "BAR:" .. width .. ":" .. filled .. ":" .. percent .. ":" .. color

    if ui.cache[y] == key then
        return
    end

    ui.gpu.setBackground(C.black)
    ui.gpu.fill(1, y, w, 1, " ")

    ui.gpu.setBackground(C.dark)
    ui.gpu.fill(2, y, width, 1, " ")

    if filled > 0 then
        ui.gpu.setBackground(color)
        ui.gpu.fill(2, y, filled, 1, " ")
    end

    ui.gpu.setBackground(C.black)

    if showPercent then
        ui.gpu.setForeground(color)
        ui.gpu.set(w - 4, y, percent)
    end

    ui.cache[y] = key
end

-- FORMATTING

function widgets.countdownColor(seconds)
    if seconds == nil then
        return C.gray
    elseif seconds <= 10 then
        return C.red
    elseif seconds <= 30 then
        return C.yellow
    end

    return C.green
end

function widgets.countdownText(seconds)
    if seconds == nil then
        return "--:--"
    end

    seconds = math.max(0, math.floor(seconds))

    return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
end

function widgets.statusColor(status)
    return core.color(status or "UNKNOWN", C) or C.gray
end



-- HTOP STYLE METER

function widgets.meter(y, label, ratio, value, color)
    if y < 1 or y > ui.height then
        return
    end

    local w = ui.width

    ratio = core.clamp(tonumber(ratio) or 0, 0, 1)
    color = color or C.green

    label = unicode.sub(tostring(label), 1, 3)
    label = label .. string.rep(" ", 3 - unicode.len(label))

    value = unicode.sub(tostring(value), 1, 12)

    local valueLength = unicode.len(value)
    local width = w - valueLength - 9

    if width < 1 then
        widgets.field(y, label, value, color)
        return
    end

    local filled = math.floor(width * ratio)

    local key = table.concat({
        "METER", label, width, filled, value, color
    }, ":")

    if ui.cache[y] == key then
        return
    end

    local gpu = ui.gpu

    gpu.setBackground(C.black)
    gpu.fill(1, y, w, 1, " ")

    gpu.setForeground(C.cyan)
    gpu.set(2, y, label)

    gpu.setForeground(C.gray)
    gpu.set(6, y, "[")
    gpu.set(7 + width, y, "]")

    gpu.setForeground(C.dark)
    gpu.fill(7, y, width, 1, "|")

    if filled > 0 then
        gpu.setForeground(color)
        gpu.fill(7, y, filled, 1, "|")
    end

    gpu.setForeground(color)
    gpu.set(w - valueLength + 1, y, value)

    ui.cache[y] = key
end


-- HTOP TABLE ROW

function widgets.tableRow(y, label, status, details, color, header)
    if y < 1 or y > ui.height then
        return
    end

    local w = ui.width

    color = color or C.white
    details = tostring(details or "")

    if w < 60 then
        if header then
            widgets.line(y, " SYSTEM STATUS", C.black, C.green)
        else
            widgets.field(y, label, status, color)
        end

        return
    end

    local first = math.floor(w * 0.30)
    local second = math.floor(w * 0.25)
    local third = w - first - second

    local function cell(value, width)
        value = unicode.sub(tostring(value), 1, width - 2)

        return " " .. value .. string.rep(
            " ", width - unicode.len(value) - 1
        )
    end

    local a = cell(label, first)
    local b = cell(status, second)
    local c = cell(details, third)

    local key = table.concat({
        "TABLE", a, b, c, color, tostring(header)
    }, ":")

    if ui.cache[y] == key then
        return
    end

    local gpu = ui.gpu

    if header then
        gpu.setBackground(C.green)
        gpu.setForeground(C.black)
        gpu.set(1, y, a .. b .. c)
    else
        gpu.setBackground(C.black)

        gpu.setForeground(C.cyan)
        gpu.set(1, y, a)

        gpu.setForeground(color)
        gpu.set(first + 1, y, b)

        gpu.setForeground(C.white)
        gpu.set(first + second + 1, y, c)
    end

    ui.cache[y] = key
end

return widgets
