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

    -- RESOURCE COUNTER

    if counter then
        nextSection("RESOURCE COUNTER")

        nextField("Counter", counter.status or "UNKNOWN", statusColor(counter.status))

        nextField("Total resources", counter.total or 0, C.green)

        if not minimal then
            nextField("Session resources", counter.session or 0, C.white)
        end
    end


    return rows
end

return page
