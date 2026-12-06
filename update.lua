local internet = require("internet")
local fs = require("filesystem")
local shell = require("shell")
local serialization = require("serialization")
local unicode = require("unicode")

local args = shell.parse(...)
local ref = args[1] or "master"

local VERSION = "1.1.0"
local REPOSITORY = "kariavka/minecraft-luna-monitor"

local API = "https://api.github.com/repos/" .. REPOSITORY

local RAW = "https://raw.githubusercontent.com/" .. REPOSITORY .. "/"

local HOME = "/home/"
local ROOT = HOME .. "luna/"
local STAGE = HOME .. "luna-update/"
local BACKUP = HOME .. "luna-backup/"
local PENDING = HOME .. "luna-backup-pending/"
local MANIFEST = HOME .. ".luna-installed.dat"

-- FILESYSTEM

local function mkdir(path)
    if not fs.exists(path) then
        local ok, err = fs.makeDirectory(path)
        assert(ok, err)
    end
end

local function remove(path)
    if fs.exists(path) then
        local ok, err = fs.remove(path)
        assert(ok, err)
    end
end

local function read(path)
    local file = assert(io.open(path, "rb"))
    local content = file:read("*a")

    file:close()

    assert(content, "Cannot read: " .. path)

    return content
end

local function write(path, content)
    local file = assert(io.open(path, "wb"))

    local ok, err = file:write(content)

    file:close()

    assert(ok, err)

    assert(read(path) == content, "Write verification failed: " .. path)
end

local function copy(source, destination)
    write(destination, read(source))
end

local function saveData(path, data)
    write(path, serialization.serialize(data))
end

local function loadData(path)
    local data = serialization.unserialize(read(path))

    assert(type(data) == "table", "Invalid data: " .. path)

    return data
end

local function validName(name)
    return type(name) == "string" and name:match("^[%w_%-][%w%._%-]*%.lua$") and not name:find("..", 1, true)
end

local function target(name)
    assert(validName(name), "Invalid filename: " .. tostring(name))

    if name == "luna.lua" or name == "update.lua" then

        return HOME .. name
    end

    return ROOT .. name
end

local function sortedKeys(values)
    local result = {}

    for name in pairs(values) do
        result[#result + 1] = name
    end

    table.sort(result)

    return result
end

-- JSON DECODER

local JSON_NULL = {}

local function decodeJSON(text)
    local pos = 1

    local parseValue

    local function skip()
        while pos <= #text and text:sub(pos, pos):match("%s") do

            pos = pos + 1
        end
    end

    local function fail(message)
        error("JSON error at " .. pos .. ": " .. message)
    end

    local function expect(char)
        skip()

        if text:sub(pos, pos) ~= char then
            fail("Expected " .. char)
        end

        pos = pos + 1
    end

    local function hex4()
        local value = text:sub(pos, pos + 3)

        if #value ~= 4 or not value:match("^%x%x%x%x$") then

            fail("Invalid Unicode escape")
        end

        pos = pos + 4

        return tonumber(value, 16)
    end

    local function parseString()
        expect('"')

        local result = {}

        local escapes = {
            ['"'] = '"',
            ["\\"] = "\\",
            ["/"] = "/",
            b = "\b",
            f = "\f",
            n = "\n",
            r = "\r",
            t = "\t"
        }

        while pos <= #text do
            local char = text:sub(pos, pos)

            pos = pos + 1

            if char == '"' then
                return table.concat(result)

            elseif char == "\\" then
                local escaped = text:sub(pos, pos)

                pos = pos + 1

                if escaped == "u" then
                    local code = hex4()

                    if code >= 0xD800 and code <= 0xDBFF then

                        if text:sub(pos, pos + 1) ~= "\\u" then

                            fail("Invalid surrogate")
                        end

                        pos = pos + 2

                        local low = hex4()

                        if low < 0xDC00 or low > 0xDFFF then

                            fail("Invalid surrogate")
                        end

                        code = 0x10000 + (code - 0xD800) * 1024 + (low - 0xDC00)

                    elseif code >= 0xDC00 and code <= 0xDFFF then

                        fail("Invalid surrogate")
                    end

                    result[#result + 1] = unicode.char(code)

                elseif escapes[escaped] then
                    result[#result + 1] = escapes[escaped]

                else
                    fail("Invalid escape")
                end

            else
                if char:byte() < 32 then
                    fail("Invalid string character")
                end

                result[#result + 1] = char
            end
        end

        fail("Unterminated string")
    end

    local function parseNumber()
        local start = pos

        while pos <= #text and text:sub(pos, pos):match("[%d%.eE%+%-]") do

            pos = pos + 1
        end

        local value = tonumber(text:sub(start, pos - 1))

        if value == nil then
            fail("Invalid number")
        end

        return value
    end

    local function parseArray()
        expect("[")

        local result = {}

        skip()

        if text:sub(pos, pos) == "]" then
            pos = pos + 1
            return result
        end

        while true do
            result[#result + 1] = parseValue()

            skip()

            local char = text:sub(pos, pos)

            if char == "]" then
                pos = pos + 1
                return result
            end

            expect(",")
        end
    end

    local function parseObject()
        expect("{")

        local result = {}

        skip()

        if text:sub(pos, pos) == "}" then
            pos = pos + 1
            return result
        end

        while true do
            local key = parseString()

            expect(":")

            result[key] = parseValue()

            skip()

            local char = text:sub(pos, pos)

            if char == "}" then
                pos = pos + 1
                return result
            end

            expect(",")
        end
    end

    parseValue = function()
        skip()

        local char = text:sub(pos, pos)

        if char == '"' then
            return parseString()

        elseif char == "{" then
            return parseObject()

        elseif char == "[" then
            return parseArray()

        elseif text:sub(pos, pos + 3) == "true" then
            pos = pos + 4
            return true

        elseif text:sub(pos, pos + 4) == "false" then
            pos = pos + 5
            return false

        elseif text:sub(pos, pos + 3) == "null" then
            pos = pos + 4
            return JSON_NULL

        elseif char:match("[%d%-]") then
            return parseNumber()
        end

        fail("Unexpected value")
    end

    local result = parseValue()

    skip()

    assert(pos > #text, "Unexpected trailing JSON data")

    return result
end

-- HTTP

local function encode(value)
    return (tostring(value):gsub("([^%w%-%._~])", function(char)
        return string.format("%%%02X", char:byte())
    end))
end

local function request(url)
    local chunks = {}

    local handle = internet.request(url, nil, {
        ["User-Agent"] = "LUNA-Updater/" .. VERSION,
        ["Accept"] = "application/vnd.github+json"
    })

    for chunk in handle do
        chunks[#chunks + 1] = chunk
    end

    local content = table.concat(chunks)

    assert(#content > 0, "Empty HTTP response: " .. url)

    return content
end

local function requestJSON(url)
    local data = decodeJSON(request(url))

    assert(type(data) == "table", "Invalid API response")

    if data.message then
        error("GitHub API: " .. tostring(data.message))
    end

    return data
end

-- GITHUB DISCOVERY

local function resolveCommit(reference)
    local data = requestJSON(API .. "/commits/" .. encode(reference))

    assert(type(data.sha) == "string" and #data.sha == 40 and data.sha:match("^%x+$"), "Cannot resolve Git reference")

    return data.sha
end

local function discoverFiles(commit)
    local data = requestJSON(API .. "/git/trees/" .. commit)

    assert(type(data.tree) == "table", "Missing repository tree")

    assert(not data.truncated, "Repository tree is truncated")

    local files = {}

    for _, entry in ipairs(data.tree) do
        if entry.type == "blob" and (entry.mode == "100644" or entry.mode == "100755") and validName(entry.path) then

            files[entry.path] = {
                sha = entry.sha,
                size = entry.size
            }
        end
    end

    assert(files["luna.lua"], "Repository has no luna.lua")

    return files
end

-- DOWNLOAD

local function download(commit, name, metadata)
    local content = request(RAW .. commit .. "/" .. encode(name))

    if type(metadata.size) == "number" then
        assert(#content == metadata.size, "Download size mismatch: " .. name)
    end

    local code, err = load(content, "=" .. name, "t")

    assert(code, name .. ": " .. tostring(err))

    write(STAGE .. name, content)

    print("[OK] " .. name .. " (" .. #content .. " bytes)")
end

-- INSTALLED MANIFEST

local function installedFiles()
    if not fs.exists(MANIFEST) then
        return {}
    end

    local data = loadData(MANIFEST)

    assert(data.schema == 1 and type(data.files) == "table", "Invalid installation manifest")

    for name, metadata in pairs(data.files) do
        assert(validName(name) and type(metadata) == "table", "Invalid installed file")
    end

    return data.files
end

local function affectedFiles(previous, incoming)
    local result = {}

    for name in pairs(previous) do
        result[name] = true
    end

    for name in pairs(incoming) do
        result[name] = true
    end

    return result
end

-- BACKUP

local function createBackup(affected)
    assert(not fs.exists(PENDING), "Unfinished update. Run rollback first.")

    mkdir(PENDING)

    local manifest = {
        schema = 1,
        files = {},
        hadManifest = fs.exists(MANIFEST)
    }

    local ok, err = pcall(function()
        for _, name in ipairs(sortedKeys(affected)) do
            local path = target(name)
            local exists = fs.exists(path)

            manifest.files[name] = exists

            if exists then
                copy(path, PENDING .. name)
                print("[BACKUP] " .. name)
            else
                print("[NEW] " .. name)
            end
        end

        if manifest.hadManifest then
            copy(MANIFEST, PENDING .. "installed.dat")
        end

        saveData(PENDING .. "manifest.dat", manifest)
    end)

    if not ok then
        remove(PENDING)
        error(err)
    end
end

-- RESTORE

local function restore(directory)
    local manifest = loadData(directory .. "manifest.dat")

    assert(manifest.schema == 1 and type(manifest.files) == "table" and type(manifest.hadManifest) == "boolean",
        "Invalid backup manifest")

    local names = sortedKeys(manifest.files)

    -- Verify backup before modifying installation.

    for _, name in ipairs(names) do
        assert(validName(name), "Invalid backup file")

        assert(type(manifest.files[name]) == "boolean", "Invalid backup entry")

        if manifest.files[name] then
            assert(fs.exists(directory .. name), "Missing backup: " .. name)
        end
    end

    if manifest.hadManifest then
        assert(fs.exists(directory .. "installed.dat"), "Missing installation manifest backup")
    end

    mkdir(ROOT)

    -- Restore updater last.

    local function restoreFile(name)
        if manifest.files[name] then
            copy(directory .. name, target(name))

            print("[RESTORED] " .. name)
        else
            remove(target(name))
            print("[REMOVED] " .. name)
        end
    end

    for _, name in ipairs(names) do
        if name ~= "update.lua" then
            restoreFile(name)
        end
    end

    if manifest.hadManifest then
        copy(directory .. "installed.dat", MANIFEST)
    else
        remove(MANIFEST)
    end

    if manifest.files["update.lua"] ~= nil then
        restoreFile("update.lua")
    end
end

-- ROLLBACK

local function rollback()
    print("LUNA ROLLBACK")
    print("")

    if fs.exists(PENDING) then
        if fs.exists(PENDING .. "manifest.dat") then
            print("Recovering unfinished update...")
            restore(PENDING)
        else
            print("Discarding incomplete backup...")
        end

        remove(PENDING)

    else
        assert(fs.exists(BACKUP .. "manifest.dat"), "No compatible backup available")

        restore(BACKUP)
    end

    remove(STAGE)

    print("")
    print("ROLLBACK COMPLETE")
end

-- INSTALLATION

local function install(commit, previous, incoming)
    mkdir(ROOT)

    local names = sortedKeys(incoming)

    for _, name in ipairs(names) do
        if name ~= "update.lua" then
            copy(STAGE .. name, target(name))

            print("[INSTALLED] " .. name)
        end
    end

    -- Remove only previously managed files.

    for _, name in ipairs(sortedKeys(previous)) do
        if not incoming[name] and name ~= "update.lua" then

            remove(target(name))

            print("[OBSOLETE] " .. name)
        end
    end

    saveData(MANIFEST, {
        schema = 1,
        repository = REPOSITORY,
        ref = ref,
        commit = commit,
        files = incoming
    })

    -- Self-update last.

    if incoming["update.lua"] then
        copy(STAGE .. "update.lua", target("update.lua"))

        print("[INSTALLED] update.lua")
    end
end

-- UPDATE

local function update()
    assert(type(ref) == "string" and #ref > 0 and #ref <= 200, "Invalid Git reference")

    assert(not fs.exists(PENDING), "Unfinished update. Run rollback first.")

    print("LUNA UPDATE SYSTEM")
    print("Updater: v" .. VERSION)
    print("Source: " .. ref)
    print("")

    -- STEP 1: Resolve version.

    print("1. Resolving Git reference...")

    local commit = resolveCommit(ref)

    print("Commit: " .. commit)

    -- STEP 2: Discover files.

    print("")
    print("2. Discovering files...")

    local incoming = discoverFiles(commit)
    local previous = installedFiles()
    local affected = affectedFiles(previous, incoming)

    local names = sortedKeys(incoming)

    for _, name in ipairs(names) do
        print("  " .. name)
    end

    print("Discovered: " .. #names)

    -- STEP 3: Download.

    print("")
    print("3. Downloading files...")

    remove(STAGE)
    mkdir(STAGE)

    for _, name in ipairs(names) do
        download(commit, name, incoming[name])
    end

    -- STEP 4: Backup.

    print("")
    print("4. Creating backup...")

    createBackup(affected)

    -- STEP 5: Install.

    print("")
    print("5. Installing files...")

    local ok, err = pcall(install, commit, previous, incoming)

    if not ok then
        print("")
        print("Installation failed: " .. tostring(err))
        print("Restoring previous installation...")

        restore(PENDING)
        remove(PENDING)

        error("Update aborted")
    end

    -- STEP 6: Finalize.

    print("")
    print("6. Finalizing backup...")

    remove(BACKUP)

    local renamed, renameError = fs.rename(PENDING, BACKUP)

    assert(renamed, renameError)

    remove(STAGE)

    print("")
    print("UPDATE COMPLETE")
    print("Source: " .. ref)
    print("Commit: " .. commit:sub(1, 12))
    print("Files: " .. #names)
    print("")
    print("Configuration preserved.")
    print("Statistics preserved.")
    print("")
    print("Run: lua /home/luna.lua")
end

-- ENTRY POINT

local ok, err = pcall(function()
    if ref == "rollback" then
        rollback()
    else
        update()
    end
end)

if not ok then
    print("")
    print("ERROR: " .. tostring(err))
    os.exit(1)
end
