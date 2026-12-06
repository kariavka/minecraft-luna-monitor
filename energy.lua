
local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local settings = config.energy
local C = config.colors

local energy = {
    online = false,
    status = "UNKNOWN",
    stored = 0,
    capacity = 0,
    percent = 0,
    flow = nil,
    previous = nil,
    previousTime = nil,
    storage = nil
}

local function setStatus(status)
    if energy.status == status then
        return
    end

    energy.status = status

    if energy.storage then
        energy.storage.log(
            "Energy: " .. status,
            core.color(status, C)
        )
    end
end

function energy.init(storage)
    energy.storage = storage
    energy.previous = nil
    energy.previousTime = nil
    energy.flow = nil

    return energy.update(core.now())
end

function energy.update(now)
    now = now or core.now()

    local device = core.proxy(settings.address)

    local okStored, stored = core.call(
        device, "getEnergyStored"
    )

    local okCapacity, capacity = core.call(
        device, "getMaxEnergyStored"
    )

    if not okStored
        or not okCapacity
        or type(stored) ~= "number"
        or type(capacity) ~= "number"
        or capacity <= 0 then

        energy.online = false
        energy.stored = 0
        energy.capacity = 0
        energy.percent = 0
        energy.previous = nil
        energy.previousTime = nil
        energy.flow = nil

        setStatus("OFFLINE")

        return false
    end

    energy.online = true
    energy.stored = stored
    energy.capacity = capacity

    energy.percent = core.clamp(
        stored / capacity * 100,
        0,
        100
    )

    if energy.previous ~= nil
        and energy.previousTime ~= nil then

        local dt = now - energy.previousTime

        if dt > 0 then
            local flow =
                (stored - energy.previous) / dt

            if energy.flow == nil then
                energy.flow = flow
            else
                energy.flow =
                    energy.flow * 0.7 + flow * 0.3
            end
        end
    end

    energy.previous = stored
    energy.previousTime = now

    if energy.percent < settings.critical then
        setStatus("CRITICAL")

    elseif energy.percent < settings.low then
        setStatus("LOW ENERGY")

    elseif energy.percent < settings.warning then
        setStatus("WARNING")

    else
        setStatus("NORMAL")
    end

    return true
end

function energy.getStatus()
    return energy.status
end

function energy.shutdown()
    energy.storage = nil
end

return energy