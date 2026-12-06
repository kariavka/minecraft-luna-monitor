local component = require("component")
local unicode = require("unicode")

local config = dofile("/home/luna/config.lua")
local core = dofile("/home/luna/core.lua")
local widgets = dofile("/home/luna/ui_widgets.lua")

local C = config.colors
local ROOT = "/home/luna/"

local ui = {
    gpu = nil,
    width = 0,
    height = 0,
    cache = {},
    modules = {},
    storage = nil,
    started = 0,
    tabs = {},
    active = 1,
    offsets = {},
    offset = 0,
    maxOffset = 0,
    page = nil,
    hitboxes = {}
}

-- TAB MANAGEMENT

local function addTab(id, name, short)
    ui.tabs[#ui.tabs + 1] = {
        id = id,
        name = name,
        short = short
    }
end

local function buildTabs()
    ui.tabs = {}

    addTab("overview", "Overview", "Home")

    if ui.modules.energy then
        addTab("energy", "Energy", "PWR")
    end

    if ui.modules.oxygen then
        addTab("oxygen", "Oxygen", "O2")
    end

    if ui.modules.mining then
        addTab("mining", "Mining", "Mine")
    end

    if ui.modules.counter then
        addTab("resources", "Resources", "Res")
    end

    addTab("system", "System", "Sys")

    if config.modules.logging then
        addTab("logs", "Logs", "Log")
    end
end

function ui.currentTab()
    local tab = ui.tabs[ui.active]

    return tab and tab.id or "overview"
end

function ui.select(index)
    index = tonumber(index)

    if not index or index ~= math.floor(index)
        or index < 1 or index > #ui.tabs then

        return false
    end

    if index == ui.active then
        return true
    end

    ui.offsets[ui.currentTab()] = ui.offset

    ui.active = index
    ui.offset = ui.offsets[ui.currentTab()] or 0
    ui.maxOffset = 0
    ui.page = nil

    widgets.clear()

    return true
end

function ui.nextTab(direction)
    local count = #ui.tabs

    if count > 0 then
        return ui.select(
            (ui.active - 1 + direction) % count + 1
        )
    end
end

function ui.touch(x, y)
    if y ~= 3 then
        return false
    end

    for _, hit in ipairs(ui.hitboxes) do
        if x >= hit.first and x <= hit.last then
            return ui.select(hit.index)
        end
    end

    return false
end

-- INITIALIZATION

function ui.init(modules, storage)
    ui.modules = modules or {}
    ui.storage = storage
    ui.gpu = component.gpu
    ui.started = core.now()

    ui.width, ui.height = ui.gpu.getResolution()

    ui.active = 1
    ui.offset = 0
    ui.maxOffset = 0
    ui.offsets = {}
    ui.page = nil

    widgets.bind(ui)

    buildTabs()
    widgets.clear()

    return true
end

-- SCROLLING

function ui.scroll(direction, step)
    if ui.currentTab() == "overview" then
        return
    end

    step = step or math.max(1, ui.height - 5)

    ui.offset = core.clamp(
        ui.offset + direction * step,
        0,
        ui.maxOffset
    )
end

-- FIXED HEADER

local function drawHeader()
    local w = ui.width

    local version = "v" .. config.system.version .. " "
    local heading = " " .. config.system.name

    heading = unicode.sub(
        heading,
        1,
        math.max(1, w - unicode.len(version) - 1)
    )

    widgets.line(
        1,
        heading .. string.rep(
            " ",
            math.max(
                0,
                w - unicode.len(heading)
                    - unicode.len(version)
            )
        ) .. version,
        C.black,
        C.cyan
    )

    local alarms = ui.modules.alarms
    local status = "MONITORING"
    local color = C.cyan

    if alarms then
        status = alarms.status or "UNKNOWN"
        color = alarms.getColor()
    end

    widgets.field(
        2,
        "DIM " .. tostring(config.system.dimension),
        status,
        color
    )
end

-- TAB BAR

local function drawTabs()
    local w = ui.width
    local count = #ui.tabs

    local labels = {}
    local total = 0

    for i, tab in ipairs(ui.tabs) do
        labels[i] = i .. " " .. tab.name .. " "
        total = total + unicode.len(labels[i])
    end

    if total > w then
        total = 0

        for i, tab in ipairs(ui.tabs) do
            labels[i] = i .. ":" .. tab.short .. " "
            total = total + unicode.len(labels[i])
        end
    end

    if total > w then
        for i = 1, count do
            labels[i] = " " .. i .. " "
        end
    end

    local key = "TABS:" .. ui.active .. ":"
        .. table.concat(labels)

    if ui.cache[3] == key then
        return
    end

    local gpu = ui.gpu

    gpu.setBackground(C.dark)
    gpu.setForeground(C.gray)
    gpu.fill(1, 3, w, 1, " ")

    ui.hitboxes = {}

    local x = 1

    for i, label in ipairs(labels) do
        local length = unicode.len(label)

        if i == ui.active then
            gpu.setBackground(C.blue)
            gpu.setForeground(C.white)
        else
            gpu.setBackground(C.dark)
            gpu.setForeground(C.gray)
        end

        gpu.set(x, 3, label)

        ui.hitboxes[#ui.hitboxes + 1] = {
            first = x,
            last = x + length - 1,
            index = i
        }

        x = x + length
    end

    ui.cache[3] = key
end

-- PAGE LOADING

local function loadPage()
    if not ui.page then
        local id = ui.currentTab()

        ui.page = dofile(ROOT .. "ui_" .. id .. ".lua")
    end

    return ui.page
end

-- ROW RENDERER

local function drawRow(y, row)
    if not row then
        widgets.line(y, "", C.gray)

    elseif row.kind == "section" then
        widgets.section(y, row.text)

    elseif row.kind == "field" then
        widgets.field(
            y, row.label, row.value, row.color
        )

    elseif row.kind == "bar" then
        widgets.bar(
            y, row.ratio, row.color, row.showPercent
        )

    elseif row.kind == "table" then
        widgets.tableRow(
            y, row.label, row.status,
            row.details, row.color, row.header
        )

    elseif row.kind == "meter" then
        widgets.meter(
            y, row.label, row.ratio,
            row.value, row.color
        )

    else
        widgets.line(
            y, row.text, row.fg, row.bg
        )
    end
end

-- DASHBOARD

function ui.update(now)
    ui.now = now or core.now()

    local w, h = ui.gpu.getResolution()

    if w ~= ui.width or h ~= ui.height then
        ui.width = w
        ui.height = h

        widgets.clear()
    end

    if w < 32 or h < 16 then
        widgets.line(1, config.system.name, C.cyan)
        widgets.line(3, "Screen too small", C.red)
        widgets.line(4, "Minimum: 32 x 16", C.yellow)
        widgets.line(h, " Q Quit", C.black, C.cyan)

        return false
    end

    drawHeader()
    drawTabs()

    local page = loadPage()
    local rows = page.build(ui)
    local overview = ui.currentTab() == "overview"

    local visibleRows = overview and h - 4 or h - 5

    ui.maxOffset = overview and 0
        or math.max(0, #rows - visibleRows)

    ui.offset = core.clamp(
        ui.offset, 0, ui.maxOffset
    )

    for i = 1, visibleRows do
        drawRow(i + 3, rows[ui.offset + i])
    end

    if not overview then
        if ui.maxOffset > 0 then
            widgets.field(
                h - 1,
                "Scroll: W/S",
                string.format(
                    "%d-%d/%d",
                    ui.offset + 1,
                    math.min(
                        ui.offset + visibleRows,
                        #rows
                    ),
                    #rows
                ),
                C.gray
            )
        else
            widgets.line(h - 1, "", C.gray)
        end
    end

    local footer = " 1-" .. #ui.tabs
        .. " Tabs | F6 Setup | Q Quit"

    if w >= 64 then
        footer = " 1-" .. #ui.tabs
            .. " Tabs | Tab Next | W/S Scroll"
            .. " | F6 Setup | Q Quit"
    end

    widgets.line(h, footer, C.black, C.cyan)

    return true
end

-- SHUTDOWN

function ui.shutdown()
    if ui.gpu then
        widgets.clear()
    end

    ui.page = nil
    ui.cache = {}
    ui.offsets = {}
end

return ui
