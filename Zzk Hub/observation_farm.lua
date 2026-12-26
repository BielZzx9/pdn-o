local env = getgenv()
if env.ObsFarm and env.ObsFarm.Cleanup then pcall(env.ObsFarm.Cleanup) end

for _, n in ipairs({ "readfile", "writefile", "isfolder", "makefolder" }) do
    assert(type(env[n]) == "function", "[ObsFarm] executor sem " .. n)
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local Collection = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")
-- Auto-execute pode rodar antes do LocalPlayer existir.
local lp = Players.LocalPlayer
if not lp then
    local ok, plr = pcall(function()
        return Players.PlayerAdded:Wait()
    end)
    lp = (ok and plr) or Players.LocalPlayer
end
if not lp then
    repeat task.wait(0.1) until Players.LocalPlayer
    lp = Players.LocalPlayer
end

-- Auto-execute pode rodar antes do Blox Fruits criar Remotes.
-- Nunca trava o script inteiro no boot (senão a GUI não sobe).
local CommF = nil
local function getCommF()
    if CommF and CommF.Parent then
        return CommF
    end
    local remotes = RS:FindFirstChild("Remotes") or RS:WaitForChild("Remotes", 5)
    if not remotes then
        return nil
    end
    CommF = remotes:FindFirstChild("CommF_") or remotes:WaitForChild("CommF_", 5)
    return CommF
end

local function invokeCommF(...)
    local remote = getCommF()
    if not remote then
        return nil
    end
    local args = table.pack(...)
    local ok, a, b, c, d = pcall(function()
        return remote:InvokeServer(table.unpack(args, 1, args.n))
    end)
    if ok then
        return a, b, c, d
    end
    return nil
end

-- Espera leve pro jogo carregar sem matar o script se demorar
task.spawn(function()
    local t0 = tick()
    while not game:IsLoaded() and tick() - t0 < 60 do
        task.wait(0.2)
    end
    local pg = lp:FindFirstChild("PlayerGui")
    t0 = tick()
    while pg and pg:FindFirstChild("LoadingScreen") and tick() - t0 < 30 do
        task.wait(0.3)
    end
    -- resolve CommF em background
    for _ = 1, 60 do
        if getCommF() then
            break
        end
        task.wait(1)
    end
end)

local connections, alive = {}, true
local function connect(signal, fn)
    local c = signal:Connect(fn)
    table.insert(connections, c)
    return c
end

-- ===================== configuração salva =====================
local FOLDER = "Observation Farm"
local FILE = FOLDER .. "/" .. (lp and lp.Name or "unknown") .. ".json"
local Settings = { weapon = "Melee", speed = 300, v2 = false, farm = false, hop = false, team = "", autoTeam = true, buso = true, maxServerSec = 120 }
do
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(FILE)) end)
    if ok and type(data) == "table" then
        for k in pairs(Settings) do
            if data[k] ~= nil then Settings[k] = data[k] end
        end
    end
end
local function saveSettings()
    pcall(function()
        if not isfolder(FOLDER) then makefolder(FOLDER) end
        writefile(FILE, HttpService:JSONEncode(Settings))
    end)
end

local statusLabel
local function setStatus(text)
    if statusLabel then statusLabel.Text = text end
end

-- Ken (Observation) progress via KenTalk Status + limite de tempo no server
local kenState = { value = 0, lastPoll = 0, v2Done = false }
local kenLabel -- UI topo
local serverSession = { jobId = tostring(game.JobId), entered = tick() }
local hopBlacklist = {} -- jobIds que deram 773 / falharam

local function refreshServerSession()
    local jid = tostring(game.JobId)
    if jid ~= serverSession.jobId then
        serverSession.jobId = jid
        serverSession.entered = tick()
        return true
    end
    return false
end

local function serverElapsed()
    refreshServerSession()
    return tick() - serverSession.entered
end

local function serverTimeLimitReached()
    -- hop de 2 min só no farm de Ken (<5k). em V2 não hopa por tempo
    if not Settings.hop or not Settings.farm then
        return false
    end
    if (kenState.value or 0) >= 5000 then
        return false
    end
    local limit = tonumber(Settings.maxServerSec) or 120
    return serverElapsed() >= limit
end

local function updateKenLabel()
    if not kenLabel then return end
    local ken = kenState.value or 0
    kenLabel.Text = string.format("%d/5000", ken)
    if kenState.v2Done then
        kenLabel.TextColor3 = Color3.fromRGB(120, 220, 150)
    elseif ken >= 5000 then
        kenLabel.TextColor3 = Color3.fromRGB(255, 210, 100)
    else
        kenLabel.TextColor3 = Color3.fromRGB(140, 140, 162)
    end
end

local function pollKenStatus(force)
    if not force and (tick() - kenState.lastPoll) < 2 then
        return kenState.value
    end
    kenState.lastPoll = tick()
    local raw = invokeCommF("KenTalk", "Status")
    if raw ~= nil then
        kenState.value = tonumber((string.gsub(tostring(raw), "%D", ""))) or kenState.value
    end
    updateKenLabel()
    return kenState.value
end

-- status do rodapé: ação + tempo; Ken fica no label do topo
local function statusWithKen(msg)
    local left = math.max(0, (tonumber(Settings.maxServerSec) or 120) - serverElapsed())
    if Settings.hop and Settings.farm and (kenState.value or 0) < 5000 then
        setStatus(string.format("%s  ·  server %.0fs", msg, left))
    else
        setStatus(tostring(msg))
    end
    updateKenLabel()
end

-- ao bater 5k: desliga farm+hop e liga só V2
local function switchToV2AtCap()
    local ken = kenState.value or 0
    if ken < 5000 or kenState.v2Done then
        return false
    end
    if Settings.farm or Settings.hop then
        Settings.farm = false
        Settings.hop = false
        saveSettings()
        obsLog("Ken 5k → desligou Farm/Hop, ligando V2", true)
    end
    if not Settings.v2 then
        Settings.v2 = true
        saveSettings()
        -- setFarm pode não existir ainda no parse; runners liga no fim
        if type(setFarm) == "function" then
            setFarm("v2", true)
        end
    end
    return true
end


-- ===================== auxiliares portadas do hub =====================
local function IsMobAlive(m)
    return m and m.Parent and m:FindFirstChild("HumanoidRootPart") and m:FindFirstChildWhichIsA("Humanoid")
        and m.Humanoid.Health > 0 or false
end

local function myRoot()
    local c = lp.Character
    return c and c:FindFirstChild("HumanoidRootPart")
end

local GuiService = game:GetService("GuiService")

local function chooseTeamGui()
    local pg = lp:FindFirstChild("PlayerGui")
    if not pg then return nil end
    for _, mainName in ipairs({ "Main (minimal)", "Main" }) do
        local main = pg:FindFirstChild(mainName)
        local choose = main and main:FindFirstChild("ChooseTeam")
        if choose then
            return choose
        end
    end
    return nil
end

local function chooseTeamVisible()
    local gui = chooseTeamGui()
    if not gui then return false end
    if gui.Visible then return true end
    local parent = gui.Parent
    return parent ~= nil and parent:IsA("GuiObject") and parent.Visible and gui.Visible ~= false
end

-- Tela de time ainda bloqueia spawn: sem personagem + ChooseTeam existe
local function needsTeamSelect()
    if myRoot() then
        return false
    end
    return chooseTeamGui() ~= nil
end

local function DetectMob(name)
    local best, bestDist = nil, math.huge
    local root = myRoot()
    if not root then return nil end
    for _, mob in ipairs(workspace.Enemies:GetChildren()) do
        if mob.Name == name and IsMobAlive(mob) then
            local d = (mob.HumanoidRootPart.Position - root.Position).Magnitude
            if d < bestDist then best, bestDist = mob, d end
        end
    end
    return best
end

local function CheckNameBoss(name)
    for _, o in ipairs(RS:GetChildren()) do
        if o.Name == name and IsMobAlive(o) then return o end
    end
    for _, o in ipairs(workspace.Enemies:GetChildren()) do
        if o.Name == name and IsMobAlive(o) then return o end
    end
end

local function DetectItemPlr(name)
    return (lp.Character and lp.Character:FindFirstChild(name)) or lp.Backpack:FindFirstChild(name)
end

local function NameWeapon(tip, wantTool)
    local function search(container)
        for _, t in ipairs(container:GetChildren()) do
            if t:IsA("Tool") and t.ToolTip == tip then return wantTool and t or t.Name end
        end
    end
    return search(lp.Backpack) or (lp.Character and search(lp.Character))
end

local function equiptool(name)
    local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
    if name and hum and not hum.Sit and lp.Backpack:FindFirstChild(name) then
        hum:EquipTool(lp.Backpack:FindFirstChild(name))
    end
end

local function equipSelected()
    equiptool(NameWeapon(Settings.weapon or "Melee"))
end

local function sizepart(mob)
    if not mob or not mob.Parent or not mob:FindFirstChild("HumanoidRootPart") then return end
    if lp:DistanceFromCharacter(mob.HumanoidRootPart.Position) <= 50 then
        for _, p in ipairs(mob:GetDescendants()) do
            if (p:IsA("Part") or p:IsA("MeshPart")) and p.CanCollide then p.CanCollide = false end
        end
    end
end

local TableMobSpawn = {}
local function stripLevel(s) return (s:gsub(" %p?Lv%.? %d+%p?", "")) end
local function DetectPartSpawnMob(name, skipIgnored)
    local clean = string.find(name, "Lv.") and stripLevel(name) or name
    local function matches(part)
        local n = string.find(part.Name, "Lv.") and stripLevel(part.Name) or part.Name
        return (n == name or n == clean) and (not skipIgnored or not part:FindFirstChild("Ignored"))
    end
    for _, part in ipairs(TableMobSpawn) do
        if part:IsA("Part") and matches(part) then return part end
    end
    for _, part in ipairs(workspace._WorldOrigin.EnemySpawns:GetChildren()) do
        if part:IsA("Part") and matches(part) then
            table.insert(TableMobSpawn, part)
            return part
        end
    end
    if type(getnilinstances) == "function" then
        for _, part in ipairs(getnilinstances()) do
            if part:IsA("Part") and matches(part) then
                table.insert(TableMobSpawn, part)
                return part
            end
        end
    end
end

local function DeleteIgnoredMobSpawn()
    for _, part in ipairs(TableMobSpawn) do
        local mark = part:FindFirstChild("Ignored")
        if mark then mark:Destroy() end
    end
end

local function pressKey(key)
    VIM:SendKeyEvent(true, key, false, game)
    VIM:SendKeyEvent(false, key, false, game)
end

-- ===================== movimento (reescrita enxuta do toTarget) =====================
local mover = { goal = nil, active = false, tagUntil = 0 }

local function tagTeleporting()
    mover.tagUntil = tick() + 1.5
    if not Collection:HasTag(lp, "Teleporting") then Collection:AddTag(lp, "Teleporting") end
end

local function addFloat(root)
    if root:FindFirstChild("FloatForce") then return end
    local bv = Instance.new("BodyVelocity")
    bv.Name, bv.Velocity, bv.MaxForce, bv.P = "FloatForce", Vector3.zero, Vector3.new(1e5, 1e5, 1e5), 1e4
    bv.Parent = root
end

local function stopMover()
    mover.goal, mover.active = nil, false
    local c = lp.Character
    if c then
        local root = c:FindFirstChild("HumanoidRootPart")
        if root and root:FindFirstChild("FloatForce") then root.FloatForce:Destroy() end
        for _, p in ipairs(c:GetDescendants()) do
            if p:IsA("BasePart") then p.CanCollide = true end
        end
        local hum = c:FindFirstChildOfClass("Humanoid")
        if hum then hum.PlatformStand = false end
    end
    if Collection:HasTag(lp, "Teleporting") then Collection:RemoveTag(lp, "Teleporting") end
end

-- toTarget(cframe, close): perto (<150, ou <8 em "close") teleporta direto; longe, anda em passos.
local function toTarget(cf, close)
    if typeof(cf) ~= "CFrame" then return end
    local c = lp.Character
    local root = c and c:FindFirstChild("HumanoidRootPart")
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if not root or not hum then return end
    mover.active = true
    if hum.Sit then
        mover.goal = nil
        VIM:SendKeyEvent(true, "Space", false, game)
        task.wait()
        VIM:SendKeyEvent(false, "Space", false, game)
        task.wait(0.1)
        if root:FindFirstChild("EffectsSY") then root.EffectsSY:Destroy() end
        hum.Jump = true
        task.wait(0.1)
        root.CFrame = root.CFrame * CFrame.new(0, 10, 0)
        return
    end
    addFloat(root)
    local dist = (cf.Position - root.Position).Magnitude
    if dist < (close and 8 or 150) then
        mover.goal = nil
        tagTeleporting()
        root.CFrame = cf
        return
    end
    if root.Position.Y < -60 and root.Position.Y > -100 then
        root.CFrame = root.CFrame * CFrame.new(0, 20, 0)
    end
    mover.goal = cf
end

connect(RunService.Heartbeat, function(dt)
    local goal = mover.goal
    if goal then
        local c = lp.Character
        local root = c and c:FindFirstChild("HumanoidRootPart")
        local hum = c and c:FindFirstChildOfClass("Humanoid")
        if root and hum and hum.Health > 0 and not root.Anchored then
            tagTeleporting()
            local delta = goal.Position - root.Position
            local dist = delta.Magnitude
            if dist < 150 then
                root.CFrame = goal
                mover.goal = nil
            else
                root.CFrame = CFrame.new(root.Position + delta.Unit * math.min((Settings.speed or 300) * dt, 18))
            end
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end
    end
    if Collection:HasTag(lp, "Teleporting") and tick() >= mover.tagUntil then
        Collection:RemoveTag(lp, "Teleporting")
    end
end)

connect(RunService.Stepped, function()
    if mover.active and lp.Character then
        for _, p in ipairs(lp.Character:GetDescendants()) do
            if p:IsA("BasePart") then p.CanCollide = false end
        end
    end
end)

-- ===================== combate (portado: attackMelee / UseFruitM1) =====================
local Net, CombatUtil, MouseMod, RegisterAttack, RegisterHit
local function ensureCombat()
    if RegisterAttack and RegisterHit and CombatUtil then
        return true
    end
    local ok = pcall(function()
        if not RS:FindFirstChild("Modules") then
            RS:WaitForChild("Modules", 5)
        end
        Net = Net or require(RS.Modules.Net)
        CombatUtil = CombatUtil or require(RS.Modules.CombatUtil)
        pcall(function() MouseMod = MouseMod or require(RS.Mouse) end)
        RegisterAttack = RegisterAttack or (RS.Modules.Net:FindFirstChild("RE/RegisterAttack") or RS.Modules.Net:WaitForChild("RE/RegisterAttack", 5))
        RegisterHit = RegisterHit or Net:RemoteEvent("RegisterHit", true)
    end)
    return ok and RegisterAttack ~= nil and CombatUtil ~= nil
end
-- tenta cedo, sem travar
task.spawn(ensureCombat)

local HIT_LIMBS = {
    RightUpperArm = true, RightLowerArm = true, RightHand = true, RightUpperLeg = true, RightLowerLeg = true,
    RightFoot = true, LeftUpperArm = true, LeftLowerArm = true, LeftHand = true, LeftUpperLeg = true,
    LeftLowerLeg = true, LeftFoot = true, UpperTorso = true, LowerTorso = true, Head = true,
}

local function partsNear(model, pos, range)
    local out = {}
    for _, p in ipairs(model:GetChildren()) do
        if p:IsA("BasePart") and (p.Position - pos).Magnitude <= range then table.insert(out, p) end
    end
    return out
end

local function getBladeHits(char, range)
    local hits = {}
    local origin = char.HumanoidRootPart
    for _, enemy in ipairs(workspace.Enemies:GetChildren()) do
        if enemy:IsDescendantOf(workspace) and enemy ~= char and enemy:FindFirstChild("HumanoidRootPart") then
            local hrp = enemy.HumanoidRootPart
            local reach = Players:GetPlayerFromCharacter(enemy) and range / 1.5 or range
            local probes = { hrp.Position }
            if hrp.Size.Y > 5 then table.insert(probes, (hrp.CFrame * CFrame.new(0, -hrp.Size.Y * 1.5 + 3, 0)).Position) end
            for _, probe in ipairs(probes) do
                if (probe - origin.Position).Magnitude < 10 + reach + hrp.Size.X / 2 then
                    for _, part in ipairs(partsNear(enemy, origin.Position, reach + hrp.Size.X / 2)) do
                        table.insert(hits, part)
                    end
                    break
                end
            end
        end
    end
    return hits
end

local function AttackAOE(range)
    if not ensureCombat() then return nil end
    local char = lp.Character
    local found, seen = {}, {}
    for _, part in ipairs(getBladeHits(char, range or 80)) do
        local rig = CombatUtil:GetRigOfHitPart(part)
        if rig and not seen[rig] and HIT_LIMBS[part.Name] and CombatUtil:IsVulnerable(rig) and rig ~= char then
            table.insert(found, { rig, part })
            seen[rig] = true
        end
    end
    return #found > 0 and found or nil
end

local combo = 1
local function attackMelee(range)
    if not ensureCombat() then return end
    local char = lp.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if not tool then return end
    local targets = AttackAOE(range)
    if not targets then return end
    local hum = char.Humanoid
    local cache = CombatUtil:GetMovesetAnimCache(hum)
    if not cache then return end
    local weaponName = CombatUtil:GetWeaponName(tool)
    local data = CombatUtil:GetWeaponData(weaponName)
    if CombatUtil:CanAttack(hum.RootPart.Parent, data.WeaponType) then
        combo += 1
        if combo > #data.Moveset.Basic then combo = 1 end
        local track = cache[CombatUtil:GetPureWeaponName(weaponName) .. "-basic" .. combo]
        local speed = track:GetAttribute("SpeedMult") or 1
        RegisterAttack:FireServer(track.Length / speed)
        RegisterHit:FireServer(table.remove(targets, 1)[2], targets)
        track:Play(0.1, 1, speed)
    end
end

local fruitCombo = 1
local function UseFruitM1(target)
    local char = lp.Character
    local root = char and (char.PrimaryPart or char:FindFirstChild("HumanoidRootPart"))
    if not root or not target or not target.PrimaryPart then return false end
    local aim = target.PrimaryPart.Position
    local toward = (aim - root.Position).Unit
    local fruit = NameWeapon("Blox Fruit")
    local tool = fruit and char:FindFirstChild(fruit)
    if not tool then return false end
    local left, rf, re = tool:FindFirstChild("LeftClickRemote"), tool:FindFirstChild("RemoteFunction"), tool:FindFirstChild("RemoteEvent")
    if not left and rf then
        if re then re:FireServer(aim) end
        rf:InvokeServer("TAP")
        return true
    end
    if left and fruit == "Mammoth-Mammoth" then
        left:FireServer(aim)
        return true
    end
    if left then
        fruitCombo += 1
        if fruitCombo > 5 then fruitCombo = 1 end
        left:FireServer(toward, fruitCombo)
        return true
    end
    return false
end

local function ClickM1(mob, big)
    local root = myRoot()
    if not (root and mob and mob:FindFirstChild("HumanoidRootPart") and mob.Humanoid.Health > 0
        and (root.Position - mob.HumanoidRootPart.Position).Magnitude < 70) then return end
    if Settings.weapon == "Blox Fruit" and UseFruitM1(mob) then return end
    if lp.Character.Stun.Value ~= 0 then return end
    attackMelee(big and 80 or 30)
end

-- ===================== trocar de servidor =====================
-- Jobid por conta (3 contas no mesmo executor não se bloqueiam)
local JOBFILE = FOLDER .. "/Jobid_" .. (lp and lp.Name or "unknown") .. ".json"
local LOGFILE = FOLDER .. "/ObsLog_" .. (lp and lp.Name or "unknown") .. ".txt"
local logBuf = {}

local function obsLog(msg, alsoStatus)
    local line = string.format("[%s] %s", os.date("%H:%M:%S"), tostring(msg))
    table.insert(logBuf, line)
    while #logBuf > 250 do
        table.remove(logBuf, 1)
    end
    pcall(function()
        if not isfolder(FOLDER) then makefolder(FOLDER) end
        writefile(LOGFILE, table.concat(logBuf, "\n") .. "\n")
    end)
    pcall(function()
        warn("[ObsFarm] " .. tostring(msg))
    end)
    if alsoStatus then
        statusWithKen(tostring(msg))
    end
end

math.randomseed(math.floor(os.clock() * 1000) + os.time() + (#(lp and lp.Name or "") * 97))

local function loadVisited()
    local ok, data = pcall(function()
        return HttpService:JSONDecode(readfile(JOBFILE))
    end)
    if ok and type(data) == "table" then
        return data
    end
    return {}
end

local function saveVisited(visited)
    pcall(function()
        if not isfolder(FOLDER) then makefolder(FOLDER) end
        writefile(JOBFILE, HttpService:JSONEncode(visited))
    end)
end

local function visitedCount(visited)
    local n = 0
    for _ in pairs(visited) do
        n += 1
    end
    return n
end

local function httpGetBody(url)
    local body
    local attempts = {}
    local function try(name, fn)
        local ok, res = pcall(fn)
        if ok and type(res) == "string" and #res > 10 then
            body = res
            return true
        end
        if ok and type(res) == "table" then
            local b = res.Body or res.body or res.Data
            if type(b) == "string" and #b > 10 then
                body = b
                return true
            end
        end
        table.insert(attempts, name .. "=" .. tostring(ok and "empty" or res):sub(1, 40))
        return false
    end
    try("HttpGet", function()
        return game:HttpGet(url)
    end)
    if body then return body, nil end
    try("HttpGetAsync", function()
        return game:HttpGetAsync(url)
    end)
    if body then return body, nil end
    local req = (syn and syn.request)
        or (http and http.request)
        or (fluxus and fluxus.request)
        or request
        or http_request
    if type(req) == "function" then
        try("request", function()
            return req({ Url = url, Method = "GET" })
        end)
    end
    if body then return body, nil end
    return nil, table.concat(attempts, "; ")
end

local function pushCandidate(list, seen, id, visited)
    id = tostring(id or "")
    if id == "" or id == tostring(game.JobId) or visited[id] or seen[id] then
        return
    end
    seen[id] = true
    table.insert(list, id)
end

-- como o Banana: ignora servidor cheio (Count <= MaxPlayers-2). Sem Count no registro, não filtra.
local function serverHasRoom(info)
    if type(info) ~= "table" or type(info.Count) ~= "number" then return true end
    return info.Count <= (Players.MaxPlayers or 12) - 2
end

local function shapeOf(v)
    if type(v) ~= "table" then return typeof(v) .. ":" .. tostring(v):sub(1, 40) end
    local out, n = {}, 0
    for k, x in pairs(v) do
        n += 1
        if n > 8 then break end
        out[#out + 1] = tostring(k) .. "=" .. typeof(x) .. (type(x) ~= "table" and (":" .. tostring(x):sub(1, 24)) or "")
    end
    return "{" .. table.concat(out, ", ") .. "}"
end

-- __ServerBrowser:InvokeServer(page) → mapa/array de jobIds
local function collectFromBrowser(visited, limit)
    limit = limit or 50
    local browser = RS:FindFirstChild("__ServerBrowser")
        or (RS:FindFirstChild("Remotes") and RS.Remotes:FindFirstChild("__ServerBrowser"))
    if not browser then
        obsLog("browser: __ServerBrowser nil")
        return {}
    end
    local candidates, seen = {}, {}
    local shapeLogged, fullSkipped = false, 0

    local function ingestList(list)
        if type(list) ~= "table" then
            return 0
        end
        local pageCount = 0
        for jobId, info in pairs(list) do
            pageCount += 1
            if not shapeLogged then
                shapeLogged = true
                obsLog("browser shape: " .. typeof(jobId) .. " -> " .. shapeOf(info))
            end
            if not serverHasRoom(info) then
                fullSkipped += 1
            elseif type(jobId) == "number" and type(info) == "table" and info.id then
                pushCandidate(candidates, seen, info.id, visited)
            elseif type(info) == "table" and (info.id or info.jobId or info.JobId) then
                pushCandidate(candidates, seen, info.id or info.jobId or info.JobId, visited)
            else
                pushCandidate(candidates, seen, jobId, visited)
            end
            if #candidates >= limit then
                return pageCount
            end
        end
        if pageCount == 0 and #list > 0 then
            for i = 1, #list do
                local e = list[i]
                if type(e) == "string" or type(e) == "number" then
                    pushCandidate(candidates, seen, e, visited)
                elseif type(e) == "table" and serverHasRoom(e) then
                    pushCandidate(candidates, seen, e.id or e.jobId or e.JobId, visited)
                end
                if #candidates >= limit then
                    return pageCount
                end
            end
            pageCount = #list
        end
        return pageCount
    end

    -- post-update: single InvokeServer("list") returns full map jobId -> {Region,Count,Bounty}
    do
        local ok, list = pcall(function()
            return browser:InvokeServer("list")
        end)
        if ok and type(list) == "table" then
            local n = 0
            for _ in pairs(list) do n += 1 end
            obsLog("browser list: entries=" .. n)
            ingestList(list)
            if #candidates > 0 then
                obsLog(string.format("browser list: %d candidates (full skip %d)", #candidates, fullSkipped))
                return candidates
            end
        else
            obsLog("browser list fail: " .. tostring(list):sub(1, 80))
        end
    end

    -- legacy page-based fallback
    for page = 1, 40 do
        local ok, list = pcall(function()
            return browser:InvokeServer(page)
        end)
        if not ok then
            obsLog("browser page " .. page .. " err: " .. tostring(list):sub(1, 200))
            break
        end
        if type(list) ~= "table" then
            obsLog("browser page " .. page .. " not table: " .. type(list))
            break
        end
        local pageCount = ingestList(list)
        if #candidates >= limit then
            obsLog(string.format("browser: %d candidates (page %d)", #candidates, page))
            return candidates
        end
        if pageCount == 0 then
            break
        end
        task.wait(0.05)
    end
    obsLog(string.format("browser: %d candidates (full skip %d)", #candidates, fullSkipped))
    return candidates
end

local function collectFromPublicApi(visited, limit)
    limit = limit or 50
    local candidates, seen = {}, {}
    local placeId = game.PlaceId
    for _, sort in ipairs({ "Asc", "Desc" }) do
        local cursor = nil
        for page = 1, 6 do
            local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&limit=100"):format(placeId, sort)
            if cursor and cursor ~= "" and cursor ~= "null" then
                url = url .. "&cursor=" .. HttpService:UrlEncode(tostring(cursor))
            end
            local body, err = httpGetBody(url)
            if not body then
                obsLog("api " .. sort .. " fail: " .. tostring(err):sub(1, 60))
                break
            end
            local okJson, data = pcall(function()
                return HttpService:JSONDecode(body)
            end)
            if not okJson or type(data) ~= "table" or type(data.data) ~= "table" then
                obsLog("api " .. sort .. " json ruim: " .. tostring(body):sub(1, 40))
                break
            end
            for _, server in ipairs(data.data) do
                local id = server and server.id and tostring(server.id)
                if id then
                    local playing = tonumber(server.playing) or 0
                    local maxPlayers = tonumber(server.maxPlayers) or 12
                    if maxPlayers == 0 or playing < maxPlayers then
                        pushCandidate(candidates, seen, id, visited)
                        if #candidates >= limit then
                            obsLog("api: " .. #candidates .. " candidates")
                            return candidates
                        end
                    end
                end
            end
            cursor = data.nextPageCursor
            if not cursor or cursor == "" or cursor == "null" then
                break
            end
            task.wait(0.08)
        end
        if #candidates >= limit then
            break
        end
    end
    obsLog("api: " .. #candidates .. " candidates total")
    return candidates
end

local function pickServer(visited)
    -- aplica blacklist atual
    for id, untilT in pairs(hopBlacklist) do
        if type(untilT) == "number" and untilT > tick() then
            visited[id] = true
        elseif type(untilT) == "number" then
            hopBlacklist[id] = nil
        end
    end
    local candidates = collectFromBrowser(visited, 50)
    if #candidates == 0 then
        obsLog("pick: browser vazio → API pública")
        candidates = collectFromPublicApi(visited, 50)
    end
    -- se ainda vazio por causa de visited cheio, tenta ignorando visited
    if #candidates == 0 then
        obsLog("pick: vazio com visited=" .. visitedCount(visited) .. " → retry sem filtro")
        candidates = collectFromBrowser({}, 50)
        if #candidates == 0 then
            candidates = collectFromPublicApi({}, 50)
        end
    end
    if #candidates == 0 then
        obsLog("pick: nenhum servidor (browser+api)")
        return nil, "empty"
    end
    local pick = candidates[math.random(1, #candidates)]
    obsLog("pick: " .. tostring(pick):sub(1, 12) .. "... de " .. #candidates)
    return pick, "ok"
end

local hopConns = {}
local lastHop = { target = nil, at = 0, failedAt = 0 }
local function noteHopFailure(kind, msg)
    obsLog("Hop erro [" .. kind .. "]: " .. tostring(msg):sub(1, 300), true)
    if lastHop.target and tick() - lastHop.at < 30 then
        hopBlacklist[lastHop.target] = tick() + 600
        lastHop.failedAt = tick()
    end
end
pcall(function()
    table.insert(hopConns, GuiService.ErrorMessageChanged:Connect(function()
        local msg = GuiService:GetErrorMessage()
        if msg and msg ~= "" then
            noteHopFailure("GuiService/" .. tostring(GuiService:GetErrorType()), msg)
        end
    end))
end)
pcall(function()
    table.insert(hopConns, game:GetService("TeleportService").TeleportInitFailed:Connect(function(_, result, msg)
        noteHopFailure("TeleportInitFailed/" .. tostring(result), msg)
    end))
end)

local hopping = false
local function HopServer(delaySec)
    if hopping then
        obsLog("HopServer: já em hop, ignora chamada")
        return
    end
    -- com Ken 5k não hopa (missão V2)
    if (pollKenStatus(false) or 0) >= 5000 then
        obsLog("HopServer: Ken>=5k, hop cancelado")
        return
    end
    if not Settings.hop or not Settings.farm then
        return
    end
    hopping = true
    local retry = delaySec or 2
    local tries = 0
    local startJob = tostring(game.JobId)
    obsLog("HopServer start job=" .. startJob:sub(1, 10), true)
    while alive and Settings.hop and Settings.farm and (kenState.value or 0) < 5000 do
        tries += 1
        if tostring(game.JobId) ~= startJob then
            obsLog("Hop: JobId mudou — sucesso", true)
            break
        end
        statusWithKen("Hop: procurando (" .. tries .. ")")
        local visited = loadVisited()
        -- mescla blacklist de falhas (773 etc)
        for id, untilT in pairs(hopBlacklist) do
            if type(untilT) == "number" and untilT > tick() then
                visited[id] = true
            end
        end
        if visitedCount(visited) > 120 then
            obsLog("Hop: visited grande, limpa (mantém blacklist)")
            visited = {}
            for id, untilT in pairs(hopBlacklist) do
                if type(untilT) == "number" and untilT > tick() then
                    visited[id] = true
                end
            end
            saveVisited(visited)
        end
        local target = select(1, pickServer(visited))
        if not target then
            obsLog("Hop: sem candidatos try=" .. tries, true)
            statusWithKen("Hop: sem candidatos — rejoin")
            -- a cada 3 falhas sem lista: rejoin no mesmo job (refresh)
            -- a cada 6: tenta Teleport do place (server aleatório da mesma place)
            local ts = game:GetService("TeleportService")
            if tries % 6 == 0 then
                obsLog("Hop: fallback Teleport(placeId) try=" .. tries)
                pcall(function()
                    ts:Teleport(game.PlaceId, lp)
                end)
            else
                obsLog("Hop: rejoin mesmo JobId=" .. startJob:sub(1, 10))
                pcall(function()
                    ts:TeleportToPlaceInstance(game.PlaceId, startJob, lp)
                end)
            end
            for _ = 1, 10 do
                if tostring(game.JobId) ~= startJob then break end
                task.wait(0.5)
            end
            if tostring(game.JobId) ~= startJob then
                obsLog("Hop: saiu após rejoin/teleport", true)
                break
            end
            -- limpa visited pra próxima rodada de busca
            if tries % 3 == 0 then
                saveVisited({})
                obsLog("Hop: visited limpo após sem candidatos")
            end
            task.wait(retry + 1)
            continue
        end
        if hopBlacklist[target] and hopBlacklist[target] > tick() then
            obsLog("Hop: target na blacklist, skip")
            visited[target] = true
            saveVisited(visited)
            continue
        end
        visited[target] = true
        saveVisited(visited)
        lastHop.target, lastHop.at = target, tick()
        statusWithKen("Hop: teleportando...")
        obsLog("Hop: teleport target=" .. tostring(target):sub(1, 18))
        local browser = RS:FindFirstChild("__ServerBrowser")
            or (RS:FindFirstChild("Remotes") and RS.Remotes:FindFirstChild("__ServerBrowser"))
        local ok, err = pcall(function()
            if browser then
                pcall(function() browser:InvokeServer("teleport", target) end)
                pcall(function() browser:InvokeServer("join", target) end)
                task.wait(1)
            end
            if tostring(game.JobId) == startJob then
                game:GetService("TeleportService"):TeleportToPlaceInstance(game.PlaceId, target, lp)
            end
        end)
        if not ok then
            obsLog("Hop fail: " .. tostring(err):sub(1, 300) .. " — blacklist 10min", true)
            hopBlacklist[target] = tick() + 600
            task.wait(retry)
        else
            -- espera só ~3s; se não saiu, ignora esse server e tenta outro
            local left = false
            for _ = 1, 6 do
                if not alive or not Settings.hop or not Settings.farm then break end
                if tostring(game.JobId) ~= startJob then
                    left = true
                    break
                end
                if lastHop.failedAt >= lastHop.at then break end
                task.wait(0.5)
            end
            if left or tostring(game.JobId) ~= startJob then
                obsLog("Hop ok novo job=" .. tostring(game.JobId):sub(1, 10), true)
                break
            end
            if lastHop.failedAt >= lastHop.at then
                obsLog("Hop: servidor recusou o teleport, próximo", true)
                task.wait(0.4)
                continue
            end
            obsLog("Hop: 3s sem sair — blacklist server e próximo", true)
            hopBlacklist[target] = tick() + 600
            task.wait(0.4)
        end
    end
    hopping = false
    refreshServerSession()
    obsLog("HopServer end")
end

-- ===================== Seas / Ken spots (Night Hub style) =====================
local SEA_PLACE = {
    [2753915549] = "Sea1",
    [4442272183] = "Sea2",
    [7449423635] = "Sea3",
    [79091703265657] = "Sea2", -- alt place id
}
local SEA_TRAVEL = {
    Sea1 = "TravelMain",
    Sea2 = "TravelDressrosa",
    Sea3 = "TravelZou",
}
-- NPC de dodge/EXP por mar (mesmo do Night Hub)
local KEN_SPOTS = {
    Sea1 = { Mob = "Galley Captain", Position = Vector3.new(5533, 88, 4852) },
    Sea2 = { Mob = "Snow Lurker", Position = Vector3.new(5587, 58, -6608) },
    Sea3 = { Mob = "Marine Commodore", Position = Vector3.new(2452, 27, -6490) },
}
local V2_NPC = {
    HungryMan = Vector3.new(-10921, 620, -10270),
    Citizen = Vector3.new(-12442, 331, -7676),
    KenWait = Vector3.new(-12513.8, 336.167, -9872.91),
}
local KEN_FRUITS = { "Apple", "Banana", "Pineapple" }

local function getCurrentSea()
    local byId = SEA_PLACE[game.PlaceId]
    if byId then return byId end
    -- fallback by world name / common attrs
    local ok, name = pcall(function()
        return tostring(workspace:GetAttribute("Sea") or workspace:GetAttribute("World") or "")
    end)
    if ok then
        local n = string.lower(name)
        if n:find("3") or n:find("zou") then return "Sea3" end
        if n:find("2") or n:find("dress") then return "Sea2" end
        if n:find("1") or n:find("main") then return "Sea1" end
    end
    return "Sea3"
end

local function goSea(targetSea)
    if getCurrentSea() == targetSea then
        return true
    end
    local remote = SEA_TRAVEL[targetSea]
    if not remote then
        return false
    end
    setStatus("Trocando para " .. targetSea .. "...")
    obsLog("goSea " .. tostring(getCurrentSea()) .. " -> " .. targetSea)
    local before = game.PlaceId
    pcall(function()
        invokeCommF(remote)
    end)
    -- espera teleport / troca de place
    local t0 = tick()
    while tick() - t0 < 25 do
        if game.PlaceId ~= before or getCurrentSea() == targetSea then
            task.wait(2)
            return getCurrentSea() == targetSea or game.PlaceId ~= before
        end
        task.wait(0.5)
    end
    return getCurrentSea() == targetSea
end

local function hasItem(name)
    return DetectItemPlr(name) ~= nil
end

-- ===================== Farm Observation =====================

local function blurOn()
    local blur = Lighting:FindFirstChild("Blur")
    return blur and blur.Enabled
end

-- hopReady: haki usou e acabou; também hopa se estourar maxServerSec (default 2 min)
local obs = { used = false, hopReady = false, noHitSince = 0 }

local function forceHopIfNeeded(reason)
    if not Settings.hop or not Settings.farm then
        return false
    end
    if hopping then
        return true
    end
    obsLog(reason or "Hop forçado", true)
    obs.used, obs.hopReady = false, false
    HopServer()
    refreshServerSession()
    return true
end

local function FarmObservation()
    refreshServerSession()
    local ken = pollKenStatus(false)
    updateKenLabel()

    -- 5k: para farm/hop e deixa só V2 fazer a missão
    if ken >= 5000 then
        switchToV2AtCap()
        statusWithKen("Ken 5k — Farm off, V2 on")
        task.wait(1)
        return
    end

    -- limite de tempo no server (evita ficar preso quando NPC para de bater)
    if Settings.hop and serverTimeLimitReached() then
        forceHopIfNeeded("limite 2min no server — hop")
        return
    end

    local sea = getCurrentSea()
    local spot = KEN_SPOTS[sea] or KEN_SPOTS.Sea3
    local mobName = spot.Mob
    local mob = DetectMob(mobName)
    local spawnPart = not mob and DetectPartSpawnMob(mobName)
    local anchor = mob and mob.HumanoidRootPart or spawnPart
    if not anchor and spot.Position then
        -- ancora no ponto fixo do Night Hub enquanto spawn sobe
        statusWithKen(mobName .. " — indo ao spot " .. sea)
        toTarget(CFrame.new(spot.Position + Vector3.new(0, 40, 0)))
        task.wait(1)
        mob = DetectMob(mobName)
        spawnPart = not mob and DetectPartSpawnMob(mobName)
        anchor = mob and mob.HumanoidRootPart or spawnPart
    end
    if not anchor then
        statusWithKen(mobName .. " sumiu (" .. sea .. ")")
        task.wait(1)
        if Settings.hop and serverTimeLimitReached() then
            forceHopIfNeeded("sem NPC + limite server")
        end
        return
    end
    if not blurOn() then
        statusWithKen("ligando observação")
        pressKey("E")
        task.wait()
        toTarget(anchor.CFrame * (mob and CFrame.new(0, 0, 50) or CFrame.new(0, 60, 0)))
        task.wait(2.5)
        if not blurOn() then
            local root = myRoot()
            local away = root and (root.Position - anchor.Position).Magnitude >= 40
            if obs.used and away then
                obs.hopReady = true
            end
            if Settings.hop and (obs.hopReady or serverTimeLimitReached()) then
                forceHopIfNeeded(obs.hopReady and "haki acabou — hop" or "limite server — hop")
            elseif not obs.used then
                statusWithKen("obs não ligou, retry")
            end
        end
    else
        obs.used, obs.hopReady = true, false
        statusWithKen("treinando " .. mobName)
        if mob then
            local lastAlive = true
            local stuckT = tick()
            repeat
                task.wait(0.05)
                toTarget(anchor.CFrame * CFrame.new(0, 0, 3))
                -- se o mob morreu, pega outro / sai do loop
                if not IsMobAlive(mob) then
                    lastAlive = false
                    break
                end
                -- se hop on e estoura 2 min no meio do treino, hopa
                if Settings.hop and serverTimeLimitReached() then
                    forceHopIfNeeded("2min no server durante treino")
                    return
                end
                -- atualiza ken de vez em quando no status
                if tick() - kenState.lastPoll >= 3 then
                    statusWithKen("treinando " .. mobName)
                end
            until not Settings.farm or not blurOn()
            if not lastAlive and Settings.farm then
                statusWithKen("NPC morreu, procurando outro")
            end
        else
            toTarget(anchor.CFrame * CFrame.new(0, 60, 0))
            task.wait(0.5)
        end
    end
end

-- ===================== Auto UP Observation V2 =====================
local function questUI()
    local ok, main = pcall(function() return lp.PlayerGui.Main.Quest end)
    if not ok or not main then return "", false end
    local title = ""
    pcall(function()
        title = main.Container.QuestTitle.Title.Text or ""
    end)
    return title, main.Visible == true
end

local function sideOffset()
    return Settings.weapon == "Blox Fruit" and CFrame.new(-7, 20, 0) or CFrame.new(7, 20, 0)
end

local function fight(mob, stopWhen)
    repeat
        task.wait()
        sizepart(mob)
        equipSelected()
        ClickM1(mob)
        toTarget(mob.HumanoidRootPart.CFrame * sideOffset())
    until not IsMobAlive(mob) or not Settings.v2 or (stopWhen and stopWhen())
end

local function findFruitHandle(fruitName)
    local spawner = workspace:FindFirstChild(fruitName .. "Spawner")
    local tool = spawner and (spawner:FindFirstChild(fruitName) or spawner:FindFirstChildOfClass("Tool"))
    if not tool then
        tool = workspace:FindFirstChild(fruitName)
    end
    if tool then
        return tool:FindFirstChild("Handle") or (tool:IsA("BasePart") and tool) or nil
    end
    return nil
end

local function kenV2Missing()
    local miss = {}
    local level = 0
    pcall(function() level = tonumber(lp.Data.Level.Value) or 0 end)
    if level < 1800 then table.insert(miss, "level 1800") end
    local ken = pollKenStatus(true) or 0
    if ken < 5000 then table.insert(miss, "Instinct EXP 5000") end
    local progress = invokeCommF("CitizenQuestProgress")
    local foundTreasure = type(progress) == "table" and progress.KilledBandits and progress.KilledBoss and progress.FoundTreasure
    if not foundTreasure and not hasItem("Musketeer Hat") then
        table.insert(miss, "Citizen quest / Musketeer Hat")
    end
    local beli = 0
    pcall(function() beli = tonumber(lp.Data.Beli.Value) or 0 end)
    if beli < 5000000 then table.insert(miss, "5M Beli") end
    if #miss == 0 then return nil end
    return table.concat(miss, ", ")
end

local function ObservationV2()
    if kenState.v2Done or hasItem("Instinct V2") then
        kenState.v2Done = true
        updateKenLabel()
        setStatus("Observation V2: já feito")
        Settings.v2 = false
        saveSettings()
        task.wait(1)
        return
    end

    -- força Sea 3 (TravelZou) se não estiver no mar certo
    if getCurrentSea() ~= "Sea3" then
        setStatus("Observation V2: indo ao Sea 3...")
        if not goSea("Sea3") then
            setStatus("Observation V2: falha ao ir Sea 3, retry")
            task.wait(3)
            return
        end
        task.wait(1)
        return
    end

    local missing = kenV2Missing()
    if missing then
        -- ainda sem 5k: treina no Marine Commodore (Sea3) se farm off
        local ken = pollKenStatus(true) or 0
        if ken < 5000 then
            local spot = KEN_SPOTS.Sea3
            local mob = DetectMob(spot.Mob)
            if not mob then
                toTarget(CFrame.new(spot.Position + Vector3.new(0, 40, 0)))
                task.wait(1)
                mob = DetectMob(spot.Mob)
            end
            if mob and IsMobAlive(mob) then
                if not blurOn() then
                    setStatus("V2 prep: ligando obs (" .. ken .. "/5000)")
                    pressKey("E")
                    task.wait(0.2)
                    toTarget(mob.HumanoidRootPart.CFrame * CFrame.new(0, 0, 50))
                    task.wait(2)
                else
                    setStatus("V2 prep: treinando " .. spot.Mob .. " (" .. ken .. "/5000)")
                    toTarget(mob.HumanoidRootPart.CFrame * CFrame.new(0, 0, 3))
                    task.wait(0.1)
                end
            else
                setStatus("V2 prep: faltando " .. missing)
                task.wait(2)
            end
            return
        end
        setStatus("Observation V2: precisa " .. missing)
        task.wait(2)
        return
    end

    -- tem Fruit Bowl → entrega no Hungry Man
    if hasItem("Fruit Bowl") then
        setStatus("Observation V2: entregando Fruit Bowl")
        toTarget(CFrame.new(V2_NPC.HungryMan))
        task.wait(0.5)
        invokeCommF("KenTalk2", "Start")
        task.wait(0.4)
        local buy = invokeCommF("KenTalk2", "Buy")
        if buy == 0 or hasItem("Instinct V2") then
            kenState.v2Done = true
            updateKenLabel()
            setStatus("Observation V2: concluído!")
            Settings.v2 = false
            saveSettings()
            return
        end
        task.wait(1)
        return
    end

    -- falta alguma fruta → pega no mapa
    local needFruit = nil
    for _, fname in ipairs(KEN_FRUITS) do
        if not hasItem(fname) then
            needFruit = fname
            break
        end
    end
    if needFruit then
        setStatus("Observation V2: pegando " .. needFruit)
        local handle = findFruitHandle(needFruit)
        if handle then
            toTarget(CFrame.new(handle.Position))
            task.wait(0.3)
            if type(firetouchinterest) == "function" and myRoot() then
                pcall(firetouchinterest, myRoot(), handle, 0)
                pcall(firetouchinterest, myRoot(), handle, 1)
            end
            task.wait(0.8)
        else
            task.wait(3)
        end
        return
    end

    -- tem as 3 frutas → Citizen monta o bowl
    setStatus("Observation V2: montando Fruit Bowl (Citizen)")
    toTarget(CFrame.new(V2_NPC.Citizen))
    task.wait(0.4)
    invokeCommF("CitizenQuestProgress", "Citizen")
    task.wait(1)
end

-- ===================== controle dos farms =====================

local runId = { v2 = 0, farm = 0 }
local runners = { v2 = ObservationV2, farm = FarmObservation }

-- Só roda quando a tela de escolha de time sumiu e o personagem existe.
local function gameReady()
    return not needsTeamSelect() and not chooseTeamVisible() and myRoot() ~= nil
end

local function anyFarm() return Settings.v2 or Settings.farm end

-- observa JobId + Ken; em 5k troca sozinho pro V2
task.spawn(function()
    local lastJob = tostring(game.JobId)
    while alive do
        local jid = tostring(game.JobId)
        if jid ~= lastJob then
            lastJob = jid
            serverSession.jobId = jid
            serverSession.entered = tick()
            obs.used, obs.hopReady = false, false
            if Settings.farm then
                statusWithKen("novo server — timer reset")
            end
        end
        local ken = pollKenStatus(true)
        if ken >= 5000 and not kenState.v2Done then
            if Settings.farm or Settings.hop or not Settings.v2 then
                switchToV2AtCap()
                if Settings.v2 and type(setFarm) == "function" then
                    pcall(setFarm, "v2", true)
                end
            end
        end
        task.wait(2)
    end
end)

local function setFarm(key, on)
    Settings[key] = on
    saveSettings()
    runId[key] += 1
    if on then
        local id = runId[key]
        task.spawn(function()
            while alive and Settings[key] and runId[key] == id do
                if gameReady() then
                    local ok, err = pcall(runners[key])
                    if not ok then setStatus("Erro: " .. tostring(err):sub(1, 60)) task.wait(1) end
                else
                    setStatus("Aguardando entrar no jogo...")
                    task.wait(1)
                end
                task.wait(0.1)
            end
        end)
    end
    if not anyFarm() then
        stopMover()
        setStatus("Parado")
    end
end

-- ===================== time inicial e Buso (banana hub path + watchdog) =====================

local function FireButton(button)
    if not button then return end
    pcall(function()
        button.Selectable = true
        GuiService.SelectedObject = button
        VIM:SendKeyEvent(true, "Return", false, button)
        task.wait()
        VIM:SendKeyEvent(false, "Return", false, button)
    end)
    task.delay(0.2, function()
        pcall(function() GuiService.SelectedObject = nil end)
    end)
end

-- Path banana:
-- PlayerGui["Main (minimal)"].ChooseTeam.Container.Pirates.Frame.TextButton
-- PlayerGui["Main (minimal)"].ChooseTeam.Container.Marines.Frame.TextButton
local function findTeamButton(side)
    local pg = lp:FindFirstChild("PlayerGui")
    if not pg then return nil, "sem PlayerGui" end
    local notes = {}
    for _, mainName in ipairs({ "Main (minimal)", "Main" }) do
        local main = pg:FindFirstChild(mainName)
        if not main then
            table.insert(notes, mainName .. "=nil")
            continue
        end
        local choose = main:FindFirstChild("ChooseTeam")
        if not choose then
            table.insert(notes, mainName .. ".ChooseTeam=nil")
            continue
        end
        table.insert(notes, mainName .. ".ChooseTeam.Visible=" .. tostring(choose.Visible))
        local container = choose:FindFirstChild("Container")
        if not container then
            table.insert(notes, "Container=nil")
            continue
        end
        local holder = container:FindFirstChild(side)
        if not holder then
            local kids = {}
            for _, c in ipairs(container:GetChildren()) do
                table.insert(kids, c.Name)
            end
            table.insert(notes, "sem " .. side .. " kids=" .. table.concat(kids, ","))
            continue
        end
        local frame = holder:FindFirstChild("Frame")
        local btn = frame and frame:FindFirstChild("TextButton")
        if btn and btn:IsA("GuiButton") then
            return btn, mainName .. ".Container." .. side .. ".Frame.TextButton"
        end
        btn = holder:FindFirstChildWhichIsA("GuiButton", true)
        if btn then
            return btn, mainName .. ".Container." .. side .. ".*" .. btn.Name
        end
        table.insert(notes, side .. " sem GuiButton")
    end
    return nil, table.concat(notes, " | ")
end

local function pressTeamButton(button)
    if not button then return end
    -- banana: GuiService + Return
    pcall(FireButton, button)
    task.wait(0.25)
    -- getconnections (comum em executors)
    if type(getconnections) == "function" then
        for _, sig in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down" }) do
            local ok, conns = pcall(getconnections, button[sig])
            if ok and type(conns) == "table" then
                for _, c in ipairs(conns) do
                    pcall(function()
                        if c.Function then c.Function() end
                        if c.Fire then c:Fire() end
                    end)
                end
            end
        end
        task.wait(0.2)
    end
    if type(firesignal) == "function" then
        pcall(firesignal, button.MouseButton1Click)
        pcall(firesignal, button.Activated)
        task.wait(0.2)
    end
    pcall(function()
        local sg = button:FindFirstAncestorOfClass("ScreenGui")
        local inset = (sg and sg.IgnoreGuiInset) and Vector2.zero or GuiService:GetGuiInset()
        local x = button.AbsolutePosition.X + button.AbsoluteSize.X / 2 + inset.X
        local y = button.AbsolutePosition.Y + button.AbsoluteSize.Y / 2 + inset.Y
        VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
        task.wait()
        VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
    end)
end

local function trySetTeamRemote(side)
    pcall(function()
        invokeCommF("SetTeam", side)
    end)
end

local function teamSide()
    local t = Settings.team
    if t == "Pirate" or t == "Pirates" or t == "Piratas" then
        return "Pirates"
    end
    if t == "Marine" or t == "Marines" or t == "Marinheiros" then
        return "Marines"
    end
    return nil
end

local joining = false
local function joinTeamOnce()
    local side = teamSide()
    if not side then
        setStatus("Escolha o time nas configurações")
        return false
    end
    local button, info = findTeamButton(side)
    if button then
        setStatus("Entrando " .. side .. " via " .. tostring(info))
        pressTeamButton(button)
        trySetTeamRemote(side)
        return true
    end
    setStatus("Botão " .. side .. " sumiu: " .. tostring(info):sub(1, 70))
    trySetTeamRemote(side)
    return false
end

local function joinTeam()
    if joining then return end
    joining = true
    setStatus("Watch team: procurando ChooseTeam...")
    local tries = 0
    -- igual banana: fica batendo até a tela sumir / personagem nascer
    while alive and Settings.autoTeam and tries < 80 do
        if myRoot() and not chooseTeamVisible() then
            setStatus("Time ok / personagem spawnado")
            break
        end
        if needsTeamSelect() or chooseTeamVisible() then
            joinTeamOnce()
            tries += 1
            task.wait(0.7)
        else
            -- ainda loading (sem ChooseTeam e sem char)
            setStatus("Aguardando ChooseTeam / loading...")
            tries += 1
            task.wait(0.5)
        end
    end
    pcall(function() GuiService.SelectedObject = nil end)
    joining = false
end

-- watchdog: se depois do hop voltar a tela de time, entra de novo sozinho
task.spawn(function()
    while alive do
        if Settings.autoTeam and not joining and (needsTeamSelect() or chooseTeamVisible()) then
            joinTeam()
        end
        task.wait(1.5)
    end
end)

local function FFCMatch(model, pattern)
    for _, child in ipairs(model:GetChildren()) do
        if string.match(child.Name, pattern) then return child end
    end
end

task.spawn(function()
    while alive do
        if Settings.buso then
            pcall(function()
                local c = lp.Character
                if c and not FFCMatch(c, "_BusoLayer1") and not c:FindFirstChild("HasBuso") then
                    invokeCommF("Buso")
                    task.wait(2)
                end
            end)
        end
        task.wait(1)
    end
end)

-- anti-AFK (igual ao hub)
connect(lp.Idled, function()
    local vu = game:GetService("VirtualUser")
    vu:Button2Down(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
    task.wait(1)
    vu:Button2Up(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
end)

-- ===================== interface (Neko UI) =====================
local Tween = TweenService
local MASCOT_IMAGE = ""
local MASCOT_URL = "https://raw.githubusercontent.com/BielZzx9/pdn-o/main/Zzk%20Hub/dependencias/neko-chibi.png"
local MASCOT_PATH = "Observation Farm/neko-chibi.png"
pcall(function()
    if type(getcustomasset) ~= "function" then return end
    if isfolder and not isfolder("Observation Farm") then makefolder("Observation Farm") end
    local function loadLocal()
        if isfile and isfile(MASCOT_PATH) then
            MASCOT_IMAGE = getcustomasset(MASCOT_PATH)
            return MASCOT_IMAGE ~= nil and MASCOT_IMAGE ~= ""
        end
        return false
    end
    if loadLocal() then return end
    -- baixa do GitHub e cacheia no workspace do executor
    local body
    pcall(function()
        body = game:HttpGet(MASCOT_URL)
    end)
    if type(body) ~= "string" or #body < 100 then
        local req = (syn and syn.request) or (http and http.request) or request or http_request
        if type(req) == "function" then
            local res = req({ Url = MASCOT_URL, Method = "GET" })
            body = res and (res.Body or res.body)
        end
    end
    if type(body) == "string" and #body > 100 and writefile then
        writefile(MASCOT_PATH, body)
        loadLocal()
    end
end)

local C = {
    bg = Color3.fromRGB(17, 16, 23),
    card = Color3.fromRGB(27, 24, 35),
    edge = Color3.fromRGB(97, 75, 115),
    text = Color3.fromRGB(247, 236, 255),
    sub = Color3.fromRGB(171, 153, 185),
    purple = Color3.fromRGB(195, 140, 235),
    pink = Color3.fromRGB(245, 163, 194),
    off = Color3.fromRGB(66, 61, 76),
    band = Color3.fromRGB(44, 34, 54),
    footer = Color3.fromRGB(38, 31, 46),
}

local uiCons = {}
local function on(signal, fn)
    local c = signal:Connect(fn)
    table.insert(uiCons, c)
    table.insert(connections, c)
    return c
end

local function make(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    if parent then o.Parent = parent end
    return o
end
local function round(o, r) make("UICorner", { CornerRadius = UDim.new(0, r or 12) }, o) end
local function stroke(o, color, thick)
    return make("UIStroke", { Color = color or C.edge, Thickness = thick or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end
local function text(parent, str, x, y, w, h, size, color, bold)
    return make("TextLabel", {
        Text = str,
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(w, h),
        BackgroundTransparency = 1,
        TextColor3 = color or C.text,
        Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
        TextSize = size or 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = true,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, parent)
end
local function button(parent, str, x, y, w, h)
    local obj = make("TextButton", {
        Text = str or "",
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(w, h),
        BackgroundColor3 = C.card,
        BorderSizePixel = 0,
        TextColor3 = C.text,
        Font = Enum.Font.GothamMedium,
        TextSize = 13,
        AutoButtonColor = true,
    }, parent)
    round(obj, 9)
    return obj
end

-- parent com retry (executor / PlayerGui / CoreGui)
local screen
local function tryCreateScreen()
    local parents = {}
    local function add(p)
        if typeof(p) == "Instance" then table.insert(parents, p) end
    end
    pcall(function() if type(gethui) == "function" then add(gethui()) end end)
    pcall(function() add(game:GetService("CoreGui")) end)
    pcall(function()
        if lp then add(lp:FindFirstChild("PlayerGui") or lp:FindFirstChildOfClass("PlayerGui")) end
    end)
    pcall(function() if type(get_hidden_gui) == "function" then add(get_hidden_gui()) end end)

    for _, parent in ipairs(parents) do
        local okGui, gui = pcall(function()
            for _, name in ipairs({ "ObservationFarmUI", "ObservationNekoPreview", "ObservationNeko" }) do
                local old = parent:FindFirstChild(name)
                if old then old:Destroy() end
            end
            local g = Instance.new("ScreenGui")
            g.Name = "ObservationNeko"
            g.ResetOnSpawn = false
            g.ZIndexBehavior = Enum.ZIndexBehavior.Global
            g.DisplayOrder = 999999
            g.IgnoreGuiInset = true
            pcall(function() if syn and syn.protect_gui then syn.protect_gui(g) end end)
            pcall(function() if protect_gui then protect_gui(g) end end)
            g.Parent = parent
            return g
        end)
        if okGui and gui and gui.Parent then
            return gui
        end
        if okGui and gui then pcall(function() gui:Destroy() end) end
    end
    return nil
end

do
    local lastMsg = 0
    for attempt = 1, 90 do
        screen = tryCreateScreen()
        if screen then
            pcall(function()
                warn("[ObsFarm] Neko UI ok parent=" .. tostring(screen.Parent and screen.Parent.Name) .. " try=" .. attempt)
            end)
            break
        end
        if tick() - lastMsg > 5 then
            lastMsg = tick()
            warn("[ObsFarm] GUI ainda nao subiu (try " .. attempt .. ")")
        end
        task.wait(0.5)
    end
end

if not screen then
    warn("[ObsFarm] FALHA: nao consegui criar a Neko UI")
    return
end

local BASE = 560
local window = make("Frame", {
    Name = "NekoWindow",
    Size = UDim2.fromOffset(BASE, BASE),
    Position = UDim2.new(0.5, -BASE / 2, 0.5, -BASE / 2),
    BackgroundColor3 = C.bg,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, screen)
round(window, 18)
stroke(window, C.purple, 2)

local uiScale = make("UIScale", { Scale = 1 }, window)
local function refreshUiScale()
    local cam = workspace.CurrentCamera
    local vs = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local s = math.clamp(math.min((vs.X - 24) / BASE, (vs.Y - 24) / BASE), 0.45, 1.05)
    uiScale.Scale = s
    window.Position = UDim2.new(0.5, -BASE * s / 2, 0.5, -BASE * s / 2)
end
refreshUiScale()
pcall(function()
    local cam = workspace.CurrentCamera
    if cam then on(cam:GetPropertyChangedSignal("ViewportSize"), refreshUiScale) end
    on(workspace:GetPropertyChangedSignal("CurrentCamera"), function()
        task.wait()
        refreshUiScale()
        local cam2 = workspace.CurrentCamera
        if cam2 then on(cam2:GetPropertyChangedSignal("ViewportSize"), refreshUiScale) end
    end)
end)

-- header + mascote
local header = make("Frame", {
    Name = "Header", Size = UDim2.fromOffset(BASE, 112), BackgroundTransparency = 1, Active = true,
}, window)
local art = make("ImageLabel", {
    Name = "NekoMascot",
    Position = UDim2.fromOffset(10, 1),
    Size = UDim2.fromOffset(124, 110),
    Image = MASCOT_IMAGE,
    ScaleType = Enum.ScaleType.Fit,
    BackgroundTransparency = 1,
}, header)
if MASCOT_IMAGE == "" then
    text(art, "/\\_/\\", 6, 18, 112, 32, 26, C.pink, true).TextXAlignment = Enum.TextXAlignment.Center
    text(art, "( =^.^= )", 6, 50, 112, 30, 20, C.purple, true).TextXAlignment = Enum.TextXAlignment.Center
end
text(header, "Observation Farm", 140, 25, 320, 30, 23, C.purple, true)
text(header, "ZzkHub · Neko edition", 141, 57, 280, 20, 12, C.sub)
local minimizeBtn = button(header, "-", 472, 15, 32, 32); stroke(minimizeBtn)
local closeBtn = button(header, "X", 513, 15, 32, 32); stroke(closeBtn)
make("Frame", {
    Position = UDim2.fromOffset(5, 110), Size = UDim2.fromOffset(550, 2),
    BorderSizePixel = 0, BackgroundColor3 = C.purple,
}, header)

local body = make("Frame", {
    Position = UDim2.fromOffset(16, 126), Size = UDim2.fromOffset(528, 380), BackgroundTransparency = 1,
}, window)

local function card(name, x, y, w, h)
    local frame = make("Frame", {
        Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
        BackgroundColor3 = C.card, BorderSizePixel = 0,
    }, body)
    round(frame, 12); stroke(frame)
    local band = make("Frame", {
        Position = UDim2.fromOffset(1, 1), Size = UDim2.fromOffset(w - 2, 35),
        BackgroundColor3 = C.band, BorderSizePixel = 0,
    }, frame)
    round(band, 11)
    text(frame, name, 13, 4, w - 26, 27, 12, C.purple, true)
    return frame
end

local configCard = card("CONFIGURAÇÕES", 0, 0, 252, 257)
local observationCard = card("OBSERVAÇÃO", 0, 269, 252, 111)
local automaticCard = card("AUTOMÁTICO", 266, 0, 262, 128)
local farmCard = card("FARM OBSERVATION", 266, 140, 262, 194)

local activePopup
local function hidePopup()
    if activePopup then activePopup:Destroy(); activePopup = nil end
end

local function selector(parent, title, key, values, y, display, onPick)
    text(parent, title, 13, y, 226, 18, 12, C.text, true)
    local field = button(parent, "", 13, y + 22, 226, 32); stroke(field)
    local valueText = text(field, "", 10, 0, 188, 32, 12)
    text(field, "v", 204, 0, 14, 32, 12, C.sub)
    local function refresh()
        valueText.Text = display and display(Settings[key]) or tostring(Settings[key])
    end
    refresh()
    on(field.Activated, function()
        local wasOpen = activePopup and activePopup.Name == key
        hidePopup()
        if wasOpen then return end
        local popup = make("Frame", {
            Name = key,
            Position = UDim2.fromOffset(13, y + 56),
            Size = UDim2.fromOffset(226, 8 + #values * 30),
            BackgroundColor3 = C.bg,
            BorderSizePixel = 0,
            ZIndex = 20,
        }, parent)
        round(popup, 10); stroke(popup, C.purple, 1)
        activePopup = popup
        for i, option in ipairs(values) do
            local item = button(popup, display and display(option) or tostring(option), 6, 4 + (i - 1) * 30, 214, 28)
            item.ZIndex = 21
            on(item.Activated, function()
                Settings[key] = option
                saveSettings()
                refresh()
                hidePopup()
                if onPick then onPick(option) end
            end)
        end
    end)
    return refresh
end

local function toggle(parent, title, key, y, height, onChange)
    height = height or 36
    text(parent, title, 13, y, 160, height, 13, C.text, true)
    local control = button(parent, "", 178, y + math.floor((height - 26) / 2), 68, 26)
    stroke(control)
    local knob = make("Frame", {
        Size = UDim2.fromOffset(20, 20),
        Position = UDim2.fromOffset(3, 3),
        BackgroundColor3 = Color3.fromRGB(200, 190, 210),
        BorderSizePixel = 0,
    }, control)
    round(knob, 10)
    local function refresh()
        local value = Settings[key] and true or false
        control.BackgroundColor3 = value and C.purple or C.off
        Tween:Create(knob, TweenInfo.new(0.15), {
            Position = UDim2.fromOffset(value and 44 or 3, 3),
            BackgroundColor3 = value and C.text or Color3.fromRGB(200, 190, 210),
        }):Play()
    end
    on(control.Activated, function()
        local nextVal = not Settings[key]
        if onChange then
            onChange(nextVal)
        else
            Settings[key] = nextVal
            saveSettings()
        end
        refresh()
    end)
    refresh()
    return refresh
end

-- CONFIG
selector(configCard, "Arma", "weapon", { "Melee", "Sword", "Blox Fruit" }, 42, nil, function() end)
selector(configCard, "Velocidade", "speed", { 200, 250, 300, 350 }, 110, function(v)
    return tostring(v) .. " studs/s"
end, function() end)
selector(configCard, "Time", "team", { "Pirate", "Marine" }, 178, function(v)
    if v == "Pirate" then return "Piratas" end
    if v == "Marine" then return "Marines" end
    return tostring(v)
end, function()
    if Settings.autoTeam then task.spawn(joinTeam) end
end)

-- AUTOMÁTICO
toggle(automaticCard, "Entrar automaticamente", "autoTeam", 42, 36, function(on)
    Settings.autoTeam = on
    saveSettings()
    if on then task.spawn(joinTeam) end
end)
toggle(automaticCard, "Auto Buso Haki", "buso", 82, 36, function(on)
    Settings.buso = on
    saveSettings()
end)

-- FARM
toggle(farmCard, "Auto UP Observation V2", "v2", 42, 42, function(on)
    setFarm("v2", on)
end)
toggle(farmCard, "Farm Observation", "farm", 92, 40, function(on)
    setFarm("farm", on)
end)
toggle(farmCard, "Hop Server", "hop", 140, 40, function(on)
    Settings.hop = on
    saveSettings()
    if on and not Settings.farm then
        setStatus("Ligue o Farm Observation para usar o Hop Server")
    end
end)

-- OBSERVAÇÃO (contador Ken)
local progressBg = make("Frame", {
    Position = UDim2.fromOffset(13, 52), Size = UDim2.fromOffset(226, 11),
    BackgroundColor3 = C.off, BorderSizePixel = 0,
}, observationCard)
round(progressBg, 6); stroke(progressBg)
local progressFill = make("Frame", {
    Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = C.pink, BorderSizePixel = 0,
}, progressBg)
round(progressFill, 6)

kenLabel = text(observationCard, "0 / 5000", 14, 72, 160, 22, 14, C.text, true)
local function paintKenBar()
    local ken = kenState.value or 0
    local ratio = math.clamp(ken / 5000, 0, 1)
    progressFill.Size = UDim2.new(ratio, 0, 1, 0)
    if kenLabel then
        kenLabel.Text = string.format("%d / 5000", ken)
        if kenState.v2Done then
            kenLabel.TextColor3 = Color3.fromRGB(120, 220, 150)
        elseif ken >= 5000 then
            kenLabel.TextColor3 = Color3.fromRGB(255, 210, 100)
        else
            kenLabel.TextColor3 = C.text
        end
    end
end
-- redefine updateKenLabel pra pintar barra + label
do
    local oldUpdate = updateKenLabel
    updateKenLabel = function()
        paintKenBar()
    end
end
task.defer(function()
    pollKenStatus(true)
    updateKenLabel()
end)

-- footer / status
local footer = make("Frame", {
    Position = UDim2.fromOffset(1, 522), Size = UDim2.fromOffset(558, 37),
    BackgroundColor3 = C.footer, BorderSizePixel = 0,
}, window)
round(footer, 16)
statusLabel = text(footer, "Parado", 15, 0, 350, 37, 11, C.sub)
text(footer, "[ G ]  Ocultar", 438, 0, 112, 37, 11, C.purple, true)

local minimized = false
on(minimizeBtn.Activated, function()
    hidePopup()
    minimized = not minimized
    body.Visible = not minimized
    footer.Visible = not minimized
    window.Size = UDim2.fromOffset(BASE, minimized and 112 or BASE)
    minimizeBtn.Text = minimized and "+" or "-"
end)

local function cleanup()
    alive = false
    Settings.v2, Settings.farm = false, false
    stopMover()
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    for _, c in ipairs(hopConns) do pcall(function() c:Disconnect() end) end
    if screen then screen:Destroy() end
    env.ObsFarm = nil
end
on(closeBtn.Activated, cleanup)
env.ObsFarm = { Cleanup = cleanup }

-- arrastar
do
    local drag, origin, start, dragInput
    on(header.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            drag = true
            origin = window.Position
            start = input.Position
            dragInput = input
        end
    end)
    on(UIS.InputEnded, function(input)
        if input == dragInput then drag = false; dragInput = nil end
    end)
    on(UIS.InputChanged, function(input)
        if not drag then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input ~= dragInput then return end
        local camera = workspace.CurrentCamera
        if not camera then return end
        local size = camera.ViewportSize
        local d = input.Position - start
        local x = origin.X.Scale * size.X + origin.X.Offset + d.X
        local y = origin.Y.Scale * size.Y + origin.Y.Offset + d.Y
        local abs = window.AbsoluteSize
        window.Position = UDim2.fromOffset(
            math.clamp(x, 0, math.max(0, size.X - abs.X)),
            math.clamp(y, 0, math.max(0, size.Y - 80))
        )
    end)
end

-- G oculta (desliga Enabled pra não bloquear o jogo)
on(UIS.InputBegan, function(input, processed)
    if processed or UIS:GetFocusedTextBox() then return end
    if input.KeyCode == Enum.KeyCode.G then
        hidePopup()
        screen.Enabled = not screen.Enabled
    end
end)

-- boot
if Settings.autoTeam then task.spawn(joinTeam) end
if Settings.v2 then setFarm("v2", true) end
if Settings.farm then setFarm("farm", true) end
