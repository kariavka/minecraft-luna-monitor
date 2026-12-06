local component = require("component")

local devices = {}

local profiles = {
    energy = {
        methods = {"getEnergyStored", "getMaxEnergyStored"}
    },

    oxygen = {
        types = {
            redstone = true
        },
        methods = {"getInput"}
    },

    mining = {
        methods = {"start", "stop", "reset", "getToMine"}
    },

    counter = {
        types = {
            transposer = true
        },
        methods = {"getInventorySize", "getStackInSlot", "transferItem"}
    }
}

local sideNames = {
    [0] = "Down",
    [1] = "Up",
    [2] = "North",
    [3] = "South",
    [4] = "West",
    [5] = "East"
}

function devices.resolve(address)
    if type(address) ~= "string" or address == "" then
        return nil, "Invalid address"
    end

    local matches = {}

    for fullAddress in component.list() do
        if fullAddress == address then
            return fullAddress
        end

        if fullAddress:sub(1, #address) == address then
            matches[#matches + 1] = fullAddress
        end
    end

    if #matches == 1 then
        return matches[1]
    end

    if #matches > 1 then
        return nil, "Ambiguous address"
    end

    return nil, "Component not found"
end

function devices.methods(address)
    local fullAddress, err = devices.resolve(address)

    if not fullAddress then
        return nil, err
    end

    local ok, methods = pcall(component.methods, fullAddress)

    if not ok then
        return nil, methods
    end

    return methods
end

function devices.supports(address, required)
    local methods = devices.methods(address)

    if not methods then
        return false
    end

    for _, name in ipairs(required or {}) do
        if methods[name] == nil then
            return false
        end
    end

    return true
end

function devices.scan()
    local result = {}

    for address, kind in component.list() do
        result[#result + 1] = {
            address = address,
            short = address:sub(1, 8),
            type = kind
        }
    end

    table.sort(result, function(a, b)
        if a.type == b.type then
            return a.address < b.address
        end

        return a.type < b.type
    end)

    return result
end

function devices.find(profileName)
    local profile = profiles[profileName]

    if not profile then
        return {}, "Unknown device profile"
    end

    local result = {}

    for _, device in ipairs(devices.scan()) do
        local typeMatches = not profile.types or profile.types[device.type]

        if typeMatches and devices.supports(device.address, profile.methods) then

            result[#result + 1] = device
        end
    end

    return result
end

function devices.available(address, profileName)
    local fullAddress, err = devices.resolve(address)

    if not fullAddress then
        return false, err
    end

    if not profileName then
        return true, fullAddress
    end

    local profile = profiles[profileName]

    if not profile then
        return false, "Unknown device profile"
    end

    local ok, kind = pcall(component.type, fullAddress)

    if not ok then
        return false, kind
    end

    if profile.types and not profile.types[kind] then
        return false, "Invalid component type"
    end

    if not devices.supports(fullAddress, profile.methods) then
        return false, "Required methods unavailable"
    end

    return true, fullAddress
end

function devices.proxy(address)
    local fullAddress, err = devices.resolve(address)

    if not fullAddress then
        return nil, err
    end

    local ok, proxy = pcall(component.proxy, fullAddress)

    if not ok then
        return nil, proxy
    end

    return proxy
end

function devices.sideName(side)
    return sideNames[side] or "Unknown"
end

function devices.sides()
    local result = {}

    for side = 0, 5 do
        result[#result + 1] = {
            id = side,
            name = sideNames[side]
        }
    end

    return result
end

function devices.readRedstone(address, side)
    if sideNames[side] == nil then
        return nil, "Invalid side"
    end

    local proxy, err = devices.proxy(address)

    if not proxy then
        return nil, err
    end

    local ok, value = pcall(function()
        return proxy.getInput(side)
    end)

    if not ok then
        return nil, value
    end

    return value
end

function devices.inventorySize(address, side)
    if sideNames[side] == nil then
        return nil, "Invalid side"
    end

    local proxy, err = devices.proxy(address)

    if not proxy then
        return nil, err
    end

    local ok, size = pcall(function()
        return proxy.getInventorySize(side)
    end)

    if not ok then
        return nil, size
    end

    return size
end

return devices
