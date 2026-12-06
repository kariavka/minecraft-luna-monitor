
local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local settings = config.counter
local C = config.colors

local counter = {
    online = false,
    status = "UNKNOWN",
    storage = nil,
    total = 0,
    session = 0,
    lastTransfer = nil,
    lastAmount = 0,
    errors = 0,
    inputSize = 0,
    outputSize = 0
}

local function log(message, color)
    if counter.storage then
        counter.storage.log(message, color)
    end
end

local function setStatus(status)
    if counter.status ~= status then
        counter.status = status

        log(
            "Counter: " .. status,
            core.color(status, C)
        )
    end
end

local function sync()
    if counter.storage then
        counter.total =
            counter.storage.totalMeteors

        counter.session =
            counter.storage.sessionMeteors
    end
end

local function fail(message)
    counter.errors = counter.errors + 1

    if counter.status ~= "ERROR" then
        log(
            "Counter error: " .. tostring(message),
            C.red
        )
    end

    setStatus("ERROR")

    return false
end

local function connect()
    local device = core.proxy(settings.address)

    if not device then
        counter.online = false
        counter.inputSize = 0
        counter.outputSize = 0

        setStatus("OFFLINE")

        return nil
    end

    counter.online = true

    local okInput, inputSize = core.call(
        device,
        "getInventorySize",
        settings.inputSide
    )

    local okOutput, outputSize = core.call(
        device,
        "getInventorySize",
        settings.outputSide
    )

    if not okInput
        or not okOutput
        or type(inputSize) ~= "number"
        or type(outputSize) ~= "number"
        or inputSize <= 0
        or outputSize <= 0 then

        counter.inputSize = 0
        counter.outputSize = 0

        setStatus("INVENTORY ERROR")

        return nil
    end

    counter.inputSize = inputSize
    counter.outputSize = outputSize

    return device
end

function counter.init(storage)
    counter.storage = storage

    sync()

    local device = connect()

    if not device then
        return false
    end

    if not storage or not storage.ready then
        setStatus("STORAGE ERROR")
        return false
    end

    setStatus("ONLINE")

    return true
end

function counter.update(now)
    now = now or core.now()

    local device = connect()

    if not device then
        return false
    end

    if not counter.storage
        or not counter.storage.ready then

        setStatus("STORAGE ERROR")

        return false
    end

    local slots = math.min(
        counter.inputSize,
        settings.slots
    )

    local blocked = false

    for slot = 1, slots do
        local ok, item = core.call(
            device,
            "getStackInSlot",
            settings.inputSide,
            slot
        )

        if not ok then
            return fail(item)
        end

        if item
            and type(item.size) == "number"
            and item.size > 0 then

            local amount = math.min(
                item.size,
                settings.batchSize
            )

            local success, moved = core.call(
                device,
                "transferItem",
                settings.inputSide,
                settings.outputSide,
                amount,
                slot
            )

            if not success then
                return fail(moved)
            end

            if type(moved) ~= "number"
                or moved < 0
                or moved > amount
                or moved ~= math.floor(moved) then

                return fail("Invalid transfer result")
            end

            if moved > 0 then
                counter.lastTransfer = core.now()
                counter.lastAmount = moved

                local saved =
                    counter.storage.addMeteors(moved)

                sync()

                if not saved then
                    setStatus("STORAGE ERROR")

                    log(
                        "Transfer completed but save failed",
                        C.red
                    )

                    return false
                end

                log(
                    "Meteors transferred: +" .. moved,
                    C.green
                )
            end

            if moved < amount then
                blocked = true
                break
            end
        end
    end

    sync()

    if blocked then
        setStatus("OUTPUT BLOCKED")
    else
        setStatus("ONLINE")
    end

    return not blocked
end

function counter.getStatus()
    return counter.status
end

function counter.shutdown()
    counter.storage = nil
end

return counter