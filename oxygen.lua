
local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local C = config.colors

local oxygen = {
    sensors = {},
    storage = nil,
    total = #config.oxygen,
    safe = 0,
    online = 0,
    critical = 0,
    status = "UNKNOWN"
}

for _, settings in ipairs(config.oxygen) do
    oxygen.sensors[#oxygen.sensors + 1] = {
        id = settings.id,
        name = settings.name,
        address = settings.address,
        side = settings.side,
        healthy = settings.healthy,
        signal = nil,
        online = false,
        status = "UNKNOWN",
        changed = core.now()
    }
end

local function setStatus(sensor, status, now)
    if sensor.status == status then
        return
    end

    sensor.status = status
    sensor.changed = now

    if oxygen.storage then
        oxygen.storage.log(
            sensor.id .. " "
                .. sensor.name .. ": " .. status,
            core.color(status, C)
        )
    end
end

local function updateSensor(sensor, now)
    local device = core.proxy(sensor.address)

    local ok, signal = core.call(
        device, "getInput", sensor.side
    )

    if not ok or type(signal) ~= "number" then
        sensor.online = false
        sensor.signal = nil

        setStatus(sensor, "OFFLINE", now)

        return
    end

    sensor.online = true
    sensor.signal = signal

    if signal == sensor.healthy then
        setStatus(sensor, "ONLINE", now)

    elseif signal == 0 then
        setStatus(sensor, "CRITICAL", now)

    else
        setStatus(sensor, "UNKNOWN", now)
    end
end

function oxygen.init(storage)
    oxygen.storage = storage

    return oxygen.update(core.now())
end

function oxygen.update(now)
    now = now or core.now()

    oxygen.safe = 0
    oxygen.online = 0
    oxygen.critical = 0

    for _, sensor in ipairs(oxygen.sensors) do
        updateSensor(sensor, now)

        if sensor.online then
            oxygen.online = oxygen.online + 1
        end

        if sensor.status == "ONLINE" then
            oxygen.safe = oxygen.safe + 1

        elseif sensor.status == "CRITICAL" then
            oxygen.critical = oxygen.critical + 1
        end
    end

    if oxygen.critical > 0 then
        oxygen.status = "CRITICAL"

    elseif oxygen.online == 0 then
        oxygen.status = "OFFLINE"

    elseif oxygen.safe < oxygen.total then
        oxygen.status = "WARNING"

    else
        oxygen.status = "NORMAL"
    end

    return oxygen.status == "NORMAL"
end

function oxygen.getStatus()
    return oxygen.status
end

function oxygen.shutdown()
    oxygen.storage = nil
end

return oxygen
