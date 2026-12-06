local component = require("component")
local term = require("term")
local unicode = require("unicode")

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
    started = core.now(),
    offset = 0,
    maxOffset = 0
}

-- SCREEN MANAGEMENT

local function clear()
    ui.gpu.setBackground(C.black)
    ui.gpu.setForeground(C.white)

    ui.gpu.fill(1, 1, ui.width, ui.height, " ")

    ui.cache = {}
end

local function line(y, text, fg, bg)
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

local function section(y, text)
    line(y, " " .. text, C.white, C.blue)
end

local function field(y, label, value, color)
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

local function bar(y, ratio, color, showPercent)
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

    seconds = math.max(0, math.floor(seconds))

    return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function statusColor(status)
    return core.color(status or "UNKNOWN", C) or C.gray
end

-- INITIALIZATION

function ui.init(modules, storage)
    ui.modules = modules or {}
    ui.storage = storage
    ui.gpu = component.gpu
    ui.started = core.now()

    ui.offset = 0
    ui.maxOffset = 0

    ui.width, ui.height = ui.gpu.getResolution()

    clear()

    return true
end

-- SCROLLING

function ui.scroll(direction, step)
    step = step or math.max(1, ui.height - 4)

    ui.offset = core.clamp(
        ui.offset + direction * step,
        0,
        ui.maxOffset
    )
end

-- DASHBOARD

function ui.update(now)
    now = now or core.now()

    local w, h = ui.gpu.getResolution()

    if w ~= ui.width or h ~= ui.height then
        ui.width = w
        ui.height = h
        clear()
    end

    if w < 32 or h < 16 then
        line(1, config.system.name, C.cyan)
        line(3, "Screen too small", C.red)
        line(4, "Minimum: 32 x 16", C.yellow)
        line(h, " F6 Setup | F10 Quit", C.white, C.blue)
        return false
    end

    local energy = ui.modules.energy
    local oxygen = ui.modules.oxygen
    local mining = ui.modules.mining
    local counter = ui.modules.counter
    local alarms = ui.modules.alarms

    local compact = h < 28
    local minimal = h < 24

    local rows = {}
    local sectionNumber = 0

    local function nextLine(text, fg, bg)
        rows[#rows + 1] = {
            kind = "line",
            text = text,
            fg = fg,
            bg = bg
        }
    end

    local function nextSection(text)
        sectionNumber = sectionNumber + 1

        rows[#rows + 1] = {
            kind = "section",
            text = string.format("%02d / %s", sectionNumber, text)
        }
    end

    local function nextField(label, value, color)
        rows[#rows + 1] = {
            kind = "field",
            label = label,
            value = value,
            color = color
        }
    end

    local function nextBar(ratio, color, showPercent)
        rows[#rows + 1] = {
            kind = "bar",
            ratio = ratio,
            color = color,
            showPercent = showPercent
        }
    end

    -- FIXED HEADER

    local heading = " " .. config.system.name .. " | BASE CONTROL SYSTEM"

    local version = "v" .. config.system.version .. " "

    heading = unicode.sub(heading, 1, math.max(1, w - unicode.len(version) - 1))

    line(1, heading .. string.rep(" ", math.max(1, w - unicode.len(heading) - unicode.len(version))) .. version,
        C.black, C.cyan)

    local systemStatus = "MONITORING"
    local systemColor = C.cyan

    if alarms then
        systemStatus = alarms.status or "UNKNOWN"

        systemColor = alarms.getColor()

    elseif not energy and not oxygen and not mining and not counter then

        systemStatus = "STANDBY"
    end

    field(2, "DIM " .. tostring(config.system.dimension), systemStatus, systemColor)

    -- ENERGY

    if energy then
        nextSection("ENERGY")

        local energyColor = statusColor(energy.status)
        local percent = tonumber(energy.percent) or 0

        nextField("Energy reserves", energy.online and string.format("%.2f%%", percent) or energy.status or "UNKNOWN",
            energyColor)

        if not minimal then
            nextBar(energy.online and percent / 100 or 0, energyColor, false)
        end

        local stored = tonumber(energy.stored) or 0
        local capacity = tonumber(energy.capacity) or 0

        local label = "Stored / Max"
        local value = "--"

        if energy.online then
            value = core.number(stored) .. " / " .. core.number(capacity) .. " RF"

            local available = w - unicode.len(label) - 3

            if unicode.len(value) > available then
                local scale = 1
                local unit = "RF"
                local maximum = math.max(stored, capacity)

                if maximum >= 1e12 then
                    scale = 1e12
                    unit = "TRF"
                elseif maximum >= 1e9 then
                    scale = 1e9
                    unit = "GRF"
                elseif maximum >= 1e6 then
                    scale = 1e6
                    unit = "MRF"
                elseif maximum >= 1e3 then
                    scale = 1e3
                    unit = "kRF"
                end

                for decimals = 2, 0, -1 do
                    local format = "%." .. decimals .. "f"

                    value = string.format(format, stored / scale) .. " / " .. string.format(format, capacity / scale) ..
                                " " .. unit

                    if unicode.len(value) <= available then
                        break
                    end
                end
            end
        end

        nextField(label, value, energy.online and energyColor or C.gray)

        if not compact then
            nextField("Net energy flow",
                energy.online and energy.flow ~= nil and core.number(energy.flow) .. " RF/s" or "--",
                (not energy.online or energy.flow == nil) and C.gray or energy.flow < 0 and C.yellow or C.green)
        end
    end

    -- LIFE SUPPORT

    if oxygen then
        nextSection("LIFE SUPPORT")

        local detected = {}

        for _, sensor in ipairs(oxygen.sensors or {}) do
            detected[sensor.id] = sensor
        end

        local safe = 0
        local total = #(config.oxygen or {})

        for _, room in ipairs(config.oxygen or {}) do
            local sensor = detected[room.id]

            local status = sensor and sensor.status or "OFFLINE"

            if oxygen.status == "ERROR" then
                status = "UNKNOWN"
            end

            if status == "ONLINE" then
                safe = safe + 1
            end

            nextField(room.name, status, statusColor(status))
        end

        if not minimal then
            nextField("Atmosphere", safe .. "/" .. total .. " SAFE",
                total == 0 and C.gray or safe == total and C.green or C.red)
        end
    end

    -- MINING CONTROL

    if mining then
        nextSection("MINING CONTROL")

        nextField("Automation", mining.status or "UNKNOWN", statusColor(mining.status))

        local countdown = mining.getCountdown(now)

        local timerColor = countdownColor(countdown)

        local timerText = countdownText(countdown)

        if mining.status == "RESETTING" then
            timerText = "RESETTING"
            timerColor = C.yellow
        end

        nextField("Next reset", timerText, timerColor)

        if not minimal then
            nextBar(mining.getProgress(now), timerColor)
        end
    end

    -- RESOURCE COUNTER

    if counter then
        nextSection("RESOURCE COUNTER")

        nextField("Counter", counter.status or "UNKNOWN", statusColor(counter.status))

        nextField("Total resources", counter.total or 0, C.green)

        if not minimal then
            nextField("Session resources", counter.session or 0, C.white)
        end
    end

    -- SYSTEM

    if not minimal then
        nextSection("SYSTEM")
    end

    if alarms then
        nextField("Online: " .. (alarms.online or 0) .. "/" .. (alarms.components or 0),
            "Alarms: " .. (alarms.total or 0), alarms.getColor())
    else
        nextField("Alarm system", "DISABLED", C.gray)
    end

    if ui.storage and not ui.storage.ready then

        nextField("Data storage", "ERROR", C.red)
    end

    if not compact then
        nextField("Uptime", core.duration(now - ui.started), C.white)
    end

    -- ACTIVE ALARMS

    if alarms and (alarms.total or 0) > 0 then
        nextSection("ACTIVE ALARMS")

        for _, alarm in ipairs(alarms.active or {}) do
            local color = alarm.level == "CRITICAL" and C.red or alarm.level == "DEGRADED" and C.orange or C.yellow

            nextLine(" " .. alarm.source .. ": " .. alarm.message, color)
        end
    end

    -- EVENT LOG

    if config.modules.logging and ui.storage then
        nextSection("EVENT LOG")

        for _, entry in ipairs(ui.storage.logs or {}) do
            nextLine(" " .. tostring(entry.time) .. " " .. tostring(entry.message), entry.color or C.white)
        end
    end

    -- SCROLLABLE CONTENT

    local visibleRows = h - 4

    ui.maxOffset = math.max(0, #rows - visibleRows)

    ui.offset = core.clamp(ui.offset, 0, ui.maxOffset)

    for i = 1, visibleRows do
        local row = rows[ui.offset + i]
        local y = i + 2

        if not row then
            line(y, "", C.gray)

        elseif row.kind == "section" then
            section(y, row.text)

        elseif row.kind == "field" then
            field(y, row.label, row.value, row.color)

        elseif row.kind == "bar" then
            bar(y, row.ratio, row.color, row.showPercent)

        else
            line(y, row.text, row.fg, row.bg)
        end
    end

    -- SCROLL INDICATOR

    if ui.maxOffset > 0 then
        field(h - 1, "Scroll: W/S",
            string.format("%d-%d/%d", ui.offset + 1, math.min(ui.offset + visibleRows, #rows), #rows), C.gray)
    else
        line(h - 1, "", C.gray)
    end

    -- FIXED FOOTER

    local footer

    if mining then
        if w >= 64 then
            footer = " F2 Start F3 Stop F4 Reset" .. " F5 Pause F6 Setup F10 Quit"
        else
            footer = " F2-5 Miner F6 Setup F10 Quit"
        end
    else
        footer = " F6 Setup | F10 Quit"
    end

    line(h, footer, C.white, C.blue)

    return true
end

-- SHUTDOWN

function ui.shutdown()
    if ui.gpu then
        ui.gpu.setBackground(C.black)
        ui.gpu.setForeground(C.white)
        term.clear()
    end

    ui.cache = {}
    ui.offset = 0
    ui.maxOffset = 0
end

return ui
