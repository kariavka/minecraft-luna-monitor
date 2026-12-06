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
    components = 0,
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

    elseif level == "WARNING" then
        return C.yellow
    end

    return C.gray
end

-- ENERGY

local function checkEnergy(energy)
    if not energy then
        return
    end

    alarms.components = alarms.components + 1

    if energy.online then
        alarms.online = alarms.online + 1
    end

    if energy.status == "CRITICAL" then
        add("ENERGY", "Energy", "Critical energy reserves", "CRITICAL")

    elseif not energy.online or energy.status == "ERROR" then

        add("ENERGY", "Energy", "Energy monitoring unavailable", "DEGRADED")

    elseif energy.status ~= "NORMAL" then
        add("ENERGY", "Energy", energy.status or "UNKNOWN", "WARNING")
    end
end

-- OXYGEN

local function checkOxygen(oxygen)
    if not oxygen then
        return
    end

    local sensors = oxygen.sensors or {}
    local expected = config.oxygen or {}

    alarms.components = alarms.components + #expected

    if oxygen.status == "ERROR" then
        add("OXYGEN", "Oxygen", "Oxygen monitoring error", "DEGRADED")
    end

    local detected = {}

    for _, sensor in ipairs(sensors) do
        detected[sensor.id] = sensor
    end

    for _, room in ipairs(expected) do
        local sensor = detected[room.id]

        if not sensor then
            add(room.id, room.name, "Sensor unavailable", "DEGRADED")

        else
            if sensor.online then
                alarms.online = alarms.online + 1
            end

            if sensor.status == "CRITICAL" then
                add(sensor.id, sensor.name, "Oxygen unavailable", "CRITICAL")

            elseif sensor.status ~= "ONLINE" then
                add(sensor.id, sensor.name, "Atmosphere not verified", "DEGRADED")
            end
        end
    end
end

-- MINING

local function checkMining(mining)
    if not mining then
        return
    end

    alarms.components = alarms.components + 1

    if mining.online then
        alarms.online = alarms.online + 1
    end

    if not mining.online or mining.status == "ERROR" then

        add("MINER", "Mining", mining.status or "UNKNOWN", "DEGRADED")

    elseif mining.status == "STOPPED" or mining.status == "PAUSED" then

        add("MINER", "Mining", mining.status, "WARNING")
    end
end

-- RESOURCE COUNTER

local function checkCounter(counter)
    if not counter then
        return
    end

    alarms.components = alarms.components + 1

    if counter.online then
        alarms.online = alarms.online + 1
    end

    if counter.status == "OUTPUT BLOCKED" then
        add("COUNTER", "Counter", "Output inventory blocked", "WARNING")

    elseif counter.status ~= "ONLINE" then
        add("COUNTER", "Counter", counter.status or "UNKNOWN", "DEGRADED")
    end
end

-- STORAGE

local function checkStorage(storage)
    if not storage or not storage.ready then
        add("STORAGE", "Storage", "Data persistence unavailable", "DEGRADED")
    end
end

-- EVENT LOG

local function updateLog()
    local current = {}

    for _, entry in ipairs(alarms.active) do
        current[entry.id] = entry

        local previous = alarms.previous[entry.id]

        if config.modules.logging and alarms.storage and
            (not previous or previous.level ~= entry.level or previous.message ~= entry.message) then

            alarms.storage.log("ALARM " .. entry.source .. ": " .. entry.message, levelColor(entry.level))
        end
    end

    for id, entry in pairs(alarms.previous) do
        if not current[id] and config.modules.logging and alarms.storage then

            alarms.storage.log("RECOVERED: " .. entry.source, C.green)
        end
    end

    alarms.previous = current
end

-- INITIALIZATION

function alarms.init(modules, storage)
    alarms.modules = modules or {}
    alarms.storage = storage
    alarms.previous = {}
    alarms.components = 0

    return alarms.update()
end

-- UPDATE

function alarms.update()
    alarms.active = {}
    alarms.total = 0
    alarms.critical = 0
    alarms.degraded = 0
    alarms.warning = 0
    alarms.online = 0
    alarms.components = 0

    local modules = alarms.modules

    if config.modules.energy then
        if modules.energy then
            checkEnergy(modules.energy)
        else
            alarms.components = alarms.components + 1

            add("ENERGY", "Energy", "Module unavailable", "DEGRADED")
        end
    end

    if config.modules.oxygen then
        if modules.oxygen then
            checkOxygen(modules.oxygen)
        else
            alarms.components = alarms.components + #(config.oxygen or {})

            add("OXYGEN", "Oxygen", "Module unavailable", "DEGRADED")
        end
    end

    if config.modules.mining then
        if modules.mining then
            checkMining(modules.mining)
        else
            alarms.components = alarms.components + 1

            add("MINER", "Mining", "Module unavailable", "DEGRADED")
        end
    end

    if config.modules.counter then
        if modules.counter then
            checkCounter(modules.counter)
        else
            alarms.components = alarms.components + 1

            add("COUNTER", "Counter", "Module unavailable", "DEGRADED")
        end
    end

    checkStorage(alarms.storage)

    alarms.total = #alarms.active

    if alarms.critical > 0 then
        alarms.status = "CRITICAL"

    elseif alarms.degraded > 0 then
        alarms.status = "DEGRADED"

    elseif alarms.warning > 0 then
        alarms.status = "WARNING"

    elseif alarms.components == 0 then
        alarms.status = "STANDBY"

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

-- PUBLIC API

function alarms.getStatus()
    return alarms.status
end

function alarms.getColor()
    if alarms.status == "OPERATIONAL" then
        return C.green

    elseif alarms.status == "STANDBY" then
        return C.cyan
    end

    return levelColor(alarms.status)
end

function alarms.shutdown()
    alarms.storage = nil
end

return alarms
