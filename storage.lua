local filesystem = require("filesystem")
local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local storage = {
    totalMeteors = 0,
    totalCycles = 0,
    sessionMeteors = 0,
    sessionCycles = 0,
    logs = {},
    ready = false,
    error = nil
}

local started = core.now()
local path = config.storage.data
local backup = path .. ".bak"
local temp = path .. ".tmp"

local function valid(value)
    return type(value) == "number"
        and value >= 0
        and value < math.huge
        and value == math.floor(value)
end

local function readData(filename)
    local file = io.open(filename, "r")

    if not file then
        return nil
    end

    local version = file:read("*l")
    local meteors = tonumber(file:read("*l"))
    local cycles = tonumber(file:read("*l"))

    file:close()

    if version ~= "LBCS10"
        or not valid(meteors)
        or not valid(cycles) then

        return nil
    end

    return {
        meteors = meteors,
        cycles = cycles
    }
end

function storage.log(message, color)
    local entry = {
        time = core.duration(core.now() - started),
        message = tostring(message),
        color = color or config.colors.gray
    }

    table.insert(storage.logs, 1, entry)

    while #storage.logs > config.storage.logLimit do
        table.remove(storage.logs)
    end

    pcall(function()
        local file = io.open(config.storage.log, "a")

        if file then
            file:write(
                entry.time .. " "
                .. entry.message .. "\n"
            )

            file:close()
        end
    end)
end

function storage.save()
    if not storage.ready then
        return false, storage.error
    end

    local ok, err = pcall(function()
        local file = assert(io.open(temp, "w"))

        assert(file:write(
            "LBCS10\n",
            tostring(storage.totalMeteors), "\n",
            tostring(storage.totalCycles), "\n"
        ))

        file:close()

        if filesystem.exists(path) then
            if readData(path) then
                if filesystem.exists(backup) then
                    assert(filesystem.remove(backup))
                end

                assert(filesystem.rename(path, backup))
            else
                assert(filesystem.remove(path))
            end
        end

        assert(filesystem.rename(temp, path))
    end)

    if not ok then
        storage.ready = false
        storage.error = tostring(err)

        storage.log(
            "Storage error: " .. storage.error,
            config.colors.red
        )

        return false, storage.error
    end

    return true
end

function storage.init()
    local data = readData(path)

    if not data then
        data = readData(temp)

        if data then
            storage.log(
                "Recovered temporary data",
                config.colors.yellow
            )
        end
    end

    if not data then
        data = readData(backup)

        if data then
            storage.log(
                "Recovered backup data",
                config.colors.yellow
            )
        end
    end

    if data then
        storage.totalMeteors = data.meteors
        storage.totalCycles = data.cycles

    elseif filesystem.exists(path)
        or filesystem.exists(backup)
        or filesystem.exists(temp) then

        storage.error = "Invalid statistics data"
        storage.ready = false

        return false, storage.error

    else
        local old = io.open("/home/meteor.dat", "r")

        if old then
            local version = old:read("*l")
            local cycles = tonumber(old:read("*l"))

            old:close()

            if version == "MCS21" and valid(cycles) then
                storage.totalCycles = cycles

                storage.log(
                    "Imported MCS cycles: " .. cycles,
                    config.colors.green
                )
            end
        end
    end

    storage.ready = true
    storage.error = nil

    local ok, err = storage.save()

    if not ok then
        return false, err
    end

    storage.log(
        "Storage initialized",
        config.colors.green
    )

    return true
end

function storage.addMeteors(amount)
    if not storage.ready or not valid(amount) then
        return false
    end

    storage.totalMeteors =
        storage.totalMeteors + amount

    storage.sessionMeteors =
        storage.sessionMeteors + amount

    return storage.save()
end

function storage.addCycle()
    if not storage.ready then
        return false
    end

    storage.totalCycles =
        storage.totalCycles + 1

    storage.sessionCycles =
        storage.sessionCycles + 1

    return storage.save()
end

function storage.clearLog()
    storage.logs = {}
end

function storage.getStatus()
    return storage.ready and "ONLINE" or "ERROR"
end

return storage