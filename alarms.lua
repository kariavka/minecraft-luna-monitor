
local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local C = config.colors

local alarms = {
    modules = {},
    active = {},
    previous = {},
    total = 0,
    critical = 0,
    degraded = 0,
    warning = 0,
    online = 0,
    components = 7,
    status = "UNKNOWN",
    storage = nil
}

local function add(id, source, message, level)
    local entry = {
        id = id,
        source = source,
        message = message,
        level = level,
        time = core.now()
    }

    local previous = alarms.previous[id]

    if previous and previous.level == level then
        entry.time = previous.time
    end

    alarms.active[#alarms.active + 1] = entry

    if level == "CRITICAL" then
        alarms.critical = alarms.critical + 1

    elseif level == "DEGRADED" then
        alarms.degraded = alarms.degraded + 1

    else
        alarms.warning = alarms.warning + 1
    end
end

local function levelColor(level)
    if level == "CRITICAL" then
        return C.red
    elseif level == "DEGRADED" then
        return C.orange
    end

    return C.yellow
end

local function checkEnergy(energy)
    if energy.online then
        alarms.online = alarms.online + 1
    end

    if energy.status == "CRITICAL" then
        add(
            "ENERGY",
            "Energy",
            "Critical energy reserves",
            "CRITICAL"
        )

    elseif not energy.online
        or energy.status == "ERROR" then

        add(
            "ENERGY",
            "Energy",
            "Energy monitoring unavailable",
            "DEGRADED"
        )

    elseif energy.status ~= "NORMAL" then
        add(
            "ENERGY",
            "Energy",
            energy.status,
            "WARNING"
        )
    end
end

local function checkOxygen(oxygen)
    for _, sensor in ipairs(oxygen.sensors) do
        if sensor.online then
            alarms.online = alarms.online + 1
        end

        if sensor.status == "CRITICAL" then
            add(
                sensor.id,
                sensor.name,
                "Oxygen unavailable",
                "CRITICAL"
            )

        elseif sensor.status ~= "ONLINE" then
            add(
                sensor.id,
                sensor.name,
                "Atmosphere not verified",
                "DEGRADED"
            )
        end
    end
end

local function checkMining(mining)
    if mining.online then
        alarms.online = alarms.online + 1
    end

    if not mining.online
        or mining.status == "ERROR" then

        add(
            "MINER",
            "Mining",
            mining.status,
            "DEGRADED"
        )

    elseif mining.status == "STOPPED"
        or mining.status == "PAUSED" then

        add(
            "MINER",
            "Mining",
            mining.status,
            "WARNING"
        )
    end
end

local function checkCounter(counter)
    if counter.online then
        alarms.online = alarms.online + 1
    end

    if counter.status == "OUTPUT BLOCKED" then
        add(
            "COUNTER",
            "Counter",
            "Output inventory blocked",
            "WARNING"
        )

    elseif counter.status ~= "ONLINE" then
        add(
            "COUNTER",
            "Counter",
            counter.status,
            "DEGRADED"
        )
    end
end

local function checkStorage(storage)
    if not storage or not storage.ready then
        add(
            "STORAGE",
            "Storage",
            "Data persistence unavailable",
            "DEGRADED"
        )
    end
end

local function updateLog()
    local current = {}

    for _, entry in ipairs(alarms.active) do
        current[entry.id] = entry

        local previous = alarms.previous[entry.id]

        if alarms.storage and (
            not previous
            or previous.level ~= entry.level
            or previous.message ~= entry.message
        ) then
            alarms.storage.log(
                "ALARM " .. entry.source
                    .. ": " .. entry.message,
                levelColor(entry.level)
            )
        end
    end

    for id, entry in pairs(alarms.previous) do
        if not current[id] and alarms.storage then
            alarms.storage.log(
                "RECOVERED: " .. entry.source,
                C.green
            )
        end
    end

    alarms.previous = current
end

function alarms.init(modules, storage)
    alarms.modules = modules
    alarms.storage = storage
    alarms.components =
        #modules.oxygen.sensors + 3

    return alarms.update()
end

function alarms.update()
    alarms.active = {}
    alarms.total = 0
    alarms.critical = 0
    alarms.degraded = 0
    alarms.warning = 0
    alarms.online = 0

    local modules = alarms.modules

    checkEnergy(modules.energy)
    checkOxygen(modules.oxygen)
    checkMining(modules.mining)
    checkCounter(modules.counter)
    checkStorage(alarms.storage)

    alarms.total = #alarms.active

    if alarms.critical > 0 then
        alarms.status = "CRITICAL"

    elseif alarms.degraded > 0 then
        alarms.status = "DEGRADED"

    elseif alarms.warning > 0 then
        alarms.status = "WARNING"

    else
        alarms.status = "OPERATIONAL"
    end

    local priority = {
        CRITICAL = 3,
        DEGRADED = 2,
        WARNING = 1
    }

    table.sort(alarms.active, function(a, b)
        if a.level == b.level then
            return a.id < b.id
        end

        return priority[a.level] > priority[b.level]
    end)

    updateLog()

    return alarms.total == 0
end

function alarms.getStatus()
    return alarms.status
end

function alarms.getColor()
    if alarms.status == "OPERATIONAL" then
        return C.green
    end

    return levelColor(alarms.status)
end

function alarms.shutdown()
    alarms.storage = nil
end

return alarms