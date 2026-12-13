-- Frostbyte :: Rivals suite
-- Version 1.19.0
-- Live config bridge: {{BRIDGE}}/config
-- In-game menu: RightShift (works standalone, no desktop app needed)
-- Requires an executor with HttpGet (all mainstream ones have it).
-- Drawing is used for the ESP overlay; aim assist and silent aim work without it.
-- Silent aim uses executor metamethod hooks (hookmetamethod / getrawmetatable).

local BRIDGE_URL = "{{BRIDGE}}"
local VERSION = "1.19.0"
local CONFIG_TICK = 0.75

----------------------------------------------------------------------
-- Terminal: in-game log ring buffer, shown on the Log tab
----------------------------------------------------------------------
local LOG_MAX = 140
local logLines = {}

local LOG_COLORS = {
	info = "rgb(150,165,185)",
	ok = "rgb(140,220,175)",
	warn = "rgb(255,186,110)",
	hit = "rgb(150,205,255)",
	danger = "rgb(255,140,120)",
}

local function log(kind, message)
	local stamp = os.date("%H:%M:%S")
	logLines[#logLines + 1] = {
		time = stamp,
		kind = kind or "info",
		text = tostring(message),
	}
	while #logLines > LOG_MAX do
		table.remove(logLines, 1)
	end
	print(string.format("[Frostbyte %s] %s", stamp, message))
end

log("ok", "boot v" .. VERSION)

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
local DEFAULTS = {
	esp = 1,
	boxes = 1,
	names = 1,
	distance = 1,
	health = 1,
	chams = 0,
	fullbright = 0,
	watermark = 0,
	aim = 0,
	silent = 1,
	fire_snap = 0,
	lock_aim = 0,
	auto_fallback = 1,
	bots = 1,
	bulletcatch = 1,
	tracer = 1,
	stats = 1,
	hitbox = 0,
	triggerbot = 0,
	cursor_aim = 0,
	trig_radius = 18,
	teamcheck = 1,
	wallcheck = 1,
	silent_wallcheck = 0,
	fovcircle = 1,
	aim_key = "rmb",
	aim_mode = "hold",
	aim_fov = 140,
	silent_fov = 250,
	silent_mode = "auto",
	aim_smooth = 12,
	aim_maxspeed = 540,
	aim_prediction = 0.06,
	max_dist = 500,
	menu = 1,
}

local cfg = {}
for key, value in pairs(DEFAULTS) do
	cfg[key] = value
end

-- keys changed from the in-game menu stop following the desktop bridge
local localOverride = {}

local bridgeOnline = false

local function httpGet(url)
	-- Try the most universal fetch first (works on minimal executors), then
	-- fall back to executor-specific request APIs.
	local attempts = {
		function() return game:HttpGet(url) end,
		function() return game:HttpGetAsync(url) end,
		function() if httpget then return httpget(url) end end,
		function() if syn and syn.request then return syn.request({ Url = url, Method = "GET" }).Body end end,
		function() if http and http.request then return http.request({ Url = url, Method = "GET" }).Body end end,
		function() if request then return request({ Url = url, Method = "GET" }).Body end end,
	}
	for _, attempt in ipairs(attempts) do
		local ok, body = pcall(attempt)
		if ok and type(body) == "string" and #body > 0 then
			return body
		end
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
local tracerLine = nil
local targetDot = nil
local watermarkLine = nil
local bridgeLine = nil
local statusLine = nil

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
		fovCircle.Color = Color3.fromRGB(220, 238, 255)
		fovCircle.Transparency = 0.3
		fovCircle.Visible = false

		tracerLine = Drawing.new("Line")
		tracerLine.Thickness = 1.5
		tracerLine.Color = Color3.fromRGB(255, 236, 170)
		tracerLine.Transparency = 0.15
		tracerLine.Visible = false

		targetDot = Drawing.new("Circle")
		targetDot.Thickness = 1.5
		targetDot.NumSides = 24
		targetDot.Radius = 6
		targetDot.Filled = false
		targetDot.Color = Color3.fromRGB(120, 255, 170)
		targetDot.Transparency = 0.1
		targetDot.Visible = false

		watermarkLine = nil

		bridgeLine = Drawing.new("Text")
		bridgeLine.Center = false
		bridgeLine.Outline = true
		bridgeLine.OutlineColor = Color3.fromRGB(0, 0, 0)
		bridgeLine.Size = 12
		bridgeLine.Font = 2
		bridgeLine.Color = Color3.fromRGB(155, 190, 220)
		bridgeLine.Visible = false

		statusLine = Drawing.new("Text")
		statusLine.Center = false
		statusLine.Outline = true
		statusLine.OutlineColor = Color3.fromRGB(0, 0, 0)
		statusLine.Size = 11
		statusLine.Font = 2
		statusLine.Color = Color3.fromRGB(150, 165, 185)
		statusLine.Visible = false
	end)
end

initOverlay()

-- client-side hitbox expander: one invisible welded box around the aimed head,
-- so a shot that passes near the target still registers on it
local hitboxes = {}

local function clearHitbox(model)
	local part = hitboxes[model]
	if part ~= nil then
		pcall(function()
			part:Destroy()
		end)
		hitboxes[model] = nil
	end
end

local function applyHitbox(head)
	if not truthy(cfg.hitbox) or head == nil then
		return
	end
	local model = head.Parent
	if model == nil or not model:IsA("Model") then
		return
	end
	local existing = hitboxes[model]
	if existing ~= nil and existing.Parent ~= nil then
		return
	end
	pcall(function()
		local box = Instance.new("Part")
		box.Name = "hb"
		box.Size = Vector3.new(4.2, 5.6, 4.2)
		box.Transparency = 1
		box.CanCollide = false
		box.CanQuery = true
		box.CanTouch = false
		box.Anchored = false
		box.Massless = true
		box.CFrame = head.CFrame
		box.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = box
		weld.Part1 = head
		weld.Parent = box
		hitboxes[model] = box
	end)
end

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
		v.nameText.OutlineColor = Color3.fromRGB(0, 0, 0)
		v.nameText.Size = 16
		v.nameText.Font = 2
		v.nameText.Color = Color3.fromRGB(240, 248, 255)
		v.nameText.Visible = false

		v.distText = Drawing.new("Text")
		v.distText.Center = true
		v.distText.Outline = true
		v.distText.OutlineColor = Color3.fromRGB(0, 0, 0)
		v.distText.Size = 13
		v.distText.Font = 2
		v.distText.Color = Color3.fromRGB(190, 210, 235)
		v.distText.Visible = false

		v.hpBg = Drawing.new("Square")
		v.hpBg.Filled = true
		v.hpBg.Color = Color3.fromRGB(5, 7, 10)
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

----------------------------------------------------------------------
-- Executor capability report
----------------------------------------------------------------------
local caps = {
	drawing = hasDrawing,
	hooks = type(hookmetamethod) == "function",
	metatable = type(getrawmetatable) == "function",
	namecall = type(getnamecallmethod) == "function",
	newcclosure = type(newcclosure) == "function",
	checkcaller = type(checkcaller) == "function",
	moveMouse = type(mousemoverel) == "function",
	click = type(mouse1click) == "function",
	fetch = type(game.HttpGet) == "function",
}

do
	local executorName = "unknown"
	if type(getexecutorname) == "function" then
		local ok, name = pcall(getexecutorname)
		if ok and type(name) == "string" then
			executorName = name
		end
	end
	log("info", "executor: " .. executorName)
	log("info", string.format(
		"caps  draw:%s  hooks:%s  mt:%s  namecall:%s  cclosure:%s  caller:%s",
		caps.drawing and "y" or "n",
		caps.hooks and "y" or "n",
		caps.metatable and "y" or "n",
		caps.namecall and "y" or "n",
		caps.newcclosure and "y" or "n",
		caps.checkcaller and "y" or "n"
	))
	if not caps.hooks then
		log("warn", "no metamethod hooks -> camera fallback drives aim")
		log("info", "this executor: turn on Trigger bot for clean shots")
	end
	if not caps.drawing then
		log("warn", "no Drawing -> ESP running in gui mode (Highlight + tags)")
	end
end

----------------------------------------------------------------------
-- GUI ESP: Highlight + BillboardGui. No Drawing, no hooks, no executor
-- APIs. This is the path used when Drawing is unavailable.
----------------------------------------------------------------------
local guiEsp = { entries = {} }

local GUIFILL = Color3.fromRGB(96, 190, 255)
local GUIOUTLINE = Color3.fromRGB(200, 238, 255)
local GUINAME = Color3.fromRGB(238, 246, 255)
local GUIINFO = Color3.fromRGB(150, 214, 255)

local function guiEspClear(player)
	local entry = guiEsp.entries[player]
	if entry == nil then
		return
	end
	if entry.highlight then
		pcall(function()
			entry.highlight:Destroy()
		end)
	end
	if entry.billboard then
		pcall(function()
			entry.billboard:Destroy()
		end)
	end
	guiEsp.entries[player] = nil
end

local function guiEspUpdate(player, character, head, humanoid, distance)
	local entry = guiEsp.entries[player]
	if entry == nil then
		entry = {}
		guiEsp.entries[player] = entry
	end

	if entry.highlight == nil or entry.highlight.Parent ~= character then
		if entry.highlight then
			pcall(function()
				entry.highlight:Destroy()
			end)
		end
		local ok, highlight = pcall(function()
			local h = Instance.new("Highlight")
			h.Name = "fbchams"
			h.FillColor = GUIFILL
			h.FillTransparency = 0.55
			h.OutlineColor = GUIOUTLINE
			h.OutlineTransparency = 0
			h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			h.Adornee = character
			h.Parent = character
			return h
		end)
		entry.highlight = ok and highlight or nil
	end

	if entry.billboard == nil or entry.billboard.Parent ~= head then
		if entry.billboard then
			pcall(function()
				entry.billboard:Destroy()
			end)
		end
		local ok, billboard = pcall(function()
			local bb = Instance.new("BillboardGui")
			bb.Name = "fbtag"
			bb.Size = UDim2.fromOffset(190, 42)
			bb.StudsOffset = Vector3.new(0, 2.6, 0)
			bb.AlwaysOnTop = true
			bb.LightInfluence = 0
			bb.Adornee = head
			bb.MaxDistance = 900

			local nameLabel = Instance.new("TextLabel")
			nameLabel.Name = "title"
			nameLabel.Size = UDim2.new(1, 0, 0.58, 0)
			nameLabel.BackgroundTransparency = 1
			nameLabel.Font = Enum.Font.GothamBold
			nameLabel.TextSize = 13
			nameLabel.TextColor3 = GUINAME
			nameLabel.TextStrokeTransparency = 0.35
			nameLabel.Text = player.Name
			nameLabel.Parent = bb

			local infoLabel = Instance.new("TextLabel")
			infoLabel.Name = "info"
			infoLabel.Size = UDim2.new(1, 0, 0.42, 0)
			infoLabel.Position = UDim2.fromScale(0, 0.58)
			infoLabel.BackgroundTransparency = 1
			infoLabel.Font = Enum.Font.Gotham
			infoLabel.TextSize = 11
			infoLabel.TextColor3 = GUIINFO
			infoLabel.TextStrokeTransparency = 0.45
			infoLabel.Parent = bb

			bb.Parent = head
			return bb
		end)
		entry.billboard = ok and billboard or nil
		entry.infoLabel = entry.billboard and entry.billboard:FindFirstChild("info") or nil
	end

	if entry.infoLabel then
		local health = humanoid and math.floor(humanoid.Health) or 0
		entry.infoLabel.Text = string.format("%d m   %d hp", math.floor(distance), health)
	end

	if entry.billboard then
		entry.billboard.Enabled = truthy(cfg.names) or truthy(cfg.distance) or truthy(cfg.health)
	end
end

local function updateGuiEsp(camera)
	local espOn = truthy(cfg.esp)
	local maxDist = tonumber(cfg.max_dist) or 500
	local seen = {}

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer then
			local character = player.Character
			local head = character and character:FindFirstChild("Head")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")

			if espOn and head and root and humanoid and humanoid.Health > 0 then
				local distance = (camera.CFrame.Position - root.Position).Magnitude
				if distance <= maxDist then
					seen[player] = true
					pcall(guiEspUpdate, player, character, head, humanoid, distance)
				end
			end
		end
	end

	for player in pairs(guiEsp.entries) do
		if not seen[player] then
			guiEspClear(player)
		end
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

local npcCache = {}
local npcClock = 0

local function findRigHead(model)
	local head = model:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head
	end
	for _, name in ipairs({ "UpperTorso", "Torso", "HumanoidRootPart", "Head" }) do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	for _, child in ipairs(model:GetChildren()) do
		if child:IsA("Model") then
			local nested = findRigHead(child)
			if nested then
				return nested
			end
		end
	end
	return nil
end

local function refreshNpcs()
	if not truthy(cfg.bots) then
		npcCache = {}
		return
	end
	local now = os.clock()
	if now - npcClock < 2.0 then
		return
	end
	npcClock = now

	local list = {}
	local localCharacter = LocalPlayer.Character
	-- bounded breadth-first walk: shallow parts of the tree only, so big maps stay cheap
	local queue = { Workspace }
	local index = 1
	local scanned = 0
	while index <= #queue and scanned < 1200 and #list < 64 do
		local node = queue[index]
		index = index + 1
		for _, child in ipairs(node:GetChildren()) do
			scanned = scanned + 1
			if scanned > 1200 then
				break
			end
			queue[#queue + 1] = child
			if child:IsA("Model") and child ~= localCharacter then
				if Players:GetPlayerFromCharacter(child) == nil then
					local part = findRigHead(child)
					if part then
						list[#list + 1] = {
							model = child,
							part = part,
							humanoid = child:FindFirstChildOfClass("Humanoid"),
						}
					end
				end
			end
		end
	end
	npcCache = list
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

	refreshNpcs()
	for _, npc in ipairs(npcCache) do
		local head = npc.part
		if head.Parent ~= nil and (npc.humanoid == nil or npc.humanoid.Health > 0) then
			local point, onScreen = camera:WorldToViewportPoint(head.Position)
			if point.Z > 0 and onScreen then
				local delta = (Vector2.new(point.X, point.Y) - center).Magnitude
				if delta <= fov and delta < bestScore then
					best = head
					bestScore = delta
				end
			end
		end
	end

	return best
end

local function pickSilent(camera, center)
	local fov = tonumber(cfg.silent_fov) or 200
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
						best = part
						bestScore = delta
					end
				end
			end
		end
	end

	refreshNpcs()
	for _, npc in ipairs(npcCache) do
		local part = npc.part
		if part.Parent ~= nil and (npc.humanoid == nil or npc.humanoid.Health > 0) then
			local point, onScreen = camera:WorldToViewportPoint(part.Position)
			if point.Z > 0 and onScreen then
				local delta = (Vector2.new(point.X, point.Y) - center).Magnitude
				if delta <= fov and delta < bestScore then
					best = part
					bestScore = delta
				end
			end
		end
	end

	-- one visibility test, on the winner only
	if best ~= nil and truthy(cfg.silent_wallcheck) and not canSee(best) then
		return nil
	end

	return best
end

local function targetStillValid(part, camera, center)
	if part == nil or part.Parent == nil then
		return false
	end
	local humanoid = part.Parent:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return false
	end
	local point, onScreen = camera:WorldToViewportPoint(part.Position)
	if point.Z <= 0 or not onScreen then
		return false
	end
	local delta = (Vector2.new(point.X, point.Y) - center).Magnitude
	if delta > (tonumber(cfg.aim_fov) or 140) + 30 then
		return false
	end
	if truthy(cfg.wallcheck) and not canSee(part) then
		return false
	end
	return true
end

----------------------------------------------------------------------
-- Silent aim (mouse + raycast hooks)
----------------------------------------------------------------------
local silentState = {
	ready = false,
	namecallOk = false,
	active = false,
	hits = 0,
	targetPos = nil,
	targetPart = nil,
	lastEvent = "",
	events = {},
}

local oldIndexRef = nil
local oldNamecallRef = nil
local loggedRemotes = {}
local tracerUntil = 0
local lastTargetName = ""

local function pushEvent(tag)
	if tag == nil then
		return
	end
	silentState.lastEvent = tag
	local events = silentState.events
	events[#events + 1] = tag
	while #events > 5 do
		table.remove(events, 1)
	end
end

local function noteRedirect(tag)
	silentState.hits = silentState.hits + 1
	pushEvent(tag)
	if silentState.hits <= 3 or silentState.hits % 10 == 0 then
		log("hit", string.format("%s  redirect #%d", tag, silentState.hits))
	end
	if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
		tracerUntil = os.clock() + 0.12
	end
end

local function aimedUnit(origin, tag)
	local pos = silentState.targetPos
	if pos == nil then
		return nil
	end
	local delta = pos - origin
	if delta.Magnitude < 0.05 then
		return nil
	end
	noteRedirect(tag)
	return delta.Unit
end

local SHOT_REMOTES = {
	UseItem = true,
	SnowballThrow = true,
	Shoot = true,
	Fire = true,
	FireWeapon = true,
	Gun = true,
	Bullet = true,
	Attack = true,
	Swing = true,
	Cast = true,
	Hit = true,
	Melee = true,
}

-- rewrite shot arguments fired at the server (origin/direction/ray/mouse target)
local function rewriteValue(value, ctx, depth)
	local kind = typeof(value)
	if kind == "Vector3" then
		local magnitude = value.Magnitude
		local hitRadius = ctx.loose and 30 or 15
		local dotFloor = ctx.loose and 0.3 or 0.55
		local shortFloor = ctx.loose and 0.5 or 0.8
		if ctx.mouseHit ~= nil and (value - ctx.mouseHit).Magnitude < hitRadius then
			return silentState.targetPos, true
		elseif magnitude > 0.5 and magnitude < 2 then
			if (value / magnitude):Dot(ctx.look) > shortFloor then
				return ctx.unit, true
			end
		elseif magnitude >= 2 and magnitude <= 600 then
			if (value / magnitude):Dot(ctx.look) > dotFloor then
				return ctx.unit * magnitude, true
			end
		end
	elseif kind == "Ray" then
		return Ray.new(value.Origin, ctx.unit * value.Direction.Magnitude), true
	elseif kind == "CFrame" then
		return CFrame.lookAt(value.Position, silentState.targetPos), true
	elseif kind == "Instance" then
		local targetPart = silentState.targetPart
		if targetPart ~= nil then
			if value == ctx.mouseTarget then
				return targetPart, true
			end
			if ctx.loose then
				-- anything that is not the aimed character gets pointed at it
				local targetModel = targetPart.Parent
				if value:IsA("Humanoid") then
					local aimedHumanoid = targetModel and targetModel:FindFirstChildOfClass("Humanoid")
					if aimedHumanoid ~= nil and value ~= aimedHumanoid then
						return aimedHumanoid, true
					end
				elseif value:IsA("Model") then
					if targetModel ~= nil and value ~= targetModel then
						return targetModel, true
					end
				elseif value:IsA("Player") then
					local aimedPlayer = targetModel and Players:GetPlayerFromCharacter(targetModel)
					if aimedPlayer ~= nil and value ~= aimedPlayer then
						return aimedPlayer, true
					end
				elseif value:IsA("BasePart") then
					local owner = value.Parent
					if owner ~= nil and owner ~= targetModel and value ~= targetPart then
						return targetPart, true
					end
				end
			end
		end
	elseif kind == "table" and depth < 3 then
		local copy = nil
		for key, inner in pairs(value) do
			local replaced, changed = rewriteValue(inner, ctx, depth + 1)
			if changed then
				if copy == nil then
					copy = {}
					for k, v in pairs(value) do
						copy[k] = v
					end
				end
				copy[key] = replaced
			end
		end
		if copy ~= nil then
			return copy, true
		end
	end
	return value, false
end

local function rewriteShotArgs(tag, loose, ...)
	local args = table.pack(...)
	local cam = Workspace.CurrentCamera
	if cam == nil or silentState.targetPos == nil then
		return nil
	end

	local origin = cam.CFrame.Position
	local unit = aimedUnit(origin, tag)
	if unit == nil then
		return nil
	end

	local mouseHit = nil
	local mouseTarget = nil
	pcall(function()
		if oldIndexRef ~= nil then
			mouseHit = oldIndexRef(mouse, "Hit").Position
			mouseTarget = oldIndexRef(mouse, "Target")
		else
			mouseHit = mouse.Hit.Position
			mouseTarget = mouse.Target
		end
	end)

	local ctx = {
		unit = unit,
		look = cam.CFrame.LookVector,
		mouseHit = mouseHit,
		mouseTarget = mouseTarget,
		loose = loose == true,
	}
	local changedAny = false
	for index = 1, args.n do
		local replaced, changed = rewriteValue(args[index], ctx, 0)
		if changed then
			args[index] = replaced
			changedAny = true
		end
	end

	if not changedAny then
		return nil
	end
	return args
end

-- Only rewrite calls that originate inside the game. Without this guard our
-- own reads come back through the hook and feed on themselves.
local hasCheckCaller = type(checkcaller) == "function"

local function fromGame()
	if not hasCheckCaller then
		return true
	end
	local ok, result = pcall(checkcaller)
	return ok and result == false
end

local function closure(fn)
	if type(newcclosure) == "function" then
		local ok, wrapped = pcall(newcclosure, fn)
		if ok and type(wrapped) == "function" then
			return wrapped
		end
	end
	return fn
end

local function installSilentHooks()
	local indexHook = function(self, key)
		if not fromGame() then
			return nil
		end
		if silentState.active and self == mouse and silentState.targetPos then
			if key == "Hit" then
				noteRedirect("mouse.Hit")
				return CFrame.new(silentState.targetPos)
			elseif key == "Target" then
				noteRedirect("mouse.Target")
				return silentState.targetPart
			elseif key == "UnitRay" then
				local cam = Workspace.CurrentCamera
				if cam then
					local unit = aimedUnit(cam.CFrame.Position, "mouse.UnitRay")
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
		if not fromGame() then
			return nil
		end
		if not silentState.active then
			return nil
		end
		local method = getnamecallmethod and getnamecallmethod() or nil
		local cam = Workspace.CurrentCamera
		if method == nil or cam == nil then
			return nil
		end

		if method == "ScreenPointToRay" or method == "ViewportPointToRay" then
			local unit = aimedUnit(cam.CFrame.Position, method)
			if unit then
				return Ray.new(cam.CFrame.Position, unit)
			end
		elseif method == "Raycast" then
			local origin, direction, params = ...
			if typeof(origin) == "Vector3" and typeof(direction) == "Vector3" then
				local len = direction.Magnitude
				if len > 0.1 then
					local look = cam.CFrame.LookVector
					local fromCam = (origin - cam.CFrame.Position).Magnitude < 8
					if fromCam or (direction / len):Dot(look) > 0.5 then
						local unit = aimedUnit(origin, "Raycast")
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
					local unit = aimedUnit(ray.Origin, method)
					if unit then
						return oldNamecallRef(self, Ray.new(ray.Origin, unit * ray.Direction.Magnitude), select(2, ...))
					end
				end
			end
		elseif method == "FireServer" or method == "InvokeServer" then
			-- only bend shots while the trigger is down, so other remotes stay untouched
			local shooting = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
			if shooting then
				local loose = SHOT_REMOTES[self.Name] == true
				local rewritten = rewriteShotArgs("remote:" .. self.Name, loose, ...)
				if rewritten ~= nil then
					if not loggedRemotes[self] then
						loggedRemotes[self] = true
						print(string.format("[Frostbyte] shot remote: %s", self:GetFullName()))
					end
					return oldNamecallRef(self, table.unpack(rewritten, 1, rewritten.n))
				end
			end
		end

		return nil
	end

	if type(hookmetamethod) == "function" then
		oldIndexRef = hookmetamethod(game, "__index", closure(function(self, key)
			local result = indexHook(self, key)
			if result ~= nil then
				return result
			end
			return oldIndexRef(self, key)
		end))
		oldNamecallRef = hookmetamethod(game, "__namecall", closure(function(self, ...)
			local result = namecallHook(self, ...)
			if result ~= nil then
				return result
			end
			return oldNamecallRef(self, ...)
		end))
		silentState.ready = true
		silentState.namecallOk = type(getnamecallmethod) == "function"
		log("ok", "hooks installed via hookmetamethod")
		return true
	end

	local mt = nil
	if type(getrawmetatable) == "function" then
		local ok, result = pcall(getrawmetatable, game)
		if ok then
			mt = result
		end
	end

	if mt and type(setreadonly) == "function" and type(getnamecallmethod) == "function" then
		local oldIndex = mt.__index
		local oldNamecall = mt.__namecall
		if oldIndex == nil and oldNamecall == nil then
			log("warn", "game metatable has no __index/__namecall to wrap")
			return false
		end
		oldIndexRef = function(_, ...)
			return oldIndex(...)
		end
		oldNamecallRef = function(_, ...)
			return oldNamecall(...)
		end
		local ok = pcall(function()
			setreadonly(mt, false)
			mt.__index = closure(function(self, key)
				local result = indexHook(self, key)
				if result ~= nil then
					return result
				end
				return oldIndex(self, key)
			end)
			mt.__namecall = closure(function(self, ...)
				local result = namecallHook(self, ...)
				if result ~= nil then
					return result
				end
				return oldNamecall(self, ...)
			end)
			setreadonly(mt, true)
		end)
		if ok then
			silentState.ready = true
			silentState.namecallOk = true
			log("ok", "hooks installed via getrawmetatable")
			return true
		end
		log("warn", "getrawmetatable present but the metatable is locked")
	end

	return false
end

pcall(installSilentHooks)

-- executor primitives that work without metamethod hooks
local canMoveMouse = type(mousemoverel) == "function"
local canClick = type(mouse1click) == "function"

do
	local executor = "unknown"
	pcall(function()
		if type(identifyexecutor) == "function" then
			executor = identifyexecutor()
		end
	end)
	log("info", string.format("executor %s  mouse-move %s  click %s",
		executor,
		canMoveMouse and "yes" or "no",
		canClick and "yes" or "no"))
end

-- one short on-screen line only when a hook is missing, auto-clears
local function hookToast(text)
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "FrostbyteHookNotice"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 90
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromOffset(520, 22)
	label.Position = UDim2.fromOffset(16, 16)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 13
	label.TextColor3 = Color3.fromRGB(255, 196, 120)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = text
	label.Parent = gui
	gui.Parent = playerGui
	task.delay(7, function()
		if gui.Parent then
			gui:Destroy()
		end
	end)
end

if not silentState.ready then
	hookToast("silent aim off - executor blocks hooks")
	log("warn", "index hook BLOCKED - this executor will not let a script bend shots")
else
	log("ok", "index hook READY")
end
if not silentState.namecallOk then
	hookToast("remote rewrite off - executor lacks getnamecallmethod")
	log("warn", "namecall hook BLOCKED - remote arguments cannot be rewritten")
else
	log("ok", "namecall hook READY")
end

if not silentState.ready then
	if truthy(cfg.auto_fallback) then
		log("warn", "no hooks - camera fallback ARMED, aim will follow the target")
	else
		log("warn", "no hooks and fallback off - silent aim will do nothing")
	end
	log("warn", "swap to Wave / Solara / Delta for true silent aim")
end

local function updateSilent(camera, center)
	silentState.active = false
	silentState.targetPos = nil
	silentState.targetPart = nil

	if not truthy(cfg.hitbox) and next(hitboxes) ~= nil then
		for model in pairs(hitboxes) do
			clearHitbox(model)
		end
	end

	if not truthy(cfg.silent) then
		return
	end

	local localHumanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
	if localHumanoid and localHumanoid.Health <= 0 then
		return
	end

	local active = true
	if cfg.silent_mode == "hold" then
		active = aimInputDown()
	end
	if not active then
		return
	end

	local head = pickSilent(camera, center)
	if head == nil then
		lastTargetName = ""
		return
	end

	local targetName = (head.Parent and head.Parent.Name) or "?"
	if targetName ~= lastTargetName then
		lastTargetName = targetName
		log("info", string.format("target -> %s", targetName))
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

	applyHitbox(head)
end

----------------------------------------------------------------------
-- Aim assist (sticky target, angular smoothing, speed clamp)
----------------------------------------------------------------------
local aimLock = { part = nil, untilTime = 0 }

-- hard lock: camera stays on the enemy head every frame, so any shot follows it
local function lockAim(camera, center)
	if not truthy(cfg.lock_aim) or not truthy(cfg.silent) then
		return false
	end

	-- reuse the target picked once per frame in updateSilent
	local target = silentState.targetPos
	if target == nil then
		return false
	end

	local origin = camera.CFrame.Position
	if (target - origin).Magnitude < 0.5 then
		return false
	end

	camera.CFrame = CFrame.lookAt(origin, target)
	return true
end

-- snap the camera onto the target on the fire frame:
-- games build the shot from the camera, so the bullet traces the enemy with no hooks
local function fireSnap(camera, center)
	if not truthy(cfg.fire_snap) or not truthy(cfg.silent) then
		return false
	end
	if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
		return false
	end

	local target = silentState.targetPos
	if target == nil then
		return false
	end

	local origin = camera.CFrame.Position
	if (target - origin).Magnitude < 0.5 then
		return false
	end

	camera.CFrame = CFrame.lookAt(origin, target)
	return true
end

local function updateAim(camera, center, dt)
	if fovCircle then
		local ringFov = truthy(cfg.silent) and (tonumber(cfg.silent_fov) or 160) or (tonumber(cfg.aim_fov) or 140)
		fovCircle.Radius = ringFov
		fovCircle.Position = center
		fovCircle.Visible = hasDrawing and truthy(cfg.fovcircle) and (truthy(cfg.silent) or truthy(cfg.aim))
	end

	if lockAim(camera, center) then
		return
	end

	if fireSnap(camera, center) then
		return
	end

	-- Fallback path. Silent aim lives inside metamethod hooks; if the executor
	-- blocks them there is no hookless way to bend a shot. The camera is the
	-- only remaining lever, so use it instead of doing nothing.
	if truthy(cfg.silent) and not silentState.ready and truthy(cfg.auto_fallback) then
		local target = silentState.targetPos
		if target ~= nil then
			local origin = camera.CFrame.Position
			if (target - origin).Magnitude > 0.5 then
				camera.CFrame = CFrame.lookAt(origin, target)
				return
			end
		end
	end

	local localHumanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
	if not truthy(cfg.aim) or (localHumanoid and localHumanoid.Health <= 0) then
		aimToggle = false
		aimLock.part = nil
		return
	end

	-- only defer to silent aim when it can actually deliver
	if silentState.active and silentState.ready then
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
		aimLock.part = nil
		return
	end

	local targetPart
	if aimLock.part and os.clock() < aimLock.untilTime
		and targetStillValid(aimLock.part, camera, center) then
		targetPart = aimLock.part
	else
		targetPart = pickTarget(camera, center)
		aimLock.part = targetPart
		aimLock.untilTime = os.clock() + 0.35
	end
	if targetPart == nil then
		return
	end

	local target = targetPart.Position
	local prediction = tonumber(cfg.aim_prediction) or 0
	if prediction > 0 then
		local velocity = targetPart.AssemblyLinearVelocity or targetPart.Velocity or Vector3.new()
		target = target + velocity * prediction
	end

	local origin = camera.CFrame.Position
	local offset = target - origin
	if offset.Magnitude < 0.5 then
		return
	end

	local currentDir = camera.CFrame.LookVector
	local desiredDir = offset.Unit
	local dot = math.clamp(currentDir:Dot(desiredDir), -1, 1)
	local angle = math.acos(dot)

	if angle <= 0.003 then
		return
	end

	local smooth = math.max(tonumber(cfg.aim_smooth) or 12, 0.5)
	local ease = 1 - math.exp(-smooth * dt)

	-- if the player is actively moving the mouse, ease off so aim never fights input
	local mouseDelta = UserInputService:GetMouseDelta()
	if mouseDelta.Magnitude > 3 then
		ease = ease * 0.45
	end

	local maxStep = math.rad(tonumber(cfg.aim_maxspeed) or 540) * dt
	local t = math.min(ease, maxStep / math.max(angle, 0.0001))

	local newDir = currentDir:Lerp(desiredDir, t)
	if newDir.Magnitude < 0.001 then
		return
	end
	newDir = newDir.Unit
	camera.CFrame = CFrame.lookAt(origin, origin + newDir)
end

----------------------------------------------------------------------
-- Executor-level assist: real mouse movement and real clicks.
-- These need no metamethod hooks, so they still work on locked-down executors.
----------------------------------------------------------------------
local lastClick = 0
local aimAssistClock = 0

local function runInputAssist(camera, center)
	if not truthy(cfg.silent) then
		return
	end

	local pos = silentState.targetPos
	if pos == nil then
		return
	end

	local point, onScreen = camera:WorldToViewportPoint(pos)
	if point.Z <= 0 or not onScreen then
		return
	end

	local dx = point.X - center.X
	local dy = point.Y - center.Y
	local distance = math.sqrt(dx * dx + dy * dy)

	-- cursor aim: nudge the real cursor toward the target with a speed clamp
	if truthy(cfg.cursor_aim) and canMoveMouse and distance > 2 then
		local smooth = math.max(tonumber(cfg.aim_smooth) or 12, 0.5)
		local ease = math.clamp(1 - math.exp(-smooth * 0.016), 0.05, 0.6)
		local stepX = dx * ease
		local stepY = dy * ease
		pcall(function()
			mousemoverel(math.floor(stepX), math.floor(stepY))
		end)
	end

	-- trigger bot: click only when the crosshair is already on the target
	if truthy(cfg.triggerbot) and canClick then
		local radius = tonumber(cfg.trig_radius) or 18
		local now = os.clock()
		if distance <= radius
			and now - lastClick > 0.08
			and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
			lastClick = now
			pcall(function()
				mouse1click()
			end)
			log("hit", string.format("triggerbot click (%.0f px)", distance))
		end
	end
end

----------------------------------------------------------------------
-- In-game menu (clean dark panel)
----------------------------------------------------------------------
local MENU_KEY = Enum.KeyCode.RightShift
local PANEL_W = 352
local PANEL_H = 500

local THEME = {
	panel = Color3.fromRGB(6, 8, 12),
	titleBar = Color3.fromRGB(4, 5, 8),
	row = Color3.fromRGB(14, 17, 24),
	rowHover = Color3.fromRGB(20, 24, 33),
	rowSelected = Color3.fromRGB(22, 27, 37),
	border = Color3.fromRGB(30, 35, 46),
	text = Color3.fromRGB(240, 246, 255),
	muted = Color3.fromRGB(126, 135, 152),
	accent = Color3.fromRGB(214, 236, 255),
	accentDim = Color3.fromRGB(150, 196, 230),
	pillOff = Color3.fromRGB(34, 38, 48),
	thumbOff = Color3.fromRGB(132, 141, 160),
	thumbOn = Color3.fromRGB(5, 7, 10),
	chip = Color3.fromRGB(9, 11, 16),
}

local menu = {
	gui = nil,
	frame = nil,
	tabs = {},
	contents = {},
	rows = {},
	footer = nil,
	open = false,
	built = false,
	tab = "visuals",
	selectedRow = nil,
	refreshClock = 0,
}

local terminated = false
local terminate = nil
local renderConn = nil
local inputConn = nil

local function rowVisible(row)
	return row ~= nil and row.tab == menu.tab and row.kind ~= "header"
end

local function visibleRows()
	local list = {}
	for _, row in ipairs(menu.rows) do
		if rowVisible(row) then
			list[#list + 1] = row
		end
	end
	return list
end

local function stepRow(row, dir)
	if row.kind == "stepper" then
		local value = tonumber(cfg[row.key]) or row.min or 0
		value = math.clamp(value + dir * (row.step or 1), row.min or 0, row.max or value)
		cfg[row.key] = value
		localOverride[row.key] = true
	elseif row.kind == "action" and row.step then
		row.step(dir)
	end
end

local function activateRow(row)
	if row.kind == "toggle" then
		cfg[row.key] = truthy(cfg[row.key]) and 0 or 1
		localOverride[row.key] = true
		log("info", string.format("%s -> %s", row.label or row.key, truthy(cfg[row.key]) and "ON" or "OFF"))
		if row.key == "fullbright" then
			setFullbright(truthy(cfg.fullbright))
		end
	elseif row.kind == "stepper" then
		stepRow(row, 1)
	elseif row.kind == "action" then
		row.activate()
	elseif row.kind == "button" then
		row.activate()
	end
end

local function formatValue(row)
	if row.kind == "toggle" then
		return truthy(cfg[row.key])
	end
	if row.kind == "stepper" then
		local decimals = row.decimals or 0
		return string.format("%." .. decimals .. "f", tonumber(cfg[row.key]) or 0) .. (row.suffix or "")
	end
	if row.kind == "action" or row.kind == "info" then
		return row.text and row.text() or ""
	end
	return ""
end

local function refreshPill(row)
	if not row.pillTrack then
		return
	end
	local on = truthy(cfg[row.key])
	row.pillTrack.BackgroundColor3 = on and THEME.accent or THEME.pillOff
	row.pillThumb.BackgroundColor3 = on and THEME.thumbOn or THEME.thumbOff
	row.pillThumb.Position = on and UDim2.new(0, 20, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
end

local function refreshMenu()
	if not menu.built then
		return
	end
	for _, row in ipairs(menu.rows) do
		if row.kind == "toggle" then
			refreshPill(row)
		elseif row.valueChip then
			row.valueChip.Text = tostring(formatValue(row))
		end
		if row.kind == "info" and row.valueLabel then
			row.valueLabel.Text = row.text and row.text() or ""
		end
		if row.button then
			local selected = row == menu.selectedRow
			row.button.BackgroundColor3 = selected and THEME.rowSelected or THEME.row
			row.button.BackgroundTransparency = 0
			if row.accentBar then
				row.accentBar.Visible = selected
			end
		end
	end
	for key, tab in pairs(menu.tabs) do
		if key == menu.tab then
			tab.TextColor3 = THEME.text
			tab.BackgroundColor3 = THEME.rowSelected
		else
			tab.TextColor3 = THEME.muted
			tab.BackgroundColor3 = THEME.titleBar
		end
	end
	if menu.footer then
		if menu.tab == "logs" then
			menu.footer.Text = "green ready   orange blocked   blue redirect   RShift close"
		else
			menu.footer.Text = "RShift close     Up/Down select     Enter toggle     Left/Right adjust"
		end
	end
	if menu.logLabel then
		local parts = {}
		local first = math.max(1, #logLines - 22)
		for index = first, #logLines do
			local line = logLines[index]
			local color = LOG_COLORS[line.kind] or LOG_COLORS.info
			parts[#parts + 1] = string.format(
				'<font color="%s">%s  %s</font>',
				color,
				line.time,
				line.text
			)
		end
		menu.logLabel.Text = table.concat(parts, "\n")
	end
end

local function setMenuOpen(open)
	if not menu.built then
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

local function selectTab(key)
	menu.tab = key
	for name, content in pairs(menu.contents) do
		content.Visible = name == key
	end
	if menu.logFrame then
		menu.logFrame.Visible = key == "logs"
	end
	local first = nil
	for _, row in ipairs(menu.rows) do
		if rowVisible(row) then
			first = row
			break
		end
	end
	menu.selectedRow = first
	refreshMenu()
end

local function newLabel(parent, text, size, color, bold, align)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
	label.TextSize = size or 13
	label.TextColor3 = color or THEME.text
	label.TextXAlignment = align or Enum.TextXAlignment.Left
	label.Text = text or ""
	label.ZIndex = 5
	label.Parent = parent
	return label
end

local function chipify(label, width)
	label.BackgroundColor3 = THEME.chip
	label.BorderSizePixel = 0
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 5)
	c.Parent = label
	return label
end

local function addRow(tabKey, spec)
	local parent = menu.contents[tabKey]
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(1, 0, 0, 32)
	button.Text = ""
	button.BackgroundColor3 = THEME.row
	button.BorderSizePixel = 0
	button.AutoButtonColor = false
	button.LayoutOrder = #menu.rows + 1
	button.Parent = parent
	local rowCorner = Instance.new("UICorner")
	rowCorner.CornerRadius = UDim.new(0, 8)
	rowCorner.Parent = button

	local accentBar = Instance.new("Frame")
	accentBar.Size = UDim2.fromOffset(3, 16)
	accentBar.Position = UDim2.new(0, 6, 0.5, -8)
	accentBar.BackgroundColor3 = THEME.accent
	accentBar.BorderSizePixel = 0
	accentBar.Visible = false
	accentBar.ZIndex = 6
	accentBar.Parent = button
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(1, 0)
	barCorner.Parent = accentBar

	local label = newLabel(button, spec.label, 12.5, THEME.text)
	label.Position = UDim2.fromOffset(16, 0)
	label.Size = UDim2.new(1, -166, 1, 0)

	local row = {
		kind = spec.kind,
		tab = tabKey,
		key = spec.key,
		label = spec.label,
		min = spec.min,
		max = spec.max,
		step = spec.step,
		decimals = spec.decimals,
		suffix = spec.suffix,
		text = spec.text,
		activate = spec.activate,
		button = button,
		accentBar = accentBar,
	}

	if spec.kind == "toggle" then
		local track = Instance.new("Frame")
		track.Size = UDim2.fromOffset(38, 18)
		track.AnchorPoint = Vector2.new(0, 0.5)
		track.Position = UDim2.new(1, -50, 0.5, 0)
		track.BackgroundColor3 = THEME.pillOff
		track.BorderSizePixel = 0
		track.ZIndex = 6
		track.Parent = button
		local trackCorner = Instance.new("UICorner")
		trackCorner.CornerRadius = UDim.new(1, 0)
		trackCorner.Parent = track

		local thumb = Instance.new("Frame")
		thumb.Size = UDim2.fromOffset(14, 14)
		thumb.AnchorPoint = Vector2.new(0, 0.5)
		thumb.Position = UDim2.new(0, 2, 0.5, 0)
		thumb.BackgroundColor3 = THEME.thumbOff
		thumb.BorderSizePixel = 0
		thumb.ZIndex = 7
		thumb.Parent = track
		local thumbCorner = Instance.new("UICorner")
		thumbCorner.CornerRadius = UDim.new(1, 0)
		thumbCorner.Parent = thumb

		row.pillTrack = track
		row.pillThumb = thumb
	elseif spec.kind == "stepper" then
		label.Size = UDim2.new(1, -158, 1, 0)

		local minus = Instance.new("TextButton")
		minus.Size = UDim2.fromOffset(26, 24)
		minus.AnchorPoint = Vector2.new(1, 0.5)
		minus.Position = UDim2.new(1, -114, 0.5, 0)
		minus.Text = "-"
		minus.Font = Enum.Font.GothamBold
		minus.TextSize = 14
		minus.TextColor3 = THEME.text
		minus.BackgroundColor3 = THEME.chip
		minus.BorderSizePixel = 0
		minus.AutoButtonColor = false
		minus.ZIndex = 6
		minus.Parent = button
		local minusCorner = Instance.new("UICorner")
		minusCorner.CornerRadius = UDim.new(0, 5)
		minusCorner.Parent = minus

		local value = chipify(Instance.new("TextLabel"), 58)
		value.Size = UDim2.fromOffset(58, 24)
		value.AnchorPoint = Vector2.new(1, 0.5)
		value.Position = UDim2.new(1, -46, 0.5, 0)
		value.Font = Enum.Font.GothamBold
		value.TextSize = 11
		value.TextColor3 = THEME.accent
		value.ZIndex = 6
		value.Parent = button

		local plus = Instance.new("TextButton")
		plus.Size = UDim2.fromOffset(26, 24)
		plus.AnchorPoint = Vector2.new(1, 0.5)
		plus.Position = UDim2.new(1, -12, 0.5, 0)
		plus.Text = "+"
		plus.Font = Enum.Font.GothamBold
		plus.TextSize = 14
		plus.TextColor3 = THEME.text
		plus.BackgroundColor3 = THEME.chip
		plus.BorderSizePixel = 0
		plus.AutoButtonColor = false
		plus.ZIndex = 6
		plus.Parent = button
		local plusCorner = Instance.new("UICorner")
		plusCorner.CornerRadius = UDim.new(0, 5)
		plusCorner.Parent = plus

		minus.MouseButton1Click:Connect(function()
			stepRow(row, -1)
			refreshMenu()
		end)
		plus.MouseButton1Click:Connect(function()
			stepRow(row, 1)
			refreshMenu()
		end)

		row.valueChip = value
	elseif spec.kind == "action" then
		local chip = chipify(Instance.new("TextLabel"), 92)
		chip.Size = UDim2.fromOffset(92, 24)
		chip.AnchorPoint = Vector2.new(1, 0.5)
		chip.Position = UDim2.new(1, -12, 0.5, 0)
		chip.Font = Enum.Font.GothamBold
		chip.TextSize = 10.5
		chip.TextColor3 = THEME.accent
		chip.ZIndex = 6
		chip.Parent = button
		row.valueChip = chip
	elseif spec.kind == "info" then
		local info = newLabel(button, "", 11, THEME.muted, false, Enum.TextXAlignment.Right)
		info.Position = UDim2.new(0, 12, 0, 0)
		info.Size = UDim2.new(1, -24, 1, 0)
		row.valueLabel = info
	elseif spec.kind == "button" then
		label.Position = UDim2.fromOffset(0, 0)
		label.Size = UDim2.new(1, 0, 1, 0)
		label.TextXAlignment = Enum.TextXAlignment.Center
		label.Font = Enum.Font.GothamBold
		if spec.danger then
			button.BackgroundColor3 = Color3.fromRGB(52, 16, 22)
			label.TextColor3 = Color3.fromRGB(255, 168, 176)
		end
	end

	button.MouseButton1Click:Connect(function()
		menu.selectedRow = row
		activateRow(row)
		refreshMenu()
	end)
	button.MouseEnter:Connect(function()
		if row ~= menu.selectedRow then
			button.BackgroundColor3 = THEME.rowHover
		end
	end)
	button.MouseLeave:Connect(function()
		if row ~= menu.selectedRow then
			button.BackgroundColor3 = THEME.row
		end
	end)

	menu.rows[#menu.rows + 1] = row
	if not menu.selectedRow and rowVisible(row) then
		menu.selectedRow = row
	end
	return row
end

local function addHeader(tabKey, text)
	local parent = menu.contents[tabKey]
	local label = newLabel(parent, string.upper(text), 9.5, THEME.muted, true)
	label.Size = UDim2.new(1, 0, 0, 20)
	label.Position = UDim2.fromOffset(4, 4)
	label.LayoutOrder = #menu.rows + 1
	menu.rows[#menu.rows + 1] = { kind = "header", tab = tabKey, label = text }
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
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Global

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
	frame.Position = UDim2.fromOffset(26, 88)
	frame.BackgroundColor3 = THEME.panel
	frame.BorderSizePixel = 0
	frame.ClipsDescendants = true
	frame.ZIndex = 1
	frame.Parent = gui
	local frameCorner = Instance.new("UICorner")
	frameCorner.CornerRadius = UDim.new(0, 12)
	frameCorner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = THEME.border
	stroke.Thickness = 1
	stroke.Transparency = 0.1
	stroke.Parent = frame

	-- title bar
	local title = Instance.new("TextButton")
	title.Size = UDim2.new(1, 0, 0, 44)
	title.BackgroundColor3 = THEME.titleBar
	title.BorderSizePixel = 0
	title.Text = ""
	title.AutoButtonColor = false
	title.ZIndex = 4
	title.Parent = frame

	local close = Instance.new("TextButton")
	close.Size = UDim2.fromOffset(26, 26)
	close.AnchorPoint = Vector2.new(1, 0.5)
	close.Position = UDim2.new(1, -12, 0.5, 0)
	close.BackgroundColor3 = THEME.row
	close.Text = "X"
	close.Font = Enum.Font.GothamBold
	close.TextSize = 11
	close.TextColor3 = THEME.muted
	close.BorderSizePixel = 0
	close.AutoButtonColor = false
	close.ZIndex = 5
	close.Parent = title
	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 7)
	closeCorner.Parent = close
	close.MouseButton1Click:Connect(function()
		setMenuOpen(false)
	end)

	-- tabs
	local tabBar = Instance.new("Frame")
	tabBar.Position = UDim2.fromOffset(10, 52)
	tabBar.Size = UDim2.new(1, -20, 0, 30)
	tabBar.BackgroundTransparency = 1
	tabBar.ZIndex = 4
	tabBar.Parent = frame
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 6)
	tabLayout.Parent = tabBar

	local tabDefs = { { key = "visuals", label = "Visuals" }, { key = "aim", label = "Aim" }, { key = "more", label = "More" }, { key = "logs", label = "Log" } }
	for _, def in ipairs(tabDefs) do
		local tab = Instance.new("TextButton")
		tab.Size = UDim2.new(1 / 4, -5, 1, 0)
		tab.BackgroundColor3 = THEME.titleBar
		tab.BorderSizePixel = 0
		tab.Text = def.label
		tab.Font = Enum.Font.GothamBold
		tab.TextSize = 11.5
		tab.TextColor3 = THEME.muted
		tab.AutoButtonColor = false
		tab.ZIndex = 5
		tab.Parent = tabBar
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 7)
		c.Parent = tab
		tab.MouseButton1Click:Connect(function()
			selectTab(def.key)
		end)
		menu.tabs[def.key] = tab

		local content = Instance.new("ScrollingFrame")
		content.Position = UDim2.fromOffset(10, 90)
		content.Size = UDim2.new(1, -20, 1, -118)
		content.BackgroundTransparency = 1
		content.BorderSizePixel = 0
		content.ScrollBarThickness = 3
		content.ScrollBarImageColor3 = THEME.border
		content.ScrollBarImageTransparency = 0.25
		content.AutomaticCanvasSize = Enum.AutomaticSize.Y
		content.CanvasSize = UDim2.new(0, 0, 0, 0)
		content.ScrollingDirection = Enum.ScrollingDirection.Y
		content.Visible = def.key == "visuals"
		content.ZIndex = 3
		content.Parent = frame
		local list = Instance.new("UIListLayout")
		list.Padding = UDim.new(0, 5)
		list.Parent = content
		menu.contents[def.key] = content
	end

	local footer = newLabel(frame, "", 9.5, THEME.muted, false, Enum.TextXAlignment.Center)
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.new(0, 14, 1, -16)
	footer.Size = UDim2.new(1, -28, 0, 14)
	footer.ZIndex = 5
	menu.footer = footer

	menu.gui = gui
	menu.frame = frame

	---------------------------- terminal panel
	local logFrame = Instance.new("Frame")
	logFrame.Position = UDim2.fromOffset(10, 90)
	logFrame.Size = UDim2.new(1, -20, 1, -118)
	logFrame.BackgroundTransparency = 1
	logFrame.Visible = false
	logFrame.ZIndex = 3
	logFrame.Parent = frame
	menu.logFrame = logFrame

	local logLabel = Instance.new("TextLabel")
	logLabel.Size = UDim2.new(1, 0, 1, -34)
	logLabel.Position = UDim2.fromOffset(0, 0)
	logLabel.BackgroundTransparency = 1
	logLabel.Font = Enum.Font.Code
	logLabel.TextSize = 11
	logLabel.TextWrapped = true
	logLabel.TextXAlignment = Enum.TextXAlignment.Left
	logLabel.TextYAlignment = Enum.TextYAlignment.Bottom
	logLabel.RichText = true
	logLabel.TextColor3 = THEME.text
	logLabel.Text = ""
	logLabel.ZIndex = 4
	logLabel.Parent = logFrame
	menu.logLabel = logLabel

	local copyLog = Instance.new("TextButton")
	copyLog.AnchorPoint = Vector2.new(0, 1)
	copyLog.Position = UDim2.new(0, 0, 1, 0)
	copyLog.Size = UDim2.new(0.5, -4, 0, 26)
	copyLog.BackgroundColor3 = THEME.row
	copyLog.BorderSizePixel = 0
	copyLog.Font = Enum.Font.GothamBold
	copyLog.TextSize = 10.5
	copyLog.TextColor3 = THEME.text
	copyLog.Text = "COPY LOG"
	copyLog.AutoButtonColor = false
	copyLog.ZIndex = 5
	copyLog.Parent = logFrame
	pcall(function()
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = copyLog
	end)

	local clearLog = Instance.new("TextButton")
	clearLog.AnchorPoint = Vector2.new(1, 1)
	clearLog.Position = UDim2.new(1, 0, 1, 0)
	clearLog.Size = UDim2.new(0.5, -4, 0, 26)
	clearLog.BackgroundColor3 = THEME.row
	clearLog.BorderSizePixel = 0
	clearLog.Font = Enum.Font.GothamBold
	clearLog.TextSize = 10.5
	clearLog.TextColor3 = THEME.muted
	clearLog.Text = "CLEAR"
	clearLog.AutoButtonColor = false
	clearLog.ZIndex = 5
	clearLog.Parent = logFrame
	pcall(function()
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = clearLog
	end)

	copyLog.MouseButton1Click:Connect(function()
		local parts = {}
		for _, line in ipairs(logLines) do
			parts[#parts + 1] = line.time .. "  " .. line.text
		end
		local text = table.concat(parts, "\n")
		pcall(function()
			if type(setclipboard) == "function" then
				setclipboard(text)
				return
			end
			if type(toclipboard) == "function" then
				toclipboard(text)
			end
		end)
		log("ok", "log copied to clipboard")
	end)

	clearLog.MouseButton1Click:Connect(function()
		logLines = {}
		refreshMenu()
	end)

	---------------------------- rows

	addRow("visuals", { kind = "toggle", label = "ESP master", key = "esp" })
	addRow("visuals", { kind = "toggle", label = "Boxes", key = "boxes" })
	addRow("visuals", { kind = "toggle", label = "Names", key = "names" })
	addRow("visuals", { kind = "toggle", label = "Distance", key = "distance" })
	addRow("visuals", { kind = "toggle", label = "Health bars", key = "health" })
	addRow("visuals", { kind = "toggle", label = "Chams", key = "chams" })
	addRow("visuals", { kind = "toggle", label = "Fullbright", key = "fullbright" })
	addRow("visuals", { kind = "toggle", label = "Watermark", key = "watermark" })

	addRow("aim", { kind = "toggle", label = "Silent aim", key = "silent" })
	addRow("aim", { kind = "toggle", label = "Fire snap", key = "fire_snap" })
	addRow("aim", { kind = "toggle", label = "Lock aim", key = "lock_aim" })
	addRow("aim", { kind = "toggle", label = "Camera fallback", key = "auto_fallback" })
	addRow("aim", { kind = "toggle", label = "Target bots", key = "bots" })
	addRow("aim", { kind = "toggle", label = "Bullet catch", key = "bulletcatch" })
	addRow("aim", { kind = "toggle", label = "Bullet tracer", key = "tracer" })
	addRow("aim", { kind = "toggle", label = "Hitbox expand", key = "hitbox" })
	addRow("aim", { kind = "toggle", label = "Cursor aim (moves mouse)", key = "cursor_aim" })
	addRow("aim", { kind = "toggle", label = "Trigger bot", key = "triggerbot" })
	addRow("aim", { kind = "stepper", label = "Trigger radius", key = "trig_radius", min = 4, max = 60, step = 2, suffix = " px" })
	addRow("aim", {
		kind = "action",
		label = "Silent trigger",
		text = function()
			return cfg.silent_mode == "hold" and "HOLD KEY" or "AUTO"
		end,
		activate = function()
			cfg.silent_mode = cfg.silent_mode == "hold" and "auto" or "hold"
			localOverride.silent_mode = true
		end,
		step = function()
			cfg.silent_mode = cfg.silent_mode == "hold" and "auto" or "hold"
			localOverride.silent_mode = true
		end,
	})
	addRow("aim", { kind = "stepper", label = "Silent FOV", key = "silent_fov", min = 25, max = 500, step = 25, suffix = " px" })
	addRow("aim", { kind = "toggle", label = "Team check", key = "teamcheck" })
	addRow("aim", { kind = "toggle", label = "Wall check", key = "wallcheck" })
	addRow("aim", { kind = "toggle", label = "Silent wall check", key = "silent_wallcheck" })
	addRow("aim", { kind = "toggle", label = "FOV ring", key = "fovcircle" })
	addRow("aim", {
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

	addRow("aim", { kind = "stepper", label = "Velocity lead", key = "aim_prediction", min = 0, max = 0.25, step = 0.01, decimals = 2, suffix = " s" })

	addRow("more", { kind = "stepper", label = "ESP range", key = "max_dist", min = 50, max = 1000, step = 25, suffix = " m" })
	addRow("more", { kind = "toggle", label = "Stats panel", key = "stats" })

	addRow("more", {
		kind = "info",
		label = "Silent hooks",
		text = function()
			return silentState.ready and "ready" or "blocked"
		end,
	})
	addRow("more", {
		kind = "info",
		label = "Remote hooks",
		text = function()
			return silentState.namecallOk and "ready" or "blocked"
		end,
	})
	addRow("more", {
		kind = "info",
		label = "Target lock",
		text = function()
			return silentState.active and "on target" or "no target"
		end,
	})
	addRow("more", {
		kind = "info",
		label = "Redirects",
		text = function()
			return tostring(silentState.hits)
		end,
	})
	addRow("more", {
		kind = "info",
		label = "Last redirect",
		text = function()
			if silentState.lastEvent == "" then
				return "none yet"
			end
			return silentState.lastEvent
		end,
	})
	addRow("more", {
		kind = "info",
		label = "Bridge",
		text = function()
			return bridgeOnline and "linked" or "local menu"
		end,
	})
	addRow("more", {
		kind = "info",
		label = "Executor",
		text = function()
			local name = "unknown"
			pcall(function()
				if type(identifyexecutor) == "function" then
					name = identifyexecutor()
				end
			end)
			return name
		end,
	})

	addRow("more", {
		kind = "info",
		label = "Bots found",
		text = function()
			return tostring(#npcCache)
		end,
	})

	addRow("more", {
		kind = "button",
		danger = true,
		label = "TERMINATE SCRIPT",
		activate = function()
			if terminate then
				terminate()
			end
		end,
	})

	addRow("more", {
		kind = "button",
		label = "Reset all settings",
		activate = function()
			for key, value in pairs(DEFAULTS) do
				cfg[key] = value
				localOverride[key] = true
			end
			setFullbright(false)
			refreshMenu()
		end,
	})

	menu.built = true
	gui.Parent = playerGui

	selectTab("visuals")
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
	local list = visibleRows()
	if #list == 0 then
		return
	end
	local index = 0
	for i, row in ipairs(list) do
		if row == menu.selectedRow then
			index = i
			break
		end
	end
	menu.selectedRow = list[((index - 1 + dir) % #list) + 1]
	refreshMenu()
end

local function keybindRow(dir)
	local row = menu.selectedRow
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

inputConn = UserInputService.InputBegan:Connect(function(input, processed)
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
		if input.KeyCode == Enum.KeyCode.Escape then
			setMenuOpen(false)
		elseif input.KeyCode == Enum.KeyCode.Up then
			cycleSelection(-1)
		elseif input.KeyCode == Enum.KeyCode.Down then
			cycleSelection(1)
		elseif input.KeyCode == Enum.KeyCode.Left then
			keybindRow(-1)
		elseif input.KeyCode == Enum.KeyCode.Right then
			keybindRow(1)
		elseif input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.Space then
			local row = menu.selectedRow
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
-- Terminate
----------------------------------------------------------------------
terminate = function()
	if terminated then
		return
	end
	terminated = true

	silentState.active = false
	silentState.targetPos = nil
	silentState.targetPart = nil
	aimLock.part = nil

	pcall(function()
		RunService:UnbindFromRenderStep("FrostbyteCamera")
	end)
	if renderConn then
		pcall(function() renderConn:Disconnect() end)
	end
	if inputConn then
		pcall(function() inputConn:Disconnect() end)
	end

	pcall(function() setFullbright(false) end)

	for _, objects in pairs(visuals) do
		for _, object in pairs(objects) do
			removeObject(object)
		end
	end
	visuals = {}

	for model in pairs(hitboxes) do
		clearHitbox(model)
	end
	hitboxes = {}

	for player in pairs(guiEsp.entries) do
		guiEspClear(player)
	end
	guiEsp.entries = {}

	for _, highlight in pairs(chams) do
		pcall(function() highlight:Destroy() end)
	end
	chams = {}
	pcall(function() chamFolder:Destroy() end)

	for _, object in ipairs({ fovCircle, tracerLine, targetDot, watermarkLine, bridgeLine, statusLine }) do
		removeObject(object)
	end
	fovCircle = nil
	tracerLine = nil
	targetDot = nil
	watermarkLine = nil
	bridgeLine = nil
	statusLine = nil

	if menu.gui then
		pcall(function() menu.gui:Destroy() end)
		menu.gui = nil
		menu.built = false
	end
	menu.rows = {}

	pcall(function()
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end)

	log("danger", "terminated - menu, ESP and hooks are off")
end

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
-- Frame loops
-- camera work runs after the game's camera update so it is not overwritten
----------------------------------------------------------------------
local caughtParts = setmetatable({}, { __mode = "k" })

-- redirect live projectiles toward the target on the fire frame
local function catchProjectiles(camera)
	if not truthy(cfg.bulletcatch) or not truthy(cfg.silent) then
		return
	end
	if silentState.targetPos == nil then
		return
	end
	if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
		return
	end

	local origin = camera.CFrame.Position
	local delta = silentState.targetPos - origin
	if delta.Magnitude < 0.05 then
		return
	end
	local unit = delta.Unit

	local localCharacter = LocalPlayer.Character
	local scanned = 0
	local function consider(part)
		scanned = scanned + 1
		if scanned > 260 then
			return
		end
		if caughtParts[part] or not part:IsA("BasePart") or part.Anchored then
			return
		end
		local velocity = part.AssemblyLinearVelocity
		local speed = velocity.Magnitude
		if speed <= 15 then
			return
		end
		if part.Parent == localCharacter then
			return
		end
		if part.Parent ~= nil and Players:GetPlayerFromCharacter(part.Parent) == LocalPlayer then
			return
		end
		if (part.Position - origin).Magnitude > 140 then
			return
		end
		caughtParts[part] = true
		part.AssemblyLinearVelocity = unit * speed
		part.AssemblyAngularVelocity = Vector3.new()
		noteRedirect("projectile")
	end

	for _, child in ipairs(Workspace:GetChildren()) do
		if child:IsA("BasePart") then
			consider(child)
		elseif child:IsA("Model") or child:IsA("Folder") then
			for _, inner in ipairs(child:GetChildren()) do
				if scanned > 260 then
					break
				end
				if inner:IsA("BasePart") then
					consider(inner)
				end
			end
		end
	end
end

RunService:BindToRenderStep("FrostbyteCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local viewport = camera.ViewportSize
	local center = Vector2.new(viewport.X / 2, viewport.Y / 2)
	updateSilent(camera, center)
	updateAim(camera, center, dt)
	pcall(runInputAssist, camera, center)
	pcall(catchProjectiles, camera)
end)

local frameAccumulator = 0
local espFrame = false

renderConn = RunService.RenderStepped:Connect(function(dt)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end

	espFrame = not espFrame
	if espFrame then
		if hasDrawing then
			for _, player in ipairs(Players:GetPlayers()) do
				updatePlayerVisuals(player, camera)
			end
		else
			pcall(updateGuiEsp, camera)
		end
	end

	if tracerLine then
		local show = truthy(cfg.tracer) and os.clock() < tracerUntil and silentState.targetPos ~= nil
		if show then
			local point, on = camera:WorldToViewportPoint(silentState.targetPos)
			if point.Z > 0 and on then
				local viewport = camera.ViewportSize
				tracerLine.From = Vector2.new(viewport.X * 0.7, viewport.Y * 0.9)
				tracerLine.To = Vector2.new(point.X, point.Y)
				tracerLine.Visible = true
			else
				tracerLine.Visible = false
			end
		else
			tracerLine.Visible = false
		end
	end

	if menu.open then
		pcall(function()
			if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
			if not UserInputService.MouseIconEnabled then
				UserInputService.MouseIconEnabled = true
			end
		end)

		menu.refreshClock = menu.refreshClock + dt
		if menu.refreshClock >= 0.2 then
			menu.refreshClock = 0
			refreshMenu()
		end
	end

	if watermarkLine then
		watermarkLine.Visible = false
	end
	if bridgeLine then
		bridgeLine.Text = bridgeOnline and "bridge: linked" or "bridge: local menu (RShift)"
		bridgeLine.Position = Vector2.new(16, 30)
		bridgeLine.Color = bridgeOnline and Color3.fromRGB(140, 220, 190) or Color3.fromRGB(150, 175, 200)
		bridgeLine.Visible = truthy(cfg.watermark)
	end
	if statusLine then
		local hookText = (silentState.ready and "index:READY" or "index:BLOCKED")
			.. "  " .. (silentState.namecallOk and "namecall:READY" or "namecall:BLOCKED")
		local targetText = silentState.active and "LOCKED" or "none"
		statusLine.Text = string.format(
			"hooks  %s\nsilent %s   target %s   redirects %d\nlast %s   rigs %d",
			hookText,
			truthy(cfg.silent) and "on" or "off",
			targetText,
			silentState.hits,
			silentState.lastEvent ~= "" and silentState.lastEvent or "-",
			#npcCache
		)
		statusLine.Position = Vector2.new(16, 44)
		statusLine.Color = silentState.ready and Color3.fromRGB(150, 200, 175) or Color3.fromRGB(255, 140, 120)
		statusLine.Visible = truthy(cfg.stats)
	end

	if targetDot then
		local showDot = truthy(cfg.silent) and silentState.targetPos ~= nil
		if showDot then
			local point, on = camera:WorldToViewportPoint(silentState.targetPos)
			if point.Z > 0 and on then
				targetDot.Position = Vector2.new(point.X, point.Y)
				targetDot.Visible = true
			else
				targetDot.Visible = false
			end
		else
			targetDot.Visible = false
		end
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
	task.wait(2)
	local failures = 0
	while not terminated do
		local interval = CONFIG_TICK
		if failures < 3 then
			local body = httpGet(BRIDGE_URL .. "/config")
			if body then
				if not bridgeOnline then
					log("ok", "desktop bridge linked")
				end
				parseConfig(body)
				bridgeOnline = true
				failures = 0
				setFullbright(truthy(cfg.fullbright))
			else
				if bridgeOnline then
					log("warn", "desktop bridge lost - local menu only")
				end
				bridgeOnline = false
				failures = failures + 1
			end
			if menu.open then
				refreshMenu()
			end
		else
			-- desktop bridge is not running: stop hammering the socket
			interval = 30
		end
		task.wait(interval)
	end
end)
