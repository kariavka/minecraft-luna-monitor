local computer = require("computer")
local filesystem = require("filesystem")

local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local C = config.colors
local page = {}

local function usageColor(ratio)
    if ratio >= 0.90 then
        return C.red
    elseif ratio >= 0.75 then
        return C.yellow
    end

    return C.green
end

local function statusColor(status)
    return core.color(status or "UNKNOWN", C) or C.gray
end

local function diskUsage()
    local ok, used, total = pcall(function()
        local disk = filesystem.get("/")

        return disk.spaceUsed(), disk.spaceTotal()
    end)

    if ok and type(total) == "number"
        and type(used) == "number"
        and total > 0 and total < math.huge then

        return used / total
    end

    return nil
end

function page.build(ctx)
    local rows = {}
    local modules = ctx.modules
    local energy = modules.energy
    local oxygen = modules.oxygen
    local mining = modules.mining
    local counter = modules.counter
    local alarms = modules.alarms

    local function meter(label, ratio, value, color)
        rows[#rows + 1] = {
            kind = "meter",
            label = label,
            ratio = ratio,
            value = value,
            color = color
        }
    end

    local function field(label, value, color)
        rows[#rows + 1] = {
            kind = "field",
            label = label,
            value = value,
            color = color
        }
    end

    -- RESOURCE METERS

    if energy then
        local percent = tonumber(energy.percent) or 0

        meter(
            "PWR",
            energy.online and percent / 100 or 0,
            energy.online and string.format("%.2f%%", percent)
                or "OFFLINE",
            statusColor(energy.status)
        )
    end

    if oxygen then
        local safe = oxygen.safe or 0
        local total = oxygen.total or 0
        local ratio = total > 0 and safe / total or 0

        meter(
            "O2",
            ratio,
            safe .. "/" .. total .. " SAFE",
            statusColor(oxygen.status)
        )
    end

    local ramTotal = computer.totalMemory()
    local ramFree = computer.freeMemory()

    local ram = ramTotal > 0
        and (ramTotal - ramFree) / ramTotal or 0

    meter(
        "RAM",
        ram,
        string.format("%.1f%%", ram * 100),
        usageColor(ram)
    )

    local hdd = diskUsage()

    meter(
        "HDD",
        hdd or 0,
        hdd and string.format("%.1f%%", hdd * 100)
            or "UNKNOWN",
        hdd and usageColor(hdd) or C.gray
    )

    -- SYSTEM TABLE

    local function systemRow(label, status, details, color, compact)
        rows[#rows + 1] = {
            kind = "table",
            label = label,
            status = ctx.width < 60 and (compact or status) or status,
            details = details,
            color = color
        }
    end

    rows[#rows + 1] = {
        kind = "table",
        label = "SYSTEM",
        status = "STATUS",
        details = "DETAILS",
        header = true
    }

    if energy then
        local details = "--"

        if energy.online then
            local stored = tonumber(energy.stored) or 0
            local capacity = tonumber(energy.capacity) or 0

            local scale = 1
            local unit = "RF"

            if capacity >= 1e12 then
                scale, unit = 1e12, "TRF"
            elseif capacity >= 1e9 then
                scale, unit = 1e9, "GRF"
            elseif capacity >= 1e6 then
                scale, unit = 1e6, "MRF"
            elseif capacity >= 1e3 then
                scale, unit = 1e3, "kRF"
            end

            details = string.format(
                "%.2f / %.2f %s",
                stored / scale,
                capacity / scale,
                unit
            )
        end

        systemRow(
            "Energy",
            energy.status or "UNKNOWN",
            details,
            statusColor(energy.status)
        )
    end

    if oxygen then
        systemRow(
            "Life support",
            oxygen.status or "UNKNOWN",
            string.format(
                "%d/%d rooms safe",
                oxygen.safe or 0,
                oxygen.total or 0
            ),
            statusColor(oxygen.status)
        )
    end

    if mining then
        local countdown = mining.getCountdown(ctx.now)
        local status = mining.status or "UNKNOWN"
        local timer = "--:--"

        if countdown ~= nil then
            countdown = math.max(0, math.floor(countdown))

            timer = string.format(
                "%02d:%02d",
                math.floor(countdown / 60),
                countdown % 60
            )
        end

        systemRow(
            "Mining",
            status,
            "Reset: " .. timer,
            statusColor(status),
            status .. " " .. timer
        )
    end

    if counter then
        systemRow(
            "Resources",
            counter.status or "UNKNOWN",
            tostring(counter.total or 0) .. " collected",
            statusColor(counter.status)
        )
    end

    if alarms then
        local online = alarms.online or 0
        local total = alarms.components or 0
        local count = alarms.total or 0

        systemRow(
            "Components",
            online == total and "ONLINE" or "DEGRADED",
            online .. "/" .. total .. " connected",
            online == total and C.green or C.orange,
            online .. "/" .. total .. " ONLINE"
        )

        systemRow(
            "Alarms",
            count == 0 and "CLEAR" or alarms.status,
            count .. " active",
            alarms.getColor(),
            count == 0 and "0 CLEAR" or count .. " ACTIVE"
        )
    end

    if ctx.storage and not ctx.storage.ready then
        systemRow(
            "Data storage",
            "ERROR",
            "Persistence unavailable",
            C.red
        )
    end

    return rows
end

return page
