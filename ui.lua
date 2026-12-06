
local component = require("component")
local term = require("term")

local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local C = config.colors

local ui = {
    gpu = nil,
    width = 0,
    height = 0,
    cache = {},
    modules = nil,
    storage = nil,
    started = core.now()
}

local function clear()
    ui.gpu.setBackground(C.black)
    ui.gpu.setForeground(C.white)

    ui.gpu.fill(
        1, 1, ui.width, ui.height, " "
    )

    ui.cache = {}
end

local function line(y, text, fg, bg)
    if y < 1 or y > ui.height then
        return
    end

    fg = fg or C.white
    bg = bg or C.black

    text = tostring(text):sub(1, ui.width)

    text = text .. string.rep(
        " ", ui.width - #text
    )

    local key =
        text .. ":" .. fg .. ":" .. bg

    if ui.cache[y] == key then
        return
    end

    ui.gpu.setBackground(bg)
    ui.gpu.setForeground(fg)
    ui.gpu.set(1, y, text)

    ui.cache[y] = key
end

local function section(y, text)
    line(y, " " .. text, C.white, C.blue)
end

local function field(y, label, value, color)
    if y < 1 or y > ui.height then
        return
    end

    local w = ui.width

    color = color or C.white
    value = tostring(value)

    value = value:sub(
        1, math.max(1, w - 3)
    )

    label = tostring(label):sub(
        1, math.max(0, w - #value - 3)
    )

    local text = " " .. label
        .. string.rep(
            " ", w - #label - #value - 2
        )
        .. value .. " "

    local key =
        "FIELD:" .. text .. ":" .. color

    if ui.cache[y] == key then
        return
    end

    ui.gpu.setBackground(C.black)
    ui.gpu.setForeground(C.cyan)
    ui.gpu.set(1, y, text)

    ui.gpu.setForeground(color)
    ui.gpu.set(w - #value, y, value)

    ui.cache[y] = key
end

local function bar(y, ratio, color)
    if y < 1 or y > ui.height then
        return
    end

    ratio = core.clamp(ratio, 0, 1)

    local w = ui.width
    local width = w - 7
    local filled = math.floor(width * ratio)

    local percent = string.format(
        "%3d%%", math.floor(ratio * 100)
    )

    local key = "BAR:"
        .. filled .. ":" .. percent
        .. ":" .. color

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
    ui.gpu.setForeground(color)
    ui.gpu.set(w - 4, y, percent)

    ui.cache[y] = key
end

local function countdownColor(seconds)
    if seconds == nil then
        return C.gray
    elseif seconds <= 10 then
        return C.red
    elseif seconds <= 30 then
        return C.yellow
    end

    return C.green
end

local function countdownText(seconds)
    if seconds == nil then
        return "--:--"
    end

    return string.format(
        "%02d:%02d",
        math.floor(seconds / 60),
        seconds % 60
    )
end

function ui.init(modules, storage)
    ui.modules = modules
    ui.storage = storage
    ui.gpu = component.gpu
    ui.started = core.now()

    ui.width, ui.height =
        ui.gpu.getResolution()

    clear()

    return true
end

function ui.update(now)
    now = now or core.now()

    local w, h = ui.gpu.getResolution()

    if w ~= ui.width or h ~= ui.height then
        ui.width = w
        ui.height = h
        clear()
    end

    if w < 32 or h < 16 then
        line(1, "LUNA-01", C.cyan)
        line(3, "Screen too small", C.red)
        line(4, "Minimum: 32 x 16", C.yellow)
        return false
    end

    local energy = ui.modules.energy
    local oxygen = ui.modules.oxygen
    local mining = ui.modules.mining
    local counter = ui.modules.counter
    local alarms = ui.modules.alarms

    local compact = h < 28
    local minimal = h < 24
    local y = 1

    local function nextLine(text, fg, bg)
        if y < h then
            line(y, text, fg, bg)
        end
        y = y + 1
    end

    local function nextSection(text)
        if y < h then
            section(y, text)
        end
        y = y + 1
    end

    local function nextField(label, value, color)
        if y < h then
            field(y, label, value, color)
        end
        y = y + 1
    end

    local function nextBar(ratio, color)
        if y < h then
            bar(y, ratio, color)
        end
        y = y + 1
    end

    -- HEADER

    local heading = " LUNA-01 | BASE CONTROL SYSTEM"
    local version = "v" .. config.system.version .. " "

    nextLine(
        heading .. string.rep(
            " ",
            math.max(1, w - #heading - #version)
        ) .. version,
        C.black,
        C.cyan
    )

    nextField(
        "MOON / DIM -28",
        alarms.status,
        alarms.getColor()
    )

    -- ENERGY

    nextSection("01 / ENERGY")

    local energyColor =
        core.color(energy.status, C)

    nextField(
        "Energy reserves",
        energy.online
            and string.format(
                "%.2f%%", energy.percent
            )
            or energy.status,
        energyColor
    )

    if not minimal then
        nextBar(
            energy.online
                and energy.percent / 100 or 0,
            energyColor
        )
    end

    if not compact then
        nextField(
            "Stored / Capacity",
            energy.online
                and core.number(energy.stored)
                    .. "RF / "
                    .. core.number(energy.capacity)
                    .. "RF"
                or "--",
            C.white
        )

        nextField(
            "Net energy flow",
            energy.flow ~= nil
                and core.number(energy.flow)
                    .. "RF/s"
                or "--",
            energy.flow == nil and C.gray
                or energy.flow < 0 and C.yellow
                or C.green
        )
    end

    -- LIFE SUPPORT

    nextSection("02 / LIFE SUPPORT")

    for _, sensor in ipairs(oxygen.sensors) do
        nextField(
            sensor.name,
            sensor.status,
            core.color(sensor.status, C)
        )
    end

    if not minimal then
        nextField(
            "Atmosphere",
            oxygen.safe .. "/"
                .. oxygen.total .. " SAFE",
            oxygen.safe == oxygen.total
                and C.green or C.red
        )
    end

    -- MINING

    nextSection("03 / MINING CONTROL")

    nextField(
        "Automation",
        mining.status,
        core.color(mining.status, C)
    )

    local countdown = mining.getCountdown(now)
    local timerColor = countdownColor(countdown)
    local timerText = countdownText(countdown)

    if mining.status == "RESETTING" then
        timerText = "RESETTING"
        timerColor = C.yellow
    end

    nextField(
        "Next reset",
        timerText,
        timerColor
    )

    if not minimal then
        nextBar(
            mining.getProgress(now),
            timerColor
        )
    end

    if not compact then
        nextField(
            "Meteor counter",
            counter.status,
            core.color(counter.status, C)
        )
    end

    nextField(
        "Total meteors",
        counter.total,
        C.green
    )

    if not minimal then
        nextField(
            "Session meteors",
            counter.session,
            C.white
        )
    end

    -- SYSTEM

    if not minimal then
        nextSection("04 / SYSTEM")
    end

    nextField(
        "Online: " .. alarms.online
            .. "/" .. alarms.components,
        "Alarms: " .. alarms.total,
        alarms.getColor()
    )

    if not compact then
        nextField(
            "Uptime",
            core.duration(now - ui.started),
            C.white
        )
    end

    -- ACTIVE ALARMS

    if alarms.total > 0 and y < h then
        nextSection("ACTIVE ALARMS")

        for _, alarm in ipairs(alarms.active) do
            if y >= h then
                break
            end

            local color =
                alarm.level == "CRITICAL"
                    and C.red
                or alarm.level == "DEGRADED"
                    and C.orange
                or C.yellow

            nextLine(
                " " .. alarm.source
                    .. ": " .. alarm.message,
                color
            )
        end
    end

    -- EVENT LOG

    if y < h - 1 then
        nextSection("05 / EVENT LOG")

        for _, entry in ipairs(ui.storage.logs) do
            if y >= h then
                break
            end

            nextLine(
                " " .. entry.time
                    .. " " .. entry.message,
                entry.color
            )
        end
    end

    -- CLEAR UNUSED ROWS

    while y < h do
        nextLine("", C.gray)
    end

    -- FOOTER

    if w >= 60 then
        line(
            h,
            " F2 Start F3 Stop F4 Reset"
                .. " F5 Pause F10 Quit",
            C.white,
            C.blue
        )
    else
        line(
            h,
            " F2/F3/F4/F5 | F10 Quit",
            C.white,
            C.blue
        )
    end

    return true
end

function ui.shutdown()
    if ui.gpu then
        ui.gpu.setBackground(C.black)
        ui.gpu.setForeground(C.white)
        term.clear()
    end

    ui.cache = {}
end

return ui