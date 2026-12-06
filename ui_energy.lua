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


    return rows
end

return page
