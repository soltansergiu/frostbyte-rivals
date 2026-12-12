-- Frostbyte :: Rivals suite
-- Version 1.1.0
-- Live config bridge: http://127.0.0.1:7823/config
-- In-game menu: RightShift (works standalone, no desktop app needed)
-- Requires an executor with HttpGet (all mainstream ones have it).
-- Drawing is used for the ESP overlay; aim assist and silent aim work without it.
-- Silent aim uses executor metamethod hooks (hookmetamethod / getrawmetatable).

local BRIDGE_URL = "http://127.0.0.1:7823"
local VERSION = "1.1.0"
local CONFIG_TICK = 0.75

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local mouse = LocalPlayer:GetMouse()

----------------------------------------------------------------------
-- Config
----------------------------------------------------------------------
local cfg = {
	esp = 1,
	boxes = 1,
	names = 1,
	distance = 1,
	health = 1,
	chams = 0,
	fullbright = 0,
	watermark = 1,
	aim = 1,
	silent = 0,
	teamcheck = 1,
	wallcheck = 1,
	silent_wallcheck = 0,
	fovcircle = 1,
	aim_key = "rmb",
	aim_mode = "hold",
	aim_fov = 140,
	silent_fov = 250,
	aim_smooth = 12,
	aim_prediction = 0.05,
	max_dist = 500,
	menu = 1,
}

-- keys changed from the in-game menu stop following the desktop bridge
local localOverride = {}

local bridgeOnline = false

local function httpGet(url)
	local ok, body = pcall(function()
		if syn and syn.request then
			local res = syn.request({ Url = url, Method = "GET" })
			return res and res.Body
		elseif http and http.request then
			local res = http.request({ Url = url, Method = "GET" })
			return res and res.Body
		elseif request then
			local res = request({ Url = url, Method = "GET" })
			return res and res.Body
		end
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" and #body > 0 then
		return body
	end
	return nil
end

local function parseConfig(body)
	for line in body:gmatch("[^\r\n]+") do
		local key, value = line:match("^([%w_]+)=(.*)$")
		if key and not localOverride[key] then
			local number = tonumber(value)
			cfg[key] = number ~= nil and number or value
		end
	end
end

local function truthy(value)
	return value == 1 or value == true or value == "1" or value == "true"
end

----------------------------------------------------------------------
-- Fullbright
----------------------------------------------------------------------
local lightingDefaults = {
	Ambient = Lighting.Ambient,
	OutdoorAmbient = Lighting.OutdoorAmbient,
	Brightness = Lighting.Brightness,
	ClockTime = Lighting.ClockTime,
	FogEnd = Lighting.FogEnd,
}

local fullbrightActive = false

local function setFullbright(enabled)
	if enabled == fullbrightActive then
		return
	end
	fullbrightActive = enabled
	if enabled then
		Lighting.Ambient = Color3.fromRGB(178, 178, 178)
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
		Lighting.Brightness = 2
		Lighting.ClockTime = 14
		Lighting.FogEnd = 100000
	else
		for key, value in pairs(lightingDefaults) do
			Lighting[key] = value
		end
	end
end

----------------------------------------------------------------------
-- Chams (Highlight fallback layer, independent of Drawing)
----------------------------------------------------------------------
local chamFolder = Instance.new("Folder")
chamFolder.Name = "FrostbyteChams"
chamFolder.Parent = Workspace

local chams = {}

local function updateChams(player)
	if player == LocalPlayer then
		return
	end
	local highlight = chams[player]
	local character = player.Character
	local wanted = truthy(cfg.chams) and character ~= nil

	if wanted then
		if highlight == nil or highlight.Adornee ~= character then
			if highlight then
				highlight:Destroy()
			end
			highlight = Instance.new("Highlight")
			highlight.Name = "FrostbyteCham"
			highlight.Adornee = character
			highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			highlight.FillColor = Color3.fromRGB(125, 211, 252)
			highlight.FillTransparency = 0.5
			highlight.OutlineColor = Color3.fromRGB(224, 242, 254)
			highlight.OutlineTransparency = 0.1
			highlight.Parent = chamFolder
			chams[player] = highlight
		end
		highlight.Enabled = true
	elseif highlight then
		highlight.Enabled = false
	end
end

----------------------------------------------------------------------
-- Drawing layer
----------------------------------------------------------------------
local hasDrawing = false
do
	local ok = pcall(function()
		local probe = Drawing.new("Text")
		probe:Remove()
	end)
	hasDrawing = ok
end

local visuals = {}
local fovCircle = nil
local watermarkLine = nil
local bridgeLine = nil

local function removeObject(object)
	if object == nil then
		return
	end
	pcall(function()
		object:Remove()
	end)
end

local function initOverlay()
	if not hasDrawing then
		return
	end

	pcall(function()
		fovCircle = Drawing.new("Circle")
		fovCircle.Thickness = 1
		fovCircle.NumSides = 64
		fovCircle.Radius = 140
		fovCircle.Filled = false
		fovCircle.Color = Color3.fromRGB(125, 211, 252)
		fovCircle.Transparency = 0.35
		fovCircle.Visible = false

		watermarkLine = Drawing.new("Text")
		watermarkLine.Center = false
		watermarkLine.Outline = true
		watermarkLine.OutlineColor = Color3.fromRGB(9, 16, 29)
		watermarkLine.Size = 14
		watermarkLine.Font = 2
		watermarkLine.Color = Color3.fromRGB(125, 211, 252)
		watermarkLine.Visible = false

		bridgeLine = Drawing.new("Text")
		bridgeLine.Center = false
		bridgeLine.Outline = true
		bridgeLine.OutlineColor = Color3.fromRGB(9, 16, 29)
		bridgeLine.Size = 12
		bridgeLine.Font = 2
		bridgeLine.Color = Color3.fromRGB(148, 190, 233)
		bridgeLine.Visible = false
	end)
end

initOverlay()

local function createVisuals()
	local v = {}
	local ok = pcall(function()
		v.box = Drawing.new("Square")
		v.box.Thickness = 1.5
		v.box.Filled = false
		v.box.Color = Color3.fromRGB(125, 211, 252)
		v.box.Visible = false

		v.nameText = Drawing.new("Text")
		v.nameText.Center = true
		v.nameText.Outline = true
		v.nameText.OutlineColor = Color3.fromRGB(9, 16, 29)
		v.nameText.Size = 16
		v.nameText.Font = 2
		v.nameText.Color = Color3.fromRGB(235, 245, 255)
		v.nameText.Visible = false

		v.distText = Drawing.new("Text")
		v.distText.Center = true
		v.distText.Outline = true
		v.distText.OutlineColor = Color3.fromRGB(9, 16, 29)
		v.distText.Size = 13
		v.distText.Font = 2
		v.distText.Color = Color3.fromRGB(165, 196, 232)
		v.distText.Visible = false

		v.hpBg = Drawing.new("Square")
		v.hpBg.Filled = true
		v.hpBg.Color = Color3.fromRGB(9, 16, 29)
		v.hpBg.Visible = false

		v.hpFill = Drawing.new("Square")
		v.hpFill.Filled = true
		v.hpFill.Color = Color3.fromRGB(110, 231, 183)
		v.hpFill.Visible = false
	end)
	if not ok then
		return nil
	end
	return v
end

local function clearVisuals(player)
	local v = visuals[player]
	if v then
		for _, object in pairs(v) do
			removeObject(object)
		end
		visuals[player] = nil
	end
end

if not hasDrawing then
	local playerGui = LocalPlayer:WaitForChild("PlayerGui", 5)
	if playerGui then
		local notice = Instance.new("ScreenGui")
		notice.Name = "FrostbyteNotice"
		notice.ResetOnSpawn = false
		notice.IgnoreGuiInset = true
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromOffset(430, 24)
		label.Position = UDim2.fromOffset(16, 16)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextSize = 13
		label.TextColor3 = Color3.fromRGB(125, 211, 252)
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Text = "Frostbyte: no Drawing support in this executor - aim works, ESP needs Drawing."
		label.Parent = notice
		notice.Parent = playerGui
	end
end

Players.PlayerRemoving:Connect(function(player)
	clearVisuals(player)
	if chams[player] then
		chams[player]:Destroy()
		chams[player] = nil
	end
end)

----------------------------------------------------------------------
-- Shared targeting helpers
----------------------------------------------------------------------
local AIM_KEYS = {
	rmb = Enum.UserInputType.MouseButton2,
	lmb = Enum.UserInputType.MouseButton1,
	e = Enum.KeyCode.E,
	q = Enum.KeyCode.Q,
	shift = Enum.KeyCode.LeftShift,
	caps = Enum.KeyCode.CapsLock,
}

local AIM_KEY_ORDER = { "rmb", "lmb", "e", "q", "shift", "caps" }

local aimToggle = false
local silentToggle = false

local function aimInputDown()
	local key = AIM_KEYS[cfg.aim_key] or AIM_KEYS.rmb
	local ok, down = pcall(function()
		if key.EnumType == Enum.UserInputType then
			return UserInputService:IsMouseButtonPressed(key)
		end
		return UserInputService:IsKeyDown(key)
	end)
	return ok and down == true
end

local function isTeammate(player)
	if not truthy(cfg.teamcheck) then
		return false
	end
	if player.Team == nil or LocalPlayer.Team == nil then
		return false
	end
	return player.Team == LocalPlayer.Team
end

local function canSee(targetPart)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = {}
	if LocalPlayer.Character then
		table.insert(ignore, LocalPlayer.Character)
	end
	if targetPart.Parent then
		table.insert(ignore, targetPart.Parent)
	end
	params.FilterDescendantsInstances = ignore
	local result = Workspace:Raycast(camera.CFrame.Position, targetPart.Position - camera.CFrame.Position, params)
	return result == nil
end

local function pickTarget(camera, center)
	local fov = tonumber(cfg.aim_fov) or 140
	local best = nil
	local bestScore = math.huge

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer and not isTeammate(player) then
			local character = player.Character
			local head = character and character:FindFirstChild("Head")
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if head and humanoid and humanoid.Health > 0 then
				local point, onScreen = camera:WorldToViewportPoint(head.Position)
				if point.Z > 0 and onScreen then
					local delta = (Vector2.new(point.X, point.Y) - center).Magnitude
					if delta <= fov and delta < bestScore then
						if not truthy(cfg.wallcheck) or canSee(head) then
							best = head
							bestScore = delta
						end
					end
				end
			end
		end
	end

	return best
end

local function pickSilent(camera, center)
	local fov = tonumber(cfg.silent_fov) or 250
	local best = nil
	local bestScore = math.huge

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer and not isTeammate(player) then
			local character = player.Character
			local part = character and character:FindFirstChild("Head")
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if part and humanoid and humanoid.Health > 0 then
				local point, onScreen = camera:WorldToViewportPoint(part.Position)
				if point.Z > 0 and onScreen then
					local delta = (Vector2.new(point.X, point.Y) - center).Magnitude
					if delta <= fov and delta < bestScore then
						if not truthy(cfg.silent_wallcheck) or canSee(part) then
							best = part
							bestScore = delta
						end
					end
				end
			end
		end
	end

	return best
end

----------------------------------------------------------------------
-- Silent aim (mouse + raycast hooks)
----------------------------------------------------------------------
local silentState = {
	ready = false,
	active = false,
	targetPos = nil,
	targetPart = nil,
}

local function aimedUnit(origin)
	local pos = silentState.targetPos
	if pos == nil then
		return nil
	end
	local delta = pos - origin
	if delta.Magnitude < 0.05 then
		return nil
	end
	return delta.Unit
end

local function installSilentHooks()
	local indexHook = function(self, key)
		if silentState.active and self == mouse and silentState.targetPos then
			if key == "Hit" then
				return CFrame.new(silentState.targetPos)
			elseif key == "Target" then
				return silentState.targetPart
			elseif key == "UnitRay" then
				local cam = Workspace.CurrentCamera
				if cam then
					local unit = aimedUnit(cam.CFrame.Position)
					if unit then
						return Ray.new(cam.CFrame.Position, unit)
					end
				end
			elseif key == "Origin" then
				local cam = Workspace.CurrentCamera
				if cam then
					return cam.CFrame.Position
				end
			end
		end
		return nil
	end

	local namecallHook = function(self, ...)
		if not silentState.active then
			return nil
		end
		local method = getnamecallmethod and getnamecallmethod() or nil
		local cam = Workspace.CurrentCamera
		if method == nil or cam == nil then
			return nil
		end

		if method == "ScreenPointToRay" or method == "ViewportPointToRay" then
			if self == cam then
				local unit = aimedUnit(cam.CFrame.Position)
				if unit then
					return Ray.new(cam.CFrame.Position, unit)
				end
			end
		elseif method == "Raycast" then
			local origin, direction, params = ...
			if typeof(origin) == "Vector3" and typeof(direction) == "Vector3" then
				local len = direction.Magnitude
				if len > 0.1 and (origin - cam.CFrame.Position).Magnitude < 8 then
					local look = cam.CFrame.LookVector
					if (direction / len):Dot(look) > 0.5 then
						local unit = aimedUnit(origin)
						if unit then
							return oldNamecallRef(self, origin, unit * len, params)
						end
					end
				end
			end
		elseif method == "FindPartOnRay" or method == "FindPartOnRayWithIgnoreList" or method == "FindPartOnRayWithWhitelist" then
			local ray = ...
			if typeof(ray) == "Ray" then
				local look = cam.CFrame.LookVector
				if (ray.Origin - cam.CFrame.Position).Magnitude < 8 and ray.Direction.Unit:Dot(look) > 0.5 then
					local unit = aimedUnit(ray.Origin)
					if unit then
						return oldNamecallRef(self, Ray.new(ray.Origin, unit * ray.Direction.Magnitude), select(2, ...))
					end
				end
			end
		end

		return nil
	end

	if type(hookmetamethod) == "function" then
		oldIndexRef = hookmetamethod(game, "__index", function(self, key)
			local result = indexHook(self, key)
			if result ~= nil then
				return result
			end
			return oldIndexRef(self, key)
		end)
		oldNamecallRef = hookmetamethod(game, "__namecall", function(self, ...)
			local result = namecallHook(self, ...)
			if result ~= nil then
				return result
			end
			return oldNamecallRef(self, ...)
		end)
		silentState.ready = true
		return true
	end

	local mt = getrawmetatable and getrawmetatable(game)
	if mt and type(setreadonly) == "function" then
		local oldIndex = mt.__index
		local oldNamecall = mt.__namecall
		oldIndexRef = function(_, ...)
			return oldIndex(...)
		end
		oldNamecallRef = function(_, ...)
			return oldNamecall(...)
		end
		setreadonly(mt, false)
		mt.__index = function(self, key)
			local result = indexHook(self, key)
			if result ~= nil then
				return result
			end
			return oldIndex(self, key)
		end
		mt.__namecall = function(self, ...)
			local result = namecallHook(self, ...)
			if result ~= nil then
				return result
			end
			return oldNamecall(self, ...)
		end
		setreadonly(mt, true)
		silentState.ready = true
		return true
	end

	return false
end

-- forward refs used by the hooks
oldIndexRef = nil
oldNamecallRef = nil

local hooksOk = pcall(installSilentHooks)

local function updateSilent(camera, center)
	silentState.active = false
	silentState.targetPos = nil
	silentState.targetPart = nil

	if not truthy(cfg.silent) or not silentState.ready then
		return
	end

	local localHumanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
	if localHumanoid and localHumanoid.Health <= 0 then
		silentToggle = false
		return
	end

	local active
	if cfg.aim_mode == "toggle" then
		active = silentToggle
	else
		active = aimInputDown()
		silentToggle = false
	end
	if not active then
		return
	end

	local head = pickSilent(camera, center)
	if head == nil then
		return
	end

	local target = head.Position
	local prediction = tonumber(cfg.aim_prediction) or 0
	if prediction > 0 then
		local velocity = head.AssemblyLinearVelocity or Vector3.new()
		target = target + velocity * prediction
	end

	silentState.targetPos = target
	silentState.targetPart = head
	silentState.active = true
end

----------------------------------------------------------------------
-- Aim assist
----------------------------------------------------------------------
local function updateAim(camera, center, dt)
	if fovCircle then
		fovCircle.Radius = tonumber(cfg.aim_fov) or 140
		fovCircle.Position = center
		fovCircle.Visible = hasDrawing and truthy(cfg.aim) and truthy(cfg.fovcircle)
	end

	local localHumanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
	if not truthy(cfg.aim) or (localHumanoid and localHumanoid.Health <= 0) then
		aimToggle = false
		return
	end

	if silentState.active then
		return
	end

	local active
	if cfg.aim_mode == "toggle" then
		active = aimToggle
	else
		active = aimInputDown()
		aimToggle = false
	end
	if not active then
		return
	end

	local head = pickTarget(camera, center)
	if head == nil then
		return
	end

	local target = head.Position
	local prediction = tonumber(cfg.aim_prediction) or 0
	if prediction > 0 then
		local velocity = head.AssemblyLinearVelocity or head.Velocity or Vector3.new()
		target = target + velocity * prediction
	end

	local desired = CFrame.lookAt(camera.CFrame.Position, target)
	local smooth = math.max(tonumber(cfg.aim_smooth) or 12, 0.1)
	local alpha = 1 - math.exp(-smooth * dt)
	camera.CFrame = camera.CFrame:Lerp(desired, alpha)
end

----------------------------------------------------------------------
-- In-game menu
----------------------------------------------------------------------
local MENU_KEY = Enum.KeyCode.RightShift

local menu = {
	gui = nil,
	frame = nil,
	scrolling = nil,
	open = false,
	rows = {},
	selected = 0,
	built = false,
	footer = nil,
}

local THEME = {
	bg = Color3.fromRGB(12, 22, 38),
	bgRow = Color3.fromRGB(15, 28, 47),
	bgRowHover = Color3.fromRGB(23, 41, 65),
	border = Color3.fromRGB(34, 58, 94),
	text = Color3.fromRGB(234, 242, 255),
	muted = Color3.fromRGB(140, 163, 196),
	accent = Color3.fromRGB(125, 211, 252),
	good = Color3.fromRGB(110, 231, 183),
	bad = Color3.fromRGB(251, 113, 133),
}

local function markOverride(key)
	if key then
		localOverride[key] = true
	end
end

local function rowValue(row)
	local v = cfg[row.key]
	if row.kind == "toggle" then
		return truthy(v)
	end
	return v
end

local function activateRow(row)
	if row.kind == "toggle" then
		cfg[row.key] = truthy(cfg[row.key]) and 0 or 1
		localOverride[row.key] = true
		if row.key == "fullbright" then
			setFullbright(truthy(cfg.fullbright))
		end
	elseif row.kind == "stepper" then
		stepRow(row, 1)
	elseif row.kind == "action" then
		row.activate()
	end
end

function stepRow(row, dir)
	if row.kind ~= "stepper" then
		if row.kind == "action" and row.step then
			row.step(dir)
		end
		return
	end
	local value = tonumber(cfg[row.key]) or row.min or 0
	value = value + dir * (row.step or 1)
	value = math.clamp(value, row.min or 0, row.max or value)
	cfg[row.key] = value
	localOverride[row.key] = true
end

local function formatRowValue(row)
	local value = cfg[row.key]
	if row.kind == "toggle" then
		return truthy(value) and "ON" or "OFF"
	end
	if row.kind == "stepper" then
		local decimals = row.decimals or 0
		return string.format("%." .. decimals .. "f", tonumber(value) or 0) .. (row.suffix or "")
	end
	if row.kind == "action" then
		return row.text()
	end
	return ""
end

local function refreshMenu()
	if not menu.built then
		return
	end
	for _, row in ipairs(menu.rows) do
		if row.valueLabel then
			row.valueLabel.Text = formatRowValue(row)
			if row.kind == "toggle" then
				row.valueLabel.TextColor3 = truthy(cfg[row.key]) and THEME.good or THEME.muted
			else
				row.valueLabel.TextColor3 = THEME.accent
			end
		end
		if row.button then
			row.button.BackgroundColor3 = (row.index == menu.selected) and THEME.bgRowHover or THEME.bgRow
		end
	end
	if menu.footer then
		menu.footer.Text = (bridgeOnline and "bridge: linked" or "bridge: local menu")
			.. "  |  config " .. tostring(cfg.aim_key) .. " / " .. tostring(cfg.aim_mode)
	end
end

local function setMenuOpen(open)
	if not menu.built or menu.gui == nil then
		return
	end
	if open and not truthy(cfg.menu) then
		return
	end
	menu.open = open
	menu.gui.Enabled = open
	if open then
		pcall(function()
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			UserInputService.MouseIconEnabled = true
		end)
		refreshMenu()
	end
end

local function makeButton(parent, height, background)
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(1, -12, 0, height)
	button.BackgroundColor3 = background or THEME.bgRow
	button.BackgroundTransparency = 0
	button.BorderSizePixel = 0
	button.Text = ""
	button.AutoButtonColor = false
	button.TextColor3 = THEME.text
	button.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = button
	return button
end

local function addMenuRow(spec)
	local parent = menu.scrolling
	local button = makeButton(parent, 26)
	button.LayoutOrder = #menu.rows + 1

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromOffset(10, 0)
	label.Size = UDim2.new(1, -110, 1, 0)
	label.Font = Enum.Font.Gotham
	label.TextSize = 13
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextColor3 = THEME.text
	label.Text = spec.label
	label.Parent = button

	local valueLabel = Instance.new("TextLabel")
	valueLabel.BackgroundTransparency = 1
	valueLabel.AnchorPoint = Vector2.new(1, 0)
	valueLabel.Position = UDim2.new(1, -10, 0, 0)
	valueLabel.Size = UDim2.fromOffset(90, 26)
	valueLabel.Font = Enum.Font.GothamBold
	valueLabel.TextSize = 12
	valueLabel.TextXAlignment = Enum.TextXAlignment.Right
	valueLabel.TextColor3 = THEME.accent
	valueLabel.Text = ""
	valueLabel.Parent = button

	local row = {
		kind = spec.kind,
		label = spec.label,
		key = spec.key,
		min = spec.min,
		max = spec.max,
		step = spec.step,
		decimals = spec.decimals,
		suffix = spec.suffix,
		text = spec.text,
		activate = spec.activate,
		button = button,
		valueLabel = valueLabel,
	}

	if spec.kind == "stepper" then
		valueLabel.Position = UDim2.new(1, -34, 0, 0)
		valueLabel.Size = UDim2.fromOffset(64, 26)

		local plus = Instance.new("TextButton")
		plus.Size = UDim2.fromOffset(22, 22)
		plus.Position = UDim2.new(1, -26, 0.5, -11)
		plus.BackgroundColor3 = THEME.border
		plus.BorderSizePixel = 0
		plus.Text = "+"
		plus.Font = Enum.Font.GothamBold
		plus.TextSize = 13
		plus.TextColor3 = THEME.text
		plus.Parent = button
		pcall(function()
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(0, 4)
			c.Parent = plus
		end)
		plus.MouseButton1Click:Connect(function()
			stepRow(row, 1)
			refreshMenu()
		end)

		local minus = Instance.new("TextButton")
		minus.Size = UDim2.fromOffset(22, 22)
		minus.Position = UDim2.new(1, -62, 0.5, -11)
		minus.BackgroundColor3 = THEME.border
		minus.BorderSizePixel = 0
		minus.Text = "-"
		minus.Font = Enum.Font.GothamBold
		minus.TextSize = 13
		minus.TextColor3 = THEME.text
		minus.Parent = button
		pcall(function()
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(0, 4)
			c.Parent = minus
		end)
		minus.MouseButton1Click:Connect(function()
			stepRow(row, -1)
			refreshMenu()
		end)
		label.Size = UDim2.new(1, -115, 1, 0)
	end

	button.MouseButton1Click:Connect(function()
		menu.selected = row.index
		activateRow(row)
		refreshMenu()
	end)
	button.MouseEnter:Connect(function()
		if row.index ~= menu.selected then
			button.BackgroundColor3 = THEME.bgRowHover
		end
	end)
	button.MouseLeave:Connect(function()
		if row.index ~= menu.selected then
			button.BackgroundColor3 = THEME.bgRow
		end
	end)

	menu.rows[#menu.rows + 1] = row
	if spec.kind ~= "header" and spec.kind ~= "info" then
		row.index = #menu.rows
		if menu.selected == 0 then
			menu.selected = row.index
		end
	end

	return row
end

local function addHeader(text)
	local parent = menu.scrolling
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -12, 0, 22)
	label.BackgroundTransparency = 1
	label.LayoutOrder = #menu.rows + 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 10
	label.TextColor3 = THEME.accent
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = string.upper(text)
	label.Parent = parent
	menu.rows[#menu.rows + 1] = { kind = "header", label = text }
end

local function buildMenu()
	if menu.built then
		return
	end
	local playerGui = LocalPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FrostbyteMenu"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 9999
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.Size = UDim2.fromOffset(310, 462)
	frame.Position = UDim2.fromOffset(26, 110)
	frame.BackgroundColor3 = THEME.bg
	frame.BorderSizePixel = 0
	frame.ClipsDescendants = true
	frame.Visible = false
	frame.Parent = gui
	pcall(function()
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 10)
		c.Parent = frame
		local stroke = Instance.new("UIStroke")
		stroke.Color = THEME.border
		stroke.Thickness = 1
		stroke.Parent = frame
	end)

	local title = Instance.new("TextButton")
	title.Size = UDim2.new(1, 0, 0, 34)
	title.BackgroundColor3 = Color3.fromRGB(9, 16, 29)
	title.BorderSizePixel = 0
	title.Text = ""
	title.AutoButtonColor = false
	title.Parent = frame

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.Position = UDim2.fromOffset(12, 0)
	titleLabel.Size = UDim2.new(1, -24, 1, 0)
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 13
	titleLabel.TextColor3 = THEME.accent
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Text = "FROSTBYTE  RIVALS"
	titleLabel.Parent = title

	local hint = Instance.new("TextLabel")
	hint.BackgroundTransparency = 1
	hint.AnchorPoint = Vector2.new(1, 0)
	hint.Position = UDim2.new(1, -12, 0, 0)
	hint.Size = UDim2.fromOffset(120, 34)
	hint.Font = Enum.Font.Gotham
	hint.TextSize = 10
	hint.TextColor3 = THEME.muted
	hint.TextXAlignment = Enum.TextXAlignment.Right
	hint.Text = "RShift hide"
	hint.Parent = title

	local scroll = Instance.new("ScrollingFrame")
	scroll.Position = UDim2.fromOffset(0, 34)
	scroll.Size = UDim2.new(1, 0, 1, -58)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 4
	scroll.ScrollBarImageColor3 = THEME.border
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.Parent = frame

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 3)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local footer = Instance.new("TextLabel")
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.new(0, 12, 1, -6)
	footer.Size = UDim2.new(1, -24, 0, 16)
	footer.BackgroundTransparency = 1
	footer.Font = Enum.Font.Gotham
	footer.TextSize = 10
	footer.TextColor3 = THEME.muted
	footer.TextXAlignment = Enum.TextXAlignment.Left
	footer.Text = "bridge: local menu"
	footer.Parent = frame

	menu.gui = gui
	menu.frame = frame
	menu.scrolling = scroll
	menu.footer = footer
	menu.selected = 0

	---------------------------- rows

	addHeader("Visuals")
	addMenuRow({ kind = "toggle", label = "ESP master", key = "esp" })
	addMenuRow({ kind = "toggle", label = "Boxes", key = "boxes" })
	addMenuRow({ kind = "toggle", label = "Names", key = "names" })
	addMenuRow({ kind = "toggle", label = "Distance", key = "distance" })
	addMenuRow({ kind = "toggle", label = "Health bars", key = "health" })
	addMenuRow({ kind = "toggle", label = "Chams", key = "chams" })
	addMenuRow({ kind = "toggle", label = "Fullbright", key = "fullbright" })
	addMenuRow({ kind = "toggle", label = "Watermark", key = "watermark" })

	addHeader("Aim")
	addMenuRow({ kind = "toggle", label = "Aim assist", key = "aim" })
	addMenuRow({ kind = "toggle", label = "Silent aim", key = "silent" })
	addMenuRow({
		kind = "stepper",
		label = "Silent FOV",
		key = "silent_fov",
		min = 25,
		max = 500,
		step = 25,
		suffix = " px",
	})
	addMenuRow({ kind = "toggle", label = "Team check", key = "teamcheck" })
	addMenuRow({ kind = "toggle", label = "Wall check", key = "wallcheck" })
	addMenuRow({ kind = "toggle", label = "Silent wall check", key = "silent_wallcheck" })
	addMenuRow({ kind = "toggle", label = "FOV ring", key = "fovcircle" })
	addMenuRow({
		kind = "action",
		label = "Aim key",
		text = function()
			return string.upper(tostring(cfg.aim_key))
		end,
		activate = function()
			local index = table.find(AIM_KEY_ORDER, cfg.aim_key) or 0
			cfg.aim_key = AIM_KEY_ORDER[(index % #AIM_KEY_ORDER) + 1]
			localOverride.aim_key = true
		end,
		step = function()
			local index = table.find(AIM_KEY_ORDER, cfg.aim_key) or 0
			cfg.aim_key = AIM_KEY_ORDER[(index % #AIM_KEY_ORDER) + 1]
			localOverride.aim_key = true
		end,
	})
	addMenuRow({
		kind = "action",
		label = "Aim mode",
		text = function()
			return cfg.aim_mode == "toggle" and "TOGGLE" or "HOLD"
		end,
		activate = function()
			cfg.aim_mode = cfg.aim_mode == "toggle" and "hold" or "toggle"
			localOverride.aim_mode = true
		end,
		step = function()
			cfg.aim_mode = cfg.aim_mode == "toggle" and "hold" or "toggle"
			localOverride.aim_mode = true
		end,
	})
	addMenuRow({
		kind = "stepper",
		label = "Aim FOV",
		key = "aim_fov",
		min = 40,
		max = 400,
		step = 10,
		suffix = " px",
	})
	addMenuRow({
		kind = "stepper",
		label = "Smoothing",
		key = "aim_smooth",
		min = 2,
		max = 30,
		step = 1,
	})
	addMenuRow({
		kind = "stepper",
		label = "Velocity lead",
		key = "aim_prediction",
		min = 0,
		max = 0.25,
		step = 0.01,
		decimals = 2,
		suffix = " s",
	})

	addHeader("Range")
	addMenuRow({
		kind = "stepper",
		label = "ESP range",
		key = "max_dist",
		min = 50,
		max = 1000,
		step = 25,
		suffix = " m",
	})

	menu.built = true
	frame.Visible = true
	gui.Parent = playerGui
	setMenuOpen(false)

	---------------------------- interaction

	local dragging = false
	local dragStart = nil
	local frameStart = nil

	title.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			dragStart = input.Position
			frameStart = Vector2.new(frame.Position.X.Offset, frame.Position.Y.Offset)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			local delta = input.Position - dragStart
			frame.Position = UDim2.fromOffset(frameStart.X + delta.X, frameStart.Y + delta.Y)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)

	refreshMenu()
end

local function cycleSelection(dir)
	local count = #menu.rows
	for _ = 1, count do
		menu.selected = ((menu.selected - 1 + dir) % count) + 1
		local row = menu.rows[menu.selected]
		if row and row.index then
			refreshMenu()
			return
		end
	end
end

local function keybindRow(dir)
	local row = menu.rows[menu.selected]
	if row == nil then
		return
	end
	if row.kind == "stepper" then
		stepRow(row, dir)
	elseif row.kind == "action" and row.step then
		row.step(dir)
	end
	refreshMenu()
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end

	if input.KeyCode == MENU_KEY then
		if not menu.built then
			buildMenu()
		end
		setMenuOpen(not menu.open)
		return
	end

	if menu.open then
		if input.KeyCode == Enum.KeyCode.Up then
			cycleSelection(-1)
		elseif input.KeyCode == Enum.KeyCode.Down then
			cycleSelection(1)
		elseif input.KeyCode == Enum.KeyCode.Left then
			keybindRow(-1)
		elseif input.KeyCode == Enum.KeyCode.Right then
			keybindRow(1)
		elseif input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.Space then
			local row = menu.rows[menu.selected]
			if row then
				activateRow(row)
				refreshMenu()
			end
		end
		return
	end

	local key = AIM_KEYS[cfg.aim_key] or AIM_KEYS.rmb
	local matches
	if key.EnumType == Enum.UserInputType then
		matches = input.UserInputType == key
	else
		matches = input.KeyCode == key
	end
	if matches and cfg.aim_mode == "toggle" then
		aimToggle = not aimToggle
		silentToggle = aimToggle
	end
end)

buildMenu()

----------------------------------------------------------------------
-- ESP
----------------------------------------------------------------------
local function updatePlayerVisuals(player, camera)
	if player == LocalPlayer then
		return
	end

	local v = visuals[player]
	if v == nil then
		if not hasDrawing then
			return
		end
		v = createVisuals()
		if v == nil then
			return
		end
		visuals[player] = v
	end

	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")

	local visible = false
	local espOn = hasDrawing and truthy(cfg.esp)

	if espOn and head and root and humanoid and humanoid.Health > 0 then
		local distance = (camera.CFrame.Position - root.Position).Magnitude
		if distance <= (tonumber(cfg.max_dist) or 500) then
			local top = head.Position + Vector3.new(0, 0.5, 0)
			local bottom = root.Position - Vector3.new(0, 2.8, 0)
			local topPoint, topOn = camera:WorldToViewportPoint(top)
			local bottomPoint, bottomOn = camera:WorldToViewportPoint(bottom)

			if topPoint.Z > 0 and bottomPoint.Z > 0 and topOn and bottomOn then
				local height = math.abs(bottomPoint.Y - topPoint.Y)
				if height > 4 then
					local width = height * 0.55
					local x = topPoint.X - width / 2
					local y = topPoint.Y

					v.box.Position = Vector2.new(x, y)
					v.box.Size = Vector2.new(width, height)
					v.box.Visible = truthy(cfg.boxes)

					v.nameText.Text = player.Name
					v.nameText.Position = Vector2.new(topPoint.X, y - 20)
					v.nameText.Visible = truthy(cfg.names)

					v.distText.Text = string.format("%d m", math.floor(distance))
					v.distText.Position = Vector2.new(topPoint.X, y + height + 2)
					v.distText.Visible = truthy(cfg.distance)

					local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
					v.hpBg.Position = Vector2.new(x - 7, y - 1)
					v.hpBg.Size = Vector2.new(4, height + 2)
					v.hpBg.Visible = truthy(cfg.health)

					v.hpFill.Color = Color3.fromRGB(110, 231, 183):Lerp(Color3.fromRGB(251, 113, 133), 1 - ratio)
					v.hpFill.Position = Vector2.new(x - 6, y + height * (1 - ratio))
					v.hpFill.Size = Vector2.new(2, math.max(height * ratio, 1))
					v.hpFill.Visible = truthy(cfg.health)

					visible = true
				end
			end
		end
	end

	if not visible then
		v.box.Visible = false
		v.nameText.Visible = false
		v.distText.Visible = false
		v.hpBg.Visible = false
		v.hpFill.Visible = false
	end

	updateChams(player)
end

----------------------------------------------------------------------
-- Frame loop
----------------------------------------------------------------------
local frameAccumulator = 0
local menuRefreshAccumulator = 0

RunService.RenderStepped:Connect(function(dt)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end

	local viewport = camera.ViewportSize
	local center = Vector2.new(viewport.X / 2, viewport.Y / 2)

	for _, player in ipairs(Players:GetPlayers()) do
		updatePlayerVisuals(player, camera)
	end

	updateSilent(camera, center)
	updateAim(camera, center, dt)

	if menu.open then
		pcall(function()
			if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
			if not UserInputService.MouseIconEnabled then
				UserInputService.MouseIconEnabled = true
			end
		end)
		menuRefreshAccumulator = menuRefreshAccumulator + dt
		if menuRefreshAccumulator >= 0.2 then
			menuRefreshAccumulator = 0
			refreshMenu()
		end
	end

	if watermarkLine then
		watermarkLine.Text = string.format("FROSTBYTE  v%s", VERSION)
		watermarkLine.Position = Vector2.new(16, 14)
		watermarkLine.Visible = truthy(cfg.watermark)
	end
	if bridgeLine then
		bridgeLine.Text = bridgeOnline and "bridge: linked" or "bridge: local menu (RShift)"
		bridgeLine.Position = Vector2.new(16, 30)
		bridgeLine.Color = bridgeOnline and Color3.fromRGB(110, 231, 183) or Color3.fromRGB(148, 190, 233)
		bridgeLine.Visible = truthy(cfg.watermark)
	end

	frameAccumulator = frameAccumulator + dt
	if frameAccumulator >= 1 then
		frameAccumulator = 0
		-- keep chams in sync for players who respawned
		for _, player in ipairs(Players:GetPlayers()) do
			updateChams(player)
		end
	end
end)

----------------------------------------------------------------------
-- Config polling
----------------------------------------------------------------------
task.spawn(function()
	task.wait(1)
	while true do
		local body = httpGet(BRIDGE_URL .. "/config")
		if body then
			parseConfig(body)
			bridgeOnline = true
			setFullbright(truthy(cfg.fullbright))
		else
			bridgeOnline = false
		end
		if menu.open then
			refreshMenu()
		end
		task.wait(CONFIG_TICK)
	end
end)
