local fs = require("filesystem")
local serialization = require("serialization")

local settings = {}

local ROOT = "/home/luna/"
local defaults = dofile(ROOT .. "config.lua")
local PATH = defaults.settings.file
local SCHEMA = defaults.settings.schema

local function clone(value)
    if type(value) ~= "table" then
        return value
    end

    local result = {}

    for key, item in pairs(value) do
        result[key] = clone(item)
    end

    return result
end

function settings.defaults()
    return clone(defaults)
end

function settings.exists()
    return fs.exists(PATH)
end

function settings.validate(config)
    if type(config) ~= "table" then
        return false, "Invalid configuration"
    end

    if type(config.modules) ~= "table" then
        return false, "Missing modules"
    end

    for name in pairs(defaults.modules) do
        if type(config.modules[name]) ~= "boolean" then
            return false, "Invalid module: " .. name
        end
    end

    if type(config.system) ~= "table" then
        return false, "Missing system settings"
    end

    if type(config.system.name) ~= "string" or config.system.name == "" then
        return false, "Invalid system name"
    end

    if type(config.system.refresh) ~= "number" or config.system.refresh <= 0 then
        return false, "Invalid refresh interval"
    end

    if type(config.system.tick) ~= "number" or config.system.tick <= 0 then
        return false, "Invalid tick interval"
    end

    for _, name in ipairs({"energy", "oxygen", "mining", "counter"}) do
        if config.modules[name] and type(config[name]) ~= "table" then
            return false, "Missing settings: " .. name
        end
    end

    return true
end

function settings.load()
    if not settings.exists() then
        return nil, "Configuration not found"
    end

    local file, err = io.open(PATH, "r")

    if not file then
        return nil, err
    end

    local content = file:read("*a")
    file:close()

    local ok, data = pcall(serialization.unserialize, content)

    if not ok or type(data) ~= "table" then
        return nil, "Invalid configuration file"
    end

    if data.schema ~= SCHEMA then
        return nil, "Unsupported configuration schema"
    end

    if type(data.config) ~= "table" then
        return nil, "Missing configuration data"
    end

    local config = settings.defaults()

    local sections = {"system", "modules", "energy", "oxygen", "mining", "counter"}

    for _, name in ipairs(sections) do
        if data.config[name] ~= nil then
            config[name] = clone(data.config[name])
        end
    end

    config.system.version = defaults.system.version

    local valid, reason = settings.validate(config)

    if not valid then
        return nil, reason
    end

    return config
end

function settings.save(config)
    local valid, reason = settings.validate(config)

    if not valid then
        return false, reason
    end

    local data = {
        schema = SCHEMA,
        config = {
            system = clone(config.system),
            modules = clone(config.modules),
            energy = clone(config.energy),
            oxygen = clone(config.oxygen),
            mining = clone(config.mining),
            counter = clone(config.counter)
        }
    }

    data.config.system.version = nil

    fs.makeDirectory(fs.path(PATH))

    local temp = PATH .. ".tmp"
    local backup = PATH .. ".bak"

    local ok, content = pcall(serialization.serialize, data)

    if not ok then
        return false, content
    end

    local file, err = io.open(temp, "w")

    if not file then
        return false, err
    end

    local written, writeError = file:write(content)
    file:close()

    if not written then
        fs.remove(temp)
        return false, writeError
    end

    if fs.exists(PATH) then
        if fs.exists(backup) then
            fs.remove(backup)
        end

        local copied, copyError = fs.copy(PATH, backup)

        if not copied then
            return false, copyError
        end

        local removed, removeError = fs.remove(PATH)

        if not removed then
            return false, removeError
        end
    end

    local renamed, renameError = fs.rename(temp, PATH)

    if not renamed then
        if fs.exists(backup) then
            fs.copy(backup, PATH)
        end

        return false, renameError
    end

    return true
end

return settings
