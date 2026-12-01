--[[
	LieoV BDV2 v2.7 (FULL UPDATED)
	- Gom UI/state vào bảng (UI, S, V) để không vượt giới hạn 200 local.
	- Đổi GUI_MODE nếu cần: "auto" | "gethui" | "playergui" | "coregui"
	- Tìm đường nhanh nhất: cân bằng ít điểm trung gian + khoảng cách gần các điểm.
	- Khóa chọn địa điểm khác trong lúc đang xem đường.
	- Chống spam notify (tối đa 5 notify hiển thị cùng lúc, vượt quá sẽ ẩn cái sau/cũ nhất).
	- Thêm nút Bật/Tắt Auto đặt điểm: di chuyển qua >= 20m sẽ tự động thêm 1 điểm.
]]

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local GUI_MODE = "auto"

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

local genv = (typeof(getgenv) == "function" and getgenv()) or _G
if genv.LieoV_BDV2_Destroy then
	pcall(genv.LieoV_BDV2_Destroy)
	genv.LieoV_BDV2_Destroy = nil
end

local player = Players.LocalPlayer
while not player do
	task.wait(0.05)
	player = Players.LocalPlayer
end

-- ==================== CONFIG ====================
local PROJECT_ID = "dataan-d19b7"
local FIRESTORE_BASE = "https://firestore.googleapis.com/v1/projects/" .. PROJECT_ID .. "/databases/(default)/documents"
local POLL_INTERVAL_SEC = 2.0
local STUDS_TO_METERS = 0.28

local LANE_MIN_STEP_METERS = 20.0
local LANE_MAX_GAP_METERS = 50.0
local LANE_FAR_NEW_ZONE_METERS = 250.0
local LANE_MAX_GAP_STUDS = LANE_MAX_GAP_METERS / STUDS_TO_METERS
local MIN_POINT_SPACING_STUDS = 10.0 / STUDS_TO_METERS
local POINT_REACH_RADIUS_METERS = 10.0
local POINT_REACH_RADIUS_STUDS = POINT_REACH_RADIUS_METERS / STUDS_TO_METERS
local POINT_UNLOCK_HYSTERESIS_STUDS = 4.0
local ARRIVAL_RADIUS_STUDS = 14.0
local OFF_ROUTE_RECOMPUTE_STUDS = 55.0
local PATH_RECOMPUTE_COOLDOWN_SEC = 1.2
local DEFAULT_TPWALK_SPEED = 45.0
local MIN_TPWALK_SPEED = 16.0
local MAX_TPWALK_SPEED = 300.0
local STEP_TPWALK_SPEED = 5.0

local MAX_ACTIVE_NOTIFIES = 5
local AUTO_POINT_COOLDOWN_SEC = 0.35

-- Trọng số tối ưu đường đi nhanh nhất (ít điểm + khoảng cách gần các điểm)
local POINT_HOP_PENALTY_STUDS = 18.0
local PROXIMITY_WEIGHT = 0.35

local MIN_PREVIEW_HEIGHT = 12
local MAX_PREVIEW_HEIGHT = 480

local VEC2_ZERO = Vector2.new(0, 0)
local VEC3_ZERO = Vector3.new(0, 0, 0)
local HIDE_CF = CFrame.new(0, -600, 0)
local rgb = Color3.fromRGB
local U2 = UDim2.new

local MARKER_SIZE_CONFIG = {
	tiny = { label = "Tiny", scale = 0.65, ballStuds = 4.5 },
	small = { label = "Small", scale = 1.0, ballStuds = 7.0 },
	large = { label = "Large", scale = 1.55, ballStuds = 11.0 },
	xlarge = { label = "X-Large", scale = 2.25, ballStuds = 16.0 },
}

local S = {
	destroyed = false,
	admin = false,
	conns = {},
	lanes = {},
	regions = {},
	tabs = {},
	locs = {},
	sigs = {},
	selectedLocation = nil,
	tabStack = {},
	lastViewSig = "",
	frosted = false,
	laneUiOpen = false,
	autoPlacePoint = false,
	lastAutoPointClock = 0,
	tpwalkActive = false,
	tpwalkSpeed = DEFAULT_TPWALK_SPEED,
	editingLaneDocId = nil,
	expandedLaneIdx = nil,
	draftPoints = {},
	laneAnchor = nil,
	regionCreatorOpen = false,
	regionPt1 = nil,
	regionPt2 = nil,
	currentRegionKey = nil,
	regionAnimSeq = 0,
	activeRegionTweens = {},
	editingTabDocId = nil,
	editingLocDocId = nil,
	notifySeq = 0,
	activeNotifies = {},
	viewConns = {},
	laneConns = {},
	regionConns = {},
	chipConns = {},
	mapPopupConns = {},
	selectedMarkerSize = "small",
}
local UI = {}
local V = {}

local function normalizeMarkerSizeKey(raw)
	local s = string.lower(tostring(raw or "small"))
	if MARKER_SIZE_CONFIG[s] then
		return s
	end
	if string.find(s, "tiny", 1, true) or string.find(s, "sieu", 1, true) then
		return "tiny"
	elseif string.find(s, "xlarge", 1, true) or string.find(s, "x-large", 1, true) or string.find(s, "max", 1, true) then
		return "xlarge"
	elseif string.find(s, "large", 1, true) or string.find(s, "big", 1, true) or string.find(s, "lon", 1, true) then
		return "large"
	end
	return "small"
end

-- ==================== VIETNAMESE TO ASCII ====================
local VIET_CHAR_MAP = {
	["à"]="a", ["á"]="a", ["ạ"]="a", ["ả"]="a", ["ã"]="a",
	["â"]="a", ["ầ"]="a", ["ấ"]="a", ["ậ"]="a", ["ẩ"]="a", ["ẫ"]="a",
	["ă"]="a", ["ằ"]="a", ["ắ"]="a", ["ặ"]="a", ["ẳ"]="a", ["ẵ"]="a",
	["è"]="e", ["é"]="e", ["ẹ"]="e", ["ẻ"]="e", ["ẽ"]="e",
	["ê"]="e", ["ề"]="e", ["ế"]="e", ["ệ"]="e", ["ể"]="e", ["ễ"]="e",
	["ì"]="i", ["í"]="i", ["ị"]="i", ["ỉ"]="i", ["ĩ"]="i",
	["ò"]="o", ["ó"]="o", ["ọ"]="o", ["ỏ"]="o", ["õ"]="o",
	["ô"]="o", ["ồ"]="o", ["ố"]="o", ["ộ"]="o", ["ổ"]="o", ["ỗ"]="o",
	["ơ"]="o", ["ờ"]="o", ["ớ"]="o", ["ợ"]="o", ["ở"]="o", ["ỡ"]="o",
	["ù"]="u", ["ú"]="u", ["ụ"]="u", ["ủ"]="u", ["ũ"]="u",
	["ư"]="u", ["ừ"]="u", ["ứ"]="u", ["ự"]="u", ["ử"]="u", ["ữ"]="u",
	["ỳ"]="y", ["ý"]="y", ["ỵ"]="y", ["ỷ"]="y", ["ỹ"]="y",
	["đ"]="d",
	["À"]="A", ["Á"]="A", ["Ạ"]="A", ["Ả"]="A", ["Ã"]="A",
	["Â"]="A", ["Ầ"]="A", ["Ấ"]="A", ["Ậ"]="A", ["Ẩ"]="A", ["Ẫ"]="A",
	["Ă"]="A", ["Ằ"]="A", ["Ắ"]="A", ["Ặ"]="A", ["Ẳ"]="A", ["Ẵ"]="A",
	["È"]="E", ["É"]="E", ["Ẹ"]="E", ["Ẻ"]="E", ["Ẽ"]="E",
	["Ê"]="E", ["Ề"]="E", ["Ế"]="E", ["Ệ"]="E", ["Ể"]="E", ["Ễ"]="E",
	["Ì"]="I", ["Í"]="I", ["Ị"]="I", ["Ỉ"]="I", ["Ĩ"]="I",
	["Ò"]="O", ["Ó"]="O", ["Ọ"]="O", ["Ỏ"]="O", ["Õ"]="O",
	["Ô"]="O", ["Ồ"]="O", ["Ố"]="O", ["Ộ"]="O", ["Ổ"]="O", ["Ỗ"]="O",
	["Ơ"]="O", ["Ờ"]="O", ["Ớ"]="O", ["Ợ"]="O", ["Ở"]="O", ["Ỡ"]="O",
	["Ù"]="U", ["Ú"]="U", ["Ụ"]="U", ["Ủ"]="U", ["Ũ"]="U",
	["Ư"]="U", ["Ừ"]="U", ["Ứ"]="U", ["Ự"]="U", ["Ử"]="U", ["Ữ"]="U",
	["Ỳ"]="Y", ["Ý"]="Y", ["Ỵ"]="Y", ["Ỷ"]="Y", ["Ỹ"]="Y",
	["Đ"]="D",
}

local function stripVietnameseAccents(str)
	local s = tostring(str or "")
	local out = {}
	for _, code in utf8.codes(s) do
		local ch = utf8.char(code)
		table.insert(out, VIET_CHAR_MAP[ch] or ch)
	end
	return table.concat(out)
end

local function normalizeLocationName(raw)
	local ascii = stripVietnameseAccents(raw or "")
	local trimmed = string.match(ascii, "^%s*(.-)%s*$") or ""
	if trimmed == "" then
		return ""
	end
	local words = {}
	for w in string.gmatch(trimmed, "%S+") do
		table.insert(words, string.upper(string.sub(w, 1, 1)) .. string.lower(string.sub(w, 2)))
	end
	return table.concat(words, " ")
end

-- ==================== INSTANCE HELPERS ====================
local function new(class, props, parent)
	local o = Instance.new(class)
	if props then
		for k, v in pairs(props) do
			o[k] = v
		end
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function round(obj, r)
	return new("UICorner", { CornerRadius = UDim.new(0, r) }, obj)
end

local function mkLabel(parent, text, size, pos, color, font, ts, extra)
	local l = new("TextLabel", {
		Text = text,
		Size = size,
		Position = pos or U2(),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		TextColor3 = color or rgb(255, 255, 255),
		Font = font or Enum.Font.GothamBold,
		TextSize = ts or 12,
	}, parent)
	if extra then
		for k, v in pairs(extra) do
			l[k] = v
		end
	end
	return l
end

local function mkButton(parent, text, bg, fg, size, pos, ts, r)
	local b = new("TextButton", {
		Text = text,
		Size = size,
		Position = pos or U2(),
		BackgroundColor3 = bg,
		TextColor3 = fg,
		Font = Enum.Font.GothamBold,
		TextSize = ts or 12,
		BorderSizePixel = 0,
		AutoButtonColor = true,
	}, parent)
	round(b, r or 7)
	return b
end

local function mkBox(parent, placeholder, size, pos, color, font, r)
	local b = new("TextBox", {
		Text = "",
		PlaceholderText = placeholder,
		Size = size,
		Position = pos or U2(),
		BackgroundColor3 = rgb(15, 18, 25),
		TextColor3 = color or rgb(255, 255, 255),
		PlaceholderColor3 = rgb(110, 120, 140),
		Font = font or Enum.Font.Gotham,
		TextSize = 12,
		ClearTextOnFocus = false,
		BorderSizePixel = 0,
	}, parent)
	round(b, r or 6)
	return b
end

local function trackConn(conn)
	if conn then
		table.insert(S.conns, conn)
	end
	return conn
end

local function clearConns(list)
	for i = #list, 1, -1 do
		pcall(function()
			list[i]:Disconnect()
		end)
		list[i] = nil
	end
end

local function totalScale(obj)
	local s = 1
	local cur = obj
	while cur and cur:IsA("GuiObject") do
		local us = cur:FindFirstChildOfClass("UIScale")
		if us then
			s = s * us.Scale
		end
		cur = cur.Parent
	end
	return s
end

-- ==================== GUI PARENTING ====================
local function getGuiParents()
	local list = {}
	local function add(c)
		if c and not table.find(list, c) then
			table.insert(list, c)
		end
	end
	local function addHui()
		if typeof(gethui) == "function" then
			pcall(function()
				add(gethui())
			end)
		end
	end
	local pg = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 10)

	if GUI_MODE == "gethui" then
		addHui()
	elseif GUI_MODE == "playergui" then
		add(pg)
	elseif GUI_MODE == "coregui" then
		add(CoreGui)
	end
	addHui()
	add(pg)
	add(CoreGui)
	return list
end

local function cleanupOldInstances()
	for _, container in ipairs(getGuiParents()) do
		pcall(function()
			for _, gui in ipairs(container:GetChildren()) do
				if gui:IsA("ScreenGui") and string.find(gui.Name, "LieoV_BDV2", 1, true) then
					gui:Destroy()
				end
			end
		end)
	end
	pcall(function()
		local old = workspace:FindFirstChild("LieoV_BDV2_NavVisuals")
		if old then
			old:Destroy()
		end
	end)
end

cleanupOldInstances()

local function createScreenGuiSafe(name, displayOrder)
	local sg = new("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		Enabled = true,
		DisplayOrder = displayOrder or 100,
	})
	pcall(function()
		sg.IgnoreGuiInset = true
	end)
	pcall(function()
		sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	end)
	pcall(function()
		if type(syn) == "table" and syn.protect_gui then
			syn.protect_gui(sg)
		end
	end)
	for _, container in ipairs(getGuiParents()) do
		local ok = pcall(function()
			sg.Parent = container
		end)
		if ok and sg.Parent == container then
			return sg
		end
	end
	return sg
end

-- ==================== STRING / PARSE HELPERS ====================
local function sanitizeTabId(raw)
	local s = string.gsub(stripVietnameseAccents(raw or ""), "%s+", "")
	s = string.gsub(s, "[^%w_%-]", "")
	return s
end

local function parseCoordString(raw)
	local cleaned = string.gsub(raw or "", "[(),]", " ")
	local tokens = {}
	for tok in string.gmatch(cleaned, "[^%s;]+") do
		table.insert(tokens, tok)
	end
	if #tokens ~= 3 then
		return nil
	end
	local x, y, z = tonumber(tokens[1]), tonumber(tokens[2]), tonumber(tokens[3])
	if not x or not y or not z then
		return nil
	end
	return Vector3.new(x, y, z)
end

-- ==================== HTTP / FIRESTORE ====================
local function getExecutorHttpFunc()
	if typeof(request) == "function" then return request end
	if typeof(http_request) == "function" then return http_request end
	if type(http) == "table" and type(http.request) == "function" then return http.request end
	if type(syn) == "table" and type(syn.request) == "function" then return syn.request end
	if type(fluxus) == "table" and type(fluxus.request) == "function" then return fluxus.request end
	return nil
end

local function httpRequestJson(method, url, bodyTable)
	local raw = nil
	local statusOk = false
	local httpFunc = getExecutorHttpFunc()
	local encodedBody = nil

	if bodyTable then
		local okEnc, enc = pcall(function()
			return HttpService:JSONEncode(bodyTable)
		end)
		if okEnc then
			encodedBody = enc
		end
	end

	if httpFunc then
		local opts = {
			Url = url,
			Method = method,
			Headers = { ["Accept"] = "application/json", ["Content-Type"] = "application/json" },
		}
		if encodedBody then
			opts.Body = encodedBody
		end
		local ok, res = pcall(httpFunc, opts)
		if ok and type(res) == "table" then
			local code = tonumber(res.StatusCode or res.status_code or 200) or 200
			raw = res.Body or res.body
			if code >= 200 and code < 300 then
				statusOk = true
			end
		end
	end

	if not statusOk and method == "GET" then
		local ok, res = pcall(function()
			return game:HttpGet(url, true)
		end)
		if ok and type(res) == "string" and res ~= "" then
			raw = res
			statusOk = true
		end
	end

	if not statusOk then
		return nil, false
	end
	if type(raw) ~= "string" or raw == "" then
		return {}, true
	end

	local decodedOk, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	return (decodedOk and type(decoded) == "table") and decoded or {}, true
end

local function toFirestoreField(v)
	local t = typeof(v)
	if t == "string" then
		return { stringValue = v }
	elseif t == "number" then
		if math.floor(v) == v and math.abs(v) < 1e15 then
			return { integerValue = string.format("%d", v) }
		end
		return { doubleValue = v }
	elseif t == "boolean" then
		return { booleanValue = v }
	elseif t == "table" then
		local vals = {}
		for _, item in ipairs(v) do
			table.insert(vals, toFirestoreField(item))
		end
		return { arrayValue = { values = vals } }
	end
	return { stringValue = "" }
end

local function toFirestoreDocument(fieldsMap)
	local fields = {}
	for k, v in pairs(fieldsMap) do
		fields[k] = toFirestoreField(v)
	end
	return { fields = fields }
end

local function parseFirestoreValue(val)
	if type(val) ~= "table" then return nil end
	if val.stringValue ~= nil then return tostring(val.stringValue) end
	if val.integerValue ~= nil then return tonumber(val.integerValue) end
	if val.doubleValue ~= nil then return tonumber(val.doubleValue) end
	if val.booleanValue ~= nil then return not not val.booleanValue end
	if val.arrayValue ~= nil then
		local arr = {}
		if type(val.arrayValue.values) == "table" then
			for _, v in ipairs(val.arrayValue.values) do
				table.insert(arr, parseFirestoreValue(v))
			end
		end
		return arr
	end
	if val.mapValue ~= nil and type(val.mapValue.fields) == "table" then
		local tbl = {}
		for k, v in pairs(val.mapValue.fields) do
			tbl[k] = parseFirestoreValue(v)
		end
		return tbl
	end
	return nil
end

local function parseFirestoreDocFields(docObj)
	if type(docObj) ~= "table" or type(docObj.fields) ~= "table" then
		return {}
	end
	local out = {}
	for k, v in pairs(docObj.fields) do
		out[k] = parseFirestoreValue(v)
	end
	return out
end

local function extractDocId(fullName)
	if type(fullName) ~= "string" then return "" end
	local parts = string.split(fullName, "/")
	return parts[#parts] or ""
end

local function fetchCollection(name)
	local docs = {}
	local token = nil
	for _ = 1, 20 do
		local url = FIRESTORE_BASE .. "/" .. name .. "?pageSize=300"
		if token then
			url = url .. "&pageToken=" .. HttpService:UrlEncode(token)
		end
		local json, ok = httpRequestJson("GET", url)
		if not ok then
			return nil, false
		end
		if type(json) == "table" and type(json.documents) == "table" then
			for _, d in ipairs(json.documents) do
				table.insert(docs, d)
			end
		end
		token = (type(json) == "table") and json.nextPageToken or nil
		if not token then
			break
		end
	end
	return docs, true
end

-- ==================== CHARACTER & TPWALK HELPERS ====================
local function getRootPart()
	local char = player.Character
	if not char then return nil end
	return char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
end

local function teleportToPosition(pos)
	local char = player.Character
	local root = getRootPart()
	if not char or not root then return end

	local humanoid = char:FindFirstChildOfClass("Humanoid")
	local seatPart = humanoid and humanoid.SeatPart
	if seatPart and seatPart:IsA("BasePart") then
		local model = seatPart:FindFirstAncestorOfClass("Model")
		if model and model.PrimaryPart then
			model:PivotTo(CFrame.new(pos + Vector3.new(0, 4, 0)))
			return
		end
		seatPart.CFrame = CFrame.new(pos + Vector3.new(0, 4, 0))
		return
	end
	char:PivotTo(CFrame.new(pos + Vector3.new(0, 3.5, 0)))
end

local function flatDist(a, b)
	return Vector3.new(b.X - a.X, 0, b.Z - a.Z).Magnitude
end

local function setTpwalkEnabled(enabled)
	S.tpwalkActive = not not enabled
end

local refreshTpwalkSpeedLabels
local function adjustTpwalkSpeed(delta)
	S.tpwalkSpeed = math.clamp(S.tpwalkSpeed + delta, MIN_TPWALK_SPEED, MAX_TPWALK_SPEED)
	if refreshTpwalkSpeedLabels then
		refreshTpwalkSpeedLabels()
	end
end

-- ==================== DRAG / SCALE ====================
local function makeDraggable(frame, handle)
	local dragTarget = handle or frame
	local dragging = false
	local dragInput = nil
	local dragStart = VEC2_ZERO
	local startPos = U2()
	local scale = 1

	trackConn(dragTarget.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragInput = input
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = frame.Position
			scale = math.max(0.05, totalScale(frame))
		end
	end))

	trackConn(UserInputService.InputChanged:Connect(function(input)
		if not dragging then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input == dragInput then
			local delta = (Vector2.new(input.Position.X, input.Position.Y) - dragStart) / scale
			frame.Position = U2(
				startPos.X.Scale, startPos.X.Offset + delta.X,
				startPos.Y.Scale, startPos.Y.Offset + delta.Y
			)
		end
	end))

	trackConn(UserInputService.InputEnded:Connect(function(input)
		if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
			dragInput = nil
		end
	end))
end

local function applyResponsiveScale(guiObject, baseW, baseH)
	local uiScale = new("UIScale", nil, guiObject)
	local function refreshScale()
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		if vp.X <= 10 or vp.Y <= 10 then
			uiScale.Scale = 1
			return
		end
		local sx = (vp.X * 0.92) / math.max(1, baseW)
		local sy = (vp.Y * 0.88) / math.max(1, baseH)
		uiScale.Scale = math.clamp(math.min(sx, sy, 1), 0.5, 1)
	end
	refreshScale()
	local cam = workspace.CurrentCamera
	if cam then
		trackConn(cam:GetPropertyChangedSignal("ViewportSize"):Connect(refreshScale))
	end
	return uiScale
end

-- ==================== NOTIFY (MAX 5, CHỐNG SPAM) ====================
UI.notifyGui = createScreenGuiSafe("LieoV_BDV2_NotifyGui", 150)
UI.notifyContainer = new("Frame", {
	Size = U2(0, 260, 1, -30),
	Position = U2(1, -272, 0, 15),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
}, UI.notifyGui)
new("UIListLayout", {
	VerticalAlignment = Enum.VerticalAlignment.Bottom,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 8),
}, UI.notifyContainer)

local function removeNotifyEntry(banner)
	for i = #S.activeNotifies, 1, -1 do
		if S.activeNotifies[i] == banner then
			table.remove(S.activeNotifies, i)
			break
		end
	end
	if banner and banner.Parent then
		pcall(function()
			banner:Destroy()
		end)
	end
end

local function trimExcessNotifies()
	for i = #S.activeNotifies, 1, -1 do
		local b = S.activeNotifies[i]
		if not b or not b.Parent then
			table.remove(S.activeNotifies, i)
		end
	end
	while #S.activeNotifies >= MAX_ACTIVE_NOTIFIES do
		local oldest = table.remove(S.activeNotifies, 1)
		if oldest and oldest.Parent then
			pcall(function()
				oldest:Destroy()
			end)
		end
	end
end

local function notify(title, msg, kind)
	if S.destroyed or not UI.notifyContainer or not UI.notifyContainer.Parent then return end

	-- Chống spam trùng hệt thông báo mới nhất trong 0.6s
	local lastEntry = S.activeNotifies[#S.activeNotifies]
	if lastEntry and lastEntry.Parent then
		local lastSig = lastEntry:GetAttribute("NotifySig")
		local lastClock = tonumber(lastEntry:GetAttribute("NotifyClock")) or 0
		local curSig = tostring(title) .. "|" .. tostring(msg) .. "|" .. tostring(kind or "info")
		if lastSig == curSig and (os.clock() - lastClock) < 0.6 then
			return
		end
	end

	-- Quá 5 notify sẽ ẩn/xóa cái sau/cũ nhất để giữ tối đa 5 thông báo
	trimExcessNotifies()

	local accent = rgb(59, 130, 246)
	if kind == "success" then
		accent = rgb(34, 197, 94)
	elseif kind == "warn" then
		accent = rgb(234, 179, 8)
	elseif kind == "error" then
		accent = rgb(239, 68, 68)
	end

	S.notifySeq = S.notifySeq + 1
	local banner = new("Frame", {
		Size = U2(1, 0, 0, 52),
		BackgroundColor3 = rgb(20, 25, 35),
		BorderSizePixel = 0,
		LayoutOrder = S.notifySeq,
	}, UI.notifyContainer)
	banner:SetAttribute("NotifySig", tostring(title) .. "|" .. tostring(msg) .. "|" .. tostring(kind or "info"))
	banner:SetAttribute("NotifyClock", os.clock())
	round(banner, 8)
	new("UIStroke", { Color = accent, Thickness = 1.2 }, banner)
	mkLabel(banner, title, U2(1, -14, 0, 20), U2(0, 8, 0, 4), accent, Enum.Font.GothamBold, 12, { TextXAlignment = Enum.TextXAlignment.Left })
	mkLabel(banner, msg, U2(1, -14, 0, 22), U2(0, 8, 0, 24), rgb(235, 240, 248), Enum.Font.Gotham, 11, {
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	table.insert(S.activeNotifies, banner)

	task.delay(2.2, function()
		removeNotifyEntry(banner)
	end)
end

-- ==================== REGION BANNER (KHU VỰC NHẬN DIỆN) ====================
UI.regionGui = createScreenGuiSafe("LieoV_BDV2_RegionGui", 145)
UI.regionBanner = new("TextLabel", {
	Name = "RegionBannerLabel",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = U2(0.5, 0, 0, 10),
	Size = U2(0, 148, 0, 28),
	BackgroundColor3 = rgb(15, 23, 42),
	BackgroundTransparency = 0.35,
	BorderSizePixel = 0,
	Text = "Ngoai Vung",
	TextColor3 = rgb(148, 163, 184),
	TextTransparency = 0.08,
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Visible = true,
}, UI.regionGui)
round(UI.regionBanner, 10)
new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, UI.regionBanner)
local regionStroke = new("UIStroke", { Color = rgb(100, 116, 139), Thickness = 1.0, Transparency = 0.25 }, UI.regionBanner)

local function cancelActiveRegionTweens()
	for i = #S.activeRegionTweens, 1, -1 do
		local tw = S.activeRegionTweens[i]
		pcall(function()
			tw:Cancel()
		end)
		S.activeRegionTweens[i] = nil
	end
end

local function playTrackedRegionTween(instance, tweenInfo, props)
	local tw = TweenService:Create(instance, tweenInfo, props)
	table.insert(S.activeRegionTweens, tw)
	tw:Play()
	return tw
end

local function randomVividColor()
	local palette = {
		rgb(125, 211, 252),
		rgb(134, 239, 172),
		rgb(253, 224, 71),
		rgb(253, 186, 116),
		rgb(249, 168, 212),
		rgb(216, 180, 254),
		rgb(94, 234, 212),
	}
	return palette[math.random(1, #palette)]
end

local function setOutsideRegionBanner(withTransition)
	local wasInside = (S.currentRegionKey ~= nil)
	S.currentRegionKey = nil
	S.regionAnimSeq = S.regionAnimSeq + 1
	local seq = S.regionAnimSeq
	cancelActiveRegionTweens()

	UI.regionBanner.Visible = true
	UI.regionBanner.AnchorPoint = Vector2.new(0.5, 0)
	UI.regionBanner.Font = Enum.Font.GothamBold

	if not withTransition or not wasInside then
		UI.regionBanner.Position = U2(0.5, 0, 0, 10)
		UI.regionBanner.Size = U2(0, 148, 0, 28)
		UI.regionBanner.BackgroundColor3 = rgb(15, 23, 42)
		UI.regionBanner.BackgroundTransparency = 0.35
		UI.regionBanner.Text = "Ngoai Vung"
		UI.regionBanner.TextColor3 = rgb(148, 163, 184)
		UI.regionBanner.TextTransparency = 0.08
		UI.regionBanner.TextSize = 12
		regionStroke.Color = rgb(100, 116, 139)
		regionStroke.Thickness = 1.0
		regionStroke.Transparency = 0.25
		return
	end

	local fadeOutText = playTrackedRegionTween(
		UI.regionBanner,
		TweenInfo.new(2.0, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{
			TextTransparency = 1,
			BackgroundTransparency = 0.75,
			Position = U2(0.5, 0, 0, 10),
			Size = U2(0, 148, 0, 28),
			TextSize = 12,
		}
	)
	playTrackedRegionTween(
		regionStroke,
		TweenInfo.new(2.0, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ Thickness = 1.0, Transparency = 0.65 }
	)

	fadeOutText.Completed:Connect(function()
		if S.destroyed or S.regionAnimSeq ~= seq or S.currentRegionKey ~= nil then
			return
		end
		UI.regionBanner.Text = "Ngoai Vung"
		UI.regionBanner.TextColor3 = rgb(148, 163, 184)
		UI.regionBanner.BackgroundColor3 = rgb(15, 23, 42)
		regionStroke.Color = rgb(100, 116, 139)

		playTrackedRegionTween(
			UI.regionBanner,
			TweenInfo.new(0.85, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ TextTransparency = 0.08, BackgroundTransparency = 0.35 }
		)
		playTrackedRegionTween(
			regionStroke,
			TweenInfo.new(0.85, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ Thickness = 1.0, Transparency = 0.25 }
		)
	end)
end

local function triggerEnterRegionBanner(regionKey, regionText)
	local cleanText = normalizeLocationName(regionText)
	if cleanText == "" then
		cleanText = "Khu Vuc"
	end
	S.currentRegionKey = regionKey
	S.regionAnimSeq = S.regionAnimSeq + 1
	local seq = S.regionAnimSeq
	cancelActiveRegionTweens()
	local col = randomVividColor()

	UI.regionBanner.Visible = true
	UI.regionBanner.AnchorPoint = Vector2.new(0.5, 0.5)
	UI.regionBanner.Position = U2(0.5, 0, 0.48, 0)
	UI.regionBanner.Size = U2(0.82, 0, 0, 76)
	UI.regionBanner.BackgroundColor3 = rgb(12, 18, 30)
	UI.regionBanner.BackgroundTransparency = 0.92
	UI.regionBanner.Text = cleanText
	UI.regionBanner.TextColor3 = col
	UI.regionBanner.TextTransparency = 1
	UI.regionBanner.Font = Enum.Font.GothamBold
	UI.regionBanner.TextSize = 24
	regionStroke.Color = col
	regionStroke.Thickness = 1.2
	regionStroke.Transparency = 0.85

	local fadeInTween = playTrackedRegionTween(
		UI.regionBanner,
		TweenInfo.new(3.0, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ TextTransparency = 0.06, BackgroundTransparency = 0.22 }
	)
	playTrackedRegionTween(
		regionStroke,
		TweenInfo.new(3.0, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ Transparency = 0.18 }
	)

	fadeInTween.Completed:Connect(function()
		if S.destroyed or S.regionAnimSeq ~= seq or S.currentRegionKey ~= regionKey then
			return
		end
		task.wait(1.0)
		if S.destroyed or S.regionAnimSeq ~= seq or S.currentRegionKey ~= regionKey then
			return
		end

		UI.regionBanner.AnchorPoint = Vector2.new(0.5, 0)
		UI.regionBanner.Position = U2(0.5, 0, 0.48, -38)

		local targetW = math.clamp(#cleanText * 10 + 36, 148, 280)
		playTrackedRegionTween(
			UI.regionBanner,
			TweenInfo.new(2.0, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut),
			{
				Position = U2(0.5, 0, 0, 10),
				Size = U2(0, targetW, 0, 28),
				BackgroundTransparency = 0.35,
				TextSize = 12,
			}
		)
		playTrackedRegionTween(
			regionStroke,
			TweenInfo.new(2.0, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut),
			{ Thickness = 1.0, Transparency = 0.25 }
		)
	end)
end

setOutsideRegionBanner(false)

local function isPointInsideRegionXZ(pos, reg)
	if not reg or not reg.p1 or not reg.p2 then return false end
	local minX = math.min(reg.p1.X, reg.p2.X)
	local maxX = math.max(reg.p1.X, reg.p2.X)
	local minZ = math.min(reg.p1.Z, reg.p2.Z)
	local maxZ = math.max(reg.p1.Z, reg.p2.Z)
	return (pos.X >= minX and pos.X <= maxX) and (pos.Z >= minZ and pos.Z <= maxZ)
end

-- ==================== 3D VISUALS ====================
V.nav = new("Folder", { Name = "LieoV_BDV2_NavVisuals" })
pcall(function()
	V.nav.Parent = workspace
end)
V.dots = new("Folder", { Name = "LanePointDots" }, V.nav)
V.arrows = new("Folder", { Name = "SleekPointArrows" }, V.nav)
V.previewLines = new("Folder", { Name = "PreviewPathLines" }, V.nav)
V.mapMarkers = new("Folder", { Name = "MapModeMarkers" }, V.nav)
V.hubBeamFolder = new("Folder", { Name = "LaneHubBeams" }, V.nav)

local function makeSleekPart(name, size, color, parentObj, shapeType)
	return new("Part", {
		Name = name,
		Shape = shapeType or Enum.PartType.Block,
		Size = size,
		Color = color,
		Material = Enum.Material.Neon,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, parentObj)
end

local function makeBeamBetween(a, b, color, thickness, parentFolder)
	local pA = a + Vector3.new(0, 2.0, 0)
	local pB = b + Vector3.new(0, 2.0, 0)
	local dist = (pB - pA).Magnitude
	if dist < 0.25 then return nil end
	local seg = makeSleekPart("HubBeamSeg", Vector3.new(thickness or 0.85, thickness * 0.45 or 0.4, dist), color, parentFolder)
	seg.Transparency = 0.2
	seg.CFrame = CFrame.lookAt((pA + pB) * 0.5, pB)
	return seg
end

V.playerMarker = makeSleekPart("PlayerPreviewMarker", Vector3.new(4.4, 4.4, 4.4), rgb(59, 130, 246), V.nav, Enum.PartType.Ball)
V.playerMarker.Transparency = 0.15
V.playerMarker.CFrame = HIDE_CF

V.activeCircle = makeSleekPart(
	"ActiveLaneCircle",
	Vector3.new(0.35, POINT_REACH_RADIUS_STUDS * 2, POINT_REACH_RADIUS_STUDS * 2),
	rgb(56, 189, 248),
	V.nav,
	Enum.PartType.Cylinder
)
V.activeCircle.Transparency = 0.78
V.activeCircle.CFrame = HIDE_CF * CFrame.Angles(0, 0, math.rad(90))

V.arrowModel = new("Model", { Name = "Overhead3DArrow" }, V.nav)
V.arrowFrontL = makeSleekPart("FrontL", Vector3.new(0.46, 0.34, 2.85), rgb(14, 165, 233), V.arrowModel)
V.arrowFrontR = makeSleekPart("FrontR", Vector3.new(0.46, 0.34, 2.85), rgb(14, 165, 233), V.arrowModel)
V.arrowCore = makeSleekPart("CoreNose", Vector3.new(0.52, 0.38, 1.35), rgb(2, 132, 199), V.arrowModel)
V.arrowBackL = makeSleekPart("BackL", Vector3.new(0.38, 0.28, 2.15), rgb(29, 78, 216), V.arrowModel)
V.arrowBackR = makeSleekPart("BackR", Vector3.new(0.38, 0.28, 2.15), rgb(29, 78, 216), V.arrowModel)
V.arrowFrontL.Transparency = 0.02
V.arrowFrontR.Transparency = 0.02
V.arrowCore.Transparency = 0.02
V.arrowBackL.Transparency = 0.05
V.arrowBackR.Transparency = 0.05

local function setArrow3DVisible(visible)
	if not visible then
		V.arrowFrontL.CFrame = HIDE_CF
		V.arrowFrontR.CFrame = HIDE_CF
		V.arrowCore.CFrame = HIDE_CF
		V.arrowBackL.CFrame = HIDE_CF
		V.arrowBackR.CFrame = HIDE_CF
	end
end

setArrow3DVisible(false)

local function updateArrow3DTransform(headOrigin, flatDir)
	if flatDir.Magnitude < 0.05 then
		setArrow3DVisible(false)
		return
	end
	local dir = flatDir.Unit
	local bobY = math.sin(os.clock() * 4.5) * 0.28
	local origin = headOrigin + Vector3.new(0, 3.0 + bobY, 0)
	local lookRot = CFrame.lookAt(VEC3_ZERO, dir)
	local wingAngle = math.rad(34)

	V.arrowCore.CFrame = CFrame.new(origin) * lookRot * CFrame.new(0, 0, -1.45)
	V.arrowFrontL.CFrame = CFrame.new(origin) * lookRot * CFrame.new(-0.72, 0, -0.78) * CFrame.Angles(0, -wingAngle, 0)
	V.arrowFrontR.CFrame = CFrame.new(origin) * lookRot * CFrame.new(0.72, 0, -0.78) * CFrame.Angles(0, wingAngle, 0)

	V.arrowBackL.CFrame = CFrame.new(origin) * lookRot * CFrame.new(-0.54, 0, 0.68) * CFrame.Angles(0, -wingAngle, 0)
	V.arrowBackR.CFrame = CFrame.new(origin) * lookRot * CFrame.new(0.54, 0, 0.68) * CFrame.Angles(0, wingAngle, 0)
end

local function spawnSleekPointArrow(pointPos, isCurrentTarget, parentFolder)
	if not S.admin then return end
	local m = new("Model", { Name = "SleekLanePointArrow" }, parentFolder)
	local baseHeight = isCurrentTarget and 12.0 or 10.0
	local mainColor = isCurrentTarget and rgb(2, 132, 199) or rgb(217, 119, 6)

	local stem = makeSleekPart("Stem", Vector3.new(0.55, 4.6, 0.55), mainColor, m)
	stem.CFrame = CFrame.new(pointPos + Vector3.new(0, baseHeight + 2.3, 0))
	local tip = makeSleekPart("Tip", Vector3.new(0.72, 1.15, 0.72), mainColor, m)
	tip.CFrame = CFrame.new(pointPos + Vector3.new(0, baseHeight - 0.35, 0))
	local barbL = makeSleekPart("BarbL", Vector3.new(0.48, 1.85, 0.48), mainColor, m)
	barbL.CFrame = CFrame.new(pointPos + Vector3.new(-0.55, baseHeight + 0.35, 0)) * CFrame.Angles(0, 0, math.rad(35))
	local barbR = makeSleekPart("BarbR", Vector3.new(0.48, 1.85, 0.48), mainColor, m)
	barbR.CFrame = CFrame.new(pointPos + Vector3.new(0.55, baseHeight + 0.35, 0)) * CFrame.Angles(0, 0, math.rad(-35))
end

local function clearPointDots()
	V.dots:ClearAllChildren()
	V.arrows:ClearAllChildren()
end

local function clearHubBeam()
	V.hubBeamFolder:ClearAllChildren()
end

local function clearPreviewVisuals()
	V.previewLines:ClearAllChildren()
	V.mapMarkers:ClearAllChildren()
	V.playerMarker.CFrame = HIDE_CF
	if UI.mapBillboardsFolder then
		UI.mapBillboardsFolder:ClearAllChildren()
	end
end

-- ==================== NAV STATE & HUB QUERIES ====================
local activeNav = {
	active = false,
	previewing = false,
	loading = false,
	destName = "",
	destPos = VEC3_ZERO,
	originPos = VEC3_ZERO,
	lockedLaneId = "",
	lockedLaneIndex = 0,
	routeNodes = {},
	visitedPoints = {},
	currentIdx = 1,
	lastRecomputeClock = 0,
	lastMarkerIdx = -1,
	resuming = false,
	isFreeMap = false,
	fromMapPopupGuide = false,
}

local previewCamState = {
	focusPos = VEC3_ZERO,
	height = 140,
	savedCamType = Enum.CameraType.Custom,
	savedWalkSpeed = 16,
	savedJumpPower = 50,
	savedAutoRotate = true,
	hasSavedCharState = false,
	activeTouches = {},
	lastPinchDist = nil,
}

local refreshTopMapButtonVisibility
local openMapPreviewForLocation
local stopNavigation
local showMainUI
local syncFromFirestore

local function isViewingRouteLocked()
	return activeNav.previewing and (not activeNav.isFreeMap)
end

local function findNearestAnyPoint(fromPos, includeDraft)
	local bestPt = nil
	local bestSource = "lane"
	local bestLaneIdx = 0
	local bestPtIdx = 0
	local bestDist = math.huge

	for laneIdx, lane in ipairs(S.lanes) do
		for ptIdx, pt in ipairs(lane.points) do
			local d = flatDist(fromPos, pt)
			if d < bestDist then
				bestDist = d
				bestPt = pt
				bestSource = "lane"
				bestLaneIdx = laneIdx
				bestPtIdx = ptIdx
			end
		end
	end

	if includeDraft then
		for dIdx, pt in ipairs(S.draftPoints) do
			local d = flatDist(fromPos, pt)
			if d < bestDist then
				bestDist = d
				bestPt = pt
				bestSource = "draft"
				bestLaneIdx = 0
				bestPtIdx = dIdx
			end
		end
	end

	return bestPt, bestDist, bestSource, bestLaneIdx, bestPtIdx
end

local function updateLaneHubVisuals(rootPos)
	clearHubBeam()
	if not (S.admin and S.laneUiOpen) or activeNav.active then
		return false, 0, nil
	end

	local nearPt, nearDistStuds, nearSource, nearLaneIdx, nearPtIdx = findNearestAnyPoint(rootPos, true)
	local nearMeters = nearDistStuds * STUDS_TO_METERS

	if nearPt and nearMeters <= LANE_MAX_GAP_METERS then
		local beamColor = rgb(56, 189, 248)
		makeBeamBetween(rootPos, nearPt, beamColor, 0.9, V.hubBeamFolder)

		local hubDot = makeSleekPart("NearestLaneHubDot", Vector3.new(3.0, 3.0, 3.0), beamColor, V.hubBeamFolder, Enum.PartType.Ball)
		hubDot.CFrame = CFrame.new(nearPt + Vector3.new(0, 1.8, 0))

		local bb = new("BillboardGui", {
			Size = UDim2.fromOffset(148, 28),
			StudsOffset = Vector3.new(0, 4.5, 0),
			AlwaysOnTop = true,
			Active = false,
		}, hubDot)
		local tagText = (nearSource == "draft")
			and string.format("HUB Khu (P%d)\n%.1fm", nearPtIdx, nearMeters)
			or string.format("HUB Khu #%d (P%d)\n%.1fm", nearLaneIdx, nearPtIdx, nearMeters)
		local hubLbl = mkLabel(bb, tagText, UDim2.fromScale(1, 1), nil, rgb(255, 255, 255), Enum.Font.GothamBold, 10, {
			BackgroundTransparency = 0.25,
			BackgroundColor3 = rgb(15, 23, 42),
			TextWrapped = true,
		})
		round(hubLbl, 6)

		return true, nearMeters, nearPt
	end

	return false, nearMeters, nil
end

local function buildMapModeMarkers(playerPos, targetDestPos, isFreeMapMode)
	clearConns(S.mapPopupConns)
	V.mapMarkers:ClearAllChildren()
	if UI.mapBillboardsFolder then
		UI.mapBillboardsFolder:ClearAllChildren()
	end

	local lockedToCurrentRoute = (not isFreeMapMode) and (targetDestPos ~= nil)

	if S.admin then
		for li, lane in ipairs(S.lanes) do
			for pi, pt in ipairs(lane.points) do
				local ptDot = makeSleekPart(
					"AdminLanePoint_" .. li .. "_" .. pi,
					Vector3.new(2.4, 2.4, 2.4),
					rgb(250, 204, 21),
					V.mapMarkers,
					Enum.PartType.Ball
				)
				ptDot.Transparency = 0.08
				ptDot.CFrame = CFrame.new(pt + Vector3.new(0, 1.4, 0))

				local bb = new("BillboardGui", {
					Adornee = ptDot,
					Size = UDim2.fromOffset(72, 18),
					StudsOffset = Vector3.new(0, 2.8, 0),
					AlwaysOnTop = true,
					Active = false,
				}, UI.mapBillboardsFolder)
				local pLbl = mkLabel(bb, string.format("K%d·P%d", li, pi), UDim2.fromScale(1, 1), nil, rgb(254, 240, 138), Enum.Font.GothamBold, 9, {
					BackgroundTransparency = 0.25,
					BackgroundColor3 = rgb(30, 41, 59),
				})
				round(pLbl, 4)
			end
		end
	end

	if lockedToCurrentRoute then
		for idx, loc in ipairs(S.locs) do
			local locVec = Vector3.new(loc.x, loc.y, loc.z)
			if (locVec - targetDestPos).Magnitude > 2.0 then
				local redDot = makeSleekPart("EnemyRedDot_" .. idx, Vector3.new(5.5, 5.5, 5.5), rgb(239, 68, 68), V.mapMarkers, Enum.PartType.Ball)
				redDot.Transparency = 0.08
				redDot.CFrame = CFrame.new(locVec + Vector3.new(0, 2.8, 0))
				local bb = new("BillboardGui", {
					Adornee = redDot,
					Size = UDim2.fromOffset(82, 20),
					StudsOffset = Vector3.new(0, 5.0, 0),
					AlwaysOnTop = true,
					Active = false,
				}, UI.mapBillboardsFolder)
				local tag = mkLabel(bb, "Target", UDim2.fromScale(1, 1), nil, rgb(254, 202, 202), Enum.Font.GothamBold, 10, {
					BackgroundTransparency = 0.2,
					BackgroundColor3 = rgb(127, 29, 29),
				})
				round(tag, 99)
			end
		end
	end

	for idx, loc in ipairs(S.locs) do
		local cfg = MARKER_SIZE_CONFIG[normalizeMarkerSizeKey(loc.markerSize)] or MARKER_SIZE_CONFIG.small
		local locPos = Vector3.new(loc.x, loc.y, loc.z)
		local isSel = lockedToCurrentRoute and (locPos - targetDestPos).Magnitude <= 2.0
		local isBlockedByRouteView = lockedToCurrentRoute and (not isSel)
		local displayName = normalizeLocationName(loc.name)

		local markerColor = isSel and rgb(34, 197, 94) or (isBlockedByRouteView and rgb(100, 116, 139) or rgb(56, 189, 248))
		local markerPart = makeSleekPart(
			"CreatedLocMarker_" .. idx,
			Vector3.new(cfg.ballStuds, cfg.ballStuds, cfg.ballStuds),
			markerColor,
			V.mapMarkers,
			Enum.PartType.Ball
		)
		markerPart.Transparency = isBlockedByRouteView and 0.55 or 0.15
		markerPart.CFrame = CFrame.new(locPos + Vector3.new(0, cfg.ballStuds * 0.5 + 1.0, 0))

		local ringD = cfg.ballStuds * 1.85
		local ring = makeSleekPart(
			"CreatedLocRing_" .. idx,
			Vector3.new(0.4, ringD, ringD),
			isSel and rgb(74, 222, 128) or (isBlockedByRouteView and rgb(71, 85, 105) or rgb(125, 211, 252)),
			V.mapMarkers,
			Enum.PartType.Cylinder
		)
		ring.Transparency = isBlockedByRouteView and 0.85 or 0.65
		ring.CFrame = CFrame.new(locPos.X, locPos.Y + 0.25, locPos.Z) * CFrame.Angles(0, 0, math.rad(90))

		local bbW = math.clamp(math.floor(142 * cfg.scale), 110, 240)
		local bbH = math.clamp(math.floor(44 * cfg.scale), 34, 62)

		local bb = new("BillboardGui", {
			Name = "LocBillboard_" .. idx,
			Adornee = markerPart,
			Size = UDim2.fromOffset(bbW, bbH),
			StudsOffset = Vector3.new(0, cfg.ballStuds + 4.0, 0),
			AlwaysOnTop = true,
			Active = not isBlockedByRouteView,
			ResetOnSpawn = false,
		}, UI.mapBillboardsFolder)

		local btnText = S.admin and string.format("%s [%s]", displayName, cfg.label) or displayName
		local pickBtn = new("TextButton", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = isSel and rgb(20, 83, 45) or (isBlockedByRouteView and rgb(30, 41, 59) or rgb(15, 23, 42)),
			BackgroundTransparency = isBlockedByRouteView and 0.55 or 0.06,
			Text = btnText,
			TextColor3 = isBlockedByRouteView and rgb(148, 163, 184) or rgb(255, 255, 255),
			Font = Enum.Font.GothamBold,
			TextSize = math.clamp(math.floor(12 * cfg.scale), 10, 16),
			TextWrapped = true,
			BorderSizePixel = 0,
			Active = not isBlockedByRouteView,
			AutoButtonColor = not isBlockedByRouteView,
			ZIndex = 20,
		}, bb)
		round(pickBtn, 7)
		new("UIStroke", {
			Color = isSel and rgb(74, 222, 128) or (isBlockedByRouteView and rgb(71, 85, 105) or rgb(56, 189, 248)),
			Thickness = 1.2,
		}, pickBtn)

		local function onSelectMarker()
			if isViewingRouteLocked() and not isSel then
				notify("Đang xem đường", "Không thể chọn địa điểm khác khi đang xem đường. Hãy thoát xem đường trước.", "warn")
				return
			end
			if not UI.mapLocPopup then return end
			local rootNow = getRootPart()
			local curP = rootNow and rootNow.Position or playerPos
			local distM = flatDist(curP, locPos) * STUDS_TO_METERS

			UI.mapLocPopup:SetAttribute("DocId", loc.docId or "")
			UI.mapLocPopup:SetAttribute("LocName", displayName)
			UI.mapLocPopup:SetAttribute("LocX", locPos.X)
			UI.mapLocPopup:SetAttribute("LocY", locPos.Y)
			UI.mapLocPopup:SetAttribute("LocZ", locPos.Z)
			UI.mapLocPopup:SetAttribute("TabId", loc.tabId or "")
			UI.mapLocPopup:SetAttribute("MarkerSize", normalizeMarkerSizeKey(loc.markerSize))

			UI.mapPopupTitle.Text = displayName
			UI.mapPopupInfo.Text = S.admin
				and string.format("Cách: %.1fm | (%.0f, %.0f, %.0f)", distM, locPos.X, locPos.Y, locPos.Z)
				or string.format("Khoảng cách: %.1fm", distM)
			UI.mapPopupVisible = true
			UI.mapLocPopup.Visible = true
		end

		if not isBlockedByRouteView then
			table.insert(S.mapPopupConns, pickBtn.MouseButton1Click:Connect(onSelectMarker))
			table.insert(S.mapPopupConns, pickBtn.InputBegan:Connect(function(inp)
				if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
					onSelectMarker()
				end
			end))
		end
	end

	V.playerMarker.CFrame = CFrame.new(playerPos + Vector3.new(0, 2.5, 0))
end

local function buildPreviewLines(playerPos, points)
	clearPreviewVisuals()
	V.playerMarker.CFrame = CFrame.new(playerPos + Vector3.new(0, 2.5, 0))

	local chain = { playerPos }
	for _, p in ipairs(points) do
		table.insert(chain, p)
	end
	for i = 1, #chain - 1 do
		local a = chain[i] + Vector3.new(0, 2.2, 0)
		local b = chain[i + 1] + Vector3.new(0, 2.2, 0)
		local dist = (b - a).Magnitude
		if dist > 0.5 then
			local seg = makeSleekPart("PreviewLine_" .. i, Vector3.new(1.1, 0.5, dist), (i == 1) and rgb(56, 189, 248) or rgb(250, 204, 21), V.previewLines)
			seg.CFrame = CFrame.lookAt((a + b) * 0.5, b)
		end
	end
end

local function rebuildPointDots(points, activeIdx, showSleekArrows)
	clearPointDots()
	if not S.admin then
		return
	end
	local startIdx = activeIdx or 1
	local withArrows = (showSleekArrows == nil) and true or showSleekArrows
	for idx = startIdx, #points do
		local pt = points[idx]
		local isCur = (activeIdx ~= nil and idx == activeIdx)
		local dot = makeSleekPart(
			"Dot_" .. idx,
			isCur and Vector3.new(2.5, 2.5, 2.5) or Vector3.new(1.8, 1.8, 1.8),
			isCur and rgb(2, 132, 199) or rgb(21, 128, 61),
			V.dots,
			Enum.PartType.Ball
		)
		dot.Transparency = isCur and 0.1 or 0.2
		dot.CFrame = CFrame.new(pt + Vector3.new(0, 1.2, 0))
		if withArrows then
			spawnSleekPointArrow(pt, isCur, V.arrows)
		end
	end
end

-- ==================== 2D ESP STICKS ====================
UI.espGui = createScreenGuiSafe("LieoV_BDV2_EspLinesGui", 65)

local function makeStick(name, color)
	local f = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Visible = false,
	}, UI.espGui)
	round(f, 99)
	return f
end
UI.espCur = makeStick("EspStickToCurrentPoint", rgb(56, 189, 248))
UI.espNext = makeStick("EspStickToNextPoint", rgb(250, 204, 21))

local function setEspSticksVisible(vis)
	UI.espCur.Visible = vis
	UI.espNext.Visible = vis
end

local function position2DLineFrame(frame, p1, p2, thickness)
	local delta = p2 - p1
	local dist = delta.Magnitude
	if dist < 2 then
		frame.Visible = false
		return
	end
	local mid = (p1 + p2) * 0.5
	frame.Position = UDim2.fromOffset(mid.X, mid.Y)
	frame.Size = UDim2.fromOffset(dist, thickness)
	frame.Rotation = math.deg(math.atan2(delta.Y, delta.X))
	frame.Visible = true
end

local function worldToScreenPoint2D(cam, worldPos)
	local viewport = cam.ViewportSize
	local v, onScreen = cam:WorldToViewportPoint(worldPos)
	if v.Z < 0 then
		local center = viewport * 0.5
		local dir = Vector2.new((viewport.X - v.X) - center.X, (viewport.Y - v.Y) - center.Y)
		if dir.Magnitude < 1e-3 then
			dir = Vector2.new(0, 1)
		else
			dir = dir.Unit
		end
		return center + dir * (math.min(viewport.X, viewport.Y) * 0.45)
	end
	if not onScreen then
		return Vector2.new(math.clamp(v.X, 12, viewport.X - 12), math.clamp(v.Y, 12, viewport.Y - 12))
	end
	return Vector2.new(v.X, v.Y)
end

local function update2DEspSticks(playerPos, curPointPos, nextPointPos)
	local cam = workspace.CurrentCamera
	if not cam then
		setEspSticksVisible(false)
		return
	end
	local pPlayer2D = worldToScreenPoint2D(cam, playerPos + Vector3.new(0, 2.0, 0))
	local pCur2D = worldToScreenPoint2D(cam, curPointPos + Vector3.new(0, 1.5, 0))
	position2DLineFrame(UI.espCur, pPlayer2D, pCur2D, 4)

	if nextPointPos and (nextPointPos - curPointPos).Magnitude > 1.0 then
		position2DLineFrame(UI.espNext, pCur2D, worldToScreenPoint2D(cam, nextPointPos + Vector3.new(0, 1.5, 0)), 3)
	else
		UI.espNext.Visible = false
	end
end

local function restoreCameraAndCharacterControl()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = getRootPart()

	if hum then
		if previewCamState.hasSavedCharState then
			hum.AutoRotate = previewCamState.savedAutoRotate
			hum.WalkSpeed = (previewCamState.savedWalkSpeed > 0) and previewCamState.savedWalkSpeed or 16
			hum.JumpPower = (previewCamState.savedJumpPower > 0) and previewCamState.savedJumpPower or 50
		else
			hum.AutoRotate = true
			if hum.WalkSpeed <= 0 then
				hum.WalkSpeed = 16
			end
		end
	end
	if root then
		root.Anchored = false
	end
	previewCamState.hasSavedCharState = false

	local cam = workspace.CurrentCamera
	if cam then
		local targetType = previewCamState.savedCamType
		if targetType == Enum.CameraType.Scriptable then
			targetType = Enum.CameraType.Custom
		end
		cam.CameraType = targetType
		if hum and targetType == Enum.CameraType.Custom then
			cam.CameraSubject = hum
		end
	end
end

local function lockCharacterForPreview(lock)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = getRootPart()
	if lock then
		if hum and not previewCamState.hasSavedCharState then
			previewCamState.savedWalkSpeed = hum.WalkSpeed
			previewCamState.savedJumpPower = hum.JumpPower
			previewCamState.savedAutoRotate = hum.AutoRotate
			previewCamState.hasSavedCharState = true
		end
		if hum then
			hum.WalkSpeed = 0
			hum.JumpPower = 0
			hum.AutoRotate = false
		end
		if root then
			root.AssemblyLinearVelocity = VEC3_ZERO
		end
	else
		restoreCameraAndCharacterControl()
	end
end

trackConn(UserInputService.InputChanged:Connect(function(input)
	if not activeNav.previewing or S.destroyed then return end
	if input.UserInputType == Enum.UserInputType.MouseWheel then
		previewCamState.height = math.clamp(previewCamState.height - input.Position.Z * 24, MIN_PREVIEW_HEIGHT, MAX_PREVIEW_HEIGHT)
	elseif input.UserInputType == Enum.UserInputType.Touch and previewCamState.activeTouches[input] then
		local prevPos = previewCamState.activeTouches[input]
		local curPos = Vector2.new(input.Position.X, input.Position.Y)
		previewCamState.activeTouches[input] = curPos

		local touchList = {}
		for _, pos2d in pairs(previewCamState.activeTouches) do
			table.insert(touchList, pos2d)
		end

		if #touchList >= 2 then
			local pinchDist = (touchList[1] - touchList[2]).Magnitude
			if previewCamState.lastPinchDist then
				local diff = pinchDist - previewCamState.lastPinchDist
				previewCamState.height = math.clamp(previewCamState.height - diff * 0.75, MIN_PREVIEW_HEIGHT, MAX_PREVIEW_HEIGHT)
			end
			previewCamState.lastPinchDist = pinchDist
		elseif #touchList == 1 then
			local delta = curPos - prevPos
			local sc = previewCamState.height * 0.0024
			previewCamState.focusPos = previewCamState.focusPos + Vector3.new(-delta.X * sc, 0, -delta.Y * sc)
		end
	end
end))

trackConn(UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if input.UserInputType == Enum.UserInputType.Touch and not gameProcessed then
		previewCamState.activeTouches[input] = Vector2.new(input.Position.X, input.Position.Y)
		previewCamState.lastPinchDist = nil
	end
end))

trackConn(UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch then
		previewCamState.activeTouches[input] = nil
		previewCamState.lastPinchDist = nil
	end
end))

-- ==================== LOADING / PREVIEW / HUD GUIs ====================
UI.loadingGui = createScreenGuiSafe("LieoV_BDV2_LoadingGui", 160)
UI.loadingBackdrop = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = rgb(8, 12, 20),
	BackgroundTransparency = 0.55,
	BorderSizePixel = 0,
	Visible = false,
}, UI.loadingGui)
UI.loadingCard = new("Frame", {
	Size = U2(0, 280, 0, 88),
	Position = U2(0.5, -140, 0.5, -44),
	BackgroundColor3 = rgb(15, 23, 42),
	BorderSizePixel = 0,
}, UI.loadingBackdrop)
round(UI.loadingCard, 12)
UI.loadingTitle = mkLabel(UI.loadingCard, "Loading route...", U2(1, -16, 0, 26), U2(0, 8, 0, 12), nil, Enum.Font.GothamBold, 13)
UI.loadingSub = mkLabel(UI.loadingCard, "Syncing locations...", U2(1, -16, 0, 26), U2(0, 8, 0, 42), rgb(147, 197, 253), Enum.Font.GothamMedium, 11, { TextWrapped = true })

local function refreshLoadingOverlay()
	if S.destroyed or not activeNav.loading then
		UI.loadingBackdrop.Visible = false
		return
	end
	UI.loadingTitle.Text = "Calculating path..."
	UI.loadingSub.Text = "Destination: " .. (activeNav.destName ~= "" and activeNav.destName or "---")
	UI.loadingBackdrop.Visible = true
end

UI.previewGui = createScreenGuiSafe("LieoV_BDV2_PreviewGui", 110)
UI.mapBillboardsFolder = new("Folder", { Name = "MapBillboardsHolder" }, UI.previewGui)

UI.zoomBox = new("Frame", {
	Size = U2(0, 40, 0, 86),
	Position = U2(1, -52, 0.5, -43),
	BackgroundColor3 = rgb(15, 23, 42),
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 25,
}, UI.previewGui)
round(UI.zoomBox, 10)
new("UIStroke", { Color = rgb(56, 189, 248), Thickness = 1 }, UI.zoomBox)
UI.zoomInBtn = mkButton(UI.zoomBox, "+", rgb(37, 99, 235), rgb(255, 255, 255), U2(1, -8, 0, 36), U2(0, 4, 0, 4), 16, 7)
UI.zoomOutBtn = mkButton(UI.zoomBox, "-", rgb(51, 65, 85), rgb(255, 255, 255), U2(1, -8, 0, 36), U2(0, 4, 0, 46), 18, 7)

trackConn(UI.zoomInBtn.MouseButton1Click:Connect(function()
	previewCamState.height = math.clamp(previewCamState.height - 22, MIN_PREVIEW_HEIGHT, MAX_PREVIEW_HEIGHT)
end))
trackConn(UI.zoomOutBtn.MouseButton1Click:Connect(function()
	previewCamState.height = math.clamp(previewCamState.height + 28, MIN_PREVIEW_HEIGHT, MAX_PREVIEW_HEIGHT)
end))

UI.mapLocPopup = new("Frame", {
	Size = U2(0, 272, 0, 122),
	Position = U2(0.5, -136, 0.5, -152),
	BackgroundColor3 = rgb(20, 27, 40),
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 40,
	Active = true,
}, UI.previewGui)
round(UI.mapLocPopup, 12)
new("UIStroke", { Color = rgb(56, 189, 248), Thickness = 1.4 }, UI.mapLocPopup)
UI.mapPopupTitle = mkLabel(UI.mapLocPopup, "Location", U2(1, -16, 0, 22), U2(0, 8, 0, 6), nil, Enum.Font.GothamBold, 13, {
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 41,
})
UI.mapPopupInfo = mkLabel(UI.mapLocPopup, "Khoảng cách: 0.0m", U2(1, -16, 0, 20), U2(0, 8, 0, 26), rgb(147, 197, 253), Enum.Font.Code, 11, {
	TextXAlignment = Enum.TextXAlignment.Left,
	TextWrapped = true,
	ZIndex = 41,
})
UI.mapPopupStartGuideBtn = mkButton(UI.mapLocPopup, "Bắt đầu chỉ đường", rgb(34, 197, 94), rgb(10, 15, 10), U2(0.5, -10, 0, 28), U2(0, 8, 0, 50), 10, 7)
UI.mapPopupPreviewBtn = mkButton(UI.mapLocPopup, "Xem trước đường đi", rgb(37, 99, 235), rgb(255, 255, 255), U2(0.5, -10, 0, 28), U2(0.5, 2, 0, 50), 10, 7)
UI.mapPopupTpBtn = mkButton(UI.mapLocPopup, "Dịch chuyển", rgb(22, 163, 74), rgb(255, 255, 255), U2(0.5, -10, 0, 26), U2(0, 8, 0, 84), 10, 6)
UI.mapPopupCloseBtn = mkButton(UI.mapLocPopup, "Đóng", rgb(71, 85, 105), rgb(255, 255, 255), U2(0.5, -10, 0, 26), U2(0.5, 2, 0, 84), 10, 6)
for _, child in ipairs(UI.mapLocPopup:GetChildren()) do
	if child:IsA("GuiObject") then
		child.ZIndex = 41
	end
end

local startDirectGuidance

trackConn(UI.mapPopupCloseBtn.MouseButton1Click:Connect(function()
	UI.mapLocPopup.Visible = false
end))

trackConn(UI.mapPopupTpBtn.MouseButton1Click:Connect(function()
	if isViewingRouteLocked() then
		notify("Đang xem đường", "Không thể đổi địa điểm khi đang xem đường.", "warn")
		return
	end
	local name = normalizeLocationName(UI.mapLocPopup:GetAttribute("LocName") or "Location")
	local x = tonumber(UI.mapLocPopup:GetAttribute("LocX"))
	local y = tonumber(UI.mapLocPopup:GetAttribute("LocY"))
	local z = tonumber(UI.mapLocPopup:GetAttribute("LocZ"))
	if x and y and z then
		local p = Vector3.new(x, y, z)
		UI.mapLocPopup.Visible = false
		stopNavigation(nil)
		teleportToPosition(p)
		notify("Teleport", "Moved to " .. name, "success")
	end
end))

trackConn(UI.mapPopupPreviewBtn.MouseButton1Click:Connect(function()
	if isViewingRouteLocked() then
		notify("Đang xem đường", "Không thể chọn địa điểm khác khi đang xem đường.", "warn")
		return
	end
	local name = normalizeLocationName(UI.mapLocPopup:GetAttribute("LocName") or "Location")
	local x = tonumber(UI.mapLocPopup:GetAttribute("LocX"))
	local y = tonumber(UI.mapLocPopup:GetAttribute("LocY"))
	local z = tonumber(UI.mapLocPopup:GetAttribute("LocZ"))
	if x and y and z then
		UI.mapLocPopup.Visible = false
		openMapPreviewForLocation(name, Vector3.new(x, y, z))
	end
end))

trackConn(UI.mapPopupStartGuideBtn.MouseButton1Click:Connect(function()
	local name = normalizeLocationName(UI.mapLocPopup:GetAttribute("LocName") or "Location")
	local x = tonumber(UI.mapLocPopup:GetAttribute("LocX"))
	local y = tonumber(UI.mapLocPopup:GetAttribute("LocY"))
	local z = tonumber(UI.mapLocPopup:GetAttribute("LocZ"))
	if x and y and z then
		UI.mapLocPopup.Visible = false
		startDirectGuidance(name, Vector3.new(x, y, z), true)
	end
end))

UI.previewCard = new("Frame", {
	Size = U2(0, 356, 0, 134),
	Position = U2(0.5, -178, 1, -150),
	BackgroundColor3 = rgb(15, 23, 42),
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 25,
}, UI.previewGui)
round(UI.previewCard, 12)
new("UIStroke", { Color = rgb(56, 189, 248), Thickness = 1 }, UI.previewCard)

UI.previewInfoLbl = mkLabel(UI.previewCard, "Map Preview", U2(1, -16, 0, 40), U2(0, 8, 0, 4), rgb(226, 232, 240), Enum.Font.GothamBold, 11, { TextWrapped = true })
UI.startPointBtn = mkButton(UI.previewCard, "Điểm xuất phát", rgb(30, 58, 138), rgb(191, 219, 254), U2(0.5, -10, 0, 28), U2(0, 8, 0, 46), 11, 7)
UI.endPointBtn = mkButton(UI.previewCard, "Điểm kết thúc", rgb(120, 53, 15), rgb(254, 243, 199), U2(0.5, -10, 0, 28), U2(0.5, 2, 0, 46), 11, 7)
UI.startNavGoBtn = mkButton(UI.previewCard, "Bắt đầu", rgb(34, 197, 94), rgb(10, 15, 10), U2(0.58, -10, 0, 34), U2(0, 8, 0, 88), 13, 8)
UI.cancelPreviewBtn = mkButton(UI.previewCard, "Thoát", rgb(220, 38, 38), rgb(255, 255, 255), U2(0.42, -10, 0, 34), U2(0.58, 2, 0, 88), 13, 8)

trackConn(UI.startPointBtn.MouseButton1Click:Connect(function()
	local root = getRootPart()
	local sp = root and root.Position or activeNav.originPos
	if sp then
		previewCamState.focusPos = Vector3.new(sp.X, sp.Y, sp.Z)
		previewCamState.height = math.clamp(previewCamState.height, MIN_PREVIEW_HEIGHT, 160)
		notify("Start", "Camera centered on start point", "info")
	end
end))

trackConn(UI.endPointBtn.MouseButton1Click:Connect(function()
	local ep = activeNav.destPos
	if ep and ep.Magnitude > 0.01 then
		previewCamState.focusPos = Vector3.new(ep.X, ep.Y, ep.Z)
		previewCamState.height = math.clamp(previewCamState.height, MIN_PREVIEW_HEIGHT, 160)
		notify("End", "Camera centered on destination", "info")
	end
end))

UI.hudGui = createScreenGuiSafe("LieoV_BDV2_NavHUD", 90)
UI.hudCard = new("Frame", {
	Size = U2(0, 290, 0, 104),
	Position = U2(0.5, -145, 0, 52),
	BackgroundColor3 = rgb(18, 22, 30),
	BorderSizePixel = 0,
	Visible = false,
}, UI.hudGui)
round(UI.hudCard, 10)
UI.hudDestTitle = mkLabel(UI.hudCard, "Destination: ---", U2(1, -16, 0, 20), U2(0, 8, 0, 5), nil, Enum.Font.GothamBold, 13, {
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
})
UI.hudMetersRow = mkLabel(UI.hudCard, "Point: 0.0m | Total: 0.0m", U2(1, -16, 0, 20), U2(0, 8, 0, 25), rgb(250, 204, 21), Enum.Font.GothamBold, 12, { TextXAlignment = Enum.TextXAlignment.Left })
UI.hudPointsLeft = mkLabel(UI.hudCard, "Địa điểm của bạn còn 1 điểm", U2(1, -16, 0, 18), U2(0, 8, 0, 45), rgb(147, 197, 253), Enum.Font.GothamMedium, 11, { TextXAlignment = Enum.TextXAlignment.Left })
UI.mapNavBtn = mkButton(UI.hudCard, "Map", rgb(37, 99, 235), rgb(255, 255, 255), U2(0.5, -12, 0, 24), U2(0, 8, 0, 70), 11, 6)
UI.cancelNavBtn = mkButton(UI.hudCard, "Thoát", rgb(220, 38, 38), rgb(255, 255, 255), U2(0.5, -12, 0, 24), U2(0.5, 4, 0, 70), 11, 6)

local function syncHudCancelButtonText()
	if not UI.cancelNavBtn then return end
	if activeNav.fromMapPopupGuide then
		UI.cancelNavBtn.Text = "Hủy"
	else
		UI.cancelNavBtn.Text = "Thoát"
	end
end

local function formatRemainingPointsText(remCount)
	if remCount <= 0 then
		return "Địa điểm của bạn còn 1 điểm"
	end
	return string.format("Còn %d điểm nữa mới tới", remCount)
end

local function exitPreviewMode()
	clearConns(S.mapPopupConns)
	if activeNav.previewing then
		activeNav.previewing = false
		activeNav.isFreeMap = false
		UI.previewCard.Visible = false
		UI.zoomBox.Visible = false
		UI.mapLocPopup.Visible = false
		clearPreviewVisuals()
		lockCharacterForPreview(false)
	else
		UI.zoomBox.Visible = false
		UI.mapLocPopup.Visible = false
		clearPreviewVisuals()
		restoreCameraAndCharacterControl()
	end
	if refreshTopMapButtonVisibility then
		refreshTopMapButtonVisibility()
	end
end

stopNavigation = function(completedName)
	exitPreviewMode()
	activeNav.active = false
	activeNav.loading = false
	activeNav.lockedLaneId = ""
	activeNav.lockedLaneIndex = 0
	activeNav.routeNodes = {}
	activeNav.visitedPoints = {}
	activeNav.currentIdx = 1
	activeNav.lastMarkerIdx = -1
	activeNav.resuming = false
	activeNav.fromMapPopupGuide = false
	refreshLoadingOverlay()
	UI.hudCard.Visible = false
	setArrow3DVisible(false)
	setEspSticksVisible(false)
	clearPointDots()
	clearPreviewVisuals()
	V.activeCircle.CFrame = HIDE_CF * CFrame.Angles(0, 0, math.rad(90))
	if refreshTopMapButtonVisibility then
		refreshTopMapButtonVisibility()
	end
	if completedName and not S.destroyed then
		notify("Arrived", "Reached " .. completedName, "success")
	end
end

trackConn(UI.cancelNavBtn.MouseButton1Click:Connect(function()
	local isCancel = activeNav.fromMapPopupGuide
	stopNavigation(nil)
	notify("Navigation", isCancel and "Đã hủy chỉ đường" or "Đã thoát dẫn đường", "warn")
end))

trackConn(UI.cancelPreviewBtn.MouseButton1Click:Connect(function()
	stopNavigation(nil)
	notify("Map", "Đã thoát xem đường", "warn")
end))

trackConn(player.CharacterAdded:Connect(function(char)
	task.defer(function()
		if S.destroyed then return end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and not activeNav.previewing then
			hum.AutoRotate = true
		end
	end)
end))

-- ==================== ROUTING (NHANH NHẤT: ÍT ĐIỂM + KHOẢNG CÁCH GẦN TẤT CẢ ĐIỂM) ====================
local function computeNodeProximityPenalty(nodePos, allNodes, selfIdx)
	local sumDist = 0
	local count = 0
	for j = 1, #allNodes do
		if j ~= selfIdx then
			local d = flatDist(nodePos, allNodes[j].pos)
			if d <= LANE_MAX_GAP_STUDS * 2 then
				sumDist = sumDist + d
				count = count + 1
			end
		end
	end
	if count == 0 then
		return 0
	end
	return (sumDist / count) * PROXIMITY_WEIGHT
end

local function computeLaneRoute(originPos, destPos, visited)
	local maxGap = LANE_MAX_GAP_STUDS
	local maxGapSq = maxGap * maxGap

	if flatDist(originPos, destPos) <= maxGap then
		return { { pos = destPos, laneId = "", laneIndex = 0 } }, "", 0
	end

	local nodes = {}
	for laneIdx, lane in ipairs(S.lanes) do
		for _, pt in ipairs(lane.points) do
			table.insert(nodes, { pos = pt, laneId = lane.docId, laneIndex = laneIdx })
		end
	end
	local n = #nodes
	if n == 0 then
		return nil, "No route points within 50m of destination"
	end

	local pen = {}
	local visitedList = visited or {}
	for i = 1, n do
		local p = computeNodeProximityPenalty(nodes[i].pos, nodes, i)
		for _, vp in ipairs(visitedList) do
			if flatDist(nodes[i].pos, vp) <= POINT_REACH_RADIUS_STUDS + POINT_UNLOCK_HYSTERESIS_STUDS then
				p = p + 40
				break
			end
		end
		pen[i] = p
	end

	local dist, hops, prev, done = {}, {}, {}, {}
	local anyStart = false
	for i = 1, n do
		local d = flatDist(originPos, nodes[i].pos)
		if d <= maxGap then
			dist[i] = d + POINT_HOP_PENALTY_STUDS + pen[i]
			hops[i] = 1
			anyStart = true
		else
			dist[i] = math.huge
			hops[i] = math.huge
		end
		prev[i] = 0
	end
	if not anyStart then
		return nil, "You are more than 50m away from any route point"
	end

	local bestEnd, bestTotal = 0, math.huge
	for _ = 1, n do
		local u, ud = 0, math.huge
		for i = 1, n do
			if not done[i] and dist[i] < ud then
				u, ud = i, dist[i]
			end
		end
		if u == 0 or ud >= bestTotal then
			break
		end
		done[u] = true
		local up = nodes[u].pos

		local dd = flatDist(up, destPos)
		if dd <= maxGap and ud + dd < bestTotal then
			bestTotal, bestEnd = ud + dd, u
		end

		for v = 1, n do
			if not done[v] then
				local vp = nodes[v].pos
				local dx, dz = vp.X - up.X, vp.Z - up.Z
				local d2 = dx * dx + dz * dz
				if d2 <= maxGapSq then
					local edgeDist = math.sqrt(d2)
					local hopWeight = POINT_HOP_PENALTY_STUDS * (1 + (hops[u] or 1) * 0.08)
					local w = edgeDist + hopWeight + pen[v]
					if nodes[v].laneIndex ~= nodes[u].laneIndex then
						w = w * 1.15 + 2
					end
					if ud + w < dist[v] then
						dist[v], prev[v], hops[v] = ud + w, u, (hops[u] or 1) + 1
					end
				end
			end
		end
	end

	if bestEnd == 0 then
		return nil, "Route gap exceeds 50m, cannot reach destination"
	end

	local chain, cur = {}, bestEnd
	while cur ~= 0 do
		table.insert(chain, 1, cur)
		cur = prev[cur]
	end

	local route = {}
	for k, idx in ipairs(chain) do
		local nd = nodes[idx]
		local lastKept = route[#route]
		if not lastKept or k == #chain or flatDist(lastKept.pos, nd.pos) >= MIN_POINT_SPACING_STUDS then
			table.insert(route, { pos = nd.pos, laneId = nd.laneId, laneIndex = nd.laneIndex })
		end
	end
	local last = route[#route]
	if flatDist(last.pos, destPos) > 2.0 then
		table.insert(route, { pos = destPos, laneId = last.laneId, laneIndex = last.laneIndex })
	end
	return route, route[1].laneId, route[1].laneIndex
end

local function distanceToSegmentXZ(pos, a, b)
	local ax, az, bx, bz, px, pz = a.X, a.Z, b.X, b.Z, pos.X, pos.Z
	local dx, dz = bx - ax, bz - az
	local lenSq = dx * dx + dz * dz
	if lenSq < 1e-4 then
		return math.sqrt((px - ax) ^ 2 + (pz - az) ^ 2)
	end
	local t = math.clamp(((px - ax) * dx + (pz - az) * dz) / lenSq, 0, 1)
	return math.sqrt((px - (ax + t * dx)) ^ 2 + (pz - (az + t * dz)) ^ 2)
end

local function isPlayerOffLockedRoute(pos)
	local nodes = activeNav.routeNodes
	if #nodes == 0 then return false end
	local idx = math.clamp(activeNav.currentIdx, 1, #nodes)
	local targetPt = nodes[idx].pos
	local prevPt = (idx > 1) and nodes[idx - 1].pos or pos
	local segDist = distanceToSegmentXZ(pos, prevPt, targetPt)
	local ptDist = flatDist(pos, targetPt)
	return math.min(segDist, ptDist) > OFF_ROUTE_RECOMPUTE_STUDS
end

local function isPointPassedOrReached(playerPos, curPt, nextPt)
	local reachRadius = POINT_REACH_RADIUS_STUDS * 1.85
	local distToCur = flatDist(playerPos, curPt)
	if distToCur <= reachRadius then
		return true
	end
	if not nextPt then
		return false
	end

	local segVec = Vector3.new(nextPt.X - curPt.X, 0, nextPt.Z - curPt.Z)
	local segLen = segVec.Magnitude
	if segLen < 0.5 then
		return false
	end
	local segDir = segVec / segLen
	local relFromCur = Vector3.new(playerPos.X - curPt.X, 0, playerPos.Z - curPt.Z)
	local along = relFromCur:Dot(segDir)
	local perpDist = math.abs(relFromCur.X * (-segDir.Z) + relFromCur.Z * segDir.X)

	if along >= -1.5 and perpDist <= reachRadius * 1.15 then
		return true
	end

	local distToNext = flatDist(playerPos, nextPt)
	if distToCur <= reachRadius * 1.35 and distToNext < segLen then
		return true
	end

	return false
end

local function getRoutePositions(nodes)
	local list = {}
	for _, n in ipairs(nodes) do
		table.insert(list, n.pos)
	end
	return list
end

local function computeTotalRouteMetersViaPoints(playerPos)
	local nodes = activeNav.routeNodes
	if #nodes == 0 then
		return flatDist(playerPos, activeNav.destPos) * STUDS_TO_METERS
	end
	local startIdx = math.clamp(activeNav.currentIdx, 1, #nodes)
	local totalStuds = flatDist(playerPos, nodes[startIdx].pos)
	for i = startIdx, #nodes - 1 do
		totalStuds = totalStuds + flatDist(nodes[i].pos, nodes[i + 1].pos)
	end
	return totalStuds * STUDS_TO_METERS
end

local function beginMapCamera(focusPos, height)
	local cam = workspace.CurrentCamera
	if cam then
		if cam.CameraType ~= Enum.CameraType.Scriptable then
			previewCamState.savedCamType = cam.CameraType
		end
		cam.CameraType = Enum.CameraType.Scriptable
	end
	previewCamState.focusPos = focusPos
	previewCamState.height = math.clamp(height, MIN_PREVIEW_HEIGHT, MAX_PREVIEW_HEIGHT)
	lockCharacterForPreview(true)
	UI.zoomBox.Visible = true
end

local function setMapCard(info, startText, cancelText, showRoutePoints)
	UI.previewInfoLbl.Text = info
	UI.startNavGoBtn.Visible = startText ~= nil
	if startText then
		UI.startNavGoBtn.Text = startText
	end
	UI.startPointBtn.Visible = not not showRoutePoints
	UI.endPointBtn.Visible = not not showRoutePoints
	UI.cancelPreviewBtn.Text = cancelText
	UI.cancelPreviewBtn.Size = startText and U2(0.42, -10, 0, 34) or U2(1, -16, 0, 34)
	UI.cancelPreviewBtn.Position = startText and U2(0.58, 2, 0, 88) or U2(0, 8, 0, 88)
	UI.previewCard.Visible = true
end

local function beginActiveGuidanceAfterPreview()
	local resuming = activeNav.resuming
	exitPreviewMode()
	activeNav.active = true
	activeNav.resuming = false
	if not resuming then
		activeNav.currentIdx = 1
	end
	activeNav.lastMarkerIdx = -1
	syncHudCancelButtonText()
	UI.hudDestTitle.Text = "Dest: " .. activeNav.destName
	UI.hudCard.Visible = true
	refreshTopMapButtonVisibility()
	rebuildPointDots(getRoutePositions(activeNav.routeNodes), activeNav.currentIdx, true)
	notify(resuming and "Resume" or "Start", "Guiding to " .. activeNav.destName, "success")
end

startDirectGuidance = function(destName, pos, fromMapPopup)
	stopNavigation(nil)
	local cleanName = normalizeLocationName(destName)
	local rootNow = getRootPart()
	activeNav.active = true
	activeNav.loading = true
	activeNav.fromMapPopupGuide = not not fromMapPopup
	activeNav.destName = cleanName
	activeNav.destPos = pos
	activeNav.originPos = rootNow and rootNow.Position or pos
	activeNav.routeNodes = { { pos = pos, laneId = "", laneIndex = 0 } }
	activeNav.lastRecomputeClock = os.clock()
	syncHudCancelButtonText()
	refreshLoadingOverlay()
	refreshTopMapButtonVisibility()

	task.spawn(function()
		task.wait(0.15)
		if not activeNav.active or S.destroyed then return end
		local root = getRootPart()
		local origin = root and root.Position or pos
		activeNav.originPos = origin
		local nodes, laneId, laneIdx = computeLaneRoute(origin, pos, activeNav.visitedPoints)
		activeNav.loading = false
		refreshLoadingOverlay()
		if not nodes then
			stopNavigation(nil)
			notify("Route Error", tostring(laneId), "error")
			return
		end
		activeNav.routeNodes = nodes
		activeNav.lockedLaneId = laneId
		activeNav.lockedLaneIndex = laneIdx
		activeNav.currentIdx = 1
		activeNav.lastMarkerIdx = -1
		syncHudCancelButtonText()
		UI.hudDestTitle.Text = "Dest: " .. cleanName
		UI.hudCard.Visible = true
		refreshTopMapButtonVisibility()
		rebuildPointDots(getRoutePositions(activeNav.routeNodes), 1, true)
		notify("Start", "Guiding to " .. cleanName, "success")
	end)
end

trackConn(UI.startNavGoBtn.MouseButton1Click:Connect(function()
	if activeNav.previewing then
		beginActiveGuidanceAfterPreview()
	end
end))

local function openMapViewDuringNav()
	if activeNav.active then
		notify("Chỉ dẫn", "Đang chỉ dẫn, hãy tắt lịch trình chỉ dẫn trước", "warn")
		return
	end
	if activeNav.previewing or activeNav.loading then return end
end
trackConn(UI.mapNavBtn.MouseButton1Click:Connect(openMapViewDuringNav))

local function openFreeMap()
	if isViewingRouteLocked() then
		notify("Đang xem đường", "Không thể mở bản đồ địa điểm khác khi đang xem đường.", "warn")
		return
	end
	if activeNav.active then
		notify("Chỉ dẫn", "Đang chỉ dẫn, hãy tắt lịch trình chỉ dẫn trước khi mở Maps", "warn")
		return
	end
	stopNavigation(nil)
	local root = getRootPart()
	local origin = root and root.Position or VEC3_ZERO
	activeNav.originPos = origin
	activeNav.previewing = true
	activeNav.resuming = false
	activeNav.fromMapPopupGuide = false
	activeNav.isFreeMap = true
	refreshTopMapButtonVisibility()
	clearPointDots()
	buildPreviewLines(origin, {})
	buildMapModeMarkers(origin, nil, true)
	beginMapCamera(origin, 220)
	setMapCard(
		string.format("Map: %d locations\nTap any location to guide/preview/teleport", #S.locs),
		nil,
		"Thoát",
		false
	)
end

openMapPreviewForLocation = function(destName, pos)
	if isViewingRouteLocked() then
		notify("Đang xem đường", "Không thể chọn địa điểm khác khi đang xem đường.", "warn")
		return
	end
	if activeNav.active then
		notify("Chỉ dẫn", "Đang chỉ dẫn, hãy tắt lịch trình chỉ dẫn trước khi mở bản đồ", "warn")
		return
	end
	stopNavigation(nil)
	local cleanName = normalizeLocationName(destName)
	local rootNow = getRootPart()
	activeNav.active = true
	activeNav.loading = true
	activeNav.fromMapPopupGuide = false
	activeNav.destName = cleanName
	activeNav.destPos = pos
	activeNav.originPos = rootNow and rootNow.Position or pos
	activeNav.routeNodes = { { pos = pos, laneId = "", laneIndex = 0 } }
	activeNav.lastRecomputeClock = os.clock()
	refreshLoadingOverlay()
	refreshTopMapButtonVisibility()

	task.spawn(function()
		task.wait(0.2)
		if not activeNav.active or S.destroyed then return end
		local root = getRootPart()
		local origin = root and root.Position or pos
		activeNav.originPos = origin
		local nodes, laneId, laneIdx = computeLaneRoute(origin, pos, activeNav.visitedPoints)
		if not nodes then
			stopNavigation(nil)
			notify("Route Error", tostring(laneId), "error")
			return
		end
		activeNav.routeNodes = nodes
		activeNav.lockedLaneId = laneId
		activeNav.lockedLaneIndex = laneIdx
		activeNav.currentIdx = 1
		activeNav.lastRecomputeClock = os.clock()

		activeNav.loading = false
		refreshLoadingOverlay()

		activeNav.active = false
		activeNav.previewing = true
		activeNav.resuming = false
		activeNav.isFreeMap = false
		refreshTopMapButtonVisibility()

		local pts = getRoutePositions(activeNav.routeNodes)
		rebuildPointDots(pts, 1, true)
		buildPreviewLines(origin, pts)
		buildMapModeMarkers(origin, pos, false)

		beginMapCamera(
			Vector3.new((origin.X + pos.X) * 0.5, math.max(origin.Y, pos.Y), (origin.Z + pos.Z) * 0.5),
			math.clamp(flatDist(origin, pos) * 1.15 + 75, MIN_PREVIEW_HEIGHT, MAX_PREVIEW_HEIGHT)
		)
		setMapCard(
			string.format("Preview: %s (%.1fm | %d pts)\nĐang xem đường (khóa địa điểm khác)", cleanName, computeTotalRouteMetersViaPoints(origin), #pts),
			"Start",
			"Thoát",
			true
		)
	end)
end

-- ==================== MAIN UI ====================
UI.mainGui = createScreenGuiSafe("LieoV_BDV2_UI", 120)
UI.floatGui = createScreenGuiSafe("LieoV_BDV2_FloatGui", 135)

UI.mainFrame = new("Frame", {
	Name = "MainFrame",
	Size = U2(0, 480, 0, 340),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = U2(0.5, 0, 0.5, 0),
	BackgroundColor3 = rgb(18, 22, 30),
	BorderSizePixel = 0,
	Active = true,
	Visible = true,
}, UI.mainGui)
round(UI.mainFrame, 12)
new("UIStroke", { Color = rgb(56, 189, 248), Thickness = 1 }, UI.mainFrame)
UI.mainScale = applyResponsiveScale(UI.mainFrame, 480, 340)

UI.floatBtn = new("TextButton", {
	Name = "FloatOpenCircle",
	Size = U2(0, 50, 0, 50),
	Position = U2(0, 20, 0.35, 0),
	BackgroundColor3 = rgb(37, 99, 235),
	Text = "L",
	TextColor3 = rgb(255, 255, 255),
	Font = Enum.Font.GothamBold,
	TextSize = 18,
	Visible = false,
	AutoButtonColor = false,
	BorderSizePixel = 0,
}, UI.floatGui)
round(UI.floatBtn, 99)

-- Nút MAPS ở góc trên bên phải màn hình, ẩn khi chỉ đường hoặc xem bản đồ
UI.quickRightMapBtn = new("TextButton", {
	Name = "QuickTopRightMapBtn",
	Size = U2(0, 62, 0, 34),
	AnchorPoint = Vector2.new(1, 0),
	Position = U2(1, -14, 0, 14),
	BackgroundColor3 = rgb(29, 78, 216),
	Text = "MAPS",
	TextColor3 = rgb(255, 255, 255),
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	BorderSizePixel = 0,
	Active = true,
	AutoButtonColor = true,
	Visible = true,
	ZIndex = 30,
}, UI.floatGui)
round(UI.quickRightMapBtn, 10)
new("UIStroke", { Color = rgb(125, 211, 252), Thickness = 1.5 }, UI.quickRightMapBtn)

refreshTopMapButtonVisibility = function()
	if S.destroyed or not UI.quickRightMapBtn then return end
	local blocked = activeNav.active or activeNav.previewing or activeNav.loading or isViewingRouteLocked()
	UI.quickRightMapBtn.Visible = not blocked
	UI.quickRightMapBtn.Active = not blocked
end

local function hideMainUI()
	UI.mainFrame.Visible = false
	UI.sideWindow.Visible = false
	UI.floatBtn.Visible = true
end

showMainUI = function()
	UI.floatBtn.Visible = false
	UI.mainGui.Enabled = true
	UI.mainFrame.Visible = true
	UI.mainFrame.Position = U2(0.5, 0, 0.5, 0)
end

trackConn(UI.quickRightMapBtn.MouseButton1Click:Connect(function()
	if activeNav.active or activeNav.previewing or activeNav.loading or isViewingRouteLocked() then
		refreshTopMapButtonVisibility()
		return
	end
	hideMainUI()
	openFreeMap()
end))

do
	local dragging, dragInput, wasDragged = false, nil, false
	local dragStart, startPos = VEC2_ZERO, U2()

	trackConn(UI.floatBtn.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, dragInput, wasDragged = true, input, false
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = UI.floatBtn.Position
		end
	end))
	trackConn(UserInputService.InputChanged:Connect(function(input)
		if not dragging then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input == dragInput then
			local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
			if delta.Magnitude > 8 then
				wasDragged = true
			end
			if wasDragged then
				UI.floatBtn.Position = U2(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
			end
		end
	end))
	trackConn(UserInputService.InputEnded:Connect(function(input)
		if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
			if dragging and not wasDragged then
				showMainUI()
			end
			dragging, dragInput = false, nil
		end
	end))
end

-- Khung tạo khu (kéo thả được, chỉ hiện cho Admin) + nút chỉnh tốc độ TPWalk + Auto >=20m
UI.laneCreatorFrame = new("Frame", {
	Name = "LaneCreatorDraggableFrame",
	Size = U2(0, 198, 0, 248),
	Position = U2(0, 20, 0.40, 0),
	BackgroundColor3 = rgb(18, 24, 36),
	BorderSizePixel = 0,
	Visible = false,
}, UI.floatGui)
round(UI.laneCreatorFrame, 10)
new("UIStroke", { Color = rgb(56, 189, 248), Thickness = 1 }, UI.laneCreatorFrame)
UI.laneCreatorDragBar = mkLabel(UI.laneCreatorFrame, "Khu (0 pts)", U2(1, -44, 0, 22), U2(0, 8, 0, 2), rgb(147, 197, 253), Enum.Font.GothamBold, 11, {
	TextXAlignment = Enum.TextXAlignment.Left,
})
makeDraggable(UI.laneCreatorFrame, UI.laneCreatorDragBar)
UI.closeLaneCreatorBtn = mkButton(UI.laneCreatorFrame, "X", rgb(220, 38, 38), rgb(255, 255, 255), U2(0, 24, 0, 20), U2(1, -28, 0, 3), 11, 5)

UI.laneMeterReadout = mkLabel(UI.laneCreatorFrame, "0.0m | Sẵn sàng", U2(1, -16, 0, 24), U2(0, 8, 0, 24), rgb(250, 204, 21), Enum.Font.Code, 10, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(12, 17, 27),
	TextWrapped = true,
})
round(UI.laneMeterReadout, 6)

UI.laneSpeedBar = new("Frame", {
	Size = U2(1, -16, 0, 26),
	Position = U2(0, 8, 0, 52),
	BackgroundColor3 = rgb(12, 17, 27),
	BorderSizePixel = 0,
}, UI.laneCreatorFrame)
round(UI.laneSpeedBar, 6)
UI.laneSpeedMinusBtn = mkButton(UI.laneSpeedBar, "-", rgb(51, 65, 85), rgb(255, 255, 255), U2(0, 28, 1, -4), U2(0, 2, 0, 2), 13, 5)
UI.laneSpeedLbl = mkLabel(UI.laneSpeedBar, "Speed: 45", U2(1, -64, 1, 0), U2(0, 32, 0, 0), rgb(125, 211, 252), Enum.Font.GothamBold, 10)
UI.laneSpeedPlusBtn = mkButton(UI.laneSpeedBar, "+", rgb(37, 99, 235), rgb(255, 255, 255), U2(0, 28, 1, -4), U2(1, -30, 0, 2), 13, 5)

UI.autoPointToggleBtn = mkButton(UI.laneCreatorFrame, "Auto 20m: OFF", rgb(51, 65, 85), rgb(226, 232, 240), U2(1, -16, 0, 28), U2(0, 8, 0, 82), 11, 6)
UI.createPointBtn = mkButton(UI.laneCreatorFrame, "Add Point", rgb(34, 197, 94), rgb(10, 15, 10), U2(1, -16, 0, 30), U2(0, 8, 0, 114), 12, 7)
UI.undoPointBtn = mkButton(UI.laneCreatorFrame, "Undo", rgb(234, 179, 8), rgb(20, 20, 20), U2(1, -16, 0, 28), U2(0, 8, 0, 148), 12, 7)
UI.finishLaneBtn = mkButton(UI.laneCreatorFrame, "Save Zone", rgb(37, 99, 235), rgb(255, 255, 255), U2(1, -16, 0, 32), U2(0, 8, 0, 180), 12, 7)

-- Khung tạo Khu vực (Region) + nút chỉnh tốc độ TPWalk
UI.regionCreatorFrame = new("Frame", {
	Name = "RegionCreatorDraggableFrame",
	Size = U2(0, 214, 0, 244),
	Position = U2(0, 20, 0.38, 0),
	BackgroundColor3 = rgb(18, 24, 36),
	BorderSizePixel = 0,
	Visible = false,
}, UI.floatGui)
round(UI.regionCreatorFrame, 10)
new("UIStroke", { Color = rgb(168, 85, 247), Thickness = 1.2 }, UI.regionCreatorFrame)
UI.regionCreatorDragBar = mkLabel(UI.regionCreatorFrame, "Tạo Khu Vực", U2(1, -44, 0, 22), U2(0, 8, 0, 2), rgb(216, 180, 254), Enum.Font.GothamBold, 11, {
	TextXAlignment = Enum.TextXAlignment.Left,
})
makeDraggable(UI.regionCreatorFrame, UI.regionCreatorDragBar)
UI.closeRegionCreatorBtn = mkButton(UI.regionCreatorFrame, "X", rgb(220, 38, 38), rgb(255, 255, 255), U2(0, 24, 0, 20), U2(1, -28, 0, 3), 11, 5)

UI.regionPtsStatusLbl = mkLabel(UI.regionCreatorFrame, "Điểm 1: Chưa đặt | Điểm 2: Chưa đặt", U2(1, -16, 0, 24), U2(0, 8, 0, 25), rgb(147, 197, 253), Enum.Font.Code, 10, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(12, 17, 27),
	TextWrapped = true,
})
round(UI.regionPtsStatusLbl, 6)

UI.regSpeedBar = new("Frame", {
	Size = U2(1, -16, 0, 26),
	Position = U2(0, 8, 0, 52),
	BackgroundColor3 = rgb(12, 17, 27),
	BorderSizePixel = 0,
}, UI.regionCreatorFrame)
round(UI.regSpeedBar, 6)
UI.regSpeedMinusBtn = mkButton(UI.regSpeedBar, "-", rgb(51, 65, 85), rgb(255, 255, 255), U2(0, 28, 1, -4), U2(0, 2, 0, 2), 13, 5)
UI.regSpeedLbl = mkLabel(UI.regSpeedBar, "Speed: 45", U2(1, -64, 1, 0), U2(0, 32, 0, 0), rgb(216, 180, 254), Enum.Font.GothamBold, 10)
UI.regSpeedPlusBtn = mkButton(UI.regSpeedBar, "+", rgb(147, 51, 234), rgb(255, 255, 255), U2(0, 28, 1, -4), U2(1, -30, 0, 2), 13, 5)

UI.setRegPt1Btn = mkButton(UI.regionCreatorFrame, "Đặt Điểm 1", rgb(37, 99, 235), rgb(255, 255, 255), U2(0.5, -10, 0, 30), U2(0, 8, 0, 82), 11, 6)
UI.setRegPt2Btn = mkButton(UI.regionCreatorFrame, "Đặt Điểm 2", rgb(37, 99, 235), rgb(255, 255, 255), U2(0.5, -10, 0, 30), U2(0.5, 2, 0, 82), 11, 6)

UI.regionContentBox = mkBox(UI.regionCreatorFrame, "Noi dung khu vuc...", U2(1, -16, 0, 32), U2(0, 8, 0, 118))
new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, UI.regionContentBox)

trackConn(UI.regionContentBox.FocusLost:Connect(function()
	UI.regionContentBox.Text = normalizeLocationName(UI.regionContentBox.Text)
end))

UI.saveRegionBtn = mkButton(UI.regionCreatorFrame, "Lưu Khu Vực", rgb(34, 197, 94), rgb(10, 15, 10), U2(0.58, -10, 0, 32), U2(0, 8, 0, 156), 11, 7)
UI.resetRegionBtn = mkButton(UI.regionCreatorFrame, "Làm lại", rgb(71, 85, 105), rgb(255, 255, 255), U2(0.42, -10, 0, 32), U2(0.58, 2, 0, 156), 11, 7)
UI.closeRegionBottomBtn = mkButton(UI.regionCreatorFrame, "Đóng", rgb(127, 29, 29), rgb(255, 255, 255), U2(1, -16, 0, 28), U2(0, 8, 0, 194), 11, 6)

refreshTpwalkSpeedLabels = function()
	local txt = string.format("Speed: %.0f", S.tpwalkSpeed)
	if UI.laneSpeedLbl then
		UI.laneSpeedLbl.Text = txt
	end
	if UI.regSpeedLbl then
		UI.regSpeedLbl.Text = txt
	end
end
refreshTpwalkSpeedLabels()

trackConn(UI.laneSpeedMinusBtn.MouseButton1Click:Connect(function()
	adjustTpwalkSpeed(-STEP_TPWALK_SPEED)
end))
trackConn(UI.laneSpeedPlusBtn.MouseButton1Click:Connect(function()
	adjustTpwalkSpeed(STEP_TPWALK_SPEED)
end))
trackConn(UI.regSpeedMinusBtn.MouseButton1Click:Connect(function()
	adjustTpwalkSpeed(-STEP_TPWALK_SPEED)
end))
trackConn(UI.regSpeedPlusBtn.MouseButton1Click:Connect(function()
	adjustTpwalkSpeed(STEP_TPWALK_SPEED)
end))

-- Cửa sổ chi tiết địa điểm
UI.sideWindow = new("Frame", {
	Name = "SideDetailWindow",
	Size = U2(0, 226, 0, 276),
	Position = U2(1, -236, 0, 52),
	BackgroundColor3 = rgb(23, 28, 38),
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 20,
	Active = true,
}, UI.mainFrame)
round(UI.sideWindow, 12)
new("UIStroke", { Color = rgb(56, 189, 248), Thickness = 1 }, UI.sideWindow)

UI.sideDragHeader = new("Frame", { Size = U2(1, 0, 0, 34), BackgroundColor3 = rgb(30, 37, 50), BorderSizePixel = 0 }, UI.sideWindow)
round(UI.sideDragHeader, 12)
makeDraggable(UI.sideWindow, UI.sideDragHeader)
UI.sideTitle = mkLabel(UI.sideDragHeader, "Location", U2(1, -16, 1, 0), U2(0, 10, 0, 0), nil, Enum.Font.GothamBold, 13, {
	TextTruncate = Enum.TextTruncate.AtEnd,
	TextXAlignment = Enum.TextXAlignment.Left,
})
UI.sideCoordsLabel = mkLabel(UI.sideWindow, "Địa điểm đã chọn", U2(1, -20, 0, 54), U2(0, 10, 0, 40), rgb(147, 197, 253), Enum.Font.Code, 11, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(15, 18, 25),
	TextWrapped = true,
})
round(UI.sideCoordsLabel, 8)
UI.navActionBtn = mkButton(UI.sideWindow, "Preview Path", rgb(37, 99, 235), rgb(255, 255, 255), U2(1, -20, 0, 32), U2(0, 10, 0, 100), 12, 8)
UI.tpActionBtn = mkButton(UI.sideWindow, "Teleport", rgb(22, 163, 74), rgb(255, 255, 255), U2(1, -20, 0, 32), U2(0, 10, 0, 138), 12, 8)
UI.editLocSideBtn = mkButton(UI.sideWindow, "Edit", rgb(71, 85, 105), rgb(255, 255, 255), U2(0.48, -12, 0, 28), U2(0, 10, 0, 176), 11, 6)
UI.delLocSideBtn = mkButton(UI.sideWindow, "Delete", rgb(220, 38, 38), rgb(255, 255, 255), U2(0.48, -12, 0, 28), U2(0.52, 2, 0, 176), 11, 6)
UI.editLocSideBtn.Visible = false
UI.delLocSideBtn.Visible = false
UI.closeSideBtn = mkButton(UI.sideWindow, "Close", rgb(51, 65, 85), rgb(226, 232, 240), U2(1, -20, 0, 24), U2(0, 10, 1, -30), 11, 6)
trackConn(UI.closeSideBtn.MouseButton1Click:Connect(function()
	UI.sideWindow.Visible = false
end))

-- Top bar
UI.topBar = new("Frame", { Name = "TopBar", Size = U2(1, 0, 0, 42), BackgroundColor3 = rgb(27, 33, 45), BorderSizePixel = 0 }, UI.mainFrame)
round(UI.topBar, 12)
makeDraggable(UI.mainFrame, UI.topBar)

UI.statusDot = new("Frame", { Name = "DbStatusDot", Size = U2(0, 10, 0, 10), Position = U2(0, 10, 0.5, -5), BackgroundColor3 = rgb(239, 68, 68), BorderSizePixel = 0 }, UI.topBar)
round(UI.statusDot, 99)

local function setUiStatusDot(state)
	if state == "ok" then
		UI.statusDot.BackgroundColor3 = rgb(34, 197, 94)
	elseif state == "error" then
		UI.statusDot.BackgroundColor3 = rgb(234, 179, 8)
	else
		UI.statusDot.BackgroundColor3 = rgb(239, 68, 68)
	end
end

UI.titleText = mkLabel(UI.topBar, "LieoV BDV2", U2(0, 110, 1, 0), U2(0, 26, 0, 0), nil, Enum.Font.GothamBold, 13, {
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
})
UI.versionBadge = mkLabel(UI.topBar, "v2.7", U2(0, 42, 0, 22), U2(0, 140, 0.5, -11), nil, Enum.Font.GothamBold, 11, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(37, 99, 235),
})
round(UI.versionBadge, 6)

UI.hideUiBtn = mkButton(UI.topBar, "-", rgb(71, 85, 105), rgb(255, 255, 255), U2(0, 24, 0, 24), U2(1, -252, 0.5, -12), 14, 6)
trackConn(UI.hideUiBtn.MouseButton1Click:Connect(hideMainUI))

UI.tabBox = new("Frame", {
	Name = "TabContainerFrame",
	Size = U2(0, 224, 0, 30),
	Position = U2(1, -226, 0.5, -15),
	BackgroundColor3 = rgb(16, 20, 28),
	BorderSizePixel = 0,
}, UI.topBar)
round(UI.tabBox, 8)
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Center,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 4),
}, UI.tabBox)

local function makeTabButton(text, width, order)
	local b = mkButton(UI.tabBox, text, rgb(30, 38, 52), rgb(203, 213, 225), U2(0, width, 0, 24), nil, 11, 6)
	b.LayoutOrder = order
	return b
end
UI.tabLocationsBtn = makeTabButton("Locs", 52, 1)
UI.tabCoordsBtn = makeTabButton("Create", 52, 2)
UI.tabLanesBtn = makeTabButton("Zones", 52, 3)
UI.tabSettingBtn = makeTabButton("Set", 50, 4)
UI.tabCoordsBtn.Visible = false
UI.tabLanesBtn.Visible = false

UI.contentArea = new("Frame", { Size = U2(1, -20, 1, -52), Position = U2(0, 10, 0, 46), BackgroundTransparency = 1 }, UI.mainFrame)

-- ==================== TAB 1: LOCATIONS ====================
UI.pageLocations = new("Frame", { Size = U2(1, 0, 1, 0), BackgroundTransparency = 1 }, UI.contentArea)
UI.navBarRow = new("Frame", { Size = U2(1, 0, 0, 28), BackgroundTransparency = 1 }, UI.pageLocations)
UI.backTabBtn = mkButton(UI.navBarRow, "< Back", rgb(51, 65, 85), rgb(255, 255, 255), U2(0, 56, 1, 0), nil, 11, 6)
UI.backTabBtn.Visible = false
UI.breadcrumbLabel = mkLabel(UI.navBarRow, "Home", U2(1, -126, 1, 0), U2(0, 62, 0, 0), rgb(147, 197, 253), Enum.Font.GothamBold, 11, {
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
})
UI.addSubTabBtn = mkButton(UI.navBarRow, "+ Group", rgb(37, 99, 235), rgb(255, 255, 255), U2(0, 60, 1, 0), U2(1, -60, 0, 0), 11, 6)
UI.addSubTabBtn.Visible = false

UI.searchBox = mkBox(UI.pageLocations, "Search places...", U2(1, -82, 0, 28), U2(0, 0, 0, 32))
UI.openMapBtn = mkButton(UI.pageLocations, "Map", rgb(37, 99, 235), rgb(255, 255, 255), U2(0, 76, 0, 28), U2(1, -76, 0, 32), 11, 6)
new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, UI.searchBox)

UI.locScroll = new("ScrollingFrame", {
	Size = U2(1, 0, 1, -66),
	Position = U2(0, 0, 0, 66),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 4,
	CanvasSize = U2(0, 0, 0, 0),
}, UI.pageLocations)
UI.locGrid = new("UIGridLayout", {
	CellSize = U2(0, 222, 0, 72),
	CellPadding = U2(0, 8, 0, 8),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, UI.locScroll)
trackConn(UI.locGrid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
	UI.locScroll.CanvasSize = U2(0, 0, 0, UI.locGrid.AbsoluteContentSize.Y + 12)
end))

UI.tabModal = new("Frame", {
	Size = U2(1, 0, 0, 108),
	Position = U2(0, 0, 0, 64),
	BackgroundColor3 = rgb(24, 30, 42),
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 10,
	Active = true,
}, UI.pageLocations)
round(UI.tabModal, 8)
new("UIStroke", { Color = rgb(56, 189, 248), Thickness = 1 }, UI.tabModal)
UI.tabIdInputBox = mkBox(UI.tabModal, "Group Code", U2(1, -16, 0, 28), U2(0, 8, 0, 8), rgb(147, 197, 253), Enum.Font.Code)
UI.tabNameInputBox = mkBox(UI.tabModal, "Group Name", U2(1, -16, 0, 28), U2(0, 8, 0, 40))
UI.saveTabModalBtn = mkButton(UI.tabModal, "Save", rgb(34, 197, 94), rgb(10, 15, 10), U2(0.5, -12, 0, 26), U2(0, 8, 0, 74), 11, 6)
UI.cancelTabModalBtn = mkButton(UI.tabModal, "Cancel", rgb(71, 85, 105), rgb(255, 255, 255), U2(0.5, -12, 0, 26), U2(0.5, 4, 0, 74), 11, 6)

trackConn(UI.tabIdInputBox:GetPropertyChangedSignal("Text"):Connect(function()
	local clean = sanitizeTabId(UI.tabIdInputBox.Text)
	if UI.tabIdInputBox.Text ~= clean then
		UI.tabIdInputBox.Text = clean
		return
	end
end))
trackConn(UI.tabNameInputBox.FocusLost:Connect(function()
	UI.tabNameInputBox.Text = normalizeLocationName(UI.tabNameInputBox.Text)
end))

-- ==================== TAB 2: CREATE / EDIT (ADMIN ONLY) ====================
UI.pageCoords = new("ScrollingFrame", {
	Size = U2(1, 0, 1, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 4,
	CanvasSize = U2(0, 0, 0, 550),
	Visible = false,
}, UI.contentArea)

UI.coordInfoLabel = mkLabel(UI.pageCoords, "0.00, 0.00, 0.00", U2(0.64, -4, 0, 30), nil, rgb(147, 197, 253), Enum.Font.Code, 12, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(26, 32, 44),
})
round(UI.coordInfoLabel, 8)
UI.copyCoordBtn = mkButton(UI.pageCoords, "Copy Coords", rgb(37, 99, 235), rgb(255, 255, 255), U2(0.36, -4, 0, 30), U2(0.64, 4, 0, 0), 12, 8)

UI.adminFormFrame = new("Frame", { Size = U2(1, 0, 0, 276), Position = U2(0, 0, 0, 36), BackgroundColor3 = rgb(24, 29, 40), BorderSizePixel = 0 }, UI.pageCoords)
round(UI.adminFormFrame, 8)
UI.formHeaderLbl = mkLabel(UI.adminFormFrame, "Place Editor", U2(1, -16, 0, 20), U2(0, 8, 0, 6), nil, Enum.Font.GothamBold, 12, { TextXAlignment = Enum.TextXAlignment.Left })
UI.inputLocName = mkBox(UI.adminFormFrame, "Place Name (auto no-accent)", U2(1, -16, 0, 26), U2(0, 8, 0, 28))
UI.inputLocCoord = mkBox(UI.adminFormFrame, "Coords X, Y, Z", U2(1, -16, 0, 26), U2(0, 8, 0, 58), nil, Enum.Font.Code)
UI.inputLocTabId = mkBox(UI.adminFormFrame, "Group Code (optional)", U2(1, -16, 0, 26), U2(0, 8, 0, 88), rgb(147, 197, 253), Enum.Font.Code)

trackConn(UI.inputLocName.FocusLost:Connect(function()
	UI.inputLocName.Text = normalizeLocationName(UI.inputLocName.Text)
end))

UI.sizePickerRow = new("Frame", { Size = U2(1, -16, 0, 26), Position = U2(0, 8, 0, 118), BackgroundColor3 = rgb(15, 18, 25), BorderSizePixel = 0 }, UI.adminFormFrame)
round(UI.sizePickerRow, 6)
UI.sizeButtons = {}

local function setSelectedMarkerSize(key)
	S.selectedMarkerSize = normalizeMarkerSizeKey(key)
	for k, btn in pairs(UI.sizeButtons) do
		local active = (k == S.selectedMarkerSize)
		btn.BackgroundColor3 = active and rgb(37, 99, 235) or rgb(30, 38, 52)
		btn.TextColor3 = active and rgb(255, 255, 255) or rgb(148, 163, 184)
	end
end

for idx, sKey in ipairs({ "tiny", "small", "large", "xlarge" }) do
	local b = mkButton(UI.sizePickerRow, MARKER_SIZE_CONFIG[sKey].label, rgb(30, 38, 52), rgb(148, 163, 184), U2(0.25, -3, 1, -4), U2((idx - 1) * 0.25, 2, 0, 2), 10, 5)
	UI.sizeButtons[sKey] = b
	trackConn(b.MouseButton1Click:Connect(function()
		setSelectedMarkerSize(sKey)
	end))
end
setSelectedMarkerSize("small")

UI.quickTabsScroll = new("ScrollingFrame", {
	Size = U2(1, -16, 0, 30),
	Position = U2(0, 8, 0, 148),
	BackgroundColor3 = rgb(15, 18, 25),
	BorderSizePixel = 0,
	ScrollBarThickness = 2,
	CanvasSize = U2(0, 0, 0, 0),
	ScrollingDirection = Enum.ScrollingDirection.X,
}, UI.adminFormFrame)
round(UI.quickTabsScroll, 6)
UI.quickTabsLayout = new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	VerticalAlignment = Enum.VerticalAlignment.Center,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 6),
}, UI.quickTabsScroll)
trackConn(UI.quickTabsLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
	UI.quickTabsScroll.CanvasSize = U2(0, UI.quickTabsLayout.AbsoluteContentSize.X + 12, 0, 0)
end))

UI.secretTabBadge = mkLabel(UI.adminFormFrame, "Target: Home", U2(1, -16, 0, 20), U2(0, 8, 0, 182), rgb(250, 204, 21), Enum.Font.GothamBold, 11, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(30, 41, 59),
})
round(UI.secretTabBadge, 6)
UI.saveLocAdminBtn = mkButton(UI.adminFormFrame, "Save Place", rgb(34, 197, 94), rgb(10, 15, 10), U2(0.65, -10, 0, 30), U2(0, 8, 0, 210), 12, 6)
UI.clearAdminFormBtn = mkButton(UI.adminFormFrame, "Clear", rgb(71, 85, 105), rgb(255, 255, 255), U2(0.35, -10, 0, 30), U2(0.65, 2, 0, 210), 12, 6)

UI.adminConfigFrame = new("Frame", { Size = U2(1, 0, 0, 210), Position = U2(0, 0, 0, 320), BackgroundColor3 = rgb(24, 29, 40), BorderSizePixel = 0 }, UI.pageCoords)
round(UI.adminConfigFrame, 8)
UI.cfgTitleBox = mkBox(UI.adminConfigFrame, "Title", U2(0.65, -10, 0, 26), U2(0, 8, 0, 10))
UI.cfgTitleBox.Text = "LieoV BDV2"
UI.cfgVersionBox = mkBox(UI.adminConfigFrame, "Version", U2(0.35, -10, 0, 26), U2(0.65, 2, 0, 10), rgb(147, 197, 253), Enum.Font.GothamBold)
UI.cfgVersionBox.Text = "v2.7"
UI.cfgLogBox = mkBox(UI.adminConfigFrame, "Changelog...", U2(1, -16, 0, 88), U2(0, 8, 0, 44))
UI.cfgLogBox.MultiLine = true
UI.cfgLogBox.TextWrapped = true
UI.cfgLogBox.TextYAlignment = Enum.TextYAlignment.Top
UI.cfgLogBox.TextXAlignment = Enum.TextXAlignment.Left
UI.saveConfigAdminBtn = mkButton(UI.adminConfigFrame, "Save Title, Version & Log", rgb(37, 99, 235), rgb(255, 255, 255), U2(1, -16, 0, 30), U2(0, 8, 0, 142), 12, 6)

-- ==================== TAB 3: ZONES & KHU VỰC (ADMIN ONLY) ====================
UI.pageLanes = new("ScrollingFrame", {
	Size = U2(1, 0, 1, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 4,
	CanvasSize = U2(0, 0, 0, 680),
	Visible = false,
}, UI.contentArea)

UI.zoneSubTabBar = new("Frame", { Size = U2(1, 0, 0, 28), BackgroundColor3 = rgb(16, 20, 28), BorderSizePixel = 0 }, UI.pageLanes)
round(UI.zoneSubTabBar, 7)
UI.subTabLaneBtn = mkButton(UI.zoneSubTabBar, "Khu đường", rgb(37, 99, 235), rgb(255, 255, 255), U2(0.5, -4, 1, -4), U2(0, 2, 0, 2), 11, 6)
UI.subTabRegionBtn = mkButton(UI.zoneSubTabBar, "Tạo khu vực", rgb(30, 38, 52), rgb(203, 213, 225), U2(0.5, -4, 1, -4), U2(0.5, 2, 0, 2), 11, 6)

UI.laneBuilderBox = new("Frame", { Size = U2(1, 0, 0, 152), Position = U2(0, 0, 0, 34), BackgroundColor3 = rgb(24, 29, 40), BorderSizePixel = 0 }, UI.pageLanes)
round(UI.laneBuilderBox, 8)
UI.toggleLaneUiBtn = mkButton(UI.laneBuilderBox, "Create Zone (TPWalk Fast)", rgb(34, 197, 94), rgb(10, 15, 10), U2(1, -16, 0, 34), U2(0, 8, 0, 8), 13, 8)
UI.laneStatusLbl = mkLabel(UI.laneBuilderBox, "Min 20m gap | Auto 20m available", U2(1, -16, 0, 56), U2(0, 8, 0, 48), rgb(147, 197, 253), Enum.Font.GothamMedium, 11, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(15, 18, 25),
	TextWrapped = true,
})
round(UI.laneStatusLbl, 6)
UI.clearDraftLaneBtn = mkButton(UI.laneBuilderBox, "Reset Draft Points", rgb(71, 85, 105), rgb(255, 255, 255), U2(1, -16, 0, 28), U2(0, 8, 0, 112), 11, 6)

UI.regionTabBox = new("Frame", { Size = U2(1, 0, 0, 152), Position = U2(0, 0, 0, 34), BackgroundColor3 = rgb(24, 29, 40), BorderSizePixel = 0, Visible = false }, UI.pageLanes)
round(UI.regionTabBox, 8)
UI.openRegionCreatorBtn = mkButton(UI.regionTabBox, "Tạo (Ẩn UI + TPWalk)", rgb(147, 51, 234), rgb(255, 255, 255), U2(1, -16, 0, 36), U2(0, 8, 0, 10), 12, 8)
UI.regionInfoBoxLbl = mkLabel(UI.regionTabBox, "Đặt 2 điểm góc tạo vùng chữ nhật mọi độ cao.\nNội dung tự viết hoa chữ đầu & không dấu.", U2(1, -16, 0, 88), U2(0, 8, 0, 54), rgb(216, 180, 254), Enum.Font.GothamMedium, 11, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(15, 18, 25),
	TextWrapped = true,
})
round(UI.regionInfoBoxLbl, 6)

UI.savedLanesList = new("Frame", { Size = U2(1, 0, 0, 40), Position = U2(0, 0, 0, 194), BackgroundTransparency = 1 }, UI.pageLanes)
new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, UI.savedLanesList)

UI.savedRegionsList = new("Frame", { Size = U2(1, 0, 0, 40), Position = U2(0, 0, 0, 194), BackgroundTransparency = 1, Visible = false }, UI.pageLanes)
new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, UI.savedRegionsList)

local function setZoneSubTab(subName)
	local isLane = (subName == "lane")
	UI.subTabLaneBtn.BackgroundColor3 = isLane and rgb(37, 99, 235) or rgb(30, 38, 52)
	UI.subTabLaneBtn.TextColor3 = isLane and rgb(255, 255, 255) or rgb(203, 213, 225)
	UI.subTabRegionBtn.BackgroundColor3 = (not isLane) and rgb(147, 51, 234) or rgb(30, 38, 52)
	UI.subTabRegionBtn.TextColor3 = (not isLane) and rgb(255, 255, 255) or rgb(203, 213, 225)
	UI.laneBuilderBox.Visible = isLane
	UI.regionTabBox.Visible = not isLane
	UI.savedLanesList.Visible = isLane
	UI.savedRegionsList.Visible = not isLane
end

trackConn(UI.subTabLaneBtn.MouseButton1Click:Connect(function() setZoneSubTab("lane") end))
trackConn(UI.subTabRegionBtn.MouseButton1Click:Connect(function() setZoneSubTab("region") end))
setZoneSubTab("lane")

-- ==================== TAB 4: SETTING ====================
UI.pageSetting = new("Frame", { Size = U2(1, 0, 1, 0), BackgroundTransparency = 1, Visible = false }, UI.contentArea)
UI.logBox = mkLabel(UI.pageSetting, "Update Log:\nLoading...", U2(1, 0, 1, -84), nil, rgb(226, 232, 240), Enum.Font.Gotham, 12, {
	BackgroundTransparency = 0,
	BackgroundColor3 = rgb(25, 30, 41),
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextXAlignment = Enum.TextXAlignment.Left,
})
round(UI.logBox, 8)
new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, UI.logBox)

UI.toggleBlurBtn = mkButton(UI.pageSetting, "Frosted: OFF", rgb(51, 65, 85), rgb(255, 255, 255), U2(0.48, 0, 0, 36), U2(0, 0, 1, -74), 12, 8)
UI.destroyUiBtn = mkButton(UI.pageSetting, "Destroy UI", rgb(220, 38, 38), rgb(255, 255, 255), U2(0.48, 0, 0, 36), U2(0.52, 0, 1, -74), 12, 8)

-- ==================== TAB SWITCH ====================
local function switchTab(tabName)
	UI.pageLocations.Visible = (tabName == "locations")
	UI.pageCoords.Visible = (tabName == "coords")
	UI.pageLanes.Visible = (tabName == "lanes")
	UI.pageSetting.Visible = (tabName == "setting")
	if tabName ~= "locations" then
		UI.sideWindow.Visible = false
		UI.tabModal.Visible = false
	end
end

trackConn(UI.tabLocationsBtn.MouseButton1Click:Connect(function() switchTab("locations") end))
trackConn(UI.tabCoordsBtn.MouseButton1Click:Connect(function() switchTab("coords") end))
trackConn(UI.tabLanesBtn.MouseButton1Click:Connect(function() switchTab("lanes") end))
trackConn(UI.tabSettingBtn.MouseButton1Click:Connect(function() switchTab("setting") end))
switchTab("locations")

showMainUI()
refreshTopMapButtonVisibility()

-- ==================== GROUP DATA HELPERS ====================
local function getCurrentTabId()
	return S.tabStack[#S.tabStack] or ""
end

local function findTabByTabId(tid)
	for _, t in ipairs(S.tabs) do
		if t.tabId == tid then
			return t
		end
	end
	return nil
end

local function countLocationsRecursive(targetTabId, visited)
	local seen = visited or {}
	if seen[targetTabId] then return 0 end
	seen[targetTabId] = true
	local total = 0
	for _, loc in ipairs(S.locs) do
		if (loc.tabId or "") == targetTabId then
			total = total + 1
		end
	end
	for _, t in ipairs(S.tabs) do
		if (t.parentId or "") == targetTabId then
			total = total + countLocationsRecursive(t.tabId, seen)
		end
	end
	return total
end

local function buildBreadcrumbText()
	if #S.tabStack == 0 then
		return "Home"
	end
	local names = { "Home" }
	for _, tid in ipairs(S.tabStack) do
		local found = findTabByTabId(tid)
		table.insert(names, found and found.name or tid)
	end
	return table.concat(names, " > ")
end

local function updateSecretTabIndicator()
	local clean = sanitizeTabId(UI.inputLocTabId.Text)
	if UI.inputLocTabId.Text ~= clean then
		UI.inputLocTabId.Text = clean
		return
	end
	if clean == "" then
		UI.secretTabBadge.Text = "Target: Home"
		return
	end
	local existing = findTabByTabId(clean)
	UI.secretTabBadge.Text = existing and string.format("Group: %s", existing.name) or string.format("Group: %s", clean)
end
trackConn(UI.inputLocTabId:GetPropertyChangedSignal("Text"):Connect(updateSecretTabIndicator))

local function rebuildQuickSecretTabsBar()
	clearConns(S.chipConns)
	for _, ch in ipairs(UI.quickTabsScroll:GetChildren()) do
		if ch:IsA("TextButton") then
			ch:Destroy()
		end
	end

	local knownIds, seenMap = { "" }, { [""] = true }
	for _, t in ipairs(S.tabs) do
		if t.tabId ~= "" and not seenMap[t.tabId] then
			seenMap[t.tabId] = true
			table.insert(knownIds, t.tabId)
		end
	end
	for _, l in ipairs(S.locs) do
		if l.tabId ~= "" and not seenMap[l.tabId] then
			seenMap[l.tabId] = true
			table.insert(knownIds, l.tabId)
		end
	end

	for order, tid in ipairs(knownIds) do
		local label = "Home"
		if tid ~= "" then
			local found = findTabByTabId(tid)
			label = found and found.name or tid
		end
		local chip = mkButton(UI.quickTabsScroll, label, rgb(30, 48, 78), rgb(147, 197, 253), U2(0, 92, 0, 22), nil, 10, 6)
		chip.LayoutOrder = order
		chip.TextTruncate = Enum.TextTruncate.AtEnd
		table.insert(S.chipConns, chip.MouseButton1Click:Connect(function()
			UI.inputLocTabId.Text = tid
		end))
	end
end

-- ==================== ZONE (LANE) BUILDER & POINT MANAGER ====================
local function refreshAutoPointButtonUI()
	if not UI.autoPointToggleBtn then return end
	if S.autoPlacePoint then
		UI.autoPointToggleBtn.Text = "Auto 20m: ON"
		UI.autoPointToggleBtn.BackgroundColor3 = rgb(22, 163, 74)
		UI.autoPointToggleBtn.TextColor3 = rgb(255, 255, 255)
	else
		UI.autoPointToggleBtn.Text = "Auto 20m: OFF"
		UI.autoPointToggleBtn.BackgroundColor3 = rgb(51, 65, 85)
		UI.autoPointToggleBtn.TextColor3 = rgb(226, 232, 240)
	end
end

local function evaluateLanePointPlacement(curPos)
	local nearestPt, nearestDistStuds = findNearestAnyPoint(curPos, true)
	local nearestMeters = nearestPt and (nearestDistStuds * STUDS_TO_METERS) or math.huge

	if #S.draftPoints == 0 or not nearestPt then
		local stepM = S.laneAnchor and (flatDist(curPos, S.laneAnchor) * STUDS_TO_METERS) or 0
		return true, stepM, string.format("OK Điểm đầu (%.1fm)", stepM)
	end

	if nearestMeters < LANE_MIN_STEP_METERS then
		return false, nearestMeters, string.format("Gần quá <20m (%.1fm)", nearestMeters)
	end

	if nearestMeters <= LANE_MAX_GAP_METERS then
		return true, nearestMeters, string.format("OK Hub %.1fm", nearestMeters)
	end

	if nearestMeters >= LANE_FAR_NEW_ZONE_METERS then
		return true, nearestMeters, string.format("OK Khu xa %.1fm", nearestMeters)
	end

	return true, nearestMeters, string.format("OK Nối điểm %.1fm", nearestMeters)
end

local function tryPlaceLanePoint(curPos, isAuto)
	local canPlace, distMeters, statusMsg = evaluateLanePointPlacement(curPos)
	if not canPlace then
		if not isAuto then
			notify("Cannot Add", statusMsg, "warn")
		end
		return false
	end
	table.insert(S.draftPoints, curPos)
	S.laneAnchor = curPos
	syncLaneModeVisuals()
	if not isAuto then
		notify("Point Added", string.format("P%d (%.1fm)", #S.draftPoints, distMeters), "success")
	end
	return true
end

local function refreshTpwalkState()
	local needWalk = S.admin and (S.laneUiOpen or S.regionCreatorOpen)
	setTpwalkEnabled(needWalk)
end

local function syncLaneModeVisuals()
	local active = S.admin and S.laneUiOpen
	UI.laneCreatorFrame.Visible = active
	UI.laneCreatorDragBar.Text = string.format("Khu (%d pts)", #S.draftPoints)
	refreshAutoPointButtonUI()
	UI.laneStatusLbl.Text = string.format(
		"Draft: %d pts | Auto20m: %s | Speed: %.0f\nMin >=20m | Hub <=50m | Nối xa ok",
		#S.draftPoints, S.autoPlacePoint and "ON" or "OFF", S.tpwalkSpeed
	)
	if activeNav.active then
		if not S.admin then
			clearPointDots()
		end
		return
	end
	if active then
		rebuildPointDots(S.draftPoints, nil, false)
	elseif not S.regionCreatorOpen then
		clearPointDots()
		clearHubBeam()
		setEspSticksVisible(false)
	end
end

local function closeLaneCreatorMode()
	S.editingLaneDocId = nil
	S.draftPoints = {}
	S.laneAnchor = nil
	S.laneUiOpen = false
	S.autoPlacePoint = false
	refreshTpwalkState()
	syncLaneModeVisuals()
end

local function persistLanePointsToFirestore(docId, pointsVec, onDone)
	local serialized = {}
	for _, p in ipairs(pointsVec) do
		table.insert(serialized, string.format("%.2f,%.2f,%.2f", p.X, p.Y, p.Z))
	end
	task.spawn(function()
		local payload = toFirestoreDocument({ points = serialized, updatedAt = os.time() })
		local ok
		if docId and docId ~= "" then
			_, ok = httpRequestJson("PATCH", FIRESTORE_BASE .. "/lanes/" .. docId, payload)
		else
			_, ok = httpRequestJson("POST", FIRESTORE_BASE .. "/lanes", payload)
		end
		S.sigs["lanes"] = nil
		pcall(syncFromFirestore)
		if onDone then
			onDone(ok)
		end
	end)
end

local function saveNewOrEditedLaneToFirestore()
	if not S.admin then return end
	if #S.draftPoints < 2 then
		notify("Zone", "Need at least 2 points", "warn")
		return
	end

	local editId = S.editingLaneDocId
	local ptCount = #S.draftPoints
	local copyPts = {}
	for _, p in ipairs(S.draftPoints) do
		table.insert(copyPts, p)
	end

	closeLaneCreatorMode()

	persistLanePointsToFirestore(editId, copyPts, function(ok)
		notify("Zone", ok and string.format("Saved zone (%d pts)", ptCount) or "Save failed", ok and "success" or "error")
	end)
end

local function renderSavedLanesUI()
	clearConns(S.laneConns)
	for _, ch in ipairs(UI.savedLanesList:GetChildren()) do
		if ch:IsA("Frame") then
			ch:Destroy()
		end
	end
	if not S.admin then return end

	local totalExtraH = 0
	for idx, lane in ipairs(S.lanes) do
		local isExp = (S.expandedLaneIdx == idx)
		local ptsCount = #lane.points
		local expH = isExp and (ptsCount * 30 + 6) or 0
		totalExtraH = totalExtraH + 36 + expH

		local zoneBlock = new("Frame", {
			Size = U2(1, 0, 0, 34 + expH),
			BackgroundColor3 = rgb(24, 29, 40),
			BorderSizePixel = 0,
			LayoutOrder = idx,
		}, UI.savedLanesList)
		round(zoneBlock, 6)

		mkLabel(zoneBlock, string.format("Zone #%d (%d pts)", idx, ptsCount), U2(1, -148, 0, 34), U2(0, 8, 0, 0), rgb(226, 232, 240), Enum.Font.GothamBold, 11, {
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		local ptsBtn = mkButton(zoneBlock, isExp and "Hide" or "Points", rgb(37, 99, 235), rgb(255, 255, 255), U2(0, 46, 0, 24), U2(1, -144, 0, 5), 10, 5)
		local editBtn = mkButton(zoneBlock, "Edit", rgb(51, 65, 85), rgb(255, 255, 255), U2(0, 42, 0, 24), U2(1, -94, 0, 5), 10, 5)
		local delBtn = mkButton(zoneBlock, "Del", rgb(220, 38, 38), rgb(255, 255, 255), U2(0, 42, 0, 24), U2(1, -46, 0, 5), 10, 5)

		table.insert(S.laneConns, ptsBtn.MouseButton1Click:Connect(function()
			S.expandedLaneIdx = isExp and nil or idx
			renderSavedLanesUI()
		end))

		table.insert(S.laneConns, editBtn.MouseButton1Click:Connect(function()
			S.editingLaneDocId = lane.docId
			S.draftPoints = {}
			for _, p in ipairs(lane.points) do
				table.insert(S.draftPoints, p)
			end
			S.laneAnchor = (#S.draftPoints > 0) and S.draftPoints[#S.draftPoints] or nil
			S.laneUiOpen = true
			refreshTpwalkState()
			syncLaneModeVisuals()
			notify("Zone", string.format("Editing Zone #%d (Speed %.0f)", idx, S.tpwalkSpeed), "info")
		end))

		table.insert(S.laneConns, delBtn.MouseButton1Click:Connect(function()
			local targetDocId = lane.docId
			if S.expandedLaneIdx == idx then
				S.expandedLaneIdx = nil
			end
			table.remove(S.lanes, idx)
			renderSavedLanesUI()
			syncLaneModeVisuals()
			task.spawn(function()
				local _, ok = httpRequestJson("DELETE", FIRESTORE_BASE .. "/lanes/" .. targetDocId)
				S.sigs["lanes"] = nil
				pcall(syncFromFirestore)
				notify("Zone", ok and string.format("Deleted Zone #%d", idx) or "Delete failed", ok and "success" or "error")
			end)
		end))

		if isExp then
			for pi, pt in ipairs(lane.points) do
				local ptRow = new("Frame", {
					Size = U2(1, -16, 0, 26),
					Position = U2(0, 8, 0, 34 + (pi - 1) * 30),
					BackgroundColor3 = rgb(16, 21, 31),
					BorderSizePixel = 0,
				}, zoneBlock)
				round(ptRow, 5)

				mkLabel(
					ptRow,
					string.format("P%d: (%.0f, %.0f, %.0f)", pi, pt.X, pt.Y, pt.Z),
					U2(1, -96, 1, 0),
					U2(0, 6, 0, 0),
					rgb(147, 197, 253),
					Enum.Font.Code,
					10,
					{ TextXAlignment = Enum.TextXAlignment.Left }
				)
				local tpPtBtn = mkButton(ptRow, "TP", rgb(22, 163, 74), rgb(255, 255, 255), U2(0, 38, 0, 20), U2(1, -86, 0.5, -10), 9, 4)
				local remPtBtn = mkButton(ptRow, "X", rgb(220, 38, 38), rgb(255, 255, 255), U2(0, 38, 0, 20), U2(1, -44, 0.5, -10), 9, 4)

				table.insert(S.laneConns, tpPtBtn.MouseButton1Click:Connect(function()
					teleportToPosition(pt)
					notify("Zone Point", string.format("Moved to Zone #%d P%d", idx, pi), "success")
				end))

				table.insert(S.laneConns, remPtBtn.MouseButton1Click:Connect(function()
					local nextPts = {}
					for k, pVal in ipairs(lane.points) do
						if k ~= pi then
							table.insert(nextPts, pVal)
						end
					end
					if #nextPts >= 2 then
						lane.points = nextPts
						renderSavedLanesUI()
						persistLanePointsToFirestore(lane.docId, nextPts, function(ok)
							notify("Zone Point", ok and "Removed point" or "Update failed", ok and "success" or "error")
						end)
					else
						local delId = lane.docId
						table.remove(S.lanes, idx)
						S.expandedLaneIdx = nil
						renderSavedLanesUI()
						task.spawn(function()
							local _, ok = httpRequestJson("DELETE", FIRESTORE_BASE .. "/lanes/" .. delId)
							S.sigs["lanes"] = nil
							pcall(syncFromFirestore)
							notify("Zone", ok and "Zone removed (<2 points)" or "Delete failed", ok and "warn" or "error")
						end)
					end
				end))
			end
		end
	end

	UI.savedLanesList.Size = U2(1, 0, 0, totalExtraH)
	UI.pageLanes.CanvasSize = U2(0, 0, 0, 210 + totalExtraH)
end

-- ==================== REGION BUILDER (KHU VỰC NHẬN DIỆN) ====================
local function updateRegionCreatorStatus()
	local s1 = S.regionPt1 and string.format("(%.0f, %.0f)", S.regionPt1.X, S.regionPt1.Z) or "Chưa đặt"
	local s2 = S.regionPt2 and string.format("(%.0f, %.0f)", S.regionPt2.X, S.regionPt2.Z) or "Chưa đặt"
	UI.regionPtsStatusLbl.Text = string.format("Đ1: %s | Đ2: %s", s1, s2)

	if activeNav.active then return end
	if S.admin and S.regionCreatorOpen then
		local pts = {}
		if S.regionPt1 then table.insert(pts, S.regionPt1) end
		if S.regionPt2 then table.insert(pts, S.regionPt2) end
		rebuildPointDots(pts, nil, false)
	end
end

local function openRegionCreatorMode()
	if not S.admin then return end
	S.regionPt1 = nil
	S.regionPt2 = nil
	S.regionCreatorOpen = true
	UI.regionContentBox.Text = ""
	UI.regionCreatorFrame.Visible = true
	hideMainUI()
	refreshTpwalkState()
	updateRegionCreatorStatus()
	notify("Khu vực", string.format("Đã ẩn UI & bật TPWalk (%.0f). Đặt Điểm 1 và Điểm 2", S.tpwalkSpeed), "info")
end

local function closeRegionCreatorMode(reopenMain)
	S.regionCreatorOpen = false
	S.regionPt1 = nil
	S.regionPt2 = nil
	UI.regionCreatorFrame.Visible = false
	refreshTpwalkState()
	if not activeNav.active and not S.laneUiOpen then
		clearPointDots()
		clearHubBeam()
		setEspSticksVisible(false)
	end
	if reopenMain then
		showMainUI()
		switchTab("lanes")
		setZoneSubTab("region")
	end
end

local function renderSavedRegionsUI()
	clearConns(S.regionConns)
	for _, ch in ipairs(UI.savedRegionsList:GetChildren()) do
		if ch:IsA("Frame") then
			ch:Destroy()
		end
	end
	if not S.admin then return end

	local totalH = 0
	for idx, reg in ipairs(S.regions) do
		totalH = totalH + 36
		local row = new("Frame", {
			Size = U2(1, 0, 0, 32),
			BackgroundColor3 = rgb(24, 29, 40),
			BorderSizePixel = 0,
			LayoutOrder = idx,
		}, UI.savedRegionsList)
		round(row, 6)

		mkLabel(row, string.format("Vùng #%d: %s", idx, reg.content), U2(1, -56, 1, 0), U2(0, 8, 0, 0), rgb(216, 180, 254), Enum.Font.GothamBold, 11, {
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local delBtn = mkButton(row, "Del", rgb(220, 38, 38), rgb(255, 255, 255), U2(0, 42, 0, 22), U2(1, -46, 0.5, -11), 10, 5)
		table.insert(S.regionConns, delBtn.MouseButton1Click:Connect(function()
			local docId = reg.docId
			table.remove(S.regions, idx)
			renderSavedRegionsUI()
			task.spawn(function()
				local _, ok = httpRequestJson("DELETE", FIRESTORE_BASE .. "/regionZones/" .. docId)
				S.sigs["regions"] = nil
				pcall(syncFromFirestore)
				notify("Khu vực", ok and "Đã xóa khu vực" or "Xóa thất bại", ok and "success" or "error")
			end)
		end))
	end
	UI.savedRegionsList.Size = U2(1, 0, 0, totalH)
end

trackConn(UI.openRegionCreatorBtn.MouseButton1Click:Connect(openRegionCreatorMode))
trackConn(UI.closeRegionCreatorBtn.MouseButton1Click:Connect(function()
	closeRegionCreatorMode(true)
	notify("Khu vực", "Đã đóng UI tạo khu vực & tắt TPWalk", "info")
end))
trackConn(UI.closeRegionBottomBtn.MouseButton1Click:Connect(function()
	closeRegionCreatorMode(true)
	notify("Khu vực", "Đã đóng UI tạo khu vực & tắt TPWalk", "info")
end))

trackConn(UI.setRegPt1Btn.MouseButton1Click:Connect(function()
	local root = getRootPart()
	if not root then return end
	S.regionPt1 = root.Position
	updateRegionCreatorStatus()
	notify("Khu vực", "Đã đặt Điểm 1", "success")
end))

trackConn(UI.setRegPt2Btn.MouseButton1Click:Connect(function()
	local root = getRootPart()
	if not root then return end
	S.regionPt2 = root.Position
	updateRegionCreatorStatus()
	notify("Khu vực", "Đã đặt Điểm 2", "success")
end))

trackConn(UI.resetRegionBtn.MouseButton1Click:Connect(function()
	S.regionPt1 = nil
	S.regionPt2 = nil
	UI.regionContentBox.Text = ""
	updateRegionCreatorStatus()
	notify("Khu vực", "Đã làm lại điểm & nội dung", "info")
end))

trackConn(UI.saveRegionBtn.MouseButton1Click:Connect(function()
	if not S.admin then return end
	if not S.regionPt1 or not S.regionPt2 then
		notify("Khu vực", "Cần đặt đủ Điểm 1 và Điểm 2", "warn")
		return
	end
	local content = normalizeLocationName(UI.regionContentBox.Text)
	if content == "" then
		notify("Khu vực", "Vui lòng nhập nội dung", "warn")
		return
	end
	local p1Copy, p2Copy = S.regionPt1, S.regionPt2
	closeRegionCreatorMode(true)

	task.spawn(function()
		local payload = toFirestoreDocument({
			content = content,
			p1 = string.format("%.2f,%.2f,%.2f", p1Copy.X, p1Copy.Y, p1Copy.Z),
			p2 = string.format("%.2f,%.2f,%.2f", p2Copy.X, p2Copy.Y, p2Copy.Z),
			updatedAt = os.time(),
		})
		local _, ok = httpRequestJson("POST", FIRESTORE_BASE .. "/regionZones", payload)
		S.sigs["regions"] = nil
		pcall(syncFromFirestore)
		notify("Khu vực", ok and ("Đã lưu khu vực: " .. content) or "Lưu thất bại", ok and "success" or "error")
	end)
end))

-- ==================== LANE BUTTONS ====================
trackConn(UI.autoPointToggleBtn.MouseButton1Click:Connect(function()
	if not S.admin or not S.laneUiOpen then return end
	S.autoPlacePoint = not S.autoPlacePoint
	S.lastAutoPointClock = os.clock()
	refreshAutoPointButtonUI()
	syncLaneModeVisuals()
	notify("Auto 20m", S.autoPlacePoint and "Đã bật tự đặt điểm khi qua >=20m" or "Đã tắt tự đặt điểm", S.autoPlacePoint and "success" or "info")
end))

trackConn(UI.closeLaneCreatorBtn.MouseButton1Click:Connect(function()
	closeLaneCreatorMode()
	notify("Khu", "Đã đóng UI tạo khu & tắt TPWalk", "info")
end))

trackConn(UI.toggleLaneUiBtn.MouseButton1Click:Connect(function()
	if not S.admin then return end
	if S.laneUiOpen then
		closeLaneCreatorMode()
	else
		if not S.editingLaneDocId then
			S.draftPoints = {}
		end
		local root = getRootPart()
		S.laneAnchor = root and root.Position or nil
		S.laneUiOpen = true
		S.autoPlacePoint = false
		refreshTpwalkState()
		syncLaneModeVisuals()
		notify("Zone Mode", string.format("TPWalk ON (Speed %.0f)", S.tpwalkSpeed), "info")
	end
end))

trackConn(UI.createPointBtn.MouseButton1Click:Connect(function()
	if not S.admin or not S.laneUiOpen then return end
	local root = getRootPart()
	if not root then return end
	tryPlaceLanePoint(root.Position, false)
end))

trackConn(UI.undoPointBtn.MouseButton1Click:Connect(function()
	if not S.admin or not S.laneUiOpen then return end
	if #S.draftPoints == 0 then
		notify("Undo", "No points to undo", "warn")
		return
	end
	table.remove(S.draftPoints, #S.draftPoints)
	local root = getRootPart()
	S.laneAnchor = (#S.draftPoints > 0) and S.draftPoints[#S.draftPoints] or (root and root.Position or nil)
	syncLaneModeVisuals()
	notify("Undo", string.format("%d draft points left", #S.draftPoints), "info")
end))

trackConn(UI.finishLaneBtn.MouseButton1Click:Connect(saveNewOrEditedLaneToFirestore))

trackConn(UI.clearDraftLaneBtn.MouseButton1Click:Connect(function()
	S.editingLaneDocId = nil
	S.draftPoints = {}
	local root = getRootPart()
	S.laneAnchor = root and root.Position or nil
	syncLaneModeVisuals()
	notify("Reset", "Draft points cleared", "warn")
end))

local function refreshAdminControlsVisibility()
	UI.tabCoordsBtn.Visible = S.admin
	UI.tabLanesBtn.Visible = S.admin
	UI.addSubTabBtn.Visible = S.admin
	UI.editLocSideBtn.Visible = S.admin and (S.selectedLocation ~= nil)
	UI.delLocSideBtn.Visible = S.admin and (S.selectedLocation ~= nil)
	if not S.admin then
		S.laneUiOpen = false
		S.autoPlacePoint = false
		S.regionCreatorOpen = false
		S.laneAnchor = nil
		S.expandedLaneIdx = nil
		UI.regionCreatorFrame.Visible = false
		UI.tabModal.Visible = false
		clearPointDots()
		clearHubBeam()
		refreshTpwalkState()
		if UI.pageCoords.Visible or UI.pageLanes.Visible then
			switchTab("locations")
		end
	end
	syncLaneModeVisuals()
	renderSavedLanesUI()
	renderSavedRegionsUI()
end

-- ==================== SETTINGS ACTIONS ====================
local function applyUiFrostedMode(frosted)
	local alpha = frosted and 0.45 or 0
	UI.mainFrame.BackgroundTransparency = alpha
	UI.topBar.BackgroundTransparency = alpha
	UI.sideWindow.BackgroundTransparency = alpha
	UI.logBox.BackgroundTransparency = alpha
	UI.coordInfoLabel.BackgroundTransparency = alpha
	UI.adminFormFrame.BackgroundTransparency = alpha
	UI.adminConfigFrame.BackgroundTransparency = alpha
	UI.laneBuilderBox.BackgroundTransparency = alpha
	for _, child in ipairs(UI.locScroll:GetChildren()) do
		if child:IsA("Frame") then
			child.BackgroundTransparency = alpha
		end
	end
end

trackConn(UI.toggleBlurBtn.MouseButton1Click:Connect(function()
	S.frosted = not S.frosted
	applyUiFrostedMode(S.frosted)
	UI.toggleBlurBtn.Text = S.frosted and "Frosted: ON" or "Frosted: OFF"
	UI.toggleBlurBtn.BackgroundColor3 = S.frosted and rgb(37, 99, 235) or rgb(51, 65, 85)
end))

local function destroyAll()
	if S.destroyed then return end
	S.destroyed = true
	S.tpwalkActive = false
	S.autoPlacePoint = false
	cancelActiveRegionTweens()
	pcall(stopNavigation, nil)
	clearConns(S.conns)
	clearConns(S.viewConns)
	clearConns(S.laneConns)
	clearConns(S.regionConns)
	clearConns(S.chipConns)
	clearConns(S.mapPopupConns)
	cleanupOldInstances()
	if genv.LieoV_BDV2_Destroy == destroyAll then
		genv.LieoV_BDV2_Destroy = nil
	end
end
genv.LieoV_BDV2_Destroy = destroyAll
trackConn(UI.destroyUiBtn.MouseButton1Click:Connect(destroyAll))

-- ==================== FOLDER VIEW (LOCATIONS / GROUPS) ====================
local function openLocationInAdminForm(docId, name, pos, tabId, markerSize)
	S.editingLocDocId = docId
	UI.formHeaderLbl.Text = "Edit Place [" .. docId .. "]"
	UI.inputLocName.Text = normalizeLocationName(name)
	UI.inputLocCoord.Text = string.format("%.2f, %.2f, %.2f", pos.X, pos.Y, pos.Z)
	UI.inputLocTabId.Text = tabId or ""
	setSelectedMarkerSize(markerSize)
	updateSecretTabIndicator()
	UI.sideWindow.Visible = false
	switchTab("coords")
end

local function renderCurrentFolderView(force)
	local curTabId = getCurrentTabId()
	local rawQuery = string.match(UI.searchBox.Text or "", "^%s*(.-)%s*$") or ""
	local query = string.lower(stripVietnameseAccents(rawQuery))

	UI.backTabBtn.Visible = (#S.tabStack > 0)
	UI.breadcrumbLabel.Text = buildBreadcrumbText()
	UI.addSubTabBtn.Visible = S.admin

	local visibleTabs, visibleLocs = {}, {}
	if query ~= "" then
		for _, t in ipairs(S.tabs) do
			local tn = string.lower(stripVietnameseAccents(t.name))
			local tid = string.lower(stripVietnameseAccents(t.tabId))
			if string.find(tn, query, 1, true) or string.find(tid, query, 1, true) then
				table.insert(visibleTabs, t)
			end
		end
		for _, loc in ipairs(S.locs) do
			local ln = string.lower(stripVietnameseAccents(loc.name))
			if string.find(ln, query, 1, true) then
				table.insert(visibleLocs, loc)
			end
		end
	else
		for _, t in ipairs(S.tabs) do
			if (t.parentId or "") == curTabId then
				table.insert(visibleTabs, t)
			end
		end
		for _, loc in ipairs(S.locs) do
			if (loc.tabId or "") == curTabId then
				table.insert(visibleLocs, loc)
			end
		end
	end
	table.sort(visibleTabs, function(a, b) return a.name < b.name end)
	table.sort(visibleLocs, function(a, b) return a.name < b.name end)

	local sigParts = { curTabId, query, tostring(S.admin), tostring(#S.locs) }
	for _, t in ipairs(visibleTabs) do
		table.insert(sigParts, "T:" .. t.docId .. ":" .. t.tabId .. ":" .. t.name .. ":" .. countLocationsRecursive(t.tabId))
	end
	for _, l in ipairs(visibleLocs) do
		table.insert(sigParts, string.format("L:%s:%s:%.2f:%.2f:%.2f:%s:%s", l.docId, l.name, l.x, l.y, l.z, l.tabId, l.markerSize))
	end
	local sig = table.concat(sigParts, "|")
	if not force and sig == S.lastViewSig then
		return
	end
	S.lastViewSig = sig

	clearConns(S.viewConns)
	for _, child in ipairs(UI.locScroll:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local alpha = S.frosted and 0.45 or 0
	local order = 0
	local function bind(btn, fn)
		table.insert(S.viewConns, btn.MouseButton1Click:Connect(fn))
	end

	for _, t in ipairs(visibleTabs) do
		order = order + 1
		local locCount = countLocationsRecursive(t.tabId)
		local gName = normalizeLocationName(t.name)
		local card = new("Frame", { BackgroundColor3 = rgb(30, 48, 78), BackgroundTransparency = alpha, BorderSizePixel = 0, LayoutOrder = order }, UI.locScroll)
		round(card, 8)

		local openBtn = new("TextButton", {
			Size = U2(1, 0, 1, S.admin and -24 or 0),
			BackgroundTransparency = 1,
			TextColor3 = rgb(147, 197, 253),
			Text = S.admin and string.format("%s (%d)\n[%s]", gName, locCount, t.tabId) or string.format("%s (%d)", gName, locCount),
			Font = Enum.Font.GothamBold,
			TextSize = 11,
			TextWrapped = true,
		}, card)

		bind(openBtn, function()
			UI.searchBox.Text = ""
			table.insert(S.tabStack, t.tabId)
			UI.sideWindow.Visible = false
			renderCurrentFolderView(true)
		end)

		if S.admin then
			local editTabBtn = mkButton(card, "Edit", rgb(51, 65, 85), rgb(255, 255, 255), U2(0.5, -4, 0, 20), U2(0, 3, 1, -22), 10, 5)
			local delTabBtn = mkButton(card, "Del", rgb(220, 38, 38), rgb(255, 255, 255), U2(0.5, -4, 0, 20), U2(0.5, 1, 1, -22), 10, 5)
			bind(editTabBtn, function()
				S.editingTabDocId = t.docId
				UI.tabIdInputBox.Text = t.tabId
				UI.tabNameInputBox.Text = gName
				UI.tabModal.Visible = true
			end)
			bind(delTabBtn, function()
				local delId = t.docId
				task.spawn(function()
					local _, ok = httpRequestJson("DELETE", FIRESTORE_BASE .. "/customTabs/" .. delId)
					S.sigs["tabs"] = nil
					pcall(syncFromFirestore)
					notify("Group", ok and ("Deleted " .. gName) or "Delete failed", ok and "success" or "error")
				end)
			end)
		end
	end

	for _, loc in ipairs(visibleLocs) do
		order = order + 1
		local pos = Vector3.new(loc.x, loc.y, loc.z)
		local sKey = normalizeMarkerSizeKey(loc.markerSize)
		local sLabel = MARKER_SIZE_CONFIG[sKey].label
		local cleanLocName = normalizeLocationName(loc.name)

		local card = new("Frame", { BackgroundColor3 = rgb(27, 33, 45), BackgroundTransparency = alpha, BorderSizePixel = 0, LayoutOrder = order }, UI.locScroll)
		round(card, 8)

		local cardLabelText = S.admin
			and string.format("%s [%s]\n(%.0f, %.0f, %.0f)", cleanLocName, sLabel, pos.X, pos.Y, pos.Z)
			or cleanLocName

		local openBtn = new("TextButton", {
			Size = U2(1, 0, 1, S.admin and -24 or 0),
			BackgroundTransparency = 1,
			TextColor3 = rgb(255, 255, 255),
			Text = cardLabelText,
			Font = Enum.Font.GothamBold,
			TextSize = 11,
			TextWrapped = true,
		}, card)

		bind(openBtn, function()
			if isViewingRouteLocked() then
				notify("Đang xem đường", "Không thể chọn địa điểm khác khi đang xem đường.", "warn")
				return
			end
			S.selectedLocation = { docId = loc.docId, name = cleanLocName, pos = pos, tabId = loc.tabId, markerSize = sKey }
			UI.sideTitle.Text = cleanLocName
			UI.sideCoordsLabel.Text = S.admin
				and string.format("Size: %s\nGroup: %s\nX:%.1f Y:%.1f Z:%.1f", sLabel, loc.tabId ~= "" and loc.tabId or "home", pos.X, pos.Y, pos.Z)
				or "Địa điểm đã chọn"
			UI.editLocSideBtn.Visible = S.admin
			UI.delLocSideBtn.Visible = S.admin
			UI.sideWindow.Visible = true
		end)

		if S.admin then
			local editCardBtn = mkButton(card, "Edit", rgb(51, 65, 85), rgb(255, 255, 255), U2(0.5, -4, 0, 20), U2(0, 3, 1, -22), 10, 5)
			local delCardBtn = mkButton(card, "Del", rgb(220, 38, 38), rgb(255, 255, 255), U2(0.5, -4, 0, 20), U2(0.5, 1, 1, -22), 10, 5)
			bind(editCardBtn, function()
				openLocationInAdminForm(loc.docId, cleanLocName, pos, loc.tabId, loc.markerSize)
			end)
			bind(delCardBtn, function()
				local delId = loc.docId
				for k, item in ipairs(S.locs) do
					if item.docId == delId then
						table.remove(S.locs, k)
						break
					end
				end
				renderCurrentFolderView(true)
				task.spawn(function()
					local _, ok = httpRequestJson("DELETE", FIRESTORE_BASE .. "/locations/" .. delId)
					S.sigs["locs"] = nil
					pcall(syncFromFirestore)
					notify("Place", ok and ("Deleted " .. cleanLocName) or "Delete failed", ok and "success" or "error")
				end)
			end)
		end
	end
end

trackConn(UI.searchBox:GetPropertyChangedSignal("Text"):Connect(function()
	renderCurrentFolderView(true)
end))

trackConn(UI.backTabBtn.MouseButton1Click:Connect(function()
	if #S.tabStack > 0 then
		table.remove(S.tabStack, #S.tabStack)
		UI.sideWindow.Visible = false
		renderCurrentFolderView(true)
	end
end))

trackConn(UI.addSubTabBtn.MouseButton1Click:Connect(function()
	if not S.admin then return end
	S.editingTabDocId = nil
	UI.tabIdInputBox.Text = ""
	UI.tabNameInputBox.Text = ""
	UI.tabModal.Visible = not UI.tabModal.Visible
end))

trackConn(UI.cancelTabModalBtn.MouseButton1Click:Connect(function()
	S.editingTabDocId = nil
	UI.tabModal.Visible = false
end))

trackConn(UI.saveTabModalBtn.MouseButton1Click:Connect(function()
	if not S.admin then return end
	local cleanId = sanitizeTabId(UI.tabIdInputBox.Text)
	local titleName = normalizeLocationName(UI.tabNameInputBox.Text)
	if cleanId == "" or titleName == "" then
		notify("Group", "Enter valid code & name", "warn")
		return
	end
	local parentId = getCurrentTabId()
	local targetDocId = S.editingTabDocId
	UI.tabModal.Visible = false
	S.editingTabDocId = nil

	task.spawn(function()
		local payload = toFirestoreDocument({ tabId = cleanId, name = titleName, parentId = parentId, updatedAt = os.time() })
		local ok
		if targetDocId and targetDocId ~= "" then
			_, ok = httpRequestJson("PATCH", FIRESTORE_BASE .. "/customTabs/" .. targetDocId, payload)
		else
			_, ok = httpRequestJson("POST", FIRESTORE_BASE .. "/customTabs", payload)
		end
		S.sigs["tabs"] = nil
		pcall(syncFromFirestore)
		notify("Group", ok and ("Saved " .. titleName) or "Save failed", ok and "success" or "error")
	end)
end))

trackConn(UI.openMapBtn.MouseButton1Click:Connect(function()
	if isViewingRouteLocked() then
		notify("Đang xem đường", "Không thể chọn địa điểm khác khi đang xem đường.", "warn")
		return
	end
	if activeNav.active then
		notify("Chỉ dẫn", "Đang chỉ dẫn, hãy tắt lịch trình chỉ dẫn trước khi mở Maps", "warn")
		return
	end
	hideMainUI()
	openFreeMap()
end))

-- ==================== SIDE WINDOW ACTIONS ====================
trackConn(UI.navActionBtn.MouseButton1Click:Connect(function()
	if S.selectedLocation then
		if isViewingRouteLocked() then
			notify("Đang xem đường", "Không thể chọn địa điểm khác khi đang xem đường.", "warn")
			return
		end
		if activeNav.active then
			notify("Chỉ dẫn", "Đang chỉ dẫn, hãy tắt lịch trình chỉ dẫn trước", "warn")
			return
		end
		hideMainUI()
		openMapPreviewForLocation(S.selectedLocation.name, S.selectedLocation.pos)
	end
end))

trackConn(UI.tpActionBtn.MouseButton1Click:Connect(function()
	if S.selectedLocation then
		if isViewingRouteLocked() then
			notify("Đang xem đường", "Không thể dịch chuyển sang địa điểm khác khi đang xem đường.", "warn")
			return
		end
		teleportToPosition(S.selectedLocation.pos)
		notify("Teleport", "Moved to " .. S.selectedLocation.name, "success")
	end
end))

trackConn(UI.editLocSideBtn.MouseButton1Click:Connect(function()
	local sel = S.selectedLocation
	if not S.admin or not sel then return end
	openLocationInAdminForm(sel.docId, sel.name, sel.pos, sel.tabId, sel.markerSize)
end))

trackConn(UI.delLocSideBtn.MouseButton1Click:Connect(function()
	local sel = S.selectedLocation
	if not S.admin or not sel or sel.docId == "" then return end
	local delId = sel.docId
	UI.sideWindow.Visible = false
	S.selectedLocation = nil
	for k, item in ipairs(S.locs) do
		if item.docId == delId then
			table.remove(S.locs, k)
			break
		end
	end
	renderCurrentFolderView(true)
	task.spawn(function()
		local _, ok = httpRequestJson("DELETE", FIRESTORE_BASE .. "/locations/" .. delId)
		S.sigs["locs"] = nil
		pcall(syncFromFirestore)
		notify("Place", ok and ("Deleted " .. sel.name) or "Delete failed", ok and "success" or "error")
	end)
end))

-- ==================== ADMIN FORM ACTIONS ====================
trackConn(UI.copyCoordBtn.MouseButton1Click:Connect(function()
	local root = getRootPart()
	if not root then return end
	local p = root.Position
	local formatted = string.format("%.2f, %.2f, %.2f", p.X, p.Y, p.Z)
	if typeof(setclipboard) == "function" then
		pcall(setclipboard, formatted)
	end
	UI.inputLocCoord.Text = formatted
	notify("Coords", "Copied: " .. formatted, "success")
end))

local function resetAdminLocationForm()
	S.editingLocDocId = nil
	UI.formHeaderLbl.Text = "Place Editor"
	UI.inputLocName.Text = ""
	UI.inputLocCoord.Text = ""
	UI.inputLocTabId.Text = getCurrentTabId()
	setSelectedMarkerSize("small")
	updateSecretTabIndicator()
end
trackConn(UI.clearAdminFormBtn.MouseButton1Click:Connect(resetAdminLocationForm))

trackConn(UI.saveLocAdminBtn.MouseButton1Click:Connect(function()
	if not S.admin then return end
	local name = normalizeLocationName(UI.inputLocName.Text)
	local vec = parseCoordString(UI.inputLocCoord.Text)
	local tabId = sanitizeTabId(UI.inputLocTabId.Text)
	local sizeKey = normalizeMarkerSizeKey(S.selectedMarkerSize)
	if name == "" or not vec then
		notify("Place", "Enter valid name & X, Y, Z", "warn")
		return
	end
	local docId = S.editingLocDocId
	local payload = toFirestoreDocument({
		name = name, x = vec.X, y = vec.Y, z = vec.Z,
		tabId = tabId, markerSize = sizeKey, updatedAt = os.time(),
	})
	task.spawn(function()
		local ok
		if docId and docId ~= "" then
			_, ok = httpRequestJson("PATCH", FIRESTORE_BASE .. "/locations/" .. docId, payload)
		else
			_, ok = httpRequestJson("POST", FIRESTORE_BASE .. "/locations", payload)
		end
		if ok then
			S.sigs["locs"] = nil
			pcall(syncFromFirestore)
			notify("Place", string.format("Saved %s (%s)", name, MARKER_SIZE_CONFIG[sizeKey].label), "success")
			resetAdminLocationForm()
		else
			notify("Place", "Save failed", "error")
		end
	end)
end))

trackConn(UI.saveConfigAdminBtn.MouseButton1Click:Connect(function()
	if not S.admin then return end
	local newTitle = normalizeLocationName(UI.cfgTitleBox.Text or "")
	local newVersion = string.match(UI.cfgVersionBox.Text or "", "^%s*(.-)%s*$") or ""
	local newLog = UI.cfgLogBox.Text or ""
	task.spawn(function()
		local payload = toFirestoreDocument({
			title = newTitle ~= "" and newTitle or "LieoV BDV2",
			version = newVersion ~= "" and newVersion or "v2.7",
			updateLog = newLog,
			updatedAt = os.time(),
		})
		local _, ok = httpRequestJson("PATCH", FIRESTORE_BASE .. "/config/main", payload)
		S.sigs["cfg"] = nil
		pcall(syncFromFirestore)
		notify("Config", ok and "Updated title, version & log" or "Update failed", ok and "success" or "error")
	end)
end))

-- ==================== FIRESTORE SYNC ====================
local function changed(key, data)
	local ok, sig = pcall(function()
		return HttpService:JSONEncode(data)
	end)
	if not ok then return true end
	if S.sigs[key] == sig then return false end
	S.sigs[key] = sig
	return true
end

syncFromFirestore = function()
	if S.destroyed then return end

	local cfgJson, cfgOk = httpRequestJson("GET", FIRESTORE_BASE .. "/config/main")
	local admJson, admOk = httpRequestJson("GET", FIRESTORE_BASE .. "/admins/list")
	local tabDocs, tabsOk = fetchCollection("customTabs")
	local locDocs, locOk = fetchCollection("locations")
	local laneDocs, lanesOk = fetchCollection("lanes")
	local regDocs, regOk = fetchCollection("regionZones")

	if not (cfgOk or admOk or tabsOk or locOk or lanesOk or regOk) then
		setUiStatusDot("error")
		return
	end
	setUiStatusDot("ok")

	local viewDirty = false

	if cfgOk and type(cfgJson) == "table" and changed("cfg", cfgJson) then
		local cfg = parseFirestoreDocFields(cfgJson)
		if cfg.title then
			UI.titleText.Text = tostring(cfg.title)
			if not UI.cfgTitleBox:IsFocused() then UI.cfgTitleBox.Text = tostring(cfg.title) end
		end
		if cfg.version then
			UI.versionBadge.Text = tostring(cfg.version)
			if not UI.cfgVersionBox:IsFocused() then UI.cfgVersionBox.Text = tostring(cfg.version) end
		end
		if cfg.updateLog then
			UI.logBox.Text = "Update Log:\n" .. tostring(cfg.updateLog)
			if not UI.cfgLogBox:IsFocused() then UI.cfgLogBox.Text = tostring(cfg.updateLog) end
		end
	end

	if admOk and type(admJson) == "table" and changed("adm", admJson) then
		local admData = parseFirestoreDocFields(admJson)
		local found = false
		if type(admData.names) == "table" then
			local myLower = string.lower(player.Name)
			for _, n in ipairs(admData.names) do
				if string.lower(tostring(n)) == myLower then
					found = true
					break
				end
			end
		end
		S.admin = found
		refreshAdminControlsVisibility()
		viewDirty = true
	end

	if tabsOk and changed("tabs", tabDocs) then
		local parsed = {}
		for _, d in ipairs(tabDocs) do
			local f = parseFirestoreDocFields(d)
			local docId = extractDocId(d.name)
			if f.name then
				local tid = sanitizeTabId(tostring(f.tabId or docId))
				if tid == "" then tid = docId end
				table.insert(parsed, {
					docId = docId,
					tabId = tid,
					name = normalizeLocationName(tostring(f.name)),
					parentId = sanitizeTabId(tostring(f.parentId or "")),
				})
			end
		end
		S.tabs = parsed
		viewDirty = true
	end

	if locOk and changed("locs", locDocs) then
		local parsed = {}
		for _, d in ipairs(locDocs) do
			local f = parseFirestoreDocFields(d)
			if f.name and f.x ~= nil and f.y ~= nil and f.z ~= nil then
				table.insert(parsed, {
					docId = extractDocId(d.name),
					name = normalizeLocationName(tostring(f.name)),
					x = tonumber(f.x) or 0,
					y = tonumber(f.y) or 0,
					z = tonumber(f.z) or 0,
					tabId = sanitizeTabId(tostring(f.tabId or "")),
					markerSize = normalizeMarkerSizeKey(f.markerSize),
				})
			end
		end
		S.locs = parsed
		viewDirty = true
	end

	if lanesOk and changed("lanes", laneDocs) then
		local parsed = {}
		for _, d in ipairs(laneDocs) do
			local f = parseFirestoreDocFields(d)
			local ptsVec = {}
			if type(f.points) == "table" then
				for _, rawPt in ipairs(f.points) do
					local v = parseCoordString(tostring(rawPt))
					if v then
						table.insert(ptsVec, v)
					end
				end
			end
			if #ptsVec >= 1 then
				table.insert(parsed, { docId = extractDocId(d.name), points = ptsVec })
			end
		end
		S.lanes = parsed
		if S.expandedLaneIdx and S.expandedLaneIdx > #S.lanes then
			S.expandedLaneIdx = nil
		end
		renderSavedLanesUI()
		syncLaneModeVisuals()
	end

	if regOk and changed("regions", regDocs) then
		local parsed = {}
		for _, d in ipairs(regDocs) do
			local f = parseFirestoreDocFields(d)
			local v1 = parseCoordString(tostring(f.p1 or ""))
			local v2 = parseCoordString(tostring(f.p2 or ""))
			local txt = normalizeLocationName(f.content or "")
			if v1 and v2 and txt ~= "" then
				table.insert(parsed, {
					docId = extractDocId(d.name),
					content = txt,
					p1 = v1,
					p2 = v2,
				})
			end
		end
		S.regions = parsed
		renderSavedRegionsUI()
	end

	if viewDirty then
		rebuildQuickSecretTabsBar()
		updateSecretTabIndicator()
		renderCurrentFolderView(true)
	end
	refreshLoadingOverlay()
	refreshTopMapButtonVisibility()
end

task.spawn(function()
	while not S.destroyed do
		local ok, err = pcall(syncFromFirestore)
		if not ok then
			warn("[LieoV BDV2] sync error: " .. tostring(err))
		end
		task.wait(POLL_INTERVAL_SEC)
	end
end)

-- ==================== FRAME LOOP ====================
trackConn(RunService.RenderStepped:Connect(function(dt)
	if S.destroyed then return end
	refreshTopMapButtonVisibility()
	local root = getRootPart()
	if not root then return end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")

	if S.tpwalkActive and not activeNav.previewing and hum and hum.MoveDirection.Magnitude > 0.05 then
		local flatDir = Vector3.new(hum.MoveDirection.X, 0, hum.MoveDirection.Z)
		if flatDir.Magnitude > 0.01 then
			root.CFrame = root.CFrame + flatDir.Unit * (S.tpwalkSpeed * dt)
		end
	end

	local matchedReg = nil
	for idx, reg in ipairs(S.regions) do
		if isPointInsideRegionXZ(root.Position, reg) then
			matchedReg = { key = (reg.docId ~= "" and reg.docId or tostring(idx)), content = reg.content }
			break
		end
	end
	if matchedReg then
		if S.currentRegionKey ~= matchedReg.key then
			triggerEnterRegionBanner(matchedReg.key, matchedReg.content)
		end
	elseif S.currentRegionKey ~= nil then
		setOutsideRegionBanner(true)
	end

	if UI.pageCoords.Visible and UI.mainFrame.Visible then
		local p = root.Position
		UI.coordInfoLabel.Text = string.format("%.2f, %.2f, %.2f", p.X, p.Y, p.Z)
	end

	if not S.admin and #V.dots:GetChildren() > 0 then
		clearPointDots()
	end

	if S.admin and S.laneUiOpen and UI.laneCreatorFrame.Visible then
		local canPlace, distMeters, meterText = evaluateLanePointPlacement(root.Position)
		UI.laneMeterReadout.Text = meterText
		if canPlace then
			UI.laneMeterReadout.TextColor3 = rgb(74, 222, 128)
			UI.createPointBtn.BackgroundColor3 = rgb(34, 197, 94)
			UI.createPointBtn.TextColor3 = rgb(10, 15, 10)
		else
			UI.laneMeterReadout.TextColor3 = rgb(248, 113, 113)
			UI.createPointBtn.BackgroundColor3 = rgb(127, 29, 29)
			UI.createPointBtn.TextColor3 = rgb(254, 202, 202)
		end

		if S.autoPlacePoint and canPlace and distMeters >= LANE_MIN_STEP_METERS then
			local nowClk = os.clock()
			if (nowClk - S.lastAutoPointClock) >= AUTO_POINT_COOLDOWN_SEC then
				S.lastAutoPointClock = nowClk
				tryPlaceLanePoint(root.Position, true)
			end
		end

		if not activeNav.active then
			local hasHub, _, nearPt = updateLaneHubVisuals(root.Position)
			if hasHub and nearPt then
				local flatHub = Vector3.new(nearPt.X - root.Position.X, 0, nearPt.Z - root.Position.Z)
				updateArrow3DTransform(root.Position + Vector3.new(0, 6.2, 0), flatHub)
				update2DEspSticks(root.Position, nearPt, nil)
			else
				setArrow3DVisible(false)
				setEspSticksVisible(false)
			end
		end
	end

	-- ===== Chế độ xem bản đồ =====
	if activeNav.previewing then
		setArrow3DVisible(false)
		setEspSticksVisible(false)
		lockCharacterForPreview(true)

		local moveVec = VEC3_ZERO
		if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up) then
			moveVec = moveVec + Vector3.new(0, 0, -1)
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down) then
			moveVec = moveVec + Vector3.new(0, 0, 1)
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then
			moveVec = moveVec + Vector3.new(-1, 0, 0)
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then
			moveVec = moveVec + Vector3.new(1, 0, 0)
		end

		if hum and hum.MoveDirection.Magnitude > 0.05 then
			moveVec = moveVec + Vector3.new(hum.MoveDirection.X, 0, hum.MoveDirection.Z)
		end

		if moveVec.Magnitude > 0.01 then
			local panSpeed = math.max(55, previewCamState.height * 0.95)
			previewCamState.focusPos = previewCamState.focusPos + moveVec.Unit * (panSpeed * dt)
		end

		V.playerMarker.CFrame = CFrame.new(root.Position + Vector3.new(0, 2.5, 0))

		local cam = workspace.CurrentCamera
		if cam then
			cam.CameraType = Enum.CameraType.Scriptable
			local camPos = Vector3.new(previewCamState.focusPos.X, previewCamState.focusPos.Y + previewCamState.height, previewCamState.focusPos.Z)
			cam.CFrame = CFrame.lookAt(camPos, previewCamState.focusPos, Vector3.new(0, 0, -1))
		end
		return
	end

	-- ===== Dẫn đường =====
	if not activeNav.active or activeNav.loading then
		if not (S.admin and (S.laneUiOpen or S.regionCreatorOpen)) then
			setArrow3DVisible(false)
			setEspSticksVisible(false)
			if #V.dots:GetChildren() > 0 then
				clearPointDots()
			end
		end
		return
	end

	if flatDist(root.Position, activeNav.destPos) <= ARRIVAL_RADIUS_STUDS then
		stopNavigation(activeNav.destName)
		return
	end

	while activeNav.currentIdx <= #activeNav.routeNodes do
		local node = activeNav.routeNodes[activeNav.currentIdx]
		local nextNodeObj = activeNav.routeNodes[activeNav.currentIdx + 1]
		local passedCur = isPointPassedOrReached(root.Position, node.pos, nextNodeObj and nextNodeObj.pos or nil)

		if not passedCur and nextNodeObj then
			local afterNextObj = activeNav.routeNodes[activeNav.currentIdx + 2]
			if isPointPassedOrReached(root.Position, nextNodeObj.pos, afterNextObj and afterNextObj.pos or nil) then
				table.insert(activeNav.visitedPoints, node.pos)
				passedCur = true
			end
		end

		if passedCur then
			table.insert(activeNav.visitedPoints, node.pos)
			if node.laneId ~= "" then
				activeNav.lockedLaneId = node.laneId
				activeNav.lockedLaneIndex = node.laneIndex
			end
			if activeNav.currentIdx < #activeNav.routeNodes then
				activeNav.currentIdx = activeNav.currentIdx + 1
			else
				break
			end
		else
			break
		end
	end

	local now = os.clock()
	if (now - activeNav.lastRecomputeClock) >= PATH_RECOMPUTE_COOLDOWN_SEC and isPlayerOffLockedRoute(root.Position) then
		activeNav.lastRecomputeClock = now
		local nodes, laneId, laneIdx = computeLaneRoute(root.Position, activeNav.destPos, activeNav.visitedPoints)
		if nodes then
			activeNav.routeNodes = nodes
			activeNav.lockedLaneId = laneId
			activeNav.lockedLaneIndex = laneIdx
			activeNav.currentIdx = 1
			activeNav.lastMarkerIdx = -1
		elseif now - (activeNav.lastLostNotify or 0) > 6 then
			activeNav.lastLostNotify = now
			notify("Route", tostring(laneId), "warn")
		end
	end

	local curNode = activeNav.routeNodes[activeNav.currentIdx] or { pos = activeNav.destPos, laneId = "", laneIndex = 0 }
	local nextNode = activeNav.routeNodes[activeNav.currentIdx + 1]
	local curPoint = curNode.pos
	local nextPointPos = nextNode and nextNode.pos or nil
	local pointFlat = Vector3.new(curPoint.X - root.Position.X, 0, curPoint.Z - root.Position.Z)

	if activeNav.currentIdx ~= activeNav.lastMarkerIdx then
		activeNav.lastMarkerIdx = activeNav.currentIdx
		rebuildPointDots(getRoutePositions(activeNav.routeNodes), activeNav.currentIdx, true)
	end

	V.activeCircle.CFrame = CFrame.new(curPoint.X, curPoint.Y - 0.35, curPoint.Z) * CFrame.Angles(0, 0, math.rad(90))
	updateArrow3DTransform(root.Position + Vector3.new(0, 6.2, 0), pointFlat)
	update2DEspSticks(root.Position, curPoint, nextPointPos)

	local remPts = math.max(0, #activeNav.routeNodes - activeNav.currentIdx)
	UI.hudMetersRow.Text = string.format("Point: %.1fm | Total: %.1fm", pointFlat.Magnitude * STUDS_TO_METERS, computeTotalRouteMetersViaPoints(root.Position))
	UI.hudPointsLeft.Text = formatRemainingPointsText(remPts)
end))

notify("LieoV BDV2", "v2.7 ready!", "success")
