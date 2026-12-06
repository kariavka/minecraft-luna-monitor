local unicode = require("unicode")
local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")
local widgets = dofile("/home/luna/ui_widgets.lua")

local C = config.colors
local page = {}

local statusColor = widgets.statusColor
local countdownColor = widgets.countdownColor
local countdownText = widgets.countdownText

function page.build(ctx)
    local w = ctx.width
    local h = ctx.height
    local now = ctx.now

    local ui = ctx
    local energy = ctx.modules.energy
    local oxygen = ctx.modules.oxygen
    local mining = ctx.modules.mining
    local counter = ctx.modules.counter
    local alarms = ctx.modules.alarms

    local compact = false
    local minimal = false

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


    return rows
end

return page
