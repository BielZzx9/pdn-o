--[[
  ZzkHub - Boss Farm
  Language: Luau | Target: Blox Fruits Sea 3 | Keybind: G
  Timed bosses only (no quest/item summons)
]]

local env = getgenv()
if env.BossFarm and env.BossFarm.Cleanup then
    pcall(env.BossFarm.Cleanup)
end

for _, n in ipairs({ "readfile", "writefile", "isfolder", "makefolder" }) do
    assert(type(env[n]) == "function", "[ZzkHub] executor sem " .. n)
end

local Players         = game:GetService("Players")
local RS              = game:GetService("ReplicatedStorage")
local RunService      = game:GetService("RunService")
local TweenService    = game:GetService("TweenService")
local UIS             = game:GetService("UserInputService")
local TeleportService = game:GetService("TeleportService")
local HttpService     = game:GetService("HttpService")

local lp = Players.LocalPlayer
if not lp then
    repeat task.wait(0.1) until Players.LocalPlayer
    lp = Players.LocalPlayer
end

local FOLDER = "ZzkHub"
local FILE   = FOLDER .. "/BossFarm.json"
if not isfolder(FOLDER) then makefolder(FOLDER) end

local DEFAULTS = {
    -- Visual preferences
    theme         = "Escuro",
    opacity       = 85,
    keyBind       = "G",
    blur          = true,
    weapon        = "Melee",
    speed         = 320,
    height        = 22,
    buso          = true,
    autoTeam      = true,
    animations    = true,
    notifications = true,
    boss          = "Stone",
    autoKill      = false,
    hop           = false,
    waitSpawn     = true, -- only move when boss is live (or hop)
}

local Settings = table.clone(DEFAULTS)

local function loadSettings()
    if isfile(FILE) then
        local ok, data = pcall(function()
            return HttpService:JSONDecode(readfile(FILE))
        end)
        if ok and type(data) == "table" then
            for k, v in pairs(DEFAULTS) do
                if data[k] ~= nil then Settings[k] = data[k] end
            end
        end
    end
end

local function saveSettings()
    pcall(function()
        writefile(FILE, HttpService:JSONEncode(Settings))
    end)
end

loadSettings()

local SEA_BY_PLACE = {
    [2753915549] = 1,
    [4442272183] = 2,
    [7449423635] = 3,
}

local function currentSea()
    return SEA_BY_PLACE[game.PlaceId] or 3
end

-- Sea 3 natural timer bosses only
local SEA3_BOSSES = {
    { name = "Stone",            pos = Vector3.new(-447, 20, 5306) },
    { name = "Hydra Leader",     pos = Vector3.new(5336, 1010, 241) },
    { name = "Kilo Admiral",     pos = Vector3.new(2253, 30, -6405) },
    { name = "Captain Elephant", pos = Vector3.new(-12000, 1720, -8790) },
    { name = "Beautiful Pirate", pos = Vector3.new(5311, 165, 129) },
    { name = "Longma",           pos = Vector3.new(-10237, 340, 8758) },
    { name = "Cake Queen",       pos = Vector3.new(-852, 70, -10932) },
}

local BOSS_NAMES, BOSS_POS = {}, {}
for _, b in ipairs(SEA3_BOSSES) do
    table.insert(BOSS_NAMES, b.name)
    BOSS_POS[b.name] = b.pos
end

do
    local ok = false
    for _, n in ipairs(BOSS_NAMES) do
        if n == Settings.boss then ok = true break end
    end
    if not ok then Settings.boss = "Stone" end
end

local WEAPONS = { "Melee", "Sword", "Fruit" }

-- ─────────────────────────────────────────────
-- Remotes / combat helpers
-- ─────────────────────────────────────────────
local CommF
local function getCommF()
    if CommF and CommF.Parent then return CommF end
    local remotes = RS:FindFirstChild("Remotes") or RS:WaitForChild("Remotes", 6)
    if not remotes then return nil end
    CommF = remotes:FindFirstChild("CommF_") or remotes:WaitForChild("CommF_", 6)
    return CommF
end

local function invokeCommF(...)
    local r = getCommF()
    if not r then return nil end
    local ok, res = pcall(function(...) return r:InvokeServer(...) end, ...)
    if ok then return res end
    return nil
end

local function getNetRemote(name)
    local modules = RS:FindFirstChild("Modules")
    local net = modules and modules:FindFirstChild("Net")
    if not net then return nil end
    return net:FindFirstChild(name)
        or net:FindFirstChild("RE/" .. name)
        or net:FindFirstChild("RF/" .. name)
end

local function ensureBuso()
    if not Settings.buso then return end
    local char = lp.Character
    if not char or char:FindFirstChild("HasBuso") then return end
    pcall(function() invokeCommF("Buso") end)
end

-- ToolTip-based equip (same contract as ObsFarm / BF)
local function findWeaponByTip(tip, wantTool)
    local function search(container)
        if not container then return nil end
        for _, t in ipairs(container:GetChildren()) do
            if t:IsA("Tool") and t.ToolTip == tip then
                return wantTool and t or t.Name
            end
        end
    end
    return search(lp:FindFirstChild("Backpack"))
        or search(lp.Character)
end

local function equipWeapon()
    local char = lp.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not char or not hum or hum.Sit then return end
    local tip = Settings.weapon or "Melee"
    if tip == "Fruit" then tip = "Blox Fruit" end
    -- already correct tool in hand?
    local held = char:FindFirstChildOfClass("Tool")
    if held and (held.ToolTip == tip or held.ToolTip == Settings.weapon) then
        return
    end
    local tool = findWeaponByTip(tip, true)
        or findWeaponByTip(Settings.weapon, true)
    if tool and tool.Parent == lp.Backpack then
        pcall(function() hum:EquipTool(tool) end)
        return
    end
    -- fallback: name heuristics if ToolTip missing on some skins
    local bp = lp:FindFirstChild("Backpack")
    if not bp then return end
    local want = (Settings.weapon or "Melee"):lower()
    for _, t in ipairs(bp:GetChildren()) do
        if t:IsA("Tool") then
            local n = t.Name:lower()
            local tt = tostring(t.ToolTip or ""):lower()
            if want == "melee" and (tt == "melee" or n:find("combat") or n:find("godhuman") or n:find("sanguine") or n:find("electric claw") or n:find("dragon talon") or n:find("death step") or n:find("sharkman") or n:find("superhuman") or n:find("black leg") or n:find("fishman") or n:find("electro")) then
                pcall(function() hum:EquipTool(t) end) return
            elseif want == "sword" and (tt == "sword" or (tt ~= "melee" and tt ~= "blox fruit" and tt ~= "gun" and not n:find("fruit"))) then
                pcall(function() hum:EquipTool(t) end) return
            elseif want == "fruit" and (tt == "blox fruit" or n:find("fruit")) then
                pcall(function() hum:EquipTool(t) end) return
            end
        end
    end
end

local function getHRP()
    local char = lp.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

-- ─────────────────────────────────────────────
-- Movement — continuous goal (ObsFarm-style CFrame steps)
-- Farm loop only updates goal; Heartbeat walks every frame
-- ─────────────────────────────────────────────
local Collection = game:GetService("CollectionService")
local mover = { goal = nil, active = false, tagUntil = 0 }
local floatBV

local function tagTeleporting()
    mover.tagUntil = tick() + 1.2
    pcall(function()
        if not Collection:HasTag(lp, "Teleporting") then
            Collection:AddTag(lp, "Teleporting")
        end
    end)
end

local function stopMover()
    mover.goal = nil
    mover.active = false
    if floatBV then pcall(function() floatBV:Destroy() end) floatBV = nil end
    local c = lp.Character
    if c then
        for _, p in ipairs(c:GetDescendants()) do
            if p:IsA("BasePart") then p.CanCollide = true end
        end
        local hum = c:FindFirstChildOfClass("Humanoid")
        if hum then hum.PlatformStand = false end
    end
    pcall(function()
        if Collection:HasTag(lp, "Teleporting") then
            Collection:RemoveTag(lp, "Teleporting")
        end
    end)
end

local function addFloat(root)
    if floatBV and floatBV.Parent == root then return end
    if floatBV then pcall(function() floatBV:Destroy() end) end
    floatBV = Instance.new("BodyVelocity")
    floatBV.Name = "ZzkFloat"
    floatBV.MaxForce = Vector3.new(0, 1e5, 0)
    floatBV.Velocity = Vector3.zero
    floatBV.Parent = root
end

local function toTarget(cf, close)
    if typeof(cf) ~= "CFrame" then return end
    local root = getHRP()
    local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
    if not root or not hum then return end
    mover.active = true
    if hum.Sit then
        hum.Sit = false
        hum.Jump = true
        task.wait(0.05)
    end
    addFloat(root)
    local dist = (cf.Position - root.Position).Magnitude
    if dist < (close and 8 or 120) then
        tagTeleporting()
        root.CFrame = cf
        root.AssemblyLinearVelocity = Vector3.zero
        mover.goal = nil
        return
    end
    mover.goal = cf
end

RunService.Heartbeat:Connect(function(dt)
    local goal = mover.goal
    if not goal then return end
    local root = getHRP()
    local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
    if not root or not hum or hum.Health <= 0 or root.Anchored then
        mover.goal = nil
        return
    end
    tagTeleporting()
    addFloat(root)
    local delta = goal.Position - root.Position
    local dist = delta.Magnitude
    local speed = math.clamp(tonumber(Settings.speed) or 320, 80, 650)
    if dist < 8 then
        root.CFrame = goal
        mover.goal = nil
    elseif dist < 150 then
        root.CFrame = goal
        mover.goal = nil
    else
        local step = math.min(speed * dt, 40)
        root.CFrame = CFrame.new(root.Position + delta.Unit * step)
    end
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
end)

RunService.Stepped:Connect(function()
    if not mover.active and not mover.goal then return end
    local c = lp.Character
    if not c then return end
    for _, p in ipairs(c:GetDescendants()) do
        if p:IsA("BasePart") then p.CanCollide = false end
    end
end)

RunService.Heartbeat:Connect(function()
    if Collection:HasTag(lp, "Teleporting") and tick() >= mover.tagUntil then
        pcall(function() Collection:RemoveTag(lp, "Teleporting") end)
    end
end)

-- ─────────────────────────────────────────────
-- Combat — RE/RegisterAttack + RE/RegisterHit (ObsFarm / AutoClick)
-- ─────────────────────────────────────────────
local RegisterAttack, RegisterHit
local clickActiveUntil = 0
local CLICK_RANGE = 70

local function resolveClickRemotes()
    if RegisterAttack and RegisterAttack.Parent and RegisterHit and RegisterHit.Parent then
        return true
    end
    local modules = RS:FindFirstChild("Modules")
    local net = modules and modules:FindFirstChild("Net")
    if not net then return false end
    RegisterAttack = net:FindFirstChild("RE/RegisterAttack") or net:FindFirstChild("RegisterAttack")
    RegisterHit = net:FindFirstChild("RE/RegisterHit") or net:FindFirstChild("RegisterHit")
    return RegisterAttack ~= nil and RegisterHit ~= nil
end

local function collectHitTargets(range)
    local root = getHRP()
    local enemies = workspace:FindFirstChild("Enemies")
    if not root or not enemies then return nil, {} end
    local targets, primary = {}, nil
    for _, mob in ipairs(enemies:GetChildren()) do
        local mhrp = mob:FindFirstChild("HumanoidRootPart")
        local hum = mob:FindFirstChildOfClass("Humanoid")
        if mhrp and hum and hum.Health > 0 then
            local d = (mhrp.Position - root.Position).Magnitude
            if d <= range then
                table.insert(targets, { mob, mhrp })
                if not primary or d < (primary[2].Position - root.Position).Magnitude then
                    primary = { mob, mhrp }
                end
            end
        end
    end
    return primary, targets
end

local function fireHits()
    if not resolveClickRemotes() then return end
    local char = lp.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if not tool then return end
    local tip = tostring(tool.ToolTip or "")
    if tip == "Gun" then return end
    local primary, targets = collectHitTargets(CLICK_RANGE)
    if not primary or #targets == 0 then return end
    pcall(function()
        RegisterAttack:FireServer(0.5)
    end)
    pcall(function()
        -- format used by BF / AutoClick: first root + list of {model, root}
        local packed = {}
        for _, t in ipairs(targets) do
            table.insert(packed, { t[1], t[2] })
        end
        RegisterHit:FireServer(primary[2], packed)
    end)
    pcall(function()
        RegisterAttack:FireServer()
        RegisterHit:FireServer(primary[2], { { primary[1], primary[2] } })
    end)
    pcall(function() tool:Activate() end)
end

local function AttackAOE(range)
    clickActiveUntil = tick() + 0.4
    fireHits()
end

task.spawn(function()
    while alive ~= false do
        task.wait(0.1)
        if tick() < clickActiveUntil then
            fireHits()
        end
    end
end)

-- ─────────────────────────────────────────────
-- Boss detection — NightHub / BF style
-- workspace.Enemies + ReplicatedStorage (boss replica when not streamed)
-- ─────────────────────────────────────────────
local function isAliveMob(m)
    if not m or not m.Parent then return false end
    local hum = m:FindFirstChildOfClass("Humanoid")
    local hrp = m:FindFirstChild("HumanoidRootPart")
    return hum ~= nil and hrp ~= nil and hum.Health > 0
end

local function matchBossName(mobName, want)
    if mobName == want then return true end
    local a, b = mobName:lower(), want:lower()
    if a:find(b, 1, true) then return true end
    -- NightHub sometimes keeps "Name [Lv. xx]" / "Name (Spawned)"
    local clean = mobName:gsub("%s*%[.-%]%s*", ""):gsub("%s*%(Spawned%)%s*", ""):gsub("%s*%p?Lv%.?%s*%d+%p?", "")
    return clean == want or clean:lower() == b
end

local function scanContainer(container, name)
    if not container then return nil end
    local direct = container:FindFirstChild(name)
    if isAliveMob(direct) then return direct end
    for _, m in ipairs(container:GetChildren()) do
        if matchBossName(m.Name, name) and isAliveMob(m) then
            return m
        end
    end
    return nil
end

-- true when the boss exists as a live model anywhere the client can see it
local function findLiveBoss(name)
    local hit = scanContainer(workspace:FindFirstChild("Enemies"), name)
    if hit then return hit end
    -- BF: world bosses often live under ReplicatedStorage until near; still replicated with Humanoid
    hit = scanContainer(RS, name)
    if hit then return hit end
    -- rare: top-level workspace model
    hit = scanContainer(workspace, name)
    if hit and hit:FindFirstChildOfClass("Humanoid") then return hit end
    return nil
end

local function isBossSpawned(name)
    return findLiveBoss(name) ~= nil
end

local function getSpawnPosition(name)
    local wo = workspace:FindFirstChild("_WorldOrigin")
    local spawns = wo and wo:FindFirstChild("EnemySpawns")
    if spawns then
        for _, p in ipairs(spawns:GetChildren()) do
            local n = p.Name
            local clean = n:gsub("%s*%[.-%]%s*", ""):gsub("%s*%p?Lv%.?%s*%d+%p?", "")
            if n == name or clean == name or n:sub(1, #name + 2) == (name .. " [") then
                if p:IsA("BasePart") then return p.Position end
                local ok, piv = pcall(function() return p:GetPivot().Position end)
                if ok then return piv end
            end
        end
    end
    return BOSS_POS[name]
end

-- ─────────────────────────────────────────────
-- Hop — portado do ObsFarm (ServerBrowser + API + blacklist)
-- ─────────────────────────────────────────────
local GuiService = game:GetService("GuiService")
local JOBFILE = FOLDER .. "/BossFarm_Jobs_" .. (lp.Name or "x") .. ".json"
local hopBlacklist = {} -- jobId -> expire tick
local lastHop = { target = nil, at = 0, failedAt = 0 }
local hopping = false

local function loadVisited()
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(JOBFILE)) end)
    if ok and type(data) == "table" then return data end
    return {}
end

local function saveVisited(visited)
    pcall(function()
        if not isfolder(FOLDER) then makefolder(FOLDER) end
        writefile(JOBFILE, HttpService:JSONEncode(visited))
    end)
end

local function httpGetBody(url)
    local body
    local function try(fn)
        local ok, res = pcall(fn)
        if ok and type(res) == "string" and #res > 10 then body = res return true end
        if ok and type(res) == "table" then
            local b = res.Body or res.body or res.Data
            if type(b) == "string" and #b > 10 then body = b return true end
        end
        return false
    end
    if try(function() return game:HttpGet(url) end) then return body end
    if try(function() return game:HttpGetAsync(url) end) then return body end
    local req = (syn and syn.request) or (http and http.request) or (fluxus and fluxus.request) or request or http_request
    if type(req) == "function" then
        try(function() return req({ Url = url, Method = "GET" }) end)
    end
    return body
end

local function pushCandidate(list, seen, id, visited)
    id = tostring(id or "")
    if id == "" or id == tostring(game.JobId) or visited[id] or seen[id] then return end
    if hopBlacklist[id] and hopBlacklist[id] > tick() then return end
    seen[id] = true
    table.insert(list, id)
end

local function serverHasRoom(info)
    if type(info) ~= "table" or type(info.Count) ~= "number" then return true end
    return info.Count <= (Players.MaxPlayers or 12) - 2
end

local function collectFromBrowser(visited, limit)
    -- optional; some BF builds hang on InvokeServer("list") — keep pages short
    limit = limit or 50
    local browser = RS:FindFirstChild("__ServerBrowser")
        or (RS:FindFirstChild("Remotes") and RS.Remotes:FindFirstChild("__ServerBrowser"))
    if not browser then return {} end
    local candidates, seen = {}, {}
    local function ingest(list)
        if type(list) ~= "table" then return 0 end
        local n = 0
        for jobId, info in pairs(list) do
            n += 1
            if not serverHasRoom(info) then
            elseif type(jobId) == "number" and type(info) == "table" and info.id then
                pushCandidate(candidates, seen, info.id, visited)
            elseif type(info) == "table" and (info.id or info.jobId or info.JobId) then
                pushCandidate(candidates, seen, info.id or info.jobId or info.JobId, visited)
            elseif type(jobId) == "string" then
                pushCandidate(candidates, seen, jobId, visited)
            elseif type(info) == "string" then
                pushCandidate(candidates, seen, info, visited)
            end
            if #candidates >= limit then return n end
        end
        return n
    end
    for page = 1, 8 do
        local done, list = false, nil
        task.spawn(function()
            local ok, res = pcall(function() return browser:InvokeServer(page) end)
            if ok then list = res end
            done = true
        end)
        local t0 = tick()
        while not done and tick() - t0 < 1.2 do task.wait(0.05) end
        if not done or type(list) ~= "table" then break end
        local pageCount = ingest(list)
        if #candidates >= limit or pageCount == 0 then break end
    end
    return candidates
end

local function collectFromPublicApi(visited, limit)
    limit = limit or 50
    local candidates, seen = {}, {}
    local placeId = game.PlaceId
    for _, sort in ipairs({ "Asc", "Desc" }) do
        local cursor = nil
        for _ = 1, 5 do
            local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&limit=100"):format(placeId, sort)
            if cursor and cursor ~= "" and cursor ~= "null" then
                url = url .. "&cursor=" .. HttpService:UrlEncode(tostring(cursor))
            end
            local body = httpGetBody(url)
            if not body then break end
            local okJson, data = pcall(function() return HttpService:JSONDecode(body) end)
            if not okJson or type(data) ~= "table" or type(data.data) ~= "table" then break end
            for _, server in ipairs(data.data) do
                local id = server and server.id and tostring(server.id)
                if id then
                    local playing = tonumber(server.playing) or 0
                    local maxPlayers = tonumber(server.maxPlayers) or 12
                    if playing < maxPlayers - 1 then
                        pushCandidate(candidates, seen, id, visited)
                    end
                end
                if #candidates >= limit then return candidates end
            end
            cursor = data.nextPageCursor
            if not cursor or cursor == "" or cursor == "null" then break end
            task.wait(0.15)
        end
        if #candidates >= limit then break end
    end
    return candidates
end

local function pickServer(visited)
    for id, untilT in pairs(hopBlacklist) do
        if type(untilT) == "number" and untilT <= tick() then hopBlacklist[id] = nil end
    end
    -- Public API first (HttpGet works on Lynx; ServerBrowser often returns nil/hangs)
    local candidates = collectFromPublicApi(visited, 50)
    if #candidates == 0 then candidates = collectFromBrowser(visited, 30) end
    if #candidates == 0 then
        candidates = collectFromPublicApi({}, 50)
        if #candidates == 0 then candidates = collectFromBrowser({}, 30) end
    end
    if #candidates == 0 then return nil end
    return candidates[math.random(1, #candidates)]
end

pcall(function()
    GuiService.ErrorMessageChanged:Connect(function()
        local msg = GuiService:GetErrorMessage()
        if msg and msg ~= "" and lastHop.target and tick() - lastHop.at < 30 then
            hopBlacklist[lastHop.target] = tick() + 600
            lastHop.failedAt = tick()
        end
    end)
end)
pcall(function()
    TeleportService.TeleportInitFailed:Connect(function(_, _, _)
        if lastHop.target and tick() - lastHop.at < 30 then
            hopBlacklist[lastHop.target] = tick() + 600
            lastHop.failedAt = tick()
        end
    end)
end)

local function HopServer(delaySec)
    -- only hop while Auto Kill Boss is enabled
    if hopping then return end
    if not Settings.hop or not Settings.autoKill then return end
    hopping = true
    local retry = delaySec or 1.5
    task.spawn(function()
        notify("Hop", "Procurando servidor...")
        statusText = "Hop..."
        local startJob = tostring(game.JobId)
        local visited = loadVisited()
        local browser = RS:FindFirstChild("__ServerBrowser")
            or (RS:FindFirstChild("Remotes") and RS.Remotes:FindFirstChild("__ServerBrowser"))

        for tries = 1, 15 do
            if not alive or not Settings.hop or not Settings.autoKill then break end
            local target = pickServer(visited)
            if not target then
                if tries % 3 == 0 then
                    saveVisited({})
                    visited = {}
                    notify("Hop", "Limpando lista...")
                end
                task.wait(retry)
                continue
            end
            if hopBlacklist[target] and hopBlacklist[target] > tick() then
                visited[target] = true
                saveVisited(visited)
                continue
            end
            visited[target] = true
            saveVisited(visited)
            lastHop.target, lastHop.at = target, tick()
            notify("Hop", "Teleport " .. tostring(target):sub(1, 8) .. "...")

            local left = false
            if browser then
                for _, mode in ipairs({ "teleport", "join", "joinGame" }) do
                    pcall(function() browser:InvokeServer(mode, target) end)
                    task.wait(0.55)
                    if tostring(game.JobId) ~= startJob then left = true break end
                end
            end
            if not left and tostring(game.JobId) == startJob then
                local ok = pcall(function()
                    TeleportService:TeleportToPlaceInstance(game.PlaceId, target, lp)
                end)
                if not ok then
                    hopBlacklist[target] = tick() + 600
                    task.wait(retry)
                    continue
                end
            end
            for _ = 1, 10 do
                if not alive or not Settings.hop or not Settings.autoKill then break end
                if tostring(game.JobId) ~= startJob then left = true break end
                if lastHop.failedAt >= lastHop.at then break end
                task.wait(0.4)
            end
            if left or tostring(game.JobId) ~= startJob then
                notify("Hop", "Entrou em server novo.")
                break
            end
            hopBlacklist[target] = tick() + 600
            task.wait(0.3)
        end
        hopping = false
        if tostring(game.JobId) == startJob then
            notify("Hop", "Falhou neste ciclo.")
        end
    end)
end

local function joinTeam()
    pcall(function() invokeCommF("SetTeam", "Pirates") end)
end

-- ─────────────────────────────────────────────
-- Farm loop — waits for spawn, no blind travel
-- ─────────────────────────────────────────────
local alive = true
local farmThread
local statusText = "Idle"

local function stopFarm()
    if farmThread then
        pcall(function() task.cancel(farmThread) end)
        farmThread = nil
    end
    stopMover()
    statusText = "Idle"
end

local function startFarm()
    stopFarm()
    if currentSea() ~= 3 then
        notify("Boss Farm", "So Sea 3 por enquanto.")
        return
    end
    farmThread = task.spawn(function()
        local waited = 0
        while alive and Settings.autoKill do
            local name = Settings.boss
            local boss = findLiveBoss(name)

            if boss then
                waited = 0
                statusText = "Fighting " .. name
                local bhrp = boss:FindFirstChild("HumanoidRootPart")
                local hum  = boss:FindFirstChildOfClass("Humanoid")
                if bhrp and hum and hum.Health > 0 then
                    ensureBuso()
                    equipWeapon()
                    local h = tonumber(Settings.height) or 22
                    toTarget(bhrp.CFrame * CFrame.new(0, h, 0))
                    AttackAOE(80)
                end
            else
                -- boss not spawned
                statusText = "Waiting " .. name
                stopMover()
                waited += 0.5
                if Settings.hop and waited > 6 then
                    HopServer()
                    waited = 0
                    task.wait(3)
                end
                -- do NOT fly to spawn marker when waitSpawn is on
                if not Settings.waitSpawn then
                    local pos = getSpawnPosition(name)
                    if pos then
                        local hrp = getHRP()
                        if hrp and (hrp.Position - pos).Magnitude > 100 then
                            toTarget(CFrame.new(pos + Vector3.new(0, 15, 0)))
                        end
                    end
                end
            end
            task.wait(0.12)
        end
        stopMover()
        statusText = "Idle"
    end)
end

-- ZzkHub / Maré • visual component. No network, fonts or uploaded images required.
local function mountPanel(host)
    local Input = game:GetService("UserInputService")
    local Tween = game:GetService("TweenService")
    local makeSize, v2, hex = UDim2.fromOffset, Vector2.new, Color3.fromHex
    local top, mid = v2(0,0), v2(.5,.5)
    local regular, bold, strong = Enum.Font.Gotham, Enum.Font.GothamBold, Enum.Font.GothamMedium
    local values = table.clone(host.values)
    values.animations = values.animations ~= false
    values.theme = values.theme == "Claro" and "Claro" or "Escuro"
    values.opacity = math.clamp(tonumber(values.opacity) or 85,0,100)
    values.blur = values.blur ~= false
    local function usableKey(name)
        if type(name)~="string" then return false end
        if #name==1 and name:match("^[A-Z]$") then return true end
        local f=tonumber(name:match("^F(%d+)$"))
        if f then return f>=1 and f<=12 and name=="F"..f end
        return table.find({"LeftControl","RightControl","LeftAlt","RightAlt","LeftShift","RightShift",
            "Insert","Home","End","Delete","Zero","One","Two","Three","Four","Five","Six","Seven","Eight","Nine"},name)~=nil
    end
    values.keyBind = usableKey(values.keyBind) and values.keyBind or "G"
    local links, motions, paint = {}, {}, {}
    local disposed, closing, shown, compact, binding = false, false, true, false, false
    local drag, menu, blur, artwork, lastNotice
    local selected, revision = 1, 0
    local W, H, scale, mobile, headerH, fullH = 820, 510, 1, false, 76, 510
    local disconnect, closeMenu, resize, updateBlur, stopBinding, renderKey, conceal
    local dark = {
        bg="0D0E19", card="151624", line="2B2D40", border="403E5D",
        surface="1C1D2E", track="37394E", ink="F6F5FF", dim="ACAEC7", soft="C6C7DF",
        field="10111C", softAccent="24203D", accent="B399FF", accent2="8C60FF", focus="8064D9",
        tab="342956", popup="1C1D2E", hover="AD91FF", off="E4E4F7", danger="FF90A3",
    }
    local light = {
        bg="F3F3FB", card="FFFFFF", line="E3E2F0", border="CBCADE",
        surface="E9E7F5", track="C7C8DA", ink="1A1931", dim="5A5B74", soft="494966",
        field="F6F6FC", softAccent="EDE7FF", accent="6038CC", accent2="7649F6", focus="8B64F8",
        tab="E8DEFF", popup="FFFFFF", hover="8763FC", off="FFFFFF", danger="BD2343",
    }
    local function tone(key) return hex((if values.theme=="Claro" then light else dark)[key]) end
    local function on(sig,fn)
        local connection=sig:Connect(fn)
        table.insert(links,connection)
        return connection
    end
    local function make(p,kind,name,props)
        local o=Instance.new(kind)
        o.Name=name
        for k,v in pairs(props) do o[k]=v end
        o.Parent=p
        return o
    end
    local function set(o,props) for k,v in pairs(props) do o[k]=v end end
    -- Only the newest transition on each property can finish.
    local function move(o,props,dt,done,style,direction)
        if disposed then return end
        local prev=motions[o]
        if prev then
            for k in pairs(props) do
                local tween=prev[k]
                if tween then tween:Cancel() end
            end
        end
        if not values.animations or dt<=0 then
            set(o,props)
            if done then done() end
            return
        end
        local tw=Tween:Create(o,TweenInfo.new(dt,style or Enum.EasingStyle.Quart,direction or Enum.EasingDirection.Out),props)
        local slots=motions[o] or {}
        motions[o]=slots
        for k in pairs(props) do slots[k]=tw end
        tw.Completed:Once(function(state)
            for k in pairs(props) do if slots[k]==tw then slots[k]=nil end end
            if not next(slots) and motions[o]==slots then motions[o]=nil end
            if state==Enum.PlaybackState.Completed and done and not disposed and o.Parent then done() end
        end)
        tw:Play()
    end
    local function register(o,fn)
        paint[o]=fn
        fn(0)
    end
    local function color(o,prop,token)
        if not token then return end
        if type(token)=="string" then
            register(o,function(t) move(o,{[prop]=tone(token)},t) end)
        else o[prop]=token end
    end
    local function paintTheme()
        for obj,fn in pairs(paint) do
            if obj.Parent then fn(.16) else paint[obj]=nil end
        end
    end
    local function round(o,r)
        if r then make(o,"UICorner","Radius",{CornerRadius=UDim.new(0,r)}) end
        return o
    end
    local function edge(o,c,t,a)
        local line=make(o,"UIStroke","Edge",{ApplyStrokeMode=Enum.ApplyStrokeMode.Border,Thickness=t or 1,Transparency=a or 0})
        color(line,"Color",c)
        return line
    end
    local function gradient(o,a,b,angle)
        return make(o,"UIGradient","Light",{Color=ColorSequence.new(hex(a),hex(b)),Rotation=angle or 90})
    end
    local function pane(p,name,x,y,w,h,c,r,z,alpha,kind)
        local o=make(p,kind or "Frame",name,{Position=makeSize(x,y),Size=makeSize(w,h),
            BorderSizePixel=0,BackgroundTransparency=alpha or (c and 0 or 1),ZIndex=z or 1})
        color(o,"BackgroundColor3",c)
        return round(o,r)
    end
    local function label(p,name,text,x,y,w,h,size,c,f,align,z)
        local o=make(p,"TextLabel",name,{Position=makeSize(x,y),Size=makeSize(w,h),BackgroundTransparency=1,
            Font=f or regular, TextSize=size, Text=text, TextXAlignment=align or Enum.TextXAlignment.Left,
            TextYAlignment=Enum.TextYAlignment.Center,TextTruncate=Enum.TextTruncate.AtEnd,TextWrapped=false,
            RichText=false,ZIndex=z or 4})
        color(o,"TextColor3",c or "ink")
        return o
    end
    local function button(p,name,x,y,w,h,z)
        return make(p,"TextButton",name,{Position=makeSize(x,y),Size=makeSize(w,h),BackgroundTransparency=1,
            Text="",BorderSizePixel=0,AutoButtonColor=false,Active=true,ZIndex=z or 6})
    end
    local function div(p,x,y,w) return pane(p,"Rule",x,y,w,1,"line",nil,3,.18) end
    local function line(p,x,y,u,v,t,c,z)
        local dx,dy=u-x,v-y
        local q=pane(p,"Ink",(x+u)/2,(y+v)/2,math.sqrt(dx*dx+dy*dy)+.9,t,c,t/2,z or 3)
        q.AnchorPoint=mid
        q.Rotation=math.deg(math.atan2(dy,dx))
        return q
    end
    local function dot(p,x,y,d,c,z,a) return pane(p,"Dot",x-d/2,y-d/2,d,d,c,d/2,z or 3,a) end
    local function ring(p,x,y,d,c,t) return edge(dot(p,x,y,d,nil),c,t) end
    -- Monoline symbols built from native objects, independent of emoji coverage.
    local function icon(p,kind,x,y,c)
        local g=pane(p,"Icon_"..kind,x-11,y-11,22,22,nil,nil,4)
        local function path(...)
            local pts={...}
            for i=1,#pts-3,2 do line(g,pts[i],pts[i+1],pts[i+2],pts[i+3],1.75,c) end
        end
        if kind=="target" then
            ring(g,11,11,14,c,1.7)
            dot(g,11,11,4,c)
            path(11,1,11,5) path(11,17,11,21) path(1,11,5,11) path(17,11,21,11)
        elseif kind=="sliders" then
            for _,v in ipairs({{5,7},{11,15},{17,10}}) do
                local cy,cx=v[1],v[2]
                path(3,cy,cx-2,cy) path(cx+2,cy,19,cy) ring(g,cx,cy,4,c,1.5)
            end
        elseif kind=="layers" then
            path(2,7,11,2,20,7,11,12,2,7) path(2,11,11,16,20,11) path(2,15,11,20,20,15)
        elseif kind=="waves" then
            path(2,9,6,7,11,9,16,7,20,9) path(2,15,6,13,11,15,16,13,20,15)
        elseif kind=="display" then
            edge(pane(g,"Display",2,4,18,12,nil,2),c,1.6)
            path(11,16,11,19) path(7,19,15,19)
        elseif kind=="spark" then
            path(9,3,11,9,17,11,11,13,9,19,7,13,1,11,7,9,9,3)
            path(17,2,17,7) path(14.5,4.5,19.5,4.5)
            dot(g,17,17,2.8,c)
        elseif kind=="key" then
            edge(pane(g,"Keyboard",1,5,20,13,nil,2),c,1.6)
            for i=5,17,4 do dot(g,i,9,1.9,c) end
            path(7,14,15,14)
        elseif kind=="blur" then
            path(11,2,5,10,4.5,13,5.5,16.5,8,19,11,20,14,19,16.5,16.5,17.5,13,17,10,11,2)
            path(8,13,8.8,15,11,16)
        elseif kind=="swords" then
            path(3,3,6,4,16,14,14,16,4,6,3,3) path(12,18,18,12) path(16,16,19,19)
            path(13,8,17,4,20,3,19,6,15,10) path(8,13,3,19) path(4,12,10,18)
        elseif kind=="shuffle" then
            path(2,5,6,5,15,17,20,17) path(17,14,20,17,17,20)
            path(2,17,6,17,9,13) path(12,9,15,5,20,5) path(17,2,20,5,17,8)
        elseif kind=="tick" then path(4,11,9,16,18,6)
        elseif kind=="chevron" then path(6,9,11,14,16,9)
        elseif kind=="close" then path(5,5,17,17) path(5,17,17,5)
        elseif kind=="minus" then path(4,11,18,11) end
        return g
    end
    local function hover(hit,face,base,to)
        local function go(t) move(face,{BackgroundTransparency=t},.14) end
        hit.MouseEnter:Connect(function() go(to) end)
        hit.MouseLeave:Connect(function() go(base) end)
    end
    local function rowHit(p,name,x,y,w,h)
        local b=button(p,name,x,y,w,h)
        local sheen=pane(b,"Highlight",1,2,w-2,h-4,"hover",10,1,1)
        hover(b,sheen,1,.934)
        return b
    end
    local function change(k,value)
        if disposed or closing or values[k]==value then return end
        values[k]=value
        host.change(k,value)
    end
    local viewport=pane(host.screen,"Viewport",0,0,1,1)
    viewport.Size=UDim2.fromScale(1,1)
    local shell=pane(viewport,"Shell",0,0,W,H)
    local fit=make(shell,"UIScale","Fit",{Scale=1})
    local surface=pane(shell,"Surface",W/2,H/2,W,H)
    surface.AnchorPoint=mid
    local zoom=make(surface,"UIScale","Zoom",{Scale=values.animations and .941 or 1})
    local shadows={}
    for i=1,4 do
        local ext=2+i*4
        local sh=pane(surface,"Shadow",-ext,7-ext,1,1,hex("040312"),18+ext,1,1)
        shadows[i]={shape=sh,ext=ext}
        sh.Size=UDim2.new(1,ext*2,1,ext*2)
    end
    local panel=pane(surface,"Panel",0,0,W,H,nil,18,3,1,"CanvasGroup")
    panel.GroupTransparency=1
    panel.Active=true
    local bg=pane(panel,"Background",1,1,W-2,H-2,"bg",17,1)
    bg.Size=UDim2.new(1,-2,1,-2)
    local border=edge(bg,hex("FFFFFF"),1,.21)
    gradient(border,"9382DC","3F3F62",48)
    local cap=pane(panel,"Header",0,0,W,76,nil,nil,8)
    local grip=button(cap,"Move",0,0,W-116,74,2)
    grip.Selectable=false
    local brand=pane(cap,"Brand",24,18,40,40,hex("FFFFFF"),12,4)
    gradient(brand,"B792FF","5C29D6",60)
    edge(brand,hex("E0CEFF"),1,.64)
    for _,v in ipairs({{11,12,29,12},{29,12,11,28},{11,28,29,28}}) do line(brand,v[1],v[2],v[3],v[4],4,hex("FFFFFF")) end
    local word=label(cap,"Wordmark","",76,13,120,50,23,"ink",bold)
    word.RichText=true
    register(word,function()
        word.Text='Zzk<font color="#'..(if values.theme=="Claro" then "7446E8" else "BDA3FF")..'">Hub</font>'
        word.TextColor3=tone("ink")
    end)
    local function windowButton(name,kind)
        local o=pane(cap,name.."Face",0,20,36,36,kind=="close" and "danger" or "hover",10,8,.953)
        edge(o,"border",1,.48)
        icon(o,kind,18,18,"soft")
        local hit=button(o,name,0,0,36,36)
        hover(hit,o,.953,.83)
        return hit,o
    end
    local mini,miniFace=windowButton("Minimize","minus")
    local quit,quitFace=windowButton("Close","close")
    local plus=line(miniFace,18,11,18,25,1.8,"soft",4)
    plus.Visible=false
    local tabs=pane(cap,"Tabs",261,16,298,44,"field",13,7)
    edge(tabs,"line")
    local activeTab=pane(tabs,"Selected",4,4,148,36,"tab",10,2)
    edge(activeTab,"focus",1,.48)
    local tabHits,tabLabels,tabIcons={},{},{}
    for i,item in ipairs({{"TabBoss","Boss Farm","target"},{"TabConfig","Ajustes","sliders"}}) do
        local x=i==1 and 4 or 152
        local b=rowHit(tabs,item[1],x,2,i==1 and 148 or 142,40)
        local ico=icon(b,item[3],i==1 and 27 or 33,20,"dim")
        tabIcons[i]=ico
        tabLabels[i]=label(b,"Name",item[2],i==1 and 47 or 53,0,97,40,14,"dim",bold)
        tabHits[i]=b
    end
    local body=pane(panel,"Body",0,76,820,382,nil,nil,3,nil,"ScrollingFrame")
    set(body,{ScrollingDirection=Enum.ScrollingDirection.Y,CanvasSize=makeSize(0,382),ScrollBarThickness=4,
        ScrollBarImageColor3=hex("9673E8"),ScrollBarImageTransparency=.28,ClipsDescendants=true,
        ElasticBehavior=Enum.ElasticBehavior.Never,Active=true})
    local left=pane(body,"Workspace",28,12,444,356)
    local leftScale=make(left,"UIScale","Size",{Scale=1})
    left.ClipsDescendants=true
    local rail=pane(left,"Pages",0,0,888,356)
    local main=pane(rail,"Boss",0,0,444,356)
    local cfg=pane(rail,"Configuration",444,0,444,356)
    cfg.Visible=false
    local function card(p,n,x,y,w,h)
        local face=pane(p,n,x,y,w,h,"card",16)
        edge(face,"line")
        gradient(face,"FFFFFF","F0F0F9",80)
        return face
    end
    local right=card(body,"Interface",492,12,300,356)
    local rightScale=make(right,"UIScale","Size",{Scale=1})
    local foot=pane(panel,"Footer",0,458,W,52,nil,nil,5)
    div(foot,0,0,1).Size=UDim2.new(1,0,0,1)
    local hint=pane(foot,"Shortcut",28,13,28,26,"surface",7)
    edge(hint,"border")
    local center=Enum.TextXAlignment.Center
    local rightAlign=Enum.TextXAlignment.Right
    local keyHint=label(hint,"Key","G",0,0,28,26,13,"ink",bold,center)
    local hintText=label(foot,"Hint","Ocultar painel",67,0,101,52,13,"dim",strong)
    local ver=label(foot,"Version","ZzkHub  v1.1.0",640,0,150,52,13,"dim",strong,rightAlign)
    local notice=pane(foot,"Notice",246,8,358,36,"softAccent",10,5)
    local noticeText=label(notice,"Message","",10,0,338,36,13,"accent",strong,center)
    notice.Visible=false

    -- Artwork stays local. If editable images are unavailable, the geometric
    -- night sky underneath still gives the title a contrasting background.
    local hero=pane(main,"Sea",1,1,442,134,hex("FFFFFF"),15)
    gradient(hero,"090C22","533B96",8)
    edge(hero,hex("554586"),1,.2)
    local fallback=pane(hero,"Sky",0,0,442,134)
    for i=1,38 do
        dot(fallback,18+(i*97)%402,10+(i*i*59)%88,1.6,hex("DAE3FF"),1,.22+(i%5)*.12)
    end
    for i=5,1,-1 do dot(fallback,349,59,57+i*10,hex("BBA2FF"),1,.93) end
    gradient(dot(fallback,349,59,69,hex("FFFFFF"),2),"FFFEFF","BAA1FF",70)
    for i=1,7 do
        line(fallback,225+((i*41)%92),94+i*4,410-((i*19)%52),94+i*4,1.5,hex("8874CA"))
    end
    local function drawSilhouette()
        local ink=hex("16112F")
        local function mast(x,y,w)
            line(fallback,x,y,x,91,2,ink,4)
            line(fallback,x,y+1,x+10,y+3,2,ink,4)
            for j=0,1 do
                local a=y+7+j*19
                local s=w+j*4
                line(fallback,x-s/2-2,a,x+s/2+2,a,1.6,ink,4)
                pane(fallback,"Sail",x-s/2,a,s,15,ink,3,4).Rotation=-6
            end
        end
        mast(317,47,18)
        mast(348,27,26)
        mast(379,42,19)
        line(fallback,283,80,310,91,2,ink,4)
        line(fallback,287,81,317,49,1,ink,4)
        line(fallback,318,49,348,29,1,ink,4)
        line(fallback,348,29,383,46,1,ink,4)
        for j=0,5 do pane(fallback,"Hull",298+j*3,88+j*2,102-j*5,3,ink,1,4) end
        pane(fallback,"Deck",370,82,22,9,ink,1,4)
        for j=0,5 do dot(fallback,352+j*6,93,2,hex("FFC789"),5) end
    end
    local poster=round(make(hero,"ImageLabel","Ship",{Position=makeSize(0,0),Size=UDim2.fromScale(1,1),
        BorderSizePixel=0,BackgroundTransparency=1,ZIndex=3,ScaleType=Enum.ScaleType.Crop,Visible=false}),15)
    local function drawArt()
        local src=table.concat({
            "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",
            "R0cOGISEDg0TKy0tMSsxHjkeHh9NOho9AAAAAAAAAAAAAAAAAAAAAEgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASEgAAEgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEBAQEBAQEB",
            "AQMDAwEAAAEAAQMCAQECAgIDAgIBAgEDAQECAgICAgMCAgIBAQIBBAIEAgQEBAMEBAICBgcKCQgICAgICAwNGA0NCwgHBwkGBgkICgUFBQQFBgQEAgQEBAIFBQICAgQEBQIEAgQGBgYGBQYG",
            "BgYGBQYGBgcHDhISEhIQEhJCExMZPxsbPj4ZUxk/Gxo/EgsLDBUMDAwLGBgODhgYDhERQlMbHD4ZExMTGRwbGxxDHiwgKiEoKCMiYignSWNjJkklYiosISkpNysxLTExMSszNDVKTF1caGhw",
            "eVCJiIiJiYmJiImJlZWVlZWJlZaWl5eXmKeolpepoZaWlpeomKmpqamhlpWWi3p/jIyAd42apZuSbXOOb2hcjkUWVkpcW0o2Nao2NDg4OJAtMHQ5OU1NTTlNH047PT4/Pz9AE0FCEhKjEaMQ",
            "EBAQDg5HDg4ODkdHR0cODg4OR0cQOh8tMTgrHjAxTTs8Gj09AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASAAASABIAAAASAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAQEBAQEBAQEDAQMBAQEAAAEBAQEBAgECAQECAQIDAQECAQICAgICAgIEAgICAgECAgMEBAQCBAIEBAIEAgIEBgcJCAgICAgMCw0NCwsLCQwMCQoICAgHBAYEBQUFBAQEBAQDBAIDBAUF",
            "BQUCAwEFBQYGBgQGBgYGBgYGBwcHCQ4SEkISEkJCQhMTGT4+GhoaGz4bGhwaGhELCwwMDAsNGA4ODw4OEUITEz8+Pj4+GRkZGxobGxxDHSAsLCEoKCcnJScoJkkmJiViKiAgLCsrKy0xMTEx",
            "KzM1NkpZXGdocH+riIiJiYmJiIiIiZWHh5WVlZWHl5eprKynma2ZrKepmKmVlaSkqamWlpaWlqGWlZarrn9/jIB/pY92cXZ2aGhmZ4+cDxZXN0pKNkVXVFRXV3QyLjB0OTk5OTk5OU08PT4+",
            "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",
            "l6GhoYm8nF95f4x3jXZxb2hnXFxcXFtdTEo1NDQ4ODIxMjIxLS29LzlOTr48PT2/Pj4/Pz8/Pk9PT0FBQUFCEhISEhIREUcfMU07H3RAEj8xOC0wOTktHjs7OjwaPj4bAQABAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQABAQEBAQEBAQEBAQEAAQEAAQEBAQEBAQEBAQEBAQECAgICAgQEAwMEAgQCBAICAgICAgIEBAUEBAUF",
            "BAICBQIEBAYGBgYGBAUFBAQEBQQEBgUEAgUGBwoIDBUVDAsLCwwMCQYHBwYGBgcGBgYGBgUFBAYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwoKCggMDkITQg0NUz8+Pj8bHBsaDw0Y",
            "GA4YDg8PEBJCQkITE0ITQBxDGkMdQxwcHx0dHiEoJSglJklJJiclJCMoIykpKSouMS4uLjErKzM0NktbZmh3q4iJh4mJlpaVl5epqaippJWVlYmJh4eWlqmpqampqamnrKyLi6yXqamXqKmW",
            "h4eWh4eVlZWWlpaWlpahlcC8wcK5eXmMd3d2cG9oZ1xbWUxLSjY3NTU0MysrKzEuLS0vOU1OTjo8PD09Pj4+Pj8/P0BPT09AQaMQQT+jEKNBEE01M4N0L3RAPTAtMHQ5MDAwOjo6Oxo+Phsb",
            "AQAAAAAAAAAAAAAAAAAAAAEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAEBAQEBAQEBAQAAAQEAAQEBAQEBAQEBAQEBAwECAgICAwICBAMDAgQEBAIC",
            "AgICAgQFBAQEBQUFBAUCAgQEBAQGBgQFBQYGBgYGBgQFBAQEBQUFBQYHCggVFQwNGA0LDAoGBwcGBgYGBQUGBgUGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHCgcKBwcKCgwYDw0K",
            "CBFAPhobGhwaEwsYDg4PQqMPDrA5HR1DE0AbGR8dHB1kITkfHSAqIWIjJCUnSUlYJyMiI2JiKWIhKysrLi0uLisrMzU2S1tnaHiGiImVlZWWl4epmJinqJaJh5aHh4eViZWWlZaXl6moqaes",
            "rIusp6ihl5eXqKiol5eXh4eHlZWVlpepqam7wMPDxMXGuYx5f4x3dnFvaGdcW1tMS0o2Sjc0MjI0Ky4tLS8eOU1OnTo8PD09Pj4+Pj4/Pz8/QEBCP3QwNDYwTj0SQDkxMjA5ojk5dE07Lzkw",
            "LU06Ojo6GhsbGz06AQEAAAAAAAAAAAAAAEgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBAQAAAAABAQEBAQEBAQEBAQEBAQEBAQEBAQMBAQEBAgICAwIC",
            "AgIDBAICAgQEBAICBAICBAIEBQUFBAUEBAUFBAQFBAQEBAQEBAYGBgYGBgYGBgQGBgYGBQYFBQYHCQkJCAwLCwsMCgcKBwYGBgYGBgYGBgYGBgYGBgYHBwcHBgYGBwcHBwcHBwcHBwcHBwcH",
            "CgoKCgoJCQoKCgkICRg+U6MTGxoaGkAPDw8TGlMSEhkgHSAeHBsdOUNDHStiLB0dKiMjkyNiKEknSSYmKGJiYioqISoqLC4uLS0tLiszNDZLW2hox6CIiZWkpJeXl6momJiplompi6uWlZWV",
            "oZeWl5eWl6mYqZepp7esp5iXlpakqai2u5eXh5aWlpWVqaGomKnIxcnKr8rDhcu5gIyMmpqadmhnXFtbTExMSjU0MzQyLi0tLx45OU1OTr46PD09PT0+Pj4+Pz8/QEEfNltMNjQzMi07zHQ0",
            "MXR0dB5NOz05OU05TTs6Ojs9Ghs9Oh8fAQAAAAAAAAAAAAAAAAAAAABIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQAAAQEBAQEBAgICAQMBAQEBAQEBAQEB",
            "AQECAQECAgMCAgICAgICBQUCBQUFBQQEBAIEBQQEBAUEBAUEBgUEBQUEBAUGBgQEBgYGBgYGBgQGBAYGBgUFBgUFBQYFBgcKCQkIFQsYGAwJCAoGBgYGBgYGBgYGBgYHBwYHBwcHBwcHBwoK",
            "CgcHBwcHBwcHBwcKCgoKCgoJCQkJCAgIFQtCPxIYET8aHBw+EQ9CUxMTzR0eICAqICBkLB0dIShiLCAhIycnJSgnJklYWCclI2JiISohISwsLCwtLi4uKzM1qkpaZiZeiYiJiZWkqamXl5ep",
            "l4mJlpeLrKmpmKyhqKeXlpe7l6iXqbaWl5aXp5ihqZeWqamppJaWlYeklpakoampl8DFzrKmprS8p6t6gIC5d4/Pcm9oZ1xcW11MSjU1MysxLi29Lx45OdBOTr46PDw8PT09PdE+Pj4/OzZL",
            "W0xKNDg4kDErMjQ0LTB0HjpUO01NTTk5Ojo6Oz0aPTofHx8fAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAEAAQAAAAABAQEBAQEBAQEB",
            "AQEBAQEBAQEBAQEDAwICAQEBAgICAgICAgQEAgICBAQFBAQFBAQGBQYFBQUFBgYGBQQFBQQEBAUGBgYGBgYGBQYGBgYEBAQEBAYGBgUGBQQGBAYHCggICAkJCxgNFQwMCgYGBgYGBgYGBgYG",
            "BwcHBwcHBwcHBwcKCNIVCgoKCgoKCgoKCgkJCgkICAgIFRUVDAwMDhNADg5TGxsaPhMSQhsdHSAgZCOTYiwsLCEpIygnKCMjJyYnJyZJSVhYSScnJSMjISoqLCwtLS0tLjGQMjQ2S1pnJ16J",
            "iYmIiZeYrJiWl6GXlaeZq6mZmZmLma2ZqaiYqZepl5aVlpaklaSku5apmKe2lpeXh5WVlZWHlpaWl6mkxdOKirzUnsHAqcDGX3KynJHE1YFxb2hnXFlKSko0MisxLi0vL3Q5TU1OTk5OnTs8",
            "PD09PRsbv1Q/S2dbW0s3NTQ0kC0uMSstdHQwOtE6TU1NHjk6Ozs9G1Q8H01NTU0fAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEAAAAAAAAAAQEB",
            "AQMBAQEBAQMDAQEBAQEBAQEBAQEBAQEBAgICAQMBAgICAwMCAgQFBAIFBAQEBAYGBgUGBgYGBgUFBgYGBgYGBAYFBAYGBgYGBgYGBgYGBgYGBgYEBAYGBgYGBAYGBgQFAgUHCQkKBxQLCw0Y",
            "GAgKBwYGBgYHFAYGBwcHBwcHBwcHCgoHCghXCAoKCgoKCQkJCQcKCAgIFRUVDAsNCwsLCwsPEg4YEhsbGhobGhwdKipiKCYnYmIhIycmKCgmJyUlJiYmSWNjY2NjSSclJygjISoxLS0tLS0u",
            "MTIyNKpKWWYnXoiVh4mWmKysmIeHlqGWq3ytra2Zra2tra2traynrKyLrKSJlpaoq6iXqaiYp6eXlaSklZWVlZWVh5ahl5bFxaSklZ+vksnWwZsWngkREXJ3mo1wcWhmW1lLSjUzMjLXLi29",
            "Ly85OTlNTU5OnZ2dPD08PT09PdEfW1xcW0o2NjUrLS0tLS90dDA5GjsfTTkwMDo9PT09O04fTU1NTZ09AQAAAAEBAAAAAAAAAAAAAAAAAAAAAAABAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AQEAAQEAAAEBAQEBAQEBAQEBAQIDAwEBAQEBAQEBAQEBAQICAQECAwICAgICAgICBQQCAgIFBQQFBQYGBgYGBgYGBgYGBAYGBgYFBQYFBQQGBgYGBgYGBgUGBgYGBgYGBAUFBgYGBgYEBQQF",
            "BQUCBQYHBwYHBwcIDQ4YCwkHBgYHCQcHBwcHBwcKBwoKCgoKCgoHCwwKCgoICBUIB21WChUICBUMCwsNDQsLDQ0LGA4OGBEbPxscHBpDIGRiIyclKCgoJyZJJiUnJicmSSZJbm5uYyZJJigo",
            "JSMhISsxLS0tLS0uMTI0NUpZZibHiZWHiZart6yolYeWoZaKrYut2Hx8fNh8fHytmZmLrIuLqKmWl6msi4uLrKenmKiplZWViZWVlZWVh5WVlcXAl8DZydqSDNuwVFVVVLBVVHd3d42BcWhm",
            "W1lLSjU1MzKQLi0tvS90dDlNTU5OnZ2dOzs7O506PZ1LXGZcTEpKNTIxMTEtMC8vdHQ6O005Hh50TTs7OztOTU1NTU0fOz09AQAAAAEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAAA",
            "AAAAAAAAAAAAkgEAAQEAAQEAAAABAQIBAQEBAQEBAQEBAQEDAQEBAQEBAQMCAQMCAgIEAwICAgECAgMEBQICBQUFBQUFBQYFBQYGBgYGBgYGBgYGBgYGBgYGBQYGBQYGBgYGBgYGBgQGBgQE",
            "BAYFBgYEBgQEBAQFBgQGBgYGBgYGBgYGBwwYDhgIBwcHBwcHBwcHBwoKCgoKCgoKCgoJCQkICgoICAgVCmwRFQgIFQwLDQ0YGBgYGIQODoQODw9TGRkbQ0NDIGJkZGIpKCYmJibc3NzcY0lj",
            "Y0ljY2PcJycnJSMjKyEhISstMDAtLS4ukDI1SkxlJ3igiZaJlpiYp6GVpJWXl6mtra182Nit2Nh8fK2Zi6yLmYuLl6SkqYusi4uLrKeYmKiolqSklZWHlpaJiKDdvLzJr20M2w9CVrAbVWxV",
            "VVVHcnl3jHeNcWhnXFtZS0o1NDMykC4uLb0vL3SiTU3QTp2dH506Ojo70TZoXFxcXUw2KysrMS0wMDAvdDBNOR50Lx5NTjo6H005TU1NTTo9VBsaAQEAAQAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAQAAAAAAAAAAAAAAAAAABgEBAQEBAQEBAAABAQEDAQEBAQEBAQEBAQEBAQEBAQEBAQICAgICAgQEAwQDBAICAgIEBAICBQUFBQQFBQUFBgYGBAYGBgYGBgYGBgYGBgYGBgYGBgYG",
            "BgYGBQYEBAYEBAQGBgYEBAYEBAYEBgQGBgYGBgYGBgYGBgYGBgYKCw4YBwcHBwcHBwcHBwoJCQkKCgkKCgkKCgoICAgICBUIFQoNDRgLDQ0ODg4ODg8ODw8PDw9GRkIZGT4+GhxDHiwgICpk",
            "Iycm3GOubm6uY2NJSSYmSdwnKCgoNyEsLCwsKiwtMDAtLS4xMjQ2S1tnjYaIoYeWq6yslZWHlZipp63Y2HvY2NjY2NjYrZmLrKyZra2Zp6mkqYuLi6ynqKeYqaioqaGXh4eHlonAycmygoJX",
            "Oh+wVBtWVlWzbGyzs1VHaa6Af3eNcG9nXFtaTEqqNTQyMpDXLi29Ly90dDk5TU0woh9NTTo9MGZcXFxbXUorKysrLjAwMDAvdDAvLy8eHh9OOh85OTk5TU1NOz0bGzs6AQAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAEBAAEAAAAAAAEBAAEAAQAAAAEAAAEBAQEBAQEBAQEBAwEBAQEBAQEBAQEBAQEBAQEBAQMBAQICAgICBAQEBAQEAgIEBAQCBAUFBQUGBAQGBgYGBgYGBQYGBgYGBgYG",
            "BgYGBgYGBgYGBgYGBgYGBQYGBgYGBgYGBgYGBgYGBAYGBgYGBAYGBgYGBgYEBgYGBgYGBgkYGAoGBwcHBwcHCgoJCQkJCQoKCQkJCQkJCAgIFQwVFQwIDBgYDQ8ODg4PEmtGRmtCQkJCUxk+",
            "PhkbGhpDtSAgtbViKCgn3GOurmMmJiZJJicoJyYnIzcpISosICAsLjEeMC0tLt4yNKpLWmdvn4iXloeri4uhiYeHq62LrdjYe3vY2NjY2NjYrZmZma2tra2LtqipqIusi6ysmJiXxZ+pqamp",
            "l5WHlpWG3ckdc1QbOxFVQFURVbMRbBFVs1WExXyMf393jXBoZ1xbWUxKNjU0MzKQ1y4tLS90dKKioqLMdN+iOjo6OVtnXFxKTDIrKysuLTAwMDAwMC8wLx4eHzofTTk5TU0fTU06O1Q9Ojob",
            "AQAAAAAAAAAAAAAAAAAAAABIAAAAAAAAAAAAAQEAAQEAAAAAAQEAAAAAAAAAAAEBAQEBAQEBAAEBAQEBAQEBAQEBAQEBAQEBAQEDAgECAQICAgICAgIEBAQEAgQFBAQFBQUFBgYGBgYGBgYF",
            "BgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYEBAQGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHCQsMBwcHBwcKCQrSCQgICAgJCAgICAgICAgIFQwMDAwLCwsYGA9GRg9C",
            "QuBCU0JTU1MZGT7NzRwcHBoaHB0gICyTKCgoJmNjY9woKCcmI2IjkyMjISoqLCwsHh4sMDAvMC0tLiszqkpZZie6iJeXl5iLi6GJiZaZmYutfNjYrnt72Nh82NjYrZmZma2tmYuLmKenp7en",
            "rKysp5iXycC2qKmptqSVl5eJwx0fVFQ9VVVAVVYRs1ZWbBGzVlWExZZ+f3+Md4FvZ2VbXUxLSqo1MzIrLi4tLb29LpCizIMzg8w7Ozo6TUxoXExLSisrKy4uLS0tMDAwMDAwMB5NTk1NTTk5",
            "TU1NHxs9H50fGxIQAQABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEAAAAAAAAAAAAAAAAAAAABAQABAQEAAAEBAQEBAQEBAQEBAQEBAQEBAQEDAgEBAgICAgICAgQEBAQCAgQEBAUE",
            "BAQFBgYGBAYGBgUGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBgYJCgcHBwoHCgkJCQgICAgICAwMDBUICBUMCwsL",
            "CwsLC4QPDg9GRkJTQlMZGRk+U1MZzRzNzRwaPj4cHBofIOEoI2In3GNj3CckIycjKmIhICwgHR0gLCweOR45OR4vMC0tkDI0SllbJ3iJh6GWl6uYlpWklaytrK18rXzYe66u2Nh8fNjYra2s",
            "mZmst6yZrIusi6ynp6eYmJipyVCop6unqKmhpM7ZYVdUsFRVEVVVVRFWVhERbBEREbPb2YmreXl/d41x4mdcWllMSko1MzMykNcug9c2NjIuMzbXTU5OTjwxZlxoW0xKNTMrKzU1NCstMDAw",
            "MC0vTR9OH005OTlNTjs/QUCdHztAEBAQAQAAAQAAAAAAAAAAAAAAAAAAAAAAAQEAAAAAAAAAAQEAAAEAAAAAAAEAAAAAAAAAAAEBAQEBAQABAQEBAQEBAAEBAQEBAQEBAQEBAgICAgICAgIC",
            "AgQEBAQFAgQGBAYEBgYGBgYGBgYGBgYGBgYGBQUGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwcHBwYGBwoKBwoKCQkJCAgICAgI",
            "CAwMCwsVFQwLDQ0NDQ0NDQ4PDw8PEhlTGc0ZGRkZGRk+zc3NGT4+Gc21Q0MdLOEoKCjc3NzcJpNikyhiLCAgHR4gHh4sLR4fH01NOXQvLS0uMjM1SltmcIWIoZaWoamJiYeWpJmtra2tfNjY",
            "2HvY2NjYrdjY2NiLrYunp6est6y3t6y3p5ioqJiovKusrKyLp6i2wMBRGlRUVUBWEVVWVmwREWxsdWwREbPbyZWKmXl/d41xaGdcW1pZS0rjNTMzMjKQ16pMSqo1Mi05TdBOTr5bb2hoXFtL",
            "SjQ4Sko2OCstMDAwMHQfTk4fTTkvOTq/TxBAOh87TxBHEBAQAQAAAAAAAAAAAAAAAAAAAAAAAAABAQEAAAAAAAAAAQEAAQAAAQEAAAEAAAABAAEBAAEBAAEBAQEBAQEBAQEBAQEBAQEBAQEB",
            "AQEBAgICAgICAgQCAgICBAICBQQFBQQFBAUFBgYGBgYGBgYGBgUGBgUFBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcGBgcHBwcHBwcH",
            "CgoKCQkJCAgIDAwICAwLCw0NDQsLDQ0NDYSEhA4PD0ZGQhkZPhwZGVNTUxnNGUM6zc0aGhxDHSAqIWTh4Sfc3EkmJiNiKCkgHUNDHR1DHR06Tjo7H005HnQwLS6QMzVKWWYne4iWlpaXmKmV",
            "lpaWlqit2HyZ2Nh72NjY2Hx8fHzY2Niti6enmJioqKe3p7enmJipqaiYyaerq6yLi6fFwMXNVFRAs1UREVZsEWxsbGxsbHUREVYNpayZodh/f3eBb+JnXFtaTEtKSjU0MzKQ10tZSjMvojk5",
            "TdBOTr5bcGhnaFxcXDRKTDQxLS4tLS0wOR9OTTk5Hh46QBKjEkAbQBIQRxAQEBAQAQABAAAAAAAAAAAAAAAAAAAAAAAAAQEAAAABAQAAAQEAAAEAAQABAAAAAAABAQABAQAAAAEBAAABAQEB",
            "AQEBAQEBAQEBAQEBAQECAgICAgICBAQEAgICAgICAgQEBQUEBAQFBgYFBAUGBgUGBgUGBQUFBQYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYH",
            "BwcHBgcHBwcHBwoKCgoKCgkICAgIDAwMDAwNhIQODoQNDRgYhISEDg8PRkYSQlNTGRkZGRkZGRnNzc0+PhkcQ7UgKiEhYuEoKCgnJyZ2Jigj4R46HBwcOzocOzo8Ozo6Tk05dDAtLjEyNEpZ",
            "W2d3lomXlaGsmamklpaXqZiL2Ht7rq6u2Hx8fNh82HzYra2sqKioqaipl5eXqbe3qKioqamKyairq6ysrMbFu1FSVFRWVrMRbBFsEWxsVhFsbHURERERnMWZqZh+f5qNcG9oZ1xbWkxKSqo1",
            "MzQ0S1s2NS10dDk5OdBO0L5KaGhoJ1xoZktMSjEtLS0tLTA5TU05TTo5Tj8SEBM/QUIQRxAQEBAQEBASAQAAAAAAAAAAAAAAAAAAAAAAAAEBAAAAAAABAQAAAAAAAQAAAQAAAAAAAAAAAQEB",
            "AAEAAAEAAAAAAQEBAQEBAQEBAQEBAQEBAQEBAQICAgICBAIEBAQEAgQCAgQEBQUFBQUFBAYGBAYGBgYGBgYGBgUGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYG",
            "BgcHBwYHBgYHBgcHBwcHBwcHBwoHBwoKCQoKCgkICAgIDAwMCw0NDg8ODg8PDw8PDw4OD0ZGaxlCU1NTU1M+zc3NGRk+zVMTU0MrKiwrIyOUJyMnJiclIyMlKCPhKR06HBoaGhocPRo9PDs6",
            "Tk10Ly0tLjI0qktaZiZQiJeWl4uZrauVl6GWmdjY2Huurq6ue9jY2NjY2Nh8rauoqKinp6yLrJeWlqi3t7enqJeFybanp6erxlCnyFcbsLARVlZsbBFsEVZsVrNWEZxsVmxt28mnipd8jH93",
            "jXBvZ2VbWllLSqrkqmdbTDQyLi8vLx4eOU3QTU4wWUxdXVtoXEo2OC0uLi4tdDk5OR46QBM/QhISEkISoxCjEBAQEBAQoxISAQAAAAAAAAAAAAAAAAAAAAEBAAAAAAAAAAABAQEAAAAAAQAA",
            "AAABAAABAAEBAAEBAAEBAAABAAEAAQEBAQEBAQEBAQEBAQEBAQEBAQMBAgICAgIFBAQCBQQFBQUEBAUFBQYFBgYEBAYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwYG",
            "BwcHBwcHBgYGBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcKCgkJCQoJCQgICAgMDAwMDQ0NDQ4OD0ajo2sSa0ZCQkZrGRlTGRwZGRkZzRzNPhnNzRkZzR4qICAjJycnI2IjJycoYiFiISopKR4d",
            "Hxo+Gzo8PTs8OzqdTk0eLy2D1zI0SlllaHiVh5epi4uZfKiVqamY2Nh82Niurq6urth82NjY2NjYmZinqKiomKeLqJaWl5ist7enp7vFr4qptp/Gn6ynxlNUQFVWVlazVm2zERERGA4NhA51",
            "bW1ts226oamrfn+Md3FoaGdlWlpMSllZXFyqMtctLb0vL3QvHjlNTU1OdB41XVtcSzQ0Li4xLr05OTl0dDpPTxISEhISEhISEhKjo6MSEhKjoxISAQEAAAAAAAAAAAAAAAAAAAAAAAABAAAA",
            "AAAAAAAAAAEAAAAAAAAAAAAAAAAAAQABAAEBAQEBAAABAAEBAQEBAQEBAQEBAQEBAQECAgIBAgICAgQEAgQEBAUEAgIEBQUFBQUFBgYFBgYFBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYG",
            "BgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCtIKCQkJCAgICAgMDAwLDQsNDRgORkZGEmtGQkJTU1NTGVNTzR21HBzNzRxDHEMczRnNQx0dHSHhKCNiKiFi",
            "YiEgICwqKikpKh5FOj8/P508Gjs7OzpOTU10LS0ukDOq5VpmaFCIl6msmZl8rZepl5eZ2HytfNiurq572Nh82Nh8rditmJioqKmpl6mhlpapqLe3t6enqYrCysaKwMaomKupwhlUVVWzVrBV",
            "RoQRm22csrKlgq+wDQ0NRxeln4qWfH9/jF+OcGdmW1taW2ZaSjQyMtcuLS29vS8vdDk5TU1NTjlKXWdcNjYyLjExMDlNojAwO0FBQU9AQRISEhISEqPm5uaj5qOjo6MSAQEBAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEBAAEBAAEAAAABAAAAAQEAAQEBAQEBAQEBAQEBAQEBAQECAgIEAgQEBAQEBQICAgQEBQQEBQQFBAYGBgYGBgYGBgYGBgYGBgYGBgYG",
            "BgYGBgYGBgYGBgYGBgYGBgYGBgYGBwYGBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCtLSCQnSCAgVCAgMDAsNDQ0YDg4OD0ZrRkZGQkJTU1MZGRnNQ0NDQx7nQ7UgHh0fHBk+",
            "HEMgKuEjKSEsKiEqHh1DQx4gKyksQzCQQD8/Pxs9PTs6nZ1NTTkvLYOQMjQ2S9VneJWVqZiLma18rZiYqJiZfK3Y2NjY2Nh82Nh8fHyYqJmZq5inqKmptraWlpapqKioqKi2isPoysbT05ep",
            "ipi2wmBUQEBUs0ZUysPDvMSSvLyWhs7Gw8nKr23bvIWrmH5/eY6OgWhnZuJcW0uqqjU0MzKQLi4tLS0vdHSizE1Og0tnXGhMSjQxMTEwTcx0MC07EkBUOp0+EhISEkJCQRIS5hI/5hIS5ubm",
            "AQAAAAAAAAAAAAAAAAAAAAABAQABAAAAAAAAAAAAAQAAAAAAAAABAAAAAAEAAQABAAEBAAEBAQEAAQEBAQEBAQEBAQEBAQEBAQEBAQICAgICAgQEBAQEAgIFAgIFAgIFBQQEBQYGBgYGBgYG",
            "BgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCgoKCQkJCBcXCAgVFQgMDA0YDRiEDg4PD0IZU0JGa1NTU1MZGRxDQ0ND",
            "5ywgHioqHSBDzUNDtSoqISMnIywgLCogtUMcQyAgOR06GhoaPz8/Pj09O52dnR9NTXQvLS6QMqpKW2dvUIihp6yZra2tmaismaeLfNjYfHzYfK182NjYfHyri63YraynqKuYqZeHlpapqamX",
            "oaSfwMOvslHAwMCplZeW00awVVRgV7zdl4nDbJKRCeifmKi3rYu3mFDCxLzC6KWCUVFfmm9oZ2ZaTEtK46o1NDMy1y6DLS0vdHSizMyiNlxcW1xMNCsrkIN0LS0tME0fTS9NP0ESQkJCEkJC",
            "QUFBEhJBQUJCQkFCAQABAAAAAAAAAAAAAQAAAAAAAAAAAQAAAAAAAAAAAAAAAQAAAQABAAEAAAAAAAAAAAEBAQEBAQEBAQEBAQABAQEBAQEBAQEBAQEBAQEBAQICAgMEBAICAgICAgICAgIF",
            "BQYEBQYGBgYGBQQGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcHBwcHBwcHBwcHCgcHBwcHBwcKCgcHCgoKCgoHCgoKCgkJCQgICBcICAgIFQwMCw0YhA6EDg9rDx87YBkZ",
            "U1NTGRkZzUNDQ0O1ICoqIWQhKiodQyC1IClkKCUjYiogLCwdQxwcOR4dtTocPj4bPz8/VD07O52dTk1Noi8vLS4yNDZL1Wh3homhqYutra2rt5isi6yt2HvYfK2trXx82NjYfHx8fK3YfHyZ",
            "ma2LoZaWlpeptqmppMDFiMCybcWVhcbJ6MnFwBtXVGDKn6SpiorA6JySyp+fqZ/IwuhRysSykummtLJyd3JyjXBoZ1xbWkxLSqo1MzIy3tcuLb0vdDmDSjQ2Z2hcXFk1MisrkDGQKy10MC8w",
            "oj1AEkFBQkFBQUFBQUFBQUFBQUFBQUFBAQEBAQEAAAAAAQEBAQEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEBAQEBAAEAAAAAAAABAAABAQEBAQEBAQEBAQEBAQEBAQEBAQEBAgIBAQIBAQIC",
            "BAQCAgIDBAICAgIEBAQFBAQGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcHBwcHBwcHBwcKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCQkJCAkICAgICAwVDAsLDQ0N",
            "hIQYDg4PRmBgRlMcQ0PNGc3Ntee15+cgICpkZCoqHR21tbUqKWIjJyjhZCwgICC1Pj8avkMcPlNPT0A/Pz8+0T09OjqdzE05dC+9LZAyNUpZZm97iZaprJmLmYusrKmprK18rnvYfK2tfNjY",
            "2NjYfNh8ra18fK2tra2Ll5eWlpeoqKm7wMW7hsXBsujEsm1GpcCXhYIcO9mghZ+XpLvFvJKyysrKr5umtLS0tAwOs5sRwcV/f3JyRc9vaGdbWl1MSqo1MzMyMi4tgy0tL5BcW0toaFxMSjIr",
            "KysyMi0wHz0eL02/QUFBQUFCQkJBQkFBQUFBQUFBQUFBT0FBAQEBAQEBAAEAAQEBAQEAAAAAAQABAAAAAAEAAQEAAAAAAAEAAQEBAQEBAQEAAAEAAAEAAAEBAQEBAQEBAQEBAQABAQEBAQEB",
            "AQEBAgEBAQICAQICAwMCAgICAgIEAgIFBQQFBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcKCgcKCgoKCgoKCgoKCggKCgoKCgoKCgoKCgoKCQkJCAgI",
            "CBUMFQwMDA0NDQ0NDQ0YhIQOD0Zra1NTzSAgQxy1ICAgKiogICoq50O1tSAdtSpkYmQp4eEpKiC1Q7UcExNAQBkTE1NBT09APz8+Pj1zOzpOTU2idC8tLiszqkpaZ3CriZarrauLrZmtlpap",
            "rK17e3vYrnut2NjY2NitfHx8ra2tfK2tra2nqamXqai7l4bTvMLor5ycGEZGPz+yzpeKpOhg05WKpJaFxbyvsqYBtLQXGFazQLOzVbNWdREO6MV7jHJxZlmOZVxaXV1MSuM1NTMrKzZKkIMt",
            "LTSOZmhcTEo0ODg0NDItH9HRnTlOPk9BT09BQUFBQUFBQkFBQUFPT09PT09PQT/MAQEBAQEBAQEBAQEAAQEBAQABAQEBAAAAAAEBAQABAQABAQEAAQEBAQEBAQEAAAAAAAEBAQEBAQEBAQEB",
            "AQEBAQEBAQEBAQEBAQEBAQEBAQECAgICAgICAgICAgICBQICAgUEBQQGBgYEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcKBwcKCgoKCgoKCgkJCQoKCggICAoKCgoK",
            "CgoKCQkJCQkJCAgICAwMDAwLCw0LDQ2EhIQODg9CRkZrQlNTHOfnIB3nICpiYmRkKiq1zecetSC15yosHSosISkqLCC1Q0McQkJCE1NCQkJBT09PTz8/0T3MOk5NTTl0L70tLjI0qktbZ4CH",
            "h6GLrKetrXyLqIuri3zY2HzYe3t8rZmtmZmLrXx8ra2trXytraepqKmop6nTya+vgldXEzsbO1RUVGDJlaGkhsLJwNm8yrJW27QXDBhsEVawQFVAs2xWERFsbA2vxp97jKXqmndoZ2dbW11M",
            "S0rjNTVbaHBoXDQyM2ZwcWdMSjc1NzY0OTu/0dE7Oz9PT0BPT09PQUFPQUFBQUFBQU9PT0BPT09B0TEyAQEBAQEBAQEBAQEBAQEBAQEBAAABAQAAAQEAAQEBAQEBAQEBAAEBAQEAAAEAAAEB",
            "AAABAAEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAwMCAgICAgICAgIEBQIEAgIEBQQEBgYGBgYFBgYGBgYFBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHCgoKCgoKCQoKCgkJ",
            "CQkJCQkIDAwKCgoKCgoKCQkJCQkJCAgICBUMDAwLDQ0NDYQOhA4PD0bgRkZrGRkZ5yErKmQqKmLhZGQqIEMZzUPNzbW1HiC1HSAeICAgHrVDQz4ZQhJCE0ESQkFPQEA7ndHR0T08Ok5NOTl0",
            "Ly0uKzM0SktlZ3uJoZinmK2tfK2sra2trXx82IusfNh8rKyLra2si62trZmtma2ti6moqZepmJifwh9zOjpAPT8/G1VAsNvDpMDD6KWvbdsTG2saVGxVVVVVbFVVs1VVbBERVhFss4TJn6uZ",
            "jKWNmoFwb+JnW1pZTEpKNW+Md3FmZllmcHdxaFtMSjc2NTM5TR49v9E/Pz8/P0BPT09PT09PT09PT09BT09PQEBPQEBPMTKQAQEBAQEBAQEBAQEBAQEBAQABAAEBAQEBAQEBAQEBAQEBAQEB",
            "AAEBAQEBAQEBAAABAAAAAAEBAQEBAAEBAQIBAQEBAQEBAQEBAQEBAQEBAQEBAgICAgIDAwICAgICBQQFBAUFBQQGBgUFBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcGBgcHBwcHBwcHBwcHBwoH",
            "CgoKCgoJCgoKCtIJCQgICQgKCA0LCQoJCtIJCAkJCQkJCAgICBUMDAwNDQsNDYQODg8Pa2tGRuBTGc1D52Rk5+ceKipkYivnHM0+GRMZQyAsKiAgICC1tR0czc3NGT8aQhISQEJCEk8/P0Ew",
            "MD89PTw6nU45Hh4vvS0uMjOqSllm4lCJqaGXi3x8fK2trXx8ma3Yrauoi62sma2LrayorJmZi4usma2tqZepqaGomLbFYTsaO0A+G1VAE7NVVRHWyrJssIJXGlRXVD0/sVZVVUBsVlWzs1VW",
            "bBISEhERVRLGUKuseYJ3moFwb2dlW1paWUxKaIx3cWhob3B2cWZcTEw3MTE0NDIwOTo9v9HR0dE/Pz8/P09PT09PT09PT09PT08/QD8/Pz/RLjKQAgEBAQEBAQEBAQEAAQEBAQEBAQEBAQEB",
            "AQEBAAABAQEBAQEBAQEBAQEBAQEBAAAAAAEAAAEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQMBAQICAgICBAQCAgICBAQEAgUEBQQGBgUEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcH",
            "BwcHBwcHBwcKCgoKCgoKCgoKCgkJCQoJCQgJCAgICAwYGAgICAgICAgJCAgICAgICAwMDAwLCwsNhA4ORkYPDw9ra1NTzUND5yAg57VDQ83NQ0M+zc0ZU81DtSAqKiwgIOdDtUMczT5TQhsa",
            "ERISQUFBQU/ROz9AT9G/PTw6nU05HnQwvYOQMjSqS1pncIaHoZarfK3Y2HytrdjYrZmtrKmorJmZrYutmamYi4usrKyZrZmoqJepoZinqJ9zPlQaVhITEhESEhFVVQ+8zskfVzsaQEA/P0Bs",
            "VkBVVRFsVbOzs1VsVrNWEhFVD4J8upmsXpvqmoFwb+JnZVtaWllacXd3dnZxb2hbW1tdS5AwkDgxdE47PT09PT09v9HR0T8/Pz8/Pz8/QD8/P09BPztA0T8/P08/LiswAgEBAQEBAQEAAQEA",
            "AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAAEBAAEBAAAAAAEAAAABAQEAAQEBAQEBAQECAQEBAQEBAQEBAQEBAQIBAgICAgIDAwIEBAQEAgQEBAUEBgQGBgUGBQYGBgYGBgYFBQYGBgYF",
            "BgYGBgYGBgYHBwcHBwcHBwcHBwoKCgoKCgoKCgoJCQgICAgICAkJCQgIDAuEDhgICA0ICQgICAgICAgICAwMDAsNDQ0NhIQODw8PE3NTGVIZzbW1Qx1DQ+e1zUPNGVNTPs3NQ0O1LCsgLB21",
            "Q0NDtUMczUISExNCo6MSQkJBQUFBT0A+0dE9PDu+TtA5Hi+9LS6QMjQ2S1sneIeWoamtrYvYfHzY2NjY2HyZmJeYi6yLi5irqaioqKiop6eZrKyLp6yrq6yrtuhSVxtVVhIREWxWERFWsNvC",
            "xlIaOzuwQBsbQBJWQFVVVUezVVWzs1ZsElazVhGw2+ine32Yy1aPd3dwb2/iZ2VlW1lZcYyad3ZoW11cXFtMMi2QLjmdvjw8PDw8PT09Pb/R0T/RPz8/Pz8/P9HRTzstMzQwLoPRP010Mi10",
            "AQEBAQEBAQEAAAEBAAABAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAAQEBAQEBAAABAQEBAQEBAAEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQICAgICAgICAgQEBAICBAUCBAQEBAQGBgUEBAYG",
            "BgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcKCgoKCgoKCgkICAgIDAwLDhgMCwwICAgLDg8OC4QOCAgIFQgICAgMDAwLCw0ODRgOhA4ODg9GGTpTGRkZzUPNQ0PNQ81TQkIZGRlD",
            "Q83NQ0PnKiAgObVDHBzNPlNCQqOjEkISEhKjT09BQUBAP50/0T08PDqdTk05dC8tg9eQMjVKWWUne4mhoah8q63Y2NjY2NjY2NitraipmKioqZipl5epqampqKmoqayLrIusq6uoUFdUVFaz",
            "QBEREWwRVmwRVhGyVxpUPUBVGxtAQmwTVbNVVhFVVbNWVhEREhKzEVZV28K2met8abK5uXeBcW9oZ29vXOqMf3d2aFtMXVxLM5C9L+yi0E1OTr6+Ojs7PDw9Pb+/0dHR0dHRPtHR0dHRzKpM",
            "NTQykDGdMDUyLi90AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAAQEBAQEBAAEBAQEBAQEBAQECAQEBAQEBAQEBAQEBAQIBAQIBAQECAQEBAgICAgICAgIDBQUFBQUC",
            "BAQEBAQEBgYEBAYGBgYFBgYFBQYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcKCgoKCgoKCgkJCAgICxgYhA4ODg4NCAgMhA8PEA8RDggICAgIFQwLCwwLCw2EhIQOaw8PD0ZGRkZr4FIZUhlS",
            "Gc1DPhJGRhJGo1M+Q7VDHENDtbW1Q9AcHM0ZU0KjEKOjEhISEhISQD9PQD8/PTw+vz08OzpOTk05dC8tLtcyMzVKWWUnupWooaeZq63Y2HzYe9jY2K2L2Kypl5eXqaGXl6Gpqampl5eXmKys",
            "rKynp6u2wlJXVRFAsLOzEUcREEdsVhELsFQaG7MbG0BVERITsxISERGzVhIREWwRs1azEVazhMaoi+tey6+Af+p3cW9nb4F2f3mMjWhcTEpbSjKDLS8vL3R0ok3QTr6+nTo6PDw9Pb+/v7+/",
            "v9HR0dHR0T8uXUxKSjSQkC0tMpAuLS90AQEBAQEBAAABAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAgEBAQEBAQEBAQECAQEBAgEBAQEBAQECAgIC",
            "AgICAgIEBQQEAgIEBAQGBAQEBgQEBAQFBAQFBgUFBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwoKCgoKCgoKCgoJCAgICwsNDRgYDg4PDgsLCxgPDw8SEAsVDBUVDAwLCwwMDA2EhA8PRg9G",
            "RmtGa+BTGc3Nzc1SUhnNU0ZCo6NGDxBraxwetRxDQ0O+vh0fGxM/QFNCEhKjEhISEkJBQU9PQD8/Pz6/PT08Op1OTU05dL0tLtcyM6pKWWUnn5aYqZiYi62t2NjY2NjYrYuLrKGhqZeXl5aW",
            "lqmpqZeWlpepmKenrKyYmKiW6GBtbbCw4Eazslezr211nGxsET1UVVUbQFWzERNCEhISERISEhEREWwRs1ZWEVazEcaLmca6woK5jHFodo2AeX9/jWhcTEpLS0o0Mi4uLS29L+x0ok1N0E6d",
            "nZ2dPDw8PD2/v7+/v7+/v7+/0Z1MTEtKNDIyMpCQLi29L3QwAgEBAQEBAQEAAQEBAQEBAQEBAQABAQEBAgEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAgEBAQEBAQEBAQECAQEB",
            "AgIBAQEBAQICAgEBAgICAgQEBAMEAgQEBAUEBgYGBgYGBAUFBAUFBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcKCgoKCgoKCQkKCgoKCtIIDAwLDQ0ODg4OD4QMDAsND2sSEhUVCwwLCwsL",
            "CwwMCw2EDg4PDg5GRmBrUxnNtUPNzRnNGRkZGRlCEA8PDw9CUxlD0D4+Ghw8OjpNPRJCQhNCoxISEhISQUFBPz9PQD8/P9E9PTw6nU5OTaJ0L70tLpAyNKpKWmVviqSYl6Gnra2tfHx8fHx8",
            "i5msl5aWl5eXl5aWlpepoZeXl5eoqKmYmKiYqKGJUWttO0awUdPFycqbydPAcxJWdRE/VbATs7MREhMSEhIRRxISEREREkcRVhEREVazsMWZ67rrwsTtjH+PgH+MjW9nW1pZS0rjNTMyMt4u",
            "LS29Ly90dKLMTU5OTp2dnZ2+PDw8PDw8PDw8PDw8v3RLSks2MjIrkJAxLXR0MC0xAgEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEB",
            "AQEBAQEBAQECAgIBAQEBAQEBAQICAgICAgIFAgMCBAQFBAQFBAQEBQYGBgQEBgQEBAUFBQUGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcHCgoKCgoJCQkJFwgICAgIDAwMDQ2EDg4OGA6ECwsN",
            "DQ4PEg4VDAwMDAwMDAsMCw0NhIQOD0ZGa2vgGVNDHRxDzc0+PhlTQlMPDg4PDxIQEA4SHNAcGhoaPTs6OT1PTxAQo6OjEkJCQUFBT09APz8+0dE9PDw6Tk7QTaJ0Ly2D15AyNDZLWmVxhpaY",
            "pJioi62tfHx8rZmZraeXl5akh5WWlpWWlpaWlpaXl5epqampqaGpqamXyldNGsndl6Sfm+6mm8bGtTAfVKamphaeElUSEkISEhIRRxIREhEREmwREREREVYRVJ+YxsZpyq9yaXh4d+pxb+Jm",
            "ZVtZTEqqNDMyMt4uLi0tvS8vdKKizNBOTp2dnb6+vjw8PDw8PDw8Ozs8PMw1Skw2KzQ0kJAuMDAuMjIrAgEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQECAQEBAQAB",
            "AQEBAQEBAQEBAQEBAQEBAQEBAgICAgIBAQEBAQEBAQICAwICAgICAgQEBAIEBAQEBAQEBgYEBgYGBAQEBAUFBQUGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwoKCgoKCgoKCQoIFwgMDAwLDQ0L",
            "Cw0NDYQODg4PDg0LGIQODkJCDAwMCAwNDQ0NDQ0NhIQORkZGa0ZTGRnNzbVDGc0ZGRlGQqMPDg4Oo6MQDg5HEj++vjs7Ojo6OjobOjoSEBISQUFBQUFPT08/Pz4+vz09PDw6nU5NdHQvvS0u",
            "kDIzNTZLW1yNlpaYoZihq62Zq3x8ma2traiXl5aWpJWVlZWHh5WVpJaXlpaXqampl5eXlorFUVJXxYmklpXOwq+S6OibpqaenhYYFBZVVbMREhJWEhIRRxEREWwREXURERERbFYRbVC6n8Vy",
            "pa+vcoxob29ocWhnZVtZTEqqNTMzMt7XLoMtvS8vdKKi7+/QTk6dnZ2dnZ2+nb48PJ2dO050zEpZTEwzNTY1Mi4uMTIzMjIxAgEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEB",
            "AQEBAQEBAgICAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQIBAQEBAQEBAQEBAgIBAgIBAgMEBAQEBAQEBAQEBAQEBgYGBgYEBgQEBAQEBAUEBQYGBgYGBgYGBwYGBgYHBgcHBwcHCgoKCgoJCQkK",
            "0tLSF9IIDAwNDQ0LCwsNDYSEDg4ODw8ODg9GRg8ZQgtGDw0MCw0NDYSEhIQPRkZra2tTGRkZGRkZGRlT4A8PDw4ODg4ODg4ODhAQEEdCPjo9Pr5NTU1NPR50T6NBQUFBQUFPTz8/Pz4+vz08",
            "OzqdTtCiL+wvLS3XMjIzNUpLW2d3lparqJaWlpl8mK18ra2ti5iYl5aWlqSViYmJlZWHlpaXlpepqampl6G7ztOW03OFiYqfwNnKspvu7rQVGBZHEhERGLNVVlZ1EhIRERFsdWxsbGxsbLFs",
            "ERFsbBGzs9O6qNPbFhUGX3l3cY/VjmdnZVxaS0qqNTQzMpDeLi4tvb3s7Oyi7+/Q0E5OTk5OTk6dnTtOok5OO+RZS1tMTDUzNTIykDIzNDIykC4uAgEBAQEBAQEBAQEBAQEBAQICAQEBAQEB",
            "AQEBAQEBAQEBAQECAQEBAQEBAQICAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQICAgICAgICAgQEAgQEBAQEBAQEBAYEBgYGBgYEBgQEBQQGBgYFBgYGBgYGBgYGBgYHBwcHBwcH",
            "BwcHBwoKCgoKCgkJCBcXCAwICAgIDAwMCwsNDQ0YhIQODg8PDw4PQlMTPhlCPhoSCw0NDoSEhIQPRmBrQlNTGRkZU1NT4EYPDw8ODg4ODg4ODg4ORxBHRxAQEBM+U0I9TjkwdDktHhISQUFP",
            "QU9PTz8/Pj6/PTw8OzqdTtCidOwvLS7XMjI0NUpZW2d3lpanqZaWl4usmKyti62ZqKysl4eVlYeJiYmJiYeHlpeXl6GoqamXoaTOxbuKvMnZ6KXwsNsIGA1sVVVAVVZVEREYGFazERF1ERER",
            "ERFHdWxsbGxsbLF1EWxsbBFVhLyoi3zJ6ZFyeICMmpqBaM9mZUrPS0qqNTQzMjKQLoMtvb0v7Ox0ou/v7+/v7+/vTk5033R01508MlxbWzZKNTIyMjIyNDQzMjKQLoMtAgEBAQEBAQEBAQEB",
            "AQEBAQICAQEBAQEBAQEBAQEBAQEBAQEBAgECAQIBAQMCAQIBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQECAQIBAQICAgICAgICAgIEBAQFBAQEBAQEBAYGBgYGBgUFBAUFBQQGBgUGBgYGBgYG",
            "BgYGBgYHBwcHBwcHBwoKBwoKCgoKCtIJCAgXCAgICAgICAgMDAwLDQ0NDYQODg8PDw8ODhITEz4ZGRocGQ2EDoQODg4PRkZGa2tCGVNTQkJCRg5GRoSEDg6EDg4ODg5HEBCjEEcQo6OjQkJP",
            "Oh8eLS0tLR+jQUFPT09PPz8+Pj6/PDw8O51OTtCidC+9LS7XkDI0qkpMW2d3l5aprKiXqKeYmJisqKyLmJiYpJWVlaSViYmJpJWWqJeXqaioqKmol4XZw8myr6WzD1cfV20bVFVCVbNVEVVW",
            "ERIYbBFWbGycERFsbGxsdWxsbGxsbHUYbBFsbGxW28mni33GsrLqY3Z21Y5ycldWnLNFWuVKqjQzMjLXLi4tvb29L+zsdHSioqLv7+9O16pKNqrsdDLkWlk2NDU2MjgyMjM0MzIyMpAxLi29",
            "AQEBAQEBAQEBAQEBAQEBAQICAgEBAQECAQEBAgEBAQEBAQEBAQEBAQEBAQIBAQEBAQEBAQEBAQEBAQECAgEBAQEBAQICAgEBAgEBAQICAgICAgICAgICAgICAgUFBAQEBgQFBgYGBgYFBQYF",
            "BgQGBAUGBgYGBgYGBgYGBgYHBwcHBwcHBwcKBwoKCgoKCdIKChcXFwgICAgIDBUMDAwMCwsNhA4ODg8PoxKjDw8SQlM+Gj4aQxkNhISEDg8PRkYPRkZGa0ZGRkYPhIQOhA0YGISEDoQOR0cQ",
            "RxCjT0IQEKMSEhJPGjxNMC4udDtBQUFPTz8/Pz7R0b89PDw8nZ1OTU2idC+9gy7XMjI0qkpLW2eNoaGpi4uXp5iYqaesqKmZmJaWlZWVlpaVlZWVlpaXqampqJioqam7wMDFw8JhckVXVztV",
            "sUBAsFZAVVUSElVWVWwYbGwRbGx1ERFsbGxsdZwRbGx1bGwYbGxsbGwR28q7i8LCr6/EgvCbkp6znJwWc0wnWeVKqjUzMjLe1y4tvb29vezs7OyioqKionQyWllLNjKQ5VlK5DMyNDQyMjI0",
            "NDQzMzKQLS2QkJAuAgIBAQEBAQEBAQEBAQECAQECAgIBAgIBAQEBAgIBAQEBAgIBAQEBAQEBAQEBAQICAQEBAQEBAQIBAQECAgMBAgEBAgICAgIBAQEBAgICAgIEAgICAgICAgICAgUFBQQG",
            "BgUFBQYGBgYEBAYFBgQGBAUEBgYGBgYGBgYGBwcHBwcHBwcHBwcHCgoKCgoKCQnS0hcIFxcICAgVFQwMDAwMCwsNGIQODg8PEEYSRg8PEkJCGRoaHENChA4ODw8PDw8PDw9GRg8PRg+EDQ0N",
            "DQ0NGBgYhA4ODkdHEBAQEEA9P0ESQUFBPzw6HjAu1z1PTz8/P0BPP9HRPT08PDydnU5NTaJ0L72DLtfeMjM0qkpZW2eNhqmYrJmomJiolqirqZaYtraXlpahqZakh5WklpaWlpaWoampoZXA",
            "wJe7u1Glcz9UVD+cVT9AVVVAVVURVbNWVRgYbGwRERFsERFsbGxsdbERbBFsnGwYdWxsbGxsDpvJpZttngUWsFdXsFVUVVZWWVtZWeVKqqqqMjLe1y4uLb29vezs7Ozs7OyivTI2Wks25ORK",
            "SjQzMzMyMjIzNDSqNTKQg8zM1zIxLaK+AgEBAQIBAQEBAQEBAQEBAQECAgICAQEBAQEBAQEBAQECAgIBAQEBAQEBAQEBAQIBAQEBAQEBAQEBAQECAgICAgICAgICAgICAgECAgICAgICBAIC",
            "AgQCAgICBAUFBAQGBQUFBQYGBQUFBQUGBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcHCgoKCgoKCgoKCRcICBcXCAgIFQwMDAwMDAsNhIQODg8PDw8PDw8PoxISQhkcHBxCDg4ODw4ODw8O",
            "Dw8PDg4ODoSEDQ0NDQ0NGBgYDg5HR0cQEBAQEBBAOzs7Gz9ATzw6dC10LS48PE9AQDswOz08vzw8PJ2dTk7QOaLsL72DLtcyMjM0qkpZW2eBiqmri5msqKeoh5ehlpaYqaeol6mplqSkloeV",
            "lpeWl5eXl5eXl8XAl6mWyWEfG1RUG2xWP0BAElVVVRIRs1ZWsxZ1bGwREVZsbBFsEWxsbLFsERFsnGyxdRF1dXVsbBURs1dXs7BUsLNWbLNWs2wwZVpaS+VKqqqqMzKQ19cug729vb0v7C/s",
            "7Ozv7DJZWeQzMzMykJCQLZA0NjY2NTItvaLMTU3XLjm+vr6+AgIBAQEBAQEBAQEBAQEBAQECAQECAQEBAQEBAQEBAQEBAQIBAgEBAQEBAQICAgICAgIBAgECAQEBAQICAgICAgICAgICAgIC",
            "AgECAgICAgIEBQQCAgICAgICBQUFBQQFBQUEBgYGBQUFBQUGBQUEBgUGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwoKCgoKCgoKCQgICAgICAgVDAwMFQgVCAwLDQ0NDYQODw8PD0ajEA8SQhka",
            "HBwZDkYPhIQODg4ODw4OhA0NDQ0NDQ0NDQ0YGBiEDg5HR0dHEBAQEBAQQT6dOjudOzo6Ti0tgzItLTpBTTIzMjI2MD2dnZ2dTtDQonQvL70tLtcyMjPkqkpZW+Jwq5esrJmZp6ioh5aXlpen",
            "p6ynqamXlqSHl5WWlZaklpaXl5aXxZ+7iqTTgjsbsFRUVhFAQEASVlVVsxESVVazERZsbGwREVZWbBFWVlYREZycVhERbGx1FlYRsbGcEZyzVFQbs7NVs1VWVlVWsxFLZ1paS0rjqqozMzIy",
            "3tfXLi4ug9+9vezs398z5VtZqjIy172ioqJNLUpL5ao0LjAw751OotCdPDw8vp2+AgIBAQEBAQEBAQEBAQEBAQICAgICAgECAQEBAgEBAQEBAQECAgEBAQEBAQICAgICAgICAgICAgECAgEC",
            "AwICAgICAgICAgIBAgICAgICAgQCBAQCAwQCAgIFBQUEBQUEBQUFBgYGBAQFBAQFBAUEBgYGBgYGBgYHBwYGBwYHBwcHBwcHBwcHBwoKCgoKCgoKCgoJCgoICAgICAgVCAgMDAwMDAsLCwsN",
            "DQ4PDxISEqOjEhk+GhxDPhkcUw4NhIQYhA0YDQ0NDQ0LDQ0NDRiEDkdHR0dHR0cQEBAQEBCjoxJAPDpOTU1NTR9NLTIyMjEfdCsyNDZKS008nU5OTk2ionQvL72DLt4yMzPkqkpZW+JvUJar",
            "rIuti6mhlZaXl6Spp6inp6eolpaHl5eXpKSWlpahu87Tn5eYu8ZXVBtVGz1VnLNVVVURElWzVRESs1azbBZsbGwRVrOzVrNVVhgRVhB1VlWzVlZssXVWbLEWbGwWG1SzEVVVVVVss7NWEbBc",
            "W1paS0rjquQ0MzIy3t7e19fX19eDg+RZWUo25JDfL+zs7Ox0oteqSuWqNDQzMpCiTk5OTr6+Tp2dTk5OAgEBAgEBAQEBAQEBAQEBAgEBAgIBAgEBAQEBAQEBAQEBAgEBAQEBAQEBAQIBAQIC",
            "AQICAgEBAQEBAQEBAQIBAQECAgICAgICAQICAgIDAgICAgMCAgIEAgICBAUFBQUFBQQGBQYGBgUEBQUFBgUGBgYGBgYGBgcGBgcHBwcHBwcHBwcHBwcHBwcKCgoKCgoKCgoJ0tIXCBcICAgI",
            "CAgMDAwMDAsLCw0NDQ0ODg8SQkJCEhJCUz4cQxwavj4NDQ0NDQ0NDQ0NDQ0NDRgYhBgYDg4OR0dHRxAQEBAQEKOjEhISPU6+TtBNOXR0OTAxMTQyMZCQMjZLWTYyTU5NTTmidC8vvS0u194y",
            "MzTkqkpZW2dvupWYrIuLi6mhlpaXoZanrKiXp5ipl5aXqamWpJaWlpekhdOGl5i7xnMbVFVAPVQYVlazs7MRElWzVRESVhGzbJwRVhFWsFRCRttsbZucFrKybHUL2xdsbLFsVmyxsZyxERtW",
            "VlWzVVYRs1ZWbFdlW1paS0rjqqrkMzMyMt7eM+Qy19eDMkqq173s7KLsonTs7L2DNEs2M5DX1y7sTU5O0E5OTtDQTk5OTk5OAgIBAQEBAQEBAQEBAQEBAgEBAgICAgIBAQEBAQEBAQEBAQEB",
            "AQEBAgICAgIBAQEBAQICAgICAgIBAgICAQICAgECAgICAgIBAgICAgICAgICAgICAgICAwICAgUFBQUFBQUGBgUFBQUGBAQFBAUEBQYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwoKCgoK",
            "CgoK0grSCdIXCAgICAgIFQwMDAwVFQwLDYQODw8PRkJCU0JCQlNTPhwcHDoaDQsNhA0NDQ0NDQ0NDRgYhBgODg4OR0dHEBAQEBAQ5qMSEhJBPzxOTU1NTTkwLoODLjE4MTExKzhKWUxb5E5N",
            "TTmidC+9LS0u15AyMzWqSktZW2dvepaop4uLrKGpoZaXl5asrKyYqKioqZepqJeklpeXl5XAxZeXqbvGV1RUsLNUVGwYVlazVlZsEhISEhFWERGzbFawQLCzRkav6NnJyuibtMFRxMpE6Mqb",
            "bJwWbFZssbGcFrBWVVWzVRFWs1ZWdUVlWlpaS0rjqqqqNDMzMjNLWuWqquSqqjMyvb297Ozs7L3XqqrkMtfs7HTM0E5O0O/v7+/Q0NDQ0NDQ0NDQAQECAQEBAQEBAQEBAQEBAQEBAgICAgIC",
            "AQICAQEBAQEBAQEBAQECAQECAQICAQEBAQICAgEBAgECAQECAgICAgICAgICAgICAgICAgICAgICAgIEBAICAgIFBQUFBQUEBQYGBgYGBQYGBgQEBQUEBQYGBgYGBgYHBwYGBwcHBwcHBwcH",
            "BwcHBwcHBwcKCgoKCgoK0grSCAkJCAgICAgVFRUVCBUVCBUVFQwLCw2ED0ZGQkJCQlNTUxkcHBwazRgNDQ0NDQ0NDQ0NDQ2EhA4OR0dHR0cQEBAQEBCjo6MSQkFBQRJPPjo5OTkeLy4ukJAr",
            "MjIyNDQ2S1lbWy1NoqJ0L729LYPX15AyMzWqSktZW2Zxf6GpmKysqKmpmJeXl6GsrKynp6eoqampqZaHlqmou8DFpJeppMVhGlQbVkBUVRZsERERVlZsVhEREhERVmwRbFYbVBkZysOKtrvK",
            "2+4HnrTuCsp8t8YsMFewnLGcnLGxnGxWVbOzVmxWVhGzDs9nWVpaWeXj46qqMzMyM+VaWllaWVlKMtff372939+QMjKQ173souzsoszQ7+/v78yi7+/vou/v7+/voqKiAgEBAQEBAQEBAQEB",
            "AQEBAQEBAgECAgICAgIBAQECAQEBAQEBAQEBAQICAQICAgIBAgECAgEBAQECAQECAgICAgICAgICAgICAgICAgICAgICAgICAgICBQUFBQQEBQUFBQYGBgYGBAQGBgUGBAUFBgUGBgYGBgYH",
            "BwcHBwcHBwcHBwcHBwcHBwcHBwcKCgoKCgoJCgoKCtIJCAgICAgIFRUICAgICAgVCBUMCBcND0bgD6NTE1NTQlMZHL4SRhALDQ0NDQ0YGBgYGBgYhA4OR0dHR0cQEBAQo6OjQUISEhJBTz9A",
            "QkDQHh4eHnQvMDI1NTc2SjY2NllbWzZNdC0vL70tLS7XkDIyMzWqSktZW2ZxmpiXmKesqampq5iXp6yni6ynmJiXl6irqJeklpeXxcCVl6m7wB8aVBtAVhsbERgRbBEREVZsVlYRVhFsVhER",
            "dbMaYKXAhamWiqm82toJB6abssK460Ufczk5VFSwQLOcFp6csFWzsxFWVhGzEDbiWVpaWUvl46qqSktZ1VtaS0rxMt6Dvb3f34My19cyg+zs7Ozs7Ozs7KKioqKioqKioqKioqKioqKioqKi",
            "AQIBAQEBAQEBAQEBAQEBAQEBAgECAQECAgEBAQEBAQEBAQEBAQEBAQEBAQECAgICAgEBAQEBAQECAQECAgECAQICAgICAgICAgICAgICAgICAgICAgICAgUFBQUEBgYFBQUGBgYGBAQFBQUG",
            "BQUGBgUGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwcHBwcKCgoKCgoKCgoKCdIXCAgXFwgICAgICAgICAgICAgICAgVCw4SQg4LDkIZGVNTGUNDEQsNCwsNGBh1hIQYGBiEDg4OR0cQEBAQEBAQ",
            "o6PmQU8/PU8SQT860L6/vh45OTl0Ly00NjY2S1lMNktmNL2ioi+9L70tgy7XkDIyM+SqSktZW2ZvdpmWqKisqKmYq6ypqKyrrKysqamhqaerq5eXpKHFn6SXl6SFghxUGz+zQBtAGGwRbBER",
            "EVZsEbMRERF1EREREREaw5WKxbapiqmp069WnpuvfZleyzAwOXNXsLCwsLOznJ6e6RaeGFazs1azETbiWVlaWUvlWVpaZWXlquQz3tfX19fX19eDg9eDvb0vvb29vb297Ozs7Ozs7Ozs7Ozs",
            "7HR0dOzs7Ozs7OzsAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQECAgECAQEBAQEBAQEBAQEBAQEBAQEBAQECAQEBAQEBAQEBAQECAgECAgEBAgICAgICAgICAgICAgICAgICAgICAgUFBQUGBQUE",
            "BgUFBgUGBgYFBgYGBgYEBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwcHBwcHCgcKCgoKCgoK0gkJCBcXFwgJCAgICQgICAgICAgI0hcI0hcVDQ8PDQsPUxkZGT86vj8PQg4NdXUYGA0NGBgO",
            "R0dHR0cQEBAQEKOjo6Pm5uZBP06dvk7QTXQ5TR4vLzAtLTErNDc2NktbW0tbN06ionQvvb0tgy7XkDIyNDWqSuVZW2ZvcHqXqKGpqKmop6eYoZisrKyYlpeXp6yst6ikztOfu6GXpIalzTsb",
            "G1VVP7BsnBERERGzEVYRbLNWERGxbBFWEW3ApJ/FoZepl5/IyeiSFsmv6LhEpXPwm5tWFhSRSEhISAICBRYWERFWVlZWRzbiWktlWlpaWlnlqjMzMzMy3t7e3tfX19fXLoOD39/f3729vb29",
            "vezs7Ozs7Ozs7Oy9vb297Ozs7OzsvYOQAQEBAQEBAQIBAQEBAQEBAQEBAQEBAQEBAQECAQEBAQEBAQEBAQEBAQEBAQEBAQICAQEBAQEBAQEAAQEBAwICAQEBAgICAgICAgICAQECAgICAgIE",
            "AwICAwQFBQUEBAYEBAYFBQYGBgYGBgQEBgYFBgYGBgYGBgYGBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcKCgoKCgoKCtIJCdLS0tIJCQnS0gkXFxcXCAgICNIXFwgICgoMDYQVCA1CPs0aOtA6",
            "PD4LDQ4OEBJHDRgYhBAQEBAQEBAQEKOjo+bmEhJBo088Tk45dDkeLy0tLS4uLjEyODQ0NTQ0WWbVZkoyOHQvvb0tLtfeMjIzNKqqSuVZW2XicYCYqaGWoaipmJiYqKmYp6enqZe2rKysq7aF",
            "04q2qKmplujNOxsbQFawG1UWVhFWVhGwsLNWbFazs7OcbBFsbJufhYaVlaSXUMLJpcru6ZuSCQUASAEBAQYHCgsWGBYWFhaRs1VVVWxWVhFWGDhn8ktlWllL4+Oqqqqq8TMzMzLe3t7e19fX",
            "19fXg4OD39+9vb29vb29vb29vb3f39+D39/fvb29vb3f8aqqAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQIBAQEBAQEBAQICAQEBAQEBAQEBAQEBAQEBAQEBAgICAgIC",
            "AgICAgICAgICAgICAwIEAgICAgICBAYFBAYGBgYFBgUGBQUFBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwcHBwcKCgoKCgoKCgoKCgrSCtIKCgrSCtLS0tLS0tLSCQgXFwgICAgICAgX",
            "FxUMFRUVDkJTGT8aOr49EhgLTzs7Gk5N5oQQEBAQEBAQEKOj5uYSEkFBQUFBT09PnS8vL70tMDAuMTExKys4NDQ0SlxmXNVLW0stLS2Dgy4u3jI0NKo2SktZWmVncXaZl6mWlqipqZioqKmY",
            "mKenqKmoqKysqFDGqbaoqaikwlI7VBtAs1VUPxFssLNUsA+ERrNtbVazsw9HnFYRVgrJ3cXDycqvbZwMDLSenu4IFhacsWxsEVZHElZWEbFsEZ4YERFsVmxsERERGDBnZVlaWllL5Urjqqqq",
            "5DMzMzMyMjIy3t7e19fX19fX14ODg4ODg9+D39+Dg4ODg4ODg4ODg4ODg9fkquQyAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQECAQEBAQEBAQECAgEBAQEBAQEBAQEB",
            "AQEBAgEBAgICAgICAQICAgICAwICAgICAgICAgICAwQFBgUEBgYEBgUGBgYGBgYFBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcKCgoHCgoKCgoKCgoKCgoKCgoKCgrS0tIJCQkJ",
            "CQkIFwgVFRUXFRUVFRUVFQsLDAwLDkJTPho6TjxTQho8TR4tLz8QEBAQEBAQo+bm5uYSQkFBQUFBQU9PP7++OR4wOU05Ly4rMjIyMjI0NDVZXI6O1W/lvb0t5FlaqjMy5KpKSktZW2Vmb3Z+",
            "l6iXlqmhqKuYqampmJioqKmXqaeoxcaoqampqKTFGztUGz9AERtUVpyzV21gGaXJ2crKkp6vm6+ybBFVs7OcnNvbtA4PEZxsbGwREVWzVhFsVlZWVhgRERFssWwRFBWcERERbJycbGwRdVdn",
            "ZVpZWllZ5UrjqqqqquQzMzMzMzIyMjIy3t7e3t7X19fX19fXg4PXg4OD19fX19fX19fX19fX1zLx5OSqAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEB",
            "AQEBAQEBAQEBAQECAQICAgICAgECAgECAgICAgICAgICAgICAwICAgIFAgIEBAQEBgUFBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwoHCgoKCgoKCgoKCtIK",
            "CgoKCgrS0tIJCQoJCQkICAgXFRUVFRUVFRULCwsLCwsLCw2Eo1M+GjpNvr46vh4vMC0eEEcQEKOjo+bm5hJCQUFBQU9PT09PPz8/Pz89TXQvOdBNdDGQMjIyMjIzNktLS9Voj0oyMkuPaGZL",
            "NKo2SktZWmVmaIGaq6mooaiWqainqKiWl5epp6ipp6jGxbaYmKmpu86CHDs/G0CzEVRVEZxXHxPWwIaJiMHungWeSMHEDJwRbFacbXNXsFRUEWxWVlYREbMRs2xss7OznGxWERGcEVacFhgW",
            "bBFsEWycbGxsbFVaZ2XlWllZ5eVK4+Oqqqrk8fEzMzPxM6qq8TIy3t4y3t7X19fX19fX19fe197eMjIyMjIy5PEyMqqq46qqAQEBAQEBAQEBAQEBAQEBAQECAQEBAQEBAQEBAQEBAQEBAQEB",
            "AQEBAQEBAQEBAQICAgICAQEBAQEBAQECAQICAgICAgECAgECAgICAgICAgICAgICAgICAgIFAgIEBAQEBgUFBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcK",
            "CgoKCgoKCgoKCgoKCgoKCgrS0gnS0tIJFwkIFwgVFRUVFRUVDAsMDAsLCw0NDQ0NhA4SPz8aOr6+Ok0eLS4rHlPm4Obmo6Pm5kJBQUFBQU9PT08/Pz8/Pz8/0dE9O52dPDudTTEyNDQ0NDQ2",
            "S0tL1WiP1UuO1W/qW6qqSktZWltl4nF2e6SYmKuhl6mpqKmXlpeYp6enmMbAqaenp5iYu+jNO0BAP1VWEUBWs2wfH9OIloqhhsDKkhbw1slUGlewVmxWnLBUVLBsnLNVVVVsVVVVsxFVVrNs",
            "nFYREWwRVhEWEZwWnBERbBF1bGxsERg24mVLWlpZWeXl5ePjqqqqqqrkquVKSkrk8fEzMzMzMjIzMjIyMjLXMmrX8TPx8eTk8TLlWlnl5UvlqvEzAQEBAQEBAQEBAQEBAQEBAQEBAQABAQEB",
            "AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQICAgIDAQEBAQEBAQECAgICAQICAgECAgECAgICAgICAgICAgICAgICAgIFBAIFBQQEBgUGBQYGBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcHBwcH",
            "BwcHBwcHBwcHBwoKCgoKCgoKCgoKCgoKCgoK0tLSCQnSCQnSFwgICAgVFRUVFRUVC4QNDQsLCw0NDQ0OU0IQoxkaGj09PL7QHi4uKy3mQRISEkLmQkFBQUFPT09PTz8/Pz8/0dG/vz09PT08",
            "OzofdDl0kDTk5DQyODZLWVlmaGZbZm9xZqqqSuVZWVtlZ2+Nf6mhp6eYl6mXoZeWlqinq6iKxoW7p5inmKi7wxo7sEBAQFVWbFZWVmyCwInOhomVicC8spKlwskbV1SwEaYWnp6R6RZWVVWz",
            "VWxWVVVVEbOzVlZ1VhEREWxWVpycEZycnGyzERFsbGxsERhz4mdZWWVaWllZS+Xl5eXlSuPj46qqqvHx8fEzMzMyM/EzMjIyMt7xRDC/3+Sq5OTk5OXyWllZWeWq8fHxAQAAAAEAAQEBAQEB",
            "AQEBAQEBAQABAQEBAQEBAQEBAQEBAQEBAQEBAQEBAgICAQECAgICAgEBAgIBAwIBAgIBAQIBAQEBAgEBAgQDAgIDAwICAgICAgICAgECAgQFBAQEBAQFBgYGBgYGBgYGBgYGBgYGBgYGBgcH",
            "BwcHBwcHBwcHBwcHBwcHBwcHBwcHCgcHCgoKCgoKCgoKCgrSCgrS0tIJCdIJCQnSFwgICBUVFRUVFRUVFQsLGA8QDg0NDRgYEj4aPj8/Pj09PDw6OS8yLjlBEkFCQUFBQUFBQUFPT09PPz8/",
            "0dHR0dG/vz09PDs7nZ2dooOQMjQ0NTc3OC2DMpA3S2ZmW9VojW+PW1lLS1vVZ2+BdnyVqKerqKmpl6GWlqGYqZ/Girupl6mpqZfAVxobs1VAVVVsbLNVVW3FlYaVloXAw8rKm+mSSAGRnhQU",
            "FRYUFp4UVhFWVbNVsxFVVVWzs7Ozs2wRVhERbBERERZWbGyzVpxWs7MREbNsbFaz1eLVS2Xy8lpaWVlZS+VK4+PjqqqqquTx8fHx8fHx8fEzM/HkM6q4RM07PZ3sqkrl8mVaWllZ5eWqqqqq",
            "AQAAAAEAAAEBAQEBAQEBAQEBAQABAQEBAQEBAQEBAQEBAQEBAQEBAQEBAgICAQICAgECAQICAQEBAgICAgECAgICAgEBAgICAgICAgICAgICAgICAwICAgMEBAQCBQQEBQQEBgYGBgYGBgYG",
            "BgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHCgoKCgoKCgoKCgoK0grS0tLS0tIJCQkICAgICBcICBUVFRUVFRUVCwsLCwsOQkISEhBHRxBBPj09PTw8PDw6L70uKzoSQUJBQUFB",
            "QU9PT09PTz8/Pz/R0dG/v7+/vz08O52dnZ2dnZ3MdDAxOGpqNjaQg9/f12rlS+Q2jmjq6nHqZVrVZmhxjYyYoaesmKioqamXlqG73cWhqaioqbuXoZbKGVRVVUBVVRF1EbNVEcq8vOilr5sR",
            "2wm0CRYMnLEYbBYRVbNWERZWs2xVVVVVEVZVVbOzs7OzVmxWVlYRbBFWnFZVs7NtbZwRs22wVbCwVlYWOG9mS2Xy8lpaWVlL5eVLS+Xj46qqqqqq5OTk5PHx5Kqqqqrx5brtcs2dPDvRzOTl",
            "8eRlWVnl5eXl5eXlAQABAAEAAQEBAQEBAQEBAQEBAQAAAAAAAQABAQABAQEBAQEBAQEBAQEBAQICAQICAQECAgICAgIBAgECAgEBAgICAgEBAgICAgICAgIDBAQDAwMCAgIBAgQCAgIFBQQF",
            "BQUGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcKCgoKCgoKCgoKCgrSCtLSCdLSCQkICQgXFxcXFxcIFRUVFRUVFQsMCwsLCwsLDRASUxlTQkJBPj09PDw8Or6+",
            "vi8wLTFNO3RPT09PQUISQU8/Pz8/P9HR0dG/vz09PDw8PL6dnZ1OTk5OTtDMzKJ0L9cyMjQykNfXkDIzquVZ1dXVcWhmaGhvgXZ7pKmnp6iYoaSXl7vFxZaXqaiol6SXlcNSV0CwVEBAs3UY",
            "EbOzdbKbr7CvV1dtVrOzEbNVVlVAEVazEZwRFhGzbLNVVbOzEbOzs7NVs1azERFWVlYRERFWnD9GFrGcbW1tbbBWEWxtsG1sbWbiWfJlZfJaWlpZWVlZ5eXl4+Pjqqqqqqqqqqqqqkrl5ary",
            "68ftML45PDydv7+dPdHkZVlaWllLS0tZAQAAAQABAQEBAQEAAQEBAQABAQAAAAAAAAAAAQABAQEBAQEBAQEBAQEBAgEBAgEBAQECAwIBAQEBAgEBAgIBAQECAgICAQECAgUCAgICAwQDAwQD",
            "AgICAgICBQUFBQUFBQUEBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCgoKCQoKCgoJCQkJCQgXFwgVFRcVCAgVFRUVDBUMCwsLCwsLCwsLCwsNDhCj",
            "ow4Po0I/PT08PD08PL5NTS0yKzM5QUFBPcw6O9FBPz8/0dHR0dHRvz09PDw8nb6dnZ1OTk5NzMyionTs7OwvL9/XkJCQMjIyMjM05DY2SlnVZ3FxgXd/q5eYq5i2n8OXpMXFtqipu5eWh5aJ",
            "3VdXVFRAQlWzVmwYs0BAbehFc1c7VEARVVWzbFVWVlURbFWzbLMRGFZWbFVVsxISEVWzs7Ozs1ZWbBJWVhEREVZHnMSlxKUFco9yjo1mz0VXbRGzbDiB1VviZmZl8lpaWlpZWeXl5eXj4+Oq",
            "quXlS+Xl5eVKWY+4x7lyvk10Tjw8PD09Oz2/MlmqkFlaWlrkAQEAAAAAAQEAAAAAAQEBAQEBAQEAAAAAAAAAAAABAQEBAQEBAQEBAQEBAgIBAQEBAQEBAQEBAQEBAQICAgICAgICAgICAQEB",
            "AQICAgICAgQCAgMCAgICAgIFBQQEBQQGBgQGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwoKCgcHBwcHBwcHBwcKCgoK0goKCtIJ0gkICBcIFRUVFRUVFRUVFQwMCwsLCwsL",
            "CwsLCw0LCw0NDQ0NdUcPDg5Ho6MSPTw8PTy+TtAvLi4yMDvRoi+QqpCdPz/R0dHR0b+/PT08PDw8vp2dnU5OTk7QzKKidOzsL72939+D19eQMjIyM+TkqjblS1laWmVnb413fpeXqZiXn7Kl",
            "6MWJqaGXl5eWl5eGwVRU4GBXxBuwbBFss0BAbR87VFdUsGxVVVURs7NWVVacVbNWVrMWEVZsbFWzVlYSEbNWs7OzVlZWbFZWVhERVhGz09jtX2mez+pycoGamprqaI5FV5yOcY6BX9VvZmVl",
            "8vLyWllZWVnl5eXlWvJaWUvl5eWqXrlbeM/QotBN0Dw9PD09PDw9vzu/T8xKSzNOAQAAAAAAAAAAAAABAQEBAQEBAAAAAAAAAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAgEBAQEB",
            "AQECAgICAgICAgICAgICAgICAgICAgMCAgICAgICBQQEBQQEBAQGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwoKBwcHBwcKCgcHBwcKCgoKCgrS0gkJCQkICAgVFRUVCAgV",
            "FRUMCwsLCwsLCwsLCwsLDQ0NDQ0NdXV1dXUOR0dHR6NCUz46vr6+vr6+TTl0LTIzg+x0kOQ2kD3RPb89PT08PDw8PJ2dnU5OTk7v7+/MzKKi7Ozsvb2934PX19eQMjIyM/HkqjZKS1lZW2Vm",
            "aHF3mpmWlqGol5fJ7srGl6mKqKmpiom8YEBXysKf6ENUVBtAVbNAEVdXV1RAVrNAs1YRVVazVWxWVbNWVWwWbGwYbFYREhIREVYRs1ZWVlYREbNWVhERs4TEt36PX2mej7lRctWajXeO6pp3",
            "b1+bgmjqwa9oaGdmZmZlZWVaWlpZWVpaWllL5eXlS+O4rY/tgC1N0E470D09PTw9PDw9PT09PL+/TtB0AQABAAAAAAAAAAABAQAAAAABAQABAAABAAAAAAEAAQEBAQEBAQEBAQABAQEBAQEB",
            "AQEBAQEBAQEBAQEBAQECAgICAgICAQEBAgICAwICAgICAgICBAQEBQQFBAUGBgQGBAQGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHCgcKBwoKBwcHBwoKCgoKCgkKCQkJCQkI",
            "CBcXCBUVFRUVFRUVFRULCwsLCw0NDRgNGBgLDQ0NDQ11dXV1R0dHR0cQEBBBPz6/vk5OTk47O00vvS0yMtctLjI0M00/PT09PDw8PDw8O52dTu/MzMzMzKKidHTs7Oy9vd+DLtfX15AyMjIy",
            "M+SqqqpKSktZWmVmZ2+Bd3+YlpahqamXwMERyp+7qYqKu9NGpcOfl5XJUlc7O1RUVLBVVlcfVECzbEBVVRGzs1ZVsxGzs1azsxYYdXUYbBERERFsbBFsVlYRERIREVZWVhESs9vJp3hfaY+R",
            "X41fj494f2nBcneNjY+Oz3Bp8/TqgW9o4mdmZmVbWllZWVpaWVlLWVlZWrmLeu1oj010TTw8vj09vz08PT07PD09PDw8PT08AQAAAAAAAAAAAAAAAAAAAAAAAAAAAQABAQEBAQEAAQEBAQEB",
            "AQEBAQEBAQEBAQEBAQEBAQEBAQABAQEBAQECAgICAgIBAQEBAgICAgICAgICAgICAgQEBQQEBAUGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwoKBwcHCgoKCgoK",
            "CgoKCQkJCAgICAgICBcVFRULCwwMDBUVDAsLCwsLDQ0NDQ1HEqMQDg0NDRh1dUdHR0dHRxAQEBAQEBJBTz8aPL46PDy/PTpOOTAtLS3XMjMuTjw8PTw8PJ3Q0E5OTu/MoqKioqKiouwvvb3f",
            "34PX19fXkJAyMjPx5OSqqqo2SuVZWltlZmhxd5p+oZehqaGppMC8wdvJzqS7wMrTl5WklbxSHFJSUlJgYECwnFcfQLARs1VVsxFVs7NVVlZVsxGzERZsdQ4YbBERbBFsRxFsEVYRERFsEVZW",
            "VmwSsw3CrndfuWnpj41f6s/qmu31vJqNj+p2dnG52bya6nFv4mdlZWVlWllZWVlZWVlZWo947ceux0u5z7VfkL6dPDw9PD09PT08Tp2dPDw8PD09AQAAAAAAAAAAAAAAAAAAAAAAAAAAAAEB",
            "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",
            "aqJNTtCdOzw8nZ2dTk47Ozs7O52dnZ07AQAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAEAAQEAAQEBAQAAAQAAAAEAAAEAAAABAQEBAQEBAQEBAgIEAwICBAICAgICAgUFBAUFBAUE",
            "BAQEBAQGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwoKCgoKCgkJCQkJCQkKCgrS0tLSCAgXFxcVFRULCwsNDQ2EDg4QEBASoxISEhEOGIRHEEeEDkcQo6NPP08/",
            "T0Hm5kFBQUFBQUFPT09PT09APz8/Pz/R0dG/v7+/PT08PDydnZ2dTk5OTk7MzKJ0oqJ07Owv39eQMjLkNuXlS1lKNqqqqqpKqkrl5eVLWVlZWvJlZWbiaHGBjXd/eaukqaGpqZfFiqmfxtOb",
            "27K8zs7On8DAhZakhqUfcztUVLARVbOzERFWEVYRbBFWEbNWVlRts1RXsFVUsLCws2yzVhFsbGxsbFYREWxWdVd+uWmPuaWepZuCm5KSpp6RkZ7p6eme1OmS6cR2b29wcW+Afn93d7lLaG94",
            "RNVo6ks11y3qTDJ0L9DQzMzQO51OTk5OTk5OTp2dTu+dncwwAQEBAQEAAAAAAAAAAABIAAABAAAAAAAAAAAAAAAAAQEAAAEAAQAAAQABAAAAAAAAAAABAAABAAAAAQEDAQECBAIEAwQEAwIC",
            "BAQCAgUCAwQFBQQEBAQEBAYGBgYGBgQGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwYGBwcHBwcHBwcHBwcHCgoKCQkIFQwLDBUVCAgICBUVDAsVFRUVDAsLCwsNDQ0NDkcQEhJCExMTE0Gj",
            "oxISoxAQo6MQo6NBQUFBQU9PQUFPT09PT09PPz8/Pz8/0dHR0T09PTw8PDw8nZ1OTk5O0O/voqKioqKi7Ozs7OzsL729vd/X19eQMvGqSjZK5eUyaVnlWVlZWVlZ8mXVZmZnaG9xgXeMf3mr",
            "lqmpqamKxam2xcDJytvb1sWWlZWG3cDAoMkdc1dXVFRWVVVVVmxWEVYRbBEREbNWs1dXVBoZV5tXV7BWsG1WsFURbBGcnFYREWxWR1d4uWmlgoKRV1acpunpkdTpkdTU2tT42trUsnZwd395",
            "eXl5jHd3el8tg5ByK0tmS73X30pbHi90Tk3MoszQndDvTu/vzMzMzMzMzO8w5VlLAQEBAAABAAAAAQAAAAAAAAAAAAAAAAAAAAABAAAAAQEBAQEAAAEBAAABAAAAAAAAAQABAQEBAQEBAQEB",
            "AgICBAIEBAQEBAQCBQUEBAQEBQQCBAYEBAQEBAYGBAQEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwoKCgkVFQsYGBgYDQsLCw0YDQ0NCwsLDQ0NDQ0N",
            "DQ0YR0dHEBJCTz8/QE8/Pj5To+bgTxlB5hJBQUFPT09PT09PTz8/P789PD09v788PDw8PDw8nZ3MzE5OTu/MoqKioqKi7Ozs7Ozs7Oy9vd+D19eQMjIzM/Hk5KpKNoO1aevVXWVlZmVlZeJo",
            "aG9vb3FxgY13f395i5apqam2n8WXpMDovNObtJvJn5aklZaF3bwfc1cfV1ewsFSwVWyzs1azbBEREVYRsFcTV1HCxcm8vNPJGLNthGuwVhFssRFWbJxsdZtpm6+bm/DukZGRkenpkvAW9vn4",
            "+fbz9vn4pX9/fn93d42NcI3HXy6DLS4rMzQzMi0vMkstdNdN0KJ0ojnQTqLv78yizMyioqKiTjjiZ1nlAQABAAAAAAAAAQAAAAAAAAAAAAAAAQAAAAEAAAEAAAEBAAAAAQABAQABAAABAAEB",
            "AQEBAQEBAQEBAQEBAgIEBAUEBAQEBAQEBQUFBAUEBgQEBgYGBgYGBAYEBAQGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwoKCgoKCtIIDAsYDg4ODkcO",
            "R0dHR0cYDQ0NDQ0YhIQOR0cQEKMSEhJBQD8+Pj4+GULgTz6/PkFBQUFBQU9PT08/Pz8/P9G/PL5OTk7QTU2dOzydnZ1OonTs7KKioqLs7Ozs7C+9vb29vd/fg4PX15Ay8eSqqqqq5eUydDkw",
            "Ll58uVpaZWZmZmfi4m9vcYGNjXd3mn95ea2XqamXpJ/FlsDG6MbTytvbgsO7l6GVpJ+CRXNFc1cbaxkbG7NWsLOzbBFWEVazsB/JxZe7q7zCwoXTa5vFRK+ED1ZWnBFWEZycbFZfgpwWkvDu",
            "6dqS1NSRktqe+fn68/rz9vP4cn6Ad3eNjY2Nd15pzy2QLoMxMi10zHQxMS8vMr1OonQ5TTlNzKKidKLQzMzMoqLMollm8jY2AQEBAAABAQEAAAAAAAAAAAAAAAAAAQEBAAEBAQABAAAAAAEA",
            "AQAAAQAAAQEAAQABAQEAAQEBAQEBAQECBAQEBAQEBAYGBgYGBgYEBAYGBgYGBgYGBgYGBAYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcHBwcHBwcHCgoK",
            "CgoKCgoJFRULDQ4ORw5HR0cQEBBHRxgYGBgORxAQEKNCQlNPGT8+Gho9PDo8vz8+PL6+PU9PTz8/Pz8+0dHR0dHR0dG/PL6+nU10dHSiOcxNTaIvLi6DL3Ts7C+9vb3f34ODg9fX15CQkDLk",
            "5KqqSuVZqt9NdC+9arh62Me5aGZmZmZm4uJob3GNd5qMjH9/eXnYqZapl6SfxsafxcDFxryb7pzKwIqFoYlELEUeMMTK6KWCVFVtVLBtVmyzVrMRxLiLUJihxcLCxlDCppurmdPJpUcOVmxW",
            "VmyxERal8KaSkptI2vja+NSekunU+vr2+vb6+PrawYB3d3d3aGjqx44rMjGDLTCQg6LMMIODoi+QLaLMzKKioqJ07OzsooPVj1s2zDCQLltmSzY2AQAAAAEAAAAAAQAAAAAAAAAAAAAAAAEB",
            "AAABAQABAQABAQEBAQAAAAABAQEBAQEBAQEAAQEBAQECAQIEBAQEBAQEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcH",
            "BwcHBwcHBwcHBwcKCgoKCgrS0gkJCdIVCwsNGBgORxCjEhISEBBHR0dHR0dHEKMSQVNPPz8+Gjy+vk6+vk7QHtA90T8/Pz/Rvz08PD08PD08PDw8PJ2d0Dl0L729LS3fLdeQMtff39/fvd+D",
            "g4OD19eQkDIyMmrk5KoyM+SQTU6ioi8vLS5peq7tunHi4uJn4mhvb3FxgY13d4x/f3l5rqypqamXqYq2qcaXyMPJ2p6cssOFhoaFRTDowIqhltO80+gWVg8Rs2xVVbBC1qnGuqyrw9PDyJ/C",
            "Dq9Q68a8xkSvCxgRs1ZsEWymkm2ym6aR6emRnJySktTUkZGR6dTp1KaSm9pfmoyP5I5cNzTlMtctLZAudKLfLXTMdC3foqLMzOzs7C+9vb29j4B/jGhnNuVwcYFbWktLAQEBAAEBAQAAAQAA",
            "AAABAAABAQAAAAEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQICAQEBAgEBAgIEBAQEBAYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYH",
            "BgcHBwcHBwcHBwcHBwcHBwcHCgoKCgoKCgoKCgkJFAgIFNIIFRUVCwsLCwsLDXVHRxAQEBAQEBAQEBAQEBAQo0FPPz6/PDq+0NBO0E0edKJNOXROPD09PDw8nZ2dnZ1OTk5O0NDQoqKidOwv",
            "vb2D34PXkDIyMpCQ3jIz8eQy5KqqqjblWapOTk6dH8zMdL0vLS80Xnv7uHsnaHGNaGhvb29xcXCBjXd3f395fn6tqJepqaGptp/GtvzFw6+cFtvB04aGRMmIhqikwLzCp8K01tPEbWyzVLCw",
            "sp98uplQwtPCUMi8RqVQ67rJy7hERIKcVlYRbGxtgvCSnJKckpKSnJ6e6enU1NTU1NTU1NSSkpFfjI82S1s05Fkygy2DMte9vYPX7Ozsvb10oqKi7L2939/f3+zVeX+AaGhxgYGBcfJZW1vV",
            "AQEBAQEBAQEAAAAAAQABAAABAQEBAQEBAQIBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQECAgEBAgEDAwIEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYG",
            "BgYGBgYGBgYHBwcHBwcHBwcHBwcHCgcHBwoKCgoKCgoK0tLSCQnSCQnS0gkICBUIFRUVCwsLCwsLDQ0NDXUYdXVHRxAQEBAQEBAQEObmQVNPPz4+Pb6+TtBNOR4edC8wvS900E5OnZ2dnU7v",
            "oqJ0dKKidOzsL729vb29vYPX19fXkDIyM/HXornV5KqqNkta5cydTk3MTsyivS90L5Auj7m5+317jY13d3HicYF/fn+NjXd3jH9/eX6u2KypqaiYmLbFwLufpa9tkpvbbNbowqXJ1qXTvLzF",
            "pMK0ybvGycRtErBtEbit68bTxcXGn8jo26XGrbrCuERpfujpFlazEVacnJ6eFhYYphYWnv2R/feR1NTp2vf91JHp6UV31Us2NDRKTDbXg5DkMt/XkNffvb3f39+9Ly+939/fvd/fg+zVf3+N",
            "b3GNgeJm8llbW1k2AQEBAQEBAAEBAAEBAQABAQEBAQEBAQEBAwEBAQEBAgMBAgEBAwEBAQEBAQIBAQICAQEDAgMDAwMCBAQEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwYGBgYGBgYGBgYG",
            "BgYGBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwoKCgcKCgoKCgoKCgoKCtLS0gkJCAgJCdLSCBUVFRUVFRUVCwsLCwsLDRgYGIR1R0dHR0dHRxAQEBDm5uYQo6Ojo+BBT08/vzw6Tk6+nTs7",
            "nU107C8vdOx0dHR0dOzsL729vb3f39/f34Mu19fX3pAyMjLxg8w70TZ2eF+P8jODOz2dTk1OzHQvL3QvL2rtS0qPx3rrx393jIx3eXl+rq5/jY13d4B/f3l+rq7YrKiomJipxp+21tqbm8qv",
            "7rTpypuym8rKwa/WyVEJvKi46MvC6LIRRuiLq1DCxtPGn8jo26XGmbrJy0ToROiS6aZsVmwWApGenpH9kZHp6ZLa9tr6+Pb5+Pb52vr2ks9bSzY2NkxKMpCQkOQ0MjIyMtffg9fXLoPf34OD",
            "g9+9ajIykDaAeX9xZ2Zl1WVlZlvlqjIyAQEBAQEBAQEBAQEBAQEBAQEBAQECAQECAgICAgEBAgMCAgECAgIDAwEBAgICAgMCAwMEBAQEBAQEBAQGBgYGBgYGBgYGBgYGBgYGBgYHBwcGBwcH",
            "BwcHBgYGBwcGBgYHBgcGBgYGBwYGBwcGBwcHBwcHBwcHBwcHBwcHCgoKBwoKCgoKCgoK0tLS0gkICBUVFRUIFRUVFRUVFRULDAsLCwsLCwsNGBgYDkdHR0dHEBAQEBAQo+bm5hLm5ubm4EFB",
            "T09PT09PP9G/PDy+PDw8PJ1O0KLs7Ozs7Owvvb2934PX19eQ3t4yMjIyMjLx8eSDPD2dnTlLW0XPz746nZ3QTdDMoswvL6IvvS7Vfrm5ZniuuXh7fn55fnl5ea6ufn94d3+AgH9/eX6urq2s",
            "qKiYq8bGxbySkp7KytSRBZKcbbKypa+lr7Ker8rBpcLCmbroV1dQi8bGxsa66+ty28rr2H5puWlpaeuCbJLppmxsnpEWpp6R6ZGS1NT68/rz+vnz+vTz9vP5ks9ZS1lZS0oyMpCQMzQyMzIy",
            "3tfX19fXg9fX19fX3zLqjGZvjX9/jXFnZmZlZVoykDI0MzKDAQEBAgEBAQEBAQEBAQEBAQIBAQIBAgEBAgICAgECAgICAgICAgIDAgICAwQEBAUCBAQEBAQGBQQFBgYGBgYGBgYGBgYGBgYG",
            "BgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCgoKCgoKCgoK0tLSF9IJCAgVFRUVFRUVCwsLCxULCwsLCwsLCwsLDQ0NGBh1R0dHR0cQEBAQEKPm",
            "5ubmEhLmEkJBQUFPT08/P9HR0b+/PT08PJ2dTk7v76KiouwvvYMu19fX196QMpAyMzIzM+Sqqkq97048nU6dnTQxLXQvvaLQ0E3MTtDMTU0vL3S9LpC9Nuq5uVxxeI1e7WZKX65/f3l5rq6u",
            "fq5+f395eX6urq6urYuYqKif07IWkpGewZIE6Z6eFgnu7gnu6emesrKyr8qlypm4xoLorUREROjr6+ulhFF7rq5RRF+lgqWSnJJWnp4RFv2eppEB1Pr42tr58/rz+fPz+fPz+vP52ltbW1lL",
            "SuQzMzPkquQzMjKQ19fXkNfekNfX19fXS3d/jJqMf43iZdVm1dVlqsxOO8zfzJ2dAgEBAQEBAQEBAQEBAQICAgICAgICAgICAgICAgICAgICAgICAgQCBQIFBQUEBAUEBQQEBgQEBgYGBgYG",
            "BgYGBgYGBgYGBgYGBgYGBwYHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHCgoKBwoKCgoK0grSCtIK0gnS0ggXFwgVFRUVFRUVFRUVCwsLCwsLCwsLCwsLDQ0NDQ2EdXVH",
            "R0cQEBAQEBAQ5ubm5qMSEkLgQUFBQU9PPz8/0dHRv789PDw8nU5O7+/vonTs7L29LYMu19feMjM0qqqqSjaqqqqqqr09Ozw7Tk6dncxFMKLM1y/Q0E1NTdDMoqIvvS0tLS29gzU16upK42Zo",
            "aDU1Ssetfn55d3eajIx/eXl+fn6ufq6urq7Ymau2n8HakumeFpyekUgCnhYWFp6RkQeRBe6mkpuyFsJEuK1py8vtXst7Xl6lDHKuuO2ypZubm5ubm5KSpp6enpHUkgaR1PjU2tr58/rz+vnz",
            "+vn59vn62nJbWVnlqqqqqjY2quTxMjIyMjbyaGXk1WhZ1YGNgHdoZmbVWUvl5eVZWeTfzMzMTU47nZ1OAgIBAQICAQEBAQEBAgICAgICAgICAgMDAgICAgICAgIEBQUCBAQEBAQEBgQGBgQE",
            "BAYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCgkKCgrSCgnS0tLSCQnSCAkXFRUVFRUVFRUVFQsLCwsLCwsLCwsLDQsN",
            "CwsNDQ0NhIR1R0dHRxAQEBCjo+bm5kJCQkJBQUFBQUFBT08/Pz/R0dG/PT08PL6+nU5O0O+iouwvvb2939/fgy7X194yM+SqSkvlkMyi7zydnU7MzJ3Mok107MzMdC0vdMzMzKLs7HQtLb0t",
            "LtcuvZAuMlxbNjPjW2daSl2AeLlmWmV/mpqMjH9/f395eX5+rq6urq7YmYulnG2eppycpumekZGekeltFBQWFBae6QWekZtppUR6Ubi4uLjYeO3wAFG56YLw8Jubm5ub8PDp6Z6mpp6b2tTU",
            "1J6R1NT29vj2+Pj42trU1JKSkpJZW1lLS+VL5Taq5PHxqqryjZqNcG9bZmZlZtXy5VlLMpBKS0taWlk2kMyiL6LMTk5OTk5NAgIBAgICAgIBAQICAgICAgQEBAIDAwQEAwQEAgICBAQEBAQE",
            "BAYGBAQGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHCgoKCgoKCgoKCgoKCgoJCQkKCQoJCQnS0gnS0ggJCAgVFRUVFRUVFQsLDAsL",
            "DQ0NGBgYdXV1dUd1R0cOR3VHR0dHRxAQEBAQo6Ojo6PmQU9PT08/P9E+0dE+PtHR0dG/vz09PTw8PL6dTk7Q78yi7C+9vb0t34Mu197e3jIyMvHkM9d0vp2dnczMzHSiouzfvXTsdKKioqJ0",
            "MC+idL297L0tLYPX19cykNfXvUpKS0tKSjZLSzZLTExKS0q5rn9/f39/f39/eXl5fn5+rq6urtilkm3pnpFInqamkpKS6emcnpEWFp6enp4W6aavsoJRm6VRUVFpcsvwtFF4mwimnpGRkZFI",
            "6drp6emmkukUkumenp6R6ZLp6dTp1NSSkpKS1NTUpulLZVtbW1tc5Uo2SllZWeVxcdVm1VlZ5TY2qqrlWTaQdE7MdOyQ16LMzL29zMzMzMyioqKiAgICAgICAgICAgICAwQCAgQGBAQEBAQE",
            "AwQEBAQEBAQEBAQGBgYGBgQGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwcHBwcHCgoKCgoKCgoKCgoKCgoKCgoKCdLS0gkJFNLSCQnSCAgVFRUV",
            "FRUVFQwMDAsLCwsLDQ11dXV1dXV1R0cQEBAQEBAQEBAQEKOjo6Ojo+bm5uZBT09PPz8/Pz7R0b89PTw8PDw8vr6dnZ2dTk5O0NDvdOwvvd+D19fX194yMr0yMjLx5PHX775O0E7MzKKi7Ozs",
            "L+wv7Ozs7C8ukNeDLb0vvYPfLd+DLtfX1zIzMzMzMjZLMjZKWeU2NjY2S2VmWltbea55f4B4rn95eXl+fn5+fq6urthp6ZtWnpKeSP2Rnumm6enpkQeekZGRnp4WpqamnJubspuCgqWlr/Dw",
            "noKlVm2SnumenpGRnpKSkZ6RkZGRFpHp6Z4Wpp6ekZGRkZGRBASRBJEWkXJoZmZmZWVZWVlZWVnl1W9oZ1lL5UtLWVlZ8mVLkJDXzMzMzMxOTsx07KKizMzMzL3fL+yiBAQCBAQEAgQEBAQE",
            "BAQEBAQEBAYGBgQEBAQEBAYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCgoKCgrS0goKCgoKCgoKCgkK0tLS0gnS",
            "CRcICAgVFRUVFRUVFRULCwsLCwsLCw0NDRh1dXV1R0dHR0cQEBAQEBISEhJCQUFBQU9PT09AT09PTz8/Pz8/Pj7Rv789PDw8PDy+vk6+nU7vTb2QkDUyvb2D19fe3t7ekDMynT+dkDCivcxO",
            "osxOnb/Q173fkDOq5dfM7L3fvd+DMjTkMteQMteD19fXkDIyMjIzMzMzMpAzMjKqqjZK5UpKSkvVZmhob4yAjWhoeH53d655fn55fn5+rq57pZGSkpGmnJEGAgJIkenp/QcUFBUVFBQUnp6e",
            "kZ7u7gUFnqabgu6m6emSkpKSnpKm6enp1JIWkZ6enpGenpGenpFI/QJIkZFISJFIkQKenqbpRW9mZmZlZfJaWlpZWdVvgYFoaOJmZmdlZmhoZeSQMpC9oqKidHR0onTs7OzsonS9g9ffvS/s",
            "BAIEBAIEBAYEBAUEAgQEBAYEBQYGBgQEBgYEBAYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcKCgoKCgoKCtLS0tLSCgoJ",
            "CgrS0gnS0gkJCRcICBUIFRUVFRUVFRUVCwsLCwsLCwsLDQ0NGBgYGHVHR0dHRxAQEBAQEBCjEhJCQUFPTz8/Pz4+0dE+Pj4+Pj7R0b89PTy+naItL06+Tk50L6LMdDVKSktZ5NfXMjLX3jIy",
            "kC89QNE9vk090b89PT09v78+dDTkSkpKWVo25C+934ODg9fXMltvjWiq3jKQMjYyMjIyMpDX15CQMjIy5Ko2SktLWVlaZVxoaGhocW9oXGhoZ42Nea55fn6urq7Y2GnUs6aRkZ6mpqYWphaR",
            "np6eFBQUFBUKFRWekZGeFqYWFhaSr5ymnhaSppGe/ZH9BJH96ZwUkZEHkZEUnp4UFBSRkZGRnv0Enp6RFgSeFqbPZ2ZmZmZlZWXib2ZocX9/d3d3jXd3jXeNgWblMjSq1729Ly8v7Ozsvb29",
            "vd/fg9fe170v7C8vBgQEBAQEBAUEBAUCBAQEBAYEBgYEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwcHCgoKCgoK",
            "CgoK0tLS0tLS0tIJ0tLSCQgICBUVCBUVFRUVFRUVFRUVFRULCwsLCwsLDQ0NDRgYdYR1R0dHRxBHEBAQEBAQEBAQ5ubmEhJCQUFPPz8/Pj4+v789PL6+PE450KJ0Oewu1y0u1y4zqqo0MzVK",
            "SkpZWlpLS1lK8TK9vr/RPTydOz08PD09PT09PTw7Oy0wLTKqNjZaW1mqSlvyNmZmWWZogXdvMt6Q19fXMpAyMjIyMjIyM+Q05Ko2qjZLS1lbW1tbW2VnZmdoaGZmZ2dxd39/jH95eX6ursfa",
            "bW2mkUhIBJGengIEkZ6e6enp6Z6eB54JFJ4HkZGenp6eFKampqacnJKS6ZLp6enpnBSeFJ6enp6enp6enp6ekZ6eBgeenpGenp6eppJfb2hoaGhvaHd/f39/f39/eIx3cY1Z5GZmSzM0quTX",
            "vb3f39+Dg4PXg9fX1y0t19eDvb29vb29BgQEBgYEBAQGBgQEBAYGBgYEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwYGBgYHBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcH",
            "BwcKCgoKCgoKCgoKCdIJCdLS0ggJFBUVFRcVFRUVFRUVFRUVFRUVFQwVDAsLCwsLCwsLCw0NDQ0NdXV1R0dHR0cQEBAQEBAQEBDm5ubm5ubmQkFBQU9PT08/Pz8/Pz8/0b+/PTy+vk5OTk7Q",
            "onR0L70t1zIzMzIz5KpKqpBNojIyok08PDw8PJ2dOzw9PDw8PDw8nZ1OnU69dC2Dg9/XMzblNktbZWhxb2hoaHF3jYGB5eVL5VkyMjIz5OTk5KqqqjY2WUs2SktZWVlaW1tbZWZob3Fvb3Fx",
            "cYGNjY2ajIx/f35RFm2cnJ4CAgEBAQIEBgYHBweenp7p6enp6Z4WFhUHBwkKB56enp6enp6enp6enp6enp6enp4UFJ4UFBQUFBSekZ6eFJ6e6emenhYWnI93jXd3jIB3d3eNjY2BgXGBgWjl",
            "5PHkNqrk5OQ0kDIzquU2kDLkqqrkkJCDg9+D197X19fX19fXBgYGBgYGBAYGBgYEBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwcH",
            "BwcHBwcHCgoKCgcKCgoKCgoJCdLS0tLS0gkJCAgVFRUVFRUVFRUVFRUVFRUVFRULCwsLCwsLCwsLCwsLCw0NDQ0YDRgYdUdHR0cQEBAQEBAQEKOj5ubmEhJBQUFBT09PPz8/Pz8/Pz8/Pz8+",
            "0b89PT08PDydnZ1O0NDvzKLsdC+9vS29L3ROPL88PD08TtA5TZ07zMw7nU6dnZ2dnZ2dTk5O79DQTh/fLdeDvezM0MyQ5OQ2SuVZ1dVmaG9vb2iNcY1m1WbyWeXV1VlL5UpK1W9oaFtZW2Zb",
            "W1tbXGVnb3FxgYGBcXFwgY13gH9/f3+uaaabFp5IBJEHnp6RkQYGBgcHCgoJnp4UFqbp6ZLp6ZKSppKmFp4WFpGeFp4WFQmeFBSeFBUVFhYUnp4UnhYWFJ4WFJ6eFJ6eFBaebXd/f3d3d42N",
            "jY2NjY2NZ1lZW+VKNqrlNuTk8eSqNjZZWUrxMqpKqjIyMjIyMjIyMjIyMjIyMjIyBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBwcGBwcHBwcHBwcHBwcHBwcHBwcH",
            "BwcHBwcHBwcKBwcKCgoKCgoKCgoKCgoKCgrSCdIJFBTS0hcVFRUVFRUVFRUVFRUVFRUVFQsLCwsLCwsLCwsLCwsLCwsLCwsNDRgYGBh1dXVHR0cQEBAQEBAQ5uaj5hLm4EFBQUFBQU9PT09P",
            "Pz8/Pz8/Pz4+0dG/vz08PDw6nZ1OTk7MoqLs7KK+v787TdC+PL+/PDqdnU5OTk6dndCizE2i7L29L05OTqLs7C+9vezs7HQvvS/sdHR07Ozs1+Qygy3XM+TkMzIyMjPk5DQ2NlnV1WiBjXFo",
            "Z+Job29xjY1xcXdxb3FxcXFoaHGNjY2Nd3d3d3d3d3eMf39/ecFWkhaRBAYGkQeenp6engcHBwcHB54VFRYUFBaRkZzpkdTa6ena2p7pkukUktr91JKSkpLp6eme/Z4WkRQWFRUWFRUWFhYW",
            "FpwUV5qampqamnd3jY1xZ2bVWVlaWVlZ5eXl5Uo25VlLSkpKquSqSqqq8fHx5OTk8TMz8eSqqqqqquTxBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHBwcHBwcHBwcHBwcH",
            "BwcHBwcHBwcHBwcHBwcHBwcHBwoKCgoKCgkJ0tLS0tLS0tLS0hQUFBQUFBTSFxcVFRUVFRUVFRUVFRUVCwsLCwsLCwsLCwsLCwsNCw0NDQ0NDQ0NGHUYdXVHR0dHRxAQEBAQ5ubm5uYSEkJB",
            "QUFBQUFBT09PT08/Pz8/0dG/vz09PDw6vr6+nU5OTtBNTU3QotCdPL+/Pb+/vz08vr6+vr6dnU5OTk7QzKKionTs7C8v7OzsLS2DLS29vS8vvb0vLy+9373fg9eQ15DX19fX1zIz5OTk8eTk",
            "qqqqSkpZWvLVWllaWltlZWVlZ+Jvb2+Nd3d3jIyMmpqMf39/f395eXl/f3l5eXl5flEbmxaekQcGkQcHBgYGkZEHnp6enp6RkZ6enhSeFBYWFrEWFhackqbppqbpkpKekpymFqaeFhYWFhYW",
            "FhYWFBQUnp6eFBYWsREWxH+ampp3jYFxaGdmZmZlZWVlZdXy8vJaWVlZWVlZWVlL5UtL5UpKSkrj40pK5eXlS0vlSkpKSkrlBwYGBgYGBgYGBgYGBgYGBgYGBgcGBgcHBwcHBwcHBwcHBwcH",
            "BwcHBwcHBwcHBwcHBwcHBwcHBwcKBwcHBwcKCgoKCgoKCgoKCRQUFNIJCQkJCQkJ0gkUFBQVFQgIFRUVFRUVFRUVCwsLCwsLCwsLCwsLCwsLCw0NDQ0NDQ0NDQ0NDRgYdXWEdUdHRxAQEKPm",
            "5ubmo+bmEkJBQUFBQUFPT09APz8/Pz8/PtHRPT09PTw8PDs7PDw8vjw8PJ09PD3RPb+/PTydnU5OTk5OTk5OTtDQ76Ki7OwvL+wvL729vS2D19fXg9/fLS2DLtcuLi7X19fX3jIy5OQzMzMz",
            "M+SqquTkqkpLWVlZS0tZWVpaWvLyZWVlZWZmZ2fi4mhvb3GBgY2NjY13jH9/f395eX9/f39/eXl+fn5+rmkcV5IUkRYUBwcHBwcHnp6enp6enhQUFBSeBweRB56enp6enp6eFBYWFhYWFhYU",
            "FBaenhUVFBSenp6enp6enp6eFRYWFrFsbFYYcn+amnd3d3eBgYFwcW9vb2ji4uLiZ2ZlZWVlZWVlZWVl8vJl8vJlZWXyWlpb8vJaWllZWVlaWllZBgYGBgYGBgYGBgcGBgYHBwcHBwcHBwcH",
            "BwcHBwcHBwcHBwcHBwcHBwcKCgoHCgoKCgoHBwcKCgoKCgcHCgoKCtLS0tLS0tIJCQgICBUICAgIFRUICQgICBUVFRUVFRUVFRULDAsLCwsLCwsLCw0NDQ0NDQ0NDQ11dXV1dXWEhA4OR0dH",
            "R0dHRxAQEBCjo+ajEhISQkFBQUFBT09PTz8/Pz7R0dHRvz09PT08PDw6vr6+vr6+vr6+Tr5OTk7Q0NDMzKJ0dOzs7OzsdKJ0dOwvvd+D19fX19fX3pAyMjIzMzMz5OSq5OSqqqrk5Kqqqqqq",
            "quPjSuXl5eXlS1lZWltlZWVbW1tlZWdnZ2dlZWVlZWVcXFxnZycnJydocHB2dnZ2mpqajIyMjIyMjH9/eXl5eXl5eXl5fq55fseCH/AOnhQWFhYUnp6eFBSeBxQWFBSeFBQUFBQUFBQUFJ4U",
            "nhQUFBQUFBQUFBQUFBQUFBQUFRUWFhYWFhYWFhQWFhYWFrGcEVSzj3+Mea5/f3+MjIyad3d3d3eNjY2NjY2NjY13d3d3jYGBgYGBgYGBgYFxcXFvb2/i4m9v4uLi4mdnBwYGBgYHBwcHBwcH",
            "BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCgrSCtIKCgoKCgoKCgoKCtIKCtLS0tLS0tLS0tIJ0tLSCAgJCAgUFRUVFRUVFRUVFRUVFRUVFRUVFRUVCwsLCwsLCwsLCw0NDQ0NDQ0NGHV1",
            "dUdHR0dHRw4OR0dHEBAQEEdHEBAQEBAQEKOjo+bm5ubgQkFBQU9PT09AP0A/Pz8/Pz4+0dE9PTw8PDw6Or6+Tk7QTdDQTTk5onR07OwvLy8vvb0tg4OD19eQMjIyMpCQMjIyMjIzMzMzMzM0",
            "5KqqNqqqqqo25eVLWVlZW1tbW1tbZWZnZmhoaGhocXHqjY13jXeAeHh4eHh4x17HXnt7e3t7e3t7e3x8fHytmZmZmZmZmZmZrZmtmZmZmZmZraurmYtpOoIRFp4WFRYWFRQWB5ycm5wWFJ6e",
            "np4UFBQWFhQUFBQUFBYWFhYWFhYWFhYWFhYWFhYWsRYWFhYWFhYWFhYWFrGcnFazVBqCe3uZiq3Y2K56en5ex8fHx3h4eHh4eHh4eIB3d42NjY2NjY2Njerq6nFob2hoZmZmZmZmZmVlZWZm",
            "BgUEBAQGBgYGBgYGBgYGBAYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYFBgYGBgYGBgYGBgYGBgYGBwcHBwcHBwcHBwcGBgcGBgYGBwcHBwcHBwcH",
            "BwcHBwcHBwcHBwcHBwoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgrSCgoK0hcXFxcXCBUICBUVCAgIFRUMFRUVFQwLCwsLCw0NDYSEhISEDg6EDw8PDxAPEKOjo6NCQkJTUxk/Pz8/Pz4+vxo9",
            "vz4+zc3Nzc08PL6+vjw8vr6+0DlNOR4eHh4eOR4eHr0tLS0uLisrMSk0NDc3TEuOjo5mj4+56rl4eHh6fn7rfZmLq6u3qJeXlYiIiIiIiIiIiZWVpJekl6GomKesqZaVlZVQHYKbbKYWFrGc",
            "nJwHbY6OMJycFpycFhaenp4UFBQUFBQUFRQWFhYVFBUVFRYWFhYWGJwWCRZWs7GcnBEREbNVs1ZsVrOwVxvDu5irrOvHd3EnaGhcXVtMTExMTExMSkrj4+Mz3t4zNDQrMt7eLi4uLi4uLS29",
            "vb0vLy8eHh4vHtDQAQEBAQECAgICAgICAgICAgICAgICAQICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgUFBQUFBQYGBAYFBQUFBQUFBQYGBgYFBgYGBgYGBgYG",
            "BgYGBgYGBgYGBgYGBgYGBgcHBwcHBwcHBwcHBwcHBwcHBwcHBwoKCgoKCgoKCgrS0tLS0goK0hcICAgIFxcXCAgVFQwMDAwLCwwMDAwMDAwMCw0NDQ0NDQ2EhA4ODw8PDw8Qo6Ojo6Ojo6Pg",
            "QlNBQkJTU1NTGRkZPz8ZPz4+Ps3NvxoaPTw8PDo6TjlOvtBOOk05OTlNOR4eLS4tHh45HiwuMTgxODgyNo6ON45cI1vqaGjq7cfHeHp6epmLmYqYoZehlpaXlZaXl5ahoamsrKytfdjYfIep",
            "rauoy2GCVVdtFBYVbY6OjZpxz18fGGwWbLGcFpxsEVYRVlYRERFsGA0REVazs7NVsxESERhVRXIfQhARDg5sEXWcGJxzV1dXVB9v/nhvjXt7e+24j46P7bmONjU2NisrNjIxKy4t3jIr3i4t",
            "Lx50MB6iMDDMoqLQTU2+Tk2+vk2dvr6+AgEBAQIBAgICAgICAgICAgICAgICAgICAwICAgICAgICAgICAgICAgICAgMCAgICAgICAgICAgICAgICAgICAgUFAgUCBAYGBgYGBgYGBgYGBgYG",
            "BgYGBgYGBgYGBgYGBgYGBgcHBgYGBwcGBgYGBwcHBwcHBwcHBwoHBwcHBwcHBwcHBwcHBwcHBwoKCgoKCtIKCgoKCgoKCgoKCgoKCQgIFRUXFxfS0tIKChcXCAoXFwgIFQsLDQ0NDQ2EhA4P",
            "EKNGRhAQEBCjEhJBQRKjo6Ojo0Lg4FNCQlNCQlMZGT4ZPj4ZPr6+Pho6vjpOPDpOvr6+OR4eKystIDA0OEUxRTg1NzQrK8+O1c83z1+Puepcuerqj+3HeHleXn2LfX2Lq6yLp6mpqZaWiqt9",
            "mVDr63p6i5mKiYl8f3h3d2fPEbA4anMbz4GMjJqampqNjs9aV0VoRRgYGA4RDg4REWwYV3MRVhIREWwYEWpXc3KNf3/qX1/VRYJXHzAwRVlvZWbyWTZZXVtZZeJdgcd5ubi4RF9fX2lpaY4x",
            "OF9qkDhRkDE0kB4wODE5MGp0nU10L70tvb0vH02+vr5Ovr6+AgIBAgIDAwICAgICAwICAgICAgICAgQEBAQEBAQEBAUCAwICAgICBAICAgICAgIEBQQEBAUEBAQGBAYEBAQEBgYEBAYEBAYG",
            "BgYGBgYGBgUGBgYHBwcHBgYGBgYGBgUEBQUEBgYGBgYGBgYFBgQGBAUGBgYGBgYGBgcHBwcHBwoKCgoKCtIKCgoKCgcHBwcHBwcHBwcHBwoKCgoK0tIK0tIKFwgIDAgMCwsLCwsNDQ0NDQ0N",
            "hA0NDBcXFxcVFRULDQ0NCwsLhA6jT08TE1MZGUKjQkE/T0KjEOBTU1MZGRk/QELg4FMZGVNCQkJCUxNPPz3Nvxo8TTBNPxs9PDo5MDg3NjQrLi4uLi4tLDhyjo44z2nt1Y5EuLpQULpQl5ep",
            "tqSVh6GKipaIiaSoq5mZi4urlpepi5l7fnZ2dm8nV3NbZ4F3eX9/geJlZ29vmneBcHCBjWjPz89fRTBXc0VLb4GOj9VfX89f6pqBjY1v4tVlcIHigYHi4oHi5DExqjblWZBzakvkkOQfHt41",
            "MiAwLSw4z88wQzmiRUUfOzofOjpNTUNDOUPNzT5TU1MZPjy+PBpAoxKjRqNCo6MSBQICAgQEBAUGBQUFBQUFAgICAgIBAgICBAQCBQICAgIBAgEBAgICAgICAgICAgEBAgICAgICBAQEBAQE",
            "BQICAgIBAQEBAQECAwICAgIBAQEBAQECAgICBQIFBgYHBwcGBwcGBgYGBgYFBgYFBgYGBgYHBwcHBwcHBwcHBwYHBwYGBgYGBQYGBgcHBwrS0ggJCgoKCgoKCgoHBwcHBwcHBwcHBwcHBwcH",
            "CtIIFQgVDAgICBcICAgXFxcXDAgMDAsLCwsVCAgXFxcXFwgMCw0NDYSEhIQNDg4OhISERkI+Ok46TU0tMR7QvtDQ0ENDQ006Or45OU2+PDw6HxwaPL6+vkO1Hh4e0B4eICwsICoqKzUpKWRi",
            "I137JSfqx4Bwx+vHx+t8q4mIhlC6Xl5Qn1C6xsa4eMde615o1Tg21Y2PaJqajZqacUrVWVlKOTvMSmfi4mVlzziOZ4GBgXFvcGZZSko0ODBqS8/VZtVZWVlLWVk0H8x0dBo9c0Uwc8xUVFZs",
            "VVUOFhFVP806GRk+zb8ZUz4+OzAwdNDQvkO+PL/NPL8+Pj7RPr/RGRlPPjw60NDNzc0+Pj4/GT4+zc2/AgEBAgICAgICAgIFBQUFBAQFBQUFBQQEBgUEBQIEAgICAgICAgICAgICAgICAgIC",
            "AgICAgUFBQQEBQUCAgIBAQIBAgEBAQICAgICAgMBAQECAQEBAQEBAQEBAQICAgQFBQYGBgYHBwcHBwcHBwcHBwYGBQUFBQUFBQUFBQICAgEBAQEBAQECAQEBAQIFBAYGBgcHCgoJCQgI0gkJ",
            "CQrSCgoKCgoKCgrSCQgIFQwMDAwIFRUICAgICBcXCAwMDYQODxAPDw4PDw4QEKMQo6MQEBCjEA8PDhCjo6Oj4OBCow8NDUcaOj4cvs0cPlNTU+BTU0JTPz9CQlMZGjpNLy4t0DksOM+Ojs/P",
            "zzTPj49cZlxcj7l47e3tuXiAgHl5eXp8UKuKq5+Lfevr68fHXrn7lFyUS8/POCweHENNatWOz8/Pz88zG1Zz3zSQHztVGk49OaLMPkILGBsfO1ezsFdzc8xTEkFgDw+EhEYSsFRzV3NFc8zM",
            "nT9CGAsLDAsYGBgYR6NCPj5PPjzNPTw8vr48PE5NTU06PD48vi/sTezsHqLQ0Dk5dDl0LTkwLjA6QhAPo1PNzb/NPhlTU+CjAgEBAQECAQEBAQIBAQEBAQICAQICAgMDBAUEBgYEBAQEBAQE",
            "BAQEBAQEBAQGBAICAgUFBgYGBQUCBAICBAICAgICAgICAgICAgICAgICAgIBAgICAwICAgICBAICBAIFBAUGBQUFBQYGBgYFBQUFBQUFBQUFBQQEAgQCAgICAgICBAICAgICAgUEBQUEBgYG",
            "BgYGBgYHBwoKCgoKCgoKCgoJCBUVDAsLDRgYGBgODhAOGIQPEEYPEA8ODg4ODg4QRw4ODg4QEEcQoxANDRBCU09CUxlTQlMZGVPgo6MQDw4ODoQLDQ8QQhlTQU9PGVNCoxISQkLg4EIZzRwc",
            "zRlTU1NT4BkaHx85MB4wclFpae2PN45pxrqZfX2ZrevrmZiptraomKurq6erq7eLUH3renu4uWmPjo7PNzgxMR5DGUITQqOjEBEREKPROr46PkKjDoSEDhIQoxCjUxkTDg0Oa0ISERITHz0/",
            "ExNCEg8PYEZGa0JAG0IOERJVs7MSEUcQR0dsVR9NOb46PD1UG0ARRw4PDw8PEKPgQkFPPz9TPhkZPxk+Hz8Zvr8Zo4SjUxgNDQ0ODg4OEKOjQlNTAgEBAQEBAQEBAQIBAQEBAQEBAgECAQEB",
            "AQECBAQCBAUFAgICAgIEBQQCAgQEBAQEBAYGBAUGBgYGBgYGBgYGBAUCAgICAgQEBAICBAQEAgUFAgQEBQQEBAYGBgYFBQYGBgQFAgEBAQEBAQEBAgICAgICAgUFBgYGBgYGBgYFBQYEBAYG",
            "BgUFBQYGBAUGBgYGBwcHCgoKCQoKCQoIFQsNCwwVFwoKCgoKCgkJCgoKCgoHBwcKCAwNGBgPEA4OERAQEA8ODhALDBcKCgoKCgcK0hUMDQ4QD6NTzUMaPDo9QE9TQuBCQqOjo+BCGc2/PDw8",
            "PT0av83Nzc09HM0+GUA+PDrQHiAsLC0sICwsLCoqKiouLSAe5yyOjtW4usft7bhe6+tQn4qXiYmJiKCKzlDrUFC67WmOjo43RUVhOU08Gjs9PRs/QEJCEqMQDhgNGBESERgLCw0QQUFPPz9P",
            "oxCjEhIQGBETzD8QERIOhA4ODg4YGA0VCRYYGBh1EUJAsLBUP7BVVBuwVD86nT0/Pz8/PxkZPz8+Pj7Nvzw7GRlzzD4ZT09B5ubmEBAQEBBHEKMQRw5GDw4ODhgORw8QAAEBAQEBAgIBAQEB",
            "AQEBAQICAQICAwIBAgEBAQECBQICAgICAgIEAgICAgEBAQEBAQABAQEBAgICBQQEBgYGBgYHBwcHBwcHBwcHBgYFAgICAgIFBQQEBAQFBAIFAgICAQEBAQEAAQEBAQEBAQEBAQEBAQICAgQE",
            "BAYGBgYGBgcHBwcGBwYGBgYGBgYGBgYGBgYGBgYGBgUCAgICBQYHCQgIFwgICgoKBwcHBwcHBwcHBwcK0ggICAgIGBgLhA8PDQsICQgKFxcICAgMDBUVCBcXCBcVCwsLhA6EDg4PEkJTGRkZ",
            "Pz9PU0JB4FM+PlPgGRkZPs2/PD09Ly4uK5AtLznQOR4eIC0gLC0vLS0wHjlNHzktODdMTEwjI5Rc+1wl+yYm7V5Qn1DrXu3qlJSUlI+P+4/q6mj7lDe1tUM7P1M+PT5APz8+vz0/Pz8SEhEQ",
            "oxJBQlNPT0ISEA4ORw4OEBBCQhIPDQ4RERFAOz1UVFRXE0JAP0BAEhISRw0LGBgYDhgNCxULCwsNDkI+Gj09Gjw8PJ2+vtA5TbW1csboOL4ZU1NTT0FBQULgoxJCQkJCEhKjQU9PT08/Pj8Z",
            "AQEBAQEDAwICAQEBAQMDAwICAgMCAgMCAgIDAgECAQEBAQEBAQEBAQECAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQECBQYGBgYHBwcHBwcHBgYGBAUEBQQFBAQEAgIFBQICAgICAgICAgICAQEB",
            "AgICAgICBAQGBgYGBgYEBQQGBQYGBgYGBwYGBgYGBgYGBgYEBQICAwICAgIFBQYGBgcGBgYGBgcHCgkXFwkKCgoKCgoKCggICAgXCgoHBwcHBwoKChcIDAwMDAgIFRUVFRUVFQwLCwsNDRgL",
            "Cw2EDxCjEA8PD0bgU08/Ph9NLTEfczhyRWpFdE2+vr7QHi3n5ywtLTGQLr0e0DkwObXnICC9Ki4rKSMoXCUlXChcuV546+teup+Kq1DreICAx+3q6rnHXsdolCOUlI6Oubjty0Ryco5fcnQw",
            "LTAwHxo+GUKjEkJCQkFPGT8ZU1NTT09Co0JAT809PTo6Tjo+GRsfHz9VsxFsDQ0OEqMODQ0LDAsLCwsLCw0YGBBCEqOjo6MQEBFBPz49nUNzMKK10Gm4i15fz3JFRR8fvz4/Pz8ZGT4/Pz8/",
            "T0I/vz4+vz4/4Bk8AQEBAgICAwICAwEBAQICAgICAgEBAQIBAQEBAQEBAQEBAQEBAAEBAQICAQEBAQEAAQEBAQIBAQEBAQEBAQEBAQEBAQECAgUGBQUFBQUGBgcGBgYGBgYGBgYGBgYGBgQE",
            "BAYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYFBgYFBgYGBgUGBgUGBgUGBAUFBQUFBgYFBgYGBgYGBgUFBQYGBgYHBwoKCtLSCgnSCgoKCgcKCgoKCgoKCtIK0ggICAwMDAsLDQ0N",
            "hISEDg8QoxISDg0OQhkZGRlPExJVVD09Tb4c0GFUQlYLDUBFc3NycnK5eLlpX19fcjg4apA4No+ON0Vyy2mP1WaOjjbPS46Pj+rtunt6eYCAgIx4x8d6fYuol6mKp6ufUJl9enp6en1Qul7r",
            "xstpUUVNRTg4OxMbVLNVPz/NHBw8PD08PDwaPhk7HztUVDsfRTEwOxpAQBNCow4ODg4NDhAQDoSEDQ0MCBgQEBJCQkISEhERR0dHdRhHQL88PDs7vk5OTaLQzVHCaUS4urfrjyqjF+AcH99q",
            "ML87Ozs9QBCjQUFPT09B5hAOEBAbN0pLAQEBAQECAgIDAgECAgEBAQEBAQECAgICAQIBAQEBAQEBAQEBAQEBAQIDAgICAgICAQEBAQEBAQEBAQEBAQEBAgICAgICAgUEBgUGBgYFBAUEBQUE",
            "BQYGBgYGBwcKCgcHBwcHBwYGBgUEBgUEBQUFBQYEBQYGBgQEBAYGBgYGBgcKCgcHBwYGBQYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYHBwcHBwcHCgoKCQgICAgICBcXFxcXFxcICBUL",
            "CwsNDQ0NDQ0NDQ4P4ODg4KOjEBASH0VzOhw6Or6+TU05Tj9CDhgNDBcXChcLCwwKFxcX24RXco5fjo5Ljs/PckUwc3MbGj7NOXOCxFFpxsZeurjLuGnoUcOfqYqWlqGKioqrt6eplpept4uL",
            "rKmXu7aLUMZEXzc3MUNSGT46Hz0ZPhlCo0ISEhISQlMZGhoazb4fMM+Ojs84ODEwV7MODhJAPxkZPj4+Pj8/GRIQEA8OhIQYGA0LDRgOEBISEkITQD8/QD8/QBsbGjsfTXS9Hucewqx9fYt9",
            "uXhb4R8NDguEDQwMDQ6zc0pbMoOiPT8/GRk+PE2QkE04Ni1NAQEBAQIBAQICAQECAgICAgICAgICAgIBAQECAQECAgICAQECAgICAgQEBAQGBAQFAgICAgIBAQIBAgICAgICBQICAgICAQEB",
            "AQEBAgICAgIEBgYGBgYGBgYGBgcHCgoKCgcHBwoKCgoKBwcHBwcHBwcHBwcHBwcHBwoHCgoKCgoKCgoIFwoKBwcHBwcHBwcGBgYGBgYGBgUFBgYGBwcHBwcHBwcHCgoJCAkKCgoKCBUI0hcX",
            "FxULCwsLDQ0NDQ2EhBiEhA0NhA5Go+Dgow8SQkAaHB90MTeQOUM+QoSEhEbgRg+ECwwVFQsNDQ0LCwsLDRgPEj7NGWBGPk61Q83gRuCjRkZCTxk/GVNrYGBSQzAsOCogILVDQ7Ugae24xlCX",
            "mLaIiJeot6eKoZaGn7pexo8jjs8gHTkdHzk5HzoaGhoaGhoaGhoaPj4+GT/NHB9FODc3Nzg7RuAZPlNGDQ0NDQsMCw2ED6NTPj0cPL48Pj8TQlUTQkJCEhAODkdHERISEhISEhJCQRNAGxsZ",
            "PNC9UUTGtq3Hel8gKlkx7L6EDQwVCAwMCAwLFw49zdB0MC0xOM9FMZAwOdA8P09PAgEBAQIBAgICAQEBAQICAgICAgECAQEBAQEBAQECAgICAgICAgICAgIEBQQEAgIBAQEBAQEBAgICAwMC",
            "AgICAgICBQUFBQUFBgUGBgYGBgYGBgYGBAQCAgEBAAAAAAAAAQEBAQEBAQIGBAYHCgkKCQkJCQkJCgoHBwcHBwcHBwcGBgcHBwYHBwcHBwcHBwoKCgoKCgcHBwcHBwcHBwYHBwcHCgrS0goK",
            "CBULDhESRwsYRxJAExEOCw0NCw0NDQ0NDQ0NDQ+jo6OjRkZGRkbgGT4+PlNChBcXCwsNhA0NDQ0LCw0NhA4OhIQNDQsLDRhHo+BTQqOjEhKjD4RGQhkavtDQTtDQ0L48Gho6OSwgOUMcGRo7",
            "Ok0gMS0eLDEqIc9EeO1eup+XiYmIhlBeueomJ/tcIzc3NCsrLS0wLDlNOR8fHzrQTjq+0DkwLS4uMjU4RTkcU0bgEg4YR0IZPhlCEhAODg8PDxAQEBCjQlM/Ps0aGhs8HM0/GRlPQBs7Hzkf",
            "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",
            "OS8vLy90OTkwvdBNTTk5OR4eHjAtLSAuwmmOacaftnrHX3JFtR4tLS0xMS4uLXQ6GhkcPDs6HSs4MdC+OU7NUw8NEEESo6MLFRgVCAgICA0QCwoK0goKCgoKCAsLCwsMFQgIFRUVFQgI0tII",
            "AQEBAQICAQEBAgEBAQEBAQEBAQAAAAAAAAABAgYHBwcHBwcHBwcGBgUCAQEBAQEBAQEBAQEBAQEBAQABAQAAAAAAAAEAAQEBAQEBAQEBAAABAAAAAAAAAAAAAAAAAAEBAQEBAQEBAQICAgIC",
            "AgIBAQECAgICBQICAgYHBwcKCgcHBwcHBwUGBQUFBgYGBgUFBQICAQECAQEBAgUGCgcHBgIBAQIGBgYGBQUFBAUEBAUCAgICBQUFAgUFBwoX0goKBwcHCgwYDg4NDQ2jQhnNHBwcPhlrExwd",
            "Q1IcRUuONzg4ODFFHjk5TU6+vr6+vr5OTU050NBNRR9zUV9ygrKCVBpDQ81FkOi4uqSKxsaFulwjKTcjI0pKSko3SkwjI5QlJiUnJsfHduq5ue256mhbNjc3MTAtLi4rKzE4MTkdOhwaHBw6",
            "OjsfHiwtLS0rKy0eOTkedHR0Hh45OTk5Hh4wMC0xkC4qKji6tpmLtrfr6iddW+1pOEU50LXQHh5NTjw9Ox85LS4xMR6+Oj0bQEJCoxJCU1OjEBijPhKEDQwVCAoNEA8LCAwICgoKCgkJFQsL",
            "DQ0NCwsMFRUVCAgIBQICAQEBAQABAQEAAQAAAAAAAAAAAAAAAAAAAAAAAAECAgUFBQYGBgcHBwcGBgUCAgEBAAABAQEBAQEBAAABAAEBAAEBAQEBAQEBAQEBAQEAAQEBAQEBAQEBAQEBAQEB",
            "AQECAgUEBQQEBQUFBQYGBgYGBgYGBgYFBgYGBgUFBQICAgIBAQEBAQECAgIBAgICAgIFBQUGBwcHBwYFAgEBAQIFBQYGBgYGBQUEBQUDBQUEBQUFBQUFBgYHBwcHBQYGBgcHBwcGBwoMDQsX",
            "FxcLD1MZGT4aHBwaGhoaPs0fHjnQOhw8Ok45Hh4eOTk5Hh45LZDPuXrH7cteaXMNDAsNDxASElUPzVJSOWl9fZ+KiYpeRLnGx+omXCW5x2hcaO3Hurq6Xl56enp9enl4JiWUlCMjIyOUXOr7",
            "TDcxLTErKzg0N0o1NDQ4MTExRUUtLZA0NDQ0OCErX1FFvS90dDnQvrW10OjLuKu2mV7renjtTCwSGbXQMI5faWlyPho+Gk4eLx4e0Dw+T0ISo1MZGVNTQkJCo0JTGRzNPxCEDQ0LDYSEDxKj",
            "D4SEhAsICAgX0hcIFQsNDg4ODw6EhISEAQEBAQEBAQEBAQEBAAAAAAAAAAAAAAAAAAAAAAAAAEhISEgAAABIAAECBAYGBgYGBgYGBAUCAgIBAQEAAAAAAQABAQEBAQEBAQEBAQEBAQEBAQEB",
            "AQEBAQEBAQEBAQEBAQICBQUGBgYGBgUFBQUFBQUFBQUFAgICAgICBQIFAgUCtAUCAgICAgICBQQEBQYHBwcHBwcHBgYFAgEBAgICAgUFBQUEBQUFBQUFBQUFBQUFBQUFBAYGBgYHBgYFBgYH",
            "BwcHBwcKCAwMFQsMCBUNCwwLDQ9CGRo6TU05HjlNOSAuLi0gHjk5OdBDzc06c0VycmntuV/PKzgf2wpHQkISEBgNCwwYGBJVYGBzacftaV6LqFBQl6eLxrjt6uomJiYmgGN5en23u6h963p6",
            "6+vrfZnr6+t9ul5pj49o+1xcTDY3Nzc1Nzc3NzdKSik3aUs3MzcpS0TGaThFMHR0Ly04cmm4Xot9erhpTJSA7eootQ4NFUejhEY7kM82amo4apAwPBlTUz8+Gj4/PxlTQlNPPz8+vi05HA8V",
            "CBUVCAwVFQwLDQ2EDg4ODg8OhA0NCwsMCBUVDAsLhA4ODw8QAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASEgAAEgAAAAAAAAAAAABAgEBAQECAgIEAgICAgIBAQEBAQEBAQICAQEB",
            "AQEBAQEBAQEBAQEBAQABAQEBAgICAQICAgICAgIBAQIFBgUFBQYGBgUFBQUCAgUFBQYFBgUFBQYGBgYGBgYGBgYGBgYGBwcHBwYGBAUCAgICAgICAgUFBQUFBQUFBgYGBgUFBQUGBgUFBgYG",
            "BwcHBgYGBgYGBgcHBwcHChUMDAwMDAgKCAsODw8PEA4OhA2ED6NGRhJCQD8+PB8eHi8eHjA4jo7Pj1/PgzEx0EMaVBgLERFHEA4LCBULCw0NGA0Oo0BGHF+OXzc3X49paV6ru6ShoamYi318",
            "fX2trKeopJa7u7u7u6mKq8a4RF/PMSwsRZA4ODg3NzeUTI5cXFxcXPuPlLh46pSOjl/GiqReuESOzzVKjtWP+4+Pj483KyEpTI9fch0ZEUINDoQNDQ0XCoTNHt4yRTg4MUUtop09Gr8+Pj08",
            "PL6+vr5DzUKEDQsLCwsLCxUVCAgIFxcICAgMCwsNDYQODg6EGA0NDQsLDAwLCw0YAQAAAAAAAABIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASEgAAAEBAQEBAQEBAQEB",
            "AQEBAQIBAgICAwMCAQECAQEBAQEBAQECAQEBAgECAgICAQEBAQEBAQECAgICAQIFBQYHBwcHBgYFBgYGBgYGBgcHBwcHBgcHBwcKCgcHBwcHBwcHBwcGBgcHBgYGBgYGBgYGBgYGBgYGBgcH",
            "BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHCtIIFRUICAjSCggVCw2EDw8PDxAPEBAOhA0NGA4Qo6MSQlNTU0JCG1cfRWEfvr45Hk0aEgvSFxgOFQwLCwgICBUNDg0LCwsNDhASEmtgH3Jpjik3",
            "KWQ3X7jrXnqtrIu3q5+fn5+fn4Wpq+te7fuUI2QhISkrMS0sKjEqLCwsLCAsLC04NzdLIyOPxqlQXsapqKy3i+2PaGhoeGmONikrK0qOXDcpKTQrLTtghA0RHM0LCwsNDQwMCxXSFRBPDw0/",
            "HBs7H3MwMC8tdE2+Oz08HM1TRg4NDQ2ED0YSoxAOhA0NDQ0NDQ0NDYQODg4ODkcQEBAODQ2EDw8PDw8PAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBAQEAAAAA",
            "AAEBAQECAQEBAgEBAQEBAQECAgIFBAQEBAYGBgYGBgYGAgIBAgEBAQEBAQEBAQEBAgEBAQICBQICAgICAQECAgUFBQYHBwcHBwYGBgYGBgYHCQkVCgcHBwcHBwcHBwcHBwcHBwcHBwoKCgoK",
            "CgoKCgoKCgoKCgoKCgoHBwcHBwcHBwcHBwcHCgoKCgoKCtIIDAsLCwsNCwgXCAgICBUMCwsLC4QODg8Qo6OjoxAQEBBCU0FPP0A+VD8/Pjp0OTk7DggICggICAgICA0NDBUICBUMDRiEDQ4P",
            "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",
            "Ob4ZCwcXDAgIDBcKBwoHBwcHCtLS0gkJ",
        })
        local pixels=444*136
        if #src~=(pixels+768)*4/3 then return end
        local data=buffer.create(pixels+768)
        local map={}
        local digits="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        for i=1,64 do map[digits:byte(i)]=i-1 end
        local j=0
        for i=1,#src,4 do
            local a,b,c,d=src:byte(i,i+3)
            local v=((map[a]*64+map[b])*64+map[c])*64+map[d]
            buffer.writeu8(data,j,bit32.rshift(v,16))
            buffer.writeu8(data,j+1,bit32.band(bit32.rshift(v,8),255))
            buffer.writeu8(data,j+2,bit32.band(v,255))
            j+=3
        end
        local palette=buffer.create(1024)
        for i=0,255 do
            buffer.copy(palette,i*4,data,i*3,3)
            buffer.writeu8(palette,i*4+3,255)
        end
        local rgba=buffer.create(pixels*4)
        for i=0,pixels-1 do buffer.copy(rgba,i*4,palette,buffer.readu8(data,i+768)*4,4) end
        local image=game:GetService("AssetService"):CreateEditableImage({Size=v2(444,136)})
        if not image then return end
        if disposed then image:Destroy() return end
        artwork=image
        image:WritePixelsBuffer(top,v2(444,136),rgba)
        poster.ImageContent=Content.fromObject(image)
        poster.Visible=true
        fallback.Visible=false
    end
    local wash=pane(hero,"Shade",0,0,442,134,hex("090B20"),15,4)
    make(wash,"UIGradient","Dusk",{Transparency=NumberSequence.new({
        NumberSequenceKeypoint.new(0,.17),NumberSequenceKeypoint.new(.42,.46),NumberSequenceKeypoint.new(.68,1),NumberSequenceKeypoint.new(1,1),
    })})
    local waves=icon(hero,"waves",32,29,hex("C2ACFF"))
    waves.ZIndex=6
    label(hero,"SeaName","SEA 3",51,17,125,24,13,hex("D2C1FF"),bold,nil,6)
    local heroTitle=label(hero,"Selection",values.boss,21,42,271,44,31,hex("FFFFFF"),bold,nil,6)
    heroTitle.TextScaled=true
    make(heroTitle,"UITextSizeConstraint","FontLimits",{MinTextSize=17,MaxTextSize=31})
    local led=dot(hero,28,105,7,hex("BEA2FF"),6)
    local ledGlow=dot(hero,28,105,15,hex("BEA2FF"),5,.86)
    local stateText=label(hero,"Status","Em espera",42,90,232,30,13,hex("E5E3F9"),strong,nil,6)
    local function showStatus(text)
        if disposed then return end
        text=tostring(text or "Idle")
        local ready=text=="Idle" or text==""
        local out=ready and "Em espera" or text:gsub("^Fighting ","Em combate · "):gsub("^Waiting ","Aguardando · ")
        if out==stateText.Text then return end
        stateText.Text=out
        local tint=ready and "BEA2FF" or (text:find("^Waiting ") and "FFCE85" or "60EAC5")
        move(led,{BackgroundColor3=hex(tint)},.16)
        move(ledGlow,{BackgroundColor3=hex(tint)},.16)
    end
    -- Brief glints on entry or selection, no permanent render loop.
    local glints={}
    for i,s in ipairs({{216,43,4},{397,25,3},{251,75,3},{168,22,2}}) do
        local star=pane(hero,"Glint",s[1],s[2],10,10,nil,nil,7)
        star.AnchorPoint=mid
        local a=line(star,5,5-s[3],5,5+s[3],1.2,hex("FCEAFF"))
        local b=line(star,5-s[3],5,5+s[3],5,1.2,hex("FCEAFF"))
        a.BackgroundTransparency=1
        b.BackgroundTransparency=1
        glints[i]={a,b}
    end
    local pulse=0
    local function glimmer()
        if not values.animations or selected~=1 or compact or not shown then return end
        pulse+=1
        local id=pulse
        for i,star in ipairs(glints) do
            task.delay(i*.083,function()
                if disposed or not shown or compact or selected~=1 or id~=pulse or not values.animations then return end
                for _,bar in ipairs(star) do
                    move(bar,{BackgroundTransparency=.17},.14,function()
                        move(bar,{BackgroundTransparency=1},.41)
                    end)
                end
            end)
        end
    end
    hero.MouseEnter:Connect(glimmer)
    local controls=card(main,"Actions",1,150,442,205)
    local function rowText(p,i,y,t,desc)
        local medallion=pane(p,"Icon",18,y-17,34,34,"softAccent",10)
        icon(medallion,i,17,17,"accent")
        label(p,"Caption",t,65,y-(desc and 22 or 14),150,28,15,"ink",bold)
        if desc then label(p,"Description",desc,65,y+2,275,21,12,"dim") end
    end
    rowText(controls,"target",34,"Boss")
    rowText(controls,"swords",102,"Auto Kill Boss","Atacar o boss selecionado")
    rowText(controls,"shuffle",171,"Hop Server","Trocar de servidor")
    div(controls,18,68,406) div(controls,18,136,406)
    local settings=card(cfg,"Settings",1,1,442,354)
    local function section(p,w,kind,t,d)
        local emblem=pane(p,"Emblem",18,17,38,38,"softAccent",12)
        icon(emblem,kind,19,19,"accent")
        label(p,"Title",t,68,11,w-85,28,18,"ink",bold)
        label(p,"Subtitle",d,68,36,w-85,19,12,"dim")
        div(p,18,70,w-36)
    end
    section(right,300,"layers","Interface","Aparência e atalhos")
    section(settings,442,"sliders","Ajustes","Movimento e arma")
    local function caption(kind,text,y)
        icon(right,kind,30,y,"dim")
        label(right,"Caption",text,51,y-15,138,30,14,"soft",strong)
    end
    caption("display","Tema",98)
    caption("spark","Animações",152)
    caption("layers","Transparência",202)
    caption("key","Atalho",275)
    caption("blur","Desfoque",328)
    for _,y in ipairs({125,179,248,302}) do div(right,18,y,264) end
    label(settings,"Caption","Arma",21,78,160,36,15,"ink",strong)
    label(settings,"Caption","Auto Buso",21,258,260,44,15,"ink",strong)
    label(settings,"Caption","Esperar spawn",21,305,240,43,15,"ink",strong)
    for _,y in ipairs({122,254,302}) do div(settings,19,y,404) end
    -- Menus live on a separate layer, outside the scrolling pages and with
    -- their own click shield. Only one menu can own the layer at a time.
    local shield=button(panel,"Dismiss",0,0,1,1,50)
    shield.Size=UDim2.fromScale(1,1)
    shield.Visible=false
    shield.Selectable=false
    local function destroyMenu(m)
        for o in pairs(paint) do
            if o==m.root or o:IsDescendantOf(m.root) then paint[o]=nil end
        end
        for o,slots in pairs(table.clone(motions)) do
            if o==m.root or o:IsDescendantOf(m.root) then
                for _,tw in pairs(table.clone(slots)) do tw:Cancel() end
                motions[o]=nil
            end
        end
        m.root:Destroy()
    end
    local exiting
    closeMenu=function(immediate)
        if exiting and immediate then
            local old=exiting
            exiting=nil
            destroyMenu(old)
        end
        if not menu then return end
        local m=menu
        menu=nil
        shield.Visible=false
        move(m.arrow,{Rotation=0},immediate and 0 or .15)
        move(m.stroke,{Color=tone("border")},immediate and 0 or .14)
        if immediate then destroyMenu(m) return end
        exiting=m
        for _,b in ipairs(m.buttons) do b.Active=false end
        move(m.root,{Size=makeSize(m.w,8),GroupTransparency=1},.14,function()
            if exiting==m then exiting=nil destroyMenu(m) end
        end)
    end
    shield.Activated:Connect(function() closeMenu(false) end)
    local function field(parent,key,x,y,w,h)
        local box=pane(parent,"Field",x,y,w,h,"field",9,5)
        local outline=edge(box,"border")
        local hit=button(box,key,0,0,w,h)
        local high=pane(hit,"Hover",0,0,w,h,"hover",9,1,1)
        hover(hit,high,1,.90)
        hit.MouseEnter:Connect(function() move(outline,{Color=tone("focus")},.12) end)
        hit.MouseLeave:Connect(function()
            if not (menu and menu.key==key) and not (binding and key=="keyBind") then
                move(outline,{Color=tone("border")},.14)
            end
        end)
        return box,outline,hit
    end
    local repaint
    local function dropdown(p,key,x,y,w,h,options)
        local face,outline,trigger=field(p,key,x,y,w,h)
        local title=label(face,"Value",tostring(values[key]),13,0,w-43,h,14,"ink",strong)
        local arrow=icon(face,"chevron",w-18,h/2,"soft")
        arrow.AnchorPoint=mid
        arrow.Position=makeSize(w-18,h/2)
        trigger.Activated:Connect(function()
            if not shown or compact or closing then return end
            stopBinding()
            if menu and menu.key==key then closeMenu(false) return end
            closeMenu(true)
            local factor=panel.AbsoluteSize.X/W
            if factor<=0 then return end
            local point=face.AbsolutePosition-panel.AbsolutePosition
            local sx,sy=point.X/factor,point.Y/factor
            local ew,eh=face.AbsoluteSize.X/factor,face.AbsoluteSize.Y/factor
            local width=math.min(W-26,math.max(key=="theme" and 133 or 202,ew))
            local desired=#options*36+12
            local below=H-sy-eh-17
            local above=sy-17
            local flip=below<desired and above>below
            local height=math.min(desired,math.max(48,flip and above or below))
            local posX=math.clamp(sx+ew-width,13,W-width-13)
            local posY=math.clamp(if flip then sy-6 else sy+eh+6,if flip then height+6 else 6,if flip then H-6 else H-height-6)
            local fly=pane(panel,"Flyout",posX,posY,width,7,nil,12,55,1,"CanvasGroup")
            fly.AnchorPoint=v2(0,flip and 1 or 0)
            fly.GroupTransparency=1
            fly.Active=true
            local back=pane(fly,"Sheet",1,1,width-2,height-2,"popup",11)
            back.Size=UDim2.new(1,-2,1,-2)
            edge(back,"focus",1,.16)
            local list=pane(back,"Choices",4,4,width-10,height-10,nil,nil,2,nil,"ScrollingFrame")
            set(list,{CanvasSize=makeSize(0,#options*36+2),ScrollBarThickness=3,ScrollBarImageColor3=tone("accent"),
                ScrollingDirection=Enum.ScrollingDirection.Y,ClipsDescendants=true,Active=true,ElasticBehavior=Enum.ElasticBehavior.Never})
            local m={root=fly,key=key,w=width,arrow=arrow,stroke=outline,buttons={}}
            menu=m
            shield.Visible=true
            local selectedRow=0
            for i,opt in ipairs(options) do
                local current=values[key]==opt
                local by=(i-1)*36+1
                if current then selectedRow=by end
                local optBg=pane(list,"Choice",1,by,width-18,34,current and "softAccent" or "popup",8)
                if current then icon(optBg,"tick",width-37,17,"accent") end
                label(optBg,"ChoiceName",opt,10,0,width-62,34,14,current and "accent" or "ink",strong)
                local btn=rowHit(optBg,"Option_"..opt,0,0,width-18,34)
                table.insert(m.buttons,btn)
                btn.Activated:Connect(function()
                    if menu~=m or closing then return end
                    title.Text=opt
                    closeMenu(false)
                    if key=="boss" and heroTitle.Text~=opt then
                        heroTitle.Text=opt
                        heroTitle.Position=makeSize(29,42)
                        heroTitle.TextTransparency=.75
                        move(heroTitle,{Position=makeSize(21,42),TextTransparency=0},.21)
                        glimmer()
                    end
                    change(key,opt)
                    if key=="theme" then repaint() end
                end)
            end
            list.CanvasPosition=v2(0,math.clamp(selectedRow-36,0,math.max(0,desired-height)))
            move(fly,{Size=makeSize(width,height),GroupTransparency=0},.20)
            move(arrow,{Rotation=180},.18)
            move(outline,{Color=tone("accent2")},.13)
        end)
    end
    dropdown(controls,"boss",210,15,212,38,host.bosses)
    dropdown(settings,"weapon",209,78,211,36,host.weapons)
    dropdown(right,"theme",168,81,112,34,{"Escuro","Claro"})
    local function toggle(p,key,cy,width,large)
        local h=large and 28 or 24
        local w=large and 50 or 43
        local x=width-20-w
        local track=pane(p,"Switch_"..key,x,cy-h/2,w,h,"track",h/2,4)
        edge(track,"border",1,.5)
        local lit=pane(track,"Accent",0,0,w,h,hex("FFFFFF"),h/2,2)
        gradient(lit,"AF7AFF","713BFA",20)
        local knob=dot(track,h/2,h/2,h-6,hex("FFFFFF"),4)
        knob.AnchorPoint=mid
        local btn=rowHit(p,key,5,cy-(large and 31 or 22),width-10,large and 62 or 44)
        local function sync(t)
            local enabled=values[key]
            move(lit,{BackgroundTransparency=enabled and 0 or 1},t)
            move(knob,{Position=makeSize(enabled and w-h/2 or h/2,h/2),BackgroundColor3=enabled and hex("FFFFFF") or tone("off")},t, nil,Enum.EasingStyle.Cubic)
        end
        register(knob,sync)
        btn.Activated:Connect(function()
            if closing or not shown or compact then return end
            stopBinding()
            local newState=not values[key]
            change(key,newState)
            sync(.15)
            if key=="blur" then updateBlur() end
            if key=="animations" and not newState then
                repaint()
                updateBlur()
            end
        end)
    end
    toggle(controls,"autoKill",102,442,true)
    toggle(controls,"hop",171,442,true)
    toggle(settings,"buso",279,442,false)
    toggle(settings,"waitSpawn",327,442,false)
    toggle(right,"animations",152,300,false)
    toggle(right,"blur",328,300,false)

    local function endDrag()
        if drag and drag.finish then drag.finish() end
        drag=nil
    end
    local function pointer(input)
        return input.UserInputType==Enum.UserInputType.Touch or input.UserInputType==Enum.UserInputType.MouseButton1
    end
    local function slider(parent,key,title,x,y,w,lo,hi,step)
        local narrow=key=="opacity"
        local labelX=narrow and 51 or 21
        local labelY=narrow and y-36 or y-35
        if not narrow then label(parent,"Label",title,labelX,labelY,260,24,14,"ink",strong) end
        local valueText=label(parent,"Amount","",narrow and 220 or 311,labelY,narrow and 59 or 110,24,13,"accent",strong,rightAlign)
        local track=pane(parent,"Rail",x,y-3,w,6,"track",4,3)
        local fill=pane(track,"Level",0,0,1,6,hex("FFFFFF"),4,2)
        gradient(fill,"7141EE","BD90FF",0)
        local knob=dot(track,0,3,14,hex("BC9BFF"),5)
        knob.AnchorPoint=mid
        edge(knob,hex("EDE6FF"),1,.25)
        local hit=button(parent,key,x-9,y-13,w+18,26)
        local function draw(v)
            v=math.clamp(math.floor((v-lo)/step+.5)*step+lo,lo,hi)
            local pct=(v-lo)/(hi-lo)
            valueText.Text=tostring(v)..(narrow and "%" or (key=="speed" and " studs/s" or " studs"))
            fill.Size=makeSize(math.round(w*pct),6)
            knob.Position=makeSize(math.round(w*pct),3)
            if narrow then
                -- Keep a contrast floor for text over very bright scenery.
                bg.BackgroundTransparency=.20*pct
                right.BackgroundTransparency=.08*pct
                settings.BackgroundTransparency=.08*pct
                controls.BackgroundTransparency=.08*pct
            end
            return v
        end
        draw(tonumber(values[key]) or lo)
        local function trackInput(pos)
            local dx=math.clamp((pos.X-track.AbsolutePosition.X)/math.max(track.AbsoluteSize.X,1),0,1)
            change(key,draw(lo+dx*(hi-lo)))
        end
        hit.InputBegan:Connect(function(input)
            if not pointer(input) or compact or closing or menu or not shown then return end
            endDrag()
            stopBinding()
            local canScroll=body.ScrollingEnabled
            body.ScrollingEnabled=false
            drag={start=input,update=trackInput,finish=function()
                body.ScrollingEnabled=canScroll
                move(knob,{Size=makeSize(14,14)},.14)
            end}
            move(knob,{Size=makeSize(17,17)},.12)
            trackInput(input.Position)
        end)
    end
    slider(settings,"speed","Velocidade de voo",26,173,390,100,600,10)
    slider(settings,"height","Altura no boss",26,234,390,8,40,1)
    slider(right,"opacity","Transparência",56,226,217,0,100,1)

    local kbFace,kbEdge,kb=field(right,"keyBind",184,258,96,34)
    local keyText=label(kbFace,"Binding","G",2,0,92,34,13,"ink",strong,center)
    local function displayKey()
        local name=values.keyBind
        local digits={"Zero","One","Two","Three","Four","Five","Six","Seven","Eight","Nine"}
        local num=table.find(digits,name)
        if num then return tostring(num-1) end
        return (name:gsub("Control","Ctrl"):gsub("Left","L "):gsub("Right","R "))
    end
    renderKey=function()
        local s=displayKey()
        local w=math.clamp(14+#s*9,29,96)
        keyText.Text=if binding then "Tecla…" else s
        keyText.TextColor3=tone(binding and "accent" or "ink")
        keyHint.Text=s
        keyHint.Size=makeSize(w,26)
        hint.Size=keyHint.Size
        hintText.Position=makeSize((mobile and 19 or 28)+w+10,0)
        hintText.Text=(mobile or w>77) and "Ocultar" or "Ocultar painel"
        move(kbEdge,{Color=tone(binding and "focus" or "border")},.13)
    end
    stopBinding=function()
        if binding then binding=false renderKey() end
    end
    kb.Activated:Connect(function()
        if compact or closing or not shown then return end
        binding=not binding
        renderKey()
    end)
    local function selectTab(id,quick)
        if closing or compact or not shown then return end
        closeMenu(true)
        stopBinding()
        endDrag()
        selected=id
        local dt=quick and 0 or .22
        main.Visible,cfg.Visible=true,true
        local pos=id==1 and 4 or 152
        move(activeTab,{Position=makeSize(pos,4),Size=makeSize(id==1 and 148 or 142,36)},dt)
        for i,captionObj in ipairs(tabLabels) do
            move(captionObj,{TextColor3=tone(i==id and "ink" or "dim")},dt)
            local ico=tabIcons[i]
            for _,part in ipairs(ico:GetDescendants()) do
                local col=tone(i==id and "accent" or "dim")
                if part:IsA("UIStroke") then move(part,{Color=col},dt)
                elseif part:IsA("Frame") then move(part,{BackgroundColor3=col},dt) end
            end
        end
        if not quick then body.CanvasPosition=top end
        move(rail,{Position=makeSize(id==1 and 0 or -444,0)},dt,function()
            if selected==id then main.Visible=(id==1) cfg.Visible=(id==2) end
        end,Enum.EasingStyle.Cubic)
    end
    local minimize
    for i,b in ipairs(tabHits) do
        b.Activated:Connect(function()
            if compact then minimize() end
            selectTab(i,false)
            if i==1 then glimmer() end
        end)
    end
    -- State-dependent colors must win after a palette change.
    repaint=function()
        paintTheme()
        selectTab(selected,true)
        renderKey()
    end
    local function showNotice(title,text)
        if disposed or closing or not shown or compact or values.notifications==false then return end
        local ticket={}
        lastNotice=ticket
        local message=tostring(text or title or "")
        noticeText.Text=message
        notice.Visible=true
        noticeText.TextTransparency=.88
        notice.Position=makeSize(mobile and 17 or 246,15)
        if mobile then hint.Visible=false hintText.Visible=false ver.Visible=false end
        move(notice,{Position=makeSize(mobile and 17 or 246,8)},.19)
        move(noticeText,{TextTransparency=0},.16)
        task.delay(2.45,function()
            if disposed or closing or lastNotice~=ticket then return end
            move(noticeText,{TextTransparency=1},.16,function()
                if lastNotice~=ticket then return end
                notice.Visible=false
                hint.Visible=true hintText.Visible=true ver.Visible=true
                lastNotice=nil
            end)
        end)
    end
    local function clearNotice()
        lastNotice=nil
        notice.Visible=false
        hint.Visible=true hintText.Visible=true ver.Visible=true
    end
    updateBlur=function()
        if not blur then return end
        local active=shown and not closing and not compact and values.blur
        if active then blur.Enabled=true end
        move(blur,{Size=active and 8 or 0},.21,function()
            if not active then blur.Enabled=false end
        end)
    end
    local function inBounds(x,y)
        local sz=viewport.AbsoluteSize
        local w,h=W*scale,H*scale
        return makeSize(math.round(math.clamp(x,5,math.max(5,sz.X-w-5))),
            math.round(math.clamp(y,5,math.max(5,sz.Y-h-5))))
    end
    local function moveLayout(dt,x,y)
        H=compact and 76 or fullH
        move(shell,{Position=inBounds(x,y),Size=makeSize(W,H)},dt)
        move(surface,{Position=makeSize(W/2,H/2),Size=makeSize(W,H)},dt)
        move(panel,{Size=makeSize(W,H)},dt,function()
            if compact then body.Visible=false foot.Visible=false end
        end)
        if not compact then body.Visible=true foot.Visible=true end
        tabs.Visible=not (compact and mobile)
        plus.Visible=compact
    end
    local moved=false
    resize=function()
        local sz=viewport.AbsoluteSize
        if sz.X<=0 or sz.Y<=0 or disposed then return end
        endDrag()
        closeMenu(true)
        clearNotice()
        local oldCenter=v2(shell.Position.X.Offset+W*scale/2,shell.Position.Y.Offset+H*scale/2)
        local roomX,roomY=math.max(1,sz.X-24),math.max(1,sz.Y-24)
        mobile=roomX<640 and sz.X<sz.Y*1.36
        W=mobile and 416 or 820
        headerH=mobile and 128 or 76
        local maxScale=mobile and 1.08 or math.clamp(math.min(sz.X/1430,sz.Y/850),1,1.18)
        scale=math.max(.05,math.min(maxScale,roomX/W,roomY/(mobile and 383 or 312)))
        fit.Scale=scale
        local columnWidth=W-40
        local leftS=mobile and (columnWidth/444) or 1
        local rightS=mobile and (columnWidth/300) or 1
        local rightY=mobile and math.ceil(30+356*leftS) or 12
        local contentH=mobile and math.ceil(rightY+356*rightS+16) or 382
        fullH=math.min(headerH+contentH+52,math.floor(roomY/scale))
        local bodyH=math.max(1,fullH-headerH-52)
        cap.Size=makeSize(W,headerH)
        grip.Size=makeSize(W-116,74)
        miniFace.Position=makeSize(W-104,20)
        quitFace.Position=makeSize(W-60,20)
        tabs.Position=makeSize((W-298)/2,mobile and 76 or 16)
        body.Position=makeSize(0,headerH)
        body.Size=makeSize(W,bodyH)
        body.CanvasSize=makeSize(0,contentH)
        body.ScrollingEnabled=bodyH<contentH
        body.CanvasPosition=top
        left.Position=makeSize(mobile and 20 or 28,12)
        right.Position=makeSize(mobile and 20 or 492,rightY)
        leftScale.Scale=leftS
        rightScale.Scale=rightS
        foot.Position=makeSize(0,fullH-52)
        foot.Size=makeSize(W,52)
        hint.Position=makeSize(mobile and 19 or 28,13)
        ver.Position=makeSize(W-150-(mobile and 19 or 28),0)
        notice.Size=makeSize(mobile and W-34 or 358,36)
        noticeText.Size=makeSize(notice.Size.X.Offset-20,36)
        renderKey()
        local centerPos=moved and oldCenter or sz*.5
        moveLayout(0,centerPos.X-W*scale/2,centerPos.Y-(compact and 76 or fullH)*scale/2)
    end
    grip.InputBegan:Connect(function(input)
        if not pointer(input) or closing or not shown then return end
        stopBinding()
        endDrag()
        closeMenu(true)
        local from,base=input.Position,shell.Position
        moveLayout(0,base.X.Offset,base.Y.Offset)
        base=shell.Position
        drag={start=input,update=function(pos)
            moved=true
            shell.Position=inBounds(base.X.Offset+pos.X-from.X,base.Y.Offset+pos.Y-from.Y)
        end}
    end)
    on(Input.InputChanged,function(event)
        if not drag then return end
        local touch=drag.start.UserInputType==Enum.UserInputType.Touch
        if (touch and event==drag.start) or (not touch and event.UserInputType==Enum.UserInputType.MouseMovement) then
            drag.update(event.Position)
        end
    end)
    on(Input.InputEnded,function(event)
        if drag and (event==drag.start or (drag.start.UserInputType==Enum.UserInputType.MouseButton1 and event.UserInputType==Enum.UserInputType.MouseButton1)) then endDrag() end
    end)
    if Input.WindowFocusReleased then on(Input.WindowFocusReleased,function() endDrag() stopBinding() end) end
    local function resetTransient()
        endDrag()
        stopBinding()
        closeMenu(true)
        clearNotice()
    end
    minimize=function()
        if closing or not shown then return end
        resetTransient()
        compact=not compact
        moveLayout(.23,shell.Position.X.Offset,shell.Position.Y.Offset)
        updateBlur()
        if not compact then glimmer() end
    end
    mini.Activated:Connect(minimize)
    conceal=function(hide,final)
        if closing or disposed then return end
        revision+=1
        local id=revision
        closing=final or false
        shown=not hide
        resetTransient()
        shell.Visible=true
        local duration=hide and .177 or .26
        local ease=hide and Enum.EasingDirection.In or Enum.EasingDirection.Out
        move(zoom,{Scale=hide and .946 or 1},duration,nil,Enum.EasingStyle.Quart,ease)
        for i,sh in ipairs(shadows) do
            move(sh.shape,{BackgroundTransparency=if hide then 1 else .87+i*.024},duration)
        end
        updateBlur()
        if shown then glimmer() end
        move(panel,{GroupTransparency=hide and 1 or 0},duration,function()
            if id~=revision then return end
            shell.Visible=not hide
            if final then host.close() end
        end,Enum.EasingStyle.Cubic,ease)
    end
    quit.Activated:Connect(function() conceal(true,true) end)
    on(Input.InputBegan,function(event,processed)
        if disposed or closing then return end
        if pointer(event) and menu then
            local p,s=panel.AbsolutePosition,panel.AbsoluteSize
            local x,y=event.Position.X,event.Position.Y
            if x<p.X or x>p.X+s.X or y<p.Y or y>p.Y+s.Y then closeMenu(false) end
        end
        if pointer(event) and binding then
            local p,s=kb.AbsolutePosition,kb.AbsoluteSize
            local x,y=event.Position.X,event.Position.Y
            if x<p.X or x>p.X+s.X or y<p.Y or y>p.Y+s.Y then stopBinding() end
        end
        if event.UserInputType~=Enum.UserInputType.Keyboard or Input:GetFocusedTextBox() then return end
        local name=event.KeyCode.Name
        if name=="Escape" and (binding or menu) then stopBinding() closeMenu(false) return end
        if processed then return end
        if binding then
            if not usableKey(name) then return end
            change("keyBind",name)
            stopBinding()
        elseif name==values.keyBind then conceal(shown,false) end
    end)
    on(viewport:GetPropertyChangedSignal("AbsoluteSize"),resize)
    on(body:GetPropertyChangedSignal("CanvasPosition"),function() if menu then closeMenu(true) end end)
    disconnect=function()
        if disposed then return end
        disposed=true
        for _,c in ipairs(links) do c:Disconnect() end
        table.clear(links)
        for _,slots in pairs(table.clone(motions)) do
            for _,t in pairs(table.clone(slots)) do t:Cancel() end
        end
        table.clear(motions)
        table.clear(paint)
        if blur then blur:Destroy() blur=nil end
        if artwork then artwork:Destroy() artwork=nil end
        if viewport.Parent then viewport:Destroy() end
    end
    on(host.screen.Destroying,disconnect)
    pcall(function()
        blur=make(game:GetService("Lighting"),"BlurEffect","ZzkHub_InterfaceBlur",{Size=0,Enabled=false})
    end)
    task.defer(function()
        if disposed then return end
        pcall(drawArt)
        if not disposed and not poster.Visible then drawSilhouette() end
    end)
    resize()
    selectTab(1,true)
    conceal(false,false)
    return {Destroy=disconnect,Status=showStatus,Notify=showNotice}
end

local connections = {}
local screen, view

function notify(title, msg)
    if view then view.Notify(title, msg) end
end

local function onSettingChanged(key, value)
    if key == "boss" then
        local opt = value
        Settings.boss = opt
        saveSettings()
        notify("Boss", opt)
        return
    end
    if key == "weapon" then
        local opt = value
        Settings.weapon = opt
        saveSettings()
        return
    end
    Settings[key] = value
    saveSettings()
    local on = value
    if key == "autoKill" then
        if on then
            startFarm()
            notify("Boss Farm", "Auto Kill Boss ativado.")
        else
            stopFarm()
            notify("Boss Farm", "Auto Kill Boss desativado.")
        end
    elseif key == "hop" then
        notify("Boss Farm", on and "Hop ativado." or "Hop desativado.")
    end
end

local function buildUI()
    if screen then screen:Destroy() end

    screen = Instance.new("ScreenGui")
    screen.Name = "ZzkHub"
    screen.ResetOnSpawn = false
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    screen.IgnoreGuiInset = false
    pcall(function() screen.Parent = game:GetService("CoreGui") end)
    if not screen.Parent then screen.Parent = lp:WaitForChild("PlayerGui") end
    screen.DisplayOrder = 12
    view = mountPanel({
        screen = screen, values = Settings, bosses = BOSS_NAMES, weapons = WEAPONS,
        change = onSettingChanged,
        close = function()
            if env.BossFarm and env.BossFarm.Cleanup then env.BossFarm.Cleanup() end
        end,
    })
    table.insert(connections, { Disconnect = function()
        if view then view.Destroy() view = nil end
    end })
    task.spawn(function()
        while screen and screen.Parent and view do
            view.Status(statusText)
            task.wait(0.4)
        end
    end)
    if Settings.autoKill then task.defer(startFarm) end
    if Settings.autoTeam then task.spawn(joinTeam) end
end

local function cleanup()
    alive = false
    stopFarm()
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    table.clear(connections)
    if screen then screen:Destroy() screen = nil end
    env.BossFarm = nil
end

env.BossFarm = { Cleanup = cleanup }
buildUI()
notify("ZzkHub", "Boss Farm v1.1.0 carregado.")
print("[ZzkHub] Boss Farm v1.1.0 Sea3 | G = toggle | waitSpawn on")