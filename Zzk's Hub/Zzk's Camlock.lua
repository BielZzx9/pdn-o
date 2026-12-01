_GTAqrcvzuwxX = "This file was protected with MoonSec V3"
MoonSec_StringsHiddenAttr = true
if _GTAqrcvzuwxX ~= "This file was protected with MoonSec V3" then
	return
end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local localPlayer = Players.LocalPlayer
game.Players.LocalPlayer:GetMouse()
local v7 = false
local v11 = game:GetService("Players").LocalPlayer:GetMouse()
local v12 = true
getgenv().Key = "q"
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
RunService.Heartbeat:Connect(function()
	if v7 == true and v43 then
		local currentCamera = workspace.CurrentCamera
		currentCamera.CFrame = CFrame.new(currentCamera.CFrame.p, v43.Position + v43.Velocity * 0.13683333)
	end
end)
v11.KeyDown:Connect(function(a1)
	if a1 == getgenv().Key then
		v12 = not v12
		if v12 then
			v43 = FindNearestEnemy()
			v7 = true
		elseif v43 ~= nil then
			v43 = nil
			v7 = false
		end
	end
end)
local screenGui = Instance.new("ScreenGui")
local frame = Instance.new("Frame")
local uiCorner = Instance.new("UICorner")
local imageLabel = Instance.new("ImageLabel")
local textButton = Instance.new("TextButton")
Instance.new("UICorner")
screenGui.Name = "ZzkCamlock"
screenGui.Parent = game.CoreGui
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
frame.Parent = screenGui
frame.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
frame.BorderColor3 = Color3.fromRGB(0, 0, 0)
frame.BorderSizePixel = 0
frame.Position = UDim2.new(0.133798108, 0, 0.20107238, 0)
frame.Size = UDim2.new(0, 195, 0, 65)
frame.Active = true
frame.Draggable = true
local function v56()
	frame.Position = UDim2.new(0.5, -frame.AbsoluteSize.X / 2, 0, -frame.AbsoluteSize.Y / 2)
end
v56()
frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(v56)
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
textButton.BackgroundColor3 = Color3.fromRGB(75, 80, 255)
textButton.BackgroundTransparency = 5
textButton.BorderColor3 = Color3.fromRGB(0, 0, 0)
textButton.BorderSizePixel = 0
textButton.Position = UDim2.new(0.0792079195, 0, 0.18571429, 0)
textButton.Size = UDim2.new(0, 170, 0, 44)
textButton.Font = Enum.Font.SourceSansSemibold
textButton.Text = "Zzk's Camlock"
textButton.TextColor3 = Color3.fromRGB(255, 255, 255)
textButton.TextScaled = true
textButton.TextSize = 18
textButton.TextWrapped = true
local v64 = true
textButton.MouseButton1Click:Connect(function()
	v64 = not v64
	if v64 then
		textButton.Text = "Zzk's Camlock OFF"
		v7 = false
		v43 = nil
	else
		textButton.Text = "Zzk's Camlock ON"
		v7 = true
		v43 = FindNearestEnemy()
	end
end)
spawn(function()
	local v66 = 0
	while true do
		v66 = v66 + 5
		if 360 < v66 then
			v66 = 0
		end
		textButton.TextColor3 = Color3.fromHSV(v66 / 360, 1, 1)
		wait(0.01)
	end
end)
