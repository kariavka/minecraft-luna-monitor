
local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")

local settings = config.mining
local C = config.colors

local mining = {
    online = false,
    automatic = true,
    stopped = false,
    status = "UNKNOWN",
    phase = "WAIT",
    remaining = nil,
    nextReset = nil,
    lastReset = nil,
    deadline = nil,
    errors = 0,
    cycles = 0,
    storage = nil
}

local function log(message, color)
    if mining.storage then
        mining.storage.log(message, color)
    end
end

local function setStatus(status)
    if mining.status ~= status then
        mining.status = status

        log(
            "Miner: " .. status,
            core.color(status, C)
        )
    end
end

local function fail(message)
    mining.errors = mining.errors + 1
    mining.phase = "RETRY"
    mining.nextReset = core.now() + settings.retryDelay
    mining.deadline = nil

    setStatus("ERROR")

    log(
        "Miner error: " .. tostring(message),
        C.red
    )

    return false
end

local function command(device, method)
    local ok, result, reason = core.call(
        device, method
    )

    if not ok then
        return false, result
    end

    if result == false then
        return false, reason or method .. " failed"
    end

    return true
end

function mining.init(storage)
    mining.storage = storage
    mining.automatic = true
    mining.stopped = false
    mining.phase = "WAIT"
    mining.nextReset = core.now()

    local device = core.proxy(settings.address)

    mining.online = device ~= nil

    if not device then
        setStatus("OFFLINE")
        return false
    end

    setStatus("READY")

    return true
end

function mining.update(now)
    now = now or core.now()

    local device = core.proxy(settings.address)

    if not device then
        mining.online = false
        mining.remaining = nil
        mining.phase = "WAIT"
        mining.deadline = nil
        mining.nextReset = now

        setStatus("OFFLINE")

        return false
    end

    mining.online = true

    local ok, remaining = core.call(
        device, "getToMine"
    )

    if ok and type(remaining) == "number" then
        mining.remaining = remaining
    else
        mining.remaining = nil
    end

    if mining.stopped then
        setStatus("STOPPED")
        return true
    end

    if mining.phase == "WAIT" then
        if not mining.automatic then
            setStatus("PAUSED")
            return true
        end

        if mining.nextReset
            and now >= mining.nextReset then

            local success, err = command(
                device, "stop"
            )

            if not success then
                return fail(err)
            end

            mining.phase = "STOP"
            mining.deadline =
                core.now() + settings.stopDelay

            setStatus("RESETTING")

        else
            setStatus("ACTIVE")
        end

    elseif mining.phase == "STOP" then
        if now >= mining.deadline then
            local success, err = command(
                device, "reset"
            )

            if not success then
                return fail(err)
            end

            mining.phase = "RESET"
            mining.deadline =
                core.now() + settings.resetDelay
        end

    elseif mining.phase == "RESET" then
        if now >= mining.deadline then
            local success, err = command(
                device, "start"
            )

            if not success then
                return fail(err)
            end

            mining.lastReset = core.now()
            mining.nextReset =
                mining.lastReset
                + settings.resetInterval

            mining.deadline = nil
            mining.phase = "WAIT"
            mining.cycles = mining.cycles + 1

            if mining.storage then
                mining.storage.addCycle()
            end

            setStatus(
                mining.automatic
                    and "ACTIVE" or "PAUSED"
            )

            log(
                "Miner reset completed",
                C.green
            )
        end

    elseif mining.phase == "RETRY" then
        if not mining.automatic then
            mining.phase = "WAIT"
            mining.nextReset = nil

            setStatus("PAUSED")

        elseif now >= mining.nextReset then
            mining.phase = "WAIT"
            mining.nextReset = now
        end
    end

    return true
end

function mining.reset()
    mining.automatic = true
    mining.stopped = false
    mining.phase = "WAIT"
    mining.deadline = nil
    mining.nextReset = core.now()

    log("Manual reset requested", C.yellow)

    return true
end

function mining.start()
    return mining.reset()
end

function mining.stop()
    local device = core.proxy(settings.address)

    mining.automatic = false
    mining.stopped = true
    mining.phase = "WAIT"
    mining.deadline = nil
    mining.nextReset = nil

    local success, err = command(
        device, "stop"
    )

    if not success then
        mining.stopped = false
        mining.phase = "WAIT"

        return fail(err)
    end

    setStatus("STOPPED")

    return true
end

function mining.pause()
    mining.automatic = false

    if mining.phase == "WAIT" then
        mining.nextReset = nil

        if not mining.stopped then
            setStatus("PAUSED")
        end
    end

    return true
end

function mining.resume()
    if mining.stopped
        or mining.phase == "RETRY" then

        return mining.reset()
    end

    mining.automatic = true

    if mining.phase == "WAIT" then
        mining.nextReset =
            core.now() + settings.resetInterval

        setStatus("ACTIVE")
    end

    return true
end

function mining.toggle()
    if mining.automatic then
        return mining.pause()
    end

    return mining.resume()
end

function mining.getCountdown(now)
    now = now or core.now()

    if not mining.online
        or not mining.automatic
        or mining.phase ~= "WAIT"
        or not mining.nextReset then

        return nil
    end

    return math.max(
        0,
        math.ceil(mining.nextReset - now)
    )
end

function mining.getProgress(now)
    local countdown = mining.getCountdown(now)

    if countdown == nil then
        return 0
    end

    return core.clamp(
        countdown / settings.resetInterval,
        0,
        1
    )
end

function mining.getStatus()
    return mining.status
end

function mining.shutdown()
    return mining.stop()
end

return mining