local env = getgenv()
local OBS_DEBUG = false -- true = [ObsFarm] no console
-- OBSFARM_UI_VERSION = "neko-v2.2-motion"
-- OBSFARM_UI_VERSION = "neko-v2.1-fix-destroying"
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
local Settings = { weapon = "Melee", speed = 300, v2 = false, farm = false, hop = false, team = "Marine", autoTeam = true, buso = true, maxServerSec = 120, startMinimized = false, farmSeconds = 0, openBtnX = nil, openBtnY = nil }
do
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(FILE)) end)
    if ok and type(data) == "table" then
        for k in pairs(Settings) do
            if data[k] ~= nil then Settings[k] = data[k] end
        end
    end
    -- Blox Fruit removido das opções
    if Settings.weapon == "Blox Fruit" then
        Settings.weapon = "Melee"
    end
    -- time padrão: Marines (pode mudar nas configs)
    local t = tostring(Settings.team or "")
    if t == "" or t == "nil" then
        Settings.team = "Marine"
    elseif t == "Pirates" or t == "Piratas" then
        Settings.team = "Pirate"
    elseif t == "Marines" or t == "Marinheiros" then
        Settings.team = "Marine"
    elseif t ~= "Pirate" and t ~= "Marine" then
        Settings.team = "Marine"
    end
end
local farmClock, timeLabel
local formatClock, clockNow, flushClock, syncClock, shouldClockRun, v2QuestInProgress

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
    if type(hasInstinctV2) == "function" and hasInstinctV2() then
        kenState.v2Done = true
        return false
    end
    if Settings.farm or Settings.hop then
        Settings.farm = false
        Settings.hop = false
        saveSettings()
        obsLog("Ken 5k → desligou Farm/Hop, ligando V2", true)
    end
    -- só liga V2 automaticamente se o farm de observação estava ativo (cap 5k)
    if Settings.farm or Settings.hop then
        if not Settings.v2 then
            Settings.v2 = true
            saveSettings()
            if type(setFarm) == "function" then
                setFarm("v2", true)
            end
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

-- ===================== combate (metodo do BielZzk's AutoClick) =====================
-- [ObsPatch v1] Tres rotinas rodam em paralelo enquanto o farm estiver batendo
-- (ClickM1 renova a janela de atividade):
--   validatedAttack: seed + RegisterAttack + RegisterHit em todas as partes + remote de validacao
--   fastAttack:      uma parte por alvo a cada ATTACK_RATE
--   npcAttack:       um registro por NPC a cada frame
-- Alvos: so NPCs de workspace.Enemies a ate 60 studs (teto que o servidor aceita).
local CLICK_STEP = 0.1
local ATTACK_RATE = 0.1
local CLICK_RANGE = 60
local CLICK_WINDOW = 0.35

local clickState = {
    activeUntil = 0, started = false, busy = false, busySince = 0,
    lastErr = nil, lastWarn = 0, validation = nil, validationId = nil, lastScan = 0,
}
local clickNet, RegisterAttack, RegisterHit
local hookedFolders = {}

local function scanValidation()
    clickState.lastScan = tick()
    local function inspect(inst)
        local id = inst:GetAttribute("Id")
        if inst:IsA("RemoteEvent") and id then
            clickState.validation, clickState.validationId = inst, id
        end
    end
    for _, folderName in ipairs({ "Util", "Common", "Remotes", "Assets", "FX" }) do
        local folder = RS:FindFirstChild(folderName)
        if folder then
            for _, inst in ipairs(folder:GetChildren()) do inspect(inst) end
            if not hookedFolders[folder] then
                hookedFolders[folder] = true
                connect(folder.ChildAdded, inspect)
            end
        end
    end
end

local function resolveClick()
    if clickNet and clickNet.Parent and RegisterAttack and RegisterAttack.Parent
        and RegisterHit and RegisterHit.Parent then
        return true
    end
    local modules = RS:FindFirstChild("Modules")
    clickNet = modules and modules:FindFirstChild("Net")
    RegisterAttack = clickNet and clickNet:FindFirstChild("RE/RegisterAttack")
    RegisterHit = clickNet and clickNet:FindFirstChild("RE/RegisterHit")
    return clickNet ~= nil and RegisterAttack ~= nil and RegisterHit ~= nil
end

local function charAlive(character)
    local humanoid = character and character:FindFirstChild("Humanoid")
    return humanoid ~= nil and humanoid.Health > 0
end

local function attackContext()
    local character = lp.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local tool = character and character:FindFirstChildOfClass("Tool")
    if not alive or tick() >= clickState.activeUntil or not root or not tool or not charAlive(character) then
        return
    end
    local weaponType = tool:GetAttribute("WeaponType") or tool.ToolTip
    if weaponType == "Gun" or tool.ToolTip == "Gun" then return end
    return character, root, tool
end

local function collectTargets(character, root, allParts, npcsOnly)
    local targets = {}
    local enemies = workspace:FindFirstChild("Enemies")
    if not enemies then return targets end
    for _, enemy in ipairs(enemies:GetChildren()) do
        local enemyRoot = enemy:FindFirstChild("HumanoidRootPart")
        if enemy ~= character and enemyRoot and charAlive(enemy)
            and Players:GetPlayerFromCharacter(enemy) == nil
            and (not enemy:GetAttribute("EscapeKey") or env.DoingEscapeQuest)
            and (enemyRoot.Position - root.Position).Magnitude <= CLICK_RANGE then
            if allParts then
                for _, part in ipairs(enemy:GetChildren()) do
                    if part:IsA("BasePart") then targets[#targets + 1] = { enemy, part } end
                end
            else
                local part = npcsOnly and enemyRoot or enemy:FindFirstChild("Head") or enemy.PrimaryPart
                if part then targets[#targets + 1] = { enemy, part } end
            end
        end
    end
    return targets
end

local function validatedAttack()
    local character, root, tool = attackContext()
    if not character then return end
    local targets = collectTargets(character, root, true)
    if #targets == 0 then return end
    local seed = clickNet:FindFirstChild("seed")
    if not seed then return end
    if (not clickState.validation or not clickState.validation.Parent) and tick() - clickState.lastScan > 5 then
        scanValidation()
    end
    local response = seed:InvokeServer()
    -- InvokeServer cede a execucao: descarta alvos/equipamento antigos.
    local c2, r2, t2 = attackContext()
    if c2 ~= character or r2 ~= root or t2 ~= tool then return end
    targets = collectTargets(character, root, true)
    if #targets == 0 then return end
    RegisterAttack:FireServer()
    local head = targets[1][1]:FindFirstChild("Head")
    if not head then return end
    RegisterHit:FireServer(head, targets, {})
    local validation = clickState.validation
    if validation and validation.Parent and type(clickState.validationId) == "number"
        and type(response) == "number" then
        validation:FireServer(
            string.gsub("RE/RegisterHit", ".", function(byte)
                return string.char(bit32.bxor(
                    string.byte(byte),
                    math.floor(workspace:GetServerTimeNow() / 10 % 10) + 1
                ))
            end),
            bit32.bxor(clickState.validationId + 909090, response * 2),
            head,
            targets
        )
    end
end

local function fastAttack()
    local character, root = attackContext()
    if not character then return end
    local targets = collectTargets(character, root, false)
    if #targets == 0 then return end
    RegisterAttack:FireServer(ATTACK_RATE)
    RegisterHit:FireServer(targets[1][2], targets)
end

local function npcAttack()
    local character, root = attackContext()
    if not character then return end
    local targets = collectTargets(character, root, false, true)
    local token = tostring(lp.UserId):sub(2, 4) .. tostring(coroutine.running()):sub(11, 15)
    local registered = false
    for _, target in ipairs(targets) do
        local enemyRoot = target[1]:FindFirstChild("HumanoidRootPart")
        if enemyRoot then
            if not registered then
                RegisterAttack:FireServer()
                registered = true
            end
            RegisterHit:FireServer(enemyRoot, { { target[1], enemyRoot } }, nil, nil, token)
        end
    end
end

local function runClick(callback)
    local ok, err = pcall(callback)
    if not ok and (err ~= clickState.lastErr or os.clock() - clickState.lastWarn >= 15) then
        clickState.lastErr, clickState.lastWarn = err, os.clock()
        if OBS_DEBUG then warn("[ObsFarm] click: " .. tostring(err)) end
    end
end

local function startClicker()
    if clickState.started then return true end
    if not resolveClick() then return false end
    clickState.started = true
    scanValidation()
    connect(RunService.Heartbeat, function()
        if not alive or tick() >= clickState.activeUntil then return end
        -- watchdog: se o InvokeServer do seed travar, libera depois de 5s
        if clickState.busy and tick() - clickState.busySince > 5 then clickState.busy = false end
        if not clickState.busy then
            clickState.busy, clickState.busySince = true, tick()
            task.spawn(function()
                runClick(validatedAttack)
                clickState.busy = false
            end)
        end
    end)
    task.spawn(function()
        while alive do
            task.wait(ATTACK_RATE)
            if tick() < clickState.activeUntil then runClick(fastAttack) end
        end
    end)
    task.spawn(function()
        while alive do
            task.wait()
            if tick() < clickState.activeUntil then runClick(npcAttack) end
        end
    end)
    return true
end

-- Mesma assinatura de antes (o 2o parametro e ignorado). So renova a janela de atividade;
-- quem dispara os remotes sao as tres rotinas acima, nos ritmos do AutoClick.
local function ClickM1(mob, _big)
    local root = myRoot()
    local mobRoot = mob and mob:FindFirstChild("HumanoidRootPart")
    local mobHum = mob and mob:FindFirstChild("Humanoid")
    if not (root and mobRoot and mobHum and mobHum.Health > 0
        and (root.Position - mobRoot.Position).Magnitude < CLICK_RANGE) then
        return
    end
    local character = lp.Character
    local stun = character and character:FindFirstChild("Stun")
    if stun and stun.Value ~= 0 then return end
    clickState.activeUntil = tick() + CLICK_WINDOW
    startClicker()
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
    if not obsLog._lastWrite or (tick() - obsLog._lastWrite) > 2 then
        obsLog._lastWrite = tick()
        pcall(function()
            if not isfolder(FOLDER) then makefolder(FOLDER) end
            writefile(LOGFILE, table.concat(logBuf, "\n") .. "\n")
        end)
    end
    if OBS_DEBUG then
        pcall(function()
            warn("[ObsFarm] " .. tostring(msg))
        end)
    end
    if alsoStatus then
        pcall(statusWithKen, tostring(msg))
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

local invCache = { at = 0, items = {} }

local function requireModule(mod)
    if not mod then return nil end
    local req = rawget(_G, "require") or require
    if type(req) ~= "function" then
        pcall(function()
            if getrenv then req = getrenv().require end
        end)
    end
    if type(req) ~= "function" then return nil end
    local ok, r = pcall(req, mod)
    if ok then return r end
    if type(setthreadidentity) == "function" and type(getthreadidentity) == "function" then
        local id = getthreadidentity()
        pcall(setthreadidentity, 2)
        ok, r = pcall(req, mod)
        pcall(setthreadidentity, id)
        if ok then return r end
    end
    return nil
end

-- Night Hub: ReadItems via ItemReplicationService KEYS.IS_OWNED + ItemConfig StorageKey
local function getInventory(force)
    if not force and (tick() - invCache.at) < 5 and next(invCache.items) ~= nil then
        return invCache.items
    end
    local ok, items = pcall(function()
        local irs = requireModule(RS:FindFirstChild("ItemReplicationService") or RS:WaitForChild("ItemReplicationService", 3))
        local cfg = requireModule(RS:FindFirstChild("ItemConfig") or RS:WaitForChild("ItemConfig", 3))
        local out = {}
        if not irs or not cfg or not irs.KEYS then return out end
        local owned = irs:GetItems(irs.KEYS.IS_OWNED)
        if type(owned) ~= "table" then return out end
        for _, entry in pairs(owned) do
            local itemId = type(entry) == "table" and entry.ItemId or entry
            if itemId ~= nil then
                local info = nil
                pcall(function()
                    if type(cfg.tryGet) == "function" then
                        info = cfg.tryGet(itemId)
                    end
                end)
                if not info then
                    pcall(function()
                        if type(cfg.match) == "function" then
                            local m = cfg.match(itemId)
                            if m and type(m.unwrap) == "function" then
                                info = m:unwrap()
                            elseif type(m) == "table" then
                                info = m
                            end
                        end
                    end)
                end
                local index = info and info.Index
                local key = index and index.StorageKey
                if type(key) == "string" and key ~= "" then
                    out[key] = { Name = key, ItemId = itemId, Count = 1 }
                end
            end
        end
        return out
    end)
    if ok and type(items) == "table" then
        invCache.items = items
        invCache.at = tick()
        return invCache.items
    end
    return invCache.items
end

-- Night Hub HasItem: FindTool OR GetInventory()[name]
local function hasItem(name)
    if DetectItemPlr(name) ~= nil then
        return true
    end
    local inv = getInventory()
    return inv[name] ~= nil
end

local function hasInstinctV2()
    if kenState.v2Done then
        return true
    end
    -- same key Night Hub uses
    if hasItem("Instinct V2") then
        return true
    end
    if hasItem("Instinto V2") then
        return true
    end
    return false
end

local function markV2Done(reason)
    kenState.v2Done = true
    if invCache then invCache.at = 0 end
    if Settings.v2 then
        Settings.v2 = false
        pcall(saveSettings)
    end
    if type(updateKenLabel) == "function" then pcall(updateKenLabel) end
    if reason and type(setStatus) == "function" then
        pcall(setStatus, reason)
    end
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
    -- BF atual: HUDRoot...QuestWindow.Title_1  | legado: Main.Quest
    local pg = lp:FindFirstChild("PlayerGui")
    if not pg then return "", false end

    local qw = pg:FindFirstChild("QuestWindow", true)
    if qw and qw:IsA("GuiObject") and qw.Visible then
        local title = ""
        local t1 = qw:FindFirstChild("Title_1")
        if t1 and (t1:IsA("TextLabel") or t1:IsA("TextButton")) then
            title = tostring(t1.Text or "")
        end
        if title == "" then
            for _, d in ipairs(qw:GetDescendants()) do
                if d:IsA("TextLabel") or d:IsA("TextButton") then
                    local t = tostring(d.Text or "")
                    local up = string.upper(t)
                    if #t > 5 and not up:find("QUEST") and not t:find("Reward") and not t:find("EXP") and not t:find("$") and t ~= "+" then
                        title = t
                        break
                    end
                end
            end
        end
        return title, true
    end

    local main = pg:FindFirstChild("Main") or pg:FindFirstChild("Main (minimal)")
    local q = main and main:FindFirstChild("Quest")
    if q then
        local title = ""
        pcall(function()
            title = q.Container.QuestTitle.Title.Text or ""
        end)
        return title, q.Visible == true
    end
    return "", false
end

local function sideOffset()
    return Settings.weapon == "Blox Fruit" and CFrame.new(-7, 20, 0) or CFrame.new(7, 20, 0)
end

local function fight(mob, stopWhen)
    repeat
        task.wait(CLICK_STEP)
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

-- Citizen quest positions (Night Hub source)
local CITIZEN_NPC = Vector3.new(-12445.1, 332.4, -7672.4)
local MUSKETEER_HAT_POS = Vector3.new(-12513, 336.4, -9871.8)
local FOREST_PIRATE_SPOT = Vector3.new(-13270, 332, -7900) -- área Forest Pirate / Sea 3

local function citizenProgressNum()
    -- Night Hub: Invoke("CitizenQuestProgress", "Citizen") → 1/2/3
    local n = invokeCommF("CitizenQuestProgress", "Citizen")
    if type(n) == "number" then return n end
    -- fallback: tabela completa sem arg
    local t = invokeCommF("CitizenQuestProgress")
    if type(t) == "table" then
        if t.FoundTreasure then return 3 end
        if t.KilledBoss then return 2 end
        if t.KilledBandits then return 1 end
        return 0
    end
    return 0
end

local function hasMusketeerReady()
    if hasItem("Musketeer Hat") then return true end
    local progress = invokeCommF("CitizenQuestProgress")
    if type(progress) == "table" and progress.KilledBandits and progress.KilledBoss and progress.FoundTreasure then
        return true
    end
    if citizenProgressNum() >= 3 then return true end
    return false
end

-- Auto Musketeer Hat (Citizen quest Sea 3) — portado do Night Hub
local function doCitizenQuest()
    if not Settings.v2 then
        return false
    end
    local kenNow = pollKenStatus(false) or kenState.value or 0
    if kenNow < 5000 then
        setStatus(string.format("Citizen bloqueado: precisa 5k (%d/5000)", kenNow))
        return false
    end
    local level = 0
    pcall(function() level = tonumber(lp.Data.Level.Value) or 0 end)
    if level < 1800 then
        setStatus("Citizen quest: precisa level 1800 (atual " .. tostring(level) .. ")")
        task.wait(3)
        return false
    end

    if hasMusketeerReady() then
        return true
    end

    local step = citizenProgressNum()
    obsLog("CitizenQuest step=" .. tostring(step), false)

    -- step 2: pegar o Musketeer Hat no chão
    if step == 2 then
        setStatus("Citizen: pegando Musketeer Hat")
        toTarget(CFrame.new(MUSKETEER_HAT_POS + Vector3.new(0, 3, 0)))
        task.wait(0.6)
        -- tenta tocar qualquer BasePart próxima chamada Musketeer / Hat
        local root = myRoot()
        if root then
            for _, obj in ipairs(workspace:GetDescendants()) do
                if obj:IsA("BasePart") and (obj.Name:find("Musketeer") or obj.Name:find("Hat") or obj.Name:find("Treasure")) then
                    local d = (obj.Position - MUSKETEER_HAT_POS).Magnitude
                    if d < 40 then
                        pcall(function()
                            if firetouchinterest then
                                firetouchinterest(root, obj, 0)
                                firetouchinterest(root, obj, 1)
                            end
                        end)
                    end
                end
            end
            -- ProximityPrompt próximo
            for _, obj in ipairs(workspace:GetDescendants()) do
                if obj:IsA("ProximityPrompt") then
                    local part = obj.Parent
                    if part and part:IsA("BasePart") and (part.Position - MUSKETEER_HAT_POS).Magnitude < 25 then
                        pcall(function()
                            if fireproximityprompt then fireproximityprompt(obj) end
                        end)
                    end
                end
            end
        end
        task.wait(1.5)
        if hasItem("Musketeer Hat") or citizenProgressNum() >= 3 then
            setStatus("Citizen: Musketeer Hat ok")
            return true
        end
        return false
    end

    -- step 1: matar Captain Elephant
    if step == 1 then
        setStatus("Citizen: caçando Captain Elephant")
        local boss = CheckNameBoss("Captain Elephant") or DetectMob("Captain Elephant")
        if not boss or not IsMobAlive(boss) then
            -- tenta ir pra área do boss (Castle / Sea 3)
            toTarget(CFrame.new(-13450, 350, -7750))
            task.wait(1.2)
            boss = CheckNameBoss("Captain Elephant") or DetectMob("Captain Elephant")
        end
        if boss and IsMobAlive(boss) then
            sizepart(boss)
            equipSelected()
            toTarget(boss.HumanoidRootPart.CFrame * sideOffset())
            ClickM1(boss, true)
            task.wait(CLICK_STEP)
        else
            setStatus("Citizen: esperando spawn Captain Elephant")
            task.wait(2)
        end
        return false
    end

    -- step 0 / nil: pegar quest e farmar Forest Pirate
    local title, questOn = questUI()
    local low = string.lower(tostring(title or ""))
    local onCitizen = questOn and (
        low:find("forest") ~= nil or low:find("floresta") ~= nil
        or low:find("citizen") ~= nil
        or low:find("elephant") ~= nil or low:find("elefante") ~= nil
        or low:find("musketeer") ~= nil
        or ((low:find("pirate") ~= nil or low:find("pirata") ~= nil) and (low:find("defeat") ~= nil or low:find("derrote") ~= nil or low:find("50") ~= nil))
    )
    obsLog("questUI on=" .. tostring(questOn) .. " title=" .. tostring(title):sub(1, 60), false)
    if not onCitizen then
        setStatus("Citizen: pegando quest no NPC")
        toTarget(CFrame.new(CITIZEN_NPC + Vector3.new(0, 3, 0)))
        task.wait(0.5)
        invokeCommF("StartQuest", "CitizenQuest", 1)
        task.wait(0.8)
        invokeCommF("CitizenQuestProgress", "Citizen")
        task.wait(0.5)
        title, questOn = questUI()
        low = string.lower(tostring(title or ""))
        onCitizen = questOn and (
            low:find("forest") ~= nil or low:find("floresta") ~= nil
            or low:find("citizen") ~= nil
            or low:find("elephant") ~= nil or low:find("elefante") ~= nil
            or low:find("musketeer") ~= nil
            or ((low:find("pirate") ~= nil or low:find("pirata") ~= nil) and (low:find("defeat") ~= nil or low:find("derrote") ~= nil or low:find("50") ~= nil))
        )
        if not onCitizen then
            return false
        end
    end

    setStatus("Citizen: farmando Forest Pirate")
    local mob = DetectMob("Forest Pirate")
    if not mob or not IsMobAlive(mob) then
        toTarget(CFrame.new(FOREST_PIRATE_SPOT + Vector3.new(0, 30, 0)))
        task.wait(1)
        mob = DetectMob("Forest Pirate")
    end
    if mob and IsMobAlive(mob) then
        sizepart(mob)
        equipSelected()
        toTarget(mob.HumanoidRootPart.CFrame * sideOffset())
        ClickM1(mob)
        task.wait(CLICK_STEP)
    else
        task.wait(1.5)
    end
    return false
end

local function kenV2Missing()
    local miss = {}
    local level = 0
    pcall(function() level = tonumber(lp.Data.Level.Value) or 0 end)
    if level < 1800 then table.insert(miss, "level 1800") end
    local ken = pollKenStatus(true) or 0
    if ken < 5000 then table.insert(miss, "Instinct EXP 5000") end
    if not hasMusketeerReady() then
        table.insert(miss, "Citizen quest / Musketeer Hat")
    end
    local beli = 0
    pcall(function() beli = tonumber(lp.Data.Beli.Value) or 0 end)
    if beli < 5000000 then table.insert(miss, "5M Beli") end
    if #miss == 0 then return nil end
    return table.concat(miss, ", ")
end

local function ObservationV2()
    if not Settings.v2 then
        return
    end
    if hasInstinctV2() then
        markV2Done("Observation V2: já possui — auto V2 off")
        task.wait(2)
        return
    end

    local ken = pollKenStatus(true) or 0
    updateKenLabel()

    -- ABAIXO de 5k: só treina desvios. NUNCA citizen / fruta / Hungry Man
    if ken < 5000 then
        if getCurrentSea() ~= "Sea3" then
            setStatus(string.format("V2: precisa 5k (%d/5000) — Sea 3", ken))
            if not goSea("Sea3") then
                task.wait(3)
            end
            return
        end
        local spot = KEN_SPOTS.Sea3
        local mob = DetectMob(spot.Mob)
        if not mob then
            toTarget(CFrame.new(spot.Position + Vector3.new(0, 40, 0)))
            task.wait(1)
            mob = DetectMob(spot.Mob)
        end
        if mob and IsMobAlive(mob) then
            if not blurOn() then
                setStatus(string.format("V2: ligando obs (%d/5000)", ken))
                pressKey("E")
                task.wait(0.2)
                toTarget(mob.HumanoidRootPart.CFrame * CFrame.new(0, 0, 50))
                task.wait(2)
            else
                setStatus(string.format("V2: farmando desvios (%d/5000)", ken))
                if type(equipSelected) == "function" then equipSelected() end
                toTarget(mob.HumanoidRootPart.CFrame * CFrame.new(0, 0, 3))
                if type(ClickM1) == "function" then ClickM1(mob) end
                task.wait(0.1)
            end
        else
            setStatus(string.format("V2: aguardando mob (%d/5000)", ken))
            task.wait(1.5)
        end
        return
    end

    -- 5k+ only from here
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

    if not hasMusketeerReady() then
        doCitizenQuest()
        return
    end

    local missing = kenV2Missing()
    if missing then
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
        if buy == 0 or hasInstinctV2() then
            markV2Done("Observation V2: concluído!")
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
    if key == "v2" and on and type(hasInstinctV2) == "function" and hasInstinctV2() then
        markV2Done("Observation V2: já possui — auto V2 off")
        Settings.v2 = false
        saveSettings()
        return
    end
    Settings[key] = on
    saveSettings()
    if type(syncClock) == "function" then pcall(syncClock) end
    runId[key] = (runId[key] or 0) + 1
    if not on then
        if type(mover) == "table" then
            mover.goal = nil
            mover.active = false
        end
        if key == "v2" then
            setStatus("Auto V2 off")
        elseif key == "farm" then
            setStatus("Farm Observation off")
        end
    end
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
    -- padrão Marines
    return "Marines"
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


-- ===================== farm session clock (memory + sparse JSON) =====================
farmClock = {
    accumulated = math.max(0, tonumber(Settings.farmSeconds) or 0),
    startedAt = nil,
    lastSave = 0,
}
timeLabel = nil

function formatClock(sec)
    sec = math.floor(math.max(0, tonumber(sec) or 0))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    return string.format("%02d:%02d:%02d", h, m, s)
end

function clockNow()
    local t = farmClock.accumulated
    if farmClock.startedAt then
        t = t + (tick() - farmClock.startedAt)
    end
    return t
end

function flushClock(force)
    if farmClock.startedAt then
        farmClock.accumulated = farmClock.accumulated + (tick() - farmClock.startedAt)
        farmClock.startedAt = tick()
    end
    Settings.farmSeconds = math.floor(farmClock.accumulated + 0.5)
    local due = force or ((tick() - (farmClock.lastSave or 0)) >= 30)
    if due then
        saveSettings()
        farmClock.lastSave = tick()
    end
end

local function isCitizenQuestTitle(title)
    local low = string.lower(tostring(title or ""))
    if low == "" then return false end
    if low:find("floresta", 1, true) or low:find("forest", 1, true) then return true end
    if low:find("citizen", 1, true) then return true end
    if low:find("elephant", 1, true) or low:find("elefante", 1, true) then return true end
    if low:find("musketeer", 1, true) then return true end
    local hasPirate = low:find("pirate", 1, true) or low:find("pirata", 1, true)
    local hasDefeat = low:find("defeat", 1, true) or low:find("derrote", 1, true) or low:find("derrota", 1, true)
    if hasPirate and (hasDefeat or low:find("50", 1, true)) then return true end
    return false
end

function v2QuestInProgress()
    if not Settings.v2 then return false end
    if kenState and kenState.v2Done then return false end
    if type(questUI) ~= "function" then return false end
    local title, on = questUI()
    return on == true and isCitizenQuestTitle(title)
end

function shouldClockRun()
    -- conta so com Farm Observation e/ou Auto UP Observation V2 ligado (basta uma das duas)
    return Settings.farm == true or Settings.v2 == true
end

function syncClock()
    local want = shouldClockRun()
    if want and not farmClock.startedAt then
        farmClock.startedAt = tick()
    elseif (not want) and farmClock.startedAt then
        farmClock.accumulated = farmClock.accumulated + (tick() - farmClock.startedAt)
        farmClock.startedAt = nil
        flushClock(true)
    end
    if timeLabel and timeLabel.Parent then
        timeLabel.Text = formatClock(clockNow())
    end
end

-- [ObsPatch v1] relogio: sincroniza a cada 0.25s, backup a cada 30s e antes de teleportar
do
    local acc = 0
    connect(RunService.Heartbeat, function(dt)
        acc += dt
        if acc < 0.25 then return end
        acc = 0
        pcall(syncClock)
        if farmClock.startedAt and (tick() - (farmClock.lastSave or 0)) >= 30 then
            pcall(flushClock, true)
        end
    end)
    connect(lp.OnTeleport, function() pcall(flushClock, true) end)
end

-- ===================== interface (Neko V2-2 animated) =====================
local function buildNekoUI()
local MASCOT_IMAGE = ""
local REDUCE_MOTION = false
local id = "ObservationNekoV2"
local Input = UIS

local function _NekoOnOption(title, choice, selected)
    if title == "Arma" then
        if choice == "Blox Fruit" then choice = "Melee" end
        Settings.weapon = choice
        saveSettings()
    elseif title == "Velocidade do tween" then
        local n = tonumber((tostring(choice):match("%d+")))
        if n then Settings.speed = n; saveSettings() end
    elseif title == "Time" then
        if choice == "Piratas" or choice == "Pirate" then
            Settings.team = "Pirate"
        else
            Settings.team = "Marine"
        end
        saveSettings()
        if Settings.autoTeam then task.spawn(joinTeam) end
    end
end

local function _NekoOnToggle(title, enabled)
    if title == "Entrar automaticamente" then
        Settings.autoTeam = enabled
        saveSettings()
        if enabled then task.spawn(joinTeam) end
    elseif title == "Auto Buso Haki" then
        Settings.buso = enabled
        saveSettings()
    elseif title == "Iniciar minimizado" then
        Settings.startMinimized = enabled
        saveSettings()
    elseif title == "Auto UP Observation V2" then
        setFarm("v2", enabled)
        pcall(syncClock)
    elseif title == "Farm Observation" then
        setFarm("farm", enabled)
        pcall(syncClock)
    elseif title == "Hop Server" then
        Settings.hop = enabled
        saveSettings()
        if enabled and not Settings.farm then
            setStatus("Ligue o Farm Observation para usar o Hop Server")
        end
    end
end

local px = UDim2.fromOffset
local rgb = Color3.fromRGB
local white, ink = rgb(255,255,255), rgb(8,6,13)
local lavender, rose, soft = rgb(222,177,250),rgb(255,163,201),rgb(216,195,228)
local bright, gold = rgb(250,243,255),rgb(255,210,152)
local function make(parent,class,props)
    local obj = Instance.new(class)
    for key,value in pairs(props) do obj[key] = value end
    obj.Parent = parent
    return obj
end
local function ease(obj,props,seconds,finish,style)
    if REDUCE_MOTION or seconds==0 then
        for k,v in pairs(props) do obj[k]=v end
        if finish then finish() end
        return
    end
    -- Roblox cancels an earlier tween on the same property. Only the winning
    -- animation may hide a layer, destroy a menu or release input.
    local anim=TweenService:Create(obj,TweenInfo.new(seconds or .16,style or Enum.EasingStyle.Quad,Enum.EasingDirection.Out),props)
    if finish then
        anim.Completed:Once(function(state)
            if state==Enum.PlaybackState.Completed and obj.Parent then finish() end
        end)
    end
    anim:Play()
end
-- [ObsPatch v1] motor de spring (portado do BountyWindUI). Mudar o alvo no meio do movimento
-- preserva a velocidade, entao abrir e fechar rapido nao da tranco.
local Springs={}
local function packValue(v)
    local kind=typeof(v)
    if kind=="number" then return {v},kind
    elseif kind=="UDim2" then return {v.X.Scale,v.X.Offset,v.Y.Scale,v.Y.Offset},kind
    elseif kind=="Color3" then return {v.R,v.G,v.B},kind
    elseif kind=="Vector2" then return {v.X,v.Y},kind end
    return nil,kind
end
local function unpackValue(a,kind)
    if kind=="number" then return a[1]
    elseif kind=="UDim2" then return UDim2.new(a[1],a[2],a[3],a[4])
    elseif kind=="Color3" then return Color3.new(math.clamp(a[1],0,1),math.clamp(a[2],0,1),math.clamp(a[3],0,1)) end
    return Vector2.new(a[1],a[2])
end
local function spring(obj,props,freq,damp)
    if REDUCE_MOTION then
        for prop,goal in pairs(props) do obj[prop]=goal end
        return
    end
    local states=Springs[obj]
    for prop,goal in pairs(props) do
        local g,kind=packValue(goal)
        if g then
            if not states then states={};Springs[obj]=states end
            local st=states[prop]
            if not st or st.kind~=kind then
                local cur=packValue(obj[prop])
                st={x=cur,v={},kind=kind}
                for i=1,#g do st.v[i]=0 end
                states[prop]=st
            end
            st.g,st.f,st.d=g,freq or 4,damp or 1
        end
    end
end
local function setNow(obj,props)
    local states=Springs[obj]
    for prop,value in pairs(props) do
        if states then states[prop]=nil end
        obj[prop]=value
    end
end
local function stepSprings(dt)
    if dt>.05 then dt=.05 end
    for obj,states in pairs(Springs) do
        for prop,st in pairs(states) do
            local w=6.283185*st.f
            local k,c=w*w,2*st.d*w
            local n=math.max(1,math.ceil(dt*240),math.ceil(dt*w*2))
            local h=dt/n
            local x,v,g=st.x,st.v,st.g
            local settled=true
            for i=1,#g do
                local xi,vi,gi=x[i],v[i],g[i]
                for _=1,n do
                    vi=vi+(-k*(xi-gi)-c*vi)*h
                    xi=xi+vi*h
                end
                if math.abs(xi-gi)>1e-3 or math.abs(vi)>1e-2 then settled=false end
                x[i],v[i]=xi,vi
            end
            local value
            if settled then
                value=unpackValue(g,st.kind)
                states[prop]=nil
            else
                value=unpackValue(x,st.kind)
            end
            if prop=="Scale" and typeof(value)=="number" and value<0 then value=0 end
            if not pcall(function() obj[prop]=value end) then states[prop]=nil end
        end
        if next(states)==nil then Springs[obj]=nil end
    end
end
local function press(face,amount)
    if REDUCE_MOTION then return end
    local zoom=face:FindFirstChildOfClass("UIScale") or make(face,"UIScale",{Scale=1})
    spring(zoom,{Scale=amount or .94},6,1)
    task.delay(.07,function()
        if zoom.Parent then spring(zoom,{Scale=1},4,.45) end
    end)
end
local function round(obj,r)
    make(obj,"UICorner",{CornerRadius=UDim.new(0,r)})
    return obj
end
local function edge(obj,color,thick,alpha)
    return make(obj,"UIStroke",{Color=color,Thickness=thick or 1,Transparency=alpha or 0,ApplyStrokeMode=Enum.ApplyStrokeMode.Border})
end
local function grad(obj,top,bottom,angle)
    return make(obj,"UIGradient",{Color=ColorSequence.new(top,bottom),Rotation=angle or 90})
end
local function box(parent,x,y,w,h,color,r,z,alpha)
    local obj = make(parent,"Frame",{BorderSizePixel=0,Size=px(w,h),Position=px(x,y),BackgroundColor3=color or white,
        BackgroundTransparency=alpha or (color and 0 or 1),ZIndex=z or 1})
    if r then round(obj,r) end
    return obj
end
local function txt(parent,str,x,y,w,h,size,color,font,z,align)
    return make(parent,"TextLabel",{Size=px(w,h),Position=px(x,y),Text=str,TextSize=size,BackgroundTransparency=1,
        Font=font or Enum.Font.GothamBold,TextColor3=color or bright,TextXAlignment=align or Enum.TextXAlignment.Left,
        TextYAlignment=Enum.TextYAlignment.Center,ZIndex=z or 3})
end
local function hit(parent,name,x,y,w,h,z)
    return make(parent,"TextButton",{Name=name,Text="",BackgroundTransparency=1,BorderSizePixel=0,
        Size=px(w,h),Position=px(x,y),AutoButtonColor=false,ZIndex=z or 10})
end
local function line(p,x,y,xx,yy,d,col,z)
    local dx,dy=xx-x,yy-y
    local q=box(p,(x+xx)/2,(y+yy)/2,math.sqrt(dx*dx+dy*dy)+.6,d,col,d/2,z or 4)
    q.AnchorPoint=Vector2.new(.5,.5)
    q.Rotation=math.deg(math.atan2(dy,dx))
    return q
end
local function path(p,pts,width,col,z)
    for i=1,#pts-3,2 do line(p,pts[i],pts[i+1],pts[i+2],pts[i+3],width,col,z) end
end
local function dot(p,x,y,d,col,z)
    return box(p,x-d/2,y-d/2,d,d,col,d/2,z or 3)
end
local function shadow(p,x,y,w,h,r,z)
    -- soft 9-slice shadow (same asset as Auto Bounty / LiquidGlass), centered
    local s = Instance.new("ImageLabel")
    s.Name = "SoftShadow"
    s.BackgroundTransparency = 1
    s.Image = "rbxassetid://8992230677"
    s.ScaleType = Enum.ScaleType.Slice
    s.SliceCenter = Rect.new(99, 99, 99, 99)
    s.AnchorPoint = Vector2.new(0.5, 0.5)
    s.Position = UDim2.fromOffset(x + w/2, y + h/2 + 4)
    s.Size = UDim2.fromOffset(w + 56, h + 56)
    s.ImageColor3 = Color3.new(0, 0, 0)
    s.ImageTransparency = 0.52
    s.ZIndex = z or 0
    s.Parent = p
    return s
end
local function ring(p,x,y,d,c,t,z)
    edge(box(p,x-d/2,y-d/2,d,d,nil,d/2,z or 3),c,t)
end
local function eye(p,x,y)
    path(p,{x-11,y,x-7,y-4,x-3,y-6,x+3,y-6,x+7,y-4,x+11,y,x+7,y+4,x+3,y+6,x-3,y+6,x-7,y+4,x-11,y},2.2,lavender)
    dot(p,x,y,7,lavender,4)
end
local function icon(p,variant,x,y)
    if variant=="eye" then eye(p,x,y)
    elseif variant=="gear" then
        ring(p,x,y,13,lavender,3.5)
        for i=1,8 do
            local a=i*math.pi/4
            local u,v=math.cos(a),math.sin(a)
            line(p,x+6*u,y+6*v,x+10*u,y+10*v,3.5,lavender)
        end
    elseif variant=="target" then
        ring(p,x,y,16,lavender,2)
        dot(p,x,y,4,lavender)
        for _,v in ipairs({-1,1}) do
            line(p,x+v*6,y,x+v*11,y,2,lavender)
            line(p,x,y+v*6,x,y+v*11,2,lavender)
        end
    else
        path(p,{x+2,y-9,x-6,y+1,x+5,y-1,x-2,y+9},3.2,lavender)
    end
end
local function paw(p,x,y,tilt)
    local stamp=box(p,x-11,y-11,22,22,nil,nil,4)
    stamp.Rotation=tilt
    for _,v in ipairs({{3,9,5},{8,5,5},{14,5,5},{19,9,5},{11,14,9},{8,16,7},{14,16,7}}) do
        dot(stamp,v[1],v[2],v[3],rose)
    end
end

local gui
do
    local parents = {}
    local function add(p) if typeof(p) == "Instance" then table.insert(parents, p) end end
    pcall(function() if type(gethui) == "function" then add(gethui()) end end)
    pcall(function() add(game:GetService("CoreGui")) end)
    pcall(function() if lp then add(lp:FindFirstChildOfClass("PlayerGui") or lp:FindFirstChild("PlayerGui")) end end)
    for _, parent in ipairs(parents) do
        local ok, g = pcall(function()
            for _, name in ipairs({ id, "ZzkNekoShowcaseV2", "ObservationNeko", "ObservationFarmUI", "ObservationNekoV2" }) do
                local old = parent:FindFirstChild(name)
                if old then old:Destroy() end
            end
            return make(parent, "ScreenGui", {
                Name = id,
                DisplayOrder = 999999,
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
            })
        end)
        if ok and g and g.Parent then
            gui = g
            pcall(function() if syn and syn.protect_gui then syn.protect_gui(g) end end)
            break
        end
    end
    if not gui then
        if OBS_DEBUG then warn("[ObsFarm] Neko V2-2 UI falhou ao criar ScreenGui") end
        return
    end
end
local external={}
local openBtn,openScale,openGui,gradStroke
local sprite
local function listen(signal,fn) table.insert(external,signal:Connect(fn)) end
local function cleanup()
    alive = false
    Settings.v2, Settings.farm = false, false
    if type(flushClock) == "function" then pcall(flushClock, true) end
    pcall(stopMover)
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    for _, c in ipairs(hopConns) do pcall(function() c:Disconnect() end) end
    for _, conn in ipairs(external) do pcall(function() conn:Disconnect() end) end
    table.clear(external)
    if sprite then pcall(function() sprite:Destroy() end); sprite = nil end
    if gui then pcall(function() gui:Destroy() end) end
    if openGui then pcall(function() openGui:Destroy() end) end
    table.clear(Springs)
    env.ObsFarm = nil
end
env.ObsFarm = { Cleanup = cleanup }
pcall(function()
    if gui then
        gui.Destroying:Connect(function()
            for _, conn in ipairs(external) do pcall(function() conn:Disconnect() end) end
            table.clear(external)
            if sprite then pcall(function() sprite:Destroy() end); sprite = nil end
        end)
    end
end)
-- executor: do not bind Script lifecycle signals
local area=box(gui,0,0,0,0,nil)
area.Size=UDim2.fromScale(1,1)
local root=box(area,0,0,560,560,nil)
local scale=make(root,"UIScale",{Scale=1})
local minimized,dragging,menu=false,nil,nil
local hidden,closing,folding=false,false,false
-- [ObsPatch v1] scaler (anda ate o botao) > shell (escala) > stage
local scaler=make(root,"Frame",{Name="Scaler",AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(.5,.5),
    Size=UDim2.fromScale(1,1),BackgroundTransparency=1,BorderSizePixel=0})
local shell=make(scaler,"Frame",{Name="Shell",AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(.5,.5),
    Size=UDim2.fromScale(1,1),BackgroundTransparency=1,BorderSizePixel=0})
local animScale=make(shell,"UIScale",{Name="AnimScale",Scale=0})
local stage=box(shell,0,0,560,560,nil)
local animToken=0
local transition
local fadeEpoch,foldEpoch=0,0
local function dismiss()
    if menu then
        local oldMenu=menu
        menu=nil
        oldMenu.close()
    end
end
local function move(pos)
    local v=area.AbsoluteSize
    local s=scale.Scale
    root.Position=px(math.clamp(pos.X,0,math.max(0,v.X-560*s)),math.clamp(pos.Y,20*s,math.max(20*s,v.Y-(minimized and 109 or 560)*s)))
end
local function center()
    local v=area.AbsoluteSize
    if v.X<1 or v.Y<1 then return end
    scale.Scale=math.clamp(math.min((v.X-20)/560,(v.Y-24)/580),.1,1.15)
    local w=560*scale.Scale
    move(Vector2.new((v.X-w)*.5,(v.Y-w)*.5+10*scale.Scale))
end
area:GetPropertyChangedSignal("AbsoluteSize"):Connect(center)
center()

local shade=box(stage,0,0,560,560,nil,nil,1)
local layers={}
-- soft centered shadow only (bounty-style); no stacked offset boxes
local panel=box(stage,0,0,560,560,white,16,2)
do
    local ms = Instance.new("ImageLabel")
    ms.Name = "MainSoftShadow"
    ms.BackgroundTransparency = 1
    ms.Image = "rbxassetid://8992230677"
    ms.ScaleType = Enum.ScaleType.Slice
    ms.SliceCenter = Rect.new(99, 99, 99, 99)
    ms.AnchorPoint = Vector2.new(0.5, 0.5)
    ms.Position = UDim2.new(0.5, 0, 0.5, 8)
    ms.Size = UDim2.new(1, 100, 1, 100)
    ms.ImageColor3 = Color3.new(0, 0, 0)
    ms.ImageTransparency = 0.48
    ms.ZIndex = 0
    ms.Parent = stage
    panel.ZIndex = 2
end
grad(panel,rgb(20,17,27),rgb(13,13,19),75)
grad(edge(panel,white,2.1),rgb(243,188,255),rgb(178,127,227),65)
local innerRim=box(panel,2,2,556,556,nil,14,1)
edge(innerRim,rgb(136,85,171),1,.66)
local header=box(panel,0,0,560,105,nil,nil,4)
-- Clip only the folding body. The ears and the frame shadow stay outside it.
local viewport=box(panel,-2,106,564,456,nil,nil,3)
viewport.Name="FoldingBody"
viewport.ClipsDescendants=true
local body=box(viewport,2,-106,560,560,nil,nil,1)
local function sparkle(p,x,y,sz,c)
    for _,rot in ipairs({0,90}) do
        local b=box(p,x-sz/2,y-sz*.052,sz,sz*.104,c,1,4)
        b.Rotation=rot
    end
    box(p,x-sz*.15,y-sz*.15,sz*.3,sz*.3,c,1,4).Rotation=45
end
-- The mascot sits above the frame, anchored to the luminous baseline.
local portrait=make(header,"ImageLabel",{Name="Neko",Size=px(146,126),Position=px(3,-21),BackgroundTransparency=1,
    ScaleType=Enum.ScaleType.Fit,ZIndex=4,Image=MASCOT_IMAGE})
local fallback=box(header,17,7,106,90,nil,nil,3)
path(fallback,{7,47,16,9,39,26,69,26,93,9,99,48,91,67,76,75,51,79,27,75,13,65,7,47},3,rose)
for _,x in ipairs({33,75}) do
    path(fallback,{x-7,49,x,43,x+7,49},2.5,lavender)
    line(fallback,x-6,56,x+6,56,3,rose)
end
path(fallback,{45,55,49,59,54,56,59,59,63,55},2,rose)
if MASCOT_IMAGE~="" then fallback.Visible=false end
for row=0,2 do
    for i=0,5 do
        if (i+row)%2==0 then
            local tile=box(header,536-i*16-row*6,63+row*14+i*1.5,15,14,rgb(168,122,196),1,1,.87+row*.03)
            tile.Rotation=-9
        end
    end
end
local title=txt(header,"Observation",156,31,190,39,28,white,Enum.Font.GothamBlack)
grad(title,rgb(242,203,255),rgb(200,142,244))
local tail=txt(header,"Farm",346,31,108,39,28,white,Enum.Font.GothamBlack)
grad(tail,rgb(255,193,211),rgb(246,133,181))
txt(header,"Observation",156,34,190,39,28,rgb(6,4,9),Enum.Font.GothamBlack,2)
local tailShadow=txt(header,"Farm",346,34,108,39,28,rgb(6,4,9),Enum.Font.GothamBlack,2)
local function alignTitle()
    if title.TextBounds.X>0 then tail.Position=px(156+title.TextBounds.X+7,31);tailShadow.Position=px(tail.Position.X.Offset,34) end
end
title:GetPropertyChangedSignal("TextBounds"):Connect(alignTitle)
alignTitle()
txt(header,"ZzkHub  ·  Nekomata edition",200,68,263,23,14,soft,Enum.Font.GothamMedium)
path(header,{335,32,344,30,351,12,364,25,379,25,391,28,403,20,406,33},2.5,rose)
line(header,396,85,436,77,1.7,rose)
for _,p in ipairs({{414,17,419,11},{420,23,428,21},{418,29,424,32},{141,72,147,68},{141,78,149,79},{140,84,146,88}}) do
    line(header,p[1],p[2],p[3],p[4],2.6,gold)
end
sparkle(header,179,80,14,gold)
local rule=box(header,3,103,554,3,white,2,6)
grad(rule,rgb(187,125,245),rgb(246,164,221),0)
local ruleGlow=box(header,6,101,548,6,lavender,3,5,.87)

local function windowAction(x,kind)
    local face=box(header,x,12,33,33,white,9,7)
    face.AnchorPoint=Vector2.new(.5,.5)
    face.Position=px(x+16.5,28.5)
    grad(face,rgb(44,36,53),rgb(31,26,38))
    local rim=edge(face,rgb(189,141,213),1,.18)
    local control=hit(face,kind,0,0,33,33)
    if kind=="Close" then
        line(face,11,11,22,22,2.4,lavender)
        line(face,11,22,22,11,2.4,lavender)
    else
        line(face,10,17,23,17,2.4,lavender)
    end
    control.MouseEnter:Connect(function() ease(rim,{Color=rose,Thickness=1.7}) end)
    control.MouseLeave:Connect(function() ease(rim,{Color=lavender,Thickness=1}) end)
    return control,face
end
-- minimize (+/-) removed: open button handles hide/show
local mini, miniFace, plus = nil, nil, nil
local close,closeFace=windowAction(514,"Close")
-- [ObsPatch v1] abrir/fechar com spring: a janela nasce do botao flutuante e volta pra dentro dele.
local trackBubble=false
local function bubbleOffset()
    if not (openBtn and openBtn.Parent and openBtn.Visible) then return nil end
    local size,rootSize=openBtn.AbsoluteSize,root.AbsoluteSize
    if size.X<=0 or rootSize.X<=0 then return nil end
    local s=math.max(scale.Scale,.01)
    local at,rootAt=openBtn.AbsolutePosition,root.AbsolutePosition
    return (at.X+size.X/2-(rootAt.X+rootSize.X/2))/s,(at.Y+size.Y/2-(rootAt.Y+rootSize.Y/2))/s
end
local function reveal(show,final)
    if closing then return end
    closing=final==true
    hidden=not show
    dragging=nil
    dismiss()
    animToken+=1
    local mine=animToken
    if show then
        trackBubble=false
        if not root.Visible then
            local dx,dy=bubbleOffset()
            if dx then setNow(scaler,{Position=UDim2.new(.5,dx,.5,dy)}) end
        end
        root.Visible=true
        spring(animScale,{Scale=1},3,.7)
        spring(scaler,{Position=UDim2.new(.5,0,.5,0)},3,.85)
        if openBtn then openBtn.Visible=false end
        return
    end
    if not final and openBtn then
        openBtn.Visible=true
        setNow(openScale,{Scale=.5})
        spring(openScale,{Scale=1},3.4,.55)
        trackBubble=true
        local dx,dy=bubbleOffset()
        if dx then spring(scaler,{Position=UDim2.new(.5,dx,.5,dy)},4.2,1) end
    else
        trackBubble=false
    end
    spring(animScale,{Scale=0},4.2,1)
    task.delay(.3,function()
        if mine~=animToken or not hidden then return end
        trackBubble=false
        if final then
            if gui and gui.Parent then gui:Destroy() end
            if openGui then pcall(function() openGui:Destroy() end) end
        else
            root.Visible=false
        end
    end)
end
-- Enquanto fecha, o alvo acompanha o botao (o layout dele pode atrasar um frame).
listen(RunService.RenderStepped,function(dt)
    if trackBubble then
        local dx,dy=bubbleOffset()
        if dx then spring(scaler,{Position=UDim2.new(.5,dx,.5,dy)},4.2,1) end
    end
    stepSprings(dt)
end)
close.Activated:Connect(function()
    if hidden or closing then return end
    press(closeFace,.87)
    reveal(false,true)
end)
local function toggleWindow()
    -- full hide/show only (no header-bar minimize)
    if closing then return end
    if hidden then
        reveal(true)
    else
        reveal(false)
    end
    do return end
    dismiss()
    minimized=not minimized
    folding=true
    foldEpoch+=1
    local epoch=foldEpoch
    local h=minimized and 109 or 560
    local duration=minimized and .22 or .26
    local function fold(target,properties,finish)
        ease(target,properties,duration,finish,Enum.EasingStyle.Cubic)
    end
    viewport.Visible=true
    if plus then ease(plus,{Rotation=minimized and 90 or 0,BackgroundTransparency=minimized and 0 or 1},.17) end
    ease(rule,{BackgroundTransparency=minimized and 1 or 0},.15)
    ease(ruleGlow,{BackgroundTransparency=minimized and 1 or .87},.15)
    fold(innerRim,{Size=px(556,h-4)})
    fold(panel,{Size=px(560,h)})
    fold(body,{Position=px(2,minimized and -122 or -106)})
    for _,pair in ipairs(layers) do fold(pair[1],{Size=px(560+pair[2]*2,h+pair[2]*2)}) end
    fold(viewport,{Size=px(564,minimized and 0 or 456)},function()
        if epoch~=foldEpoch then return end
        viewport.Visible=not minimized
        folding=false
    end)
    move(Vector2.new(root.Position.X.Offset,root.Position.Y.Offset))
end
local function card(name,kind,x,y,w,h)
    shadow(body,x,y,w,h,11,1)
    local f=box(body,x,y,w,h,white,11,2)
    f.Name=kind
    grad(f,rgb(30,25,38),rgb(18,17,24),72)
    grad(edge(f,white,1.3),rgb(148,111,174),rgb(203,146,228),80)
    local band=box(f,1,1,w-2,37,white,10,2)
    grad(band,rgb(60,46,71),rgb(37,31,46),26)
    box(band,9,1,w-20,1,lavender,nil,1,.87)
    icon(band,kind,26,18)
    txt(band,name,46,0,w-80,37,14,lavender,Enum.Font.GothamBlack)
    for i=0,1 do line(band,w-32+i*10,27,w-22+i*10,14,5,rgb(121,91,142)) end
    return f
end
local cfg=card("CONFIGURAÇÕES","gear",12,112,247,264)
local obs=card("OBSERVAÇÃO","eye",12,390,247,100)
local auto=card("AUTOMÁTICO","bolt",271,112,277,168)
local farm=card("FARM OBSERVATION","target",271,292,277,156)
-- [ObsPatch v1] 3 seletores (sem "Delay do click"), no espacamento do layout original
local OPT_H=33
local function options(title,values,selected,index)
    local base=61+(index-1)*70
    txt(cfg,title,14,base,217,16,12,soft)
    local y=base+21
    shadow(cfg,12,y,223,OPT_H,8,1)
    local surface=box(cfg,12,y,223,OPT_H,white,7,3)
    surface.AnchorPoint=Vector2.new(.5,.5)
    surface.Position=px(123.5,y+OPT_H/2)
    grad(surface,rgb(42,35,50),rgb(30,26,38),80)
    local rim=edge(surface,rgb(216,172,236),1)
    local value=txt(surface,values[selected],12,0,184,OPT_H,13,bright,Enum.Font.GothamMedium)
    local caret=box(surface,196,(OPT_H-16)/2,16,16,nil,nil,4)
    path(caret,{3,5,8,10,13,5},2.1,bright)
    local btn=hit(surface,title,0,0,223,OPT_H)
    -- Keep one popup per selector so a reversal starts at the current height.
    local full=8+#values*30
    local clip=box(body,21,112+y+OPT_H+2,229,0,nil,nil,30)
    clip.Name="Menu_"..title
    clip.ClipsDescendants=true
    clip.Visible=false
    shadow(clip,3,3,223,full,10,1)
    local list=box(clip,3,-5,223,full,rgb(32,26,40),10,2)
    edge(list,lavender,1.25)
    local drop={button=btn,clip=clip}
    local rows={}
    local hovered=false
    local function tint()
        local hot=menu==drop or hovered
        ease(rim,{Color=hot and rose or lavender,Thickness=hot and 1.5 or 1},.14)
    end
    local function unfold(open)
        clip.Visible=true
        local duration=open and .18 or .135
        for _,row in ipairs(rows) do
            row.Active=open
            row.Selectable=open
        end
        ease(caret,{Rotation=open and 180 or 0},duration)
        ease(list,{Position=px(3,open and 3 or -5)},duration)
        ease(clip,{Size=px(229,open and full+8 or 0)},duration,function()
            if menu~=drop then clip.Visible=false end
        end,Enum.EasingStyle.Cubic)
        tint()
    end
    function drop.close() unfold(false) end
    local function mark()
        for n,row in ipairs(rows) do
            row.BackgroundTransparency=n==selected and .8 or 1
            row.Label.TextColor3=n==selected and rose or bright
        end
    end
    for n,choice in ipairs(values) do
        local row=hit(list,choice,4,4+(n-1)*33,215,32,3)
        rows[n]=row
        row.BackgroundColor3=lavender
        round(row,7)
        txt(row,choice,10,0,194,32,13,bright,Enum.Font.GothamMedium).Name="Label"
        row.MouseEnter:Connect(function() ease(row,{BackgroundTransparency=.74},.1) end)
        row.MouseLeave:Connect(function() ease(row,{BackgroundTransparency=(n==selected and .8 or 1)},.1) end)
        row.Activated:Connect(function()
            if menu~=drop or minimized or hidden or folding then return end
            selected=n
            value.Text=choice
            mark()
            value.TextTransparency=.55
            value.Position=px(18,0)
            ease(value,{TextTransparency=0,Position=px(13,0)},.18)
            dismiss()
            if typeof(_NekoOnOption) == "function" then
                _NekoOnOption(title, choice, selected)
            end
        end)
    end
    mark()
    btn.MouseEnter:Connect(function() hovered=true;tint() end)
    btn.MouseLeave:Connect(function() hovered=false;tint() end)
    btn.Activated:Connect(function()
        if minimized or folding or hidden or closing then return end
        press(surface,.983)
        local opening=menu~=drop
        dismiss()
        if opening then
            menu=drop
            unfold(true)
        end
    end)
end
do
    local weapons = {"Melee", "Sword"}
    local speeds = {"200 studs/s","250 studs/s","300 studs/s","350 studs/s"}
    local teams = {"Piratas","Marines"}
    if Settings.weapon == "Blox Fruit" then Settings.weapon = "Melee" end
    local wi = table.find(weapons, Settings.weapon) or 1
    local si = 2
    for i,s in ipairs({200,250,300,350}) do
        if Settings.speed == s then si = i break end
    end
    local ti = (Settings.team == "Pirate" or Settings.team == "Piratas") and 1 or 2
    options("Arma", weapons, wi, 1)
    options("Velocidade do tween", speeds, si, 2)
    options("Time", teams, ti, 3)
end
local function toggle(p,title,y,h,enabled,last)
    local row=hit(p,title,10,y,257,h,5)
    local caption=txt(row,title,4,0,183,h,13,bright,Enum.Font.GothamBold)
    caption.TextWrapped=true
    if not last then box(row,3,h-1,251,1,rgb(93,74,105),nil,1,.15) end
    local t=math.floor((h-25)/2)
    box(row,194,t+2,62,25,ink,13,2,.2)
    local aura=box(row,191,t-2,68,30,lavender,15,3,.9)
    local pill=box(row,194,t,62,25,white,13,4)
    pill.AnchorPoint=Vector2.new(.5,.5)
    pill.Position=px(225,t+12.5)
    grad(pill,white,rgb(217,202,240),70)
    local outline=edge(pill,white,1,.82)
    local yes=txt(pill,"ON",5,0,30,25,11,white,Enum.Font.GothamBlack,3,Enum.TextXAlignment.Center)
    local no=txt(pill,"OFF",25,0,30,25,11,rgb(236,230,247),Enum.Font.GothamBlack,3,Enum.TextXAlignment.Center)
    local knob=dot(pill,12.5,12.5,19,white,5)
    grad(knob,white,rgb(228,216,240),68)
    local function render(first)
        local duration=first and 0 or .18
        ease(yes,{TextTransparency=enabled and 0 or 1},first and 0 or .13)
        ease(no,{TextTransparency=enabled and 1 or 0},first and 0 or .13)
        ease(pill,{BackgroundColor3=enabled and rgb(203,143,244) or rgb(86,82,98)},duration)
        ease(knob,{Position=px(enabled and 40 or 3,3),BackgroundColor3=enabled and white or rgb(214,207,222)},duration,nil,Enum.EasingStyle.Cubic)
        ease(aura,{BackgroundTransparency=enabled and .88 or 1},duration)
    end
    row.Activated:Connect(function()
        if folding or minimized or hidden or closing then return end
        dismiss()
        enabled=not enabled
        press(pill,.91)
        render(false)
        if typeof(_NekoOnToggle) == "function" then
            _NekoOnToggle(title, enabled)
        end
    end)
    row.MouseEnter:Connect(function() ease(outline,{Transparency=.37});ease(caption,{TextColor3=rose}) end)
    row.MouseLeave:Connect(function() ease(outline,{Transparency=.82});ease(caption,{TextColor3=bright}) end)
    render(true)
end
toggle(auto,"Entrar automaticamente",38,40,Settings.autoTeam == true)
toggle(auto,"Auto Buso Haki",78,40,Settings.buso == true)
toggle(auto,"Iniciar minimizado",118,40,Settings.startMinimized == true,true)
toggle(farm,"Auto UP Observation V2",38,38,Settings.v2 == true)
toggle(farm,"Farm Observation",76,38,Settings.farm == true)
toggle(farm,"Hop Server",114,38,Settings.hop == true,true)
txt(obs,"tempo",14,40,70,18,12,soft,Enum.Font.GothamMedium)
timeLabel = txt(obs,formatClock(clockNow()),90,38,140,22,16,rose,Enum.Font.GothamBlack)
timeLabel.TextXAlignment = Enum.TextXAlignment.Right
local track=box(obs,13,66,221,10,white,5,2)
grad(track,rgb(38,32,48),rgb(61,51,71))
edge(track,rgb(158,122,183))
local progressFill=box(track,0,0,0,10,rose,5,3)
local function paintKenBar()
    local ken = kenState.value or 0
    local ratio = math.clamp(ken / 5000, 0, 1)
    progressFill.Size = UDim2.fromOffset(math.floor(221 * ratio), 11)
    if kenLabel then
        kenLabel.Text = string.format("%d / 5000", ken)
        if kenState.v2Done then
            kenLabel.TextColor3 = rgb(120, 220, 150)
        elseif ken >= 5000 then
            kenLabel.TextColor3 = gold
        else
            kenLabel.TextColor3 = bright
        end
    end
    if timeLabel and timeLabel.Parent then
        timeLabel.Text = formatClock(clockNow())
    end
end
updateKenLabel = paintKenBar
eye(obs,25,86)
kenLabel = txt(obs,"0 / 5000",44,78,185,22,12)
local badge=box(body,354,462,111,22,white,11,3)
grad(badge,rgb(61,49,73),rgb(36,30,44))
edge(badge,rgb(129,102,149))
txt(badge,"ZzkHub",0,0,111,22,12,soft,Enum.Font.GothamMedium,3,Enum.TextXAlignment.Center)
paw(body,327,473,-16);paw(body,491,473,16)
line(body,280,473,306,473,1.5,rgb(154,115,179))
line(body,512,473,539,473,1.5,rgb(154,115,179))
local footer=box(body,1,510,558,49,white,15,4)
grad(footer,rgb(51,42,61),rgb(27,24,35),65)
grad(edge(footer,white,1.5),rgb(132,91,166),lavender,20)
dot(footer,26,25,15,rgb(135,118,151))
statusLabel = txt(footer,"Parado",44,0,250,49,15)
local keycap=box(footer,453,12,29,25,rgb(46,37,58),7,2)
edge(keycap,lavender,1.4)
txt(keycap,Input.KeyboardEnabled and "G" or "-",0,0,29,25,14,bright,Enum.Font.GothamBlack,3,Enum.TextXAlignment.Center)
txt(footer,Input.KeyboardEnabled and "Ocultar" or "Reduzir",490,0,65,49,13,soft)
local function visibility()
    reveal(hidden)
end
local hideButton=hit(footer,"Ocultar",443,4,112,41)
hideButton.Activated:Connect(function()
    visibility()
end)
local handle=hit(header,"Arrastar",0,0,461,102,9)
handle.InputBegan:Connect(function(input)
    local mouse=input.UserInputType==Enum.UserInputType.MouseButton1
    if not hidden and (mouse or input.UserInputType==Enum.UserInputType.Touch) then
        dismiss()
        dragging={pointer=input,mouse=mouse,start=input.Position,x=root.Position.X.Offset,y=root.Position.Y.Offset}
    end
end)
listen(Input.InputChanged,function(input)
    local d=dragging
    if d and ((d.mouse and input.UserInputType==Enum.UserInputType.MouseMovement) or input==d.pointer) then
        local delta=input.Position-d.start
        move(Vector2.new(d.x+delta.X,d.y+delta.Y))
    end
end)
listen(Input.InputEnded,function(input) if dragging and input==dragging.pointer then dragging=nil end end)
listen(Input.InputBegan,function(input,used)
    if menu and (input.UserInputType==Enum.UserInputType.Touch or input.UserInputType==Enum.UserInputType.MouseButton1) then
        local inside=false
        for _,obj in ipairs(playerGui:GetGuiObjectsAtPosition(input.Position.X,input.Position.Y)) do
            if obj==menu.button or obj==menu.clip or obj:IsDescendantOf(menu.clip) then
                inside=true
                break
            end
        end
        if not inside then dismiss() end
    end
    if used or Input:GetFocusedTextBox() then return end
    if input.KeyCode==Enum.KeyCode.G then visibility() end
    if input.KeyCode==Enum.KeyCode.Escape then dismiss() end
end)
area:GetPropertyChangedSignal("AbsoluteSize"):Connect(dismiss)

-- Built-in artwork. RGBA is packaged at HUD resolution, no external requests.
if MASCOT_IMAGE == "" then
    -- Decode a display-sized version once. No permission prompts or HTTP requests.
    local function unpackRGBA(s)
        local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        local map = {}
        for i=1,#alphabet do map[string.byte(alphabet,i)] = i-1 end
        local out = buffer.create(184 * 160 * 4)
        local at = 0
        for i=1,#s,4 do
            local a,b,c,d = string.byte(s,i,i+3)
            local n = map[a]*262144 + map[b]*4096 + (map[c] or 0)*64 + (map[d] or 0)
            buffer.writeu8(out, at, bit32.rshift(n,16))
            if c~=61 then buffer.writeu8(out, at+1, bit32.band(bit32.rshift(n,8),255)) end
            if d~=61 then buffer.writeu8(out, at+2, bit32.band(n,255)) end
            at+=3
        end
        return out
    end
    local function artwork()
        return table.concat({
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVi8/AD0RJQBAFigTQRQoXkEVKHRAFyovYV5jAEYhMgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAUy08ADIEGQA/FCcqPRAksEISJvRFFCj5PhEk0EAVJzg3DB8AWjJAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAATCU2ADEBEwBBFyk6PxEkzVIgNf+ce4j9sJKe/F8vQ/9DEibHRBssJD8TJQCvr6oAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASiQzADYBGQBBFSk9QREl1F0rP/++o638+/L0/f7z9v3Ms7z9XSo//kITJ6VLIzQNSSAxAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASSQ2ADkDFgBAFSc+QxAl1Wo3Sv7OuMD8/e/y/fDZ3v303uP9/fDz/cCjrv1XIzj4QxUocXltbABSKDgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAUio7ADcFGwBCFik5QhAl1Gs4TP7Wv8f8/vDz/efM0v2eY3X9wJKf/fni5/377/L8rYuX/k0aLuVDGCtAPxImAFszQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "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",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFcuPwBGFisASh0wQk0YLeKXbn7+9OTp/Prl6f375en9zKOv/cRvhP37mqz9/Jus/fycrP38nK39/J2u/fydrv38na79/J2u/LNgdv3JpLD999/j/fTc4Pz02+D99+Pn/ezc4f12SFv5RBYpbBoAAABfO0kAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAKyfowBEFCgASR0wJUoVKsmFV2n/7dzh/fvm6v375en948TM/bdrf/3zlKf9/Jyt/fycrf38na39/J2u/fydrv38na79/J2u/f6esPzSeo79r3+P/fbd4v303OD99Nzg/fTc4P366Ov8xqy2/1MhN9RBFSkiRhktAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABJIDIASSM0FkYUKbFyP1P+4c7V/fzo7P365Oj989vg/bd6i/3jhpn9/Z2u/fycrf38na79/J2u/fydrv38na79/J2u/fycrf39na797I+i/KNmefzs0dj99dzh/fTc4P303OD99dzh/fXk6P2RaHj9RRInj1s7SQRWLkAA/wAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABIHS8ASyU1BEITJ4ldKj/9z7a//fzr7/364+f9++Xp/cqdqv3Lcoj9/Jut/fybrP38m6z9/J2t/fyerv38na79/J6u/fydrv38nK39/Jus/fqZq/2rYnb92bnC/fbe4/302+D99Nvg/fTb3/324OT928fN/WIyRuxEFSlFPxAlAIhQXgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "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",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABePEwANgMZAEAUKFdUITbxya+4/fzs8P334OX99+Hm/fji5v354+f9ypGf/d+Dlv3+oLD9/J6v/fyerv3Td4n9zJSf/fjl5/386+z9/Ovs/fzr7P386+z9/Ozt/fTd4P3qytH98tvf/fnq7P387/D9/PDx/f3v8f387vD99unr/N3CyP29j5z9y5+q/O7T2f303uL989vg/fPb4P3z2+D989zg/evQ1/24jpv9Uh0z8EITJks+DiIAi1xlAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAARxwvAEgeMR9GEyjLlnB//vjr7vz44uf99+Hk/ffh5f354+f96s3T/cNzhf33m6v9/KCv/f2hsf3ukqP9u2x+/eXEy/376ev9/Ovs/fzr7P386+z9/Ovs/fzr7f3z29799N3h/fzs7f386+z9/Ovs/fzr7P386+z9/Ovs/fzs7fz97u/9+Ojq/di3v/zAjpz95sjP/fTc4P3z29/989vg/fPb4P3v1Nr92La//H5MX/9DESawTCQ0C0whMgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASyI0AFQ3RQJBEieHZzZK/eLQ1vz66Oz99+Hl/ffh5f334ub9+eTo/dGgrP3Xf5H9/aSy/fyisf38o7L9zneJ/cyWof3v1dr9++vs/fzr7P387O39/Ovt/fzs7f386+z9+eXn/fvq7P386+z9/Ovs/fzr7f386+39/Ozt/fvr7P386+z9/Ovs/fzt7vz97u781a+4/cSUoP303eH989vg/fPb3/3z2t/98tne/eG/yPyziZf9Thsw8kMWJ0xAEiQAekxaAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAeVhnADwQJABAFik7SRct5rKUoP777O/89+Hl/ffh5f334eb9+OLm/fLa3/3EfY398Zmo/fyls/38pLP975en/bxxgv3ivcX98tnd/fzr7P386+z9/Ozt/fzs7f387O39/Ozt/fzs7f386+z9/Ovs/fzs7P387O39/Ozt/fzs7f386+z9/Ovs/fzr7Pz76+z99d7h/c2eqf3MoKv99d7j/fTb4P3z29/989vg/fTc4P3iwsr91K+5/HRDVv9BESWsTCQzCksgMQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEsjNQBKJjgKQRInqnpNX//v4OT9",
            "+OTo/fbg5f334eb9+OLm/fnj6P3gusP9znmL/fuks/38prT9/ai2/dV/kf3Hj5v96cnP/fTd4P386+z8/Ovs/fzr7f387O38/Ozt/fzs7f387O39/Ovs/fzs7f387O39/Ozt/fzr7P386+z9/Ovs/fzr7P376uv889ve/efGzf26gpD94cHI/fXd4f302+D99Nvg/fTc4P303OH948TM/dq1v/2sgI79TBku8UgbLUxCFCYAbkhYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAoZaYAKOYmgBlT1QASzo/AE07QAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAF46SgA4Ch4APxQnUVEeM/HGrbb9++ru/fbf5P334eX99+Hm/fji5v334ub9ypGe/eSJm/39pLP9",
            "/Ke1/fmmtP3DcoP927G6/enJz/324eP9/Ovs/fzr7P386+38/Ozt/fzs7f387O39/Ozt/fzr7P387O39/Ozt/fzs7f386+z9++vs/fzs7P376er98dfb/erK0P3SqbP9s3uK/ezQ1v303OH99Nvf/fTb4P303OD99N3h/ebHzv3Ys739z6ez/Gw5TP9CEyarSiQ0CksiMwD8//8AZEhTAlQrPQdIGzAMPxMoDz4SJhBAFCYPTCIzC106SAWchIoAhWhxAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAADg3doAEQAAAHRVYAJaM0MITiQ3EkkeMB9GGi0vRRcsPkUXK09EFSleQRMncUESJoVDEyiVQhImnkIUKIhAFSg3RiUxAEMbKwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABJHTIASR8zEkEPJb+FW2z/9Obq/Pfh5f324OT99+Hl/ffh5f334ub979Ta/cN5if31nKz9/KSy/f2mtP3tmaj9wHmI/ebDyv3qytD9+OXn/fzs7f386+z9",
            "/Ovs/fzr7f387O39/Ovt/fzs7f386+z9/Ovs/fzr7P387Oz9/Ovs/fzs7f355+j979TY/enIzv3mwsn9v4qZ/bB4h/24hJL9z6iy/fHX3Pz029/89Nvf/fTd4f3oy9L92rW//d26w/2dcID9QhEl8UMUJ4A8DiFsQBImjEsZLqRRHjO0VCI3wVQkOchVJjrKVCQ4yFQiN75NGy+tRRMnkkMSJWVGFyoyUCU2CEMXKACdbYMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB2VmIAiG52AFUsPQZKHTERQxYqIUQVKjhDEydRQhImbUISJ4ZDEyegRhUquEkYLcxNHTHd",
            "VCM46lwrQPJhMkb4ZjdL+2k8UP5wQ1b/ckZZ/2s/Uv9SHzb/QBIm2T0UJSw8EyQAMAAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABmQFQAPQkfAEMTKF1XITf2zbS+/fnn6/323+P99uDk/ffh5P334eX9+OPn/d24wP3Ne4v9/ai2/fyms/37obH92oCS/cOEk/3pyM/968zS/frn6f386+39/Ovs/fzr7f387O39/Ovs/fzr7P386+z9/Ovs/fzr7P386+39",
            "/Ozs/fzr7P334uT97dDV/erK0f3qy9H958bN/ebDy/3oxs793rrC/bB9jPy+lKH99d3i/fbd4v3z2+D92rrD/bmNnP2hcYL9fk1h/Go4Tf1/UmP7j2t5/aWHlP67oKv/x7C5/9C8w//Xw8r/2sfN/9fDyv/PusL/wKWv/6SBj/9/U2P7XSg86EcUKahEFipDUis7BUwhMwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADy6+kAOQwhAHRSXQFNJTgLRBovG0QXLDRCFChSRBModEYTKZRGFCqxSRctylEgNN1cLEDuajxP+HhOX/2GX2/+lXSC/6iLlv+5n6n/x7K6/tTByf7gztT959fc/evd4f3u4ub98ujr/fXr7v3w4eX9",
            "pIWS/UMUKPtBEyZbQBIlABAIEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASB0yAEYeMhNEESfBi2Bw//Tk6Pz24OX99uDk/fbg5P334eX99uHl/fjj5/3LmKP90naJ/duElf3Ofo39xnmJ/bVoef3Jkp796cfO/evM0v366Or9/Ovs/Pzr7P386+z8/Ovs/Pzr7P386+z9/Ovs/fzs7f386+z9/Ovs/fzs7f345ef99N3g/fXf4v334+X9+OXn/fPf4v3rztT9",
            "6cfO/erL0f3gv8f8nGh6/dOyu/3Ho6/9oHOE/IhZbP2VaHr9tZSh/dG8xP3p2t/99urt/fzx8/z+9ff8/vT3/f7z9v3+8/X9/vP1/f7z9f3+8vT9/vL0/f7v8vz96+/89eDl/Ne3wf2TZnf/WCI47EsXLYpSJTgWSRkvAHlPWAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIFbZwDkx8UAVS1ABUseMxZKGy80RhcqWUMUKIBDEiifQxMpvkwbMdhWJzzsZTlM+HpRYv6Ra3v/qImW/76lr//RvcX+4tHW/e3g5P316ez9+u3w/fzw8v398fT9/fDz/fzu8f387O/9++rt/fro7P366Oz9++nt/fPg5P3TsLn90KSw/cyst/1NHDD5RBQoVkYTKAAODAwAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAakdXADwNIgBCFSlbUh8198y0vf355+r99uDk/ffh5f334eX99+Hl/fbh5f303eL9tXGB/bdsfv3Tpa/96MvQ/e/Z3f3t19v97NLW/ezO0/3rzdL9++nq/fvr7P386+z9/Ovs/fzr7P386+z9/Ovs/fzr7f387O39++vs/fzr7P386+39++vs/fzr7f387O39/Ovs/fzq7P386+39+ejq/e/W2/3fvMX9wpqn/IhPZf2JV2z9pX2O/cituPzl1Nn9",
            "+Ons/f3v8v3+7vH9/eru/fvn6/375ur9+uTp/frj6P364+f9+uLn/fri5/364uf9+uLn/fri5/374ub9+uHm/frg5v384Ob9+N7k/cmnsv5zPVL8SBUqskYZLCRFFCkAVDA9AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAqpSeAA0AAABcNkcESB0wE0IVKTFDFClcRRIoh0cTKa1NGjDQWSc762Y3S/l6UWL+km99/6yRnf/Hsbn+28vR/ezg5P327e/9/PL0/f7y9f398PL9/O3w/frp7P345en99+Pn/ffh5v334eX99+Hl/ffh5f334eX99+Dl/ffh5v344+f99uDl/dW1vv2qbn/9pFBm/dOmsP3Nr7n9Thsx9EQVKEZJFSoABwYGAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEsfNABKIDUNQxEnuYNXaf/z4uf89+Hm/ffh5f334eX99+Hl/ffh5f334ub96szS/a1bbv3OmqX9/u/x/f3t7v397e79/e3v/f3s7v365+n99eDj/fvp6/376+z9/Ovs/fzr7P386+z9/Ovs/fzr7P387O39/Ozt/fvr7P386+z9/Ovt/fzr7f386+39/Ovs/fzr7f3+7/D9+Obp/d3Fy/20kJ39lWN2/Z5xhP3Kqrb86tXb/frm6/3+6Oz9/eTo/fvg5f363+T9+t/k/fvf5P374OX9++Dk/frf5P363+T9",
            "+t/k/frf5P363+T9+t/k/frg5P364OX9+t7j/frV3P360dn9+t7k/fri5v384uj84b/J/YNSZ/5MGC7CUyA1L0ALIgB5R1QAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAd2FsADQAGABOJjgFSx8yHUUZLEhCEyd4RhMpqksZLs5YKDzpbUBU+ohgcf6lhJH/wqmy/trHzf3r3eL99+zv/fzy9P3+8/X9/fHz/fzt8P366u39+OXp/ffi5v324OT99t/j/fbf4/323+P99t/j/fbf4/323+T99uDk/ffg5f334eX99+Hl/ffi5v355en96dDX/beJl/2rWnD92myD/ddrgv3dr7n9x6ey/UwZL+tFFyszRxcsAAUFBQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAG5IWwBCEicARBUrSlAcM/LEqLL9+eXp/fbg5f334eX99+Hl/ffh5f324eX9+OPn/du0vf3KbYD9xnaG/e3S1v397O39++vs/fzr7P376uz9/Ovs/fzr7f386+z9/Ovs/fzr7f387O39/Ozt/fzr7f386+z9/Ovs/fzr7P386+39/Ovs/fzr7P386+39/e3u/f7v8P3y4eP9zLC5/Z90hf2VZHj9uI+d/ePHz/343uT9/eLn/fzh5v374OX9++Dl/fvg5P374OX9++Dl/fvg5f374OX9++Dl/fvg5f364OX8++Dl/Prf5P363+T9+uDl/fvh5v373OL9+8XQ/funuP37kqf9",
            "+42j/fyuvf361t39+d3k/fve5P3szdb9lWR3/1MaMslPIDM8TSEyIFEgMyFWIzcTWS0/BE8OJwCChIYAAAAAAAAAAAAAAAAAAAAAAE8pOgBWOEUATSE0EUMXKzs+DyVzQxEnrEwbL9hdL0L0eE9g/px6iP/Ap7D+3MvR/u/j5/368PL9/vX2/f719/398vP9++3w/fjn6/z34+f99uDl/fbg5P324OT89t/k/fXf4/313+P99uDk/fbf5P323+P99t/k/fbg5P324OT99uDk/ffg5f334OX99uDl/fji5v324eX9zq23/aRkd/3IaX799IWZ/fuGnP3ccYj93665/buXpP5IFSvfRxkrIUgZLAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABPJTgATSo7BUERJaN3Slz/7drg/ffg5f324OT99+Hl/fbg5P324eX99uHl/ffj5/3LmqX923WL/dp2iv3EiZX99d7h/fvq6/376uz9++rs/fzr7P386+z9/Ovs/fzr7P386+z9/Ozt/fzs7f387O39/Ovs/fzr7P386+z9/Ovs/fzr7P387O39/e3u/e3b3v3BoKv9m2x+/aJ0hv3NqbX98dbc/f3i5/384eb9+9/k/fvf5f374OX9++Dl/fvg5f374OX9++Dl/fvg5f374OX9++Dl/fvg5P374OX8++Dl/fvg5f363+T9+uDl/fvb4f37wc39/J6x/fyLofz8hp38/IWd/fyFnP38h539/Jqu/frN1/363+T9++Hm/fDY3v2TZXf9",
            "UBsy6FIgNd5bJDreVR40zUUTKKhIFytpUiM2JVcyPwJVLDwA////AEwhNBJKHjJIRxcsiEcUKsVSIDbub0FW/Zlzg//CqLH+4c/V/fTn6v388PL9/fHz/fzw8v367O/9+ent/fjn6v335Of99uHl/fXf4/313uP99d7j/fbf4/323+P99uDk/Pbf5P323+P99uDk/fbg5P324OT99t/k/fbf5P324OT99+Dl/fbg5P324OX99uDl/fjj5/3r1Nn9tIaU/apZb/3jeY79+4qd/fqKnP36jaD933+T/eSyvf2thpX/RBInzUkcLBNLHC4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAICAgAQBYqAEEZLDNGFCnms5Ke/vnl6f323+T99uDk/fbg5P324OT99uDk/fbg5P314OT9v4SS/eV+k/3xi579tVxu/c2Ypf303N/9++nq/fzq7P386+z9/Ovt/fzr7P386+z9/Ovs/ffk5v335Ob9+ujp/fvq6/386+z9/Ovs/f3s7f397u/97Nfb/bqVov2TY3b9q4GR/dy+yP343uT9/eLn/fzh5v374OX9+9/l/fvf5P374OX9++Dl/fvg5P373+T8+9/k/Pvf5P374OX9++Dl/fvf5P374OX9++Dl/Pvg5f374ub9++Dl/fvH0vz8nrL9/Ief/f2Fnf39h578/Iee/PyGnf38hZ39/Iad/fyEnP38lqv9+s/Y/fnh5v374OX87dDX/cWir/7Nr7r+07S+/sSdq/6jd4f/e0db+1IeMtxEEiaF",
            "TBkvQEYVK3NCEyjEUh008249Uv6dc4P+zKy3/evU2v334+f9+ebp/fjj5/324eX99uDk/fXg5P313+T99d/j/fXf4/313+P99t/j/fXf4/313uP99d/j/fbf4/323+T89t/j/Pbf5P323+T99t/j/fbf5P324OT99uDk/fbf5P323+P99uDk/ffg5f334OT99+Hl/ffi5/3bvsf9pWp9/cJlev31hpr9/Iqe/fqInP36iZ39/Jqr/eCImf3nuMP9oXaH/0IRJbZLIS8HTiAyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVzJDAAAAAAA+EiaEYTJF/uLL0fz34eX99t/j/fbg5P324OP99uDj/fXg5P324OT98trf/bt4h/3WdIj9wGx//c2ZpP3qzdL9+OTm/fvp6/386+z9/Ovt/fzr7P386+z9/Ovs/fro6f3sz9T96crQ/evN0v3t0tb98tre/fjk5v3t2Nz9vJqm/Zhne/2thZX94MbO/fvj5/384uf9++Dl/fvg5f374OX9++Dl/fvg5f373+T9+9/k/fvf5P373+T8+t/k/fvf5P373+T9+9/k/fvg5f373+T9+9/k/frg5fz74eb9+9Tc/fyuvf39jaP8/Iae/fyGnv38hp79/Yee/PyGnfz9hZ39/Yad/fyFnf38hJz9/IWc/fuZrf360tv9+t7k/fvf5P395en9/OXp/fzh5/384OX9++Dl/fDQ2P3Fnqz+iFhr/FghOPFQGjH7ek1f/ryXpP3nztX99+Dl/ffh5f313+P9",
            "9d7i/fXf4/313+P99d/j/fXf4/313+P99d/j/fbf4/323+T99t/k/fbf4/313+P99d7j/fbf4/323+P99t/j/fbf4/313+P99t/j/fbf4/323+P99t/j/fbf4/323+T99uDk/ffg5f334OX9+OHm/fbf5P3Hoa39pFtx/dpzif38i579+4ue/fuKnv36iZz9+pCj/f2isv3ehpf96b/J/ZNmd/9CECSfaUxNAV0rPAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEcdMABFHS8Y",
            "QBAlz5VtfP/24eX99t/j/fbf4/324OT99uDk/fbf4/313+P99+Hl/e3R1/2kXW/9t3iI/ebJz/387O39/e3u/fzr7f386+z9/Ovs/fzr7P386+39/Ovs/fzr7P334uX96cnP/enJzv3oyM796MfN/eC/x/25jpz9j15x/amDk/3jztX9/Ojs/fzj5/374OX9++Dl/fvh5f374eX9++Hm/fvg5f374OX9++Dl/fvg5P373+T9+t/k/Prf5P363+T9+9/k/Pvg5fz74OX8+9/l/Pvg5f373uP9/L3L/PySp/z8hZ38/Yee/P2In/38h579/Iad/f2Gnf38hJz9/ISc/f2FnP38hJz9/ISc/fyEnP38gpv9+6K1/fra4f364OX9+d/k/fre5P353eP9+uDl/frh5f363uT9/N/l/fTa4f3GorD9g1Bl/aByhf3qztX9+eHl/fbf4/323+P99t/k/fbg5P323+T99d/j/fXf5P314OT99eDj/fbf4/323+T9",
            "9t/j/fXf4/313+P99d/j/fXf4/313+P99t/j/fbf4/323+P99d/j/fbf5P323+T99t/k/fbf4/323+P99t/k/fbg5P334OX9+OLm/e/Y3f22iZf9rFlv/ep9kv38i579+4yf/fuMn/37i579+42f/fucrf38orL93YSW/enBy/2CUmT/QhAkhTIAFAB9S1UAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGFIUgA9DyMAPxMmUVAeM/XLrLb9+OLm/fbf4/323+P99t/k/fbg5P324OT9",
            "9uDk/fPd4v3DlaL9u4qX/fHd3/397O39/Ovs/fzr7P386+39/Ovs/fzr7f386+39/Ovt/fzr7f386+z989vf/enIz/3qy9D958fN/cabp/2XYnb9oHaH/drFzf377fD9/efr/fvh5v374OX9++Dl/fvh5f374eX9++Dl/fvg5f374OX9++Dl/fvg5f374OX9++Dl/fvf5P373+T9+t/k/Prf5Pz64OX9+uDl/fvi5v371Nz8+6e5/fyGnv38gpv9/IOc/fyFnf39hp39/Yee/PyJn/39jKH9/Iyi/fyMov38i6H9/Iee/fyFnP38gZr9/IKa/fyIn/37uMX9+t3j/fnd4/353uT9+tvh/frJ0/37vcr9+8vV/frc4v363+T9++Po/evO1v2tf5H9j1pw/dCsuP334eX99+Hl/fbg5P324OT99uDk/fbf4/324OT99uDk/fbg4/323+P99t/j/fXf4/313+P99d/j/fXf4/313+P99t7j/fbf5P323+T9",
            "9t/k/fXf4/313+P99t/j/fbf5P323+P99d/j/fbg5P334OX9+OPn/ejO1f2oc4T9t1xy/fSDmP38iZ39+oud/fuNn/37jZ/9+4ye/fuYqP38o7L9+6Gx/duDlf3lv8n9cT5T/UQRJmdCDyQAg0NEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABMJTUASiw5BD8QJaJ0RFj/7dXb/ffg5P323+P99uDk/fbf5P324OT99uHl/fXg5P3DmKX9uoyZ/fbi5f397e79++vs/fzr7P386+z9",
            "/Ovs/fzr7P386+z9/Ovs/fzr7P386+z9++rr/e7S1/3pyc/91rC6/Z9tf/2WZXn90bfB/fnu8f3+7vH9++Po/fvh5f374eX9++Hl/fvh5f374eX9++Dl/fvg5f374OX9++Hm/fvh5v374OX9++Dl/frg5f374OX9+t/k/Prf5P363+T8+uDl/fvh5v37ydP9/Jar/PyCmv38gpv9/ISc/PyNpP38m6/9+6y8/fu7yP37x9H8+8/X/fvR2f360dn9+s/Y/frK1P36vsv9+q+9/fuarP38iaD9+4qi/frH0/353uT9+tbc/fqnuP37h5/9/IOc/fyMov37s8H9+trg/fng5f363+T9+Nzi/c2mtP2SW3P9vpWk/fTf4/334eX99uDk/fbg5P323+P99uDk/fbg5P323+P99d/j/fXe4/313uP99d/j/fXe4v313uL99d7i/fbf4/323+P99d/j/fbf4/313+T99t/k/fbg5P323+T99t/k/fbg5P324OT9",
            "+OPm/eHFzP2man39yGZ8/fiGmv37iJz9+omc/fqLnv36jZ/9+4yf/fuTpf38o7L9/KWz/fqgsP3ah5j93rrE/WMuRPdFEydNRBQoALYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQRYpAD8WKSdFEijeqYGP/vji5/323+T99uDk/fbg5P324OT99uDk/ffi5v3MprD9tYiV/fTi5f386+39++rs/fzr7P386+z9/Ovt/fzr7f376+z9++rs/fvq6/376+z9/Ozt/fnm6P3kxcz9",
            "tYeV/Y9Zbv24l6T98ePn/f7z9f386e39++Lm/fvh5f374eX9++Hl/fvh5f374eX9++Dl/fvg5f374OX9++Dl/fvh5v374eb9++Hl/fvg5f374OX9++Dl/frf5f363+X9+uDl/Pvf5P38vMn9/Iuj/fyBmvz8iqH9/KCy/fu6x/z70dn9+tzi/frg5f364OX9+uDl/Prh5f364eX9+uDl/frg5f364eb9+uHm/frg5f362uD9+sbQ/fupuf37rbz9+s/Z/fucr/38gZn9/IOb/f2Fnf38hJv9/IOb/fugtP3609v9+d7k/fnd4/374OX95MXO/Z5pf/2sgJL979je/ffh5f323+T99t/j/fbf5P323+T99d/j/fXe4/313uL99d7i/fXe4v313uL99d7i/fXd4v313uP99d7j/fXf4/323+P99d/j/fbg5P324OT99uDk/fbg5P324OT99+Lm/di5wv2iYHT91nCF/fuJnf36iZz9+oqd/fqKnf36i579",
            "+oyf/fuPov37obL9/Ka1/fyntf34n6/9246e/dGuuf5VHzbsRhcqNEcYLACbJSUAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAZ0BSADQBFwBBEydvVyQ4+9e5wvz44ub99uDk/fbh5f324eX99uDk/fji5v3cvcb9qHSE/e3Z3P397+/9++vs/fnl5/355uf9++vs/fzs7f387O39++rr/fnl5/376uv9/Ovt/f3u7/3cwMj9lmN2/Z1xg/3hzdT9/fT2/f3x8/375ur9++Dl/fvh5f374eb9",
            "++Hl/fvh5f374eb9++Hl/fvg5f374OX9++Hl/fvh5f374eb9++Dl/fvg5f374OX9++Dl/Pvg5f364OX9+uHm/frb4fz7rb38/IWd/f2Mo/38q7z9+8rU/frc4v364OX9+uDl/frf5P363+T9+t/k/frf5P363+T9+t/k/frg5f364OX9+uDl/frf5P353uT9+d/k/frf5f364eX9+tTb/fq+zf37nbL9+5eq/PyNofz8hZz8/IKa/fyCmv38gZn9/J2w/fvT2/354OX9+d3i/fvf5P3u0dj9p3aK/aNyhv3r09n9+eTn/ffg5P324OT99t/j/fXf4/313uP99d7j/fXe4/313uL99d7j/fXe4v313eL99d7j/fXf4/314OT99d/j/fXf4/323+T99uDk/fbg5P324OT99+Lm/dGxu/2eWm793HWJ/fyKnv36ip39+oqd/fqLnv36i579+oyf/fqNn/37nKz9/Ka1/fyntf38p7X99Jur/d+Zqf3BnKn+",
            "Txgv2k4fMR1RITQA/wAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAE8jNgBOJTYKQhAlt3tLXf/w2N789uDk/fbg5P324OT99uDk/fbh5f3w2N39rnuK/dm6wv387O399uHk/fDX2/3rzdL99t/i/fzr7P387O39/Ozt/fXg4/313+L9/evs/fvq6/3Kq7X9jFpu/bubqP326+79/vT2/fzv8v375er9+9/k/fvg5f374eX9++Hl/fvh5f374eX9++Dl/fvg5f374OX9++Hl/fvh5f374eX9",
            "++Hl/fvg5f374OX9++Dl/fvg5fz64OX9+uHm/frY3/37orX8/Imh/fyquv37ztj9+t/k/frg5f363+T9+t7k/frf5P363uT8+t7j/Pre4/363uP9+t/k/fvf5P363+T9+t/k/frf5P363+T9+d7k/fnf5P354OX9+tvh/frL1P36ydP9+dfe/Pnb4f36ztb9+7bE/fybrfz8iZ79/ISa/f2Fm/38mq39+c/Y/fne4/z53OL8+t7j/fPX3v2zg5X9oGyB/evV2/365+r99+Hl/fbf4/323+P99t/j/fbf4/313+P99d7j/fXe4/313uP99d7i/fXe4v313+P99uDk/fbg5P313+P99t/j/fbg5P324OT99+Hl/c+stv2fV2z933OJ/f6Mn/37jJ/9+4uf/fuLnv36i579+oue/fqMn/37l6j9/KW0/fymtP38prT9/Ke2/e6Upf3iprP9rYOR/0oUKsRaKz0OXy1AAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABDFSkAQxcrNUUSJ+mshZP9+OLm/Pbg5P324OT99uDk/fbg5P334+f9zKSv/byQnP324OP97tHW/enIzv3oyM796szQ/fjl5/386+z9++rr/fTe4f3sztT9+efp/fTi5P2wiZb9lmZ5/drFzf398vX9/fL0/fzu8f374+j9+9/k/fvf5P373+X9++Hl/fvh5f384eX9++Hl/fvg5f374OX9++Hl/fvh5f374OX9++Dl/fvg5f374OX9++Dl/fvg5f374OX9+uHm/PrY3/z7nrL8",
            "+5Sq/fvG0f373+T9+uDl/frf5P363+T9+t7k/fre4/363+T9+t7k/fre4/363uP9+t7j/fre4/363+T9+t/k/frf5P363+T9+t/k/fnf5P363uT9+8fR/fyesf38iJ/9/Imf/fucr/z6x9H9+t/l/frg5f362+D8+sbP/Puisvz8iZ79/IGZ/fuXq/360dr9+d7k/fnd4/353uT99tvh/baImv2baYD96tLZ/fji5v323+P99d/j/fbf4/323+T99d/j/fXf4/313+P99d7j/fXe4v313uL99d/j/fbf5P313+T99d/j/fbf5P323+T99uDl/c+ps/2mWWz94XSI/fR/lP3rfJD953yQ/eZ7j/3oeY7984OY/fqLnv36kqT9+6Oy/fyms/38prT9/Ka0/fyntv3pj6H95a66/ZNjdf9HEyiii1ZiAnQ+UAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABIHS8ATik5BEMSJ4ZbJTr82rvE/Pfi5v324OT99d/j/fXf4/324OT97dTa/bB7i/3fwMf97M7T/enIzv3jvcX95sPK/erM0f345uf9++rr/fLZ3f3pyM7968zS/ebO0/2fcoP9pHmK/e7d4v3+9Pb9/PHz/fzs7/374uf9++Po/fzq7f385ur9++Dl/fvg5f374eX9/OHl/fvh5f374eX9++Hl/fvg5f374eX9++Dl/fvg5f374OX9++Hl/fvg5f374OX9++Hm/PrW3f37obT9+6m7/fvX3v364OX9+t/k/frf5P363+T9+t/k/fre5P363+T9",
            "+t/k/fre4/363+P9+t7j/fre4/363uP9+t/k/frf5P363+T9+t/k/frg5f361t79+66//fyMov38hZz9/ISc/fyEm/38hZz8/I2j/fu7yP363uT9+uDk/frh5f362+H9+8PN/fuZrPz8g5r9+52w/frV3f353eP9+N3i/fne4/332+H9tYaa/aJuhP3s09n99+Hk/fbg5P324OT99t/k/fXf5P313+P99d/j/fXf4/313uL99d7i/fXe4/313+P99d/j/fXf5Pz24OT89uDk/cqlsP2NRVv8tVht/clvgf3HeYn9xoCP/c2PnP3Xoav90pSh/dZtgv37jqH9+6Gx/funtf38prT9/Ka0/fymtf39p7b944qd/eW1wPx6R1v+QxEldSkBFwCkQVEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABQIjQAVik6CUESJn5QGjDxj1Nn/fHY3vz24OT99t/j/fXe4v313uL99uDk/du6wv2jZ3n9voqX/cKPnP28h5X9v4qY/efGzP3qyc/989nd/e7T2P3oyc/96svR/dKtt/2QXnL9tJGf/fbr7v398vT9/PDz/fzs8P374+j9++rt/fzx8/388vT9/Ojs/fvg5f374OX9++Dl/fzg5f384eX9++Pn/fvh5v364OT9++Dl/fvg5f374OX9++Dl/fvg5f374OX9+uDl/frY3/37q739+7nH/frd4/374OX9+t7k/fre4/363+T9+t/k/fne4/363uP9+t/k/frg5P363+T9+t/k/fre4/362+L9+t7j/frf5P364OX9",
            "+t/l/frg5f360dn9/J6x/fyFnP38hJv9/ISc/fyFnP38hZz9/IWc/fyEnPz8iqD8+7rH/frf5P363+T9+d/j/frg5f362N79+7G//fuInv37orT9+djg/fjd4/353OL9+t3j/ffa4P2zg5b9pXWJ/fDY3v334eX99uDk/fbg5P324OT99uDk/fXf5P313+P99d7j/fXe4/313uP99d7j/fXf4/z13+T99uHl/c2os/2VV2v9r3SE/M6dqP3eucD95sfM/e3S1/334uX9/e7v/erL0P3Xcob9/J2t/fyntf38qLX9+6e1/fymtP38p7X9+6a1/d6Gmf3es779ZzJH9kMSJkxCEygA1RsdAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABMHzMATiQ4B0QSJ39pNUn2rX2N/ruClPz23+T99t/j/fbf4/313uL99d7i/fXf4/3x2d794sPL/dSxuv3ElaL9pWd5/b2KmP3qy9H96cnQ/erK0P3ox8796cnP/cymsP2MVmv9wKKu/fvw8v398fT9/PDz/fzr7/z76Oz9/O7x/fzx9P388vT9/PHz/fzk6P374OX9++Dl/fvg5f384ub9/Ofq/fvi5/373+T9++Dk/fvf5P373uP9++Dl/fvg5f374OX9+uHl/frb4f36tMT9+8bS/frg5f363+T9+t/k/frf5P373+T9+t3i/fjZ3/342+D9+t7j/frf5P363+T9+t/k/frf5P351979+dvi/frf5P363+T9+t/k/frg5f37yNL9/JOo/f2FnP38hJz9/IKa/fyFnP38iZ/9",
            "/Iee/fyEnP38hJv9/ISb/fyKoP37ws38+uDl/Pre4/z63+T9+d/k/frf5P37xM79+5Gm/futvvz52+L8+d3i/Pnc4v363eP99Nbd/ah2i/2vgpT99N3i/fbg5P323+T99t/j/fbg5P324OT99d/j/fXf4/313+P99d/j/fXe4/313+T89uHl/c2ps/2ZX3P9zaKu/OfHzv3ox8396svQ/fTd4P366uv9++rs/fzs7f3er7j93n+S/f2otv38p7X9/Ki2/fuotf38qLX9/Ke2/fiisv3dipv9z6Wy/lgiOORHFysqSRouAPIICAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABVKDkAXTJCB0ERJ3plMUb01LC7/dWXp/zQoa39+OPn/fXf4/313uP99d7i/fXe4v313+P99d7j/fLZ3/3lxsz93rvD/bB4iP3Oo67968zS/enJz/3pyc/96svR/caeqf2IUWf9yq+5/fzy9P388PP9/PHz/fzs7/376u79/PHz/fzy9Pz88fT9/PL0/fzu8f384Ob9/N/l/fzg5f385On9/Ort/fzj6P373+T9+9/k/fvg5f362N/9+tzi/fvg5f374eX9++Hl/fvf5P37xND9+8rU/Prg5f364OX9+t/k/fvg5f363uP99tXc/fTR2f332d/9+t/k/frf5P363uT9+t/k/frg5f351t39+NPb/fre5P363+T9+t/l/frg5f36x9H9+46k/fyHn/38ma39/K29/fu6x/37w879+sjS/frG0P37ucb9/KGy/fyKoP39hZv9/JOo/fvP2P363+T9",
            "+t/j/fre4/363+T9+t/l/frP2Pz7obL9+rzJ/fnd4/353OL8+dzh/frd4/3u0Nj9nWd//b+Wpv334eX99d/j/fXf4/313+P99d/k/fXf4/313+P99d/j/fXf4/313+P99uHl/c+tt/yZYHP80Kex/enIzv3nxsz97tLW/fjj5f376uv9++rr/fvr7P376+z90JGe/euRov39qLb9/Ke1/fyotvz8qLb8/Ki2/Pyot/30m6v94Zam/biLmv9MFy3HShwvEE4eMgD/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABWJjgA",
            "dkpXAUQUKGxfKz/0zqu3/f7N2PzJdIj937rC/fjj5/323+P99d/j/fXf4/313+P99d/j/fLa3/3jwsn93La+/dq1vv2pcIL91au1/evN0v3pytD96snQ/cihrP2GUGb9y7C6/f3y9P388fP9/PHz/fzs7/376+79/PHz/fzy9P388fT8/PH0/fzy9P386e39+9/k/fzf5f385+v9/Ovu/fvj5/374OX9+9/k/fvf5P362d/9+tbd/frf5P374OX9++Hl/fvh5v370dr9+9Ha/fvg5f363+T9++Dl/frf5P331dz99M7W/fbV2/363eP9++Dl/frf5P363+T9+t/k/frf5P363eL9+MvV/fnb4f363uT9+t/k/frg5f37yNL9/Jqu/fuvvv37zNX9+tng/fre5P364eb9+uDl/frg5f364OX9+uDl/frc4v37ytP9+6Ky/fyGnP37o7T9+trh/frf5P363uP9+d7j/fre4/363uT8+tTb/futvf35ytX9",
            "+d3i/Pjc4f352+H9+97k/eXEzv2WXnb90K66/ffi5v313+P99d/j/fXf4/313+P99d/j/fXf4/313+P99uHl/dOxvP2cZXj9zqWv/ejGzP3oyM398dfb/frn6f376uv9++rr/fvq7P387O39893g/ch4if31nq79/Ke1/fyotf38p7X8/Ke2/Pyntvz9qLf87ZKj/eWjsf2baHv/RhInoVw0PAJcJzgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABiOkkAAAAAAEETJ05YJDjow6Sv/v3V3/z4l679w26D/evM0/334eX9",
            "9t/k/fXf4/313+P99t/j/fPb4P3kwsr93ba//du2v/3btb/9rHKE/dartv3qytH9687T/dCrtf2ET2X9ya24/f3y9f388PL9/PHy/fvs7/376u39/PHz/fzx8/388fP9/PHz/fzx9P388fP9++Po/fvf5P386ez9/Ozv/fvi5/374OX9++Dl/fvh5f372+H9+s/Y/fre5P374OX9++Dl/fvh5f373OL9+9Xd/fvf5P374eX9++Dk/fnY3v31y9T99MzV/fnb4P374OX9++Dl/fvg5f374OX9+t/k/frf5P374OX9+c/Y/fnS2v363+T9+t/k/frf5f371d39+73J/fvQ2P364OX9+uHl/frg5f363+T9+t/k/frg5f363+T9+t/k/frf5P363+T9+uDl/frb4P37ucX8+46k/fq3xf353uT9+t7j/Pnd4/363uP9+t3j/Pnd4/361dz9+b3K/fbR2f353OH9+dzh/fnc4v373+T91bC8/ZRddP3ixc39",
            "9+Dl/fXe4/313+P99d/j/fXf4/313+P99+Lm/di3wf2YX3P9zaOu/enKz/3pyc/989rd/fvp6v376uv9++rr/fvq7P376uz9/e3u/eK6wv3Rdor9/Ka1/fyntf38qLX9/Ki2/Pyot/z8qLb8/ai3/OaLnf3mrrv9fEhc/kMRJXM+DSMAhjVAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACnWmUAQhcpAEkdLjROGy/arYmW//zq7vz8sMD97YGb/b9xhf302N799+Dk/fbf5P323+P99d/j/fTd4v3mxc3937nC/ePCyv3btr/9",
            "3LfA/a52h/3TqLP968rR/dm0vv2PWW39wKGt/fzx9P388PP9/PHz/fvs7/365uv9/PDy/fzy9P388fP9/PHz/fzx8/388fT9/O7x/fzf5f386ez9/Ovu/fvh5v374OT9++Hl/fvh5f373+T9+s7X/fvY3/374OX9++Dl/fvg5f374OX9+9zi/frg5P364OX9+tzh/ffP2P30yNL999Pb/fvf4/374OT9++Dk/fvh5f374eb9++Hl/fvg5f364OX9+9rh/fnG0f363OL9+t/k/frf5P363+T9+9ng/frf5P364eb9+uDl/frg5P363+T9+t/k/frf5P364OT9+t/k/frg5P364OT9+t/k/frf4/363+T9+uDl/PvBzP38mq39+8/Y/frf5P363uP8+t7j/frd4/363eP8+d3j/PnW3f30xc/99tXc/fnd4v353OL9+dzh/fvf5P3AlaX9om6E/fDX3f323+T99d/j/fXe4/313+P99+Hl/d/Byv2faHv9",
            "yqCr/ejGzf3pyc/99N3g/fvp6v376er9++rr/fvq6/376uz9++rs/frp6/3MiJb95Yma/f2ntf38prX9/Ki1/fyptvz8qbf8/Km3/PultPzhh5n93a26/WItQvVDEydHRBQoAJEqLAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAARRgqAEMYKhNIFCizl2t7//bk6fz8wc79/J2w/dt4jf3EgZH9997j/fbf4/323+T99d/j/fXe4v3pytD94b3G/e7R2P3iv8j927W+/dy3wP2veIn9x5un/ePCyv2PWm79sIqZ/fvw8/398fP9",
            "/PDz/fzv8v375er9/O7y/fzy9P388fT9/fH0/fzx8/388fP9/PL0/fzr7/386e39/Oru/fvg5f373+T9++Dl/fvh5v374uf9+tPb/frN1v374eX9++Dl/fvg5f374eX9++Dl/fvg5f374OX9+dfe/fbH0P31yNL9+dng/fvh5f374OT9++Dk/fvg5f374eX9++Hl/fvg5f374OX9++Dl/frJ1P36zdb9++Dl/frf5P373+T9+uDl/frg5f364OX9+uDl/fvg5f364OX9+t/k/frf5P363+T9+t/k/frf5P363+T9+t/k/frf4/363+P9+t/k/fre5P374OX9+8XP/fu4xv363eP9+t7k/fre4/363uP9+t3i/fnd4v353eL999Xd/fHJ0/332d/9+dzi/fnb4f363OL99dfe/ad1iv25jp/99+Dl/fbe4/313uP99+Hl/ebJ0f2cYXX9pGp8/diwuf3mxMr958XN/evO0/303N/9++jq/fvq6/376uv9",
            "++rs/fzt7v3pyM79w2h8/facrf38pbT9/Ka1/fyotv38qbf9/Km2/Pyptvz2na385JCi/ciZp/5RGjHgSRouJE0cMAD/5jkAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAUCY3AFc3RQM/ECSDeUda++za3/382OD9+pmw/fqdsv3LZ3392aSw/fjg5f323uP99d/j/fbf4/3t0Nb94r7H/fDW2/3t0dj92rO+/dq0vf3duMD9wJCe/apyg/2eaXv9nW+B/fTm6v398fP9/PHz/fzx8/375ur9++rt/fzy9P388fP9/PL0/fzx8/388vT9",
            "/PL0/fzw8v397fD9/Ozv/fvh5f373+T9+9/k/fvg5f374eb9+97j/frH0v372+H9++Dl/fvg5f374OX9++Hl/fvi5v373+P9+dDY/ffF0P34z9f9+tzh/fvg5P374OX9++Dk/fvg5f374OX9++Dl/fvg5f374OX9++Dl/frZ4P34vsr9+9zh/fvg5P374OT9++Dl/fvh5f374OX9++Hl/fvg5f374OX9+uDk/fvf5P363+T9+uDk/frf5P363+T9+t/k/frf5P363+P9+t/j/frf4/363+T9+t/j/frf4/z6y9T8+9Pb/frf5P363uP9+t7j/frd4v353eL9+dzi/fnd4v300dj98crT/fnb4f352+H9+dvh/fvd4v3pyNH9l2F4/dKwu/333+T99uDl/enO1f2jbH/9pWx+/cmcqP3btL3958bM/e3Q1f3z3N/9+OTm/fvo6v376er9++rr/fvr7P376+z9zpej/cVnev32na39/aa1/fymtP38p7X9",
            "/Ke1/fyntf39qLb97ZCh/eihsP2qeor/SBIoulMkNwpZJToAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAaUNUAD0MIQBCFChHXCk969K3wP7+6u78+q/A/fu1xf3wlq39wFxy/erGzv344eX99t7j/fbf4/3w1dv947/I/fHV2/333eL95sTM/du0vv3btL7927W//dOqtf2HSl/9gUxf/ena3/398/X9/O/y/fzw8/376ez9++Xp/fzw8v388fP9/O/x/fzt8P388PL9/PHz/fzx8/387O/9/Ovu/fvh5v374OT9++Dl/fvg5f384eX9",
            "/OLm/frM1f36y9X9++Dk/fvg5P374OT9++Dl/fzh5v372uD9+MnU/fjF0P361Nz9++Dk/fvg5P374OT9++Dl/fvg5f374eX9++Hl/fvh5f374OX9++Dl/fvh5v34xM/998XP/fvg5f374OT9++Dl/fvh5f374eX9++Hl/fvh5f374eX9++Hl/fvg5f374OX9+uDl/fvg5f373+T9+t/k/frf5P363+P9+t/k/frf5P363+T9+d7j/fne4/363uP9+t3i/frV3f353eP9+t7j/fre4/363eL9+d3i/frd4v363eP9+Nvh/e7Fzv3zz9f9+dzh/fnb4f352+H9+9/k/dCqt/2UX3b96s7W/e/X3f2pdYb9rnmK/eTCyv3py9H97M/U/fXd4P376er9/Ovs/fvp6/376er9++nq/fvp6v376uz9++rr/fHc3/3ft8D9z3+Q/e2To/39p7X9/Ka0/fymtP38prT9/Ka1/eSDlv3rsr/8h1Fm/0YRJ4oAAAAA",
            "hD9PAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEoeMgBHHTAXTRguwaqDkf/87/L8+8nU/fu1xP381t793IOZ/ch0h/3z1Nv999/k/fbg5P313OD958TM/ejJ0P3gys79y7S4/bOSmv26maH9yqaw/dewu/3Hnar9fERa/c20vf3+8/X9/PDz/fzw8/376e39+t/k/fzt8P388PP9/Ort/fzi5v373uP9/Ort/fzx9P387PD9++ru/fvi5/374OX9/ODl/fvg5f374OX9++Hm/fva4f32u8j9+9rg/fvf5P374OT9++Dl/fvg5f361t79",
            "+MXQ/fjH0v372d/9++Dk/fvg5f384OX9/ODl/fvh5f374eb9/OLm/fzi5v384eb9++Hl/fvh5f372uH99rC//frV3P374OT9++Dl/fvg5f374eX9++Hl/fvh5f374eX9++Hm/fvh5f374eX9++Dl/fvg5f374OX9++Dl/fvg5P363+T9+t/j/frf5P364OT9+uDk/fre4/363uP9+t7j/fne4/353eL9+d3i/fre4/363uP9+t3i/frd4v363uP9+d3j/frd4/300tn97cHM/ffW3f352+H9+dvh/fnc4v353OL9s4WX/ap7jv2qe4v9o21+/eTByf3px8788Nba/frn6P386uv9/Orr/fzq6/376ev9++nq/fvp6v376er9++rr/fvr6/387O39/fDx/e3Y3P3OiZf96I+f/fyltP38pbP9/KW0/fmgsP3ghZf95LPA/WkyR/VFFChPPhMnAN0dIgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFQqPQCKkpkAQBAkeXtJXPvv3OH9/ebr/fu5x/371t39+dDY/dJ8j/3msr799tvh/ffe4/333+P9zrO5/Y10fP1iU1v9QjU//TQnNP0vIS79NSUx/T8tN/1dR0/9bkBS/aaCkP388fP9/PDy/fzw8v376Oz9+drh/frk6P387vH9++bq/fvf5P373uP9+97j/fzo7P387vH9/Ojs/fvi5/374OT9++Dl/fvg5f384OX9++Hl/fvi5v31w8399MDM/fvh5f374OT9++Dk/fvf5P360dr9+MLO/fnJ0/373OH9++Dk/fvg5P374OX9++Dl/fvg5P374eX9",
            "++Hl/fvi5f374eb9++Hl/fvh5f374ub9+MTP/fWwwP373uP9+9/j/fvg5P374OX9++Hl/fvh5f374OX9++Hl/fvh5f374eX9++Hl/fvg5f374OT9+uDk/frg5P374OT9+uDk/frf5P363+T9+uDk/frj5/363+T9+t7j/fre4/353uP9+d3i/fnd4v363uP9+t7j/frd4v363eL9+t3j/frd4/363eL9+dzi/e/H0P3wx9H9+drg/fnb4f352+H9+93j/e7P1/2TW3H9i05k/du3v/3qzdL989zf/fvo6v376uv9++rr/fvp6/376ev9++rr/fvq6/376uv9++rr/fvp6/z76uv9++rr/fzq6/397+/98N7h/cuCkv3rkKH9/aa1/f2ntv3wlab95Zmo/cqXpv5UHTLaSxosIEUdMQDwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIBYZwBDFyoARhsuNlYhNuHLrbf+/vDz/fzO2P37y9X9+9/k/e+7xv3blqb9+N3i/fni5v3m0NT9inp//UIxPv08KD/9QixH/UItSP1BLUf9PypD/T0pQv05JT39MxYp/W1FVP3s3uL9/fH0/fzw8v365+v9+Nng/fnb4f386+79++Xp/fvf5P383+T9+9/k/fvf5P385+r9/Ojr/fvj5/374OT9++Dl/fvh5f374eX9++Dl/fzh5v352uD96qq4/fnW3P374OX9++Dk/fve4/36z9j9+cPP/fnL1f373eL9++Dk/fvg5f384uf9++Hm/fvi5v374+f9++Hl/fvh5f374eX9++Hm/fvh5v384ub9/ODk/fGktv3ywcv9",
            "++Hl/fvf5P374OT9++Dk/fvg5f374OT9++Dl/fvg5f374OX9++Dl/fvg5f374OX9++Dk/fvf5P363+T9+uDk/frg5P364OT9+t/k/frg5P375en9+uDl/fre4/363uP9+t7j/frc4v363OL9+t7j/frd4/363eL9+t3j/frd4/363eP9+t3i/frd4/321dz97L7J/fbU2/352+H9+dvh/fnb4P373eP91rS//Zdgdf3fucL87tHW/frm6P376ev9++nq/Pvp6v376er9++nr/fvq6/376uv9++rr/fzq6/386uv9/Orr/fvq6/376uv9++rr/fzt7v3t19v9y36O/fKaqv39pLT95YOX/e+vvf2ja37/RxMor1UnNwZVKDsApgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABZLj8AWjhHBUcVKZ+TZXX/+Ort/Pzj6f37w9D9+tvi/fvf5f3lrbr96r/I/fvk6P3ayMv9YFRb/TwpQf1NNVT9SDFN/UAsRP0/LET9QCxE/T8rQ/1AK0T9PCY+/U8lOv3LtLz9/vT2/fzv8v376e39+dng/fjX3v374uf9++jr/fvf5P373+T9/ODl/fzg5f373+T9++Lm/fvi5v374OT9++Dl/fzh5f374eX9/OHm/fvh5f384+f967/I/emwvP384OT9+9/k/fvc4v36zNb9+sTQ/frN1v373eP9++Dk/fvg5P385ur9/O3v/fvn6/387O/9++fq/fvh5f374eX9++Hl/fzi5v374ub9/OPn/fjR2f3Xi5399NXb/fzg5f374OT9++Dk/fvg5P374OX9++Dl/fvg5f374OT9",
            "++Dl/fvg5f374OX9++Hl/fvg5f374OT9+uDk/fvg5P364OT9+t/k/frf5P364OT9++ns/frh5f363uP9+t7j/fre4/363eL9+tng/frd4v353eL9+d3i/frd4v363eP9+t3j/frc4v363eL9+dzi/fDGz/3wxtD9+drg/fnb4f352+D9+drg/fnc4v2wh5j9rn2O/OvJ0P3v1Nj9+OXm/fvp6vz76er9++nq/fvp6/376uv9++rr/fvq6/376uv9++rr/fvq6/376uv9++rr/fvq6/376ev9/e/v/eLByP3SfI399p6t/eCDlv3vt8T9eEBV/j8QI3U0CR0AezlKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADSjpkAQBMnAEEUJz1fKj7q27/I/f7v8vz7ztj9+8/Y/fre4/353OL94qu4/fbU2/3hyM39WUxU/UgvTv1TOVz9QS1G/T8rQ/0/K0P9PyxE/UAsRP1ALET9PCpB/TQWKf2TcX/9+u7x/fzw8/386u79+tvh/fjX3v352eD9/Obq/fvi5v373+T9++Dk/fzg5f384OX9++Dk/fvg5f374OX9++Hl/fvh5f384eX9/OHl/fvh5v384eb9+d7j/dqdq/3zytL9++Hl/fvb4f36ytX9+sPP/fvN1v373uL9++Hl/fvh5f386Oz9/PDz/fzt8P387/H9/Ojr/fvi5v384eX9/OHl/fzh5f384ub9/eTn/fff4/23gpD9tX6N/fzg5f374OT9++Dk/fvg5P374OT9++Dl/fvh5f374OX9++Dl/fvg5f374OX9++Dl/fvh5f374OX9++Dl/fvg5P374OX9",
            "++Dl/frg5P363+T9+uHm/fvr7/364eX9+t7j/fre4/363uP9+t7j/fvX3v362+H9+d3i/frd4v363eL9+t3i/frd4v353OL9+dzi/frd4/321Nv97L/K/fbU2/352uH9+drg/fna4P362+H969HY/Zhlev3TrLb868rQ/O/T1/z66On9++nq/fvp6/376er9++nq/fvp6v376ev9++rr/fvq6/376uv9++nr/fvp6v376er9++rr/fvq6/366uz9zpOf/dNwg/3nmKj82aW0/VkjOO1CFCY5RBcpAP8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "Uyg7AE8tPQVIFCmgnHCA//vq7v384uj9+sLP/frb4f373eP99s/X/eizv/333eL9e2xx/TwnQf1ePmf9QSxG/T8rQ/0/K0T9PypD/T8rQ/1AK0T9PClB/ScVJf1WLj/94c/V/f7y9P386+/9+tzi/fnX3v341979+tzj/fvk6P373+T9++Dk/fzg5f384eX9/OHl/fzg5f374OX9/OHl/fvh5f374eX9/OLm/fzh5v384eb9/ePn/e3Gzv3alqX9+9zh/fvc4f36ytT9+sPO/frL1f383eL9++Dk/fvg5P385Oj9/Ozv/fzr7v377O/9++bp/fvh5f374eX9/OHl/fzh5f384eX9/ePn/fHX3P2reYb9ci1B/c+osf3+4+f9++Dk/fvg5f374OT9++Dl/fvn6/374+f9++Hl/fvg5f374eX9++Dl/fvg5f374eX9++Hl/fvg5f364OT9+uDk/frg5P363+T9+t/j/fvj6P377fD9+uDl/fre4/363uP9",
            "+t7j/frf5P362N/9+tjf/fnd4v363eL9+t3i/frd4v353eL9+dzh/fnc4v353eL9+dzh/fDH0P3xydH9+drg/fna4P352uD9+drg/fzg5f3Ip7T9om6B/ejGzf3rytD9+OPm/fvq6/376er9++nq/fvp6v376er9++nq/fvp6v376er9++nq/fvp6v376er9++nq/fvq6/376uv9+ubn/efGy/3Canz98bbC/K56i/9GEyjJSx0uEk8eMQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEYWLABBEyg3ZS5E59/DzP3+6u79+9Pc/frL1f374eX9",
            "/OLn/duwuf3pvMb9zbzA/TorOf1XOV/9Wz1i/UArRP0/K0T9PytD/T8qQv0/KkP9PipC/SQYJv0oDBr9poeT/f3x9P387O/9+t7j/fnY3/351979+djf/fvf5P374eb9++Dl/fvg5f384eX9/OHl/fzh5f384eX9/OHl/fvh5f374eX9++Hl/fvh5f384eX9/OLm/fzj5/3bn6z956+7/f3g5f37zNb9+sPP/frI0v372+D9/OHk/fvg5P373+P9++Dk/fvg5P374+f9++Pm/fvg5P384eX9/OHl/fzh5f374eX9/ePn/erO0/2aZHH9kkhX/ZNQYP3s0NX9/OLm/fvg5P374OX9+9/k/fvl6f388fP9/O3w/fvk6P374eX9++Hl/fvg5f374OX9++Dl/fvg5f374OT9+uDk/frg5P364OT9+t/j/frf4/375+v9/O3w/frg5f363uP9+t7j/fre4/363uP9+trh/frS2/353eL9+t3i/frd4v363eL9",
            "+t3i/frd4v353OL9+dzi/fnc4v311Nv97cDK/ffW3f352uD9+drg/fnb4P362+H99d/k/aJ1iP3Gm6j968nP/fPa3v376uv9++nq/fvp6v376er9++nq/fvp6v376er9++nq/fvp6v376er9+ujp/fnl5/313+L98NXa/ezP1P3YrLX9xXKF/e+3xPx/SV7/QhAlkf///wBmNEYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFswQQBiV14BRxMokJhqev775er8/OHm/frG0v3609v9/OHl/b2usf14Ul797cTO/YNzeP0xHzT9STBP/VY6Xf0/KkP9",
            "QCtE/UArRP0/K0P9PytE/SsdL/0XCRP9XThH/enZ3v397/L9+uHm/fjY3v342N79+djf/frc4f373uP9++Dk/fzh5f384eX9/OHl/fzh5f384eX9/OHl/fzh5f384eX9++Hl/fvh5f374eX9++Hl/fzi5v311dv90IWW/fXK0/37z9j9+sPQ/frG0f372N39++Dk/fvg5P374OT9++Dj/fvg5P374OT9++Dk/fvg5P374OT9/OHl/fvh5P374eT9/ePm/enL0P2UXGr9oldj/cp6g/2lbnv9+eHl/fvh5f374eX9++Hl/frY3/386e39/PP1/fzt8f374+f9++Hl/fvh5f374OX9+uDk/fvg5P374OX9++Dk/frf5P364OT9++Dl/frf5P364OT9++zv/fzr7v363+T9+t7j/frf5P373+T9+t/k/frd4/37z9j9+tvh/frd4v363eL9+t7i/frd4v363OL9+dzi/fnc4f353OL9+dvh/e/Ezf3zzdX9",
            "+dvg/fnb4P352+D9+drg/fvf5P3Zv8j9mmZ6/OK+xv3t0NX9+ujp/fvp6v376uv9++nr/fvp6/376uv9++rr/fvp6/376ev9+ujp/e/V2f3qy9D96MjO/eTDyv3Qnan9wmt//emGm/3bmKr9WyQ68kQTJ0dCESUA66K1AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABKHDEARhouJlkjON3Ts7z+/eXp/fvY4P35v8z9/Nng/dW9wv1DNkD9dk5e/e/U2v1YSlT9MR80/SocLf1MM1P9PilC/T8rQ/0/K0P9PytD/TMjN/0VDhf9Jw4a/auPmf3+8PP9",
            "++Pp/fnY3/341979+Nje/frc4f373eP9+97j/fzf5P384OT9++Dk/fvg5f374OT9++Dk/fzg5f374eX9/OHl/fzh5f374eX9++Hl/fvh5f394+f95rbA/deQn/36z9j9+sXR/frF0P371Nv9+9/j/fvg4/374OT9++Dk/fvg5P384eT9/OHk/fzg5P374OP9++Dk/fzh5f384eX9/ePm/ejJz/2XW2n9smZw/fCipP2+cXv9uImV/f7j5/374eX9++Hl/fna4P331Nr9/PHz/fzx8/375Oj9++Dk/fvg5P374OT9++Dk/fvg5P374OT9++Dk/fvg5f363+T9++Dk/fvg5f364OT9++Pn/fzw8/375+v9+t7j/fre4/363+T9+t/k/fvf5P363+T9+87X/frW3f353OH9+t3i/frd4v363eL9+tzi/fnb4f353OH9+dzi/frc4v300Nj978TN/fjZ3/352uD9+drg/fna4P352d/9+OHm/ap/kf25ipn9",
            "68vR/fbh4/376uv9++nr/fvp6/376er9++rr/fvq6/376ev9++nr/fvq6/3t09f947/G/dKhrP2+dof9zm+E/fCHnP36oLL9rGp+/0UTJ8tGFyoVShksAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABgMUQAPgsiAEQSKG6EU2b89dzi/fze5P370Nn9+sTQ/fPX3f1sXWX9OSM8/Yxmdf3kzNH9SjpH/ScaK/0WDhf9PypE/T8qQ/0/KkP9PytD/TwoQP0dFCD9EwkR/Vo3Rv3p2d39/eru/frb4v342d/9+djf/fra4f373uP9+tzi/fve4v373+P9",
            "++Dk/fvg5P374OT9++Dk/fvg5P384OX9/OHl/fzh5f384eX9/OHl/fvg5f374OX9++Dl/dWUov3kprP9+8jS/frEz/36zdb9+9/j/fvg5P374OT9++Hk/fzh5f384eT9++Hk/fvh5P374eT9/ODk/fzh5P384eT9/ePm/e3R1f2ZYG39smJs/fCfov31sbH9sWl0/dSwuP395Oj9++Hl/fzi5v3xxs7999fd/fzx9P375+r9++Dk/fvh5P374eX9++Hl/fvg5P374OT9++Dl/fvh5f374OT9++Dk/fvg5P374OX9++Pn/fzs8P388fT9++Tp/fre4/373+P9++Dk/frg5f364OX9+uDl/fvR2f360Nn9+t3i/frd4v353eL9+t3i/fnd4v353OL9+d3i/frd4v363eL9+Nrg/e7Ezf331Nv9+drg/fnb4P352uD9+drf/Pvd4/3gyND9lF90/d65wvzu0tf9+ufp/fvq6/366Or99d7h/fvq6/376ev9",
            "++nr/fvq6/386+z95MDH/bRnev3FaX795X+U/fiPo/34j6T97per/HM3Tf4+DyOHAAAAAGEtQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAATR4yAEEZKwxOFy26vZOh//7i5/383eP9+sXQ/f3O1/28q6/9OCg5/UQqRf2Qanj94cHI/T4xO/0dFCH9Eg0U/TAgNP1BLEb9PypD/T8rQ/0tHzH9EQwT/SQMGf2ihJD9/u/y/fvf5f362uH9+djf/frV3f373uP9/N/k/fna4P373uP9+9/j/fvg5P374OT9++Dk/fzg5f374OT9/OHl/fzh5f384eX9",
            "/OHl/fvg5f374OX9/ODl/fXS2f3NgZP987zI/fvH0v37ydL9+9rf/fvg5P374OP9/OHk/fzh5P384eT9/OHk/fvh5P374eT9/OHk/fzh5P384eT9/ePm/fLX2/2lbHj9tmt0/fO1tf36y8n99sXD/alib/3nyM79/eLm/fzi5f363uL96ra//frj5/386e39++Dk/fzh5f374OT9++Dk/fvg5P374OT9++Dk/fvh5f376Oz9++Ln/fvh5f374ub9/OXp/fzu8f388vT9/O/y/fvh5v363+T9+9/k/fvg5f364OX9++Dl/frg5f361Nz9+snU/frd4v363eL9+t3i/frd4v363uP9+t3i/frd4v363eL9+d3i/frd4v3zzdX99M7W/fnV3P352d/9+drg/fna4Pz52d/9+uXq/ayGlv2zhJP86srQ/fDX2/376uv9+ufp/e7Q1f334+X9++rr/fvq6/376uv9/O3u/d+5wf3EZnv994+j/fiOo/33jaL9",
            "+ZKo/Ml8kf1NGS/sQRIlPEARJAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEMUJwBAECM7aDFF7OfFzv393eP9/Nzj/fq5yP36z9f9f3F4/TwmPv02Ijj9e19r/evQ1v1FOUD9EwwV/RMNFf0fFSH9PSlC/T8rRP08KUD9HBMe/REKEP1PKjr94MzT/f3l6/362uH9+tvh/fnI0v361Nz9++Dl/fvf5P342N79+97j/fvf5P374OT9/ODl/fvg5P384OT9/ODk/fzg5P384eT9/OHl/fvh5f384eX9++Dk/fzf5P3oucP91oyc/fvJ1P37yNL9",
            "+9Pa/fzg5P384OT9++Dk/fvh5P374eT9++Hk/fvh5P384eT9/OHk/fzh5P384eT9/OLl/fng4/2wf4r9r2Vv/ffDwv393939/eXh/eu/v/2qaXX99Nfc/fzh5f384ub98srR/eiyu/385un9++Lm/fvg5P374eX9++Hk/fvg5P374OT9++Dk/fvh5f374eb9/O7x/fzo7P376u78/O/x/fzx8/388vT9/PL1/fzt8f373+T9+9/k/fvf5P364OT9++Dk/fvf5P374OX9+tjf/frCzv363OH9+t3i/frd4v363eL9+t7j/fre4/363eL9+t3i/frd4v363OL999fd/fLL1P341t39+NPb/fna4P352uD9+dnf/fve5PzizdX8kl5z/du4wP3oyM/98dnc/fnn6f3ry9L97dDV/fro6f376uv9++rr/fzt7v3XrLX9y2p//fiOo/33jaL8946j/PaXq/yPT2T/Pw0jtUsYKwpMFywAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFwsPwAxAAwAQA0hgJFabP762eH9/Nrg/fza4f36ssL98cXN/VhJU/0+KUP9OSY9/V5GUv3u0dj9aFlf/RAJEf0WEBj9FQ8X/SkbLP0/KUL9NiQ5/RQOFv0XCBH9iGd1/fro7f372uL8+9ng/frEz/35ws/9+97k/fvf5P363uP9+Nbd/fve4/383+T9/ODk/fzg5f384OT9+9/j/fvf4/374OT9++Dk/fvg5P374OT9++Hl/fvf5P383eP9256r/eOhsP38ytX9+8zW/fvd4f384eT9/ODk/fzh5P384uX9/OLl/fzh5f374eT9",
            "++Dj/fvg5P374eT9/OLl/fzi5f3EmKH9r3J7/e3Dw/3jvLz99tfV/f/n4/3es7b9sXWB/fvf4/384uX9/OPm/eWyu/3svcX9/OLm/fvg5P374OT9++Hk/fzh5f374eT9++Dk/fvg5P374eT9++Pn/Pzu8f375un9/O/y/Pzx9P388vT9/PL0/fzy9P376Oz9+9/k/fvg5P373+T9+9/k/frf5P363+T9++Dk/fva4f36v8z9+tvg/frd4/363eL9+t3j/frd4/363uP9+t7j/fre4/363uL9+t3i/fnd4v3yzNX9+Njf/fjQ2P341979+dng/fnZ3/342N79++bq/bGLmv2xgZH96MjO/ejHzf3v1dn96svR/ejGzf3w19v9+unq/fvp6/376uv90Z6o/dRxhv33j6T89o6i/PiQpfzchJr8WiM5+j8QI2Q3Ch4AZS0/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEQXKQBEFikIRRYpK0YaKwJGGywAAAAAAAAAAAAAAAAAAAAAAAAAAABTITYATh4zEEoUKMS8fo///tvj/fzb4f392eD9+6m6/ey9xf1LPkb9OiY//UErRf07JzX9zq62/bCZoPwcExv8FA8X/RILEv0cDhf9LRwt/SIXJf0RDBP9NRcl/cWqtP394Ob9+9rh/frDz/35r8D9+9rh/fzg5f373+T9+tvh/ffU2/373+P9+9/j/fzf4/383+T9/N/k/fvf4/373+P9+9/k/fvg5P374OT9++Dk/fvh5f373uP9+dbd/dWJmf3wtsL9/MrV/fvU3P383+P9++Dk/fzh5P384eT9/OHl/fzi5f384uX9+Nvg/fnb3/374OT9++Dk/f3k5/3ZtLv9pWl1/e/Pzv3+5OH9",
            "6MnJ/cqlqf3qysj91qOn/cKNmP395ej9++Hl/fve4/3Znaf98s/U/fzi5v384eT9++Hk/fvh5P374OT9++Hk/fvg5P374OT9++Hk/fzk6P386+78++Tn/Pzw8/388fP9/PH0/fzy9P388fT9++Pn/fvf5P374OT9+t/j/frf5P363+T9+t/k/fvf5P373OL9+L3J/frY3/363uP9+t7j/fre4/363uP9+t7j/fre4/363uP9+t7j/fne4/363eP99dLZ/fbV3P3409v9987X/fna4P352d/9+Nfe/frd4/3kztb9klxx/du3wP3oyM7958bN/efHzf3nxs396MjO/fDX2/365uj99+Lk/cuOmv3ifJH994+k/PaOo/z4kqf8o1lu/kUSJ81HFyoaSBcqAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABHFyoARxcqK0gWKsVEEiY/UxYwADkUIQAAAAAAAAAAAAAAAAA2OTIATBgtAEkXLDpkJTvu4pms/f7Z4v351t796r3I/daClf3Aeov9cVBb/WFFVf1jRlb9VDRC/YZea/y+m6T9QTE4/REIDv1xHi79sjNI/ZwvQv1iHiv9Kg0X/WhAUP3u1939/Njg/frJ1P31nrP9+szX/fzg5f373+T9+9/k/fnZ3/320tn9+9/k/fzf5P373uP9/N7j/fze4/383+P9+9/j/fzf5P373+T9++Dk/fvg5f374eX9/Nzi/fPJ0v3Ug5T9+MPP/fzL1f372N79+97i/fvg5P374OT9++Dk/fvh5P384uX9+t7i/e/Izv363eH9++Hk/fzi5P3u0NT9qm56/eG6vP3+4t/9/ODd/f7j4P3szcz9t4mP/axveP3Tpq79/ubp/fzg5P321dr9",
            "0JKd/ffb3/374eT9++Hk/fvh5P374eT9++Dk/fvg5P374OT9++Hk/fvg5f384+j9++To/fvi5v388PL9/PL0/fzx9P388vT9++3w/frg5f363+T9+uDk/frf5P363+P9+9/k/fvg5P373+T9++Dl/eWruf3uytL9+9/k/fre4/363+T9+t7j/fre4/363uP9+t7j/fre4/363eL9+t3j/ffY3v310dn9+drh/fXI0v351979+dnf/fjY3v341939++fr/ayElf2yg5L96MjO/efGzP3nxsz958fN/efHzf3nx8397dDV/e3P1P3DeYn964WZ/feQpPz4kKT84IKW/GMoPvtCECRyLAAUAGYpPgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAQxcpAD0QIy1eK0DoajhM1UsSKE9LEyoGTBQrAEsAAAAAAAAAZTxNAD0LHgA/ESRxfjxR/vCluP3dqbb8w4qZ/cOOnf3Wrrn95MfO/ezW3P3x2d/98tTc/ejS1/27naX8bkpV/SwXH/1RGSX93j9Y/epCXf3qQ1/96ENe/Z8tRf2ed4X9/N/m/fvQ2v31nLH89LC//fzg5f373+T9+97k/fve5P341t399dHY/fze5P383uP9/N7j/fze4/383uP9/N7j/fve4/373+P9+97j/fvf5P374eX9++Dk/f3Z4P3qs7/92YiZ/fzJ1P38zdf9+9Tc/fvd4v374OP9++Dk/fzg5P374OT9/OHl/d+1vP3rxsv9/ODk/fzh5P364OP9vYeR/c6fo/394t/9/N/c/fzg3f384N39/d/c/fDS0f2eZXD9t4eR/fre4v394eX978rQ/dOXof374eT9++Dk/fvg5P374OT9++Hk/fvh5P374eT9",
            "++Hk/fvg5P374OT9++Hl/fvg5P374eX9/O/y/fzy9P388fT9/PH0/fvn6/363+T9+t/k/frf5P363+T9+9/j/fvg5P373+T9+9/k/f3h5v3Ul6f91a65/fzj5/363uT9+t7j/fre4/363uP9+t/j/fre4/363+T9+t7j/frd4v352+H99dHZ/frd4/32y9T99s3W/fjZ3/342N79+Nfd/fvg5f3gzNP9kFtv/du2v/3nxcz958XM/eXEyv3nx8395sXL/efGzP3gucH9xG2A/fOMoP32kKP894+k/J5RZv5DESbSRhQnHkYUJwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEEYKgAxChsUXSo/zLuapv+SZ3fu",
            "XCg9nkMPJEk7AhkcPQAUCzEADAhBCCAURhAmr4M8VP/Beoz90Kaw/OvS2P365On9/eTo/f3i5/3+5On989vg/b+rr/13a3D9STtI/TAjMvwZDRb8nC0//epDXv3kRF395UNe/edCXf2bNEv9zq+4/f7b4v35rL797o+l/fnU3P384OX9+9/k/fvd4/373eP99tHa/fXQ2P383uT9/Nzi/fzc4v383eL9/N3i/fzd4v373eL9+93j/fvd4v383+T9/OLm/fze4/391t/946Cu/eKZqP39zNb9/MzW/fvU2/373+P9/ODj/fvg4/374eT9/eLl/dizuv2wfIf99t3f/fvg4/394uX93LS6/bqAiP3529n9/ODd/fzf3P3839z9/N/d/fzg3v3+5+T9x4+X/Z5da/3Bk5z9+t/j/ea5wf3Xn6j9/OTm/fzg5P374OT9++Hk/fvh5P374eT9++Dk/fvh5f373eL9+9/j/fvg5P374OT9++Dk/fzr7v388vT9",
            "/PDz/fzu8f374ub9+9/k/frf5P374OT9++Dk/fvf5P374OT9+9/k/fvf4/394eb8y5Kh/LaGlPz84uf9+t7j/fre4/363uP9+t7j/frf4/363uP9+uDl/fvn6/363eP9+dvh/ffV3P352+H9+NXc/fPBzf342N/9+Nje/fjY3v352eD9++ru/aR7jP2yhJP96cjP/efHzf3Nm6j927G6/efGzP3pyc/92Kqz/c5ug/32jqP995Ck/Nt9kvxeIzn6QRAkciUAFABYHzIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABVKToANbSDAEoTKoyba3z/89Ha/c2ptf6feoj0iF5u14JRY758TF65glVnyptwgfPLqLT9",
            "79fe/f3p7f384+j9+97j/f7g5f302t79tqSn/WFUW/09LED9PShE/UUvTP07KUH9MBMf/cc2Tv3IOFT9uzhT/b84VP3HN1P9j0NX/ezL0/39ws/974mh/e6zwP384eb9/N/k/fve4/373eP9/N7j/fTN1v31z9f9/N3j/fzc4v382+H9/Nzi/fzc4v383OL9/Nzi/fzc4v373eL9/N/k/fvj5/373OL9/NTd/d2PoP3rprb9/cnV/fvJ0/382N/9/N/j/fzf4/383+P9/ePm/eDAxv2KSln9vZOc/f7n6f384uT99NXY/bt/if3qxcX9/eHd/fzf2/3839z9/ODd/fzg3f384d79/ePg/cqMlP3brrX9vYyW/cOWoP3Yp7D92aOs/f3k5/374OT9/ODk/fvg5P374eT9++Dk/fvg5P373uL9+9nf/fvg5P374OT9++Dk/fvg5P374ub9/O3w/fzv8v386Oz9+9/k/fvg5P374OT9++Dk/fvg5P373+P9",
            "+9/j/fvf4/373+P9/eLm/MOMmfyWW2v89tnf/Pve4/363uP9+t7j/fre4/363uP9+t7j/frf5P376+/9++rt/frg5f352N79+drg/fnb4f3yv8v999HZ/fnY3/342N79+Nje/fzj5/3aw8z9j1lu/d+8xP3pzNH9xIya/apbcP3Ch5X906aw/cSFk/3eeY/994+k/fSNovyTSV7/QxElxkQTJhlEEyYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEIUJwBAEiYwUR0y4L+Pnv7+3eT8/OHn/fTe4/7t1tz/69Tb//Hd4v776+/9/uvw/Pzg5v372+H9/N7k/fzh5v3Our79aV1j/T4rQf1KMFH9",
            "SzJS/UMuSP07KUD9IxQh/X8oOf3mQ1/9xjhT/agwTf2pMU39mSlF/Z5gcv36x9P995qw/eOKnv342uD9/N/l/fve4/373eP9/N3j/fze4/3yyNL99czW/fzb4f382+H9/Nvh/fzb4f372+H9/Nvh/fvb4f382+H9+9zi/fze5P384+j9/Nng/frM1/3XgJP98bLA/fvH0/37ydT9/dvh/fzf4/383uL9/eDk/eXFyv2naHP9p1xn/du2vP3+4+b9/eXn/dOkq/3QnaL9/eLe/fzg3P3839v9/N/c/fzg3f384d39/ODd/f3i3/3Okpn95brA/fjf4f2+jpj9m1Zm/dejrP3+4uX9/OHk/fvg4/374OP9++Dj/fvg4/374OT9+9bd/fvZ3/374OT9++Dk/fvg5P374OT9+9/k/fvh5f386e39++Pn/fvf4/373+P9++Dk/fvg5P374OT9+t/j/fvf4/373+P9+9/j/f3i5v25hpL8fjtO/OnL0f384OX9",
            "+t7j/fve4/363uP9+t7j/fre4/363+P9++js/fzx9P375+v9+drg/fnb4P363eL99crT/fTFz/352d/9+Nje/fjX3v352d/9+enu/aN2iP25jJr96cnQ/byBkP3HaH791HGI/cdsgf3McIX98I6i/fiTp/3KcYX9VRwy9UQSJls9DSEAXCU4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABUJzgAsJ+bAEETJ2lfKj/yw5qm/vrY3vz92uH8+9rh/Pzb4v372+L9+tzi/fvd4/373OL9/d3j/e/U2v2Whov9RTVG/UowUP1SN1n9RC9J/T8rQ/1ALEX9JRop/U4WIv3dPVn960Vg/eVCXf3AN1L9",
            "pS9L/YkmQP27hZT9/Kq+/eZ9lv3osb39/eTp/fzd4/373eP9/N3j/fvd4v382+H98cPO/fXL1f382uH9/Nrg/fza4P382uH9+9rh/fza4f382uH9/Nrh/fza4f383OL9/OPn/fzW3v33w9D91HmM/fa9yf30ws39uZKa/e3Q1f3+3eP9/d7j/ezM0P2wcXr92IuR/cOAiP3sztL9/uHk/fHR1f3EiY/99NTS/f3g3f384N39/ODc/fzg3f384N39/ODd/fzg3f394t791Zqg/ea9wv394+X99dfa/Ztbaf2zgIv9/OLl/fzh5P374eT9++Dj/fvf4/374OT9+97i/frN1f373eH9++Dj/fvg4/374OP9++Dj/fvf4/374ub9++fq/fvf4/373+P9+9/j/fvf4/374OP9+9/j/fvf4/373uP9+9/j/fvf4/384OT9tX+M/YtBU/3Xs7z9/eHm/fre4/373uP9+97j/fre4/363uP9+t7j/fvk6f388fT9",
            "++vu/frc4v352+H9+tzi/fjW3f3wvMj9+Nbd/fjX3f341939+Nfd/f3n6/3Wvsf9kFtv/du0vf2uZ3r94nyU/fiSqP34lKj995So/feTqPzqiZ78dzVK/0IRJa1NGS0MSxgsAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFQlOABdL0AGQhElbVYiN+ueb3//3rjC/fbT2vz61t39+czV/fnI0/361Nz9/eDl/djAxP1oWWH9Qy5F/Vc6Xf1JMU/9PytD/T8rQ/0/K0P9OCY8/SgTHv2yMkj96kJd/ehEXv3nQ1794UFb/b02Uv2FKEL90Y2e/fWNpv3Ve5D99tjf/fzg5v383OP9",
            "+9zj/fvc4v373OL9+9Pc/fHAzP30y9T9/Nrh/fzZ4P382eD9/Nng/fzZ4P382eD9/Nng/fzZ4P382OD9/Nng/fzh5v381N398rzJ/dR4jP35vsz9/MbT/ZRwef1uUlj93L7D/fXU2v26fob92JWZ/fnT0P3HjZX989TY/f3k5/3Woqr926uu/f7j3/384Nz9/eDd/fzg3f384N39/ODd/fzg3f384N39/ePf/dqkqP3kuL79/eLl/frb3v21Z3X9mVZk/dmzuf394uX9/OHk/fzg5P374OT9++Hk/fvU2v36ytL9+9/j/fvg4/374OP9++Dj/fvg4/373+P9++Tn/fvh5f373+P9+9/j/fvf4/373+P9+9/j/fvg5P373uL9+93i/fvg5P374OP9+d7i/bd9iv2rXmz9wJSg/f3i5/363uP9+t7j/fre4/363uP9+t7j/fre4/374OX9++3w/fvt8f363uP9+tzh/fnd4v363eL98L7J/fbN1v341979",
            "+Nfd/fjX3f353OL99+br/ZRoev2kbH79u2Z7/fSPpf31k6f99pSn/faUp/32k6j8p1dt/UcUKONGFSk5RBQnAF4lNwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP8AAAD/AAAATyU2AFMtPANMHTFMShcsvGErQPN/Slz9pnB//eKvuv36ztj9/Njf/cOrsP1RQk39TTRT/VY6XP1CLUf9PipC/T4qQv0+KkL9PytD/SkcLf1NGib940Jd/edCXP3lQVz95kJd/edFX/3bQ139jDFI/eOAmf3geJD94Km2/f3k6v383uX9/Nzj/fzc4/383OL9+9ng/fvN2P3ywMz98sfS/fzZ4f382OD9",
            "/Njg/fzZ3/382N/9/Njf/fzY3/392eD9/Njg/fzX3/383+X9/dPd/e6ywP3Vdor9+r7N/f7F0/3RrLT9ORoj/U4wOf2PY2v90Jeb/f/d2v363Nn90pif/ffa3f322dz9zI2V/fXS0P394N39/ODc/fzg3f384N39/ODd/fzg3f384N39/ODd/f3j3/3hr7L94rK4/f3j5f301Nj9slxp/c2Yof3Bjpj968rP/fzi5f384eT9++Hk/fvf4/33vMf9+tHY/fvg4/374OP9++Dk/fvg5P374OP9++Dj/fvh5f373+L9+9/j/fvg5P374OT9++Dk/fvg4/364OT9+9vg/fvb4P363+P9++Dj/fPY3f22c4D9x3N//bJ+jP374OX9+t7j/fre4v363uL9+t7j/fre4/363+P9+t/j/fvm6v387vH9+t7k/frc4v363eL9+t7j/fPH0f3xwMv9+Nje/fjX3f341t39+Nbc/fzo7P3Msbv9gjhR/dp6kf32kKb9",
            "9ZGm/fWRpv33lKj9znaL/VogNvlEEyd4fUVXAVkkOAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAFSkAQBUpCD8VKA9BFCkAOxwmAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACHYHcASRUqAFUkOSBNGS3AeEpb/9OyvP353eL9++Dl/bGboP1FM0P9VTld/VA3V/1ALET9PytD/T8rQ/0/KkL9PilB/T8qQ/0qHS39LRAa/YYjOP3NOVP96ENd/edDXf3nRF79zztV/Yw4TP3rgZv9znWJ/fTU2/384Ob9+9ri/fzb4v383OP9/Nzj/fvU3f37y9f99MPP/fHEzv382OD9/Njg/fzY3/382N/9/Njf/fzX3/382OD97s3U/e7O1f391t/9",
            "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",
            "99fa/fzd4P383N/9/Nve/fzY3f392+D9883R/dSKk/3hmp39/NzZ/O/Cw/3nqK399MzN/erAwf3aoKP91pqd/didoPzgrK396rq6/fXLyf361tT846Wr/ffV2f383uH9/N3g/fzd4P383eH8/N7i/PXU2P3Ff4v9rmJv/eTFy/383+P9+9Pb/fu8yf371939+trg/frb4P372+D9+9vh/ffS2f3vu8b998vU/PjK1Pz11Nv8g09j/JFecfz4ytX8+8rV/fzL1f3swcz9bDtO7UMRJTdJFysAf2V/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAF1DTAA7DiAAQRgpGEARJH9ZJzreiV5u/byeqf/eytD+7t3h/fXn6v326Ov99Obp/evb4P3XwMj+tZSg/4RXaPlbJzvSSBEn3ax1hv7+ztj9",
            "+p2y/fqYrf36prn9+8/Z/fvT3P36x9L9+ay9/fzM1/36y9b9dF9m/WEbKf3hQFz940Jd/eNDXf3nRF/9kiw+/TQhNv1BK0X8QCpC/D8qQvw7HzL9w6Cq/f/P2v3+yNT906Gv/V0qO/3Srrf9/s7Z/fzE0f38xtL9/MTR/fy5x/38v839/MfT/fzH0v38x9L9/MjT/fzH0/38x9P9/MfT/fzH0v38xtL9/MbS/fzG0v36scL98n2Y/fF9mPyaPFH8eys7/KZfbP3MjJr977PA/fzD0f31ucj92IyW/OuXmf38xsT9/efm/dewtP24LT798jpR/PhDWPz7XWv9/Gp0/ftqdP38aXP9/WZy/ftVZv34QVb99TlQ/PQ1TPzvMEf8uB4z/I1RWv3z6On9/fHy/fzv8f387e/9/OTi/fzg3f382tn9983P/e+8wP3knqP95Zie/fCtsP3Wgov97L3D/f3d3/382979/Nve/f3b3/3619v957S6/dWQl/3ptbb9",
            "/dvY/P3h3f321tX94KOm/Mx9g/3PiY/936qt/e7Ix/321dL8+9zZ/f3e2v3+4979+NLQ/Oqwtv383uH9/Nzg/fzc3/383OD9/N3h/fre4f3PlJ3914CJ/blyf/3v0db9/N/i/fvI0f37w879+9rg/fra4P362t/9+9vg/fvb4P341Nr98LzH/ffK1P33ydP8+tfe/JhvfvtUHzT506Ox/P3L1/z7yNP9+MjT/YdVaPtDDyReRBAmAIU/SAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFkxQADAtakAQBQoN0kYLbyDWWn807vD/vjs7vz+8/T8/vHy/f3v8P387vD9/O/w/fzv8f398fL9/vLz/f709Pz26ez9zrS9/ohbbP10Ok/8yZel/fmdsv36l639+pux/fvG0v371Nz9+8/Z/fecsv38tcb9",
            "17G7/TwlLf2uNEn96ERf/eJCXf3iQl3930Jd/V8gL/06Jz/9QCpC/D8qQfw+KUH8QCM1/c+rtf3+ydX9/MfT/ZZmdP1QHy/93bvE/f7S3P37ws/9/MXR/fzE0f37uMf9+7jH/fzF0P38xtL9+8bR/fzG0v38x9L9/MbS/fzG0v37xtH9/MbR/fzF0f38xdH9/MTR/fehtf30gZz9wFx0/YI3RP3Vj5L8wHyC/b1xe/3Ke4j925Og/d+Zpv3Tc3/97JqZ/fq6tf300tH9s1Nf/dQvQv32VWP9+294/f10ev39dHv9/HF6/fxvd/38anT9+lJi/fg9U/z2N0/86S9H/J0gMf3Ao6f9/vX1/fzw8f388PH9/Orq/fzg3f383dr9+tLR/fLCw/30ysn9+tbT/fze2v3krLD956+2/f3e4f383N/9/Nve/fnV2f3tu8H93Zyk/d+lqf310tH9/ePg/f3g3Pz50tD95qep/eClpv3yycn9/d/b/f/l4f384t/9",
            "89bT/enLyP3jycf938fF/duvsf3kuL399tnc/f3c3/3+4OP9/t/j/fzZ3f3Yoar9zomP/eurrv2+eof9+Nfc/fzb4P32tML9+svU/fva4P372uD9+trf/fra3/372+D9+NPa/fC9yP34y9T9+MjT/fvS2/2zkZ37RhMpzJBgcfP5ydT9+8jT/fzK1f2lc4T/RhEngzkAGQB+QU8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFgwPwAdAAAAQxUoSVMgNdyng5D/8+Xo/f3w8fz76+z9+unr/fvq6/376uz9++vt/fvs7v376uz9/OPn/fzb4f381979/Nfe/f7f5P314OX9uZai/XI9Uf2vYXb995Sq/fuXrv37s8P9+9Lb/fvQ2v34p7r9+pmu/ZRve/0ZCxP9bSAv/dM9Vv3lQ17940Jd/cg6Uv0+HCv9",
            "QCpE/T8pQfw/KkH8PipB/UYnOf3YrLj9/sPR/eqywP1uOEj9bTBC/eXByv390Nr9+7jH/fzE0f38w9D9/LrI/fy2xf38vsv9/MXR/fvF0f38xdH9/MbR/fzG0v38xdH9+8XR/fzF0f38xdH9/MXR/fzF0f38wtD99JSr/edzjf2LOUr92Kam/P/Oyv33xMH97bGw/eapqv3loKP966Ol/fW4tfz8xsH8+726/OScnP3Se3391Gtv/dNjZ/3ZYWf942Rs/e9rdP34cXj9/XJ6/fxjb/36Q1j9+D1S/MEiOPyeV2H98ufo/f3x8v388PH9/O3u/fzj4f3839v9/N7b/fzg3P394d39/eHd/fvb2P3orrH95quy/fjQ1P32y9D98b/G/e25v/3ps7f96re6/fXR0P394N39/ODc/fzh3f384d38+dLP/fnW1P3+6OT999nW/du4tv2ykJH9hmJn/WVBR/1WMTj9Tiky/EYkLf1JIyz9UjE5/WVKUP2Ha3D9",
            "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",
            "/N/c/fzg3P384Nz9/ODc/fzg3P384Nz9/ODc/fzg3P3839z9/Ofk/f3v7v385eL9/N/c/fzg3f3y19X9pkhU/dUmOv2WFCH8fQkT/JITH/zIITf8mBcl/IMRG/1/ERv9dhEb/UAIEv2TfID9/vDy/frq6/3qzND94Lm//eG5wP2KXWX9OwkU/TsMFv04DRb9NQwW/C4KFPwtBxP8SCMt/Zl5gP310Nb9/Nfd/fzX3f381939+9fd/fvW3f382N797LXB/fK2xP36xdD8+sTQ/PemuP380dr938jP/2g0SMhQGy8OPwcfEnQ/U8vuuMb+tn+Q/kkVKnw6CiIAlTtKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAjEy0AQRAlUW4+Ufft19z9+efp/fnm6P355uj9+ebo/fnm6P36zNX9/LXE/fy3xf38tsT9+7bE/fu3xf37t8X9",
            "+7fF/fu3xf37tsX9+7bE/fu1xP38tMP9+7PC/fuzwv37s8L9+7PC/fuywv38scH98qu7/Xk/U/dHEidTQRAkADsPIYSaaHn/7Zmt/duLnv1+UF39NiI2/UUuSP1AK0L8QCtC/D8qQvw+KUD7PSg/+zgmO/w3Hy/8d0JV/cBZdf3yd5b96nCP/ZBAV/3aqLb9/b3L/f27yv3rna/9zmR9/fmit/36o7f98YOe/e56lv31lav9+6u9/fyxwv38s8P985Op/Nxkfv3FXXT9zoOV/eyvvfz9wc/9/sHP/f2/zf38vsv9/L7L/fy9yv38vcr9/L3L/f2+zP3wqrr90oOR/daNk/3rra39+sTA/fzMxv38zMf9/MzH/fzNyP38zsn9/M/L/fzRzP380s39/NPP/fvV0P3819L9/NnV/fzb1/383dn9/N3a/fze2v383tv9/N/c/f3h3f3+49/9/eDc/fzf2/3839z9/ODc/fzg3P384Nz9/ODc/fzg3P3839z9",
            "/N/c/fzi3/386+n9/Ofl/fze2v394d395cTD/cA4SP3vMUj9oRUi/JUOGvzRJjz88TFL/N8sQ/ygGCb8gBAb/XAPGv0+DRf9sJ+i/f7x8v387e/9+urs/ejKzv3RqrD9YCoz/UEKFP09CxX9OgsV/TQIE/08FSD9bkhR/bKQmP3pxcz9+9Xc/fzW3P381tz9+9fd/fvX3f371Nz9/Nfe/eOls/3yt8T9+8TQ/fvE0P34pbf9+87X/erT2f9vPlHaSBEnHGYAAABkLUKd2KCw/7mBk/5MFyx+NAEcAJJGWgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASRovAEUWKiRUHzXfyqq0/vvp6/z55ej9+eXn/fnl5/355uj9+snU/fy1xP38t8X9/LbE/fy3xf37t8X9+7fG/fu2xf37tsX9+7XE/fu1w/37s8L9+7TC/fy0wv37tMP9",
            "+7PB/fuywf37ssH9+7LC/f20xPyeYXP/RxMoiTICFwA6DB9uk2d3/vy0xP38nbL9fU5b/T0oQP1CLUb9QCtC/EAqQvw/KkL7PilB/D4pQPs9KT/8MB4v/UEWJ/2rTGb98neV/fF4lv2wT2r9uoKT/f6+zf39uMj97Z+y/blKZP3njKD8/LDB/PurvP31lav97nmV/e96lv31lKr9+qy9/fuwwv30i6T95mSD/ctYdP2vVmr9rWx8/dOXpf3wtcP9+7/M/f7Azf3+wM39/r/N/f6/zf3+vsz9/L3L/fS1w/3WjZv9yXF7/fG6uP380cv9/NDL/fzRzP380c39/NLN/fzTzv381M/9/NTQ/fzW0f3819P9/NnU/fza1v383Nj9/N3Z/fze2v383tv9/N7b/f3h3v3oyMb9yJ6e/fDRz/3+49/9/eDd/fzf3P3839v9/ODc/fzg3P3839z9/N/b/fzf3P3839z9/ODd/fvc2f383dr9/eHd/d+zs/3UO0v9",
            "+j5U/c0pOv3WKT789TVN/PM1TPzwMUn80iY7/IkTHv1yDxz9WSUv/dnOz/3+8vP9/O7v/fzs7v3029/9nm11/E4NFvxJDBb8RQwV/UsVH/2CWGD9xp+o/fPM1P3+2N/9/dbd/fzV3P381dz9/NXc/fzW3f381dz9+8/Y/frS2v3ek6T99brH/fvF0P37xdH9+aa3/fvK1Pzw2d7+dEVY5kINIipAGTAAVh82b8CFl/y2fZD+ShUqezwFGwB4NFIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFstPgBkQEwDRhQol4RQYv/v1dr8+ufq/fnl5/345ef9+ebo/frL1f37tcT9+7bF/fu2xP38tsX9/LfG/fy3xv38tcX9/LnH/fvCzv37y9T9+tDY/frU2/361Nr9+tDY/frG0P37ucb9+7LB/fuywP3+s8L8unWI/0UWKbVcNUAD",
            "RQ4lW5Vse/v8xtL98pes/VY2Qf0/KkT9QCxE/UArQ/1AK0P8QCpD+z8qQfs/KUH8PilB/DMgM/1LHy/9qE1k/ex2kv3wd5T90WJ//ZhUaf32tcX9/bnI/fOsu/3AUWr90nCG/Pu4x/z8sMD8/K6//fqmuf30j6b973qV/e13k/3wf5v99Iqk/fGFnvztd5L9526L/Z0/V/1cHi39hUNQ/aRibf2ycX79w36N/cyGlf3PiJb9zIKQ/cd9iv3JgIr92Zuf/fPEwv381ND9/NPP/fzTz/381M/9/NTP/fzV0P381tH9/NfS/fzX0/382NT9/NrV/fzb1/383Nf9/N3Z/fze2v3839v9/N/c/f3g3f3u0M79jE5T/Y5LUv3Aj5H92bCv/fLW0v394t79/uLe/f7h3f394Nz9/N/c/fzf3P3839z9/ODc/fzf2/3839v9/N/c/f3i3/3isLH93UNW/f1cbv37Xm/9+k9i/fg+U/z2OU/88jVL/OwvRv2vHi78",
            "exMi/IRZYP316+z9/e7v/fzu7/397/H94MLF/W4nL/xUCRL8UhEb/E8PHP2NVWH99s7W/f7U3P3809r9+9Pa/fzU2/381Nv9/NTb/fzU2/381dz9+8/Y/fvK1P31ytP92IWY/fi/zP37xdD9/MXR/fqnuP37xtH89Nrg/XtOYO5ADCI3QxguAEkRKEmrc4b0snqN/EgTKXBBBx4AUTBEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAARxgqAEkbLS1PGC3Yn25+/+3Q1vz44+b9+ebo/fjn6f360dn9+7TE/fu1xP38tsX9/LbE/fy2xP38ucf9+8rU/frb4P354+b9+ebo/fnm6P345uj9+Obo/fjm5/345ef9+eDj/frP1v37t8T9/ay+/NCCl/9SHjLMRxorDkQOJFOSaHf5/MzX/eKPov1EKjj9RS1J/T8qQ/1AK0L8",
            "QCpC/EAqQ/tAKkL8PypB/D8qQfw0ITX8Yi0+/eVyjv3teJT963KQ/eZqiv2VQFj91peo/f69y/33tsT9zGN7/cRTb/3yp7n8/LXF/Pyvv/38sMD9/LDA/fqouf30kaj973uX/e1yj/3sdJD963OP/e1vjv3eZYP9cCQ2/YQ+R/3ZmZr9y52f/caZnf3Jm6D90qGl/d2ur/3rwsH9+NTR/f7a1v392NT9/NfT/fzX0/3819P9/NfT/fzX0v3819P9/NjU/fzZ1P382tX9/NvX/fzc2P383dn9/N3Z/fze2v3839r9/N/b/fzg3P3639v9pHN1/ZQ0PP3Zlpv97tXX/cFqcf22X2T9xIqK/d61s/3w0c79++Dd/f7j3/394d39/ODc/fzg3P3839z9/N/c/fzf3P394d397b6+/d5caf38dX/9/XmB/fxzff36TmH99zxS/fU4Tf3zNEr9vyU6/HgfLvzCqa39/vLz/fzt7v387e799uTm/adgZv1tChP8",
            "gDI4/IlVXPxkJTT91aOu/f3S2v370dn9+9La/fzT2/381Nv9/NPb/fzU2/381Nv9/NXc/fvH0v38y9X967rF/dJ9kf37ws/9+8XQ/fzEz/35pbf9+8PP/Pfa4PyEWWvyRRAmQTkbNABECiI0m2N36qpyhfpDECVfRA8kAC0dHwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGM2RAAAAAAAQxYoTU8bL+KTX3D/2rS9/fPX3P344eT9+tvg/fu5xv37tsT9/LbF/fy0w/38vsr9+tfe/fnl6P355uj9+eXn/fnl5/345ef9+OXn/fjl5/345ef9+OXn/fnm6P355uj9+tje/fyyw/3dip/+YSU62EwbLhc9DCBSkWV1+f7S3P3LiJf9PSU4/UYuSv0+KUL9PypC/EAqQvxAKkP8QCpC/D8qQfw/KkL8NSE1/GIuP/3tdZP9",
            "7nSS/edriv3scZD9wlhz/adld/37vMr9+7fG/dVth/3FR2n924KY/f27y/38t8b9/LLB/fywwP38r7/9/K/A/fuuv/35p7j99Zer/fGFnv3wepf98HiU/Z5FW/1gKDL967q5/f/i3v3+4t79/uLe/f7h3f3+4Nv9/d7Z/fzc2P3829f9/NrW/fza1v382tb9/NrV/fza1f382dX9/NrV/fza1v3829f9/NvX/fzc2P383dn9/N7a/fze2v383tr9/N/b/fzg3P3+49/9z6uq/ZM6Qf3XX2f93YKH/eSRlv3odnz943J3/c1cYv3BVl39vGBm/cF6fP3RoJ/989XR/f3h3v3839v9/N/b/fzf2/3839v9/N7b/frb1/3mqKr94Hp//e5wd/37cXz9+11s/flBV/34PFL97TVL/ZgcMPyIWWH88+Xn/f3w8P388PD9/O/w/cyJjv2HFB79pE1S/c6kpP12P0r9q2x7/fvO1/38z9j9/NDY/fvR2f380tr9",
            "/NPb/fzT2v3809v9+9Tc/fvR2v37wc39/cvV/dqfrf3PeIz9/MPP/fvEz/37ws/9+aW4/fvDz/z62N/8i2Bx9kMOJE05GzIAQAkgK41WauSdZHjzPQwfR0MSJQAlCRIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAUSg4AHBobQBKHC5GSxgsxGw1SfigbH3/zJ6r/ufDzP34vsr8/rXF/Pyzw/z7v8v9+t3i/fjm6P355ef9+eXn/fnl5/355ef9+eXn/fnl6P355uj9+OXn/fjl5/355ef9+eXn/fnl5/3609n94ZKl/mYoPt1CEyYcPQ0hWplvf/v/2+P9rXqH/TgjOP1ELEf9PilB/T8qQfw/KkL8QCtC/D8qQfw/KkH8PypB/DQhNf1eLDz96nKR/e1ykP3nbYv973yX/el2kf2cSF792pip/f63yP3hgpr9",
            "0FBy/cded/30sL/9/LrJ/fy2xf38ssH9/LHA/fuxwf38ssH9/LPC/fyzwv38sMH9+66//fmesv3FXnf9RRMg/bF7fv3/3dr9/N/b/fze2v383tn9/N7Z/fze2f383dj9/NzY/fzc2P383dj9/NzY/fzc1/3829f9/NzX/fzc2P383Nj9/N3Z/fze2v383tr9/N7a/fze2v383tr9/N7a/fzf2/394d399NrX/Z5cYP3KVl/974OI/fWXmP35nJ39/KOi/fujov31lZb943V5/ddeZv3SXGP9tEtR/ahmav3x09D9/eDd/fzf2/3839v9/N7a/fze2v383tr9/eDb/fTNyv3dkpT92WBq/fBVZP3+SV399j9U/b0oPP2GOUX92cnL/f7x8v387u/9/PDx/eKmqP24Oj/9znx+/fHAvf2OXmP9gj5O/fC9yP38z9n9/M7Y/fzP2P380Nj9/NHZ/fzS2v380tr9/NLa/fzT2/37yNP9+7/M/fzM1v3JgpP9",
            "0naM/fzBzv38w8/9+8PP/fmouv37xdH9+9Xd/IxgcflBDiNVOhcuADwGGyaCS2DijVRp6DgHGzBHFCkAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB3Ul0AAAAAAEwhMxVGEiddSBUpsF4mO+FxO073i1Jl/sWAk/33s8H8+9vg/fnm6P345ef9+eXn/fnl6P355ef9+eXn/fnl5/355uj9+ebo/fnm6P355ef9+eXn/fnl5/355ef9+uTm/eCerf5fJjvfPhMlH0cRJmuof4z+/9vk/Yxncv03JDr9QStE/T4pQf0/KUH9PylB/T8qQfw/KkH8PypB/D8qQf00ITT9Wys7/etykv3rcpD97YOd/fWTqf3weZb9xlt3/aFabv35tcX97p6w/dZaev3ETWr914KV/fy7yv38uMf9/LfG/fyzwv38ssL9",
            "/LLC/fyzwv38s8L9/LTD/fy1w/39ssP954uh/V4hMf1mLzn95bi3/f7h3f383tv9/N7a/fze2v383tr9/N7Z/fze2v383tr9/N7Z/fzd2f383dn9/N3Z/fzd2f383dn9/N3Z/fze2v3839r9/N/b/fzf2/383tr9/N7a/fze2/3839z9/uPg/dKrqv21Vlv995SX/fugof38oqH9/KOi/fyjov37oqL9/KOi/fmgn/3nf4L92WVr/dlma/2jPkb9qnd6/fvg3f384N39/N7a/fze2v383tr9/N3Z/fzb1/392tX9/NjS/ey5t/3Tc3j91j9Q/bUoPP2MPkr90bq9/f3y8/387/D9/O7v/eu1uP3VbXH97LCu/f7c1/23iIn9Zyo4/dmfrP39ztj9+8vV/fzN1/37ztj9+8/Y/fvP2P380dn9/NHZ/fzS2v38zdf9+8DN/fzAzPz2xND9t2F2/dl6kv38w8/9/MTP/fvCz/36qrz9/MfT/PvR2/yOYXL5",
            "Qg8kV0MVKwA8CB4qe0Za5npCWNUyABUZSRYrAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB4ZGsAKwAAAFElNghLGCsoQBIkU0ARJI1ZHzTfn2h5/vHa3vz55ej9+OTn/fnl5/355ef9+eXn/fnl5/355ef9+ebo/fnm6P355uj9+OXo/fjl5/355ef9+eXn/frl6P3drLj+WiQ53EYcLh1NFSuEtYuZ///W4P1wV2D9Oyc//UErRP1AK0L9QCpB/T8pQf0+KUD8PylA/D8pQP0/KkH9NSI2/VcqOf3qdJP96G6N/fSVq/36oLT973mW/ex0kv2oTGT9y4mZ/fmxwv3ZZIL90FRy/cdZc/3robL9/LnI/fu4x/38tsX9/LPC/fyzwv38tML9/LTD/fy0w/38tMP9/LPC/fqvv/2NS1v9",
            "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",
            "+eXn/fnl6P355uf9+eXo/fnl5/355ef9+eXn/fnm6P355uf9+ebo/fnm6P355uj969bb/Wo9UPNFFSp0Xic82Nm0vv790tv8/MfU/fzG0/38wc/9+67A/PzAzvz8wc7896S4/dBde/3md5H9/ZKr/ed2kv2fQVv9cUJO/eServ39p7r9/Ka4/fyluP38prj9+JGo/fN6l/3ye5n98XeX/b1Maf2tT2f9p1Bl/dxyjP3ubpD83Fl8/MtWcv3fjJ/9+7jH/fy4xv38t8X9/LXE/fy1xP38tcT9/LbE/f22xf3rqLn9gj1R/dFae/3pbI39rU1l/WQqN/23kZP9+93a/f3f2/383tr9/N7a/fze2v383tr9/N7a/fze2v383tv9/N7a/fze2v383tr9/N7a/fze2/383tv9/N7b/fzf2/394d396bm4/eqMjv39oqL9/KGh/fuhof37oqL9+6Oi/fujo/37o6L9+6Ki/fuiov37oaH9/KGi/bxjZv3Ak5P9",
            "/OHe/fve2/383tr9/N7a/fzd2P3829b9/NnU/fzW0f381M/9/MvH/fy9uf38vrr9+725/fu5tf38vrr9/b65/f7Dvv3yuLP9vnB3/aZXZ/3JeIn97p2t/fq9y/38yNP9/MfS/fzG0v38x9L9/MfS/fzH0/38x9P99rDB/fewwf38v8z9+77L/fu+y/38v8z88rLB/NqGmvy3X3f8fy1F/Omesfz8yNP9/MbS/fq6yf37xtH9/c3W/Oe5xf1lMUXmTxkui41IXvB7PVLMNAcaG0UUJwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABRIjYARRgsFlkmOtHWucL/++jq/fnm6P355+j9+efp/fnn6P355uj9+efp/fnm6P355ej9",
            "+eXn/fnm6P355uj9++nr/c60u/5WIjjaTBctpZNfcfv51N38+8nU/fvH0/38xtP9+7bG/fu5yf38xtP9/MPQ/fOdsv3NVXX97H6Z/fiLpP3qbo3962+P/famuP37qrv9/KW4/fymuP38prj9/Ka5/fmWrP3ye5f98nuY/fJ7mf3DVG7943iS/cReef2nRV795nKP/eFhgv3dXX/9zFFw/dd9kv33tMP9/brI/fy3xv38tsT9/LbE/fu2xf38tsX9/rjI/axuf/2iQ1786m+O/Olvjv21Umv9XiYz/aN8f/332tb9/eDc/fze2/383tr9/N7a/fze2v383tr9/N7b/fze2v383tr9/N7a/fzf2/383tv9/N7b/fze2/383tv9/eHc/fHLyP3miY39/KGj/fyhof37oaH9+6Ki/fujo/37o6P9+6Ki/fuiov38oqL9/KKi/d2Dhf29gYL999rX/fzf2/383tv9/N7a/fzd2f383dj9/NvX/fzZ1f3819L9",
            "/NXQ/fzQy/37vrr9/MO+/fu2sv38uLT9+bWx/eufn/3noKH92pKU/b5zfP27dYP96Kq4/fzH0/38ydT9/MfT/fzH0vz8x9L9/MjT/fzI0/34u8n97pKo/e+Ko/36usj9+7/L/fu+y/38vsv9/L/M/OmfsPzomKv8iTxS/HYpQPzsorX8/MjT/fzH0v36vcr9+8jT/f3M1v3arbn9XyY7+YlAVvaZTmX1UBovXmQkOwBMHDIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAARhMpAEIOJDpyPlLt7NXa/fro6f354eT9+dbc/fnN1f36x9H9+sfR/frN1v352d79+ePm/fnm6P355uj9+ebo/frn6f2he4f9Txct22UqQObWrbj+",
            "/dHb/fvH0/37ydT9+77L/fu0xf38xNH9/MbS/fzD0P3qjqX9z1d1/fOFoP30gJz95meH/fOmuP38wM39+6W4/fykt/z8pbj8/Ka5/fynuv35mK7983yY/fN8mfzwepj8vVJs/Ol5lf32hKD912+J/cxkff3cX3/93Vx+/dxZfP3KUG79vG6B/e6wvv3+u8r9/LfG/fy1xP38tcT9/LXE/f22xf3morP8hz9U/dZigP3obo796G2N/cFWcv1mJzf8kmht/PLRzvz94Nz9/N7a/fze2v383tr9/N7a/fze2/383tv9/N7b/fze2v383tv9/N7b/fzf2/383tv9/N7a/fzf2/363Nn95pmb/fibnf38oaL9/KGi/fyjo/38o6P9/KOi/fuiov38o6P9/aSk/eWKjP3Kh4n99NXS/f3g3P383tv9/N/b/fze2/383dn9/N3Y/fzc2P3929b9/NnU/fzW0f380s39/MnE/fzKxf38u7b9/L65/fqzsP3Tg4j9",
            "wnF8/eClr/30v8v9/svX/f7J1f39xtP9/cjT/f3I1P39yNP9/MbS/fe6yP3umq795XWR/ehykP34rb79/L/M/fy/zP37v8v9+7/L/fm4xv3xprf81IWY/WMiOOpxLULw66m6/fzJ1P37x9L9+8DN/fvI1P3+y9f9xJSi/Hk1S/yvWnL9XSQ5mC8FGglGFSoAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAazZKAAAAAABNEyqIoHKB//re5P36x9L9+rHC/fqnuv36o7f9+qK2/fqhtf37orb9+qe5/fq4xv361tz9+ebo/fro6fzr1dn9azxO/EcRJvmgbn78+tbd/fvJ1f37yNT9/MTR/fuwwf38ws/9/MbS/fzG0/38wtD9",
            "3XiR/dljf/33i6T97XOQ/eyEnf37x9P9+6+//fujtvz8pLf8+6W3/PynuP38p7n9+Jas/fN8mP30fZr87HeT/LlQafzsfpn99Yih/faLpP3md5P91FR3/dtafP3cXX7931+A/apCXP2GRlf82Zio/f24yP39t8b9/LXE/fy0w/38tcP9/bbF/Ld1h/2fRF395myN/eVtjPzob479yV96/FMZJvyZW2H88sfE/fzf2/383tv9/N7b/fze2v383tr9/N7b/fzf2/3839v9/N/b/fzf2/3839v9/N/b/fze2v3839v9/eHd/fLFw/3vkpT9+6Ch/fyiov37oaL9/KKi/fyjo/38oqL9+Z6f/eKKi/3Wl5f99dbT/f3g3P3839v9/N7b/fze2/383tr9/N3Z/fzd2f383dn9/NzX/fzZ1f3819L9/NTP/fzRzP38z8r9/MbB/fzHwf38wLv9+cTA/diVmP3BeIH9zIuY/d+ls/3suMT977fE/e+1w/zqrrz9",
            "6Jmr/eGDmf3gb4v95WiI/edri/3zm7H9/MDN/fzAzP38wM39/L/M/fy/zP33r8D9962+/JlOZPpQHDCReDpO1Ou0wv78ydP9+8bR/fvF0f38ytb9/s7Z/al4if1nKT/+ai1DrjoNIBdDEiYAUzM6AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAE0ZLQBIFSkgXiQ51dWhrv/8s8T9+qO3/fuitv36o7f9+qS3/fqjt/37o7b8+6K2/Pujtvz7o7b9+6q8/frR2f376uz9w6Wu/UkVKfxnMkX85b/J/P3Q2v37yNT9/MbS/fuuwP37ucj9/MbS/fzG0v38x9P9+brI/dBgfP3nc5D984Cb/ep3kv34vsr9/LvJ/fujtv38pbb9",
            "/KW3/PymuPz8prj9/Ka4/fePp/3yepf99H2a/OZzjvy6U2v88IKd/fSHof30h6H973mY/dtafv3bXH793V+A/d5egP25R2b9TRIi/F8lNfy0dYX89LPC/f64x/38tMP9/LTC/fy1xPzyrL39lVFl/chcef3qcZD863CP/ctdevxCEh/8dzY//OOUl/3zvr39+9vY/fzg3P383tr9/N3a/fze2v3839v9/N/b/fzf2/383tr9/N7a/fze2v383tr9/N7a/fzf2/3839v99r69/feen/36nJz9+56d/fufn/36np/98ZeZ/eGXmP3nuLf9+t3Z/f3f2/383tv9/N7b/fze2v383tr9/N7a/fve2v383dn9/N3Y/fzc1/382tX9/NjT/fzW0f381M/9/NLN/fzQy/38z8n9/M3H/fzMxv39y8X97be0/atjaf1lIS/9hTlK/Yk/Uf16NUX9q0pg/d5igP3mbIn96W2M/eptjP3wiKH9+7vK/fzAzf38wM39",
            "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",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==",
        })
    end
    local ok = pcall(function()
        local dims = Vector2.new(184,160)
        sprite = game:GetService("AssetService"):CreateEditableImage({Size=dims})
        if not sprite then return end
        sprite:WritePixelsBuffer(Vector2.zero,dims,unpackRGBA(artwork()))
        portrait.ImageContent=Content.fromObject(sprite)
        fallback.Visible=false
    end)
    if not ok or not sprite then
        if OBS_DEBUG then warn("Neko UI: arte vetorial ativa.") end
    end
end


-- Floating top button (bounty-style, pink theme)
-- [ObsPatch v1] pop ao aparecer, arrasto com spring, destruido no Cleanup.
do
    for _, container in ipairs({ gui.Parent, lp:FindFirstChildOfClass("PlayerGui"), game:GetService("CoreGui") }) do
        pcall(function()
            local old = container and container:FindFirstChild("ObsFarm_OpenButton")
            if old then old:Destroy() end
        end)
    end
    openGui = Instance.new("ScreenGui")
    openGui.Name = "ObsFarm_OpenButton"
    openGui.ResetOnSpawn = false
    openGui.IgnoreGuiInset = true
    openGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    openGui.DisplayOrder = 10005
    openGui.Parent = gui.Parent
    pcall(function() if syn and syn.protect_gui then syn.protect_gui(openGui) end end)

    openBtn = Instance.new("TextButton")
    openBtn.Name = "OpenButton"
    openBtn.AutoButtonColor = false
    openBtn.Text = ""
    openBtn.AnchorPoint = Vector2.new(0.5, 0)
    local ox = tonumber(Settings.openBtnX)
    local oy = tonumber(Settings.openBtnY)
    if ox and oy then
        openBtn.Position = UDim2.fromOffset(ox, oy)
        openBtn.AnchorPoint = Vector2.new(0, 0)
    else
        openBtn.Position = UDim2.new(0.5, 0, 0, 6)
    end
    openBtn.Size = UDim2.fromOffset(0, 44)
    openBtn.AutomaticSize = Enum.AutomaticSize.X
    openBtn.BackgroundColor3 = rgb(28, 22, 36)
    openBtn.BackgroundTransparency = 0.12
    openBtn.BorderSizePixel = 0
    openBtn.ZIndex = 100
    openBtn.Visible = false
    openBtn.Parent = openGui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = openBtn

    local stroke = Instance.new("UIStroke")
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Thickness = 2
    stroke.Color = Color3.new(1, 1, 1)
    stroke.Parent = openBtn

    gradStroke = Instance.new("UIGradient")
    gradStroke.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, rgb(246, 164, 221)),
        ColorSequenceKeypoint.new(0.45, rgb(203, 143, 244)),
        ColorSequenceKeypoint.new(1, rgb(187, 125, 245)),
    })
    gradStroke.Parent = stroke

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 14)
    pad.PaddingRight = UDim.new(0, 18)
    pad.Parent = openBtn

    local list = Instance.new("UIListLayout")
    list.FillDirection = Enum.FillDirection.Horizontal
    list.VerticalAlignment = Enum.VerticalAlignment.Center
    list.Padding = UDim.new(0, 8)
    list.SortOrder = Enum.SortOrder.LayoutOrder
    list.Parent = openBtn

    local icon = Instance.new("ImageLabel")
    icon.BackgroundTransparency = 1
    icon.Size = UDim2.fromOffset(20, 20)
    icon.Image = "rbxassetid://10709782497"
    icon.ImageColor3 = rgb(242, 203, 255)
    icon.LayoutOrder = 1
    icon.ZIndex = 101
    icon.Parent = openBtn

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromOffset(0, 44)
    label.AutomaticSize = Enum.AutomaticSize.X
    label.Font = Enum.Font.GothamBold
    label.TextSize = 14
    label.TextColor3 = rgb(236, 230, 247)
    label.Text = "Zzk hub"
    label.LayoutOrder = 2
    label.ZIndex = 101
    label.Parent = openBtn

    openScale = Instance.new("UIScale")
    openScale.Scale = 1
    openScale.Parent = openBtn

    local drag = { active = false, moved = false, start = nil, origin = nil, goal = nil }
    openBtn.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            drag.active, drag.moved, drag.goal = true, false, nil
            drag.start = input.Position
            drag.origin = openBtn.AbsolutePosition
            spring(openScale, { Scale = 0.94 }, 6, 1)
        end
    end)
    listen(UIS.InputChanged, function(input)
        if not drag.active then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local delta = input.Position - drag.start
        if not drag.moved and delta.Magnitude > 4 then
            drag.moved = true
            -- troca o ancoramento sem saltar: fixa a posicao atual em pixels antes do spring
            local at = openBtn.AbsolutePosition
            setNow(openBtn, { Position = UDim2.fromOffset(at.X, at.Y) })
            openBtn.AnchorPoint = Vector2.new(0, 0)
        end
        if drag.moved then
            local vp = openGui.AbsoluteSize
            if vp.X <= 0 then
                local cam = workspace.CurrentCamera
                vp = cam and cam.ViewportSize or Vector2.new(1920, 1080)
            end
            local nx = math.clamp(drag.origin.X + delta.X, 0, math.max(0, vp.X - openBtn.AbsoluteSize.X))
            local ny = math.clamp(drag.origin.Y + delta.Y, 0, math.max(0, vp.Y - openBtn.AbsoluteSize.Y))
            drag.goal = Vector2.new(nx, ny)
            spring(openBtn, { Position = UDim2.fromOffset(nx, ny) }, 9, 1)
        end
    end)
    listen(UIS.InputEnded, function(input)
        if not drag.active then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
        drag.active = false
        spring(openScale, { Scale = 1 }, 4, 0.45)
        if drag.moved then
            if drag.goal then
                Settings.openBtnX = drag.goal.X
                Settings.openBtnY = drag.goal.Y
                saveSettings()
            end
        else
            reveal(true)
        end
    end)

    -- RGB stroke spin (pink palette)
    listen(RunService.RenderStepped, function(dt)
        if openBtn.Visible then
            gradStroke.Rotation = (gradStroke.Rotation + dt * 90) % 360
        end
    end)
end

-- estado inicial: abre com a animacao, ou ja comeca minimizado (so o botao)
if Settings.startMinimized then
    hidden = true
    root.Visible = false
    openBtn.Visible = true
else
    reveal(true)
end
end
do
    local okUI, errUI = pcall(buildNekoUI)
    if not okUI then
        if OBS_DEBUG then warn("[ObsFarm] UI build failed: " .. tostring(errUI)) end
    end
end

task.defer(function()
    pcall(function()
        pollKenStatus(true)
        if type(updateKenLabel) == "function" then updateKenLabel() end
    end)
end)
if Settings.autoTeam then task.spawn(joinTeam) end
task.defer(function()
    pcall(function()
        if hasInstinctV2() then
            markV2Done("Observation V2: já possui — auto V2 off")
        end
    end)
end)
if Settings.v2 then setFarm("v2", true) end
if Settings.farm then setFarm("farm", true) end
