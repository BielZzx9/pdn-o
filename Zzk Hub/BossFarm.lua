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

local function equipWeapon()
    local char = lp.Character
    if not char or char:FindFirstChildOfClass("Tool") then return end
    local bp = lp:FindFirstChild("Backpack")
    if not bp then return end
    local want = Settings.weapon
    local function isMelee(n)
        n = n:lower()
        return n:find("combat") or n:find("black leg") or n:find("electro")
            or n:find("fishman") or n:find("dragon") or n:find("superhuman")
            or n:find("death step") or n:find("sharkman") or n:find("godhuman")
            or n:find("sanguine") or n:find("electric claw") or n:find("dragon talon")
    end
    for _, t in ipairs(bp:GetChildren()) do
        if t:IsA("Tool") then
            local n = t.Name
            if want == "Melee" and isMelee(n) then
                char.Humanoid:EquipTool(t) return
            elseif want == "Sword" and not n:lower():find("fruit") and not isMelee(n) then
                char.Humanoid:EquipTool(t) return
            elseif want == "Fruit" and (n:lower():find("fruit") or t:GetAttribute("WeaponType") == "Blox Fruit") then
                char.Humanoid:EquipTool(t) return
            end
        end
    end
    local first = bp:FindFirstChildOfClass("Tool")
    if first then char.Humanoid:EquipTool(first) end
end

local function getHRP()
    local char = lp.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

-- ─────────────────────────────────────────────
-- Movement
-- ─────────────────────────────────────────────
local floatBV, noclipConn, moving

local function stopMover()
    moving = false
    if floatBV then pcall(function() floatBV:Destroy() end) floatBV = nil end
    if noclipConn then noclipConn:Disconnect() noclipConn = nil end
end

local function startNoclip()
    if noclipConn then return end
    noclipConn = RunService.Stepped:Connect(function()
        local char = lp.Character
        if not char then return end
        for _, p in ipairs(char:GetDescendants()) do
            if p:IsA("BasePart") then p.CanCollide = false end
        end
    end)
end

local function toTarget(cf)
    local hrp = getHRP()
    if not hrp then return end
    stopMover()
    moving = true
    startNoclip()
    floatBV = Instance.new("BodyVelocity")
    floatBV.Name = "ZzkFloat"
    floatBV.MaxForce = Vector3.new(1e5, 1e5, 1e5)
    floatBV.Velocity = Vector3.zero
    floatBV.Parent = hrp
    local speed = math.clamp(tonumber(Settings.speed) or 320, 80, 650)
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if not moving or not hrp.Parent then
            if conn then conn:Disconnect() end
            stopMover()
            return
        end
        local pos = hrp.Position
        local target = cf.Position
        local dist = (target - pos).Magnitude
        if dist < 5 then
            hrp.CFrame = cf
            floatBV.Velocity = Vector3.zero
            if conn then conn:Disconnect() end
            stopMover()
            return
        end
        local dir = (target - pos).Unit
        floatBV.Velocity = dir * speed
        hrp.CFrame = CFrame.new(pos, pos + dir)
    end)
end

local lastAttack = 0
local function AttackAOE(range)
    range = range or 70
    local now = tick()
    if now - lastAttack < 0.11 then return end
    lastAttack = now
    local hrp = getHRP()
    local char = lp.Character
    if not hrp or not char then return end
    local enemies = workspace:FindFirstChild("Enemies")
    if not enemies then return end
    local targets = {}
    for _, mob in ipairs(enemies:GetChildren()) do
        local mhrp = mob:FindFirstChild("HumanoidRootPart")
        local hum  = mob:FindFirstChildOfClass("Humanoid")
        if mhrp and hum and hum.Health > 0 and (mhrp.Position - hrp.Position).Magnitude <= range then
            table.insert(targets, mhrp)
        end
    end
    if #targets == 0 then return end
    pcall(function()
        local ra = getNetRemote("RegisterAttack")
        local rh = getNetRemote("RegisterHit")
        if ra then ra:FireServer() end
        if rh then
            for _, th in ipairs(targets) do rh:FireServer(th, {}) end
        end
    end)
    local tool = char:FindFirstChildOfClass("Tool")
    if tool then pcall(function() tool:Activate() end) end
end

-- ─────────────────────────────────────────────
-- Boss detection (live only — no blind hunt)
-- ─────────────────────────────────────────────
local function findLiveBoss(name)
    local enemies = workspace:FindFirstChild("Enemies")
    if not enemies then return nil end
    local b = enemies:FindFirstChild(name)
    if b then
        local hum = b:FindFirstChildOfClass("Humanoid")
        local hrp = b:FindFirstChild("HumanoidRootPart")
        if hum and hrp and hum.Health > 0 then return b end
    end
    for _, m in ipairs(enemies:GetChildren()) do
        if m.Name:lower():find(name:lower(), 1, true) then
            local hum = m:FindFirstChildOfClass("Humanoid")
            local hrp = m:FindFirstChild("HumanoidRootPart")
            if hum and hrp and hum.Health > 0 then return m end
        end
    end
    return nil
end

local function isBossSpawned(name)
    return findLiveBoss(name) ~= nil
end

local function getSpawnPosition(name)
    local wo = workspace:FindFirstChild("_WorldOrigin")
    local spawns = wo and wo:FindFirstChild("EnemySpawns")
    if spawns then
        local prefix = name .. " ["
        for _, p in ipairs(spawns:GetChildren()) do
            if p.Name:sub(1, #prefix) == prefix or p.Name == name then
                if p:IsA("BasePart") then return p.Position end
                local ok, piv = pcall(function() return p:GetPivot().Position end)
                if ok then return piv end
            end
        end
    end
    return BOSS_POS[name]
end

local hopping = false
local function HopServer()
    if hopping then return end
    hopping = true
    notify("Hop", "Procurando servidor...")
    task.spawn(function()
        local placeId = game.PlaceId
        local ok, servers = pcall(function()
            return HttpService:JSONDecode(game:HttpGet(
                ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(placeId)
            ))
        end)
        if ok and servers and servers.data then
            for _, s in ipairs(servers.data) do
                if s.playing and s.maxPlayers and s.playing < s.maxPlayers and s.id ~= game.JobId then
                    local tOk = pcall(function()
                        TeleportService:TeleportToPlaceInstance(placeId, s.id, lp)
                    end)
                    if tOk then task.wait(2) end
                end
            end
        end
        pcall(function() TeleportService:Teleport(placeId, lp) end)
        hopping = false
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

-- ─────────────────────────────────────────────
-- Theme
-- ─────────────────────────────────────────────
local Theme = {
    bg        = Color3.fromRGB(18, 18, 28),
    card      = Color3.fromRGB(24, 24, 38),
    cardHover = Color3.fromRGB(32, 32, 50),
    accent    = Color3.fromRGB(138, 92, 246),
    text      = Color3.fromRGB(240, 240, 250),
    textDim   = Color3.fromRGB(155, 155, 175),
    stroke    = Color3.fromRGB(50, 45, 75),
    toggleOff = Color3.fromRGB(55, 55, 70),
}

local connections = {}
local function connect(sig, fn)
    local c = sig:Connect(fn)
    table.insert(connections, c)
    return c
end

local screen, mainWin, toastFrame
local currentTab = "Boss"
local WIN_W, WIN_H = 420, 340

local function tween(obj, props, t, style, dir)
    local tw = TweenService:Create(obj, TweenInfo.new(t or 0.2, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), props)
    tw:Play()
    return tw
end

local function corner(parent, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 10)
    c.Parent = parent
    return c
end

local function stroke(parent, color, th)
    local s = Instance.new("UIStroke")
    s.Color = color or Theme.stroke
    s.Thickness = th or 1
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = parent
    return s
end

function notify(title, msg)
    if not Settings.notifications or not toastFrame then return end
    local card = Instance.new("Frame")
    card.Size = UDim2.new(0, 260, 0, 62)
    card.BackgroundColor3 = Theme.card
    card.BorderSizePixel = 0
    card.Parent = toastFrame
    corner(card, 12)
    stroke(card, Theme.accent, 1.4)
    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(1, 0, 0, 3)
    bar.Position = UDim2.new(0, 0, 1, -3)
    bar.BackgroundColor3 = Theme.accent
    bar.BorderSizePixel = 0
    bar.Parent = card
    local icon = Instance.new("TextLabel")
    icon.Size = UDim2.new(0, 26, 0, 26)
    icon.Position = UDim2.new(0, 12, 0, 10)
    icon.BackgroundTransparency = 1
    icon.Text = "OK"
    icon.TextColor3 = Theme.accent
    icon.TextSize = 14
    icon.Font = Enum.Font.GothamBold
    icon.Parent = card
    local t = Instance.new("TextLabel")
    t.Size = UDim2.new(1, -55, 0, 18)
    t.Position = UDim2.new(0, 42, 0, 10)
    t.BackgroundTransparency = 1
    t.Text = title
    t.TextColor3 = Theme.text
    t.TextSize = 13
    t.Font = Enum.Font.GothamBold
    t.TextXAlignment = Enum.TextXAlignment.Left
    t.Parent = card
    local m = Instance.new("TextLabel")
    m.Size = UDim2.new(1, -55, 0, 16)
    m.Position = UDim2.new(0, 42, 0, 30)
    m.BackgroundTransparency = 1
    m.Text = msg
    m.TextColor3 = Theme.textDim
    m.TextSize = 11
    m.Font = Enum.Font.Gotham
    m.TextXAlignment = Enum.TextXAlignment.Left
    m.Parent = card
    task.delay(2.8, function()
        if card and card.Parent then
            tween(card, { BackgroundTransparency = 1 }, 0.25)
            task.wait(0.25)
            card:Destroy()
        end
    end)
end

-- ─────────────────────────────────────────────
-- UI helpers
-- ─────────────────────────────────────────────
local function makeToggle(parent, y, label, key, onChange)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -28, 0, 34)
    row.Position = UDim2.new(0, 14, 0, y)
    row.BackgroundTransparency = 1
    row.Parent = parent

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(0.7, 0, 1, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = label
    lbl.TextColor3 = Theme.text
    lbl.TextSize = 13
    lbl.Font = Enum.Font.Gotham
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local track = Instance.new("Frame")
    track.Size = UDim2.new(0, 42, 0, 22)
    track.Position = UDim2.new(1, -42, 0.5, -11)
    track.BackgroundColor3 = Settings[key] and Theme.accent or Theme.toggleOff
    track.BorderSizePixel = 0
    track.Parent = row
    corner(track, 11)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, 16, 0, 16)
    knob.Position = Settings[key] and UDim2.new(1, -19, 0.5, -8) or UDim2.new(0, 3, 0.5, -8)
    knob.BackgroundColor3 = Color3.new(1, 1, 1)
    knob.BorderSizePixel = 0
    knob.Parent = track
    corner(knob, 8)

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 1, 0)
    btn.BackgroundTransparency = 1
    btn.Text = ""
    btn.Parent = row

    btn.MouseButton1Click:Connect(function()
        Settings[key] = not Settings[key]
        local on = Settings[key]
        tween(track, { BackgroundColor3 = on and Theme.accent or Theme.toggleOff }, 0.16)
        tween(knob, {
            Position = on and UDim2.new(1, -19, 0.5, -8) or UDim2.new(0, 3, 0.5, -8)
        }, 0.16)
        saveSettings()
        if onChange then onChange(on) end
    end)
    return row
end

local function makeDropdown(parent, y, label, options, current, onSelect)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -28, 0, 34)
    row.Position = UDim2.new(0, 14, 0, y)
    row.BackgroundTransparency = 1
    row.ZIndex = 10
    row.Parent = parent

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(0.35, 0, 1, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = label
    lbl.TextColor3 = Theme.text
    lbl.TextSize = 13
    lbl.Font = Enum.Font.Gotham
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local dropBtn = Instance.new("TextButton")
    dropBtn.Size = UDim2.new(0, 160, 0, 28)
    dropBtn.Position = UDim2.new(1, -160, 0.5, -14)
    dropBtn.BackgroundColor3 = Theme.bg
    dropBtn.BorderSizePixel = 0
    dropBtn.Text = "  " .. tostring(current) .. "  v"
    dropBtn.TextColor3 = Theme.text
    dropBtn.TextSize = 12
    dropBtn.Font = Enum.Font.Gotham
    dropBtn.TextXAlignment = Enum.TextXAlignment.Left
    dropBtn.AutoButtonColor = false
    dropBtn.ZIndex = 11
    dropBtn.Parent = row
    corner(dropBtn, 8)
    stroke(dropBtn, Theme.stroke, 1)

    local dropList = Instance.new("Frame")
    dropList.Size = UDim2.new(0, 160, 0, 0)
    dropList.Position = UDim2.new(1, -160, 0.5, 16)
    dropList.BackgroundColor3 = Theme.bg
    dropList.BorderSizePixel = 0
    dropList.ClipsDescendants = true
    dropList.Visible = false
    dropList.ZIndex = 50
    dropList.Parent = row
    corner(dropList, 8)
    stroke(dropList, Theme.stroke, 1)

    local dropScroll = Instance.new("ScrollingFrame")
    dropScroll.Size = UDim2.new(1, 0, 1, 0)
    dropScroll.BackgroundTransparency = 1
    dropScroll.BorderSizePixel = 0
    dropScroll.ScrollBarThickness = 3
    dropScroll.ScrollBarImageColor3 = Theme.accent
    dropScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    dropScroll.ZIndex = 51
    dropScroll.Parent = dropList
    local dropLayout = Instance.new("UIListLayout")
    dropLayout.Parent = dropScroll

    local open = false
    local function rebuild()
        for _, ch in ipairs(dropScroll:GetChildren()) do
            if ch:IsA("TextButton") then ch:Destroy() end
        end
        for i, opt in ipairs(options) do
            local b = Instance.new("TextButton")
            b.Size = UDim2.new(1, 0, 0, 28)
            b.BackgroundColor3 = Theme.bg
            b.BorderSizePixel = 0
            b.Text = "  " .. opt
            b.TextColor3 = Theme.text
            b.TextSize = 12
            b.Font = Enum.Font.Gotham
            b.TextXAlignment = Enum.TextXAlignment.Left
            b.ZIndex = 52
            b.LayoutOrder = i
            b.AutoButtonColor = false
            b.Parent = dropScroll
            b.MouseEnter:Connect(function() b.BackgroundColor3 = Theme.cardHover end)
            b.MouseLeave:Connect(function() b.BackgroundColor3 = Theme.bg end)
            b.MouseButton1Click:Connect(function()
                dropBtn.Text = "  " .. opt .. "  v"
                open = false
                tween(dropList, { Size = UDim2.new(0, 160, 0, 0) }, 0.15)
                task.delay(0.15, function() dropList.Visible = false end)
                if onSelect then onSelect(opt) end
            end)
        end
        dropScroll.CanvasSize = UDim2.new(0, 0, 0, #options * 28)
    end
    rebuild()

    dropBtn.MouseButton1Click:Connect(function()
        open = not open
        if open then
            rebuild()
            dropList.Visible = true
            local h = math.min(#options * 28, 160)
            tween(dropList, { Size = UDim2.new(0, 160, 0, h) }, 0.18)
        else
            tween(dropList, { Size = UDim2.new(0, 160, 0, 0) }, 0.15)
            task.delay(0.15, function() dropList.Visible = false end)
        end
    end)

    return {
        set = function(v)
            dropBtn.Text = "  " .. tostring(v) .. "  v"
        end,
    }
end

local function makeSlider(parent, y, label, key, minV, maxV, step)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -28, 0, 40)
    row.Position = UDim2.new(0, 14, 0, y)
    row.BackgroundTransparency = 1
    row.Parent = parent

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(0.55, 0, 0, 16)
    lbl.BackgroundTransparency = 1
    lbl.Text = label
    lbl.TextColor3 = Theme.text
    lbl.TextSize = 12
    lbl.Font = Enum.Font.Gotham
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local valLbl = Instance.new("TextLabel")
    valLbl.Size = UDim2.new(0.4, 0, 0, 16)
    valLbl.Position = UDim2.new(0.6, 0, 0, 0)
    valLbl.BackgroundTransparency = 1
    valLbl.Text = tostring(Settings[key] or minV)
    valLbl.TextColor3 = Theme.accent
    valLbl.TextSize = 12
    valLbl.Font = Enum.Font.GothamBold
    valLbl.TextXAlignment = Enum.TextXAlignment.Right
    valLbl.Parent = row

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, 0, 0, 6)
    track.Position = UDim2.new(0, 0, 0, 24)
    track.BackgroundColor3 = Theme.toggleOff
    track.BorderSizePixel = 0
    track.Parent = row
    corner(track, 3)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.new(0, 0, 1, 0)
    fill.BackgroundColor3 = Theme.accent
    fill.BorderSizePixel = 0
    fill.Parent = track
    corner(fill, 3)

    local function setVal(v)
        v = math.clamp(math.floor(v / step + 0.5) * step, minV, maxV)
        Settings[key] = v
        valLbl.Text = tostring(v)
        local pct = (v - minV) / (maxV - minV)
        fill.Size = UDim2.new(pct, 0, 1, 0)
        saveSettings()
    end
    setVal(Settings[key] or minV)

    local dragging = false
    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            local rel = math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
            setVal(minV + rel * (maxV - minV))
        end
    end)
    connect(UIS.InputChanged, function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            local rel = math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
            setVal(minV + rel * (maxV - minV))
        end
    end)
    connect(UIS.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end

-- ─────────────────────────────────────────────
-- Build UI (tabs, fixed size — like reference)
-- ─────────────────────────────────────────────
local function buildUI()
    if screen then screen:Destroy() end

    screen = Instance.new("ScreenGui")
    screen.Name = "ZzkHub"
    screen.ResetOnSpawn = false
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    screen.IgnoreGuiInset = true
    pcall(function() screen.Parent = game:GetService("CoreGui") end)
    if not screen.Parent then screen.Parent = lp:WaitForChild("PlayerGui") end

    toastFrame = Instance.new("Frame")
    toastFrame.Name = "Toasts"
    toastFrame.Size = UDim2.new(0, 280, 1, -40)
    toastFrame.Position = UDim2.new(1, -300, 0, 20)
    toastFrame.BackgroundTransparency = 1
    toastFrame.Parent = screen
    local list = Instance.new("UIListLayout")
    list.Padding = UDim.new(0, 8)
    list.VerticalAlignment = Enum.VerticalAlignment.Bottom
    list.Parent = toastFrame

    mainWin = Instance.new("Frame")
    mainWin.Name = "Main"
    mainWin.Size = UDim2.new(0, WIN_W, 0, WIN_H)
    mainWin.Position = UDim2.new(0.5, -WIN_W / 2, 0.35, -WIN_H / 2)
    mainWin.BackgroundColor3 = Theme.bg
    mainWin.BorderSizePixel = 0
    mainWin.ClipsDescendants = true
    mainWin.Parent = screen
    corner(mainWin, 14)
    stroke(mainWin, Theme.stroke, 1)

    -- header
    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 48)
    header.BackgroundTransparency = 1
    header.Parent = mainWin

    local logoBg = Instance.new("Frame")
    logoBg.Size = UDim2.new(0, 28, 0, 28)
    logoBg.Position = UDim2.new(0, 14, 0, 10)
    logoBg.BackgroundColor3 = Theme.accent
    logoBg.BorderSizePixel = 0
    logoBg.Parent = header
    corner(logoBg, 8)

    local logoTxt = Instance.new("TextLabel")
    logoTxt.Size = UDim2.new(1, 0, 1, 0)
    logoTxt.BackgroundTransparency = 1
    logoTxt.Text = "Z"
    logoTxt.TextColor3 = Color3.new(1, 1, 1)
    logoTxt.TextSize = 16
    logoTxt.Font = Enum.Font.GothamBold
    logoTxt.Parent = logoBg

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(0, 90, 0, 18)
    title.Position = UDim2.new(0, 50, 0, 8)
    title.BackgroundTransparency = 1
    title.Text = "ZzkHub"
    title.TextColor3 = Theme.text
    title.TextSize = 15
    title.Font = Enum.Font.GothamBold
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = header

    local sub = Instance.new("TextLabel")
    sub.Size = UDim2.new(0, 100, 0, 14)
    sub.Position = UDim2.new(0, 50, 0, 26)
    sub.BackgroundTransparency = 1
    sub.Text = "Boss Farm"
    sub.TextColor3 = Theme.textDim
    sub.TextSize = 11
    sub.Font = Enum.Font.Gotham
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.Parent = header

    local function winBtn(txt, x, cb)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(0, 28, 0, 28)
        b.Position = UDim2.new(1, x, 0, 10)
        b.BackgroundColor3 = Theme.card
        b.BorderSizePixel = 0
        b.Text = txt
        b.TextColor3 = Theme.textDim
        b.TextSize = 14
        b.Font = Enum.Font.GothamBold
        b.AutoButtonColor = false
        b.Parent = header
        corner(b, 8)
        b.MouseEnter:Connect(function() tween(b, { BackgroundColor3 = Theme.cardHover }) end)
        b.MouseLeave:Connect(function() tween(b, { BackgroundColor3 = Theme.card }) end)
        b.MouseButton1Click:Connect(cb)
        return b
    end

    winBtn("-", -70, function() mainWin.Visible = false end)
    winBtn("X", -36, function()
        if env.BossFarm and env.BossFarm.Cleanup then env.BossFarm.Cleanup() end
    end)

    -- drag
    do
        local dragging, startPos, startMouse
        header.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                startMouse = input.Position
                startPos = mainWin.Position
            end
        end)
        connect(UIS.InputChanged, function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch) then
                local d = input.Position - startMouse
                mainWin.Position = UDim2.new(
                    startPos.X.Scale, startPos.X.Offset + d.X,
                    startPos.Y.Scale, startPos.Y.Offset + d.Y
                )
            end
        end)
        connect(UIS.InputEnded, function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end)
    end

    -- tabs
    local tabBar = Instance.new("Frame")
    tabBar.Size = UDim2.new(1, -28, 0, 32)
    tabBar.Position = UDim2.new(0, 14, 0, 52)
    tabBar.BackgroundTransparency = 1
    tabBar.Parent = mainWin

    local tabBoss, tabCfg
    local pageBoss, pageCfg
    local underline = Instance.new("Frame")
    underline.Size = UDim2.new(0, 90, 0, 2)
    underline.Position = UDim2.new(0, 0, 1, -2)
    underline.BackgroundColor3 = Theme.accent
    underline.BorderSizePixel = 0
    underline.Parent = tabBar

    local function selectTab(name)
        currentTab = name
        pageBoss.Visible = (name == "Boss")
        pageCfg.Visible = (name == "Config")
        tabBoss.TextColor3 = name == "Boss" and Theme.text or Theme.textDim
        tabCfg.TextColor3 = name == "Config" and Theme.text or Theme.textDim
        tween(underline, {
            Position = name == "Boss" and UDim2.new(0, 0, 1, -2) or UDim2.new(0, 110, 1, -2)
        }, 0.18)
    end

    tabBoss = Instance.new("TextButton")
    tabBoss.Size = UDim2.new(0, 100, 1, 0)
    tabBoss.BackgroundTransparency = 1
    tabBoss.Text = "  Boss Farm"
    tabBoss.TextColor3 = Theme.text
    tabBoss.TextSize = 13
    tabBoss.Font = Enum.Font.GothamBold
    tabBoss.TextXAlignment = Enum.TextXAlignment.Left
    tabBoss.AutoButtonColor = false
    tabBoss.Parent = tabBar
    tabBoss.MouseButton1Click:Connect(function() selectTab("Boss") end)

    tabCfg = Instance.new("TextButton")
    tabCfg.Size = UDim2.new(0, 120, 1, 0)
    tabCfg.Position = UDim2.new(0, 110, 0, 0)
    tabCfg.BackgroundTransparency = 1
    tabCfg.Text = "  Configuracoes"
    tabCfg.TextColor3 = Theme.textDim
    tabCfg.TextSize = 13
    tabCfg.Font = Enum.Font.Gotham
    tabCfg.TextXAlignment = Enum.TextXAlignment.Left
    tabCfg.AutoButtonColor = false
    tabCfg.Parent = tabBar
    tabCfg.MouseButton1Click:Connect(function() selectTab("Config") end)

    -- content area
    local content = Instance.new("Frame")
    content.Size = UDim2.new(1, -28, 1, -120)
    content.Position = UDim2.new(0, 14, 0, 90)
    content.BackgroundTransparency = 1
    content.Parent = mainWin

    -- ── Boss page ──
    pageBoss = Instance.new("Frame")
    pageBoss.Size = UDim2.new(1, 0, 1, 0)
    pageBoss.BackgroundTransparency = 1
    pageBoss.Parent = content

    local secTitle = Instance.new("TextLabel")
    secTitle.Size = UDim2.new(1, 0, 0, 18)
    secTitle.BackgroundTransparency = 1
    secTitle.Text = "Boss Farm"
    secTitle.TextColor3 = Theme.text
    secTitle.TextSize = 14
    secTitle.Font = Enum.Font.GothamBold
    secTitle.TextXAlignment = Enum.TextXAlignment.Left
    secTitle.Parent = pageBoss

    local secDesc = Instance.new("TextLabel")
    secDesc.Size = UDim2.new(1, 0, 0, 14)
    secDesc.Position = UDim2.new(0, 0, 0, 18)
    secDesc.BackgroundTransparency = 1
    secDesc.Text = "Sea 3 · so bosses de timer natural"
    secDesc.TextColor3 = Theme.textDim
    secDesc.TextSize = 11
    secDesc.Font = Enum.Font.Gotham
    secDesc.TextXAlignment = Enum.TextXAlignment.Left
    secDesc.Parent = pageBoss

    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, 0, 0, 160)
    card.Position = UDim2.new(0, 0, 0, 40)
    card.BackgroundColor3 = Theme.card
    card.BorderSizePixel = 0
    card.Parent = pageBoss
    corner(card, 12)
    stroke(card, Theme.stroke, 1)

    makeDropdown(card, 10, "Boss", BOSS_NAMES, Settings.boss, function(opt)
        Settings.boss = opt
        saveSettings()
        notify("Boss", opt)
    end)

    local div1 = Instance.new("Frame")
    div1.Size = UDim2.new(1, -28, 0, 1)
    div1.Position = UDim2.new(0, 14, 0, 52)
    div1.BackgroundColor3 = Theme.stroke
    div1.BorderSizePixel = 0
    div1.Parent = card

    makeToggle(card, 58, "Auto Kill Boss", "autoKill", function(on)
        if on then
            startFarm()
            notify("Boss Farm", "Auto Kill Boss ativado.")
        else
            stopFarm()
            notify("Boss Farm", "Auto Kill Boss desativado.")
        end
    end)

    local div2 = Instance.new("Frame")
    div2.Size = UDim2.new(1, -28, 0, 1)
    div2.Position = UDim2.new(0, 14, 0, 98)
    div2.BackgroundColor3 = Theme.stroke
    div2.BorderSizePixel = 0
    div2.Parent = card

    makeToggle(card, 104, "Hop", "hop", function(on)
        notify("Boss Farm", on and "Hop ativado." or "Hop desativado.")
    end)

    local statusLbl = Instance.new("TextLabel")
    statusLbl.Size = UDim2.new(1, 0, 0, 16)
    statusLbl.Position = UDim2.new(0, 0, 0, 210)
    statusLbl.BackgroundTransparency = 1
    statusLbl.Text = "Status: Idle"
    statusLbl.TextColor3 = Theme.textDim
    statusLbl.TextSize = 11
    statusLbl.Font = Enum.Font.Gotham
    statusLbl.TextXAlignment = Enum.TextXAlignment.Left
    statusLbl.Parent = pageBoss

    task.spawn(function()
        while screen and screen.Parent do
            statusLbl.Text = "Status: " .. (statusText or "Idle")
            task.wait(0.4)
        end
    end)

    -- ── Config page ──
    pageCfg = Instance.new("Frame")
    pageCfg.Size = UDim2.new(1, 0, 1, 0)
    pageCfg.BackgroundTransparency = 1
    pageCfg.Visible = false
    pageCfg.Parent = content

    local cfgTitle = Instance.new("TextLabel")
    cfgTitle.Size = UDim2.new(1, 0, 0, 18)
    cfgTitle.BackgroundTransparency = 1
    cfgTitle.Text = "Configuracoes"
    cfgTitle.TextColor3 = Theme.text
    cfgTitle.TextSize = 14
    cfgTitle.Font = Enum.Font.GothamBold
    cfgTitle.TextXAlignment = Enum.TextXAlignment.Left
    cfgTitle.Parent = pageCfg

    local cfgDesc = Instance.new("TextLabel")
    cfgDesc.Size = UDim2.new(1, 0, 0, 14)
    cfgDesc.Position = UDim2.new(0, 0, 0, 18)
    cfgDesc.BackgroundTransparency = 1
    cfgDesc.Text = "Movimento, arma e interface"
    cfgDesc.TextColor3 = Theme.textDim
    cfgDesc.TextSize = 11
    cfgDesc.Font = Enum.Font.Gotham
    cfgDesc.TextXAlignment = Enum.TextXAlignment.Left
    cfgDesc.Parent = pageCfg

    local cfgCard = Instance.new("Frame")
    cfgCard.Size = UDim2.new(1, 0, 0, 200)
    cfgCard.Position = UDim2.new(0, 0, 0, 40)
    cfgCard.BackgroundColor3 = Theme.card
    cfgCard.BorderSizePixel = 0
    cfgCard.Parent = pageCfg
    corner(cfgCard, 12)
    stroke(cfgCard, Theme.stroke, 1)

    makeDropdown(cfgCard, 8, "Arma", WEAPONS, Settings.weapon, function(opt)
        Settings.weapon = opt
        saveSettings()
    end)

    makeSlider(cfgCard, 48, "Velocidade de voo", "speed", 100, 600, 10)
    makeSlider(cfgCard, 92, "Altura no boss", "height", 8, 40, 1)

    makeToggle(cfgCard, 136, "Auto Buso", "buso")
    makeToggle(cfgCard, 168, "Esperar spawn (nao voar vazio)", "waitSpawn")

    -- footer
    local footer = Instance.new("Frame")
    footer.Size = UDim2.new(1, -28, 0, 22)
    footer.Position = UDim2.new(0, 14, 1, -28)
    footer.BackgroundTransparency = 1
    footer.Parent = mainWin

    local keyHint = Instance.new("TextLabel")
    keyHint.Size = UDim2.new(0.5, 0, 1, 0)
    keyHint.BackgroundTransparency = 1
    keyHint.Text = "G  Ocultar/Mostrar"
    keyHint.TextColor3 = Theme.textDim
    keyHint.TextSize = 11
    keyHint.Font = Enum.Font.Gotham
    keyHint.TextXAlignment = Enum.TextXAlignment.Left
    keyHint.Parent = footer

    local ver = Instance.new("TextLabel")
    ver.Size = UDim2.new(0.5, 0, 1, 0)
    ver.Position = UDim2.new(0.5, 0, 0, 0)
    ver.BackgroundTransparency = 1
    ver.Text = "ZzkHub v1.1.0 · Sea 3"
    ver.TextColor3 = Theme.textDim
    ver.TextSize = 11
    ver.Font = Enum.Font.Gotham
    ver.TextXAlignment = Enum.TextXAlignment.Right
    ver.Parent = footer

    connect(UIS.InputBegan, function(input, processed)
        if processed then return end
        if input.KeyCode == Enum.KeyCode.G then
            mainWin.Visible = not mainWin.Visible
        end
    end)

    selectTab("Boss")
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
