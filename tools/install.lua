-- tools/install.lua
-- GitHub manifest-based installer & updater for CC: Tweaked (MC 1.21)
--
-- First-time usage (in-game):
--   wget run https://raw.githubusercontent.com/<USER>/<REPO>/main/tools/install.lua <role> --repo <USER>/<REPO>
--
-- Roles: radar | turret | moc | probe
-- After first install, run: update

local DEFAULT_REPO = "kamrantekkit/radar"
local DEFAULT_BRANCH = "master"
local CONFIG_PATH = ".install_config.json"
local SECRET_PATH = ".net_secret.json"

local function loadConfig()
    if not fs.exists(CONFIG_PATH) then
        return {}
    end
    local f = fs.open(CONFIG_PATH, "r")
    if not f then return {} end
    local raw = f.readAll()
    f.close()
    local ok, data = pcall(textutils.unserialiseJSON, raw)
    if ok and type(data) == "table" then
        return data
    end
    return {}
end

local function saveConfig(cfg)
    local f = fs.open(CONFIG_PATH, "w")
    if not f then
        error("Failed to write " .. CONFIG_PATH)
    end
    f.write(textutils.serialiseJSON(cfg))
    f.close()
end

local function parseArgs(args, saved)
    local cfg = {
        role = saved.role,
        repo = saved.repo or DEFAULT_REPO,
        branch = saved.branch or DEFAULT_BRANCH,
    }

    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--repo" and args[i + 1] then
            cfg.repo = args[i + 1]
            i = i + 2
        elseif a == "--branch" and args[i + 1] then
            cfg.branch = args[i + 1]
            i = i + 2
        elseif a == "--key" and args[i + 1] then
            cfg.netKey = args[i + 1]
            i = i + 2
        elseif not a:match("^%-%-") and not cfg.role then
            cfg.role = a
            i = i + 1
        elseif not a:match("^%-%-") then
            -- Allow overriding saved role as positional arg
            cfg.role = a
            i = i + 1
        else
            i = i + 1
        end
    end

    return cfg
end

local function fetchRaw(repo, branch, path)
    local cacheBust = tostring(os.epoch("utc"))
    local url = string.format(
        "https://raw.githubusercontent.com/%s/%s/%s?t=%s",
        repo, branch, path, cacheBust
    )
    local res, err = http.get(url)
    if not res then
        return nil, "HTTP failed for " .. path .. ": " .. tostring(err)
    end
    local code = res.getResponseCode()
    local body = res.readAll()
    res.close()
    if code ~= 200 then
        return nil, string.format("HTTP %d for %s", code, path)
    end
    return body, nil
end

local function writeFile(dst, content)
    local dir = fs.getDir(dst)
    if dir ~= "" and not fs.exists(dir) then
        fs.makeDir(dir)
    end
    local f = fs.open(dst, "w")
    if not f then
        return false, "Cannot open for write: " .. dst
    end
    f.write(content)
    f.close()
    return true, nil
end

local function main(...)
    if not http then
        printError("HTTP API is disabled on this server/computer.")
        return
    end

    local saved = loadConfig()
    local cfg = parseArgs({ ... }, saved)

    if not cfg.role or cfg.role == "" then
        print("Usage: install <role> [--repo user/repo] [--branch main]")
        print("Roles: radar | turret | moc | probe")
        return
    end

    if cfg.repo == DEFAULT_REPO then
        printError("Please set --repo <user/repo> (or edit DEFAULT_REPO in tools/install.lua).")
        return
    end

    print(string.format("Fetching manifest from %s (%s)...", cfg.repo, cfg.branch))
    local manifestRaw, err = fetchRaw(cfg.repo, cfg.branch, "manifest.json")
    if not manifestRaw then
        printError(err)
        return
    end

    local manifest = textutils.unserialiseJSON(manifestRaw)
    if type(manifest) ~= "table" or type(manifest.roles) ~= "table" then
        printError("Invalid manifest.json format.")
        return
    end

    local roleSpec = manifest.roles[cfg.role]
    if not roleSpec then
        printError("Unknown role: " .. tostring(cfg.role))
        local names = {}
        for k in pairs(manifest.roles) do
            table.insert(names, k)
        end
        table.sort(names)
        print("Available roles: " .. table.concat(names, ", "))
        return
    end

    print(string.format("Installing role '%s': %s", cfg.role, roleSpec.description or ""))

    -- Always keep a local copy of tools/install.lua for self-updates
    local files = {}
    for _, entry in ipairs(roleSpec.files or {}) do
        table.insert(files, entry)
    end
    table.insert(files, { src = "tools/install.lua", dst = "tools/install.lua" })

    local okCount = 0
    for _, entry in ipairs(files) do
        write("  GET " .. entry.src .. " -> " .. entry.dst .. " ... ")
        local body, ferr = fetchRaw(cfg.repo, cfg.branch, entry.src)
        if not body then
            print("FAIL")
            printError("    " .. tostring(ferr))
            return
        end
        local wok, werr = writeFile(entry.dst, body)
        if not wok then
            print("FAIL")
            printError("    " .. tostring(werr))
            return
        end
        print("OK")
        okCount = okCount + 1
    end

    saveConfig({ role = cfg.role, repo = cfg.repo, branch = cfg.branch })

    -- Configure local network password (.net_secret.json) if passed via --key or on first install
    if cfg.role ~= "probe" then
        if cfg.netKey then
            writeFile(SECRET_PATH, textutils.serialiseJSON({ netKey = cfg.netKey }))
            print("Saved network password to " .. SECRET_PATH)
        elseif not fs.exists(SECRET_PATH) then
            write("Network password (Enter to skip): ")
            local entered = read("*")
            if entered and entered ~= "" then
                writeFile(SECRET_PATH, textutils.serialiseJSON({ netKey = entered }))
                print("Saved network password to " .. SECRET_PATH)
            else
                print("Skipped network password (can set 'netKey' in local config anytime).")
            end
        end
    end

    -- Create convenient root `update.lua` shortcut
    local updateStub = 'shell.run("tools/install.lua", ...)\n'
    writeFile("update.lua", updateStub)

    print(string.format("Done! Installed %d files for role '%s'.", okCount, cfg.role))
    print("Run 'update' anytime to pull the latest version.")
    if cfg.role ~= "probe" then
        print("Type 'reboot' to launch startup.lua automatically.")
    end
end

main(...)
