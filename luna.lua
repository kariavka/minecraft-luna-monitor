local event = require("event")
local keyboard = require("keyboard")
local computer = require("computer")
local shell = require("shell")

local ROOT = "/home/luna/"
local CONFIG_KEY = "luna.runtime.config"

package.loaded[CONFIG_KEY] = nil

local settings = dofile(ROOT .. "settings.lua")
local devices = dofile(ROOT .. "devices.lua")

local args = shell.parse(...)

local command = args[1]

local moduleOrder = {"energy", "oxygen", "mining", "counter", "alarms"}

local config
local core
local storage
local ui

local modules = {}
local initialized = {}

local C
local keys = keyboard.keys

local running = true
local reconfigure = false
local started = 0
local failures = {}

-- CONFIGURATION

local function configure(force)
    local current, err = settings.load()

    if current and not force then
        return current
    end

    if not current then
        print(tostring(err))
    end

    local setup = dofile(ROOT .. "setup.lua")

    return setup.run()
end

local function scanDevices()
    print("LUNA | DEVICE SCANNER")
    print("")

    local list = devices.scan()

    for i, device in ipairs(list) do
        print(i .. ". " .. device.type)
        print("   " .. device.address)
    end

    print("")
    print("Components: " .. #list)
end

local function checkConfiguration()
    local current, err = settings.load()

    if not current then
        print("CONFIGURATION ERROR")
        print(tostring(err))
        return
    end

    print("LUNA | CONFIGURATION CHECK")
    print("System: " .. current.system.name)
    print("")

    local function check(name, address, profile)
        local ok, reason = devices.available(address, profile)

        if ok then
            print("[OK] " .. name)
        else
            print("[OFFLINE] " .. name)
            print("  " .. tostring(reason))
        end
    end

    for _, name in ipairs(moduleOrder) do
        if not current.modules[name] then
            print("[DISABLED] " .. name)

        elseif name == "oxygen" then
            for _, sensor in ipairs(current.oxygen) do
                check(sensor.name, sensor.address, "oxygen")
            end

        elseif name == "alarms" then
            print("[ENABLED] alarms")

        else
            check(name, current[name].address, name)
        end
    end

    print("Logging: " .. (current.modules.logging and "ENABLED" or "DISABLED"))
end

-- COMMAND LINE

if command == "scan" then
    scanDevices()
    return

elseif command == "check" then
    checkConfiguration()
    return

elseif command and command ~= "setup" then

    print("Unknown command: " .. command)
    print("Usage: luna [setup|scan|check]")
    return
end

-- LOAD CONFIGURATION

local loaded, reason = configure(command == "setup")

if not loaded then
    print(tostring(reason or "Setup cancelled"))
    return
end

config = loaded

package.loaded[CONFIG_KEY] = config

C = config.colors

core = dofile(ROOT .. "core.lua")
storage = dofile(ROOT .. "storage.lua")
ui = dofile(ROOT .. "ui.lua")

started = core.now()

-- LOAD ENABLED MODULES

for _, name in ipairs(moduleOrder) do
    if config.modules[name] then
        modules[name] = dofile(ROOT .. name .. ".lua")
    end
end

-- LOGGING

local function log(message, color)
    if config.modules.logging then
        storage.log(message, color)
    end
end

-- ERROR ISOLATION

local function safe(name, callback, ...)
    if type(callback) ~= "function" then
        return false, "Callback unavailable"
    end

    local ok, result = pcall(callback, ...)

    if not ok then
        local message = tostring(result)

        if failures[name] ~= message then
            failures[name] = message

            log(name .. ": " .. message, C.red)
        end

        local module = modules[name]

        if module then
            module.status = "ERROR"

            if name == "oxygen" then
                module.safe = 0
                module.online = 0

                for _, sensor in ipairs(module.sensors or {}) do
                    sensor.online = false
                    sensor.status = "UNKNOWN"
                end

            elseif name ~= "alarms" then
                module.online = false
            end
        end

        return false, result
    end

    if failures[name] then
        failures[name] = nil

        log(name .. ": recovered", C.green)
    end

    return true, result
end

local function callModule(name, method, ...)
    local module = modules[name]

    if not module then
        return true
    end

    return safe(name, module[method], ...)
end

-- INITIALIZATION

local function init()
    storage.init()

    log(config.system.name .. " v" .. config.system.version .. " starting", C.cyan)

    for _, name in ipairs(moduleOrder) do
        if modules[name] then
            initialized[name] = true

            if name == "alarms" then
                callModule(name, "init", modules, storage)
            else
                callModule(name, "init", storage)
            end
        end
    end

    ui.init(modules, storage)

    log("Main controller initialized", C.green)
end

-- KEYBOARD CONTROL

local function handleKey(char, code)
    if char >= 49 and char <= 55 then
        safe("ui", ui.select, char - 48)

    elseif code == keys.tab or code == keys.right then
        safe("ui", ui.nextTab, 1)

    elseif code == keys.left then
        safe("ui", ui.nextTab, -1)

    elseif code == keys.f2 then
        callModule("mining", "start")

    elseif code == keys.f3 then
        callModule("mining", "stop")

    elseif code == keys.f4 then
        callModule("mining", "reset")

    elseif code == keys.f5 then
        callModule("mining", "toggle")

    elseif code == keys.up or char == 119 or char == 87 then
        safe("ui", ui.scroll, -1, 1)

    elseif code == keys.down or char == 115 or char == 83 then
        safe("ui", ui.scroll, 1, 1)

    elseif code == keys.pageUp then
        safe("ui", ui.scroll, -1)

    elseif code == keys.pageDown then
        safe("ui", ui.scroll, 1)

    elseif code == keys.f6 then
        reconfigure = true
        running = false

    elseif code == keys.f10 or char == 113 or char == 81 then

        running = false

    elseif char == 108 or char == 76 then

        if config.modules.logging
            and ui.currentTab() == "logs" then

            storage.clearLog()
        end
    end
end

-- PERIODIC MONITORING

local function updateSystems(now)
    callModule("energy", "update", now)
    callModule("oxygen", "update", now)
    callModule("counter", "update", now)
end

local function updateMining(now)
    callModule("mining", "update", now)
end

local function updateDashboard(now)
    callModule("alarms", "update")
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
            nextUpdate = now + config.system.refresh

            updateSystems(now)
        end

        if now >= nextRender then
            nextRender = now + config.system.refresh

            updateDashboard(now)
        end

        local signal, address, char, code, direction = event.pull(config.system.tick)

        if signal == "interrupted" then
            running = false

        elseif signal == "key_down" then
            handleKey(char, code)
            nextRender = 0

        elseif signal == "touch" then
            safe("ui", ui.touch, char, code)
            nextRender = 0

        elseif signal == "scroll" then
            if direction == 1 or direction == -1 then
                safe("ui", ui.scroll, -direction, 3)
                nextRender = 0
            end

        elseif signal == "component_added" or signal == "component_removed" then

            nextUpdate = 0
            nextRender = 0
        end
    end
end

-- CLEAN SHUTDOWN

local function shutdown()
    log("System shutting down", C.yellow)

    local minerStopped = true

    if initialized.mining then
        local ok, stopped = callModule("mining", "shutdown")

        minerStopped = ok and stopped == true
    end

    local shutdownOrder = {"counter", "oxygen", "energy", "alarms"}

    for _, name in ipairs(shutdownOrder) do
        if initialized[name] then
            callModule(name, "shutdown")
        end
    end

    if storage.ready then
        storage.save()
    end

    log(config.system.name .. " stopped", C.yellow)

    pcall(ui.shutdown)

    print("")
    print(config.system.name .. " BASE CONTROL SYSTEM")

    print("System stopped.")
    print("")

    if not minerStopped then
        print("WARNING: Miner stop not confirmed.")
    end

    if not storage.ready then
        print("WARNING: Statistics storage error.")
    end

    print("Uptime: " .. core.duration(core.now() - started))

    if config.modules.counter then
        print("Session resources: " .. storage.sessionMeteors)

        print("Total resources: " .. storage.totalMeteors)
    end

    if config.modules.mining then
        print("Session cycles: " .. storage.sessionCycles)

        print("Total cycles: " .. storage.totalCycles)
    end

    return minerStopped
end

-- ENTRY POINT

local ok, err = xpcall(main, debug.traceback)

local minerStopped = shutdown()

package.loaded[CONFIG_KEY] = nil

if not ok then
    print("")
    print("SYSTEM ERROR:")
    print(tostring(err))
    return
end

-- RECONFIGURATION

if reconfigure then
    if not minerStopped then
        print("")
        print("SETUP BLOCKED")
        print("Miner stop not confirmed.")
        return
    end

    print("")
    print("Starting Configuration Wizard...")

    local setup = dofile(ROOT .. "setup.lua")
    local updated, setupError = setup.run()

    if not updated then
        print(tostring(setupError))
    else
        print("Configuration updated.")
    end

    print("")
    print("Run: lua /home/luna.lua")
end
