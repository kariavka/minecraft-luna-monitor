if package.loaded["luna.runtime.config"] then
    return package.loaded["luna.runtime.config"]
end

local config = {
    system = {
        name = "LUNA-01",
        version = "1.2.0-dev",
        dimension = -28,
        refresh = 1,
        tick = 0.2
    },

    settings = {
        file = "/home/data/luna.cfg",
        schema = 1
    },

    modules = {
        energy = true,
        oxygen = true,
        mining = true,
        counter = true,
        alarms = true,
        logging = true
    },

    storage = {
        data = "/home/data/luna.dat",
        log = "/home/data/luna.log",
        logLimit = 100
    },

    energy = {
        address = "5bbd1775",
        warning = 50,
        low = 25,
        critical = 10
    },

    oxygen = {{
        id = "O2-01",
        name = "Oxygen Greenhouse",
        address = "191105e8",
        side = 4,
        healthy = 15
    }, {
        id = "O2-02",
        name = "Command Center",
        address = "ee43e66a",
        side = 4,
        healthy = 15
    }, {
        id = "O2-03",
        name = "Habitat",
        address = "f1066f40",
        side = 4,
        healthy = 15
    }, {
        id = "O2-04",
        name = "Food Greenhouse",
        address = "19bed92f",
        side = 4,
        healthy = 15
    }},

    mining = {
        address = "932e43cf",
        resetInterval = 60,
        stopDelay = 1,
        resetDelay = 1,
        retryDelay = 5
    },

    counter = {
        address = "1c84f757",
        inputSide = 2,
        outputSide = 3,
        slots = 27,
        batchSize = 64
    },

    colors = {
        black = 0x000000,
        white = 0xFFFFFF,
        blue = 0x365B90,
        cyan = 0x55FFFF,
        green = 0x55FF55,
        yellow = 0xFFFF55,
        orange = 0xFFAA00,
        red = 0xFF5555,
        gray = 0x888888,
        dark = 0x333333
    }
}

return config
