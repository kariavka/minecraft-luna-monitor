
local component = require("component")
local computer = require("computer")

local core = {}

function core.now()
    return computer.uptime()
end

function core.proxy(address)
    local ok, result = pcall(function()
        local full = component.get(address)

        if not full then
            return nil
        end

        return component.proxy(full)
    end)

    if ok then
        return result
    end

    return nil
end

function core.call(device, method, ...)
    if not device then
        return false, "Component unavailable"
    end

    local args = table.pack(...)

    return pcall(function()
        if device[method] == nil then
            error("Method unavailable: " .. method)
        end

        return device[method](
            table.unpack(args, 1, args.n)
        )
    end)
end

function core.clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function core.duration(seconds)
    seconds = math.max(0, math.floor(seconds))

    return string.format(
        "%02d:%02d:%02d",
        math.floor(seconds / 3600),
        math.floor(seconds / 60) % 60,
        seconds % 60
    )
end

function core.number(value)
    if type(value) ~= "number" then
        return "--"
    end

    local absolute = math.abs(value)

    if absolute >= 1000000000 then
        return string.format("%.2f G", value / 1000000000)
    elseif absolute >= 1000000 then
        return string.format("%.2f M", value / 1000000)
    elseif absolute >= 1000 then
        return string.format("%.2f k", value / 1000)
    end

    return string.format("%.0f ", value)
end

function core.color(status, colors)
    if status == "ONLINE"
        or status == "NORMAL"
        or status == "ACTIVE"
        or status == "OPERATIONAL" then

        return colors.green

    elseif status == "CRITICAL"
        or status == "ERROR" then

        return colors.red

    elseif status == "OFFLINE" then

        return colors.gray

    elseif status == "LOW ENERGY" then

        return colors.orange
    end

    return colors.yellow
end

return core