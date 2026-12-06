local term = require("term")
local component = require("component")

local ROOT = "/home/luna/"

local settings = dofile(ROOT .. "settings.lua")
local devices = dofile(ROOT .. "devices.lua")

local setup = {}

local gpu = component.gpu
local C = settings.defaults().colors

local modules = {{
    id = "energy",
    name = "Energy Monitoring"
}, {
    id = "oxygen",
    name = "Oxygen Monitoring"
}, {
    id = "mining",
    name = "Mining Automation"
}, {
    id = "counter",
    name = "Resource Counter"
}, {
    id = "alarms",
    name = "Alarm System"
}, {
    id = "logging",
    name = "Event Logging"
}}

local function color(value)
    gpu.setForeground(value)
end

local function header(title)
    gpu.setBackground(C.black)
    color(C.white)
    term.clear()

    local w = gpu.getResolution()

    gpu.setBackground(C.cyan)
    color(C.black)
    gpu.fill(1, 1, w, 1, " ")
    gpu.set(2, 1, "LUNA | CONFIGURATION WIZARD")

    gpu.setBackground(C.black)
    color(C.cyan)
    term.setCursor(1, 3)

    print(title)
    print(string.rep("-", w))

    color(C.white)
end

local function ask(label, default)
    while true do
        color(C.white)

        if default ~= nil then
            io.write(label .. " [" .. tostring(default) .. "]: ")
        else
            io.write(label .. ": ")
        end

        local value = io.read()

        if value == nil then
            error("Configuration cancelled")
        end

        value = value:match("^%s*(.-)%s*$")

        if value ~= "" then
            return value
        end

        if default ~= nil then
            return default
        end
    end
end

local function number(label, default, min, max, integer)
    while true do
        local value = tonumber(ask(label, default))

        if value and value == value and value >= min and value <= max and (not integer or value % 1 == 0) then
            return value
        end

        color(C.red)
        print("Invalid number.")
    end
end

local function yesno(label, default)
    while true do
        local value = tostring(ask(label .. " (y/n)", default and "y" or "n")):lower()

        if value == "y" or value == "yes" then
            return true
        end

        if value == "n" or value == "no" then
            return false
        end

        color(C.red)
        print("Enter y or n.")
    end
end

local function pause()
    color(C.gray)
    io.write("\nPress ENTER to continue...")
    io.read()
end

local function selectDevice(profile, current)
    local list = devices.find(profile)
    local resolved = devices.resolve(current)

    if #list == 0 then
        color(C.yellow)
        print("No compatible devices found.")

        if current and current ~= "" then
            if yesno("Keep existing address", true) then
                return current
            end
        end

        return nil
    end

    local selected = 0

    for i, device in ipairs(list) do
        local active = device.address == resolved

        if active then
            selected = i
        end

        color(active and C.green or C.white)

        print(string.format("%2d. %s", i, device.type))

        color(C.gray)
        print("    " .. device.address)
    end

    color(C.white)
    print(" 0. Cancel")

    local choice = number("Select device", selected > 0 and selected or nil, 0, #list, true)

    if choice == 0 then
        return nil
    end

    return list[choice].address
end

local function selectSide(address, current, mode)
    print("")

    for _, side in ipairs(devices.sides()) do
        local value

        if mode == "redstone" then
            value = devices.readRedstone(address, side.id)
        elseif mode == "inventory" then
            value = devices.inventorySize(address, side.id)
        end

        local info = ""

        if mode == "redstone" then
            info = " | Signal: " .. tostring(value or "N/A")
        elseif mode == "inventory" then
            info = " | Slots: " .. tostring(value or "N/A")
        end

        color(side.id == current and C.green or C.white)

        print(side.id .. ". " .. side.name .. info)
    end

    return number("Select side", current, 0, 5, true)
end

local function configureSystem(config)
    header("STEP 1/3 - SYSTEM")

    config.system.name = ask("System name", config.system.name)

    config.system.dimension = number("Dimension ID", config.system.dimension, -2147483648, 2147483647, true)

    config.system.refresh = number("Refresh interval (sec)", config.system.refresh, 0.2, 60)

    config.system.tick = number("Tick interval (sec)", config.system.tick, 0.1, config.system.refresh)
end

local function configureModules(config)
    while true do
        header("STEP 2/3 - SELECT MODULES")

        for i, module in ipairs(modules) do
            local enabled = config.modules[module.id]

            color(enabled and C.green or C.gray)

            print(string.format("%d. [%s] %s", i, enabled and "X" or " ", module.name))
        end

        color(C.white)
        print("")
        print("0. Continue")

        local choice = number("Toggle module", 0, 0, #modules, true)

        if choice == 0 then
            return
        end

        local id = modules[choice].id

        config.modules[id] = not config.modules[id]
    end
end

local function configureEnergy(config)
    header("STEP 3/3 - ENERGY")

    local energy = config.energy

    local address = selectDevice("energy", energy.address)

    if not address then
        return false
    end

    energy.address = address

    energy.warning = number("Warning level (%)", energy.warning, 1, 100)

    energy.low = number("Low energy level (%)", energy.low, 0, energy.warning)

    energy.critical = number("Critical level (%)", energy.critical, 0, energy.low)

    return true
end

local function configureOxygen(config)
    header("STEP 3/3 - OXYGEN")

    local previous = config.oxygen
    local sensors = {}
    local used = {}

    local count = number("Number of oxygen sensors", math.max(1, #previous), 1, 128, true)

    for i = 1, count do
        header("OXYGEN SENSOR " .. i .. "/" .. count)

        local old = previous[i] or {}

        local sensor = {
            id = string.format("O2-%02d", i),
            name = ask("Room name", old.name or ("Room " .. i))
        }

        local address = selectDevice("oxygen", old.address)

        if not address then
            return false
        end

        sensor.address = address

        while true do
            sensor.side = selectSide(address, old.side or 4, "redstone")

            local resolved = devices.resolve(address) or address

            local key = resolved .. ":" .. sensor.side

            if not used[key] then
                used[key] = true
                break
            end

            color(C.red)
            print("This input is already assigned.")

            if not yesno("Select another side", true) then
                return false
            end
        end

        sensor.healthy = number("Healthy signal", old.healthy or 15, 1, 15, true)

        sensors[#sensors + 1] = sensor

        local signal = devices.readRedstone(sensor.address, sensor.side)

        color(signal == sensor.healthy and C.green or C.yellow)

        print("Current signal: " .. tostring(signal or "OFFLINE"))

        pause()
    end

    config.oxygen = sensors

    return true
end

local function configureMining(config)
    header("STEP 3/3 - MINING")

    local mining = config.mining

    local address = selectDevice("mining", mining.address)

    if not address then
        return false
    end

    mining.address = address

    mining.resetInterval = number("Reset interval (sec)", mining.resetInterval, 5, 86400)

    mining.stopDelay = number("Stop delay (sec)", mining.stopDelay, 0.2, 60)

    mining.resetDelay = number("Reset delay (sec)", mining.resetDelay, 0.2, 60)

    mining.retryDelay = number("Retry delay (sec)", mining.retryDelay, 1, 300)

    return true
end

local function configureCounter(config)
    header("STEP 3/3 - RESOURCE COUNTER")

    local counter = config.counter

    local address = selectDevice("counter", counter.address)

    if not address then
        return false
    end

    counter.address = address

    print("\nINPUT INVENTORY")

    counter.inputSide = selectSide(address, counter.inputSide, "inventory")

    print("\nOUTPUT INVENTORY")

    while true do
        counter.outputSide = selectSide(address, counter.outputSide, "inventory")

        if counter.outputSide ~= counter.inputSide then
            break
        end

        color(C.red)
        print("Input and output must be different.")
    end

    local inputSize = devices.inventorySize(address, counter.inputSide)

    local outputSize = devices.inventorySize(address, counter.outputSide)

    if type(inputSize) ~= "number" or inputSize < 1 or type(outputSize) ~= "number" or outputSize < 1 then

        color(C.yellow)
        print("Inventory unavailable.")

        if not yesno("Keep configuration anyway", false) then
            return false
        end
    end

    local maxSlots = inputSize or 4096

    counter.slots = number("Input slots", math.min(counter.slots, maxSlots), 1, maxSlots, true)

    counter.batchSize = number("Transfer batch size", counter.batchSize, 1, 64, true)

    return true
end

local configurators = {
    energy = configureEnergy,
    oxygen = configureOxygen,
    mining = configureMining,
    counter = configureCounter
}

local function summary(config)
    header("CONFIGURATION SUMMARY")

    print("System: " .. config.system.name)
    print("Dimension: " .. config.system.dimension)
    print("")

    for _, module in ipairs(modules) do
        local enabled = config.modules[module.id]

        color(enabled and C.green or C.gray)

        print(module.name .. ": " .. (enabled and "ENABLED" or "DISABLED"))
    end

    if config.modules.oxygen then
        color(C.white)
        print("")
        print("Oxygen sensors: " .. #config.oxygen)
    end

    color(C.white)
    print("")
end

function setup.run()
    local config = settings.load()

    if not config then
        config = settings.defaults()
    end

    configureSystem(config)
    configureModules(config)

    for _, module in ipairs(modules) do
        local id = module.id
        local configure = configurators[id]

        if config.modules[id] and configure then
            while not configure(config) do
                color(C.yellow)
                print("Module configuration incomplete.")

                if yesno("Retry configuration", true) then
                    -- Retry this module.
                elseif yesno("Disable this module", false) then
                    config.modules[id] = false
                    break
                else
                    return nil, "Setup cancelled"
                end
            end
        end
    end

    summary(config)

    if not yesno("Save configuration", true) then
        return nil, "Setup cancelled"
    end

    local ok, err = settings.save(config)

    if not ok then
        color(C.red)
        print("Save failed: " .. tostring(err))
        return nil, err
    end

    color(C.green)
    print("")
    print("CONFIGURATION SAVED")

    pause()

    return config
end

return setup
