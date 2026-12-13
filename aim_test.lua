-- minimal aim test
-- One job: put the shot, or the camera, on the nearest enemy.
-- F2 = toggle, F3 = cycle method
-- This is a diagnostic. It prints exactly which mechanism your executor allows.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer
local mouse = LP:GetMouse()

local S = {
	active = false,
	mode = "auto",          -- auto | camera | index | namecall
	indexOk = false,
	namecallOk = false,
	targetName = "none",
	targetPos = nil,
	targetPart = nil,
	calls = 0,
	players = 0,
	heads = 0,
	maxDist = 900,
	fov = 500,
	wantHooks = true,
}

----------------------------------------------------------------------
-- probe
----------------------------------------------------------------------
local function cap(name, ok)
	return { name = name, ok = ok }
end

local probe = {
	cap("hookmetamethod", type(hookmetamethod) == "function"),
	cap("getrawmetatable", type(getrawmetatable) == "function"),
	cap("setreadonly", type(setreadonly) == "function"),
	cap("getnamecallmethod", type(getnamecallmethod) == "function"),
	cap("mousemoverel", type(mousemoverel) == "function"),
	cap("mouse1click", type(mouse1click) == "function"),
	cap("Drawing", type(Drawing) == "table"),
	cap("identifyexecutor", type(identifyexecutor) == "function"),
}

local function buildProbeLine()
	local names = {}
	for _, entry in ipairs(probe) do
		names[#names + 1] = entry.name .. "=" .. (entry.ok and "y" or "n")
	end
	return table.concat(names, "  ")
end

print("=== aim test ===")
print(buildProbeLine())

----------------------------------------------------------------------
-- target pick
----------------------------------------------------------------------
local function pickTarget(cam)
	local center = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5)
	local origin = cam.CFrame.Position
	local best, bestScore = nil, math.huge
	S.players = 0
	S.heads = 0

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LP then
			S.players = S.players + 1
			local char = plr.Character
			local head = char and char:FindFirstChild("Head")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if head and hum and hum.Health > 0 then
				S.heads = S.heads + 1
				local screenPoint, onScreen = cam:WorldToViewportPoint(head.Position)
				local distance = (head.Position - origin).Magnitude
				if onScreen and screenPoint.Z > 0 and distance <= S.maxDist then
					local screenDistance = (Vector2.new(screenPoint.X, screenPoint.Y) - center).Magnitude
					if screenDistance <= S.fov then
						local score = screenDistance + distance * 0.1
						if score < bestScore then
							bestScore = score
							best = head
						end
					end
				end
			end
		end
	end
	return best
end

----------------------------------------------------------------------
-- hook install
----------------------------------------------------------------------
local oldIndex = nil
local oldNamecall = nil

local function indexHandler(self, key)
	if not S.active or S.targetPos == nil then
		return nil
	end
	if self == mouse then
		if key == "Hit" then
			return CFrame.new(S.targetPos)
		elseif key == "Target" then
			return S.targetPart
		elseif key == "UnitRay" then
			local origin = mouse.Origin
			local dir = (S.targetPos - origin.Position).Unit
			return Ray.new(origin.Position, dir * 2000)
		end
	end
	return nil
end

local function namecallHandler(self, ...)
	if not S.active or S.targetPos == nil then
		return nil
	end
	local method = getnamecallmethod()
	if method == "Raycast" and self == Workspace then
		local args = table.pack(...)
		if args.n >= 2 and typeof(args[2]) == "Vector3" then
			local origin = args[1]
			local newDir = (S.targetPos - origin).Unit
			S.calls = S.calls + 1
			return oldNamecall(self, origin, newDir, args[3])
		end
	end
	return nil
end

local function installIndex()
	if type(hookmetamethod) == "function" then
		local ok = pcall(function()
			oldIndex = hookmetamethod(game, "__index", function(self, key)
				local result = indexHandler(self, key)
				if result ~= nil then
					return result
				end
				return oldIndex(self, key)
			end)
		end)
		if ok then
			return true
		end
	end
	if type(getrawmetatable) == "function" and type(setreadonly) == "function" then
		local ok = pcall(function()
			local mt = getrawmetatable(game)
			local rawIndex = mt.__index
			oldIndex = function(_, ...)
				return rawIndex(...)
			end
			setreadonly(mt, false)
			mt.__index = function(self, key)
				local result = indexHandler(self, key)
				if result ~= nil then
					return result
				end
				return rawIndex(self, key)
			end
			setreadonly(mt, true)
		end)
		return ok
	end
	return false
end

local function installNamecall()
	if type(getnamecallmethod) ~= "function" then
		return false
	end
	if type(hookmetamethod) == "function" then
		oldNamecall = nil
		local ok = pcall(function()
			oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
				local result = namecallHandler(self, ...)
				if result ~= nil then
					return result
				end
				return oldNamecall(self, ...)
			end)
		end)
		return ok and oldNamecall ~= nil
	end
	if type(getrawmetatable) == "function" and type(setreadonly) == "function" then
		local ok = pcall(function()
			local mt = getrawmetatable(game)
			local rawNamecall = mt.__namecall
			oldNamecall = function(_, ...)
				return rawNamecall(...)
			end
			setreadonly(mt, false)
			mt.__namecall = function(self, ...)
				local result = namecallHandler(self, ...)
				if result ~= nil then
					return result
				end
				return rawNamecall(self, ...)
			end
			setreadonly(mt, true)
		end)
		return ok and oldNamecall ~= nil
	end
	return false
end

S.indexOk = installIndex()
S.namecallOk = installNamecall()

print("index hook   : " .. (S.indexOk and "OK" or "BLOCKED"))
print("namecall hook: " .. (S.namecallOk and "OK" or "BLOCKED"))
if S.indexOk or S.namecallOk then
	print("delivery: hook-based")
else
	print("delivery: camera only")
end

----------------------------------------------------------------------
-- hud
----------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "AimTest"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999
gui.Parent = LP:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(330, 132)
panel.Position = UDim2.fromOffset(14, 14)
panel.BackgroundColor3 = Color3.fromRGB(6, 8, 12)
panel.BackgroundTransparency = 0.15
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
label.TextSize = 13
label.TextXAlignment = Enum.TextXAlignment.Left
label.TextYAlignment = Enum.TextYAlignment.Top
label.TextColor3 = Color3.fromRGB(200, 225, 255)
label.Text = ""
label.Parent = panel

----------------------------------------------------------------------
-- loop
----------------------------------------------------------------------
RunService.RenderStepped:Connect(function()
	local cam = Workspace.CurrentCamera
	if cam == nil then
		return
	end

	local target = pickTarget(cam)
	S.targetPart = target
	S.targetPos = target and target.Position or nil
	S.targetName = target and (target.Parent and target.Parent.Name) or "none"

	local useHook = S.indexOk or S.namecallOk
	local useCamera = (not useHook) or S.mode == "camera"

	if S.active and S.targetPos ~= nil and useCamera then
		local origin = cam.CFrame.Position
		if (S.targetPos - origin).Magnitude > 0.5 then
			cam.CFrame = CFrame.lookAt(origin, S.targetPos)
		end
	end

	local lines = {
		"aim test  " .. (S.active and "ON" or "off") .. "   F2 toggle  F3 mode",
		"index:" .. (S.indexOk and "OK" or "BLOCKED") .. "  namecall:" .. (S.namecallOk and "OK" or "BLOCKED"),
		"mode:" .. (useCamera and "camera" or "hook"),
		"target:" .. S.targetName,
		"players:" .. S.players .. "  heads:" .. S.heads .. "  rewrites:" .. S.calls,
	}
	label.Text = table.concat(lines, "\n")
end)

----------------------------------------------------------------------
-- keys
----------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.F2 then
		S.active = not S.active
		print("aim test -> " .. (S.active and "ON" or "off"))
	elseif input.KeyCode == Enum.KeyCode.F3 then
		S.mode = S.mode == "auto" and "camera" or "auto"
		print("mode -> " .. S.mode)
	end
end)

print("ready. F2 to toggle, F3 to force camera.")
