_GTAqrcvzuwxX = "This file was protected with MoonSec V3"
MoonSec_StringsHiddenAttr = true
if _GTAqrcvzuwxX ~= "This file was protected with MoonSec V3" then
	return
end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local localPlayer = Players.LocalPlayer
local environment = getgenv()
local oldGui = game.CoreGui:FindFirstChild("ZzkCamlock")
local previousFrame = oldGui and oldGui:FindFirstChildWhichIsA("Frame")
local previousPosition = previousFrame and previousFrame.Position
if environment.ZzkCamlockController then
    environment.ZzkCamlockController.Stop()
end
if oldGui and oldGui.Parent then
    oldGui:Destroy()
end
local v7 = false
local toggleKey = Enum.KeyCode.Q
if type(environment.ZzkCamlockBind) == "string" then
    local success, savedKey = pcall(function()
        return Enum.KeyCode[environment.ZzkCamlockBind]
    end)
    if success and savedKey and savedKey ~= Enum.KeyCode.Unknown then
        toggleKey = savedKey
    end
end
environment.Key = string.lower(toggleKey.Name)

game.StarterGui:SetCore("SendNotification", { Text = "Credits Zatirohood", Title = "Zzk's Camlock" })
FindNearestEnemy = function()
	local v14 = math.huge
	local humanoidRootPart = nil
	local vector2 = Vector2.new(game:GetService("GuiService"):GetScreenResolution().X / 2, game:GetService("GuiService"):GetScreenResolution().Y / 2)
	local v26, v27, v28 = ipairs(game:GetService("Players"):GetPlayers())
	local v31 = v28
	while true do
		local v32, player = v26(v27, v31)
		if not v32 then
			break
		end
		v31 = v32
		if player == localPlayer then
			continue
		end
		local character = player.Character
		if not (character and (character:FindFirstChild("HumanoidRootPart")) and 0 < character.Humanoid.Health) then
			continue
		end
		local v38, v39 = game:GetService("Workspace").CurrentCamera:WorldToViewportPoint(character.HumanoidRootPart.Position)
		if not v39 then
			continue
		end
		local magnitude = (vector2 - Vector2.new(v38.X, v38.Y)).Magnitude
		if magnitude < v14 then
			humanoidRootPart = character.HumanoidRootPart
			v14 = magnitude
		end
	end
	return humanoidRootPart
end
local v43 = nil
local screenGui = Instance.new("ScreenGui")
local frame = Instance.new("Frame")
local uiCorner = Instance.new("UICorner")
local imageLabel = Instance.new("ImageLabel")
local textButton = Instance.new("TextButton")
Instance.new("UICorner")
screenGui.Name = "ZzkCamlock"
screenGui.ResetOnSpawn = false
screenGui.Parent = game.CoreGui
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
frame.Parent = screenGui
frame.Name = "Window"
frame.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
frame.BorderColor3 = Color3.fromRGB(0, 0, 0)
frame.BorderSizePixel = 0
frame.Position = previousPosition or UDim2.new(0.133798108, 0, 0.20107238, 0)
frame.Size = UDim2.fromOffset(235, 65)
frame.Active = true
frame.Draggable = true
uiCorner.Parent = frame
imageLabel.Name = "Logo"
imageLabel.Parent = frame
imageLabel.BackgroundColor3 = Color3.fromRGB(100, 255, 100)
imageLabel.BackgroundTransparency = 3
imageLabel.BorderColor3 = Color3.fromRGB(0, 0, 0)
imageLabel.BorderSizePixel = 0
imageLabel.Position = UDim2.new(0.326732665, 0, 0, 0)
imageLabel.Size = UDim2.new(0, 64, 0, 65)
imageLabel.Image = "rbxassetid://830610397"
imageLabel.ImageTransparency = 0.3
textButton.Parent = frame
textButton.Name = "Toggle"
textButton.BackgroundColor3 = Color3.fromRGB(75, 80, 255)
textButton.BackgroundTransparency = 1
textButton.BorderColor3 = Color3.fromRGB(0, 0, 0)
textButton.BorderSizePixel = 0
textButton.Position = UDim2.fromOffset(12, 10)
textButton.Size = UDim2.new(1, -60, 0, 44)
textButton.Font = Enum.Font.SourceSansSemibold
textButton.Text = "Zzk's Camlock OFF"
textButton.TextColor3 = Color3.fromRGB(255, 255, 255)
textButton.TextScaled = true
textButton.TextSize = 18
textButton.TextWrapped = true
local gearButton = Instance.new("TextButton")
gearButton.Name = "Settings"
gearButton.BackgroundTransparency = 1
gearButton.AnchorPoint = Vector2.new(1, 0.5)
gearButton.Position = UDim2.new(1, -8, 0.5, 0)
gearButton.Size = UDim2.fromOffset(32, 40)
gearButton.Font = Enum.Font.SourceSansBold
gearButton.Text = "⚙"
gearButton.TextSize = 27
gearButton.TextColor3 = textButton.TextColor3
gearButton.Parent = frame

local settingsPage = Instance.new("Frame")
settingsPage.Name = "SettingsPage"
settingsPage.BackgroundTransparency = 1
settingsPage.Size = UDim2.fromScale(1, 1)
settingsPage.Visible = false
settingsPage.Parent = frame

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(16, 9)
title.Size = UDim2.new(1, -64, 0, 30)
title.Font = Enum.Font.SourceSansSemibold
title.Text = "Tecla de ativação"
title.TextSize = 18
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = settingsPage

local backButton = Instance.new("TextButton")
backButton.Name = "Back"
backButton.BackgroundTransparency = 1
backButton.AnchorPoint = Vector2.new(1, 0)
backButton.Position = UDim2.new(1, -8, 0, 7)
backButton.Size = UDim2.fromOffset(32, 32)
backButton.Font = Enum.Font.SourceSansSemibold
backButton.Text = "‹"
backButton.TextSize = 30
backButton.Parent = settingsPage

local bindButton = Instance.new("TextButton")
bindButton.Name = "Bind"
bindButton.BackgroundColor3 = Color3.fromRGB(24, 24, 24)
bindButton.BorderSizePixel = 0
bindButton.Position = UDim2.fromOffset(16, 48)
bindButton.Size = UDim2.new(1, -32, 0, 38)
bindButton.Font = Enum.Font.SourceSansSemibold
bindButton.Text = toggleKey.Name
bindButton.TextSize = 19
bindButton.Parent = settingsPage
local bindCorner = Instance.new("UICorner")
bindCorner.CornerRadius = UDim.new(0, 6)
bindCorner.Parent = bindButton

local bindHint = Instance.new("TextLabel")
bindHint.Name = "Hint"
bindHint.BackgroundTransparency = 1
bindHint.Position = UDim2.fromOffset(12, 94)
bindHint.Size = UDim2.new(1, -24, 0, 23)
bindHint.Font = Enum.Font.SourceSans
bindHint.Text = "Clique na tecla para alterar"
bindHint.TextSize = 15
bindHint.TextColor3 = Color3.fromRGB(175, 175, 175)
bindHint.Parent = settingsPage

local waitingForBind = false
local connections = {}
local stopped = false
local controller = {}
environment.ZzkCamlockController = controller

local function setEnabled(enabled)
	v7 = enabled
	v43 = enabled and FindNearestEnemy() or nil
	textButton.Text = "Zzk's Camlock " .. (enabled and "ON" or "OFF")
end

local function cancelBindCapture()
	waitingForBind = false
	bindButton.Text = toggleKey.Name
	bindHint.Text = "Clique na tecla para alterar"
end

function controller.Stop()
	if stopped then
		return
	end
	stopped = true
	v7 = false
	v43 = nil
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	screenGui:Destroy()
	if environment.ZzkCamlockController == controller then
		environment.ZzkCamlockController = nil
	end
end

table.insert(connections, screenGui.Destroying:Connect(controller.Stop))
table.insert(connections, textButton.Activated:Connect(function()
	setEnabled(not v7)
end))
table.insert(connections, gearButton.Activated:Connect(function()
	cancelBindCapture()
	textButton.Visible = false
	gearButton.Visible = false
	imageLabel.Visible = false
	settingsPage.Visible = true
	frame.Size = UDim2.fromOffset(235, 130)
end))
table.insert(connections, backButton.Activated:Connect(function()
	cancelBindCapture()
	settingsPage.Visible = false
	textButton.Visible = true
	gearButton.Visible = true
	imageLabel.Visible = true
	frame.Size = UDim2.fromOffset(235, 65)
end))
table.insert(connections, bindButton.Activated:Connect(function()
	waitingForBind = true
	bindButton.Text = "Pressione uma tecla…"
	bindHint.Text = "Esc para cancelar"
end))
table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end
	if waitingForBind then
		if input.KeyCode == Enum.KeyCode.Escape then
			cancelBindCapture()
		elseif not gameProcessed and input.KeyCode ~= Enum.KeyCode.Unknown then
			toggleKey = input.KeyCode
			environment.ZzkCamlockBind = toggleKey.Name
			environment.Key = string.lower(toggleKey.Name)
			cancelBindCapture()
		end
		return
	end
	if not gameProcessed and input.KeyCode == toggleKey then
		setEnabled(not v7)
	end
end))

local hue = 0
table.insert(connections, RunService.Heartbeat:Connect(function(deltaTime)
	hue = (hue + deltaTime * 1.38888889) % 1
	local color = Color3.fromHSV(hue, 1, 1)
	textButton.TextColor3 = color
	gearButton.TextColor3 = color
	title.TextColor3 = color
	backButton.TextColor3 = color
	bindButton.TextColor3 = color
	local camera = workspace.CurrentCamera
	if v7 and v43 and v43.Parent and camera then
		camera.CFrame = CFrame.new(camera.CFrame.p, v43.Position + v43.Velocity * 0.13683333)
	end
end))
