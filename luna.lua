
local event = require("event")
local keyboard = require("keyboard")
local computer = require("computer")

local ROOT = "/home/luna/"

local config = dofile(ROOT .. "config.lua")
local core = dofile(ROOT .. "core.lua")
local storage = dofile(ROOT .. "storage.lua")

local modules = {
    energy = dofile(ROOT .. "energy.lua"),
    oxygen = dofile(ROOT .. "oxygen.lua"),
    mining = dofile(ROOT .. "mining.lua"),
    counter = dofile(ROOT .. "counter.lua"),
    alarms = dofile(ROOT .. "alarms.lua")
}

local ui = dofile(ROOT .. "ui.lua")

local C = config.colors
local keys = keyboard.keys

local running = true
local started = core.now()
local failures = {}

-- ERROR ISOLATION

local function safe(name, callback, ...)
    local ok, result = pcall(callback, ...)

    if not ok then
        local message = tostring(result)

        if failures[name] ~= message then
            failures[name] = message

            storage.log(
                name .. ": " .. message,
                C.red
            )
        end

        local module = modules[name]

        if module then
            module.status = "ERROR"

            if name == "oxygen" then
                module.safe = 0
                module.online = 0

                for _, sensor in ipairs(module.sensors) do
                    sensor.online = false
                    sensor.status = "UNKNOWN"
                end

            elseif name ~= "alarms" then
                module.online = false
            end
        end

        return false
    end

    if failures[name] then
        failures[name] = nil

        storage.log(
            name .. ": recovered",
            C.green
        )
    end

    return true, result
end

-- INITIALIZATION

local function init()
    storage.init()

    storage.log(
        config.system.name
            .. " v" .. config.system.version
            .. " starting",
        C.cyan
    )

    safe("energy", modules.energy.init, storage)
    safe("oxygen", modules.oxygen.init, storage)
    safe("mining", modules.mining.init, storage)
    safe("counter", modules.counter.init, storage)

    safe(
        "alarms",
        modules.alarms.init,
        modules,
        storage
    )

    ui.init(modules, storage)

    storage.log(
        "Main controller initialized",
        C.green
    )
end

-- KEYBOARD CONTROL

local function handleKey(char, code)
    local mining = modules.mining

    if code == keys.f2 then
        safe("mining", mining.start)

    elseif code == keys.f3 then
        safe("mining", mining.stop)

    elseif code == keys.f4 then
        safe("mining", mining.reset)

    elseif code == keys.f5 then
        safe("mining", mining.toggle)

    elseif code == keys.f10
        or char == 113
        or char == 81 then

        running = false

    elseif char == 108
        or char == 76 then

        storage.clearLog()
    end
end

-- PERIODIC MONITORING

local function updateSystems(now)
    safe("energy", modules.energy.update, now)
    safe("oxygen", modules.oxygen.update, now)
    safe("counter", modules.counter.update, now)
end

local function updateMining(now)
    safe("mining", modules.mining.update, now)
end

local function updateDashboard(now)
    safe("alarms", modules.alarms.update)
    safe("ui", ui.update, now)
end

-- MAIN EVENT LOOP

local function main()
    init()

    local nextUpdate = 0
    local nextRender = 0

    while running do
        local now = core.now()

        updateMining(now)

        if now >= nextUpdate then
            nextUpdate =
                now + config.system.refresh

            updateSystems(now)
        end

        if now >= nextRender then
            nextRender =
                now + config.system.refresh

            updateDashboard(now)
        end

        local signal, address, char, code =
            event.pull(config.system.tick)

        if signal == "interrupted" then
            running = false

        elseif signal == "key_down" then
            handleKey(char, code)

            nextRender = 0

        elseif signal == "component_added"
            or signal == "component_removed" then

            nextUpdate = 0
            nextRender = 0
        end
    end
end

-- CLEAN SHUTDOWN

local function shutdown()
    storage.log(
        "System shutting down",
        C.yellow
    )

    local ok, stopped =
        safe("mining", modules.mining.shutdown)

    safe("counter", modules.counter.shutdown)
    safe("oxygen", modules.oxygen.shutdown)
    safe("energy", modules.energy.shutdown)
    safe("alarms", modules.alarms.shutdown)

    if storage.ready then
        storage.save()
    end

    storage.log(
        "LUNA-01 stopped",
        C.yellow
    )

    pcall(ui.shutdown)

    print("")
    print("LUNA-01 BASE CONTROL SYSTEM")
    print("System stopped.")
    print("")

    if not ok or not stopped then
        print("WARNING: Miner stop not confirmed.")
    end

    if not storage.ready then
        print("WARNING: Statistics storage error.")
    end

    print(
        "Uptime: "
            .. core.duration(core.now() - started)
    )

    print(
        "Session meteors: "
            .. storage.sessionMeteors
    )

    print(
        "Total meteors: "
            .. storage.totalMeteors
    )

    print(
        "Session cycles: "
            .. storage.sessionCycles
    )

    print(
        "Total cycles: "
            .. storage.totalCycles
    )
end

-- ENTRY POINT

local ok, err = xpcall(
    main,
    debug.traceback
)

shutdown()

if not ok then
    print("")
    print("SYSTEM ERROR:")
    print(tostring(err))
end