-- auto aim
-- Moves the real mouse onto the enemy. No metamethod hooks, no setreadonly,
-- no getrawmetatable. Uses mousemoverel + mouse1click only.
--
-- F1  toggle on/off
-- F2  cycle aim part (head / torso / nearest visible part)
-- F3  cycle trigger mode (hold right mouse / always on)
-- F4  cycle FOV

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer

local S = {
	enabled = true,
	partMode = 1,          -- 1 head, 2 torso, 3 nearest part
	triggerMode = 1,       -- 1 hold rmb, 2 always
	fov = 260,
	maxDist = 1000,
	prediction = 0.045,
	fireRadius = 14,
	clickGap = 0.09,
	held = false,
	targetName = "none",
	deltaPx = 0,
	gain = 0.32,
	shots = 0,
	tracked = 0,
	lastClick = 0,
	lastDelta = nil,
	lastTarget = nil,
}

local canMove = type(mousemoverel) == "function"
local canClick = type(mouse1click) == "function"
local canActive = type(isrbxactive) == "function"

print("=== auto aim ===")
print("mousemoverel: " .. (canMove and "yes" or "NO"))
print("mouse1click : " .. (canClick and "yes" or "NO"))
print("isrbxactive : " .. (canActive and "yes" or "no"))

if not canMove then
	print("this executor cannot move the mouse - auto aim cannot run")
end

----------------------------------------------------------------------
-- aim part selection
----------------------------------------------------------------------
local PART_SETS = {
	{ "Head" },
	{ "UpperTorso", "Torso", "LowerTorso", "HumanoidRootPart" },
	{ "Head", "UpperTorso", "Torso", "LowerTorso", "HumanoidRootPart" },
}

local function partFor(character, mode)
	local set = PART_SETS[mode] or PART_SETS[1]
	for _, name in ipairs(set) do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return nil
end

----------------------------------------------------------------------
-- target pick
----------------------------------------------------------------------
local camera = Workspace.CurrentCamera

local function pick()
	camera = Workspace.CurrentCamera
	if camera == nil then
		return nil
	end

	local cursor = UserInputService:GetMouseLocation()
	local origin = camera.CFrame.Position
	local best, bestScore = nil, math.huge
	S.tracked = 0

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LP then
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if character and humanoid and humanoid.Health > 0 then
				S.tracked = S.tracked + 1
				local part = partFor(character, S.partMode)
				if part then
					local world = part.Position
					if S.prediction > 0 then
						world = world + part.AssemblyLinearVelocity * S.prediction
					end
					local distance = (world - origin).Magnitude
					if distance <= S.maxDist then
						local screen, onScreen = camera:WorldToScreenPoint(world)
						if onScreen and screen.Z > 0 then
							local delta = Vector2.new(screen.X, screen.Y) - cursor
							local pixels = delta.Magnitude
							if pixels <= S.fov then
								local score = pixels + distance * 0.05
								if score < bestScore then
									bestScore = score
									best = {
										part = part,
										world = world,
										screen = Vector2.new(screen.X, screen.Y),
										name = player.Name,
										pixels = pixels,
									}
								end
							end
						end
					end
				end
			end
		end
	end

	return best
end

----------------------------------------------------------------------
-- mouse steer with an auto-tuned gain
----------------------------------------------------------------------
local function steer(target, cursor)
	local delta = target.screen - cursor
	local pixels = delta.Magnitude

	if S.lastTarget == target.name then
		if S.lastDelta ~= nil then
			local previous = S.lastDelta
			local flipped = (delta.X * previous.X + delta.Y * previous.Y) < 0
			if flipped then
				S.gain = math.max(S.gain * 0.55, 0.04)
			elseif pixels > previous.Magnitude * 0.94 then
				S.gain = math.min(S.gain * 1.12, 1.4)
			elseif pixels < previous.Magnitude * 0.25 then
				S.gain = math.min(S.gain * 1.04, 1.4)
			end
		end
	end

	S.lastDelta = delta
	S.lastTarget = target.name
	S.deltaPx = pixels

	local stepX = delta.X * S.gain
	local stepY = delta.Y * S.gain
	local stepLen = math.sqrt(stepX * stepX + stepY * stepY)
	local limit = 260
	if stepLen > limit then
		local scale = limit / stepLen
		stepX = stepX * scale
		stepY = stepY * scale
	end

	pcall(mousemoverel, stepX, stepY)
end

----------------------------------------------------------------------
-- hud
----------------------------------------------------------------------
local playerGui = LP:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "AutoAim"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 998
gui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(300, 118)
panel.Position = UDim2.fromOffset(14, 14)
panel.BackgroundColor3 = Color3.fromRGB(6, 8, 12)
panel.BackgroundTransparency = 0.18
panel.BorderSizePixel = 0
panel.Parent = gui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = panel

local label = Instance.new("TextLabel")
label.Size = UDim2.new(1, -16, 1, -12)
label.Position = UDim2.fromOffset(8, 6)
label.BackgroundTransparency = 1
label.Font = Enum.Font.Code
label.TextSize = 12
label.TextXAlignment = Enum.TextXAlignment.Left
label.TextYAlignment = Enum.TextYAlignment.Top
label.TextColor3 = Color3.fromRGB(205, 228, 255)
label.Text = ""
label.Parent = panel

----------------------------------------------------------------------
-- loop
----------------------------------------------------------------------
local modeName = { "hold rmb", "always" }
local partName = { "head", "torso", "nearest" }

RunService.RenderStepped:Connect(function()
	if camera == nil or camera.Parent == nil then
		camera = Workspace.CurrentCamera
	end

	local head = "auto aim " .. (S.enabled and "ON" or "off")
	local lines = {
		head .. "    move:" .. (canMove and "ok" or "NO"),
		"trigger:" .. modeName[S.triggerMode] .. "   part:" .. partName[S.partMode],
		"fov:" .. S.fov .. "   target:" .. S.targetName,
		"delta:" .. string.format("%.0f", S.deltaPx) .. "px   gain:" .. string.format("%.2f", S.gain),
		"shots:" .. S.shots .. "   players:" .. S.tracked,
		"F1 on/off  F2 part  F3 mode  F4 fov",
	}
	label.Text = table.concat(lines, "\n")

	if not S.enabled or not canMove then
		return
	end

	local armed = S.triggerMode == 2 or S.held
	if not armed then
		S.targetName = "none"
		return
	end

	if canActive and not isrbxactive() then
		return
	end

	local target = pick()
	if target == nil then
		S.targetName = "none"
		S.lastDelta = nil
		return
	end

	S.targetName = target.name
	steer(target, UserInputService:GetMouseLocation())

	if canClick and target.pixels <= S.fireRadius then
		local now = os.clock()
		if now - S.lastClick >= S.clickGap then
			S.lastClick = now
			pcall(mouse1click)
			S.shots = S.shots + 1
		end
	end
end)

----------------------------------------------------------------------
-- input
----------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.F1 then
		S.enabled = not S.enabled
		print("auto aim -> " .. (S.enabled and "ON" or "off"))
	elseif input.KeyCode == Enum.KeyCode.F2 then
		S.partMode = (S.partMode % #PART_SETS) + 1
		print("part -> " .. partName[S.partMode])
	elseif input.KeyCode == Enum.KeyCode.F3 then
		S.triggerMode = S.triggerMode == 1 and 2 or 1
		print("trigger -> " .. modeName[S.triggerMode])
	elseif input.KeyCode == Enum.KeyCode.F4 then
		local steps = { 140, 260, 420, 640 }
		local nextFov = steps[1]
		for index = 1, #steps do
			if S.fov == steps[index] then
				nextFov = steps[(index % #steps) + 1]
				break
			end
		end
		S.fov = nextFov
		print("fov -> " .. S.fov)
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		S.held = true
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		S.held = false
	end
end)

print("ready. hold right mouse to aim, or F3 for always-on.")
