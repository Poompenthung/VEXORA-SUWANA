--[[
	สคริปขี้กาก • SUWANA (VEXORA_VX 1:1 Edition)
	Universal Executor + Full Verified Suwana APIs
	Architecture: Modular ;(...)() blocks (< 120 locals per scope)
]]

if not game:IsLoaded() then
	pcall(function() game.Loaded:Wait() end)
end

-- Shut down any prior instance (both KGK & VEXORA_VX) cleanly before initializing
do
	local function callStop(fn)
		if typeof(fn) == "function" then pcall(fn) end
	end
	callStop(_G.__KIGAK_V11_GATE_STOP)
	callStop(_G.__VX_SUWANA_STOP)
	callStop(_G.__KIGAK_SUWANA_SHUTDOWN)
	task.wait(0.08)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local PathfindingService = game:GetService("PathfindingService")
local Lighting = game:GetService("Lighting")
local CollectionService = game:GetService("CollectionService")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")
local StarterGui = game:GetService("StarterGui")

local lp = Players.LocalPlayer
if not lp then
	lp = Players:GetPropertyChangedSignal("LocalPlayer") and Players.LocalPlayer or Players:GetPlayers()[1]
end

-- Shared State Container (avoids hitting Luau 200 local limit)
local S = {
	alive = true,
	conns = {},
	threads = {},
	cleanup = {},
	guiRefs = {},
	espFolder = nil,
	mode = nil,
	status = "กำลังโหลด 100%  -  พร้อมใช้งาน",
	lang = "TH",
	R = {},
	State = {
		status = "พร้อมใช้งาน",
		money = 0,
		eating = false,
		bag = {},
		bagCap = 50,
		travelBusy = false,
		travelCancel = false,
		travelGoal = nil,
		lastFarmPos = nil,
		dayModePaused = false,
		merchantPaused = false,
		pretaDmg = {},
		tigerSeen = {},
		KeyVerified = false,
		KeyExpiresAt = 0,
	},
	Inv = {
		bag = {},
		cap = 50,
		at = 0,
	},
	ModeFns = {},
	Fish = {
		auto = {},
		sell = {},
		boat = {},
	},
	Croc = {
		step = 0,
		nextAt = 0,
		moving = false,
		reloadUntil = 0,
	},
	Aim = {
		bound = false,
		target = nil,
		targetPos = nil,
	},
	MineFx = {
		denyAt = 0,
		fullAt = 0,
		qty = 0,
		full = false,
		ores = {},
	},
	VUI = {},
	Cfg = {},
	POIS = {},
}

function S.trackConn(c)
	if c then table.insert(S.conns, c) end
	return c
end

function S.spawnLoop(fn)
	local co = task.spawn(function()
		while S.alive do
			local ok, err = pcall(fn)
			if not ok and S.alive then
				-- soft guard so a single tick error never kills loops
				task.wait(0.5)
			end
			if not S.alive then break end
		end
	end)
	table.insert(S.threads, co)
	return co
end

-- =========================================================================
-- 1. UNIVERSAL EXECUTOR API WRAPPERS (typeof + pcall + fallbacks)
-- =========================================================================
local Exec = {}
S.Exec = Exec

do
	local function getFn(name)
		local ok, val = pcall(function()
			local g = typeof(getgenv) == "function" and getgenv() or _G
			return (type(g) == "table" and g[name]) or _G[name]
		end)
		if ok and typeof(val) == "function" then return val end
		return nil
	end

	Exec.getgenv = function()
		local fn = typeof(getgenv) == "function" and getgenv
		if fn then
			local ok, res = pcall(fn)
			if ok and type(res) == "table" then return res end
		end
		return _G
	end

	Exec.gethui = function()
		local fn = getFn("gethui")
		if fn then
			local ok, res = pcall(fn)
			if ok and typeof(res) == "Instance" then return res end
		end
		local okC, cg = pcall(function() return game:GetService("CoreGui") end)
		if okC and typeof(cg) == "Instance" then return cg end
		return lp and lp:FindFirstChildOfClass("PlayerGui")
	end

	Exec.getUiParent = function()
		local okP, pg = pcall(function() return lp:WaitForChild("PlayerGui", 5) end)
		if okP and typeof(pg) == "Instance" then return pg end
		return Exec.gethui()
	end

	Exec.isfile = getFn("isfile")
	Exec.readfile = getFn("readfile")
	Exec.writefile = getFn("writefile")
	Exec.isfolder = getFn("isfolder")
	Exec.makefolder = getFn("makefolder")

	function Exec.ensureFolder(path)
		if Exec.makefolder and (not Exec.isfolder or not pcall(Exec.isfolder, path)) then
			pcall(Exec.makefolder, path)
		elseif Exec.makefolder and Exec.isfolder then
			local ok, has = pcall(Exec.isfolder, path)
			if ok and not has then pcall(Exec.makefolder, path) end
		end
	end

	function Exec.readFileSafe(path)
		if not Exec.readfile then return nil end
		if Exec.isfile then
			local okE, ex = pcall(Exec.isfile, path)
			if not okE or not ex then return nil end
		end
		local ok, data = pcall(Exec.readfile, path)
		if ok and type(data) == "string" then return data end
		return nil
	end

	function Exec.writeFileSafe(path, data)
		if not Exec.writefile then return false end
		local dir = path:match("^(.+)/[^/]+$")
		if dir then Exec.ensureFolder(dir) end
		local ok = pcall(Exec.writefile, path, data)
		return ok
	end

	Exec.fireproximityprompt = getFn("fireproximityprompt")
	function Exec.triggerPrompt(prompt)
		if not prompt or not prompt:IsA("ProximityPrompt") then return false end
		local hd = tonumber(prompt.HoldDuration) or 0
		if hd >= 0.4 then
			local okHold = pcall(function()
				prompt:InputHoldBegin()
				local t0 = tick()
				while prompt.Parent and prompt.Enabled and tick() - t0 < (hd + 0.15) do
					task.wait(0.05)
				end
				prompt:InputHoldEnd()
			end)
			if okHold then return true end
		end
		if Exec.fireproximityprompt then
			local ok = pcall(Exec.fireproximityprompt, prompt)
			if ok then return true end
		end
		local okHold = pcall(function()
			prompt:InputHoldBegin()
			task.wait(math.max(hd, 0.05) + 0.05)
			prompt:InputHoldEnd()
		end)
		return okHold
	end

	local fnM1Down = getFn("mouse1press")
	local fnM1Up = getFn("mouse1release")
	local okVIM, VIM = pcall(function() return game:GetService("VirtualInputManager") end)
	function Exec.mouse1(down)
		if down then
			if fnM1Down and pcall(fnM1Down) then return true end
			if okVIM and VIM then
				pcall(function() VIM:SendMouseButtonEvent(0, 0, 0, true, game, 1) end)
				return true
			end
		else
			if fnM1Up and pcall(fnM1Up) then return true end
			if okVIM and VIM then
				pcall(function() VIM:SendMouseButtonEvent(0, 0, 0, false, game, 1) end)
				return true
			end
		end
		return false
	end

	Exec.getconnections = getFn("getconnections")
	Exec.firesignal = getFn("firesignal")
	Exec.hookmetamethod = getFn("hookmetamethod")
	Exec.getnamecallmethod = getFn("getnamecallmethod")
	Exec.checkcaller = getFn("checkcaller")
	Exec.setfpscap = getFn("setfpscap")

	function Exec.setclipboard(str)
		local s = tostring(str or "")
		local fn = getFn("setclipboard") or getFn("toclipboard")
		if fn and pcall(fn, s) then return true end
		local clipTbl = Exec.getgenv().Clipboard or _G.Clipboard
		if type(clipTbl) == "table" and typeof(clipTbl.set) == "function" then
			if pcall(clipTbl.set, s) then return true end
		end
		return false
	end

	local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	function Exec.b64Encode(data)
		data = tostring(data or "")
		local out = {}
		for i = 1, #data, 3 do
			local b1 = string.byte(data, i) or 0
			local b2 = string.byte(data, i + 1)
			local b3 = string.byte(data, i + 2)
			local n = b1 * 65536 + (b2 or 0) * 256 + (b3 or 0)
			out[#out + 1] = string.sub(B64_CHARS, math.floor(n / 262144) % 64 + 1, math.floor(n / 262144) % 64 + 1)
			out[#out + 1] = string.sub(B64_CHARS, math.floor(n / 4096) % 64 + 1, math.floor(n / 4096) % 64 + 1)
			out[#out + 1] = b2 and string.sub(B64_CHARS, math.floor(n / 64) % 64 + 1, math.floor(n / 64) % 64 + 1) or "="
			out[#out + 1] = b3 and string.sub(B64_CHARS, n % 64 + 1, n % 64 + 1) or "="
		end
		return table.concat(out)
	end

	function Exec.b64Decode(s)
		local lut = {}
		for i = 1, #B64_CHARS do lut[string.sub(B64_CHARS, i, i)] = i - 1 end
		s = tostring(s or ""):gsub("[^%w%+%/%=]", "")
		local out = {}
		for i = 1, #s, 4 do
			local a = lut[string.sub(s, i, i)] or 0
			local b = lut[string.sub(s, i + 1, i + 1)] or 0
			local cch = string.sub(s, i + 2, i + 2)
			local dch = string.sub(s, i + 3, i + 3)
			local c = lut[cch] or 0
			local d = lut[dch] or 0
			out[#out + 1] = string.char(a * 4 + math.floor(b / 16))
			if cch ~= "=" then out[#out + 1] = string.char((b % 16) * 16 + math.floor(c / 4)) end
			if dch ~= "=" then out[#out + 1] = string.char((c % 4) * 64 + d) end
		end
		return table.concat(out)
	end

	function Exec.newDrawing(kind)
		local drw = Exec.getgenv().Drawing or _G.Drawing
		if type(drw) == "table" and typeof(drw.new) == "function" then
			local ok, obj = pcall(drw.new, kind)
			if ok and obj then return obj end
		end
		return nil
	end
end

-- =========================================================================
-- 2. COMPLETE CONFIG & PERSISTENCE (100% VEXORA_VX Keys + Defaults)
-- =========================================================================
do
	local DefaultOres = {
		copper = true,
		iron = true,
		gold = false,
		diamond = false,
		emerald = false,
		chad = true,
		ruby = true,
		sapphire = true,
		leklai = true,
		nagagem = true,
	}
	local DefaultUsedCodes = {
		["RELEASE"] = true, ["SORRY"] = true, ["1KPLAYER"] = true, ["10KVISITS"] = true,
		["BETAGAME"] = true, ["100KVISITS"] = true, ["SHUTDOWN"] = true, ["100KMONEY"] = true,
		["UPDATE1"] = true, ["IMSORRYAIYA"] = true, ["SORRYSLOW"] = true, ["1000JOINS"] = true,
		["SORRYX2"] = true, ["99REROLL"] = true, ["DEMONHORSE"] = true, ["ILOVEAIYA"] = true,
		["SORRYAIYA2"] = true,
	}

	local Defaults = {
		-- Combat / Hunt / Magic
		CrocFight = false,
		HuntBoar = false,
		HuntTiger = false,
		HuntPreta = false,
		TigerWatch = true,
		CrocMove = true,
		CrocBreak = true,
		AutoReload = true,
		CrocWeapon = "Auto",
		CrocRadius = 60,
		CrocFleeHp = 45,
		SpellChain = false,
		InvisKeep = false,
		AutoSpell = false,
		AutoSpellAlways = false,
		AutoSpellTransform = false,
		AutoMeditate = false,
		MeditateZone = "lv3",
		AutoTrain = true,

		-- Fishing
		AutoFish = false,
		AutoFishCast = true,
		FishRod = "",
		FishBoat = false,
		FishBoatSpot = false,
		FishBoatCustom = nil,
		FishSellAuto = false,
		FishSellAt = 45,
		FishSellReturn = true,
		FishSellCommon = true,
		FishSellRare = true,
		FishSellEpic = true,

		-- Farm Jobs
		FarmMode = "Mine",
		Mine = false,
		MineSite = "cave",
		RedZone = "all",
		MinePreset = "balanced",
		FastMineAnim = false,
		MineSpeedPct = 100,
		MineJitterMs = 120,
		MineNodeDelayMs = 280,
		MineSmoothTurn = true,
		MineRandomBreak = true,
		MineNaturalPick = true,
		MineRareFirst = false,
		MineRareFirstOrig = false,
		MineWalkBetween = true,
		PickTarget = 0,
		AutoForge = false,
		AvoidPlayers = true,
		AvoidRadius = 35,
		ResetWhenFull = false,
		MineWatch = true,
		MineWatchStill = 15,
		MineWatchRecover = true,
		MineWatchReset = false,
		Ores = DefaultOres,

		DayLoop = false,
		DayTrap = false,
		DayHerb = false,
		DayGrave = false,
		DayEle = false,

		Trap = false,
		Herb = false,
		Herb_basil = true,
		Herb_chili = true,
		Herb_mushroom = true,
		Herb_turmeric = true,
		WoodLead = 0, -- Wood jitter/precision lead

		Grave = false,
		GraveSkipCheap = false,
		Elephant = false,

		Wood = false,
		WoodDelayMs = 400,
		WoodJitterMs = 35,

		Sweep = false,
		SweepDelayMs = 450,

		Rice = false,
		RiceClaim = true,
		RicePlant = true,
		RiceHarvest = true,
		RiceBuySeeds = true,
		SeedBuy = 25,
		RiceDelayMs = 250,

		Train = false,
		TrainLine = "Auto",
		TrainStrength = false,
		TrainDurability = false,
		TrainAgility = false,
		TrainStamina = false,
		TrainPromote = true,
		TrainQuest = true,
		TrainRestAt = 60,
		TrainRestTo = 8,

		-- Sell & Rewards
		AutoBuyGear = false,
		MoneyKeepK = 2,
		BuyAmmoPacks = 2,
		BuyTrapQty = 5,
		BuyRiceQty = 15,
		BuyWaterQty = 15,
		FoodBuyQty = 15,
		NoSell = {},
		SellWhenFull = true,
		AutoSell = false,
		SellEvery = 90,
		AutoDaily = true,
		UsedCodes = DefaultUsedCodes,
		RedeemedCodes = {},

		-- Merchant Invest
		MerchantAuto = false,
		MerchantThreshold = 1000000,

		-- Advanced Settings
		AutoEat = true,
		AutoBuyFood = false,
		WalkBoost = 16,
		EatBelow = 70,
		DrinkBelow = 60,

		HorseRide = true,
		HorseSkin = "demon",
		HorseSkinFxOnly = false,
		TravelMode = "tween",
		TweenSpeed = 50,
		DragonWater = true,
		RespawnBack = true,
		HorseBoost = true,
		HorseSpeed = 100,
		HorseMinDist = 120,
		PreferredSpawnTown = "",

		BoatWarp = true,
		BoatBoost = true,
		BoatSpeed = 170,

		HideUsername = true,
		NoRain = true,
		WarpNearCheck = true,
		AdminHop = true,
		AntiAFK = true,
		UIScaleAuto = true,

		-- Aimbot
		AimOn = false,
		AimWho = "Animals",
		AimPlayers = false,
		AimAnimals = true,
		AimWhen = "Hold",
		AimPart = "Head",
		AimVis = true,
		AimGuard = true,
		AimCircle = true,
		AimFov = 150,
		AimDist = 200,
		AimSmooth = 0,

		-- Stamina / Fake Name / Visuals
		InfStamina = true,
		Sprint = true,
		FakeName = true,
		FakeNameText = "สคริปขี้กาก",
		RainbowName = false,
		RainbowBorder = false,
		RainbowSpeed = 6,
		Fullbright = false,
		NoBlur = false,
		CustomFOV = false,
		ViewFOV = 80,
		UnlockZoom = true,
		MaxZoom = 120,

		-- ESP & Lag
		ESPDist = 400,
		ESPHunt = false,
		ESPTiger = false,
		ESPCroc = false,
		ESPBoss = false,
		ESPOre = false,
		ESPHerb = false,
		ESPTree = false,
		ESPNpc = false,
		ESPPlayer = false,
		ESPPlayerDist = 1500,
		BoostFPS = false,
		MenuToggleKeyName = "RightShift",
	}

	local RUN_TOGGLES = {
		"Mine", "Wood", "Rice", "Sweep", "Train", "AutoFish", "FishBoat",
		"Trap", "Herb", "Grave", "Elephant", "DayLoop",
		"HuntBoar", "HuntTiger", "CrocFight", "HuntPreta",
		"TrainStrength", "TrainDurability", "TrainAgility", "TrainStamina",
	}
	local RUN_TOGGLE_SET = {}
	for _, k in ipairs(RUN_TOGGLES) do RUN_TOGGLE_SET[k] = true end

	local function resetRunToggles()
		for _, k in ipairs(RUN_TOGGLES) do S.Cfg[k] = false end
	end

	local function copyVal(v)
		if type(v) ~= "table" then return v end
		local copy = {}
		for ik, iv in pairs(v) do copy[ik] = copyVal(iv) end
		return copy
	end

	S.Defaults = Defaults
	for k, v in pairs(Defaults) do S.Cfg[k] = copyVal(v) end

	S.MineKeepOres = {
		leklai = false, nagagem = false, sapphire = false, ruby = false, chad = false,
		emerald = false, diamond = false, gold = false, iron = false, copper = false,
	}

	S.MinePresets = {
		legit   = { FastMineAnim = false, MineSpeedPct = 100, MineJitterMs = 200, MineNodeDelayMs = 520, MineSmoothTurn = true,  MineRandomBreak = true,  MineNaturalPick = true  },
		balanced= { FastMineAnim = false, MineSpeedPct = 100, MineJitterMs = 120, MineNodeDelayMs = 280, MineSmoothTurn = true,  MineRandomBreak = true,  MineNaturalPick = true  },
		fast    = { FastMineAnim = true,  MineSpeedPct = 135, MineJitterMs = 30,  MineNodeDelayMs = 90,  MineSmoothTurn = false, MineRandomBreak = false, MineNaturalPick = false },
	}

	function S.applyMinePreset(id)
		local p = S.MinePresets[id]
		S.Cfg.MinePreset = id
		if p then
			for k, v in pairs(p) do S.Cfg[k] = v end
		end
		S.save()
	end

	local function applyDecodedConfig(dec, skipPersonalCodes)
		local applied = 0
		if type(dec) ~= "table" then return 0 end
		for k, v in pairs(dec) do
			if k == "_KeepOres" and type(v) == "table" then
				for okk, ov in pairs(v) do
					if S.MineKeepOres[okk] ~= nil then S.MineKeepOres[okk] = (ov == true) end
				end
			elseif S.Defaults[k] ~= nil and not (skipPersonalCodes and (k == "UsedCodes" or k == "RedeemedCodes")) then
				if type(S.Defaults[k]) == "table" and type(v) == "table" then
					local dst = {}
					if k == "NoSell" then
						for _, item in ipairs(v) do table.insert(dst, item) end
						for kk, vv in pairs(v) do if type(kk) == "string" then dst[kk] = vv end end
					else
						for dk, dv in pairs(S.Defaults[k]) do dst[dk] = dv end
						for kk, vv in pairs(v) do dst[kk] = vv end
					end
					S.Cfg[k] = dst
					applied = applied + 1
				elseif type(v) == type(S.Defaults[k]) or k == "PickTarget" then
					S.Cfg[k] = v
					applied = applied + 1
				end
			end
		end
		return applied
	end

	local function applySideEffects()
		if S.QoL then
			if type(S.QoL.applyHorseSkin) == "function" then pcall(S.QoL.applyHorseSkin) end
			if type(S.QoL.applySmoothMode) == "function" then pcall(S.QoL.applySmoothMode, S.Cfg.BoostFPS == true) end
		end
		if S.VUI and type(S.VUI.refreshAll) == "function" then
			pcall(S.VUI.refreshAll, true)
		end
	end

	local CFG_PATH = "VEXORA/suwana_cfg.json"
	function S.save()
		pcall(function()
			local payload = {}
			for k, v in pairs(S.Cfg) do payload[k] = v end
			payload._KeepOres = S.MineKeepOres
			Exec.writeFileSafe(CFG_PATH, HttpService:JSONEncode(payload))
		end)
	end

	function S.load()
		local raw = Exec.readFileSafe(CFG_PATH)
		if not raw then return end
		local ok, dec = pcall(function() return HttpService:JSONDecode(raw) end)
		if not ok or type(dec) ~= "table" then return end
		applyDecodedConfig(dec, false)
		resetRunToggles()
	end

	function S.exportConfig()
		local cfgOut = {}
		for k, v in pairs(S.Cfg) do
			if k ~= "UsedCodes" and k ~= "RedeemedCodes" then
				cfgOut[k] = RUN_TOGGLE_SET[k] and false or copyVal(v)
			end
		end
		local payload = {
			v = 1,
			hub = "KIGAK_SUWANA",
			cfg = cfgOut,
			keepOres = copyVal(S.MineKeepOres),
		}
		local ok, jsonStr = pcall(function() return HttpService:JSONEncode(payload) end)
		if not ok or type(jsonStr) ~= "string" then return nil end
		return "KIGAK1:" .. Exec.b64Encode(jsonStr)
	end

	function S.importConfig(rawStr)
		local s = tostring(rawStr or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if s == "" then return false, "กรุณาวางโค้ด Config ก่อน" end
		local jsonStr = s
		if string.sub(s, 1, 8) == "KIGAK1:" then
			jsonStr = Exec.b64Decode(string.sub(s, 9))
		end
		local ok, dec = pcall(function() return HttpService:JSONDecode(jsonStr) end)
		if not ok or type(dec) ~= "table" then
			return false, "รูปแบบโค้ด Config ไม่ถูกต้อง"
		end
		if S.Travel and type(S.Travel.stop) == "function" then pcall(S.Travel.stop, true) end
		local cfgTbl = (type(dec.cfg) == "table") and dec.cfg or dec
		local oresTbl = (type(dec.keepOres) == "table") and dec.keepOres or dec._KeepOres
		local count = applyDecodedConfig(cfgTbl, true)
		if type(oresTbl) == "table" then
			for okk, ov in pairs(oresTbl) do
				if S.MineKeepOres[okk] ~= nil then S.MineKeepOres[okk] = (ov == true) end
			end
		end
		if count == 0 then
			return false, "ไม่พบค่าตั้งค่าที่ใช้งานได้ในโค้ดนี้"
		end
		resetRunToggles()
		S.save()
		applySideEffects()
		return true, count
	end

	function S.resetConfig(preserveCodes)
		if S.Travel and type(S.Travel.stop) == "function" then pcall(S.Travel.stop, true) end
		local savedUsed = (preserveCodes ~= false) and copyVal(S.Cfg.UsedCodes) or nil
		local savedRedeemed = (preserveCodes ~= false) and copyVal(S.Cfg.RedeemedCodes) or nil
		for k, v in pairs(S.Defaults) do
			S.Cfg[k] = copyVal(v)
		end
		if savedUsed then S.Cfg.UsedCodes = savedUsed end
		if savedRedeemed then S.Cfg.RedeemedCodes = savedRedeemed end
		for okk in pairs(S.MineKeepOres) do
			S.MineKeepOres[okk] = false
		end
		resetRunToggles()
		S.save()
		if S.VUI and type(S.VUI.setStatus) == "function" then pcall(S.VUI.setStatus, "พร้อมใช้งาน") end
		applySideEffects()
		return true
	end
	S.load()
end

-- =========================================================================
-- 3. THEME & OBSIDIAN CHROME STATUS / TOAST FACADE (S.VUI)
-- =========================================================================
;(function()
	local VUI = S.VUI
	VUI.Theme = {
		WindowBg      = Color3.fromRGB(13, 14, 18),
		SidebarBg     = Color3.fromRGB(11, 12, 16),
		PanelBg       = Color3.fromRGB(19, 21, 27),
		CardHeaderBg  = Color3.fromRGB(24, 26, 34),
		ControlBg     = Color3.fromRGB(26, 28, 36),
		ControlHover  = Color3.fromRGB(36, 40, 50),
		DropdownBg    = Color3.fromRGB(18, 20, 25),
		Border        = Color3.fromRGB(42, 46, 58),
		ControlBorder = Color3.fromRGB(60, 66, 82),
		Divider       = Color3.fromRGB(31, 34, 44),
		ChromeBright  = Color3.fromRGB(250, 251, 255),
		ChromeMid     = Color3.fromRGB(192, 198, 212),
		ChromeDark    = Color3.fromRGB(92, 98, 114),
		Accent        = Color3.fromRGB(240, 244, 255),
		AccentGlow    = Color3.fromRGB(224, 232, 250),
		ActiveNav     = Color3.fromRGB(30, 33, 43),
		BadgeBg       = Color3.fromRGB(23, 25, 33),
		BadgeBorder   = Color3.fromRGB(66, 72, 90),
		SwitchOff     = Color3.fromRGB(38, 41, 51),
		SwitchOn      = Color3.fromRGB(240, 244, 255),
		ThumbOff      = Color3.fromRGB(148, 154, 170),
		ThumbOn       = Color3.fromRGB(14, 15, 20),
		TextMain      = Color3.fromRGB(246, 248, 253),
		TextMuted     = Color3.fromRGB(178, 184, 200),
		TextHeader    = Color3.fromRGB(242, 244, 252),
		ActiveGreen   = Color3.fromRGB(74, 222, 128),
		Danger        = Color3.fromRGB(228, 76, 88),
	}
	local T = VUI.Theme

	local uiParent = Exec.getUiParent()
	for _, container in ipairs({ uiParent, lp and lp:FindFirstChildOfClass("PlayerGui"), Exec.gethui() }) do
		if typeof(container) == "Instance" then
			for _, gName in ipairs({ "VEXORA_VX", "KigakSMenu", "KigakNotify", "SuwanaDarkMenu", "UnifiedDarkMenu", "KIGAK_V11_KEY_GATE", "KIGAK_V11_LOADING" }) do
				while true do
					local old = container:FindFirstChild(gName)
					if not old then break end
					pcall(function() old:Destroy() end)
					if old.Parent then break end
				end
			end
		end
	end

	local notifyGui = Instance.new("ScreenGui")
	notifyGui.Name = "KigakNotify"
	notifyGui.ResetOnSpawn = false
	notifyGui.IgnoreGuiInset = true
	notifyGui.DisplayOrder = 110
	notifyGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	notifyGui.Parent = uiParent
	S.guiRefs.notifyGui = notifyGui

	local camNow = workspace.CurrentCamera
	local nVp = camNow and camNow.ViewportSize or Vector2.new(1280, 720)
	local nCompact = UserInputService.TouchEnabled or nVp.X < 920 or nVp.Y < 560
	local notifHolder = Instance.new("Frame")
	notifHolder.Name = "Notifications"
	notifHolder.AnchorPoint = Vector2.new(0.5, 0)
	notifHolder.Position = UDim2.new(0.5, 0, 0, nCompact and 10 or 44)
	notifHolder.Size = UDim2.fromOffset(math.min(nCompact and 260 or 310, math.max(200, nVp.X - 40)), 10)
	notifHolder.BackgroundTransparency = 1
	notifHolder.ZIndex = 100
	notifHolder.Parent = notifyGui

	local nLay = Instance.new("UIListLayout")
	nLay.Padding = UDim.new(0, 6)
	nLay.SortOrder = Enum.SortOrder.LayoutOrder
	nLay.HorizontalAlignment = Enum.HorizontalAlignment.Center
	nLay.VerticalAlignment = Enum.VerticalAlignment.Top
	nLay.Parent = notifHolder

	function VUI.notify(msg, dur)
		if not S.alive or not notifHolder.Parent then return end
		task.spawn(function()
			local card = Instance.new("Frame")
			card.Size = UDim2.new(1, 0, 0, 36)
			card.AutomaticSize = Enum.AutomaticSize.Y
			card.BackgroundColor3 = T.PanelBg
			card.BackgroundTransparency = 0.06
			card.ZIndex = 101
			card.Parent = notifHolder

			local uc = Instance.new("UICorner")
			uc.CornerRadius = UDim.new(0, 9)
			uc.Parent = card

			local us = Instance.new("UIStroke")
			us.Color = T.ChromeBright
			us.Thickness = 1.2
			us.Transparency = 0.2
			us.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			us.Parent = card

			local pad = Instance.new("UIPadding")
			pad.PaddingTop = UDim.new(0, 8)
			pad.PaddingBottom = UDim.new(0, 8)
			pad.PaddingLeft = UDim.new(0, 12)
			pad.PaddingRight = UDim.new(0, 12)
			pad.Parent = card

			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.fromScale(1, 0)
			lbl.AutomaticSize = Enum.AutomaticSize.Y
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.GothamBold
			lbl.TextSize = 13
			lbl.LineHeight = 1.15
			lbl.TextColor3 = T.TextMain
			lbl.TextWrapped = true
			lbl.Text = tostring(msg)
			lbl.ZIndex = 102
			lbl.Parent = card

			local nScale = Instance.new("UIScale")
			nScale.Scale = 0.88
			nScale.Parent = card
			TweenService:Create(nScale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

			task.wait(dur or 3)
			if card and card.Parent then
				pcall(function()
					TweenService:Create(card, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 }):Play()
					TweenService:Create(us, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Transparency = 1 }):Play()
					TweenService:Create(lbl, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { TextTransparency = 1 }):Play()
					TweenService:Create(nScale, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Scale = 0.92 }):Play()
					task.wait(0.26)
					card:Destroy()
				end)
			end
		end)
	end

	VUI.refreshHooks = {}
	function VUI.refreshAll(forceAll)
		for _, fn in ipairs(VUI.refreshHooks) do
			pcall(fn, forceAll)
		end
	end

	VUI.setStatus = function(txt)
		S.status = tostring(txt or "")
		S.State.status = S.status
		if type(VUI.onStatusChanged) == "function" then
			pcall(VUI.onStatusChanged, S.status)
		end
	end

	function VUI.setOpen(open)
		if type(VUI.onSetOpen) == "function" then
			pcall(VUI.onSetOpen, open)
		end
	end
end)()

-- =========================================================================
-- 4. REMOTES, GAME DATABASES & POIs (100% Verified from Suwana)
-- =========================================================================
;(function()
	local function findRemote(...)
		local cur = ReplicatedStorage
		for i = 1, select("#", ...) do
			if not cur then return nil end
			local seg = select(i, ...)
			cur = cur:FindFirstChild(seg)
		end
		return cur
	end
	S.rem = findRemote

	local R = S.R
	R.Swing         = findRemote("MiningSystem", "Remotes", "SwingRequest")
	R.MineFx        = findRemote("MiningSystem", "Remotes", "Fx")
	R.WoodReq       = findRemote("WoodcuttingSystem", "Remotes", "Request")
	R.WoodEvt       = findRemote("WoodcuttingSystem", "Remotes", "Event")
	R.RiceAct       = findRemote("RiceFarm", "Remotes", "Action")
	R.RiceShop      = findRemote("RiceFarm", "Remotes", "Shop")
	R.RiceMenu      = findRemote("RiceFarm", "Remotes", "PlotMenu")
	R.FishAct       = findRemote("Fishing", "Remotes", "Action")
	R.TrapAct       = findRemote("FishingExpansion", "Remotes", "TrapAction")
	R.TrapSync      = findRemote("FishingExpansion", "Remotes", "TrapSync")
	R.FishShopTrade = findRemote("FishShop", "Trade")
	R.FishBuyer     = findRemote("FishBuyer", "Trade")
	R.RodShop       = findRemote("FishingRodSystem", "Remotes", "Shop")
	R.ItemTrade     = findRemote("ItemBuyer", "Trade")
	R.BagAct        = findRemote("ThaiBag", "Remotes", "Action")
	R.BagSync       = findRemote("ThaiBag", "Remotes", "Sync")
	R.GroceryBuy    = findRemote("GrocerySalesman", "Buy")
	R.GroceryPick   = findRemote("GrocerySalesman", "BuyPickaxe")
	R.ForgeUpgrade  = findRemote("PickaxeForge", "Upgrade")
	R.WeaponTrade   = findRemote("WeaponShop", "Trade")
	R.CultReq       = findRemote("PhysicalCultivation", "Remotes", "Request")
	R.CultEvt       = findRemote("PhysicalCultivation", "Remotes", "Event")
	R.Rewards       = findRemote("PlayerRewards", "Remotes", "Request")
	R.GetBalance    = findRemote("MoneySystem", "GetBalance")
	R.MoneyEvt      = findRemote("MoneySystem", "MoneyChanged")
	R.GunFire       = findRemote("RevolverGun", "Fire")
	R.GunReload     = findRemote("RevolverGun", "Reload")
	R.RangeFire     = findRemote("RangedWeapons", "Remotes", "Fire")
	R.RangeReload   = findRemote("RangedWeapons", "Remotes", "Reload")
	R.RangeDraw     = findRemote("RangedWeapons", "Remotes", "Draw")
	R.SwordSlash    = findRemote("SwordWeapon", "Slash")
	R.TigerSword    = findRemote("TigerRankSword", "Action")
	R.PretaStruggle = findRemote("PretaBoss", "Remotes", "Struggle")
	R.TempleSit     = findRemote("TempleMeditationRemote")
	R.MysterySit    = findRemote("MysteryMeditation", "Action")
	R.SpellTrainUpd = findRemote("SpellTeacher", "TrainingUpdate")
	R.SpellTrainIn  = findRemote("SpellTeacher", "TrainingInput")
	R.HorseReq      = findRemote("HorseMarket", "Request")
	R.HorseDismount = findRemote("HorseRide", "DismountRequest")
	R.HorseThrottle = findRemote("HorseRide", "ThrottleState")
	R.CombatInput   = findRemote("Combat", "Remotes", "CombatInput")
	R.SkillAct      = findRemote("SkillHotbar", "Remotes", "Action")
	R.BoatAct       = findRemote("BoatSystem", "Remotes", "BoatAction")
	R.EmInfo        = findRemote("ElephantMission", "Remotes", "GetInfo")
	R.EmRent        = findRemote("ElephantMission", "Remotes", "Rent")
	R.EmAct         = findRemote("ElephantMission", "Remotes", "Action")
	R.EmState       = findRemote("ElephantMission", "Remotes", "State")
	R.GraveReq      = findRemote("GraveDigging", "Remotes", "Request")
	R.GraveEvt      = findRemote("GraveDigging", "Remotes", "Event")
	R.SpawnSelect   = findRemote("SpawnRemotes", "SpawnSelect")
	R.DrownDmg      = findRemote("DrownDamage")

	-- Safe Game Require Cache
	pcall(function() S.FishDB = require(ReplicatedStorage.Fishing.FishDB) end)
	pcall(function() S.ItemDB = require(ReplicatedStorage.ThaiBag.ItemDB) end)
	pcall(function() S.SpellDB = require(ReplicatedStorage.MagicSpells.SpellDB) end)
	pcall(function() S.OreConfig = require(ReplicatedStorage.MiningSystem.OreConfig) end)
	pcall(function() S.GraveConfig = require(ReplicatedStorage.GraveDigging.GraveConfig) end)
	pcall(function() S.RiceConfig = require(ReplicatedStorage.RiceFarm.Config) end)
	pcall(function() S.TrapConfig = require(ReplicatedStorage.FishingExpansion.Config) end)
	pcall(function() S.MapData = require(ReplicatedStorage.MapSystem.MapData) end)

	S.GUNS = { FlintlockMusket = 70000, SawedOffShotgun = 60000, Revolver = 50000, Bow = 15000 }
	S.AMMO = {
		FlintlockMusket = { "MusketLoaded", "MusketAmmo" },
		SawedOffShotgun = { "ShotgunLoaded", "ShotgunAmmo" },
		Revolver        = { "RevolverLoaded", "RevolverAmmo" },
		Bow             = { "Arrows" },
	}

	S.pickLv = {
		{ level = 1,  model = "Lv1",  tool = "Pickaxe",          nameTh = "อีเต้อขุดแร่",   power = 20,  price = 300,    unlock = " · ปลดล็อก เพชร, แร่ทองแดง, แร่เหล็ก, แร่ทองคำ, มรกต" },
		{ level = 2,  model = "Lv2",  tool = "Pickaxe_Gold",     nameTh = "อีเต้อทอง",      power = 30,  price = 2000,   unlock = "" },
		{ level = 3,  model = "Lv3",  tool = "Pickaxe_Ruby",     nameTh = "อีเต้อทับทิม",   power = 40,  price = 5000,   unlock = "" },
		{ level = 4,  model = "Lv4",  tool = "Pickaxe_Diamond",  nameTh = "อีเต้อเพชร",     power = 55,  price = 10000,  unlock = " · ปลดล็อก ชาดผาแดง" },
		{ level = 5,  model = "Lv5",  tool = "Pickaxe_Emerald",  nameTh = "อีเต้อมรกต",     power = 70,  price = 20000,  unlock = "" },
		{ level = 6,  model = "Lv6",  tool = "Pickaxe_Obsidian", nameTh = "อีเต้อนิลกาฬ",   power = 95,  price = 35000,  unlock = " · ปลดล็อก ทับทิมสยาม" },
		{ level = 7,  model = "Lv7",  tool = "Pickaxe_Magma",    nameTh = "อีเต้อเพลิงลาวา", power = 120, price = 55000,  unlock = " · ปลดล็อก ไพลินจันท์" },
		{ level = 8,  model = "Lv8",  tool = "Pickaxe_Thunder",  nameTh = "อีเต้ออัสนี",    power = 155, price = 85000,  unlock = " · ปลดล็อก เหล็กไหล" },
		{ level = 9,  model = "Lv9",  tool = "Pickaxe_Garuda",   nameTh = "อีเต้อครุฑทอง",  power = 200, price = 130000, unlock = "" },
		{ level = 10, model = "Lv10", tool = "Pickaxe_Naga",     nameTh = "อีเต้อพญานาค",   power = 250, price = 200000, unlock = " · ปลดล็อก แก้วมณีนาคราช" },
	}

	S.rodDB = {
		{ id = "FishingRod_Starter",     nameTh = "เบ็ดไม้ไผ่มือใหม่",  luck = 0.2,  price = 5000,    rank = 5000 },
		{ id = "FishingRod_Select",      nameTh = "เบ็ดไม้ไผ่คัดพิเศษ", luck = 0.7,  price = 15000,   rank = 15000 },
		{ id = "FishingRod_Fiber",       nameTh = "เบ็ดไฟเบอร์กลาส",    luck = 1.5,  price = 25000,   rank = 25000 },
		{ id = "FishingRod_Carbon",      nameTh = "เบ็ดคาร์บอนทองคำ",   luck = 2.5,  price = 50000,   rank = 50000 },
		{ id = "FishingRod_Forest",      nameTh = "เบ็ดป่าพงไพร",       luck = 0.3,  price = 80000,   rank = 1080000 },
		{ id = "FishingRod_Thunder",     nameTh = "เบ็ดอัสนี",          luck = 0.4,  price = 95000,   rank = 1095000 },
		{ id = "FishingRod_Abyss",       nameTh = "เบ็ดสมุทรลึก",       luck = 0.5,  price = 120000,  rank = 1120000 },
		{ id = "FishingRod_RoyalBamboo", nameTh = "เบ็ดไผ่ทองหลวง",    luck = 0.6,  price = 150000,  rank = 1150000 },
		{ id = "FishingRod_Moon",        nameTh = "เบ็ดจันทรา",         luck = 0.7,  price = 200000,  rank = 1200000 },
		{ id = "FishingRod_Ember",       nameTh = "เบ็ดลาวา",           luck = 0.8,  price = 250000,  rank = 1250000 },
		{ id = "FishingRod_Frost",       nameTh = "เบ็ดน้ำแข็งสีคราม",   luck = 0.9,  price = 300000,  rank = 1300000 },
		{ id = "FishingRod_Garuda",      nameTh = "เบ็ดครุฑทอง",        luck = 1.0,  price = 400000,  rank = 1400000 },
		{ id = "FishingRod_Lotus",       nameTh = "เบ็ดดอกบัว",         luck = 1.15, price = 500000,  rank = 1500000 },
		{ id = "FishingRod_Naga",        nameTh = "เบ็ดพญานาค",         luck = 1.3,  price = 700000,  rank = 1700000 },
	}
	S.rodRank = {}
	for _, rd in ipairs(S.rodDB) do S.rodRank[rd.id] = rd.rank end

	-- 75 POIs matching step_460.json by category
	S.POI_Groups = {
		{
			cat = "ร้านอาคม (ราคา · ยศ)",
			header = "ร้านอาคม · กดเพื่อไป (กดซ้ำ = ยกเลิก)",
			items = {
				{ name = "ครูอาคมพื้นฐาน · 2 อาคม",         pos = Vector3.new(-187, 32, -344),   path = { "อาคมพื้นฐาน" }, desc = { "ครูอาคมพื้นฐาน · ไม่ต้องใช้ยศ", "- อาคมหายตัว · 30,000", "- อาคมวิ่งไว · 35,000" } },
				{ name = "ครูอาคมระดับกลาง · ยศพัน+ · 3 อาคม", pos = Vector3.new(1399, 16, -323), path = { "อาคมระดับกลาง" }, desc = { "ครูอาคมระดับกลาง · ยศพัน+", "- อาคมควายธนู · 60,000", "- อาคมคงกระพัน · 60,000", "- อาคมเรียกซอมบี้ดิน · 80,000" } },
				{ name = "ครูอาคมระดับสูง · ยศเจ้าพระยา+ · 3 อาคม", pos = Vector3.new(490, 4, -1434), path = { "อาคมระดับสูง" }, desc = { "ครูอาคมระดับสูง · ยศเจ้าพระยา+", "- อาคมมหาอุด · 120,000", "- อาคมวาโทโนอะมะมะวาวา · 150,000", "- อาคมเสือสมิง/พญานาค" } },
				{ name = "เกจิอาจารย์ (สักยันต์) · ยศหลวง+",  pos = Vector3.new(1180, 61, -945), path = { "เกจิอาจารย์" }, desc = { "ตำหนักสักยันต์ · ยศหลวง+ · นั่งสมาธิครบ 1 ชม.", "- สักยันต์เสริมพลังถาวร · 50,000" } },
				{ name = "แท่นอัญเชิญ (สุ่มม้า/ดาบ)",         pos = Vector3.new(-155, 25, -455), path = { "SUWANA_Mystic_Summoning_Shrine" }, desc = { "แท่นอัญเชิญอาคม (GachaShrine)", "- สุ่มม้านิลมังกร / ดาบเสือยศ" } },
			},
		},
		{
			cat = "เมือง (แผนที่ใหม่)",
			header = "เมือง (แผนที่ใหม่) · กดซ้ำ = ยกเลิก",
			items = {
				{ name = "เมือง: เมืองหลวงโชขึ้นนิ", pos = Vector3.new(356, 60, -2299),   poiId = "chokhuenni", path = { "SUWANA_TownMarkers", "TownMarker_chokhuenni" } },
				{ name = "เมือง: เมืองหลัก Suwana",   pos = Vector3.new(433, 60, -2143),   poiId = "mainsuwana", path = { "SUWANA_TownMarkers", "TownMarker_mainsuwana" } },
				{ name = "เมือง: เมืองสุวรรณ",       pos = Vector3.new(-67, 60, -150),    poiId = "suwanna",    path = { "SUWANA_TownMarkers", "TownMarker_suwanna" } },
				{ name = "เมือง: ไร่อ้อยปลายนา",     pos = Vector3.new(-3146, 60, 7377),  poiId = "farm",       path = { "SUWANA_TownMarkers", "TownMarker_farm" } },
				{ name = "เมือง: บ้านริมบึง",         pos = Vector3.new(4736, 60, -691),   poiId = "lake",       path = { "SUWANA_TownMarkers", "TownMarker_lake" } },
				{ name = "เมือง: หมู่บ้านพรานป่า",   pos = Vector3.new(-4545, 60, 3531),  poiId = "hunter",     path = { "SUWANA_TownMarkers", "TownMarker_hunter" } },
				{ name = "เมือง: น้ำตกตะวันตก",       pos = Vector3.new(-4254, 60, -300),  poiId = "waterfall",  path = { "SUWANA_TownMarkers", "TownMarker_waterfall" } },
				{ name = "เมือง: เหมืองผาแดง",       pos = Vector3.new(-5244, 220, -3750), poiId = "mine",       path = { "SUWANA_TownMarkers", "TownMarker_mine" } },
				{ name = "เมือง: ทุ่งนาเกลือ",       pos = Vector3.new(5000, 60, 3000),   poiId = "salt",       path = { "SUWANA_TownMarkers", "TownMarker_salt" } },
				{ name = "เมือง: ท่าเรือปากน้ำ",     pos = Vector3.new(0, 60, 11900),     poiId = "port",       path = { "SUWANA_TownMarkers", "TownMarker_port" } },
				{ name = "เมือง: วัดดอยเมฆ",         pos = Vector3.new(834, 483, -5306),  poiId = "temple",     path = { "SUWANA_TownMarkers", "TownMarker_temple" } },
				{ name = "เมือง: ค่ายโจรป่าตะวันออก", pos = Vector3.new(3146, 60, 5630),  poiId = "bandit",     path = { "SUWANA_TownMarkers", "TownMarker_bandit" } },
				{ name = "เมือง: เมืองร้างปล่องฟ้า",  pos = Vector3.new(4815, 60, 7613),  poiId = "crater",     path = { "SUWANA_TownMarkers", "TownMarker_crater" } },
				{ name = "เมือง: ป้อมด่านเหนือ",      pos = Vector3.new(5943, 60, -6957), poiId = "fort",       path = { "SUWANA_TownMarkers", "TownMarker_fort" } },
				{ name = "เมือง: ยอดเขาพญานาค",      pos = Vector3.new(0, 60, -7180),    poiId = "peak",       path = { "SUWANA_TownMarkers", "TownMarker_peak" } },
				{ name = "เมือง: ถ้ำนาคราช",         pos = Vector3.new(-6292, 60, -6782), poiId = "nagacave",  path = { "SUWANA_TownMarkers", "TownMarker_nagacave" } },
			},
		},
		{
			cat = "ร้านค้า & บริการ",
			header = "ร้านค้า & บริการ · กดซ้ำ = ยกเลิก",
			items = {
				{ name = "ร้านขายของชำ",            pos = Vector3.new(287, 18, -246),   poiId = "poi_grocery",  path = { "ThaiGroceryShop_1800", "พ่อค้าร้านชำ" } },
				{ name = "ร้านเสื้อผ้า",             pos = Vector3.new(276, 18, -180),   path = { "ThaiClothingShop_1800", "คนขายเสื้อผ้า" } },
				{ name = "ร้านเบ็ดตกปลา",           pos = Vector3.new(-220, 6, 195),    poiId = "poi_fishshop", path = { "FishingShop", "เจ้าของร้านประมง" } },
				{ name = "ร้านขายอาวุธ",            pos = Vector3.new(-24, 21, 927),    poiId = "poi_weapon",   path = { "SiameseWeaponsShop_1800", "คนขายอาวุธ" } },
				{ name = "ตลาดม้า",                 pos = Vector3.new(-236, 17, -193),  poiId = "poi_horse",    path = { "ThaiHorseMarket_1800", "คนขายม้า" } },
				{ name = "คนขายเรือ / ท่าเรือใหญ่",  pos = Vector3.new(-98, 4, 1316),    path = { "คนขายเรือ" } },
				{ name = "ร้านพระเครื่อง (เซียนพระ)", pos = Vector3.new(-1408, 2, -845), path = { "AmuletShop", "เซียนพระ" } },
				{ name = "ร้านอาหารไม้",            pos = Vector3.new(-32, 16, 667),    path = { "WoodenRestaurant" } },
			},
		},
		{
			cat = "จุดรับซื้อ / ขายของ",
			header = "จุดรับซื้อ / ขายของ · กดซ้ำ = ยกเลิก",
			items = {
				{ name = "คนรับขายของ",            pos = Vector3.new(-133, 17, 902),  poiId = "poi_itembuyer", path = { "คนรับขายของ" } },
				{ name = "คนรับซื้อปลา",           pos = Vector3.new(-85, 17, 1140),  poiId = "poi_fishbuyer", path = { "คนรับซื้อปลา" } },
				{ name = "ยุ้งฉาง",                 pos = Vector3.new(-895, 12, -195), poiId = "poi_granary",   path = { "RiceFarm_1800", "Stations", "Station_granary" } },
				{ name = "ครกสีข้าว / เตาหุงข้าว",  pos = Vector3.new(-804, 12, -195), path = { "RiceFarm_1800", "Stations", "Station_mill" } },
			},
		},
		{
			cat = "จุดฟาร์ม / งาน",
			header = "จุดฟาร์ม / งาน · กดซ้ำ = ยกเลิก",
			items = {
				{ name = "ถ้ำแร่ (ปากถ้ำ)",          pos = Vector3.new(-963, 31, -871),  poiId = "poi_mine",      path = { "MiningCaveEntrance" } },
				{ name = "ป่าสน (จุดที่ 1)",          pos = Vector3.new(679, 5, 483),     poiId = "poi_wood_1" },
				{ name = "ป่าสน (จุดที่ 2)",          pos = Vector3.new(861, 28, -274),   poiId = "poi_wood_2" },
				{ name = "นาข้าว",                   pos = Vector3.new(-1032, 10, -220), poiId = "poi_rice",      path = { "RiceFarm_1800", "Plots" } },
				{ name = "ท่าตกปลา",                 pos = Vector3.new(-301, 6, 225),    path = { "FishingPier" } },
				{ name = "ลานวัด (ที่วางไม้กวาด)",    pos = Vector3.new(-132, 27, -317),  poiId = "poi_sweep",     path = { "WatThai_2470", "20_ที่วางไม้กวาด" } },
				{ name = "หลุมศพโบราณ (สุสาน)",       pos = Vector3.new(894, 15, -1018),  poiId = "poi_graves",    path = { "ThaiCemetery", "DigGraves" } },
				{ name = "ป่าสมุนไพร (เก็บของป่า)",  pos = Vector3.new(-12, 33, -980),   path = { "MarkForest_DeepForest" } },
				{ name = "คนดูแลช้าง (ค่ายช้าง)",    pos = Vector3.new(-821, 17, 620),   poiId = "poi_elephant",  path = { "ElephantShop", "คนรับจ้างดูแลช้าง" } },
				{ name = "ไร่อ้อย",                  pos = Vector3.new(-1118, 27, 1021), poiId = "poi_sugarcane", path = { "SugarcaneField_1800" } },
			},
		},
		{
			cat = "อาคม / สักยันต์ / ฝึกวิชา",
			header = "อาคม / สักยันต์ / ฝึกวิชา · กดซ้ำ = ยกเลิก",
			items = {
				{ name = "แดนสมาธิ Lv.1", pos = Vector3.new(-1173, 216, -1026), path = { "MeditationZones", "แดนสมาธิ_Lv1" } },
				{ name = "แดนสมาธิ Lv.3", pos = Vector3.new(1374, 106, -401),   path = { "MeditationZones", "แดนสมาธิ_Lv3" } },
				{ name = "โรงฝึกวิชากาย",  pos = Vector3.new(229, 18, 940),      poiId = "poi_cultivation", path = { "CultivationDojo_1800", "ครูฝึกวิชากาย" } },
			},
		},
		{
			cat = "สถานที่สำคัญ",
			header = "สถานที่สำคัญ · กดซ้ำ = ยกเลิก",
			items = {
				{ name = "จุดเกิด / กลางเมือง",            pos = Vector3.new(-67, 16, -150),  path = { "SpawnLocation" } },
				{ name = "วัดไทย (อุโบสถ)",               pos = Vector3.new(-180, 24, -339), path = { "WatThai_2470" } },
				{ name = "ลานเมืองหลวง / ป้ายอันดับโลก",   pos = Vector3.new(-79, 15, 798),   path = { "WorldLeaderboard" } },
				{ name = "ป้ายค่าหัว (Bounty Board)",      pos = Vector3.new(-1, 20, 898),    path = { "BountyBoard" } },
				{ name = "ศาลากลาง / ที่ว่าการ",           pos = Vector3.new(95, 14, 796),    path = { "SiameseGovernmentOffice_1800" } },
				{ name = "โคลอสเซียม (จุดหาคู่ PVP)",      pos = Vector3.new(876, 34, -53),   path = { "ThaiColosseumArena" } },
				{ name = "ทางลับหลังน้ำตก",                pos = Vector3.new(-1432, 4, -790), path = { "WaterfallSecretPassage" } },
				{ name = "คุกไม้",                        pos = Vector3.new(772, 34, 715),   path = { "WoodenPrison", "WoodenPrison1" } },
			},
		},
		{
			cat = "จุดใหม่ในแผนที่ (ร้านสาขา/สถานีเกวียน)",
			header = "จุดใหม่ในแผนที่ (ร้านสาขา/สถานีเกวียน) · กดซ้ำ = ยกเลิก",
			items = {
				{ name = "ร้านขายของชำ (หมู่บ้านพรานป่า)",      pos = Vector3.new(-4465.9, 201.2, 3506.1), poiId = "poi_hv_grocery" },
				{ name = "ร้านขายอาวุธ (หมู่บ้านพรานป่า)",      pos = Vector3.new(-4510.8, 214.9, 3498.2), poiId = "poi_hv_weapon" },
				{ name = "คนรับซื้อปลา (หมู่บ้านพรานป่า)",     pos = Vector3.new(-4504.2, 176.8, 3562.3), poiId = "poi_hv_fishbuyer" },
				{ name = "คนรับขายของ (หมู่บ้านพรานป่า)",      pos = Vector3.new(-4602.2, 190.6, 3500.6), poiId = "poi_hv_itembuyer" },
				{ name = "ร้านขายอาวุธ (ค่ายโจรป่าตะวันออก)",  pos = Vector3.new(3123.6, 90.7, 5553.6),   poiId = "poi_bandit_weapon" },
				{ name = "ร้านขายอาวุธ (ป้อมด่านเหนือ)",       pos = Vector3.new(5887.5, 458.9, -6990),   poiId = "poi_fort_weapon" },
				{ name = "ร้านขายของชำ (ท่าเรือปากน้ำ)",        pos = Vector3.new(429.4, 17, 11413),       poiId = "poi_port_grocery" },
				{ name = "ร้านขายอาวุธ (ท่าเรือปากน้ำ)",        pos = Vector3.new(421.6, 18.9, 11345),     poiId = "poi_port_weapon" },
				{ name = "ร้านเบ็ดตกปลา (ท่าเรือปากน้ำ)",       pos = Vector3.new(410.3, 25.4, 11222),     poiId = "poi_port_fishshop" },
				{ name = "คนขายเรือ (ท่าเรือปากน้ำ)",           pos = Vector3.new(370, 8, 11759.5),        poiId = "poi_port_boat" },
				{ name = "คนรับซื้อปลา (ท่าเรือปากน้ำ)",       pos = Vector3.new(412.7, 16.8, 11444.5),   poiId = "poi_port_fishbuyer" },
				{ name = "คนรับขายของ (ท่าเรือปากน้ำ)",        pos = Vector3.new(415.5, 22.6, 11288),     poiId = "poi_port_itembuyer" },
				{ name = "สถานีเกวียนประตูตะวันออก",            pos = Vector3.new(1811, 31.5, -52.5),      poiId = "poi_cart_suwanna_east" },
				{ name = "สถานีเกวียนประตูตะวันตก",             pos = Vector3.new(-1825.2, 32.9, -158.8),  poiId = "poi_cart_suwanna_west" },
				{ name = "สถานีเกวียนประตูเหนือ",              pos = Vector3.new(-628.2, 40.8, -1775),    poiId = "poi_cart_suwanna_north" },
				{ name = "สถานีเกวียนไร่อ้อยปลายนา",            pos = Vector3.new(-3105.5, 109.9, 7432.8), poiId = "poi_cart_farm" },
				{ name = "สถานีเกวียนบ้านริมบึง",                pos = Vector3.new(4627.6, 39.6, 97.4),     poiId = "poi_cart_lake" },
				{ name = "สถานีเกวียนหมู่บ้านพรานป่า",           pos = Vector3.new(-4665.6, 132.1, 3189.8), poiId = "poi_cart_hunter" },
				{ name = "สถานีเกวียนเหมืองผาแดง",              pos = Vector3.new(-5136.1, 230.9, -3705.1),poiId = "poi_cart_mine" },
				{ name = "สถานีเกวียนทุ่งนาเกลือ",              pos = Vector3.new(4986.5, 29.9, 2901.1),   poiId = "poi_cart_salt" },
				{ name = "สถานีเกวียนท่าเรือปากน้ำ",             pos = Vector3.new(717.7, 108.3, 11205.4),  poiId = "poi_cart_port" },
				{ name = "สถานีเกวียนวัดดอยเมฆ",                pos = Vector3.new(834, 482.7, -5306.3),    poiId = "poi_cart_temple" },
			},
		},
	}

	function S.resolvePOI(item)
		if item.poiId then
			local folder = ReplicatedStorage:FindFirstChild("MapSystem")
			local poiF = folder and folder:FindFirstChild("POI")
			local v = poiF and poiF:FindFirstChild(item.poiId)
			if v and v:IsA("Vector3Value") and v.Value.Magnitude > 1 then
				return v.Value
			end
		end
		if item.path then
			local cur = workspace
			for _, seg in ipairs(item.path) do
				cur = cur and cur:FindFirstChild(seg)
			end
			if cur then
				local p = cur:IsA("BasePart") and cur.Position or (cur:IsA("Model") and cur:GetPivot().Position)
				if p and p.Magnitude > 1 then return p end
			end
		end
		return item.pos
	end

	-- Item list for NoSell selector (exact display labels from VEXORA_VX)
	S.NoSellCatalog = {
		{ id = "tiger_hide", label = "หนังเสือ" },
		{ id = "tiger_meat", label = "เนื้อเสือ" },
		{ id = "ore_nagagem", label = "แก้วมณีนาคราช" },
		{ id = "grave_royal_gold", label = "เครื่องประดับทองคำราชวงศ์ · 5000 Coins" },
		{ id = "ore_leklai", label = "เหล็กไหล" },
		{ id = "grave_gold_necklace", label = "สร้อยทองโบราณ · 2800 Coins" },
		{ id = "grave_gold_bangle", label = "กำไลทองคำ · 1800 Coins" },
		{ id = "grave_jade_ornament", label = "เครื่องประดับหยก · 1300 Coins" },
		{ id = "ore_sapphire", label = "ไพลินจันท์" },
		{ id = "grave_bronze_mirror", label = "กระจกสำริด · 950 Coins" },
		{ id = "ore_ruby", label = "ทับทิมสยาม" },
		{ id = "grave_silver_ring", label = "แหวนเงินโบราณ · 700 Coins" },
		{ id = "ore_diamond", label = "เพชร · 500 Coins" },
		{ id = "croc_leather", label = "หนังจระเข้" },
		{ id = "grave_glass_necklace", label = "สร้อยลูกปัดแก้ว · 500 Coins" },
		{ id = "ore_emerald", label = "มรกต · 450 Coins" },
		{ id = "croc_meat", label = "เนื้อจระเข้" },
		{ id = "grave_clay_jar", label = "ไหดินเผาโบราณ · 350 Coins" },
		{ id = "boar_hide", label = "หนังหมูป่า" },
		{ id = "boar_meat", label = "เนื้อหมูป่า" },
		{ id = "grave_wood_comb", label = "หวีไม้โบราณ · 250 Coins" },
		{ id = "deer_hide", label = "หนังกวาง" },
		{ id = "ore_chad", label = "ชาดผาแดง" },
		{ id = "dish_kaeng_lueang_buek", label = "แกงเหลืองปลาบึก · 200 Coins" },
		{ id = "grave_bronze_bangle", label = "กำไลสำริด · 180 Coins" },
		{ id = "deer_meat", label = "เนื้อกวาง" },
		{ id = "grave_copper_coin", label = "เหรียญทองแดงเก่า · 120 Coins" },
		{ id = "ore_gold", label = "แร่ทองคำ · 100 Coins" },
		{ id = "grave_wood_beads", label = "ลูกปัดไม้ · 85 Coins" },
		{ id = "dish_chuchee_pla_suea", label = "ฉู่ฉี่ปลาเสือตอ · 80 Coins" },
		{ id = "dish_pad_ped_tiger", label = "ผัดเผ็ดเนื้อเสือ · 80 Coins" },
		{ id = "krabi", label = "Golden Krabi" },
		{ id = "chada", label = "Chada Crown" },
		{ id = "grave_pottery_shard", label = "เศษหม้อดิน · 60 Coins" },
		{ id = "ore_iron", label = "แร่เหล็ก · 50 Coins" },
		{ id = "WhiteSalt", label = "เกลือขาว" },
		{ id = "grave_old_bone", label = "กระดูกเก่า · 45 Coins" },
		{ id = "dish_lai_pad_ped", label = "ปลาไหลผัดเผ็ด · 30 Coins" },
		{ id = "tomyum", label = "Tom Yum Goong" },
		{ id = "garland", label = "Jasmine Garland" },
		{ id = "ore_copper", label = "แร่ทองแดง · 30 Coins" },
		{ id = "takrut", label = "Protective Takrut" },
		{ id = "dish_kaeng_pa_moo", label = "แกงป่าหมูป่า · 30 Coins" },
		{ id = "kris", label = "Wavy-Blade Kris" },
		{ id = "dish_tomyum_croc", label = "ต้มยำจระเข้ · 30 Coins" },
		{ id = "grave_old_cloth", label = "เศษผ้าเก่า · 30 Coins" },
		{ id = "dish_khua_kling_croc", label = "คั่วกลิ้งจระเข้ · 30 Coins" },
		{ id = "dish_kaeng_lueang_pla", label = "แกงเหลืองปลา · 30 Coins" },
		{ id = "wood", label = "ไม้สน · 20 Coins" },
		{ id = "RawSalt", label = "เกลือดิบ" },
		{ id = "rice_milled", label = "ข้าวสาร" },
		{ id = "sticky", label = "Mango Sticky Rice" },
		{ id = "dish_pla_phao_khamin", label = "ปลาเผาขมิ้น · 5 Coins" },
		{ id = "staff", label = "Wooden Staff" },
		{ id = "balm", label = "Herbal Balm" },
		{ id = "dish_khao_tom_pla", label = "ข้าวต้มปลา · 5 Coins" },
		{ id = "turmeric", label = "ขมิ้น" },
		{ id = "dish_het_pad_prik", label = "เห็ดป่าผัดพริก · 5 Coins" },
		{ id = "basil", label = "ใบกระเพรา" },
		{ id = "pakhaoma", label = "Pakhaoma Cloth" },
		{ id = "chili", label = "พริกขี้หนู" },
		{ id = "coconut", label = "Coconut Water" },
		{ id = "dish_kaprao_moo", label = "ข้าวกะเพราหมูป่า · 5 Coins" },
		{ id = "mushroom", label = "เห็ดป่า" },
		{ id = "rice", label = "Steamed Rice" },
		{ id = "water", label = "Drinking Water" },
		{ id = "rice_paddy", label = "ข้าวเปลือก" },
		{ id = "rice_seed", label = "เมล็ดพันธุ์ข้าว" },
		{ id = "fish_krai", label = "ปลาปลากราย" },
		{ id = "fish_lai", label = "ปลาปลาไหลนา" },
		{ id = "fish_buek", label = "ปลาปลาบึก" },
		{ id = "fish_tiger", label = "ปลาปลาเสือตอ" },
		{ id = "fish_golden", label = "ปลาปลาตะเพียนทอง" },
		{ id = "fish_sawai", label = "ปลาปลาสวาย" },
		{ id = "fish_thepa", label = "ปลาปลาเทพา" },
		{ id = "fish_mo", label = "ปลาปลาหมอ" },
		{ id = "fish_duk", label = "ปลาปลาดุก" },
		{ id = "fish_soi", label = "ปลาปลาสร้อย" },
		{ id = "fish_chon", label = "ปลาปลาช่อน" },
		{ id = "fish_taphian", label = "ปลาปลาตะเพียน" },
		{ id = "fish_tilapia", label = "ปลาปลานิล" },
	}
end)()

-- =========================================================================
-- 5. CHARACTER, INVENTORY, BAG & MODE MUTUAL-EXCLUSION HELPERS
-- =========================================================================
;(function()
	function S.char() return lp and lp.Character end
	function S.hrp()
		local c = lp and lp.Character
		return c and c:FindFirstChild("HumanoidRootPart")
	end
	function S.hum()
		local c = lp and lp.Character
		return c and c:FindFirstChildOfClass("Humanoid")
	end

	function S.getMoney()
		local m = tonumber(lp:GetAttribute("Money"))
		if not m and S.R.GetBalance then
			pcall(function()
				local v = S.R.GetBalance:InvokeServer()
				if type(v) == "number" then m = v end
			end)
		end
		S.State.money = m or S.State.money or 0
		return S.State.money
	end

	-- Listen to ThaiBag.Remotes.Sync + read BagJson attribute
	S.Inv.hotbar = S.Inv.hotbar or {}
	if S.R.BagSync and S.R.BagSync:IsA("RemoteEvent") then
		S.trackConn(S.R.BagSync.OnClientEvent:Connect(function(payload)
			if type(payload) == "table" then
				S.Inv.bag = payload.slots or payload.bag or payload
				if type(payload.hotbar) == "table" then S.Inv.hotbar = payload.hotbar end
				S.Inv.cap = tonumber(payload.cap or payload.maxSlots) or tonumber(lp:GetAttribute("BagSlots")) or tonumber(lp:GetAttribute("BagCapacity")) or 50
				S.Inv.at = tick()
			end
		end))
		if S.R.BagAct then
			task.spawn(function() pcall(function() S.R.BagAct:FireServer("ready") end) end)
		end
	end

	function S.refreshInv(force)
		if not force and tick() - S.Inv.at < 0.8 and next(S.Inv.bag) ~= nil then
			return S.Inv.bag, S.Inv.cap
		end
		local cap = tonumber(lp:GetAttribute("BagSlots")) or tonumber(lp:GetAttribute("BagCapacity")) or 50
		local raw = lp:GetAttribute("BagData") or lp:GetAttribute("ThaiBag")
		if type(raw) == "string" and #raw > 1 then
			local ok, dec = pcall(function() return HttpService:JSONDecode(raw) end)
			if ok and type(dec) == "table" then
				S.Inv.bag = dec.slots or dec.bag or dec
				if type(dec.hotbar) == "table" then S.Inv.hotbar = dec.hotbar end
				S.Inv.cap = cap
				S.Inv.at = tick()
				return S.Inv.bag, S.Inv.cap
			end
		end
		-- Request sync from server when bag cache is empty or forced (needed on clients without BagData attr)
		if S.R.BagAct and (force or next(S.Inv.bag) == nil) then
			pcall(function() S.R.BagAct:FireServer("ready") end)
			if force and next(S.Inv.bag) == nil then
				local waitStart = tick()
				while S.alive and next(S.Inv.bag) == nil and tick() - waitStart < 0.55 do
					task.wait(0.05)
				end
			end
		end
		S.Inv.cap = cap
		return S.Inv.bag, S.Inv.cap or cap
	end

	function S.bagCount(itemId)
		local bag = S.refreshInv()
		local n = 0
		for _, slot in pairs(bag) do
			if type(slot) == "table" and tostring(slot.id) == itemId then
				n = n + (tonumber(slot.q or slot.qty or slot.count) or 1)
			end
		end
		return n
	end

	function S.bagFind(itemId)
		local bag, cap = S.refreshInv()
		-- Prefer bag slots (1..cap) first, then hotbar mirror (> cap)
		for i = 1, cap do
			local slot = bag[i] or bag[tostring(i)]
			if type(slot) == "table" and tostring(slot.id) == itemId then
				return i, slot
			end
		end
		for idx, slot in pairs(bag) do
			if type(slot) == "table" and tostring(slot.id) == itemId then
				return tonumber(idx) or idx, slot
			end
		end
		return nil
	end

	function S.bagUsed()
		local bag, cap = S.refreshInv()
		local u = 0
		for i = 1, cap do
			local slot = bag[i] or bag[tostring(i)]
			if type(slot) == "table" and slot.id then u = u + 1 end
		end
		return u, cap
	end

	function S.bagFull()
		local u, cap = S.bagUsed()
		return u >= cap
	end

	function S.hasTool(toolName)
		local c = S.char()
		local bp = lp:FindFirstChildOfClass("Backpack")
		if (c and c:FindFirstChild(toolName)) or (bp and bp:FindFirstChild(toolName)) then return true end
		local attr = lp:GetAttribute("ThaiBagTool_" .. toolName)
		if attr == true or (type(attr) == "number" and attr > 0) then return true end
		if S.bagFind("tool_" .. toolName) or S.bagFind(toolName) then return true end
		return false
	end

	function S.unequipTool()
		local h = S.hum()
		if h then pcall(function() h:UnequipTools() end) end
		if S.R.BagAct then
			pcall(function() S.R.BagAct:FireServer("unequip", "hand") end)
		end
	end

	function S.equipBagItem(toolName)
		local c = S.char()
		local h = S.hum()
		if not c or not h or h.Health <= 0 then return nil end
		local cur = c:FindFirstChildOfClass("Tool")
		if cur and cur.Name == toolName then return cur end
		local bp = lp:FindFirstChildOfClass("Backpack")
		local t = bp and bp:FindFirstChild(toolName)
		if t then
			pcall(function() h:EquipTool(t) end)
			task.wait(0.08)
			cur = c:FindFirstChild(toolName)
			if cur then return cur end
		end
		if S.R.BagAct then
			local targetId = "tool_" .. toolName
			local idx, slot = S.bagFind(targetId)
			if not idx then idx, slot = S.bagFind(toolName) end
			if idx and slot then
				-- Exact InventoryClient & VEXORA_VX arg order: ("equip", idx, id)
				pcall(function() S.R.BagAct:FireServer("equip", idx, slot.id) end)
				for _ = 1, 10 do
					task.wait(0.05)
					local eq = c:FindFirstChild(toolName)
					if eq then return eq end
				end
				local cap = S.Inv.cap or 50
				local nIdx = tonumber(idx)
				if nIdx and nIdx > cap then
					local hs = (nIdx >= 71 and nIdx <= 75) and (nIdx - 70) or math.clamp(nIdx - cap, 1, 5)
					pcall(function() S.R.BagAct:FireServer("hot", hs) end)
					for _ = 1, 8 do
						task.wait(0.05)
						local eq = c:FindFirstChild(toolName)
						if eq then return eq end
					end
				end
			end
			for hs = 1, 5 do
				local hEntry = S.Inv.hotbar[hs] or S.Inv.hotbar[tostring(hs)]
				local hid = type(hEntry) == "table" and tostring(hEntry.id or "") or tostring(hEntry or "")
				if hid == targetId or hid == toolName then
					pcall(function() S.R.BagAct:FireServer("hot", hs) end)
					task.wait(0.2)
					local eq = c:FindFirstChild(toolName) or c:FindFirstChildOfClass("Tool")
					if eq then return eq end
				end
			end
		end
		return nil
	end

	function S.useBagItem(itemId)
		if not S.R.BagAct then return false end
		local idx, slot = S.bagFind(itemId)
		if not idx then
			S.refreshInv(true)
			idx, slot = S.bagFind(itemId)
		end
		if idx and slot then
			pcall(function() S.R.BagAct:FireServer("use", idx, slot.id) end)
			return true
		end
		return false
	end

	function S.bestPickLevel()
		local attrLv = tonumber(lp:GetAttribute("PickaxeLevel")) or 0
		local bestLv, bestTool = attrLv, (S.pickLv[attrLv] and S.pickLv[attrLv].tool or "Pickaxe")
		for i = #S.pickLv, 1, -1 do
			local p = S.pickLv[i]
			if S.hasTool(p.tool) then
				if i > bestLv then bestLv, bestTool = i, p.tool end
				break
			end
		end
		return bestLv, bestTool
	end

	function S.bestRod()
		local choice = S.Cfg.FishRod
		if choice and choice ~= "" and S.hasTool(choice) then
			return choice
		end
		local best, bestR = nil, -1
		for _, rd in ipairs(S.rodDB) do
			if S.hasTool(rd.id) and rd.rank > bestR then
				bestR = rd.rank
				best = rd.id
			end
		end
		if not best then
			local c, bp = S.char(), lp:FindFirstChildOfClass("Backpack")
			for _, cont in ipairs({ c, bp }) do
				if cont then
					for _, t in ipairs(cont:GetChildren()) do
						if t:IsA("Tool") and t.Name:find("FishingRod") then return t.Name end
					end
				end
			end
		end
		return best
	end

	-- Mutual-exclusive farm mode controller
	local FARM_KEYS = {
		Mine = true, Wood = true, Rice = true, Sweep = true,
		Trap = true, Herb = true, Grave = true, Elephant = true,
		Train = true, DayLoop = true,
	}
	local MODE_LABELS = {
		Mine = "ขุดแร่",
		Wood = "ตัดไม้สน",
		Rice = "ทำนาข้าว",
		Sweep = "กวาดลานวัด",
		Trap = "ไซดักปลา",
		Herb = "เก็บสมุนไพร",
		Grave = "ขุดหลุมศพ",
		Elephant = "ดูแลช้าง",
		Train = "ฝึกวิชากาย",
		DayLoop = "ฟาร์มวนทั้งวัน",
	}
	function S.setMode(key, on)
		if S.Travel and S.Travel.stop then S.Travel.stop(true) end
		if not on then
			if S.Cfg[key] ~= nil then S.Cfg[key] = false end
			if S.mode == key then
				S.mode = nil
				S.VUI.setStatus("พร้อมใช้งาน")
			end
			S.VUI.refreshAll()
			S.save()
			return
		end
		for k in pairs(FARM_KEYS) do
			if k ~= key then S.Cfg[k] = false end
		end
		S.Cfg[key] = true
		S.mode = key
		S.VUI.setStatus("เริ่มทำงาน: " .. (MODE_LABELS[key] or tostring(key)))
		S.VUI.refreshAll()
		S.save()
	end
end)()

-- =========================================================================
-- 6. WORLD NAVIGATION, HORSE TWEEN/RIDE & BOAT TRAVEL ENGINE
-- =========================================================================
;(function()
	local Travel = {}
	S.Travel = Travel

	local travelSeq = 0
	local activeRideDir = nil
	local hookedRideMoveVec = setmetatable({}, { __mode = "k" })

	local function ensureRideHook()
		if type(hookfunction) ~= "function" or type(getconnections) ~= "function" or type(debug) ~= "table" or type(debug.getupvalues) ~= "function" then
			return false
		end
		local okC, conns = pcall(getconnections, RunService.PreSimulation)
		if not okC or type(conns) ~= "table" then return false end
		for _, conn in ipairs(conns) do
			local fn = conn and conn.Function
			if type(fn) == "function" then
				local okU, uvs = pcall(debug.getupvalues, fn)
				if okU and type(uvs) == "table" then
					local hasRideTbl = false
					local moveFn = nil
					for _, uv in pairs(uvs) do
						if type(uv) == "table" and rawget(uv, "horse") and rawget(uv, "velocity") then
							hasRideTbl = true
						elseif type(uv) == "function" and debug.info then
							local okI, nm = pcall(debug.info, uv, "n")
							if okI and nm == "getMoveVector" then moveFn = uv end
						end
					end
					if not moveFn and hasRideTbl and type(uvs[4]) == "function" then
						moveFn = uvs[4]
					end
					if hasRideTbl and moveFn then
						if not hookedRideMoveVec[moveFn] then
							hookedRideMoveVec[moveFn] = true
							local origFn
							origFn = hookfunction(moveFn, function(...)
								if S.alive and activeRideDir and activeRideDir.Magnitude > 0.05 then
									return activeRideDir
								end
								return origFn(...)
							end)
						end
						return true
					end
				end
			end
		end
		return false
	end

	function Travel.stop(silent)
		travelSeq = travelSeq + 1
		S.State.travelCancel = true
		S.State.travelBusy = false
		S.State.travelGoal = nil
		activeRideDir = nil
		local h, r = S.hum(), S.hrp()
		if h then
			pcall(function() h:Move(Vector3.zero, false) end)
			if r then pcall(function() h:MoveTo(r.Position) end) end
		end
		if not silent then
			S.VUI.setStatus("หยุดเดินทาง")
		end
	end

	function Travel.getMyHorse()
		local active = tostring(lp:GetAttribute("HorseActive") or "")
		if active ~= "" then
			local direct = workspace:FindFirstChild("Horse_" .. active .. "_" .. tostring(lp.UserId))
			if direct and direct:IsA("Model") then return direct end
		end
		for _, m in ipairs(CollectionService:GetTagged("RideableHorse")) do
			if m:IsA("Model") and m:IsDescendantOf(workspace) then
				if m:GetAttribute("OwnerUserId") == lp.UserId or m.Name:find("_" .. tostring(lp.UserId)) then
					return m
				end
			end
		end
		for _, m in ipairs(workspace:GetChildren()) do
			if m:IsA("Model") and (m.Name:find("^Horse_") or m.Name == "ม้านิลมังกร") then
				if m:GetAttribute("OwnerUserId") == lp.UserId or m.Name:find("_" .. tostring(lp.UserId)) then
					return m
				end
			end
		end
		return nil
	end

	function Travel.isMounted()
		local h = S.hum()
		if not h or not h.SeatPart then return nil end
		local seat = h.SeatPart
		local m = seat:FindFirstAncestorOfClass("Model")
		if m and m:IsDescendantOf(workspace) and (CollectionService:HasTag(m, "RideableHorse") or m.Name:find("^Horse_") or m.Name == "ม้านิลมังกร") then
			return m, seat
		end
		return nil
	end

	function Travel.dismountHorse()
		local m = Travel.isMounted()
		local c = S.char()
		local ph = c and tostring(c:GetAttribute("HorseMountPhase") or "") or ""
		local function tapMobileDismountBtn()
			local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
			local hintGui = pg and pg:FindFirstChild("HorseRideHint")
			local btn = hintGui and hintGui:FindFirstChild("DismountButton", true)
			if btn and btn.Visible then
				if Exec.firesignal then pcall(Exec.firesignal, btn.Activated) end
				if Exec.getconnections then
					local okC, conns = pcall(Exec.getconnections, btn.Activated)
					if okC and type(conns) == "table" then
						for _, conn in ipairs(conns) do pcall(function() conn:Fire() end) end
					end
				end
			end
		end
		if m or ph == "Ride" or ph == "Mount" or (c and c:GetAttribute("HorseDismountPending") == true) then
			if S.R.HorseThrottle then pcall(function() S.R.HorseThrottle:FireServer(false) end) end
			if S.R.HorseDismount then pcall(function() S.R.HorseDismount:FireServer() end) end
			tapMobileDismountBtn()
			for step = 1, 24 do
				task.wait(0.1)
				if (step == 5 or step == 12) and Travel.isMounted() then
					if S.R.HorseDismount then pcall(function() S.R.HorseDismount:FireServer() end) end
					tapMobileDismountBtn()
				end
				c = S.char()
				ph = c and tostring(c:GetAttribute("HorseMountPhase") or "") or ""
				local pend = c and c:GetAttribute("HorseDismountPending") == true
				if not Travel.isMounted() and ph == "" and not pend then break end
			end
			-- Fallback unlock if mobile dismount prompt or jump lock kept rider seated
			local h = S.hum()
			if h then
				pcall(function()
					h:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
					if h.JumpPower <= 1 then h.JumpPower = 50 end
					if h.JumpHeight <= 0.5 then h.JumpHeight = 7.2 end
				end)
				if Travel.isMounted() or h.Sit then
					pcall(function()
						h.Sit = false
						h.Jump = true
					end)
					task.wait(0.15)
				end
			end
		end
	end

	function Travel.mountHorse()
		if not S.Cfg.HorseRide then return nil end
		local c = S.char()
		local mounted = Travel.isMounted()
		if mounted and c and tostring(c:GetAttribute("HorseMountPhase") or "Ride") == "Ride" then
			return mounted
		end

		local r, h = S.hrp(), S.hum()
		if not r or not h or h.Health <= 0 then return nil end
		local horse = Travel.getMyHorse()
		-- Wait if horse is currently dismissing/summoning
		for _ = 1, 20 do
			local st = tostring(lp:GetAttribute("HorseState") or "")
			if st ~= "Dismissing" and st ~= "Summoning" then break end
			task.wait(0.15)
		end
		horse = Travel.getMyHorse()
		-- If horse is streamed out, missing seat, or too far (> 45 studs), dismiss & re-summon cleanly beside us (NO teleport!)
		if horse and r then
			local hRoot = horse:FindFirstChild("HumanoidRootPart") or horse.PrimaryPart
			local seatChk = horse:FindFirstChild("RiderSeat", true) or horse:FindFirstChildWhichIsA("VehicleSeat", true)
			local pivOk, pivPos = pcall(function() return horse:GetPivot().Position end)
			local hDist = hRoot and (hRoot.Position - r.Position).Magnitude or (pivOk and (pivPos - r.Position).Magnitude or 9999)
			if (not hRoot or not seatChk or hDist > 45) and S.R.HorseReq then
				pcall(function() S.R.HorseReq:InvokeServer("Toggle") end)
				for _ = 1, 24 do
					task.wait(0.15)
					local st = tostring(lp:GetAttribute("HorseState") or "")
					if not Travel.getMyHorse() and st ~= "Dismissing" then break end
				end
				horse = nil
			end
		end
		if not horse and S.R.HorseReq then
			S.VUI.setStatus("เรียกม้า")
			pcall(function() S.R.HorseReq:InvokeServer("Toggle") end)
			for _ = 1, 35 do
				task.wait(0.15)
				horse = Travel.getMyHorse()
				if horse and (horse:FindFirstChild("HumanoidRootPart") or horse.PrimaryPart) and (horse:FindFirstChild("RiderSeat", true) or horse:FindFirstChildWhichIsA("VehicleSeat", true)) and tostring(lp:GetAttribute("HorseState") or "Ready") == "Ready" then
					break
				end
			end
		end
		if not horse then return nil end

		pcall(function()
			local hid = tostring(horse:GetAttribute("HorseId") or ""):lower()
			if horse.Name:lower():find("nil") or hid == "nilmangkorn" then
				horse:SetAttribute("WaterWalk", S.Cfg.DragonWater == true)
			end
		end)

		r, h = S.hrp(), S.hum()
		local hRoot = horse:FindFirstChild("HumanoidRootPart") or horse.PrimaryPart
		local seat = horse:FindFirstChild("RiderSeat", true) or horse:FindFirstChildWhichIsA("VehicleSeat", true)
		if r and h and hRoot and seat then
			local prompt = hRoot:FindFirstChild("RidePrompt") or horse:FindFirstChildWhichIsA("ProximityPrompt", true)
			-- Wait until prompt is enabled ("Ready") and walk smoothly into <= 10 studs (NEVER warp, NEVER fake seat:Sit)
			local tWait = tick()
			while S.alive and not S.State.travelCancel and tick() - tWait < 5.0 do
				r = S.hrp()
				if not r or not hRoot.Parent or h.Health <= 0 then break end
				local d = (r.Position - hRoot.Position).Magnitude
				if d > 10 then
					h:MoveTo(hRoot.Position)
				end
				if prompt and prompt.Enabled and d <= 13 then
					break
				end
				task.wait(0.1)
			end
			if prompt and r and hRoot.Parent then
				for attempt = 1, 3 do
					if not S.alive or S.State.travelCancel then break end
					r = S.hrp()
					if r and (r.Position - hRoot.Position).Magnitude > 13 then
						local tw = tick()
						while S.alive and r and (r.Position - hRoot.Position).Magnitude > 10 and tick() - tw < 2.0 do
							h:MoveTo(hRoot.Position); task.wait(0.1); r = S.hrp()
						end
					end
					if prompt.Enabled then
						Exec.triggerPrompt(prompt)
					end
					local mountedOk = false
					for _ = 1, 28 do
						task.wait(0.1)
						c = S.char()
						local ph = c and tostring(c:GetAttribute("HorseMountPhase") or "") or ""
						if Travel.isMounted() and ph == "Ride" then
							mountedOk = true
							break
						end
					end
					if mountedOk then break end
					task.wait(0.2)
				end
			end
		end
		c = S.char()
		local finalMounted = Travel.isMounted()
		local finalPhase = c and tostring(c:GetAttribute("HorseMountPhase") or "") or ""
		if not finalMounted or finalPhase ~= "Ride" then
			return nil
		end
		if S.QoL and S.QoL.applyHorseSkin then pcall(S.QoL.applyHorseSkin) end
		return finalMounted
	end

	function Travel.playersNearby(pos, rad)
		if not S.Cfg.WarpNearCheck then return false end
		for _, pl in ipairs(Players:GetPlayers()) do
			if pl ~= lp and pl.Character then
				local r = pl.Character:FindFirstChild("HumanoidRootPart")
				if r and (r.Position - pos).Magnitude <= (rad or 300) then
					return true, pl.Name
				end
			end
		end
		return false
	end

	-- Nearest Spawn Town helper
	function Travel.nearestTown(pos)
		local towns = {
			{ id = "suwanna",   name = "เมืองสุวรรณ",       pos = Vector3.new(-67, 16, -150) },
			{ id = "mainsuwana",name = "เมืองหลัก Suwana",  pos = Vector3.new(433, 60, -2143) },
			{ id = "chokhuenni",name = "เมืองหลวงโชขึ้นนิ", pos = Vector3.new(356, 60, -2299) },
			{ id = "farm",      name = "ไร่อ้อยปลายนา",     pos = Vector3.new(-3146, 60, 7377) },
			{ id = "lake",      name = "บ้านริมบึง",         pos = Vector3.new(4736, 60, -691) },
			{ id = "hunter",    name = "หมู่บ้านพรานป่า",   pos = Vector3.new(-4545, 60, 3531) },
			{ id = "mine",      name = "เหมืองผาแดง",       pos = Vector3.new(-5244, 220, -3750) },
			{ id = "salt",      name = "ทุ่งนาเกลือ",       pos = Vector3.new(5000, 60, 3000) },
			{ id = "port",      name = "ท่าเรือปากน้ำ",     pos = Vector3.new(0, 60, 11900) },
			{ id = "temple",    name = "วัดดอยเมฆ",         pos = Vector3.new(834, 483, -5306) },
			{ id = "bandit",    name = "ค่ายโจรป่าตะวันออก", pos = Vector3.new(3146, 60, 5630) },
			{ id = "fort",      name = "ป้อมด่านเหนือ",      pos = Vector3.new(5943, 60, -6957) },
		}
		local best, bestD = towns[1], math.huge
		for _, t in ipairs(towns) do
			local d = (t.pos - pos).Magnitude
			if d < bestD then bestD = d; best = t end
		end
		return best
	end

	-- MapData 128x128 Road+Bridge+Terrain A* Pathfinder (matches VEXORA_VX sw_travel planner)
	local navCache = nil
	local function getNavGrid()
		if navCache then return navCache end
		local md = S.MapData
		if not md or type(md.Terrain) ~= "table" or not md.Bounds then return nil end
		local rows = #md.Terrain
		local cols = #tostring(md.Terrain[1] or "")
		if rows == 0 or cols == 0 then return nil end
		local cs = tonumber(md.CellSize) or 16
		local x0 = tonumber(md.Bounds.X0) or -1024
		local z0 = tonumber(md.Bounds.Z0) or -1024
		local cost = {}
		local water = {}
		for r = 1, rows do
			local line = tostring(md.Terrain[r])
			for c = 1, cols do
				local idx = (r - 1) * cols + c
				local ch = line:sub(c, c)
				if ch == "R" then
					cost[idx] = 0.72
					water[idx] = false
				elseif ch == "W" then
					cost[idx] = 1.65
					water[idx] = true
				else
					cost[idx] = 1.15
					water[idx] = false
				end
			end
		end
		local function paintSeg(seg, segCost)
			local sx, sz, len, w, yaw = tonumber(seg[1]) or 0, tonumber(seg[2]) or 0, tonumber(seg[3]) or 16, tonumber(seg[4]) or 16, math.rad(tonumber(seg[5]) or 0)
			local fwd = Vector2.new(math.sin(yaw), math.cos(yaw))
			local right = Vector2.new(fwd.Y, -fwd.X)
			local steps = math.max(1, math.ceil(len / (cs * 0.5)))
			local wSteps = math.max(0, math.floor((w * 0.5) / cs))
			for s = -steps, steps do
				local t = (s / steps) * (len * 0.5)
				for k = -wSteps, wSteps do
					local wx = sx + fwd.X * t + right.X * (k * cs * 0.6)
					local wz = sz + fwd.Y * t + right.Y * (k * cs * 0.6)
					local gc = math.floor((wx - x0) / cs) + 1
					local gr = math.floor((wz - z0) / cs) + 1
					if gc >= 1 and gc <= cols and gr >= 1 and gr <= rows then
						local idx = (gr - 1) * cols + gc
						cost[idx] = math.min(cost[idx], segCost)
						water[idx] = false
					end
				end
			end
		end
		for _, rd in ipairs(md.Roads or {}) do paintSeg(rd, 0.7) end
		for _, br in ipairs(md.Bridges or {}) do paintSeg(br, 0.75) end
		navCache = { rows = rows, cols = cols, cs = cs, x0 = x0, z0 = z0, cost = cost, water = water }
		return navCache
	end

	local function worldToCell(g, pos)
		local c = math.clamp(math.floor((pos.X - g.x0) / g.cs) + 1, 1, g.cols)
		local r = math.clamp(math.floor((pos.Z - g.z0) / g.cs) + 1, 1, g.rows)
		return c, r
	end
	local function cellToWorld(g, c, r, y)
		return Vector3.new(g.x0 + (c - 0.5) * g.cs, y or 20, g.z0 + (r - 0.5) * g.cs)
	end
	local function inMapBounds(g, pos)
		local maxX = g.x0 + g.cols * g.cs
		local maxZ = g.z0 + g.rows * g.cs
		return pos.X >= g.x0 and pos.X <= maxX and pos.Z >= g.z0 and pos.Z <= maxZ
	end

	local function findGridAStar(fromPos, toPos, allowWater, blockedSet)
		local g = getNavGrid()
		if not g then return { toPos } end
		local inFrom, inTo = inMapBounds(g, fromPos), inMapBounds(g, toPos)
		if not inFrom and not inTo then
			return { toPos }
		end
		local effFrom, effTo = fromPos, toPos
		local appendFinal = false
		if inFrom and not inTo then
			-- Route cleanly along open Town roads to the nearest clear grid exit toward destination
			local minX, maxX = g.x0 + g.cs * 2, g.x0 + (g.cols - 2) * g.cs
			local minZ, maxZ = g.z0 + g.cs * 2, g.z0 + (g.rows - 2) * g.cs
			local dx, dz = toPos.X - fromPos.X, toPos.Z - fromPos.Z
			local tx = dx > 1 and ((maxX - fromPos.X) / dx) or (dx < -1 and ((minX - fromPos.X) / dx) or 1)
			local tz = dz > 1 and ((maxZ - fromPos.Z) / dz) or (dz < -1 and ((minZ - fromPos.Z) / dz) or 1)
			local tExit = math.clamp(math.min(tx, tz), 0.01, 1)
			effTo = Vector3.new(math.clamp(fromPos.X + dx * tExit, minX, maxX), toPos.Y, math.clamp(fromPos.Z + dz * tExit, minZ, maxZ))
			appendFinal = true
		elseif not inFrom and inTo then
			local minX, maxX = g.x0 + g.cs * 2, g.x0 + (g.cols - 2) * g.cs
			local minZ, maxZ = g.z0 + g.cs * 2, g.z0 + (g.rows - 2) * g.cs
			local dx, dz = toPos.X - fromPos.X, toPos.Z - fromPos.Z
			local tx = dx > 1 and ((minX - fromPos.X) / dx) or (dx < -1 and ((maxX - fromPos.X) / dx) or 0)
			local tz = dz > 1 and ((minZ - fromPos.Z) / dz) or (dz < -1 and ((maxZ - fromPos.Z) / dz) or 0)
			local tEnter = math.clamp(math.max(tx, tz), 0, 0.99)
			effFrom = Vector3.new(math.clamp(fromPos.X + dx * tEnter, minX, maxX), fromPos.Y, math.clamp(fromPos.Z + dz * tEnter, minZ, maxZ))
		end
		local sc, sr = worldToCell(g, effFrom)
		local tc, tr = worldToCell(g, effTo)
		if appendFinal and blockedSet and blockedSet[(tr - 1) * g.cols + tc] then
			-- Shift exit cell along border toward clear grass/road if blocked (e.g. near Mining Cave)
			for off = 1, 16 do
				for _, sgn in ipairs({ 1, -1 }) do
					local nc = math.clamp(tc + off * sgn, 2, g.cols - 1)
					local nr = math.clamp(tr + off * sgn, 2, g.rows - 1)
					if not blockedSet[(tr - 1) * g.cols + nc] and g.cost[(tr - 1) * g.cols + nc] < 2.5 then tc = nc; break end
					if not blockedSet[(nr - 1) * g.cols + tc] and g.cost[(nr - 1) * g.cols + tc] < 2.5 then tr = nr; break end
				end
				if not blockedSet[(tr - 1) * g.cols + tc] then break end
			end
		end
		local startIdx = (sr - 1) * g.cols + sc
		local goalIdx = (tr - 1) * g.cols + tc
		if startIdx == goalIdx then return { toPos } end

		-- Binary min-heap A*
		local heap, fScore, gScore, came = {}, {}, {}, {}
		local closed = {}
		local function hPush(idx, prio)
			table.insert(heap, { i = idx, p = prio })
			local k = #heap
			while k > 1 do
				local par = math.floor(k / 2)
				if heap[par].p <= heap[k].p then break end
				heap[par], heap[k] = heap[k], heap[par]
				k = par
			end
		end
		local function hPop()
			local top = heap[1]
			local n = #heap
			heap[1] = heap[n]
			heap[n] = nil
			n = n - 1
			local k = 1
			while true do
				local l, r2, sm = k * 2, k * 2 + 1, k
				if l <= n and heap[l].p < heap[sm].p then sm = l end
				if r2 <= n and heap[r2].p < heap[sm].p then sm = r2 end
				if sm == k then break end
				heap[k], heap[sm] = heap[sm], heap[k]
				k = sm
			end
			return top
		end

		gScore[startIdx] = 0
		fScore[startIdx] = math.abs(tc - sc) + math.abs(tr - sr)
		hPush(startIdx, fScore[startIdx])
		local dirs = { {1,0,1}, {-1,0,1}, {0,1,1}, {0,-1,1}, {1,1,1.414}, {-1,1,1.414}, {1,-1,1.414}, {-1,-1,1.414} }
		local iters = 0
		local found = false
		while #heap > 0 and iters < 6500 do
			iters = iters + 1
			local cur = hPop().i
			if cur == goalIdx then found = true; break end
			if not closed[cur] then
				closed[cur] = true
				local cr = math.floor((cur - 1) / g.cols) + 1
				local cc = cur - (cr - 1) * g.cols
				for _, d in ipairs(dirs) do
					local nc, nr = cc + d[1], cr + d[2]
					if nc >= 1 and nc <= g.cols and nr >= 1 and nr <= g.rows then
						local ni = (nr - 1) * g.cols + nc
						if not closed[ni] and (not blockedSet or not blockedSet[ni]) then
							if allowWater or not g.water[ni] or ni == goalIdx or ni == startIdx then
								local ng = gScore[cur] + d[3] * g.cost[ni]
								if not gScore[ni] or ng < gScore[ni] then
									came[ni] = cur
									gScore[ni] = ng
									local h = math.sqrt((tc - nc)^2 + (tr - nr)^2)
									fScore[ni] = ng + h * 1.15
									hPush(ni, fScore[ni])
								end
							end
						end
					end
				end
			end
		end
		if not found then return nil end
		local rev = {}
		local cur = goalIdx
		while cur and cur ~= startIdx do
			local cr = math.floor((cur - 1) / g.cols) + 1
			local cc = cur - (cr - 1) * g.cols
			table.insert(rev, cellToWorld(g, cc, cr, toPos.Y))
			cur = came[cur]
		end
		local pts = {}
		for i = #rev, 1, -1 do
			if i == #rev or i == 1 or i % 2 == 1 then
				table.insert(pts, rev[i])
			end
		end
		if appendFinal then
			table.insert(pts, toPos)
		elseif #pts > 0 then
			pts[#pts] = toPos
		else
			table.insert(pts, toPos)
		end
		return pts
	end

	-- Ground height raycast (never climbs trees, canopies, roofs, fences, rocks or props)
	local groundRC = RaycastParams.new()
	groundRC.FilterType = Enum.RaycastFilterType.Exclude
	groundRC.RespectCanCollide = true
	local function buildExclude()
		local exc = {}
		if lp.Character then table.insert(exc, lp.Character) end
		local h = Travel.getMyHorse()
		if h then table.insert(exc, h) end
		return exc
	end
	local WALKABLE_KW = { "terrain", "road", "bridge", "brigde", "pier", "dock", "floor", "ground", "path", "stair", "ramp", "harbor", "port", "platform" }
	local IGNORE_KW = {
		"tree", "pine", "foliage", "leaf", "leaves", "needle", "trunk", "branch", "bush", "shrub",
		"roof", "house", "hut", "wall", "fence", "lantern", "lamp", "decor", "rock", "boulder",
		"sign", "board", "stall", "rack", "cart", "carriage", "horse", "boat", "ore", "forage",
		"herb", "boar", "tiger", "croc", "deer", "zombie", "preta", "bone", "jaradee", "npc", "shop",
	}
	local IGNORE_TAGS = {
		"PineTree", "PerfFix_StaticPine", "ForagePlant", "MiningOre", "OreNode", "MiningNode",
		"RedCliffOre", "RideableHorse", "PlayerBoat", "WildBoar", "ForestTiger", "Crocodile",
		"PretaBoss", "GraveGhost", "WereTiger", "BoneKing", "JaradeeBoss", "ThaiElephant",
	}
	local function isWalkableName(str)
		local l = str:lower()
		for _, kw in ipairs(WALKABLE_KW) do
			if l:find(kw, 1, true) then return true end
		end
		return false
	end
	local function isNonGroundHit(inst)
		if not inst or inst:IsA("Terrain") then return false end
		if not inst.CanCollide or inst.Transparency >= 0.92 then return true end
		if isWalkableName(inst.Name) then return false end
		local lName = inst.Name:lower()
		for _, kw in ipairs(IGNORE_KW) do
			if lName:find(kw, 1, true) then return true end
		end
		local cur = inst.Parent
		local depth = 0
		while cur and cur ~= workspace and depth < 8 do
			depth = depth + 1
			if cur:IsA("Model") then
				if cur:FindFirstChildOfClass("Humanoid") or cur:FindFirstChildOfClass("AnimationController") then
					return true
				end
				for _, tag in ipairs(IGNORE_TAGS) do
					if CollectionService:HasTag(cur, tag) then return true end
				end
			end
			if isWalkableName(cur.Name) then return false end
			local cn = cur.Name:lower()
			for _, kw in ipairs(IGNORE_KW) do
				if cn:find(kw, 1, true) then return true end
			end
			cur = cur.Parent
		end
		return false
	end
	local function probeGroundAt(xzPos, startY, spanY, exc, ignoreWater)
		groundRC.FilterDescendantsInstances = exc
		groundRC.IgnoreWater = ignoreWater
		local curY = startY
		local left = spanY
		for _ = 1, 8 do
			if left <= 1 then break end
			local res = workspace:Raycast(Vector3.new(xzPos.X, curY, xzPos.Z), Vector3.new(0, -left, 0), groundRC)
			if not res then break end
			local isW = (res.Material == Enum.Material.Water)
			local isTerr = res.Instance and res.Instance:IsA("Terrain")
			if res.Instance and not isW and ((not isTerr and res.Normal.Y < 0.45) or isNonGroundHit(res.Instance)) then
				if not isTerr then
					table.insert(exc, res.Instance)
				end
				local drop = (curY - res.Position.Y) + 0.15
				curY = res.Position.Y - 0.15
				left = left - drop
			else
				return res.Position.Y, isW, res.Instance
			end
		end
		return nil, false, nil
	end
	function Travel.groundY(xzPos, fallbackY, maxRefY, isNearGoal)
		local exc = buildExclude()
		local ignoreWater = not (S.Cfg.DragonWater == true)
		local ref = tonumber(maxRefY or fallbackY) or 60
		-- Respect genuine overhead cave ceilings (>= 8 studs above, e.g. Mining Cave);
		-- avoid clamping if < 8 studs (prevents trapping inside a hillside surface).
		groundRC.FilterDescendantsInstances = exc
		groundRC.IgnoreWater = true
		local ceilHit = workspace:Raycast(Vector3.new(xzPos.X, ref + 2, xzPos.Z), Vector3.new(0, 45, 0), groundRC)
		local realCeil = ceilHit and ceilHit.Distance >= 8
		local ceilCap = realCeil and (ceilHit.Position.Y - 1.5) or math.huge
		local upList = isNearGoal and { 5, 14, 45 } or { 6, 18, 60 }
		for _, up in ipairs(upList) do
			local baseSY = ref + up
			if not ignoreWater and ref < 6 and not realCeil then
				baseSY = math.max(baseSY, 6)
			end
			local sY = math.min(baseSY, ceilCap)
			if sY > ref - 2 then
				local y, isW, inst = probeGroundAt(xzPos, sY, (sY - ref) + 85, exc, ignoreWater)
				if y then
					if y <= ref + 7.5 or (inst and inst:IsA("Terrain")) or isNearGoal then
						return y, isW
					end
				end
			end
		end
		local hiStart = realCeil and ceilCap or (ref + 160)
		local hiY, hiW = probeGroundAt(xzPos, hiStart, 420, exc, ignoreWater)
		if hiY then return hiY, hiW end
		return (isNearGoal and fallbackY or ref or fallbackY or 18), false
	end

	function Travel.walkTo(goalPos, stopDist, checkStop)
		local r, h = S.hrp(), S.hum()
		if not r or not h or h.Health <= 0 then return false end
		stopDist = stopDist or 5
		if (r.Position - goalPos).Magnitude <= stopDist then return true end
		travelSeq = travelSeq + 1
		local mySeq = travelSeq
		S.State.travelCancel = false
		Travel.dismountHorse()

		r = S.hrp()
		if not r then return false end
		local directDist = (r.Position - goalPos).Magnitude
		local wps = nil
		-- Fast straight walk for short same-floor distances when line of sight is open (avoids Pathfinding roof/stair loops)
		if directDist < 32 and math.abs(r.Position.Y - goalPos.Y) < 8 then
			local rcP = RaycastParams.new()
			rcP.FilterType = Enum.RaycastFilterType.Exclude
			rcP.RespectCanCollide = true
			rcP.FilterDescendantsInstances = { S.char() }
			local origin = r.Position + Vector3.new(0, 2.2, 0)
			local delta = goalPos - origin
			local hit = delta.Magnitude > 1 and workspace:Raycast(origin, delta.Unit * math.max(1, delta.Magnitude - 2.5), rcP) or nil
			if not hit or not hit.Instance or not hit.Instance.CanCollide or hit.Distance > directDist - 3.5 then
				wps = { { Position = r.Position, Action = Enum.PathWaypointAction.Walk }, { Position = goalPos, Action = Enum.PathWaypointAction.Walk } }
			end
		end
		if not wps then
			local path = PathfindingService:CreatePath({ AgentRadius = 2.2, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 6 })
			local ok = pcall(function() path:ComputeAsync(r.Position, goalPos) end)
			wps = (ok and path.Status == Enum.PathStatus.Success) and path:GetWaypoints() or { { Position = goalPos, Action = Enum.PathWaypointAction.Walk } }
		end

		for i = 2, #wps do
			if not S.alive or mySeq ~= travelSeq or S.State.travelCancel or (checkStop and checkStop()) then return false end
			local wp = wps[i]
			if wp.Action == Enum.PathWaypointAction.Jump then h.Jump = true end
			r = S.hrp()
			if not r or h.Health <= 0 then return false end
			local wpStartDist = (Vector3.new(wp.Position.X, 0, wp.Position.Z) - Vector3.new(r.Position.X, 0, r.Position.Z)).Magnitude
			local wpTimeout = math.max(4.5, (wpStartDist / 11) + 2.5)
			local wpReach = (i == #wps) and math.min(stopDist, 3.8) or 4.5
			h:MoveTo(wp.Position)
			local t0 = tick()
			local lastMoveAt = t0
			local lastP, lastPT = r.Position, tick()
			while S.alive and mySeq == travelSeq and not S.State.travelCancel and (not checkStop or not checkStop()) do
				r = S.hrp()
				if not r or h.Health <= 0 then return false end
				local flatWp = Vector3.new(r.Position.X - wp.Position.X, 0, r.Position.Z - wp.Position.Z).Magnitude
				local flatGoal = Vector3.new(r.Position.X - goalPos.X, 0, r.Position.Z - goalPos.Z).Magnitude
				if (flatWp <= wpReach and math.abs(r.Position.Y - wp.Position.Y) < 8)
					or (flatGoal <= stopDist and math.abs(r.Position.Y - goalPos.Y) < 8) then
					break
				end
				local now = tick()
				if now - lastMoveAt > 2.0 then
					h:MoveTo(wp.Position)
					lastMoveAt = now
				end
				if (r.Position - lastP).Magnitude > 0.6 then
					lastP = r.Position; lastPT = now
				elseif now - lastPT > 0.85 then
					h.Jump = true
					h:MoveTo(wp.Position)
					lastMoveAt = now
					lastPT = now
				end
				if now - t0 > wpTimeout then break end
				task.wait(0.06)
			end
		end
		r = S.hrp()
		if r and (r.Position - goalPos).Magnitude > stopDist and not S.State.travelCancel then
			h:MoveTo(goalPos)
			local t0 = tick()
			local lastMoveAt = t0
			while S.alive and not S.State.travelCancel and tick() - t0 < 4.5 do
				r = S.hrp()
				if not r or (r.Position - goalPos).Magnitude <= stopDist then break end
				if tick() - lastMoveAt > 2.0 then
					h:MoveTo(goalPos)
					lastMoveAt = tick()
				end
				task.wait(0.06)
			end
		end
		return r and (r.Position - goalPos).Magnitude <= (stopDist + 4)
	end

	-- Smooth Horse / A* Tween & Ride engine (matches VEXORA_VX MapData A* + replan + micro-warp)
	function Travel.tweenTo(goalPos, stopDist, labelName, checkStop)
		local r = S.hrp()
		if not r then return false end
		stopDist = stopDist or 6
		local dist = (r.Position - goalPos).Magnitude
		if dist <= stopDist then return true end

		travelSeq = travelSeq + 1
		local mySeq = travelSeq
		S.State.travelCancel = false
		S.State.travelBusy = true
		S.State.travelGoal = labelName or "เป้าหมาย"
		S.VUI.setStatus("เดินทาง: " .. S.State.travelGoal .. string.format(" (%.0f m)", dist))

		local useHorse = S.Cfg.HorseRide and dist >= (tonumber(S.Cfg.HorseMinDist) or 120)
		local horseModel
		if useHorse then
			horseModel = Travel.mountHorse()
		end
		if not S.alive or mySeq ~= travelSeq or S.State.travelCancel then
			S.State.travelBusy = false
			return false
		end
		local isRideMode = (S.Cfg.TravelMode == "ride" and horseModel ~= nil)
		-- Cap tween speed safely: mounted horses match server speed multiplier (~46*mult, safe <= 62), unmounted <= 26 to prevent anti-cheat pullbacks
		local horseMult = (horseModel and tonumber(horseModel:GetAttribute("SpeedMultiplier"))) or 1.2
		local safeHorseMax = math.clamp(46 * horseMult * 0.96, 42, 64)
		local speed = horseModel and math.clamp(tonumber(S.Cfg.TweenSpeed) or 55, 25, safeHorseMax) or math.clamp(tonumber(S.Cfg.WalkBoost) or 16, 16, 26)
		if isRideMode then
			speed = math.clamp(50 * ((tonumber(S.Cfg.HorseSpeed) or 120) / 100), 28, 70)
		end

		if S.Cfg.RespawnBack and S.Cfg.PreferredSpawnTown ~= "" and dist > 2600 then
			local nTown = Travel.nearestTown(goalPos)
			if nTown and (nTown.pos - goalPos).Magnitude + 800 < dist and S.R.SpawnSelect then
				pcall(function() S.R.SpawnSelect:FireServer("Choose", nTown.id) end)
			end
		end

		S.VUI.setStatus("คำนวณเส้นทาง...")
		local blocked = {}
		local allowWater = (S.Cfg.DragonWater == true)
		local wps = { goalPos }
		local MINE_CENTER = Vector3.new(-1035, 30, -905)
		local MINE_MOUTH = Vector3.new(-963, 31, -871)
		local goalInMine = (Vector3.new(goalPos.X - MINE_CENTER.X, 0, goalPos.Z - MINE_CENTER.Z).Magnitude < 230 and goalPos.Y < 135)
		local startInMine = (Vector3.new(r.Position.X - MINE_CENTER.X, 0, r.Position.Z - MINE_CENTER.Z).Magnitude < 190 and r.Position.Y < 120)
		local avoidMine = (not goalInMine and not startInMine)
		if avoidMine then
			local gNav = getNavGrid()
			if gNav then
				for gr = 1, gNav.rows do
					for gc = 1, gNav.cols do
						local wx = gNav.x0 + (gc - 0.5) * gNav.cs
						local wz = gNav.z0 + (gr - 0.5) * gNav.cs
						if ((wx - MINE_CENTER.X) ^ 2 + (wz - MINE_CENTER.Z) ^ 2) < (150 ^ 2) then
							blocked[(gr - 1) * gNav.cols + gc] = true
						end
					end
				end
			end
		end
		local wpList = nil
		if avoidMine then
			-- Check if straight travel segment crosses near Mining Cave; if so, skirt smoothly along North valley (z ~ -735)
			local ax, az = r.Position.X, r.Position.Z
			local bx, bz = goalPos.X, goalPos.Z
			local abx, abz = bx - ax, bz - az
			local ab2 = abx * abx + abz * abz
			if ab2 > 1 then
				local t = math.clamp(((MINE_CENTER.X - ax) * abx + (MINE_CENTER.Z - az) * abz) / ab2, 0, 1)
				local cx, cz = ax + abx * t, az + abz * t
				if ((cx - MINE_CENTER.X) ^ 2 + (cz - MINE_CENTER.Z) ^ 2) < (220 ^ 2) then
					wpList = {}
					if bx < ax then
						if ax > -900 then table.insert(wpList, Vector3.new(-870, 32, -735)) end
						table.insert(wpList, Vector3.new(-1060, 56, -730))
						if bx < -1230 then table.insert(wpList, Vector3.new(-1265, 45, -720)) end
						if bx < -1480 then table.insert(wpList, Vector3.new(-1510, 12, -720)) end
					else
						if ax < -1480 then table.insert(wpList, Vector3.new(-1510, 12, -720)) end
						if ax < -1230 then table.insert(wpList, Vector3.new(-1265, 45, -720)) end
						table.insert(wpList, Vector3.new(-1060, 56, -730))
						if bx > -900 then table.insert(wpList, Vector3.new(-870, 32, -735)) end
					end
					table.insert(wpList, goalPos)
				end
			end
		end
		-- Only use Road/Bridge grid A* when avoiding water (DragonWater=false); otherwise direct + Mining Cave bypass routes cleanly across open ground
		local gridTarget = (wpList and wpList[1]) or goalPos
		if not allowWater then
			local candWps = findGridAStar(r.Position, gridTarget, false, blocked)
			if candWps and #candWps > 1 then
				local pathLen = 0
				local prev = r.Position
				for _, pt in ipairs(candWps) do
					pathLen = pathLen + Vector3.new(pt.X - prev.X, 0, pt.Z - prev.Z).Magnitude
					prev = pt
				end
				local refDist = Vector3.new(gridTarget.X - r.Position.X, 0, gridTarget.Z - r.Position.Z).Magnitude
				if pathLen <= refDist * 1.45 + 60 then
					wps = candWps
					if wpList then
						for i = 2, #wpList do table.insert(wps, wpList[i]) end
					end
				elseif wpList then
					wps = wpList
				end
			elseif wpList then
				wps = wpList
			end
		elseif wpList then
			wps = wpList
		end
		local wpIdx = 1

		-- Anchor cursor to actual horse pivot (not rider saddle height!) and preserve true ground-to-pivot height (~1.5 studs)
		local curPos = (horseModel and horseModel.Parent) and horseModel:GetPivot().Position or r.Position
		local gy0 = Travel.groundY(curPos, curPos.Y, curPos.Y, true)
		local rideH = (horseModel and math.clamp(curPos.Y - gy0, 1.1, 2.5)) or 3.1
		local lastRep, pulls, lastRemountAt = tick(), 0, 0
		local cliffClimbUntil = 0
		local smoothLook = Vector3.new(r.CFrame.LookVector.X, 0, r.CFrame.LookVector.Z)
		if smoothLook.Magnitude < 0.05 then smoothLook = Vector3.new(0, 0, -1) else smoothLook = smoothLook.Unit end
		local bestGoalDist, lastImproveT = (goalPos - curPos).Magnitude, tick()
		local obsRC = RaycastParams.new()
		obsRC.FilterType = Enum.RaycastFilterType.Exclude
		obsRC.RespectCanCollide = true
		obsRC.IgnoreWater = true
		local terrRC = RaycastParams.new()
		terrRC.FilterType = Enum.RaycastFilterType.Include
		terrRC.FilterDescendantsInstances = { workspace.Terrain }
		terrRC.IgnoreWater = true
		local lastProgT, lastProgPos = tick(), curPos
		local pullbackCooldownUntil = 0
		local function slideAlongNormal(wantDir, hitNorm)
			local nf = Vector3.new(hitNorm.X, 0, hitNorm.Z)
			if nf.Magnitude < 0.05 then return nil end
			nf = nf.Unit
			local tA = Vector3.new(-nf.Z, 0, nf.X)
			local tB = -tA
			return (tA:Dot(wantDir) >= tB:Dot(wantDir)) and tA or tB, nf
		end

		-- Genuine "ride" mode: hook HorseRideClient's upvalue getMoveVector (no camera interference) + VIM fallback
		local rideHooked = false
		local vimUsed = false
		local vimSvc = nil
		if isRideMode then
			rideHooked = ensureRideHook()
			if not rideHooked then
				pcall(function() vimSvc = game:GetService("VirtualInputManager") end)
			end
			if S.R.HorseThrottle then pcall(function() S.R.HorseThrottle:FireServer(true) end) end
		end
		local function restoreRideCtrl()
			activeRideDir = nil
			if vimUsed and vimSvc then
				pcall(function() vimSvc:SendKeyEvent(false, Enum.KeyCode.W, false, game) end)
				vimUsed = false
			end
			if isRideMode and S.R.HorseThrottle then pcall(function() S.R.HorseThrottle:FireServer(false) end) end
		end

		while S.alive and mySeq == travelSeq and not S.State.travelCancel and (not checkStop or not checkStop()) do
			local dt = RunService.Heartbeat:Wait()
			r = S.hrp()
			local h = S.hum()
			if not r or not h or h.Health <= 0 then
				restoreRideCtrl()
				S.State.travelBusy = false
				return false
			end
			if horseModel and not Travel.isMounted() then
				if S.Cfg.HorseRide and tick() - lastRemountAt > 4 then
					lastRemountAt = tick()
					local _, overW = Travel.groundY(r.Position, r.Position.Y, r.Position.Y)
					local hasWW = horseModel:GetAttribute("WaterWalk") == true
					if not overW or hasWW then
						horseModel = Travel.mountHorse()
					else
						horseModel = nil
					end
				elseif not S.Cfg.HorseRide then
					horseModel = nil
				end
				curPos = (horseModel and horseModel.Parent) and horseModel:GetPivot().Position or r.Position
				local gNow = Travel.groundY(curPos, curPos.Y, curPos.Y)
				rideH = (horseModel and math.clamp(curPos.Y - gNow, 1.1, 2.4)) or 3.1
			end

			-- Detect server anti-cheat pullback and throttle speed cleanly
			local actualPos = (horseModel and horseModel.Parent) and horseModel:GetPivot().Position or r.Position
			if (actualPos - curPos).Magnitude > 32 then
				pulls = pulls + 1
				curPos = actualPos
				speed = math.max(30, speed * 0.82)
				pullbackCooldownUntil = tick() + 0.35
				local g = getNavGrid()
				if g and inMapBounds(g, curPos) then
					local bc, br = worldToCell(g, curPos)
					blocked[(br - 1) * g.cols + bc] = true
					wps = findGridAStar(curPos, goalPos, allowWater, blocked) or { goalPos }
					wpIdx = 1
				end
				if pulls >= 4 and (goalPos - curPos).Magnitude <= 30 then
					break
				end
			end

			local flatGoal = Vector3.new(goalPos.X - curPos.X, 0, goalPos.Z - curPos.Z)
			if flatGoal.Magnitude < bestGoalDist - 2 then
				bestGoalDist = flatGoal.Magnitude
				lastImproveT = tick()
			elseif tick() - lastImproveT > 3.2 and flatGoal.Magnitude <= math.max(stopDist + 18, 30) then
				break
			elseif (horseModel or isRideMode) and flatGoal.Magnitude <= 65 and tick() - lastImproveT > 2.4 then
				restoreRideCtrl()
				Travel.dismountHorse()
				horseModel = nil
				isRideMode = false
				break
			end
			-- Precision final approach: dismount cleanly before tight piers/NPCs/shorelines so horse never circles
			if (horseModel or isRideMode) and flatGoal.Magnitude <= math.max(stopDist + 24, 34) and (not allowWater or flatGoal.Magnitude <= 34) then
				restoreRideCtrl()
				Travel.dismountHorse()
				horseModel = nil
				isRideMode = false
				curPos = (S.hrp() and S.hrp().Position) or curPos
				rideH = 3.1
			end
			if flatGoal.Magnitude <= stopDist and (math.abs(goalPos.Y - curPos.Y) <= 8 or flatGoal.Magnitude <= 6) then
				break
			end

			local curWp = wps[wpIdx] or goalPos
			local wpDelta = Vector3.new(curWp.X - curPos.X, 0, curWp.Z - curPos.Z)
			if wpIdx < #wps and wpDelta.Magnitude < 14 then
				wpIdx = wpIdx + 1
				curWp = wps[wpIdx] or goalPos
				wpDelta = Vector3.new(curWp.X - curPos.X, 0, curWp.Z - curPos.Z)
			end

			-- Pure VEXORA_VX straight waypoint vector (zero per-frame 26-angle zig-zag scanning)
			local stepDir = wpDelta.Magnitude > 0.1 and wpDelta.Unit or Vector3.zero
			if S.Cfg.AvoidPlayers and flatGoal.Magnitude > 500 then
				for _, pl in ipairs(Players:GetPlayers()) do
					if pl ~= lp and pl.Character then
						local pr = pl.Character:FindFirstChild("HumanoidRootPart")
						if pr then
							local off = Vector3.new(curPos.X - pr.Position.X, 0, curPos.Z - pr.Position.Z)
							if off.Magnitude > 0.1 and off.Magnitude < 90 then
								stepDir = (stepDir + off.Unit * 1.4).Unit
							end
						end
					end
				end
			end

			if isRideMode and horseModel and horseModel.Parent then
				h.WalkSpeed = math.max(h.WalkSpeed, 26)
				if rideHooked then
					activeRideDir = stepDir.Magnitude > 0.05 and Vector3.new(stepDir.X, 0, stepDir.Z).Unit or nil
				elseif stepDir.Magnitude > 0.05 then
					pcall(function() h:Move(Vector3.new(stepDir.X, 0, stepDir.Z), false) end)
					if vimSvc and not UserInputService.TouchEnabled then
						local cam = workspace.CurrentCamera
						if cam then
							local cp = cam.CFrame.Position
							cam.CFrame = CFrame.lookAt(cp, cp + Vector3.new(stepDir.X, 0, stepDir.Z))
						end
						if not vimUsed then
							vimUsed = true
							pcall(function() vimSvc:SendKeyEvent(true, Enum.KeyCode.W, false, game) end)
						end
					end
				elseif vimUsed and vimSvc then
					vimUsed = false
					pcall(function() vimSvc:SendKeyEvent(false, Enum.KeyCode.W, false, game) end)
				else
					pcall(function() h:Move(Vector3.zero, false) end)
				end
				curPos = horseModel:GetPivot().Position
			elseif tick() >= pullbackCooldownUntil then
				local moveAmt = math.min(speed * math.min(dt, 0.05), math.max(wpDelta.Magnitude, 0.5))
				local climbingTerr = tick() < cliffClimbUntil
				obsRC.FilterDescendantsInstances = buildExclude()
				if stepDir.Magnitude > 0.05 and moveAmt > 0.05 then
					local blkHit = nil
					for _, dy in ipairs({ 2.0, 3.8 }) do
						local rh = workspace:Raycast(curPos + Vector3.new(0, dy, 0), stepDir * (moveAmt + 3.4), obsRC)
						if rh and rh.Instance and rh.Instance.CanCollide and rh.Normal.Y < 0.65 then
							if not (climbingTerr and rh.Instance:IsA("Terrain")) then
								if not blkHit or rh.Distance < blkHit.Distance then blkHit = rh end
							end
						end
					end
					if blkHit then
						if blkHit.Instance:IsA("Terrain") then
							if workspace:Raycast(curPos + Vector3.new(0, 4, 0), Vector3.new(0, 260, 0), terrRC) == nil then
								cliffClimbUntil = tick() + 3.0
								climbingTerr = true
							end
						else
							local tang, nf = slideAlongNormal(stepDir, blkHit.Normal)
							if tang then
								local pushOut = (blkHit.Distance < 2.6) and (nf * 0.4) or Vector3.zero
								stepDir = (tang + pushOut).Unit
							else
								moveAmt = math.max(0, blkHit.Distance - 2.2)
							end
						end
					end
				end

				local nextXZ = curPos + stepDir * moveAmt
				local nearG = flatGoal.Magnitude < 35
				local refY = nearG and goalPos.Y or curPos.Y
				local gy, isW = Travel.groundY(nextXZ, goalPos.Y, refY, nearG)
				if isW and not allowWater then
					allowWater = true
				end

				-- Direct Terrain-hugging vertical step + straight cliff ascent when obstructed by steep terrain
				local curGroundY = curPos.Y - rideH
				local climbNeed = gy - curGroundY
				local targetY = gy + rideH
				local stepDt = math.min(dt, 0.05)
				local maxClimb = math.clamp(speed * stepDt * 0.85, 0.25, 2.5)
				local maxDrop = math.clamp(speed * stepDt * 1.15, 0.32, 3.2)
				if not nearG and ((moveAmt > 0.2 and climbNeed / moveAmt > 1.35 and climbNeed > 4.2) or climbingTerr) then
					if workspace:Raycast(curPos + Vector3.new(0, 4, 0), Vector3.new(0, 260, 0), terrRC) == nil then
						local terrFace = stepDir.Magnitude > 0.05 and workspace:Raycast(curPos + Vector3.new(0, maxClimb + 1.4, 0), stepDir * (moveAmt + 2.6), terrRC) or nil
						if terrFace or targetY > curPos.Y + maxClimb * 1.1 then
							local climbStepY = math.clamp(speed * stepDt * 0.72, 0.22, 2.2)
							local safeHoriz = terrFace and math.max(0, math.min(terrFace.Distance - 1.6, moveAmt * 0.45)) or (moveAmt * 0.35)
							nextXZ = curPos + stepDir * safeHoriz
							targetY = curPos.Y + climbStepY
							cliffClimbUntil = math.max(cliffClimbUntil, tick() + 1.6)
						end
					elseif targetY > curPos.Y + maxClimb then
						targetY = curPos.Y + maxClimb
					end
				elseif targetY > curPos.Y + maxClimb and not nearG then
					local climbRatio = math.clamp(maxClimb / math.max(targetY - curPos.Y, 0.01), 0.25, 1)
					nextXZ = curPos + stepDir * (moveAmt * climbRatio)
					gy = Travel.groundY(nextXZ, goalPos.Y, curPos.Y, false)
					targetY = math.min(gy + rideH, curPos.Y + maxClimb)
				end
				if targetY < curPos.Y - maxDrop and not nearG then
					targetY = curPos.Y - maxDrop
				end
				local nextY = targetY
				local nextPos = Vector3.new(nextXZ.X, nextY, nextXZ.Z)
				if stepDir.Magnitude > 0.05 and (nextPos - curPos).Magnitude > 0.1 then
					local flatStep = Vector3.new(stepDir.X, 0, stepDir.Z)
					if flatStep.Magnitude > 0.05 then
						smoothLook = smoothLook:Lerp(flatStep.Unit, 0.35).Unit
					end
				end
				local look = nextPos + smoothLook
				local cf = CFrame.lookAt(nextPos, Vector3.new(look.X, nextPos.Y, look.Z))
				if horseModel and horseModel.Parent then
					pcall(function()
						horseModel:PivotTo(cf)
						local hr = horseModel:FindFirstChild("HumanoidRootPart")
						if hr then hr.AssemblyLinearVelocity = Vector3.zero end
					end)
				else
					pcall(function()
						r.CFrame = cf
						r.AssemblyLinearVelocity = Vector3.zero
					end)
				end
				curPos = nextPos
			end

			if tick() - lastRep >= 0.4 then
				lastRep = tick()
				local modeTag = isRideMode and "ขี่ม้า · เหลือ " or (horseModel and "ทวีนม้า · เหลือ " or "เดิน/วิ่ง · เหลือ ")
				S.VUI.setStatus(modeTag .. string.format("%.0f", flatGoal.Magnitude))
			end

			if (curPos - lastProgPos).Magnitude > 3.5 then
				lastProgPos = curPos
				lastProgT = tick()
			elseif tick() - lastProgT > 2.2 then
				lastProgT = tick()
				local flatDir = Vector3.new(curWp.X - curPos.X, 0, curWp.Z - curPos.Z)
				if flatDir.Magnitude > 1 and workspace:Raycast(curPos + Vector3.new(0, 4, 0), Vector3.new(0, 260, 0), terrRC) == nil then
					local fU = flatDir.Unit
					if workspace:Raycast(curPos + Vector3.new(0, 2.2, 0), fU * 14, terrRC) or Travel.groundY(curPos + fU * 12, curPos.Y, curPos.Y + 35, false) > curPos.Y + 3 then
						cliffClimbUntil = tick() + 4.5
					end
				end
			end

			-- Single-shot local Pathfinding detour only if truly stalled on a building/fence for > 5.0s
			if tick() - lastImproveT > 5.0 then
				cliffClimbUntil = 0
				if horseModel then
					Travel.dismountHorse()
					horseModel = nil
					isRideMode = false
				end
				local myPos = S.hrp() and S.hrp().Position or curPos
				local segTarget = (flatGoal.Magnitude > 140) and (myPos + flatGoal.Unit * 120) or goalPos
				local segGy = Travel.groundY(segTarget, myPos.Y, myPos.Y, false)
				segTarget = Vector3.new(segTarget.X, segGy, segTarget.Z)
				local path = PathfindingService:CreatePath({ AgentRadius = 2.2, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 6 })
				local okP = pcall(function() path:ComputeAsync(myPos, segTarget) end)
				if okP and path.Status == Enum.PathStatus.Success then
					local pwps = path:GetWaypoints()
					if #pwps > 1 then
						Travel.walkTo(pwps[math.min(#pwps, 12)].Position, 4, checkStop)
					end
				elseif not S.State.travelCancel and (not checkStop or not checkStop()) then
					if S.Cfg.HorseRide then
						pcall(Travel.walkTo, myPos + Vector3.new(stepDir.Z, 0, -stepDir.X) * 18, 4, checkStop)
					end
				end
				if S.State.travelCancel or (checkStop and checkStop()) then break end
				travelSeq = travelSeq + 1
				mySeq = travelSeq
				if S.Cfg.HorseRide then horseModel = Travel.mountHorse() end
				curPos = (horseModel and horseModel.Parent) and horseModel:GetPivot().Position or (S.hrp() and S.hrp().Position) or curPos
				lastImproveT = tick()
				lastProgT = tick()
				lastProgPos = curPos
			end
		end

		restoreRideCtrl()
		S.State.travelBusy = false
		if mySeq ~= travelSeq then return false end
		if Travel.isMounted() then Travel.dismountHorse() end
		local finalR = S.hrp()
		if finalR then
			local fFlat = Vector3.new(finalR.Position.X - goalPos.X, 0, finalR.Position.Z - goalPos.Z).Magnitude
			if fFlat > stopDist and fFlat <= 45 and not S.State.travelCancel then
				Travel.walkTo(goalPos, stopDist, checkStop)
				finalR = S.hrp()
			end
		end
		local ok = false
		if finalR then
			local fDist = (finalR.Position - goalPos).Magnitude
			local fFlat = Vector3.new(finalR.Position.X - goalPos.X, 0, finalR.Position.Z - goalPos.Z).Magnitude
			ok = (fDist <= (stopDist + 22)) or (fFlat <= (stopDist + 14))
		end
		if ok then S.VUI.setStatus("ถึงแล้ว: " .. (S.State.travelGoal or "")) end
		return ok
	end

	-- Smart goTo: uses walkTo when close or below HorseMinDist on same terrain level, tweenTo/A* when far
	function Travel.goTo(goalPos, stopDist, labelName, checkStop)
		local r = S.hrp()
		if not r then return false end
		stopDist = stopDist or 6
		S.State.travelCancel = false
		local dist = (r.Position - goalPos).Magnitude
		if dist <= stopDist then return true end
		local minHorse = tonumber(S.Cfg.HorseMinDist) or 120
		if (dist < 60 or (dist < minHorse and not Travel.isMounted())) and math.abs(r.Position.Y - goalPos.Y) < 22 then
			return Travel.walkTo(goalPos, stopDist, checkStop)
		end
		return Travel.tweenTo(goalPos, stopDist, labelName, checkStop)
	end
end)()

-- =========================================================================
-- 7. ECONOMY: SELLING, NOSELL FILTER, GEAR BUY, FORGE, REWARDS, MERCHANT
-- =========================================================================
;(function()
	local Eco = {}
	S.Eco = Eco

	local ORE_KEEP_MAP = {
		ore_leklai   = "leklai",
		ore_nagagem  = "nagagem",
		ore_sapphire = "sapphire",
		ore_ruby     = "ruby",
		ore_chad     = "chad",
		ore_emerald  = "emerald",
		ore_diamond  = "diamond",
		ore_gold     = "gold",
		ore_iron     = "iron",
		ore_copper   = "copper",
	}

	function Eco.isNoSell(id)
		id = tostring(id or "")
		-- Check Pickaxe/Mining no-sell checkboxes
		local oreKey = ORE_KEEP_MAP[id]
		if oreKey and S.MineKeepOres[oreKey] then return true end
		-- Check NoSell list
		for k, v in pairs(S.Cfg.NoSell or {}) do
			if v == id or (k == id and v == true) then return true end
		end
		-- Never auto-sell tools/spells/consumables kept for utility
		if id:find("^tool_") or id:find("^spell_") or id == "rice" or id == "water" or id == "sticky" or id == "fishtrap" or id == "rice_seed" then
			return true
		end
		if S.Cfg.GraveSkipCheap and S.ItemDB and S.ItemDB.Items and S.ItemDB.Items[id] then
			local pr = tonumber(S.ItemDB.Items[id].sellPrice or S.ItemDB.Items[id].price) or 0
			if pr > 0 and pr < 100 and id:find("^grave_") then return true end
		end
		return false
	end

	function Eco.nearestItemBuyerPos()
		local r = S.hrp()
		local myPos = r and r.Position
		local candidates = {
			Vector3.new(-133, 17, 902),
			Vector3.new(-4602.2, 190.6, 3500.6),
			Vector3.new(415.5, 22.6, 11288),
		}
		local best, bestD = candidates[1], math.huge
		for _, p in ipairs(candidates) do
			local d = myPos and (p - myPos).Magnitude or 0
			if d < bestD then bestD = d; best = p end
		end
		return best
	end

	function S.doSell(manual)
		if Eco.selling then return 0 end
		Eco.selling = true
		local soldCount = 0
		pcall(function()
			local backPos = S.hrp() and S.hrp().Position
			local bag = S.refreshInv(true)
			local toSell = {}
			for _, slot in pairs(bag) do
				if type(slot) == "table" and slot.id and not tostring(slot.id):find("^fish_") then
					local id = tostring(slot.id)
					if not Eco.isNoSell(id) then
						toSell[id] = (toSell[id] or 0) + (tonumber(slot.q or slot.qty or slot.count) or 1)
					end
				end
			end
			if next(toSell) == nil then
				if manual then S.VUI.notify("ไม่มีของที่ขายได้ในย่าม", 2.5) end
				return
			end
			local buyerPos = Eco.nearestItemBuyerPos()
			S.VUI.setStatus("กำลังเดินทางไปขายของ...")
			if not S.Travel.goTo(buyerPos, 10, "คนรับขายของ") then return end
			task.wait(0.25)
			if not S.R.ItemTrade then S.R.ItemTrade = S.rem("ItemBuyer", "Trade") end
			for id, q in pairs(toSell) do
				if not S.alive then break end
				if S.R.ItemTrade then
					local ok, res = pcall(function() return S.R.ItemTrade:InvokeServer("Sell", id, q) end)
					if ok and res ~= false then soldCount = soldCount + q end
					task.wait(0.12)
				end
			end
			S.refreshInv(true)
			if S.Cfg.RespawnBack and S.State.lastFarmPos then
				-- Reset/respawn near farm if toggled, else return if requested
				local h = S.hum()
				if h and not manual then
					-- Only travel back if same mode is still active
					S.Travel.goTo(S.State.lastFarmPos, 14, "กลับจุดฟาร์ม")
				end
			elseif S.Cfg.FishSellReturn and backPos and not S.Cfg.ResetWhenFull then
				S.Travel.goTo(backPos, 14, "กลับจุดเดิม")
			end
		end)
		Eco.selling = false
		if soldCount > 0 then
			S.VUI.notify("ขายของแล้ว " .. tostring(soldCount) .. " ชิ้น", 3)
		end
		return soldCount
	end

	-- Pickaxe Upgrade Sequence (Shop & Forge)
	function S.buyTool(targetLv, allowWalk)
		local target = tonumber(targetLv) or tonumber(S.Cfg.PickTarget) or 0
		if target == 0 then return false end
		local curLv = S.bestPickLevel()
		local money = S.getMoney()
		local keepMoney = (tonumber(S.Cfg.MoneyKeepK) or 0) * 1000
		local wantLv = (target == -1) and 10 or math.min(target, 10)
		if curLv >= wantLv then return true end

		local nextLv = curLv + 1
		local info = S.pickLv[nextLv]
		if not info or money - keepMoney < info.price then return false end

		if allowWalk then
			local grocPos = Vector3.new(287, 18, -246)
			local r = S.hrp()
			if r and (r.Position - grocPos).Magnitude > 18 then
				S.VUI.setStatus("เดินไปซื้อ " .. info.nameTh .. "...")
				S.Travel.goTo(grocPos, 10, "ร้านขายของชำ")
			end
		end
		if not S.R.GroceryPick then S.R.GroceryPick = S.rem("GrocerySalesman", "BuyPickaxe") end
		if S.R.GroceryPick then
			local ok, res = pcall(function() return S.R.GroceryPick:InvokeServer(nextLv) end)
			if ok and res ~= false then
				S.VUI.notify("ซื้อ " .. info.nameTh .. " (Lv." .. nextLv .. ") สำเร็จ!", 3.5)
				S.refreshInv(true)
				return true
			end
		end
		return false
	end

	function Eco.tryForgePickaxe(manual)
		local forgePos = Vector3.new(-5432, 221, -3588)
		local r = S.hrp()
		if not r then return false end
		if (r.Position - forgePos).Magnitude > 16 then
			if not manual then return false end
			S.VUI.setStatus("เดินทางไปโรงตีเหล็กผาแดง...")
			if not S.Travel.goTo(forgePos, 10, "โรงตีเหล็กผาแดง") then return false end
		end
		if not S.R.ForgeUpgrade then S.R.ForgeUpgrade = S.rem("PickaxeForge", "Upgrade") end
		if not S.R.ForgeUpgrade then return false end
		local curForge = tonumber(lp:GetAttribute("ForgeLevel") or lp:GetAttribute("PickaxeForgeLevel")) or 0
		if curForge >= 5 then
			if manual then S.VUI.notify("ตีบวกอีเต้อเต็ม Lv.5 แล้ว!", 3) end
			return false
		end
		local ok, res, msg = pcall(function() return S.R.ForgeUpgrade:InvokeServer(curForge + 1) end)
		if ok and res == true then
			S.VUI.notify("ตีบวกอีเต้อเป็น Lv." .. tostring(curForge + 1) .. " สำเร็จ!", 3.5)
			return true
		elseif manual then
			S.VUI.notify("ตีบวกยังไม่พร้อม: " .. tostring(msg or res or "แร่/เงินไม่พอ"), 3)
		end
		return false
	end

	function Eco.buyFood(manual)
		local wantRice = tonumber(S.Cfg.BuyRiceQty) or tonumber(S.Cfg.FoodBuyQty) or 15
		local wantWater = tonumber(S.Cfg.BuyWaterQty) or tonumber(S.Cfg.FoodBuyQty) or 15
		local needR = math.max(0, wantRice - S.bagCount("rice"))
		local needW = math.max(0, wantWater - S.bagCount("water"))
		if needR == 0 and needW == 0 then
			if manual then S.VUI.notify("ข้าว/น้ำมีครบตามจำนวนแล้ว", 2.5) end
			return
		end
		local grocPos = Vector3.new(287, 18, -246)
		local r = S.hrp()
		if r and (r.Position - grocPos).Magnitude > 4000 then
			-- check branch grocery
			local branch = Vector3.new(-4465.9, 201.2, 3506.1)
			if (r.Position - branch).Magnitude < (r.Position - grocPos).Magnitude then grocPos = branch end
		end
		if not S.Travel.goTo(grocPos, 10, "ร้านขายของชำ (ซื้อข้าว/น้ำ)") then return end
		if not S.R.GroceryBuy then S.R.GroceryBuy = S.rem("GrocerySalesman", "Buy") end
		if S.R.GroceryBuy then
			if needR > 0 then pcall(function() S.R.GroceryBuy:InvokeServer("rice", needR) end); task.wait(0.15) end
			if needW > 0 then pcall(function() S.R.GroceryBuy:InvokeServer("water", needW) end); task.wait(0.15) end
		end
		S.refreshInv(true)
		if manual then S.VUI.notify("ซื้อข้าว/น้ำเรียบร้อย", 3) end
	end

	function S.ensureTool(toolName, itemCost)
		if S.hasTool(toolName) then return true end
		if not S.Cfg.AutoBuyGear then return false end
		local keep = (tonumber(S.Cfg.MoneyKeepK) or 0) * 1000
		if S.getMoney() - keep < (itemCost or 500) then return false end
		if toolName == "Shovel" or toolName == "Axe" then
			if S.Travel.goTo(Vector3.new(287, 18, -246), 10, "ซื้อ " .. toolName) then
				if S.R.GroceryBuy then
					pcall(function() S.R.GroceryBuy:InvokeServer("tool_" .. toolName, 1) end)
					task.wait(0.25)
					S.refreshInv(true)
				end
			end
		elseif toolName == "FishTrap" then
			if S.Travel.goTo(Vector3.new(-220, 6, 195), 10, "ซื้อไซดักปลา") then
				if S.R.FishShopTrade then
					local qty = math.clamp(tonumber(S.Cfg.BuyTrapQty) or 5, 1, 5)
					pcall(function() S.R.FishShopTrade:InvokeServer("BuyTrap", qty) end)
					task.wait(0.25)
					S.refreshInv(true)
				end
			end
		end
		return S.hasTool(toolName)
	end

	function Eco.claimAllRewards(manual)
		if not S.R.Rewards then S.R.Rewards = S.rem("PlayerRewards", "Remotes", "Request") end
		if not S.R.Rewards then return end
		local ok, res = pcall(function() return S.R.Rewards:InvokeServer("get") end)
		if not ok or type(res) ~= "table" or type(res.state) ~= "table" then return end
		local st = res.state
		local got = 0
		if type(st.daily) == "table" and st.daily.canClaim then
			local o1, r1 = pcall(function() return S.R.Rewards:InvokeServer("claimDaily") end)
			if o1 and type(r1) == "table" and r1.ok then got = got + 1 end
		end
		if type(st.tasks) == "table" and type(st.tasks.list) == "table" then
			for _, tk in ipairs(st.tasks.list) do
				if tk.state == "ready" then
					local o2, r2 = pcall(function() return S.R.Rewards:InvokeServer("claimTask", tk.id) end)
					if o2 and type(r2) == "table" and r2.ok then got = got + 1 end
					task.wait(0.15)
				end
			end
		end
		if manual then
			S.VUI.notify(got > 0 and ("รับรางวัลแล้ว " .. got .. " รายการ") or "ยังไม่มีรางวัลที่รับได้ตอนนี้", 3)
		end
	end

	-- Travelling Merchant Invest (ลงทุนพ่อค้าเร่ ตลาดม้า)
	local MERCH_PATH = "VEXORA/merchant_invest.json"
	Eco.merchantState = { investedAt = 0, rounds = 0, statusLbl = nil }
	do
		local raw = Exec.readFileSafe(MERCH_PATH)
		if raw then
			local ok, dec = pcall(function() return HttpService:JSONDecode(raw) end)
			if ok and type(dec) == "table" then
				Eco.merchantState.investedAt = tonumber(dec.investedAt) or 0
				Eco.merchantState.rounds = tonumber(dec.rounds) or 0
			end
		end
	end
	local function saveMerchant()
		Exec.writeFileSafe(MERCH_PATH, HttpService:JSONEncode({
			investedAt = Eco.merchantState.investedAt,
			rounds = Eco.merchantState.rounds,
		}))
	end

	function Eco.doMerchantVisit()
		local mPos = Vector3.new(-236, 17, -193)
		local prevMode = S.mode
		if prevMode then S.setMode(prevMode, false) end
		S.VUI.setStatus("กำลังเดินทางไปหาพ่อค้าเร่ (ตลาดม้า)...")
		if not S.Travel.goTo(mPos, 10, "พ่อค้าเร่ ตลาดม้า") then
			if prevMode then S.setMode(prevMode, true) end
			return false
		end
		task.wait(0.5)
		local prompt = nil
		local tqp = workspace:FindFirstChild("TitleQuestPoints")
		local pub = tqp and tqp:FindFirstChild("Public")
		local merch = pub and pub:FindFirstChild("Merchant")
		if merch then prompt = merch:FindFirstChildWhichIsA("ProximityPrompt", true) end
		if not prompt then
			for _, d in ipairs(workspace:GetDescendants()) do
				if d:IsA("ProximityPrompt") and d.Enabled and d.Parent and d.Parent:IsA("BasePart") then
					if (d.Parent.Position - mPos).Magnitude < 160 then
						local info = (d.Parent.Name .. " " .. d.ObjectText .. " " .. d.ActionText):lower()
						if info:find("พ่อค้า") or info:find("merchant") or info:find("ลงทุน") then
							prompt = d
							break
						end
					end
				end
			end
		end
		if prompt then
			Exec.triggerPrompt(prompt)
			Eco.merchantState.investedAt = os.time()
			Eco.merchantState.rounds = Eco.merchantState.rounds + 1
			saveMerchant()
			S.VUI.notify("คุย/ลงทุนพ่อค้าเร่เรียบร้อย!", 3.5)
		else
			S.VUI.notify("ยังไม่พบตัวพ่อค้าเร่ในจุด (อาจยังไม่เกิดหรือกำลังคูลดาวน์)", 3)
		end
		task.wait(0.4)
		if prevMode then S.setMode(prevMode, true) end
		return prompt ~= nil
	end

		-- Auto Redeem Promo Codes once (100% VEXORA_VX startup Rewards("redeem", code) parity)
		task.delay(3, function()
			if not S.alive or not S.R.Rewards then return end
			local codes = {
				"RELEASE", "SORRY", "1KPLAYER", "10KVISITS", "BETAGAME", "100KVISITS",
				"SHUTDOWN", "100KMONEY", "UPDATE1", "IMSORRYAIYA", "SORRYSLOW",
				"1000JOINS", "SORRYX2", "99REROLL", "DEMONHORSE", "ILOVEAIYA", "SORRYAIYA2",
			}
			S.Cfg.RedeemedCodes = type(S.Cfg.RedeemedCodes) == "table" and S.Cfg.RedeemedCodes or {}
			for _, code in ipairs(codes) do
				if not S.alive then break end
				if not S.Cfg.RedeemedCodes[code] then
					local ok = pcall(function() return S.R.Rewards:InvokeServer("redeem", code) end)
					if ok then S.Cfg.RedeemedCodes[code] = true end
					task.wait(0.15)
				end
			end
			S.save()
		end)

	-- Background loops: AutoEat, AutoDaily, Timed AutoSell, Merchant Watcher
	S.spawnLoop(function()
		task.wait(2)
		if S.Cfg.AutoDaily then pcall(Eco.claimAllRewards, false) end
		task.wait(28)
	end)

	local FOOD_EAT_IDS = {
		"dish_khao_tom_pla", "dish_kaprao_moo", "dish_tomyum_croc", "dish_kaeng_lueang_buek",
		"dish_pad_ped_tiger", "dish_pla_phao_khamin", "dish_kaeng_pa_moo", "dish_lai_pad_ped",
		"dish_khua_kling_croc", "dish_het_pad_prik", "dish_chuchee_pla_suea", "dish_kaeng_lueang_pla",
		"tomyum", "sticky", "rice",
	}
	local DRINK_IDS = { "coconut", "water", "tomyum", "dish_tomyum_croc", "dish_khao_tom_pla" }
	local function useFirstAvailable(idList)
		if next(S.Inv.bag) == nil or tick() - (S.Inv.at or 0) > 8 then S.refreshInv(true) end
		for _, id in ipairs(idList) do
			local idx = S.bagFind(id)
			if idx and S.useBagItem(id) then return true, id end
		end
		return false, nil
	end
	local function hasAnyBagId(idList)
		for _, id in ipairs(idList) do
			if S.bagCount(id) > 0 then return true end
		end
		return false
	end
	local function standFromMeditation()
		local c = S.char()
		if c and c:GetAttribute("TempleMeditating") == true then
			for _, rem in ipairs({ S.R.MysterySit, S.R.TempleSit }) do
				if rem then pcall(function() rem:FireServer("Stand") end) end
			end
			task.wait(0.25)
		end
	end
	local lastFoodBuyAttempt = 0
	local function tryConsumeNeed(idList, attrA, attrB)
		local before = tonumber(lp:GetAttribute(attrA) or lp:GetAttribute(attrB)) or 100
		local c = S.char()
		if not c then return false end
		local cs = c:GetAttribute("CombatState")
		if cs ~= nil and cs ~= "Idle" then return false end
		standFromMeditation()
		local okU, usedId = useFirstAvailable(idList)
		if not okU then return false end
		task.wait(0.55)
		local after = tonumber(lp:GetAttribute(attrA) or lp:GetAttribute(attrB)) or before
		if after <= before then
			-- Server blocks consuming while holding a combat/farm tool; unequip and retry once
			S.unequipTool()
			task.wait(0.12)
			if S.useBagItem(usedId) then
				task.wait(0.55)
			end
		end
		return true
	end

	S.spawnLoop(function()
		task.wait(0.8)
		if S.State.eating and tick() - (S.State.eatingAt or 0) > 6 then
			S.State.eating = false
		end
		if not S.Cfg.AutoEat then
			S.State.eating = false
			return
		end
		if S.State.eating then return end
		local hunger = tonumber(lp:GetAttribute("Hunger") or lp:GetAttribute("Food")) or 100
		local thirst = tonumber(lp:GetAttribute("Thirst") or lp:GetAttribute("Water")) or 100
		local needEat = hunger <= (tonumber(S.Cfg.EatBelow) or 70)
		local needDrink = thirst <= (tonumber(S.Cfg.DrinkBelow) or 60)
		if not (needEat or needDrink) then return end

		S.State.eating = true
		S.State.eatingAt = tick()
		pcall(function()
			if next(S.Inv.bag) == nil then S.refreshInv(true) end
			if needEat then
				if tryConsumeNeed(FOOD_EAT_IDS, "Hunger", "Food") then
					task.wait(0.6)
				end
			end
			if needDrink and S.Cfg.AutoEat then
				if tryConsumeNeed(DRINK_IDS, "Thirst", "Water") then
					task.wait(0.6)
				end
			end
			if S.Cfg.AutoBuyFood and tick() - lastFoodBuyAttempt > 45 then
				local noFood = needEat and not hasAnyBagId(FOOD_EAT_IDS)
				local noDrink = needDrink and not hasAnyBagId(DRINK_IDS)
				if noFood or noDrink then
					lastFoodBuyAttempt = tick()
					Eco.buyFood(false)
				end
			end
		end)
		S.State.eating = false
	end)

	local lastTimedSell = 0
	S.spawnLoop(function()
		task.wait(2)
		if S.Cfg.AutoSell and not S.Cfg.FishBoat and not Eco.selling then
			local iv = math.clamp(tonumber(S.Cfg.SellEvery) or 90, 20, 900)
			if tick() - lastTimedSell >= iv then
				lastTimedSell = tick()
				S.doSell(false)
			end
		end
	end)

	S.spawnLoop(function()
		task.wait(3)
		local st = Eco.merchantState
		if st.statusLbl and st.statusLbl.Parent then
			if st.investedAt > 0 then
				local rem = math.max(0, 3600 - (os.time() - st.investedAt))
				st.statusLbl.Text = rem > 0 and string.format("สถานะ: รอรับคืน %02d:%02d (รอบ %d)", rem // 60, rem % 60, st.rounds) or "สถานะ: ครบเวลา 1 ชม. พร้อมรับคืน!"
			else
				st.statusLbl.Text = "สถานะ: พร้อมลงทุน (เกณฑ์ " .. tostring(S.Cfg.MerchantThreshold) .. ")"
			end
		end
		if S.Cfg.MerchantAuto then
			local rem = st.investedAt > 0 and (3600 - (os.time() - st.investedAt)) or 0
			if st.investedAt > 0 and rem <= 0 then
				Eco.doMerchantVisit()
			elseif st.investedAt == 0 and S.getMoney() >= (tonumber(S.Cfg.MerchantThreshold) or 1000000) then
				Eco.doMerchantVisit()
			end
		end
	end)
end)()

-- =========================================================================
-- 8A. FISHING MODULE + REAL MINIGAME (100% SUWANA FIX 3 Fish/AutoFish/FishSell)
-- =========================================================================
;(function()
	local Fish = S.Fish
	local FishSell = Fish.sell
	local AutoFish = Fish.auto
	local tickFish = os.clock

	local function remFish(...)
		local o = ReplicatedStorage
		for _, n in ipairs({ ... }) do
			o = o and o:FindFirstChild(n)
			if not o then return nil end
		end
		return o
	end

	local FishActRem = S.R.FishAct or remFish("Fishing", "Remotes", "Action")
	local FishStateRem = remFish("Fishing", "Remotes", "State")
	local BagActRem = S.R.BagAct or remFish("ThaiBag", "Remotes", "Action")
	local FishBuyerTrade = S.R.FishBuyer or remFish("FishBuyer", "Trade")
	local FishCfgMod = nil
	pcall(function() FishCfgMod = require(ReplicatedStorage.Fishing.FishingConfig) end)
	local FishDBMod = S.FishDB
	if not FishDBMod then pcall(function() FishDBMod = require(ReplicatedStorage.Fishing.FishDB) end) end

	local lastBagReady = 0
	local function requestBagSync()
		if BagActRem and tickFish() - lastBagReady > 3 then
			lastBagReady = tickFish()
			pcall(function() BagActRem:FireServer("ready") end)
		end
		S.refreshInv(false)
	end
	Fish.requestBagSync = requestBagSync

	-- Exact SUWANA FIX 3 AutoFish state & FishingGui minigame solver
	AutoFish.ev = ""
	AutoFish.evT = 0
	AutoFish.holding = false
	AutoFish.status = "ปิด"
	AutoFish.caught = 0
	AutoFish.lost = 0
	AutoFish.aim = nil
	AutoFish.aimPow = 0.6
	AutoFish.hooked = false
	AutoFish.lastZ = nil
	AutoFish.lastT = 0
	AutoFish.lastCastT = 0
	AutoFish.noWater = 0
	AutoFish.touchIn = nil
	AutoFish.touchChanged = nil
	AutoFish.uiLbl = nil

	if FishStateRem and FishStateRem:IsA("RemoteEvent") then
		S.trackConn(FishStateRem.OnClientEvent:Connect(function(st, _p)
			local ev = type(st) == "table" and tostring(st.state or st.phase or st.ev or "") or tostring(st or "")
			if ev == "Cast" or ev == "Waiting" or ev == "Bite" or ev == "Reel" or ev == "Caught" or ev == "Idle" or ev == "NoWater" then
				if ev == "Idle" and AutoFish.ev == "Reel" then AutoFish.lost = AutoFish.lost + 1 end
				if ev == "Caught" then AutoFish.caught = AutoFish.caught + 1 end
				if ev == "NoWater" then AutoFish.noWater = AutoFish.noWater + 1 end
				if ev == "Bite" then AutoFish.hooked = false end
				AutoFish.ev, AutoFish.evT = ev, os.clock()
				AutoFish.lastZ = nil
			end
		end))
	end

	function AutoFish.getSummary()
		if not S.Cfg.AutoFish and not S.Cfg.FishBoat then return "ตกปลา: ปิดอยู่" end
		return string.format("%s | ได้ %d · หลุด %d", tostring(AutoFish.status), tonumber(AutoFish.caught) or 0, tonumber(AutoFish.lost) or 0)
	end

	function AutoFish.dumpGui()
		local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
		local fg = pg and pg:FindFirstChild("FishingGui")
		if not fg then S.VUI.notify("ยังไม่พบ FishingGui ใน PlayerGui", 3); return end
		local reel = fg:FindFirstChild("Reel")
		local tr = reel and reel:FindFirstChild("Track")
		local msg = string.format("FishingGui.Enabled=%s | Reel=%s | Track=%s",
			tostring(fg.Enabled), tostring(reel and reel.Visible), tostring(tr ~= nil))
		S.VUI.notify(msg, 4)
	end

	local function afRod()
		local ch = lp and lp.Character
		if not ch then return nil end
		for _, t in ipairs(ch:GetChildren()) do
			if t:IsA("Tool") then
				local n = string.lower(t.Name)
				if string.find(n, "fishingrod", 1, true)
					or string.find(n, "rod", 1, true)
					or string.find(n, "fish", 1, true)
					or string.find(n, "pole", 1, true)
					or string.find(n, "เบ็ด", 1, true)
					or string.find(n, "คัน", 1, true) then
					return t
				end
			end
		end
		return nil
	end

	local function afEquip()
		local r = afRod()
		if r then return r end
		local rodName = S.bestRod and S.bestRod()
		if rodName then
			S.equipBagItem(rodName)
			task.wait(0.25)
			r = afRod()
			if r then return r end
		end
		if S.Inv.at == 0 then
			requestBagSync()
			task.wait(0.5)
		end
		local idx, id
		for i, v in pairs(S.Inv.bag) do
			if type(v) == "table" and type(v.id) == "string" then
				local lid = string.lower(v.id)
				if string.find(lid, "fishingrod", 1, true) or string.find(lid, "rod", 1, true) then
					idx, id = i, v.id
					break
				end
			end
		end
		if idx and BagActRem then
			pcall(function() BagActRem:FireServer("equip", idx, id) end)
			local t0 = os.clock()
			while S.alive and (os.clock() - t0) < 2.2 do
				r = afRod()
				if r then return r end
				task.wait(0.1)
			end
		end
		return afRod()
	end
	Fish.equipBestRod = afEquip

	local function afFire(sig)
		if Exec.firesignal then
			local ok = pcall(Exec.firesignal, sig)
			if ok then return true end
		end
		if Exec.getconnections then
			local okConns, connsList = pcall(Exec.getconnections, sig)
			if okConns and type(connsList) == "table" and #connsList > 0 then
				for _, c in ipairs(connsList) do pcall(function() c:Fire() end) end
				return true
			end
		end
		return false
	end

	local function afPullButton()
		local g = lp:FindFirstChild("PlayerGui") and lp.PlayerGui:FindFirstChild("FishingGui")
		return g and g:FindFirstChild("PullButton", true)
	end

	local okVIM, VIM = pcall(function() return game:GetService("VirtualInputManager") end)
	local function triggerFishingClientTouch(on)
		if not Exec.getconnections then return false end
		local okC, conns = pcall(Exec.getconnections, on and UserInputService.InputBegan or UserInputService.InputEnded)
		if not okC or type(conns) ~= "table" then return false end
		local hitAny = false
		if on then
			local be = Instance.new("BindableEvent")
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
			local fake = {
				UserInputType = Enum.UserInputType.Touch,
				UserInputState = Enum.UserInputState.Begin,
				Position = Vector3.new(vp.X * 0.5, vp.Y * 0.5, 0),
				Changed = be.Event,
			}
			AutoFish.touchUisIn, AutoFish.touchUisChanged = fake, be
			for _, c in ipairs(conns) do
				local fn = c and c.Function
				if type(fn) == "function" then
					local okI, src = pcall(function() return tostring(debug and debug.info and debug.info(fn, "s") or "") end)
					if okI and src:find("FishingClient", 1, true) then
						pcall(function() c:Fire(fake, false) end)
						hitAny = true
					end
				end
			end
		elseif AutoFish.touchUisIn then
			local fake = AutoFish.touchUisIn
			fake.UserInputState = Enum.UserInputState.End
			if AutoFish.touchUisChanged then pcall(function() AutoFish.touchUisChanged:Fire() end) end
			for _, c in ipairs(conns) do
				local fn = c and c.Function
				if type(fn) == "function" then
					local okI, src = pcall(function() return tostring(debug and debug.info and debug.info(fn, "s") or "") end)
					if okI and src:find("FishingClient", 1, true) then
						pcall(function() c:Fire(fake) end)
						hitAny = true
					end
				end
			end
			AutoFish.touchUisIn, AutoFish.touchUisChanged = nil, nil
		end
		return hitAny
	end

	local function afSetFishingClientHold(rod, on)
		if type(debug) ~= "table" or type(debug.getupvalues) ~= "function" or type(debug.setupvalue) ~= "function" then
			return false
		end
		local changed = false
		-- Locate FishingClient hold boolean (u231) via PullButton.InputBegan or RenderStepped on this FishingClient
		local btn = afPullButton()
		if btn and Exec.getconnections then
			local okC, conns = pcall(Exec.getconnections, btn.InputBegan)
			if okC and type(conns) == "table" then
				for _, c in ipairs(conns) do
					local fn = c and c.Function
					if type(fn) == "function" then
						local okU, ups = pcall(debug.getupvalues, fn)
						if okU and type(ups) == "table" then
							for k, v in pairs(ups) do
								if type(v) == "boolean" then
									pcall(debug.setupvalue, fn, k, on == true)
									changed = true
								end
							end
						end
					end
				end
			end
		end
		if not changed and Exec.getconnections then
			local okR, rConns = pcall(Exec.getconnections, RunService.RenderStepped)
			if okR and type(rConns) == "table" then
				for _, c in ipairs(rConns) do
					local fn = c and c.Function
					if type(fn) == "function" then
						local okU, ups = pcall(debug.getupvalues, fn)
						if okU and type(ups) == "table" then
							local hasHookState, boolIdx = false, nil
							for k, v in pairs(ups) do
								if v == "idle" or v == "bite" or v == "reel" or v == "waiting" or v == "casting" then
									hasHookState = true
								elseif type(v) == "function" and type(debug.getconstants) == "function" then
									local okC, cnst = pcall(debug.getconstants, v)
									if okC and type(cnst) == "table" then
										for _, cv in ipairs(cnst) do
											if cv == "Progress" then
												local okU2, u2 = pcall(debug.getupvalues, v)
												if okU2 and type(u2) == "table" then
													for k2, v2 in pairs(u2) do
														if type(v2) == "boolean" then
															pcall(debug.setupvalue, v, k2, on == true)
															changed = true
															break
														end
													end
												end
												break
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
		return changed
	end

	local function afHold(on)
		if AutoFish.holding == on then return end
		local rod = afRod()
		if not rod then
			AutoFish.holding = false
			AutoFish.touchIn, AutoFish.touchChanged = nil, nil
			AutoFish.touchUisIn, AutoFish.touchUisChanged = nil, nil
			return
		end
		AutoFish.holding = on
		if on and AutoFish.ev == "Bite" and FishActRem then
			pcall(function() FishActRem:FireServer("Hook") end)
		end
		local isTouchDev = UserInputService.TouchEnabled or UserInputService:GetLastInputType() == Enum.UserInputType.Touch
		if isTouchDev and afSetFishingClientHold(rod, on) then
			return
		end
		local btn = isTouchDev and afPullButton()
		if btn and btn.Visible and Exec.getconnections then
			if on then
				local be = Instance.new("BindableEvent")
				local fake = {
					UserInputType = Enum.UserInputType.Touch,
					UserInputState = Enum.UserInputState.Begin,
					Position = Vector3.new(btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5, btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5, 0),
					Changed = be.Event,
				}
				AutoFish.touchIn, AutoFish.touchChanged = fake, be
				local firedBtn = false
				pcall(function()
					for _, c in ipairs(Exec.getconnections(btn.InputBegan)) do
						if type(c.Fire) == "function" and pcall(c.Fire, c, fake) then
							firedBtn = true
						end
					end
				end)
				if firedBtn then return end
			elseif AutoFish.touchIn then
				AutoFish.touchIn.UserInputState = Enum.UserInputState.End
				local firedEnd = false
				if AutoFish.touchChanged then firedEnd = pcall(function() AutoFish.touchChanged:Fire() end) end
				AutoFish.touchIn, AutoFish.touchChanged = nil, nil
				if firedEnd then return end
			end
		end
		-- On Touch devices, FishingClient ignores Tool.Activated when LastInputType == Touch and reads UIS Touch InputBegan/Ended instead
		if isTouchDev and triggerFishingClientTouch(on) then
			return
		end
		if isTouchDev and not on and AutoFish.touchUisIn then
			if triggerFishingClientTouch(false) then return end
		end
		local fired = afFire(on and rod.Activated or rod.Deactivated)
		if not fired then
			if on then
				pcall(function() rod:Activate() end)
				if isTouchDev and okVIM and VIM then
					local tx, ty = 400, 300
					if btn and btn.Visible then
						tx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5
						ty = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5
					else
						local cam = workspace.CurrentCamera
						local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
						tx, ty = vp.X * 0.5, vp.Y * 0.5
					end
					pcall(function() VIM:SendTouchEvent(98, 0, true, tx, ty, 0) end)
				elseif typeof(mouse1press) == "function" then
					pcall(mouse1press)
				elseif okVIM and VIM then
					local cam = workspace.CurrentCamera
					local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
					pcall(function() VIM:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 0, true, game, 1) end)
				end
			else
				if isTouchDev and okVIM and VIM then
					local tx, ty = 400, 300
					if btn and btn.Visible then
						tx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5
						ty = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5
					else
						local cam = workspace.CurrentCamera
						local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
						tx, ty = vp.X * 0.5, vp.Y * 0.5
					end
					pcall(function() VIM:SendTouchEvent(98, 2, false, tx, ty, 0) end)
				elseif typeof(mouse1release) == "function" then
					pcall(mouse1release)
				elseif okVIM and VIM then
					local cam = workspace.CurrentCamera
					local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
					pcall(function() VIM:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 0, false, game, 1) end)
				end
			end
		end
	end
	function AutoFish.release() pcall(afHold, false) end
	Fish.afHold = afHold

	local function afLands(origin, dir, power, ch)
		if not (FishCfgMod and FishCfgMod.FindLanding) then return false end
		local ok, isWater = pcall(FishCfgMod.FindLanding, origin, dir, power, { ch })
		return ok and isWater == true
	end

	local function afPickAim()
		local ch = lp.Character
		local hr = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hr then return nil end
		local o = hr.Position
		if AutoFish.aim and afLands(o, AutoFish.aim, AutoFish.aimPow, ch) then return AutoFish.aim, AutoFish.aimPow end
		local look = hr.CFrame.LookVector
		local best, bestPow, bestScore = nil, nil, -1
		for a = 0, 355, 10 do
			local r = math.rad(a)
			local d = Vector3.new(math.cos(r), 0, math.sin(r))
			local cnt, pow = 0, nil
			for _, p in ipairs({ 0.35, 0.55, 0.75 }) do
				if afLands(o, d, p, ch) then cnt = cnt + 1; pow = pow or p end
			end
			if cnt > 0 then
				local score = cnt * 10 + d:Dot(Vector3.new(look.X, 0, look.Z))
				if score > bestScore then best, bestPow, bestScore = d, pow, score end
			end
		end
		if best then AutoFish.aim, AutoFish.aimPow = best, bestPow end
		return best, bestPow
	end

	local afGui
	local function afReelGui()
		if not (afGui and afGui.Parent) then
			local pg = lp:FindFirstChild("PlayerGui")
			afGui = pg and pg:FindFirstChild("FishingGui")
		end
		local reel = afGui and afGui:FindFirstChild("Reel")
		local tr = reel and reel:FindFirstChild("Track")
		if reel and tr and reel.Visible and tr:FindFirstChild("Zone") and tr:FindFirstChild("Fish") then
			return tr.Zone, tr.Fish
		end
		return nil
	end

	S.trackConn(RunService.RenderStepped:Connect(function()
		if not S.alive or (not S.Cfg.AutoFish and not S.Cfg.FishBoat) then
			if AutoFish.holding then afHold(false) end
			return
		end
		if AutoFish.ev ~= "Reel" then
			if AutoFish.holding and AutoFish.ev ~= "Bite" then afHold(false) end
			return
		end
		local zone, fish = afReelGui()
		if not zone then return end
		local zh = zone.Size.Y.Scale
		if zh <= 0.01 or zh > 0.98 then return end
		local zc = 1 - zone.Position.Y.Scale - zh / 2
		local fc = 1 - fish.Position.Y.Scale
		local now = os.clock()
		local vel = 0
		if AutoFish.lastZ and now > AutoFish.lastT then vel = (zc - AutoFish.lastZ) / (now - AutoFish.lastT) end
		AutoFish.lastZ, AutoFish.lastT = zc, now
		local err = fc - (zc + vel * 0.18)
		afHold(err > 0)
	end))

	function FishSell.rarityOk(key)
		local f = FishDBMod and FishDBMod.Fish and FishDBMod.Fish[key]
		local r = f and f.rarity or "common"
		if r == "rare" then return S.Cfg.FishSellRare end
		if r == "common" or r == "uncommon" then return S.Cfg.FishSellCommon end
		return S.Cfg.FishSellEpic
	end

	function FishSell.count()
		local bag, cap = S.refreshInv()
		local capNum = tonumber(cap) or 50
		local fish, sellable, used = 0, 0, 0
		for i = 1, capNum do
			local v = bag[i] or bag[tostring(i)]
			if type(v) == "table" and v.id then
				used = used + 1
				local id = tostring(v.id)
				if id:find("^fish_") then
					fish = fish + 1
					if FishSell.rarityOk(id:sub(6)) then sellable = sellable + 1 end
				end
			end
		end
		if used == 0 then
			for _, slot in pairs(bag) do
				if type(slot) == "table" and slot.id then
					used = used + 1
					local id = tostring(slot.id)
					if id:find("^fish_") then
						fish = fish + 1
						if FishSell.rarityOk(id:sub(6)) then sellable = sellable + 1 end
					end
				end
			end
		end
		return fish, sellable, used, capNum
	end

	local KNOWN_BUYERS = {
		{ name = "คนรับซื้อปลา (เมืองสุวรรณ)", pos = Vector3.new(-85, 17, 1140) },
		{ name = "คนรับซื้อปลา (หมู่บ้านพรานป่า)", pos = Vector3.new(-4504.2, 176.8, 3562.3) },
		{ name = "คนรับซื้อปลา (ท่าเรือปากน้ำ)", pos = Vector3.new(412.7, 16.8, 11444.5) },
	}

	function FishSell.buyerPos(liveOnly)
		local r = S.hrp()
		local myPos = r and r.Position
		local candidates = {}
		local function consider(label, inst)
			if not inst then return end
			local npc = inst:FindFirstChild("คนรับซื้อปลา") or inst
			local pr = npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChild("Torso")
			local p = (pr and pr.Position) or (npc:IsA("Model") and npc:GetPivot().Position) or (npc:IsA("BasePart") and npc.Position)
			if p then table.insert(candidates, { name = label, pos = p, live = true }) end
		end
		consider("คนรับซื้อปลา (เมืองสุวรรณ)", workspace:FindFirstChild("คนรับซื้อปลา"))
		for _, inst in ipairs(CollectionService:GetTagged("ShopBranch")) do
			if inst:IsA("Model") and inst:GetAttribute("ShopKind") == "FishBuyer" and inst:IsDescendantOf(workspace) then
				consider("ร้านรับซื้อปลา (" .. tostring(inst:GetAttribute("TownName") or inst.Name) .. ")", inst)
			end
		end
		local sb = workspace:FindFirstChild("ShopBranches")
		if sb then
			for _, town in ipairs(sb:GetChildren()) do
				consider("ร้านรับซื้อปลา (" .. town.Name .. ")", town:FindFirstChild("ร้านรับซื้อปลา"))
			end
		end
		if not liveOnly then
			for _, fb in ipairs(KNOWN_BUYERS) do
				local dup = false
				for _, c in ipairs(candidates) do
					if (c.pos - fb.pos).Magnitude < 120 then dup = true; break end
				end
				if not dup then table.insert(candidates, { name = fb.name, pos = fb.pos, live = false }) end
			end
		end
		local best, bestD = nil, math.huge
		for _, c in ipairs(candidates) do
			local d = myPos and (c.pos - myPos).Magnitude or 0
			if not c.live then d = d + 15 end
			if d < bestD then bestD = d; best = c end
		end
		return best and best.pos or Vector3.new(-85, 17, 1140), best and best.name or "คนรับซื้อปลา"
	end

	function FishSell.sellHere()
		local trade = FishBuyerTrade or remFish("FishBuyer", "Trade")
		if not trade then return false, "ไม่พบ Remote คนรับซื้อปลา", 0 end
		local ok, okSrv, _, list = pcall(function() return trade:InvokeServer("List") end)
		if not ok or okSrv == false or type(list) ~= "table" or type(list.fish) ~= "table" then
			return false, "ดึงรายการปลาไม่ได้", 0
		end
		local n, coins, kept, fail = 0, 0, 0, 0
		if S.Cfg.FishSellCommon and S.Cfg.FishSellRare and S.Cfg.FishSellEpic and type(list.total) == "number" and #list.fish > 0 then
			local okAll, goodAll = pcall(function()
				return trade:InvokeServer("SellAll", { count = #list.fish, total = list.total })
			end)
			if okAll and goodAll ~= false then
				n = #list.fish
				coins = tonumber(list.total) or 0
			end
		end
		if n == 0 and #list.fish > 0 then
			for _, f in ipairs(list.fish) do
				if type(f) == "table" and f.u then
					if FishSell.rarityOk(f.key or f.id) then
						local ok2, good, _, _, got = pcall(function() return trade:InvokeServer("Sell", f.u) end)
						if ok2 and good == true then
							n = n + 1
							coins = coins + (tonumber(got) or tonumber(f.price) or 0)
						else
							fail = fail + 1
						end
						task.wait(0.18 + math.random() * 0.12)
					else
						kept = kept + 1
					end
				end
			end
		end
		FishSell.lastSold, FishSell.lastCoins = n, coins
		requestBagSync()
		local msg = string.format("ขายปลา %d ตัว ได้ %d เหรียญ", n, coins)
		if kept > 0 then msg = msg .. " · เก็บไว้ " .. kept .. " ตัว" end
		return n > 0 or (fail == 0), msg, n
	end

	function FishSell.trip(back)
		if FishSell.busy then return false, 0 end
		FishSell.busy = true
		AutoFish.release()
		local res, msg, soldN = false, nil, 0
		local BoatFish = Fish.boat
		local backPos = typeof(back) == "CFrame" and back.Position or (typeof(back) == "Vector3" and back or nil)
		local backLook = typeof(back) == "CFrame" and back.LookVector or nil
		local wasOnBoat = BoatFish and BoatFish.seated and BoatFish.seated() or false
		pcall(function()
			local ch, h, r0 = S.char(), S.hum(), S.hrp()
			wasOnBoat = wasOnBoat or (ch and ch:GetAttribute("BoatSeated") == true) or (h and h.SeatPart and h.SeatPart.Name == "BoatSeat") or false
			S.unequipTool()
			local dk0 = BoatFish and BoatFish.nearestDock and BoatFish.nearestDock(r0 and r0.Position)
			local farOffshore = S.Cfg.FishBoat and r0 and dk0 and (r0.Position - dk0.dock).Magnitude > 400
			if (wasOnBoat or farOffshore) and BoatFish and BoatFish.exitCleanly then
				BoatFish.exitCleanly()
			end
			local p, label = FishSell.buyerPos()
			FishSell.status = "กำลังไป" .. label
			S.VUI.setStatus(FishSell.status)
			if not S.Travel.goTo(p, 10, label) then
				msg = "ไปไม่ถึง" .. label
				return
			end
			task.wait(0.35)
			FishSell.status = "กำลังขายปลาที่" .. label
			res, msg, soldN = FishSell.sellHere()
			if backPos and S.alive then
				if S.Cfg.FishBoat or wasOnBoat then
					local dk = BoatFish.nearestDock(backPos)
					S.Travel.goTo(dk.dock, 10, "กลับท่าเรือ")
				else
					FishSell.status = "กลับไปจุดตกปลา"
					S.VUI.setStatus(FishSell.status)
					S.Travel.goTo(backPos, 8, "กลับจุดตกปลา")
					local r2 = S.hrp()
					if r2 and backLook and (r2.Position - backPos).Magnitude < 15 then
						pcall(function()
							r2.AssemblyLinearVelocity = Vector3.zero
							r2.CFrame = CFrame.lookAt(backPos, backPos + Vector3.new(backLook.X, 0, backLook.Z))
						end)
					end
					if S.Cfg.AutoFish then pcall(afEquip) end
				end
			end
		end)
		FishSell.busy = false
		FishSell.status = msg or ""
		if msg then S.VUI.notify(msg, 3) end
		return res, soldN
	end

	FishSell.fullWarnT = 0
	function FishSell.autoCheck()
		if not S.Cfg.FishSellAuto or FishSell.busy or S.Cfg.FishBoat then return false end
		if AutoFish.ev == "Reel" or AutoFish.ev == "Bite" then return false end
		if tickFish() - (S.Inv.at or 0) > 20 then requestBagSync() end
		local _, sellable, used, cap = FishSell.count()
		local at = math.clamp(tonumber(S.Cfg.FishSellAt) or 45, 1, cap)
		if sellable < at and not (used >= cap and sellable > 0) then
			if used >= cap and sellable == 0 and tickFish() - FishSell.fullWarnT > 30 then
				FishSell.fullWarnT = tickFish()
				S.VUI.notify("ย่ามเต็ม แต่ไม่มีปลาที่ตั้งให้ขาย", 3)
			end
			return false
		end
		afHold(false)
		if AutoFish.ev == "Waiting" or AutoFish.ev == "Cast" or AutoFish.ev == "CastSent" then
			if FishActRem then pcall(function() FishActRem:FireServer("Cancel") end) end
		end
		local r = S.hrp()
		local back = (S.Cfg.FishSellReturn and r) and r.CFrame or nil
		AutoFish.status = "ปลาครบ " .. sellable .. " ตัว → ไปขาย"
		S.VUI.setStatus(AutoFish.status)
		FishSell.trip(back)
		AutoFish.aim, AutoFish.noWater = nil, 0
		AutoFish.ev, AutoFish.evT, AutoFish.lastCastT = "", os.clock() - 5, 0
		if not back then
			S.Cfg.AutoFish = false
			S.VUI.notify("ขายปลาแล้ว · ปิดตกปลาออโต้ (ไม่ได้เลือกกลับจุดเดิม)", 3)
		end
		return true
	end

	-- Exact SUWANA FIX 3 afStep
	function AutoFish.step(isBoat)
		if not (FishActRem and FishStateRem) then return end
		local now = os.clock()
		local ev, age = AutoFish.ev, now - AutoFish.evT
		if ev == "Bite" then
			if not AutoFish.hooked and age >= 0.18 + math.random() * 0.22 then
				AutoFish.hooked = true
				AutoFish.status = "ปลากัด! กำลังดึง"
				afHold(true)
			elseif age > 3.5 then
				AutoFish.ev, AutoFish.evT = "Idle", now
			end
			return
		elseif ev == "Reel" then
			AutoFish.status = "เล่นมินิเกม"
			if age > 55 then
				pcall(function() FishActRem:FireServer("Cancel") end)
				afHold(false)
				AutoFish.ev, AutoFish.evT = "Idle", now
			end
			return
		elseif ev == "Cast" or ev == "Waiting" or ev == "CastSent" then
			AutoFish.status = "รอปลากัด"
			if ev == "CastSent" and age > 6 then AutoFish.ev, AutoFish.evT = "Idle", now; return end
			if age > 45 then
				pcall(function() FishActRem:FireServer("Cancel") end)
				AutoFish.ev, AutoFish.evT = "Idle", now
			end
			return
		end
		if not isBoat and not S.Cfg.AutoFishCast then AutoFish.status = "รอเหวี่ยงเอง"; return end
		local waitT = (ev == "Caught") and (2.4 + math.random() * 1.2) or (1.6 + math.random() * 0.8)
		if age < waitT or now - AutoFish.lastCastT < 1.6 then return end
		local rod = afEquip()
		if not rod then AutoFish.status = "ไม่ได้ถือเบ็ด (หยิบเบ็ดก่อน)"; return end
		if AutoFish.noWater >= 2 then AutoFish.aim = nil; AutoFish.noWater = 0 end
		local dir, pow = afPickAim()
		if not dir then AutoFish.status = "ไม่มีน้ำในระยะ (ยืนใกล้ริมน้ำ)"; return end
		pow = math.clamp(pow + (math.random() - 0.5) * 0.06, 0.1, 1)
		local ch = lp.Character
		local hr = ch and ch:FindFirstChild("HumanoidRootPart")
		if hr and not afLands(hr.Position, dir, pow, ch) then pow = AutoFish.aimPow end
		AutoFish.lastCastT = now
		AutoFish.status = "เหวี่ยงเบ็ด"
		pcall(function() FishActRem:FireServer("Cast", { dir = dir, power = pow }) end)
		AutoFish.ev, AutoFish.evT = "CastSent", now
	end
end)()

-- =========================================================================
-- 8B. BOAT WARP & ISLAND AUTO-FISH (SUWANA FIX 3 FB + S.Travel.goTo Dock Travel)
-- =========================================================================
;(function()
	local Fish = S.Fish
	local AutoFish = Fish.auto
	local FishSell = Fish.sell
	local FB = Fish.boat
	local FishActRem = S.R.FishAct or (ReplicatedStorage:FindFirstChild("Fishing") and ReplicatedStorage.Fishing:FindFirstChild("Remotes") and ReplicatedStorage.Fishing.Remotes:FindFirstChild("Action"))

	FB.status = "ปิด"
	FB.cycles = 0
	FB.running = false
	FB.NPC = Vector3.new(-98, 6, 1316)
	FB.STAND = Vector3.new(-60.25, 8.05, 4990.97)
	FB.FACE = Vector3.new(1, 0, 0)
	FB.DOCK = Vector3.new(-52, 0, 5000)
	FB.VIA = { Vector3.new(-100, 0, 1430), Vector3.new(-70, 0, 1545), Vector3.new(-45, 0, 1750) }
	FB.spot = FB.STAND
	FB.defaultSpot = FB.STAND
	FB.uiLbl = nil
	FB.S = nil
	FB.rp = RaycastParams.new(); FB.rp.FilterType = Enum.RaycastFilterType.Exclude; FB.rp.IgnoreWater = false
	FB.wrp = RaycastParams.new(); FB.wrp.FilterType = Enum.RaycastFilterType.Exclude; FB.wrp.IgnoreWater = false

	function FB.on() return S.Cfg.FishBoat and S.alive end
	function FB.set(s) FB.status = s; AutoFish.status = s; S.VUI.setStatus(s) end

	function FB.nearestDock(pos)
		local p = pos or (S.hrp() and S.hrp().Position) or FB.NPC
		local d1 = Vector3.new(-98, 6, 1316)
		local d2 = Vector3.new(370, 8, 11760)
		if (p - d2).Magnitude < (p - d1).Magnitude then
			return { dock = d2, launch = Vector3.new(370, 1.1, 11776), water = FB.DOCK }
		end
		return { dock = d1, launch = Vector3.new(-96, 1.1, 1332.5), water = FB.DOCK }
	end

	function FB.getSpot()
		local s = S.Cfg.FishBoatCustom
		if type(s) == "table" and tonumber(s.sx) and tonumber(s.dx) then
			return Vector3.new(s.sx, s.sy, s.sz), Vector3.new(s.dx, 0, s.dz), Vector3.new(s.fx or 1, 0, s.fz or 0)
		end
		return FB.STAND, FB.DOCK, FB.FACE
	end

	local function getMyBoat()
		local pb = workspace:FindFirstChild("PlayerBoats")
		if pb then
			local direct = pb:FindFirstChild("Boat_" .. lp.UserId)
			if direct then return direct end
		end
		for _, m in ipairs(CollectionService:GetTagged("PlayerBoat")) do
			if m:GetAttribute("OwnerUserId") == lp.UserId then return m end
		end
		return nil
	end

	function FB.seated(b)
		local h = S.hum()
		b = b or getMyBoat()
		return (h and b and h.SeatPart and h.SeatPart:IsDescendantOf(b)) and true or false
	end

	function FB.bagFull()
		if Fish.requestBagSync then Fish.requestBagSync() end
		local _, sellable, used, cap = FishSell.count()
		local sellLimit = S.Cfg.FishSellAuto and math.clamp(tonumber(S.Cfg.FishSellAt) or 45, 1, cap) or cap
		return (used >= cap) or (S.Cfg.FishSellAuto and sellable >= sellLimit), used, cap
	end

	function FB.water(p, wy)
		local r = workspace:Raycast(Vector3.new(p.X, wy + 60, p.Z), Vector3.new(0, -70, 0), FB.rp)
		return r ~= nil and r.Material == Enum.Material.Water and math.abs(r.Position.Y - wy) < 1.5
	end

	function FB.waterY(x, z)
		FB.wrp.FilterDescendantsInstances = { S.char(), getMyBoat() }
		local r = workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0), FB.wrp)
		if r and r.Material == Enum.Material.Water then return r.Position.Y end
		return nil
	end

	function FB.clear(pos, dir, dmax, wy)
		local o = Vector3.new(pos.X, wy + 2.5, pos.Z)
		local hit = workspace:Raycast(o, dir * dmax, FB.rp)
		local lim = hit and (hit.Position - o).Magnitude or dmax
		local side = Vector3.new(-dir.Z, 0, dir.X) * 4
		for d = 6, lim, 6 do
			local p = o + dir * d
			if not (FB.water(p, wy) and FB.water(p + side, wy) and FB.water(p - side, wy)) then return d - 6 end
		end
		return lim
	end

	function FB.mid(p, d, wy, maxW)
		local n = Vector3.new(-d.Z, 0, d.X)
		local function edge(sg)
			for w = 6, maxW, 6 do
				if not FB.water(p + n * (w * sg), wy) then return w - 3 end
			end
			return nil
		end
		if not FB.water(p, wy) then return nil end
		local l, r = edge(1), edge(-1)
		if not (l and r) then return nil end
		return p + n * ((l - r) / 2), l + r
	end

	local activeBoatThrot, activeBoatSteer = nil, nil
	local hookedBoatRead = setmetatable({}, { __mode = "k" })
	local function ensureBoatReadHook()
		if type(hookfunction) ~= "function" or type(getconnections) ~= "function" or type(debug) ~= "table" or type(debug.getupvalues) ~= "function" then
			return false
		end
		local okC, conns = pcall(getconnections, RunService.PreSimulation)
		if not okC or type(conns) ~= "table" then return false end
		for _, c in ipairs(conns) do
			local fn = c and c.Function
			if type(fn) == "function" then
				local okU, uvs = pcall(debug.getupvalues, fn)
				if okU and type(uvs) == "table" then
					local isBoat, readFn = false, nil
					for _, v in pairs(uvs) do
						if type(v) == "table" and rawget(v, "throttle") ~= nil and rawget(v, "steer") ~= nil then
							isBoat = true
						elseif type(v) == "function" and debug.info then
							local okI, nm = pcall(debug.info, v, "n")
							if okI and nm == "readInput" then readFn = v end
						end
					end
					if not readFn and isBoat and type(uvs[6]) == "function" then readFn = uvs[6] end
					if isBoat and readFn then
						if not hookedBoatRead[readFn] then
							hookedBoatRead[readFn] = true
							local origRead
							origRead = hookfunction(readFn, function(...)
								if S.alive and activeBoatThrot ~= nil then
									return activeBoatThrot, activeBoatSteer or 0
								end
								return origRead(...)
							end)
						end
						return true
					end
				end
			end
		end
		return false
	end

	function FB.ctl()
		if FB.S then return FB.S end
		pcall(function()
			local ps = lp:FindFirstChild("PlayerScripts")
			local bc = ps and ps:FindFirstChild("BoatClient")
			local mc = bc and bc:FindFirstChild("MobileControls")
			if mc then FB.S = require(mc).state end
		end)
		return FB.S
	end

	function FB.keys(f, b, l, r)
		local st = FB.ctl()
		if st then st.forward, st.back, st.left, st.right = f or false, b or false, l or false, r or false end
		if not f and not b and not l and not r then
			activeBoatThrot, activeBoatSteer = nil, nil
		else
			ensureBoatReadHook()
			activeBoatThrot = f and 1 or (b and -1 or 0)
			activeBoatSteer = r and 1 or (l and -1 or 0)
		end
	end

	function FB.row(target, stop, timeout, brake)
		local b = getMyBoat()
		if not b then return false end
		local hull = b:FindFirstChild("Hull") or b.PrimaryPart
		if not hull then return false end
		FB.rp.FilterDescendantsInstances = { S.char(), workspace:FindFirstChild("PlayerBoats") }
		local wy = tonumber(b:GetAttribute("WaterY")) or 0
		local t0, lastP, lastCheck, stuckN = os.clock(), hull.Position, os.clock(), 0
		local ok = false
		local aimDir, planAt = nil, 0
		local prevLook, prevT, yawRate = nil, os.clock(), 0
		local front = 40
		while FB.on() and FB.seated(b) and os.clock() - t0 < (timeout or 300) do
			local now = os.clock()
			local pos = hull.Position
			local toT = Vector3.new(target.X - pos.X, 0, target.Z - pos.Z)
			if toT.Magnitude <= (stop or 8) then ok = true; break end
			local tdir = toT.Unit
			local lk = hull.CFrame.LookVector
			local look = Vector3.new(lk.X, 0, lk.Z)
			look = look.Magnitude < 0.01 and Vector3.new(0, 0, 1) or look.Unit
			if now - planAt > 0.3 or not aimDir then
				planAt = now
				local base = math.atan2(tdir.Z, tdir.X)
				local best, bestS, bestC = tdir, -1e9, 0
				local reach = math.min(140, toT.Magnitude)
				for da = -170, 170, 10 do
					local a = base + math.rad(da)
					local d = Vector3.new(math.cos(a), 0, math.sin(a))
					local c = FB.clear(pos, d, 140, wy)
					local sc = math.min(c, reach) / 140 * 2 + d:Dot(tdir) * 0.9 + d:Dot(look) * 0.35
					if c < 18 and c < reach then sc = sc - 5 end
					if sc > bestS then best, bestS, bestC = d, sc, c end
				end
				aimDir = best
				if toT.Magnitude > 120 and bestC > 40 then
					local L = math.min(70, bestC * 0.7)
					local m = FB.mid(pos + best * L, best, wy, 220)
					if m then
						local v = Vector3.new(m.X - pos.X, 0, m.Z - pos.Z)
						if v.Magnitude > 10 then
							local d2 = v.Unit
							if FB.clear(pos, d2, math.min(v.Magnitude, 90), wy) >= math.min(v.Magnitude, 90) - 6 then aimDir = d2 end
						end
					end
				end
				front = FB.clear(pos, look, 40, wy)
			end
			local dt = now - prevT
			if prevLook and dt > 0 then
				local w = math.atan2(prevLook.Z * look.X - prevLook.X * look.Z, prevLook:Dot(look)) / dt
				yawRate = yawRate + (w - yawRate) * math.min(1, dt * 8)
			end
			prevLook, prevT = look, now
			local err = math.atan2(look.Z * aimDir.X - look.X * aimDir.Z, look:Dot(aimDir))
			local ang = math.deg(math.abs(err))
			local pe = math.deg(err - yawRate * 0.5)
			local left, right = false, false
			if math.abs(pe) > 2.5 then
				local duty = math.clamp(math.abs(pe) / 20, 0.2, 1)
				if (now % 0.25) / 0.25 < duty then
					if pe > 0 then left = true else right = true end
				end
			end
			local spd = hull.AssemblyLinearVelocity:Dot(look)
			local lim = brake and math.max(8, toT.Magnitude * 0.45) or 1e9
			local fwd = (front > 14 or ang < 50) and spd < lim
			FB.keys(fwd, (front <= 8 and ang >= 50) or spd > lim + 4, left, right)
			if now - lastCheck > 3 then
				if (pos - lastP).Magnitude < 6 then
					stuckN = stuckN + 1
					FB.keys(false, true, stuckN % 2 == 0, stuckN % 2 == 1)
					task.wait(1.2)
					aimDir = nil
					if stuckN > 8 then break end
				end
				lastP, lastCheck = hull.Position, os.clock()
			end
			task.wait(0.05)
		end
		FB.keys()
		return ok
	end

	function FB.boardBoat(boat)
		if not boat or not boat.Parent then return false end
		local seat = boat:FindFirstChild("BoatSeat", true)
		local h, r = S.hum(), S.hrp()
		if not h or not r or not seat then return false end
		if h.SeatPart == seat and boat:GetAttribute("DriverUserId") == lp.UserId then return true end
		S.unequipTool()
		local bp = boat:FindFirstChild("BoatBoardPrompt", true)
		local bPos = (bp and bp.Parent and bp.Parent:IsA("Attachment") and bp.Parent.WorldPosition)
			or (bp and bp.Parent and bp.Parent:IsA("BasePart") and bp.Parent.Position)
			or boat:GetPivot().Position
		if (r.Position - bPos).Magnitude > 22 then
			local dk = FB.nearestDock(bPos)
			S.Travel.goTo(dk.dock, 10, "เดินไปขึ้นเรือ")
		end
		for _ = 1, 3 do
			if not S.alive or not boat.Parent then break end
			bPos = (bp and bp.Parent and bp.Parent:IsA("Attachment") and bp.Parent.WorldPosition) or boat:GetPivot().Position
			h:MoveTo(bPos)
			local tW = tick()
			while S.alive and tick() - tW < 3.0 do
				r = S.hrp()
				if not r or (r.Position - bPos).Magnitude <= 10 then break end
				task.wait(0.08)
			end
			if bp and bp.Enabled then Exec.triggerPrompt(bp) end
			for _ = 1, 18 do
				task.wait(0.1)
				if h.SeatPart == seat and boat:GetAttribute("DriverUserId") == lp.UserId then return true end
			end
		end
		return h.SeatPart == seat
	end

	function FB.warp(target)
		if not S.Cfg.BoatWarp then return false end
		local b = getMyBoat()
		if not (b and b:FindFirstChild("Hull")) then return false end
		pcall(function() lp:RequestStreamAroundAsync(target, 10) end)
		local wy = nil
		for _ = 1, 12 do
			wy = FB.waterY(target.X, target.Z)
			if wy then break end
			task.wait(0.12)
		end
		if not wy then
			if target.Z >= 1320 then wy = 0 else return false end
		end
		if not FB.seated(b) then
			if not FB.boardBoat(b) then return false end
		end
		local p0 = b:GetPivot()
		local hereW = FB.waterY(p0.Position.X, p0.Position.Z) or 0
		local tg = Vector3.new(target.X, wy + (p0.Position.Y - hereW), target.Z)
		pcall(function() b:PivotTo(CFrame.new(tg) * p0.Rotation) end)
		pcall(function() b.Hull.AssemblyLinearVelocity = Vector3.zero end)
		task.wait(1.2)
		local ok, cur = pcall(function() return b:GetPivot().Position end)
		return ok and (Vector3.new(cur.X, 0, cur.Z) - Vector3.new(tg.X, 0, tg.Z)).Magnitude < 12
	end

	function FB.ensureBoat()
		local boat = getMyBoat()
		local r = S.hrp()
		if boat and boat.Parent and r and (boat:GetPivot().Position - r.Position).Magnitude < 150 then
			return boat
		end
		local dk = FB.nearestDock()
		local shopPos = dk.dock
		FB.set("ไปท่าเรือเรียกเรือ...")
		if not S.Travel.goTo(shopPos, 10, "คนขายเรือ") then return nil end
		if lp:GetAttribute("BoatOwned") == false then
			S.VUI.notify("ยังไม่มีเรือ — ซื้อเรือที่คนขายเรือก่อน", 4)
			S.Cfg.FishBoat = false
			return nil
		end
		local prompt = nil
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("ProximityPrompt") and d.Name == "BoatShopPrompt" and d.Parent and d.Parent:IsA("BasePart") then
				if (d.Parent.Position - shopPos).Magnitude < 40 then prompt = d; break end
			end
		end
		if prompt then
			FB.set("เรียกเรือ")
			Exec.triggerPrompt(prompt)
			for _ = 1, 25 do
				task.wait(0.2)
				boat = getMyBoat()
				if boat and boat:FindFirstChild("Hull") then break end
			end
		end
		return boat
	end

	function FB.toSpot(resume)
		local stand, dock, face = FB.getSpot()
		local b = getMyBoat()
		if not b then return false end
		local warped = false
		if FB.on() and S.Cfg.BoatWarp then
			for attempt = 1, 3 do
				if warped or not FB.on() then break end
				FB.set("วาปเรือไปจุดตกปลา (" .. attempt .. "/3)")
				local okW, res = pcall(FB.warp, dock)
				warped = okW and res == true
			end
			if not warped then FB.set("วาปเรือไม่ผ่าน — พายไปแทน") end
		end
		if not resume and not warped and FB.on() then
			FB.set("พายเรือออกจากท่า")
			FB.keys(false, true); task.wait(2.2); FB.keys()
		end
		if not warped and FB.on() then
			for _, v in ipairs(FB.VIA) do
				b = getMyBoat()
				local hz = b and b:FindFirstChild("Hull") and b.Hull.Position.Z or 0
				if hz < v.Z - 20 and (v - dock).Magnitude < 3000 and FB.on() then
					FB.set("พายเรือออกจากอ่าวท่าเรือ")
					FB.row(v, 45, 90)
				end
			end
			FB.set("พายเรือไปจุดตกปลา")
			if not FB.row(dock, 8, 300, true) then return false end
		end
		b = getMyBoat()
		if b and b:FindFirstChild("Hull") then
			pcall(function()
				b.Hull.AssemblyLinearVelocity = Vector3.zero
				b.Hull.AssemblyAngularVelocity = Vector3.zero
			end)
		end
		FB.keys()
		task.wait(0.25)
		FB.set("ลงเรือ")
		local bs = ReplicatedStorage:FindFirstChild("BoatSystem")
		local ba = bs and bs:FindFirstChild("Remotes") and bs.Remotes:FindFirstChild("BoatAction")
		if ba then pcall(function() ba:FireServer("Exit") end) end
		for _ = 1, 20 do if not FB.seated() then break end; task.wait(0.1) end
		if FB.seated() then
			local h = S.hum()
			if h then pcall(function() h.Sit = false end) end
			task.wait(0.4)
		end
		task.wait(0.35)
		FB.set("เดินไปจุดยืนตก")
		S.Travel.walkTo(stand, 2, function() return not FB.on() end)
		local r = S.hrp()
		if r and (r.Position - stand).Magnitude > 6 and FB.on() then
			S.Travel.goTo(stand, 2, "จุดยืนตก", function() return not FB.on() end)
			r = S.hrp()
		end
		if not r or (r.Position - stand).Magnitude > 14 then return false end
		AutoFish.release()
		pcall(function()
			r.AssemblyLinearVelocity = Vector3.zero
			r.AssemblyAngularVelocity = Vector3.zero
			r.CFrame = CFrame.lookAt(stand, stand + face)
		end)
		return true
	end

	function FB.backToStand()
		local stand, _, face = FB.getSpot()
		local r = S.hrp()
		if not r or not FB.on() or FB.seated() or (r.Position - stand).Magnitude > 400 then return false end
		FB.set("เดินกลับจุดยืนตก (ย่ามยังไม่เต็ม)")
		S.Travel.walkTo(stand, 2, function() return not FB.on() end)
		r = S.hrp()
		if not FB.on() or not r or (r.Position - stand).Magnitude > 10 then return false end
		pcall(function() r.CFrame = CFrame.lookAt(r.Position, r.Position + face) end)
		return true
	end

	function FB.fish()
		FB.set("ตกปลา (ล็อคจุด + รอย่ามเต็ม)")
		AutoFish.release()
		local stand, _, face = FB.getSpot()
		local r0 = S.hrp()
		if r0 then
			pcall(function()
				r0.AssemblyLinearVelocity = Vector3.zero
				r0.AssemblyAngularVelocity = Vector3.zero
				r0.CFrame = CFrame.lookAt(stand, stand + face)
			end)
		end
		local lockConn
		lockConn = RunService.Heartbeat:Connect(function()
			if not FB.on() then
				if lockConn then lockConn:Disconnect(); lockConn = nil end
				return
			end
			local r, h = S.hrp(), S.hum()
			if not r or not h or h.Health <= 0 then return end
			pcall(function()
				h:Move(Vector3.zero, false)
				r.AssemblyLinearVelocity = Vector3.zero
				r.AssemblyAngularVelocity = Vector3.zero
				if (r.Position - stand).Magnitude > 0.5 then
					r.CFrame = CFrame.lookAt(stand, stand + face)
				end
			end)
		end)
		if Fish.equipBestRod then pcall(Fish.equipBestRod) end
		AutoFish.caught, AutoFish.lost, AutoFish.aim, AutoFish.noWater = 0, 0, nil, 0
		AutoFish.ev, AutoFish.evT = "", os.clock() - 5
		while FB.on() do
			local full = FB.bagFull()
			if full and AutoFish.ev ~= "Reel" and AutoFish.ev ~= "Bite" then break end
			local r, h = S.hrp(), S.hum()
			if not r or h == nil or h.Health <= 0 then break end
			if (r.Position - stand).Magnitude > 25 then
				AutoFish.release()
				if AutoFish.ev == "Waiting" or AutoFish.ev == "Cast" or AutoFish.ev == "CastSent" then
					if FishActRem then pcall(function() FishActRem:FireServer("Cancel") end) end
				end
				if not FB.backToStand() then break end
				if Fish.equipBestRod then pcall(Fish.equipBestRod) end
				FB.set("ตกปลา (ล็อคจุด + รอย่ามเต็ม)")
				AutoFish.aim, AutoFish.noWater = nil, 0
				AutoFish.ev, AutoFish.evT = "", os.clock() - 5
			end
			pcall(AutoFish.step, true)
			task.wait(0.12)
		end
		if lockConn then lockConn:Disconnect(); lockConn = nil end
		AutoFish.release()
		if AutoFish.ev == "Waiting" or AutoFish.ev == "Cast" or AutoFish.ev == "CastSent" then
			if FishActRem then pcall(function() FishActRem:FireServer("Cancel") end) end
		end
	end

	function FB.exitCleanly()
		FB.keys()
		local boat = getMyBoat()
		local r, h = S.hrp(), S.hum()
		local dk = FB.nearestDock(r and r.Position)
		if r and (r.Position - dk.dock).Magnitude > 400 and boat and boat.Parent then
			local bPos = boat:GetPivot().Position
			if (bPos - r.Position).Magnitude < 120 then
				if not FB.seated(boat) then FB.boardBoat(boat) end
				if S.Cfg.BoatWarp then
					for _ = 1, 2 do
						local okW, res = pcall(FB.warp, dk.launch)
						if okW and res == true then break end
					end
				end
			end
		end
		if boat and boat.Parent and h and h.SeatPart then
			local bs = ReplicatedStorage:FindFirstChild("BoatSystem")
			local ba = bs and bs:FindFirstChild("Remotes") and bs.Remotes:FindFirstChild("BoatAction")
			if ba then pcall(function() ba:FireServer("Exit") end) end
			for _ = 1, 18 do
				task.wait(0.1)
				if not h.SeatPart then break end
			end
			if h.SeatPart then h.Jump = true; task.wait(0.25) end
			r = S.hrp()
			if r and (r.Position - dk.dock).Magnitude < 150 and (r.Position - dk.dock).Magnitude > 8 then
				h:MoveTo(dk.dock)
				local t0 = tick()
				while S.alive and tick() - t0 < 2.5 and (S.hrp().Position - dk.dock).Magnitude > 7 do
					task.wait(0.1)
				end
			end
		end
	end

	function FB.setSpot(pos)
		if type(pos) == "table" and pos.sx then
			S.Cfg.FishBoatSpot = true
			S.Cfg.FishBoatCustom = pos
			FB.spot = Vector3.new(pos.sx, pos.sy, pos.sz)
			S.save()
			return true, "ตั้งจุดตกปลาเรือแล้ว"
		end
		local r = S.hrp()
		local p = pos or (r and r.Position)
		if not p then return false, "ไม่พบตัวละคร" end
		if FB.seated() or (S.hum() and S.hum().SeatPart) then
			return false, "ลงจากเรือ/ม้าก่อน แล้วยืนบนฝั่งริมน้ำ"
		end
		FB.rp.FilterDescendantsInstances = { S.char(), workspace:FindFirstChild("PlayerBoats") }
		local wy, best = 0, nil
		for rad = 8, 70, 4 do
			for a = 0, 350, 10 do
				local d = Vector3.new(math.cos(math.rad(a)), 0, math.sin(math.rad(a)))
				local q = p + d * rad
				if FB.water(q, wy) and FB.water(q + d * 12, wy) then
					best = { q = q, d = d }
					break
				end
			end
			if best then break end
		end
		if not best then
			return false, "ไม่พบน้ำในระยะ 70 studs (ต้องยืนริมน้ำที่เรือเข้าถึง)"
		end
		local dock = best.q + best.d * 6
		S.Cfg.FishBoatSpot = true
		S.Cfg.FishBoatCustom = { sx = p.X, sy = p.Y, sz = p.Z, dx = dock.X, dz = dock.Z, fx = best.d.X, fz = best.d.Z }
		FB.spot = p
		S.save()
		return true, string.format("ตั้งจุดตกปลาแล้ว (%d, %d) · เรือเทียบห่าง %d studs", p.X, p.Z, (dock - Vector3.new(p.X, 0, p.Z)).Magnitude)
	end

	function FB.cycle()
		local myChar = lp.Character
		local function died() return lp.Character ~= myChar end
		if Fish.requestBagSync then Fish.requestBagSync() end
		task.wait(0.6)
		local full, used, cap = FB.bagFull()
		if full then
			local _, sellable = FishSell.count()
			if sellable == 0 then
				S.VUI.notify(string.format("ย่ามเต็ม %d/%d แต่ไม่มีปลาที่ตั้งให้ขาย — ปิดลูป", used, cap), 4)
				S.Cfg.FishBoat = false
				return
			end
			FB.set("ไปขายปลา (" .. sellable .. " ตัว)")
			local _, soldN = FishSell.trip(false)
			if (soldN or 0) > 0 then FB.cycles = FB.cycles + 1 end
			return
		end
		local stand = FB.getSpot()
		local r = S.hrp()
		if not r then return end
		if FB.seated() then
			FB.set("อยู่บนเรือ → ไปจุดตก")
			if not FB.toSpot(true) then
				FB.keys()
				FB.backToStand()
			end
		elseif (r.Position - stand).Magnitude >= 25 then
			if not FB.backToStand() then
				if not FB.on() or died() then return end
				local boat = FB.ensureBoat()
				if not boat then FB.set("ยังไม่มีเรือ / ซื้อเรือที่ท่าเรือ"); task.wait(2); return end
				if not FB.boardBoat(boat) then FB.set("ขึ้นเรือไม่สำเร็จ"); task.wait(1.5); return end
				if not FB.toSpot(false) then
					FB.keys()
					FB.backToStand()
				end
			end
		end
		if not FB.on() or died() then return end
		local luck = math.floor((tonumber(lp:GetAttribute("WaterZoneLuck")) or 0) * 100 + 0.5)
		S.VUI.notify("ถึงจุดตกปลา · โชคโซนน้ำ +" .. luck .. "%", 3)
		FB.fish()
		if FB.on() and FB.bagFull() then
			local _, soldN = FishSell.trip(false)
			if (soldN or 0) > 0 then FB.cycles = FB.cycles + 1 end
		end
	end

	S.spawnLoop(function()
		if AutoFish.uiLbl and AutoFish.uiLbl.Parent then
			AutoFish.uiLbl.Text = "สถานะตกปลา: " .. tostring(AutoFish.status)
		end
		if FB.uiLbl and FB.uiLbl.Parent then
			FB.uiLbl.Text = "สถานะตกปลาเรือ: " .. tostring(FB.status)
		end
		if S.Cfg.AutoFish and not S.Cfg.FishBoat then
			S.VUI.setStatus("ตกปลา: " .. tostring(AutoFish.status))
			pcall(FishSell.autoCheck)
			pcall(AutoFish.step, false)
			task.wait(0.12)
		elseif S.Cfg.FishBoat and not FB.running then
			FB.running = true
			local ok, err = pcall(FB.cycle)
			if not ok then FB.set("ผิดพลาด: " .. tostring(err)); task.wait(2.5) end
			FB.keys()
			FB.running = false
			if not S.Cfg.FishBoat then AutoFish.release(); FB.set("ปิด") end
			task.wait(0.3)
		else
			if not S.Cfg.AutoFish and not S.Cfg.FishBoat and AutoFish.holding then
				AutoFish.release()
			end
			task.wait(0.35)
		end
	end)
end)()

-- =========================================================================
-- 9. ALL 10 FARMING SUBSYSTEMS (Mine, DayLoop, Trap, Herb, Grave, Ele, Wood, Sweep, Rice, Train)
-- =========================================================================
;(function()
	local ORE_INFO = {
		copper   = { id = "copper",   item = "ore_copper",   lv = 1,  red = false, val = 30 },
		iron     = { id = "iron",     item = "ore_iron",     lv = 1,  red = false, val = 50 },
		gold     = { id = "gold",     item = "ore_gold",     lv = 1,  red = false, val = 100 },
		diamond  = { id = "diamond",  item = "ore_diamond",  lv = 1,  red = false, val = 500 },
		emerald  = { id = "emerald",  item = "ore_emerald",  lv = 1,  red = false, val = 450 },
		chad     = { id = "chad",     item = "ore_chad",     lv = 4,  red = true,  val = 220 },
		ruby     = { id = "ruby",     item = "ore_ruby",     lv = 6,  red = true,  val = 650 },
		sapphire = { id = "sapphire", item = "ore_sapphire", lv = 7,  red = true,  val = 1100 },
		leklai   = { id = "leklai",   item = "ore_leklai",   lv = 8,  red = true,  val = 2500 },
		nagagem  = { id = "nagagem",  item = "ore_nagagem",  lv = 10, red = true,  val = 4500 },
	}
	S.ORE_INFO = ORE_INFO

	local function getOreKey(node)
		if not node then return nil end
		local ok = tostring(node:GetAttribute("OreId") or node:GetAttribute("OreKey") or node:GetAttribute("OreType") or node.Name):lower()
		ok = ok:gsub("^ore_", ""):gsub("_node$", ""):gsub("%d+$", "")
		for k in pairs(ORE_INFO) do
			if ok == k or ok:find(k, 1, true) then return k end
		end
		local n = node.Name:lower()
		if n:find("naga") or n:find("พญานาค") then return "nagagem"
		elseif n:find("leklai") or n:find("เหล็กไหล") then return "leklai"
		elseif n:find("sapphire") or n:find("ไพลิน") then return "sapphire"
		elseif n:find("ruby") or n:find("ทับทิม") then return "ruby"
		elseif n:find("chad") or n:find("ชาด") then return "chad"
		elseif n:find("emerald") or n:find("มรกต") then return "emerald"
		elseif n:find("diamond") or n:find("เพชร") then return "diamond"
		elseif n:find("gold") or n:find("ทองคำ") then return "gold"
		elseif n:find("iron") or n:find("เหล็ก") then return "iron"
		elseif n:find("copper") or n:find("ทองแดง") then return "copper"
		end
		return nil
	end

	local function nodePos(inst)
		if not inst then return nil end
		if inst:IsA("Attachment") then return inst.WorldPosition end
		if inst:IsA("BasePart") then return inst.Position end
		if inst:IsA("Model") then
			local ok, piv = pcall(function() return inst:GetPivot().Position end)
			if ok and piv then return piv end
			local p = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
			if p then return p.Position end
		end
		return nil
	end

	local function distToNode(node, pos)
		if node:IsA("Model") then
			local ok, cf, sz = pcall(node.GetBoundingBox, node)
			if ok and cf and sz then
				local o = cf:PointToObjectSpace(pos)
				local h = sz * 0.5
				local c = Vector3.new(math.clamp(o.X, -h.X, h.X), math.clamp(o.Y, -h.Y, h.Y), math.clamp(o.Z, -h.Z, h.Z))
				return (o - c).Magnitude, cf.Position
			end
		end
		local p = nodePos(node)
		return p and (p - pos).Magnitude or math.huge, p
	end

	local function hasOtherPlayerNear(pos, rad)
		if not S.Cfg.AvoidPlayers then return false end
		for _, pl in ipairs(Players:GetPlayers()) do
			if pl ~= lp and pl.Character then
				local pr = pl.Character:FindFirstChild("HumanoidRootPart")
				if pr and (pr.Position - pos).Magnitude <= (rad or 35) then return true end
			end
		end
		return false
	end

	-- ---------------------------------------------------------------------
	-- 9.1 MINING (Cave + RedCliff all zones + Preset pacing + Forge)
	-- ---------------------------------------------------------------------
	local mineStats = { swings = 0, mined = 0, lastMoveAt = tick(), lastPos = nil }
	S.MineStats = mineStats

	local function findMineNodes()
		local list = {}
		local isRed = (S.Cfg.MineSite == "redcliff")
		local myLv = S.bestPickLevel()
		local candidates = {}
		for _, tag in ipairs({ "MiningOre", "OreNode", "MiningNode", "RedCliffOre" }) do
			for _, obj in ipairs(CollectionService:GetTagged(tag)) do
				candidates[obj] = true
			end
		end
		if next(candidates) == nil then
			for _, fName in ipairs({ "MiningOres", "OreNodes", "MiningNodes", "CaveOres", "RedCliffOres" }) do
				local f = workspace:FindFirstChild(fName)
				if f then
					for _, ch in ipairs(f:GetChildren()) do candidates[ch] = true end
				end
			end
		end
		local ocOres = S.OreConfig and S.OreConfig.Ores
		for node in pairs(candidates) do
			if node.Parent and node:IsDescendantOf(workspace) then
				local hp = tonumber(node:GetAttribute("HP") or node:GetAttribute("Health"))
				if not hp or hp > 0 then
					local k = getOreKey(node)
					local oc = (k and ocOres) and ocOres[k] or nil
					local info = k and ORE_INFO[k]
					if info and S.Cfg.Ores[k] == true and myLv >= ((oc and tonumber(oc.minPickaxe)) or info.lv) then
						local p = nodePos(node)
						if p then
							local nodeIsRed = (oc and oc.region == "RedCliff") or info.red or (p - Vector3.new(-5244, 220, -3700)).Magnitude < 1400
							local regionOk = isRed and nodeIsRed or (not nodeIsRed)
							if isRed and regionOk then
								local zone = tostring(node:GetAttribute("Zone") or ""):lower()
								if S.Cfg.RedZone == "outside" and (node:GetAttribute("InCave") == true or zone:find("deep") or zone:find("cave")) then regionOk = false end
								if S.Cfg.RedZone == "inside" and (node:GetAttribute("InCave") ~= true and zone:find("pit")) then regionOk = false end
							end
							if regionOk and not hasOtherPlayerNear(p, S.Cfg.AvoidRadius) then
								local val = (oc and tonumber(oc.value)) or info.val
								local mineT = (oc and tonumber(oc.mineTime)) or 0.55
								table.insert(list, { node = node, key = k, val = val, mineTime = mineT, pos = p })
							end
						end
					end
				end
			end
		end
		return list
	end

	S.ModeFns.Mine = function()
		if not S.Cfg.Mine then return end
		local r = S.hrp()
		if not r then return end
		S.State.lastFarmPos = r.Position

		if S.Cfg.PickTarget ~= 0 then pcall(S.buyTool, S.Cfg.PickTarget, true) end
		if S.bagFull() then
			if S.Cfg.ResetWhenFull then
				local h = S.hum(); if h then h.Health = 0 end
				task.wait(4)
			elseif S.Cfg.SellWhenFull then
				S.doSell(false)
			end
			return
		end
		if S.Cfg.AutoForge then pcall(S.Eco.tryForgePickaxe, false) end

		local isRed = (S.Cfg.MineSite == "redcliff")
		local siteHome = isRed and Vector3.new(-5244, 220, -3750) or Vector3.new(-963, 31, -871)
		local nodes = findMineNodes()
		if #nodes == 0 then
			if (r.Position - siteHome).Magnitude > 220 then
				S.VUI.setStatus("เดินทางไป" .. (isRed and "เหมืองผาแดง..." or "ถ้ำแร่..."))
				S.Travel.goTo(siteHome, 20, isRed and "เหมืองผาแดง" or "ถ้ำแร่")
			else
				S.VUI.setStatus("กำลังรอแร่เกิด...")
				task.wait(0.8)
			end
			return
		end

		table.sort(nodes, function(a, b)
			local da = (a.pos - r.Position).Magnitude
			local db = (b.pos - r.Position).Magnitude
			if S.Cfg.MineRareFirst and a.val ~= b.val then
				return a.val > b.val
			end
			return da < db
		end)
		local pickIdx = 1
		if S.Cfg.MineNaturalPick and #nodes > 1 then
			local topK = math.min(3, #nodes)
			if (nodes[topK].pos - nodes[1].pos).Magnitude < 25 then
				pickIdx = math.random(1, topK)
			end
		end
		local target = nodes[pickIdx]
		S.VUI.setStatus("ขุดแร่: " .. tostring(target.key) .. string.format(" (%.0f m)", (target.pos - r.Position).Magnitude))

		local _, pickTool = S.bestPickLevel()
		S.equipBagItem(pickTool)

		local reachDist = distToNode(target.node, r.Position)
		if reachDist > 5.8 then
			local away = Vector3.new(r.Position.X - target.pos.X, 0, r.Position.Z - target.pos.Z)
			away = away.Magnitude > 0.1 and away.Unit or Vector3.new(0, 0, 1)
			local standPos = target.pos + away * 4.2
			if S.Cfg.MineWalkBetween then
				S.Travel.goTo(standPos, 3.0, "แร่ " .. target.key, function() return not S.Cfg.Mine end)
			else
				S.Travel.tweenTo(standPos, 3.0, "แร่ " .. target.key, function() return not S.Cfg.Mine end)
			end
		end
		r = S.hrp()
		if not r or not S.Cfg.Mine or not target.node.Parent then return end
		if distToNode(target.node, r.Position) > 6.8 then return end

		if S.Cfg.MineSmoothTurn then
			local look = CFrame.lookAt(r.Position, Vector3.new(target.pos.X, r.Position.Y, target.pos.Z))
			r.CFrame = r.CFrame:Lerp(look, 0.7)
		end

		if not S.R.Swing then S.R.Swing = S.rem("MiningSystem", "Remotes", "SwingRequest") end
		local baseCd = S.Cfg.FastMineAnim and math.min(target.mineTime or 0.35, 0.35) or (target.mineTime or 0.55)
		local speedMul = math.clamp((tonumber(S.Cfg.MineSpeedPct) or 100) / 100, 0.4, 2.0)
		local cd = math.max(0.28, baseCd / speedMul)

		local tNodeStart = tick()
		while S.alive and S.Cfg.Mine and target.node.Parent and tick() - tNodeStart < 20 do
			local hp = tonumber(target.node:GetAttribute("HP") or target.node:GetAttribute("Health"))
			if hp and hp <= 0 then break end
			r = S.hrp()
			if not r or distToNode(target.node, r.Position) > 6.9 then break end
			S.equipBagItem(pickTool)
			if S.R.Swing then
				pcall(function() S.R.Swing:FireServer(target.node) end)
				mineStats.swings = mineStats.swings + 1
			end
			local jit = (tonumber(S.Cfg.MineJitterMs) or 120) / 1000
			task.wait(cd + (S.Cfg.MineRandomBreak and math.random() * jit or 0))
		end
		mineStats.mined = mineStats.mined + 1
		local nd = (tonumber(S.Cfg.MineNodeDelayMs) or 280) / 1000
		if nd > 0 then task.wait(nd * (0.8 + math.random() * 0.4)) end
	end

	-- ---------------------------------------------------------------------
	-- 9.2 WOODCUTTING (PineTree + WoodcuttingClient exact Event("check") ServerTime sync)
	-- ---------------------------------------------------------------------
	local woodCheck, woodDeny, woodRes, woodDone = nil, nil, nil, false
	if S.R.WoodEvt and S.R.WoodEvt:IsA("RemoteEvent") then
		S.trackConn(S.R.WoodEvt.OnClientEvent:Connect(function(kind, data)
			if kind == "check" and type(data) == "table" then
				woodCheck = data
				woodDeny = nil
			elseif kind == "result" and type(data) == "table" then
				woodCheck = nil
				woodRes = data
				if tonumber(data.progress) and tonumber(data.need) and tonumber(data.progress) >= tonumber(data.need) then
					woodDone = true
				end
			elseif kind == "reward" then
				woodCheck = nil
				woodDone = true
			elseif kind == "deny" then
				woodCheck = nil
				woodDeny = type(data) == "table" and tostring(data.reason or "deny") or "deny"
			elseif kind == "stop" or kind == "done" then
				woodCheck = nil
				woodDone = true
			end
		end))
	end

	local woodBad = setmetatable({}, { __mode = "k" })
	S.ModeFns.Wood = function()
		if not S.Cfg.Wood then return end
		local r = S.hrp()
		if not r then return end
		if not S.hasTool("Axe") and not S.ensureTool("Axe", 500) then
			S.VUI.setStatus("ตัดไม้: ไม่มีขวาน (ซื้อที่ร้านชำ)")
			task.wait(2)
			return
		end
		local bestTree, bestD = nil, math.huge
		for _, t in ipairs(CollectionService:GetTagged("PineTree")) do
			if t.Parent and t:IsDescendantOf(workspace) and (t:GetAttribute("Chopped") ~= true) and not (woodBad[t] and tick() < woodBad[t]) then
				local p = nodePos(t)
				if p and not hasOtherPlayerNear(p, S.Cfg.AvoidRadius) then
					local d = (p - r.Position).Magnitude
					if d < bestD then bestD = d; bestTree = t end
				end
			end
		end
		if not bestTree then
			S.Travel.goTo(Vector3.new(679, 5, 483), 15, "ป่าสน")
			task.wait(0.8)
			return
		end
		local tp = nodePos(bestTree)
		local away = Vector3.new(r.Position.X - tp.X, 0, r.Position.Z - tp.Z)
		away = away.Magnitude > 0.1 and away.Unit or Vector3.new(0, 0, 1)
		local standXZ = tp + away * 3.8
		local standY = S.Travel.groundY(standXZ, tp.Y, tp.Y, true)
		local standPos = Vector3.new(standXZ.X, standY + 3, standXZ.Z)
		S.Travel.goTo(standPos, 1.8, "ต้นสน", function() return not S.Cfg.Wood end)
		r = S.hrp()
		if not r or not S.Cfg.Wood or not bestTree.Parent then return end
		if Vector3.new(tp.X - r.Position.X, 0, tp.Z - r.Position.Z).Magnitude > 6.2 then
			S.Travel.walkTo(standPos, 1.4, function() return not S.Cfg.Wood end)
			r = S.hrp()
			if not r then return end
		end
		S.equipBagItem("Axe")
		task.wait(0.15)
		r.CFrame = CFrame.lookAt(r.Position, Vector3.new(tp.X, r.Position.Y, tp.Z))
		task.wait(0.12)
		S.VUI.setStatus("ตัดไม้: กำลังตัดต้นสน...")
		if S.R.WoodReq then
			woodDone = false
			for swing = 1, 8 do
				if not S.alive or not S.Cfg.Wood or woodDone or not bestTree.Parent or bestTree:GetAttribute("Chopped") == true then break end
				woodCheck, woodDeny, woodRes = nil, nil, nil
				r = S.hrp()
				if r then
					r.CFrame = CFrame.lookAt(r.Position, Vector3.new(tp.X, r.Position.Y, tp.Z))
				end
				S.equipBagItem("Axe")
				pcall(function() S.R.WoodReq:FireServer("start", bestTree) end)
				local wT = 0
				while not woodCheck and not woodDeny and not woodDone and wT < 1.2 and S.alive and S.Cfg.Wood do
					task.wait(0.03); wT = wT + 0.03
				end
				if woodDeny then
					local reason = woodDeny
					woodDeny = nil
					if reason == "felled" or reason == "dead" or reason == "badtree" or reason == "busy" then
						woodBad[bestTree] = tick() + 18
						break
					elseif reason == "full" then
						break
					elseif reason == "far" then
						S.Travel.walkTo(tp, 3.8, function() return not S.Cfg.Wood end)
					elseif reason == "facing" then
						r = S.hrp()
						if r then r.CFrame = CFrame.lookAt(r.Position, Vector3.new(tp.X, r.Position.Y, tp.Z)) end
						task.wait(0.15)
					else
						task.wait(0.25)
					end
				elseif woodCheck then
					local ck = woodCheck
					woodCheck = nil
					local dir = tonumber(ck.dir) or 1
					local spd = math.max(tonumber(ck.speed) or 180, 30)
					local startAng = (tonumber(ck.start) or 0) % 360
					local zone = (tonumber(ck.zone) or 0) % 360
					local delta = dir >= 0 and ((zone - startAng) % 360) or ((startAng - zone) % 360)
					local tau = delta / spd
					local okPing, pingMs = pcall(function() return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() end)
					local pingHalf = okPing and type(pingMs) == "number" and (pingMs / 2000) or 0.04
					local lead = (tonumber(S.Cfg.WoodLead) or 0) / 1000
					local jit = ((math.random() - 0.5) * 2 * (tonumber(S.Cfg.WoodJitterMs) or 35)) / 1000
					if tau <= (tonumber(ck.duration) or 5) + 0.5 then
						local targetT = (tonumber(ck.t0) or workspace:GetServerTimeNow()) + tau - pingHalf - lead + jit
						while S.alive and S.Cfg.Wood and not woodDone and workspace:GetServerTimeNow() < targetT do
							task.wait()
						end
						if S.alive and S.Cfg.Wood and not woodDone then
							pcall(function() S.R.WoodReq:FireServer("press", workspace:GetServerTimeNow()) end)
						end
					end
					local rT = 0
					while not woodRes and not woodDone and rT < 1.2 and S.alive and S.Cfg.Wood do
						task.wait(0.03); rT = rT + 0.03
					end
					task.wait(0.75)
				else
					task.wait(0.35)
				end
			end
		end
		task.wait((tonumber(S.Cfg.WoodDelayMs) or 400) / 1000)
	end

	-- ---------------------------------------------------------------------
	-- 9.3 RICE FARMING (Exact RiceFarmClient "Owner", "S", "claim")
	-- ---------------------------------------------------------------------
	S.ModeFns.Rice = function()
		if not S.Cfg.Rice then return end
		local r = S.hrp()
		if not r then return end
		local plotsFolder = workspace:FindFirstChild("RiceFarm_1800") and workspace.RiceFarm_1800:FindFirstChild("Plots")
		if not plotsFolder then
			S.Travel.goTo(Vector3.new(-1032, 10, -220), 20, "นาข้าว")
			task.wait(1)
			return
		end
		local function plotPos(pl)
			local cx, cz = pl:GetAttribute("CenterX"), pl:GetAttribute("CenterZ")
			if type(cx) == "number" and type(cz) == "number" then
				return Vector3.new(cx, 12, cz)
			end
			local p = nodePos(pl)
			return (p and p.Magnitude > 5) and p or Vector3.new(-1032, 10, -220)
		end
		local function findMyPlot()
			for _, pl in ipairs(plotsFolder:GetChildren()) do
				if (pl:GetAttribute("Owner") or pl:GetAttribute("OwnerUserId")) == lp.UserId then return pl end
			end
			return nil
		end
		local function granaryPos()
			local st = workspace:FindFirstChild("RiceFarm_1800") and workspace.RiceFarm_1800:FindFirstChild("Stations")
			if st then
				for _, v in ipairs(st:GetChildren()) do
					if v:GetAttribute("FarmStation") == "granary" then
						return v:GetPivot().Position
					end
				end
			end
			return Vector3.new(-894.5, 12, -195)
		end
		local function buyRiceSeedsIfNeeded(minKeep)
			if not S.Cfg.RiceBuySeeds or S.bagCount("rice_seed") > (minKeep or 0) then return end
			local gp = granaryPos()
			S.Travel.goTo(gp, 6, "ซื้อเมล็ดข้าว", function() return not S.Cfg.Rice end)
			if S.R.RiceShop then
				pcall(function() S.R.RiceShop:InvokeServer("buy", "rice_seed", tonumber(S.Cfg.SeedBuy) or 25) end)
			end
			S.refreshInv(true)
		end

		local myPlot = findMyPlot()
		if not myPlot and S.Cfg.RiceClaim then
			if S.R.RiceMenu then
				S.VUI.setStatus("นาข้าว: โหลด/จองแปลงนา...")
				pcall(function() S.R.RiceMenu:InvokeServer("load") end)
				task.wait(0.45)
				myPlot = findMyPlot()
				if not myPlot then
					pcall(function() S.R.RiceMenu:InvokeServer("claim") end)
					task.wait(0.45)
					myPlot = findMyPlot()
				end
			end
			if not myPlot then
				local freePlots = {}
				for _, pl in ipairs(plotsFolder:GetChildren()) do
					local own = pl:GetAttribute("Owner") or pl:GetAttribute("OwnerUserId")
					if not own or own == 0 then
						local pp = plotPos(pl)
						table.insert(freePlots, { pl = pl, pos = pp, d = (pp - r.Position).Magnitude })
					end
				end
				table.sort(freePlots, function(a, b) return a.d < b.d end)
				for idxTry = 1, math.min(#freePlots, 5) do
					local entry = freePlots[idxTry]
					if not S.Cfg.Rice then break end
					S.Travel.goTo(entry.pos, 10, "จองแปลงนา", function() return not S.Cfg.Rice end)
					if S.R.RiceMenu then
						pcall(function() S.R.RiceMenu:InvokeServer("load") end)
						task.wait(0.3)
						myPlot = findMyPlot()
						if myPlot then break end
						pcall(function() S.R.RiceMenu:InvokeServer("claim") end)
					end
					task.wait(0.45)
					myPlot = findMyPlot()
					if myPlot then break end
					buyRiceSeedsIfNeeded(0)
					local cellsF = entry.pl:FindFirstChild("Cells")
					local firstC = cellsF and cellsF:GetChildren()[1]
					local fIdx = firstC and (firstC:GetAttribute("CellIndex") or tonumber(firstC.Name:match("%d+")))
					local fPid = entry.pl:GetAttribute("PlotId") or tonumber(entry.pl.Name:match("%d+")) or entry.pl.Name
					if firstC and fIdx and S.R.RiceAct and S.bagCount("rice_seed") > 0 then
						local fPos = nodePos(firstC)
						if fPos then S.Travel.walkTo(fPos + Vector3.new(0, 2, 0), 3.5, function() return not S.Cfg.Rice end) end
						pcall(function() S.R.RiceAct:FireServer("cell", fPid, fIdx, "plant") end)
						task.wait(0.6)
						myPlot = findMyPlot()
						if myPlot then break end
					end
				end
			end
		end
		if not myPlot then S.VUI.setStatus("นาข้าว: ยังไม่พบแปลงว่าง"); task.wait(1.5); return end
		local pid = myPlot:GetAttribute("PlotId") or tonumber(myPlot.Name:match("%d+")) or myPlot.Name
		buyRiceSeedsIfNeeded(2)
		local ripeStage = (S.RiceConfig and S.RiceConfig.Stage and S.RiceConfig.Stage.RIPE) or 4
		local emptyStage = (S.RiceConfig and S.RiceConfig.Stage and S.RiceConfig.Stage.EMPTY) or 0
		local cellsList = {}
		local cellsFolder = myPlot:FindFirstChild("Cells")
		for _, cell in ipairs(cellsFolder and cellsFolder:GetChildren() or myPlot:GetDescendants()) do
			local idx = cell:GetAttribute("CellIndex") or tonumber(cell.Name:match("%d+"))
			local cp = nodePos(cell)
			if idx and cp then table.insert(cellsList, { cell = cell, idx = idx, pos = cp }) end
		end
		if #cellsList > 1 then
			local me = (S.hrp() and S.hrp().Position) or cellsList[1].pos
			local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
			for _, it in ipairs(cellsList) do
				minX, maxX = math.min(minX, it.pos.X), math.max(maxX, it.pos.X)
				minZ, maxZ = math.min(minZ, it.pos.Z), math.max(maxZ, it.pos.Z)
			end
			local xDown = math.abs(me.X - maxX) < math.abs(me.X - minX)
			local zDown = math.abs(me.Z - maxZ) < math.abs(me.Z - minZ)
			local function rowKey(it)
				local row = math.floor((xDown and (maxX - it.pos.X) or (it.pos.X - minX)) / 3.5 + 0.5)
				local along = zDown and (maxZ - it.pos.Z) or (it.pos.Z - minZ)
				if math.floor(row / 2) % 2 == 1 then along = -along end
				return row, along
			end
			table.sort(cellsList, function(a, b)
				local ra, aa = rowKey(a)
				local rb, ab = rowKey(b)
				if ra ~= rb then return ra < rb end
				return aa < ab
			end)
		end
		local didRice = false
		for _, entry in ipairs(cellsList) do
			if not S.Cfg.Rice then break end
			local cell, idx, cp = entry.cell, entry.idx, entry.pos
			local sNum = tonumber(cell:GetAttribute("S"))
			local readyAttr = cell:GetAttribute("Ready") == true
			local stStr = tostring(cell:GetAttribute("State") or cell:GetAttribute("Stage") or ""):lower()
			local isRipe = readyAttr or (sNum ~= nil and sNum >= ripeStage) or stStr == "ready" or stStr == "ripe" or stStr == "grown"
			local isEmpty = (sNum ~= nil and sNum == emptyStage) or (sNum == nil and (stStr == "" or stStr == "empty" or stStr == "none"))
			if isRipe and S.Cfg.RiceHarvest then
				S.VUI.setStatus("เกี่ยวข้าวช่อง " .. tostring(idx))
				r = S.hrp()
				if r and Vector3.new(cp.X - r.Position.X, 0, cp.Z - r.Position.Z).Magnitude > 4 then
					S.Travel.goTo(cp + Vector3.new(0, 2, 0), 3.2, "เกี่ยวข้าว", function() return not S.Cfg.Rice end)
				end
				if S.R.RiceAct then pcall(function() S.R.RiceAct:FireServer("cell", pid, idx, "harvest") end) end
				didRice = true
				task.wait(0.85 + (tonumber(S.Cfg.RiceDelayMs) or 250) / 1000)
				sNum = tonumber(cell:GetAttribute("S"))
				isEmpty = (sNum ~= nil and sNum == emptyStage)
			end
			if isEmpty and S.Cfg.RicePlant then
				buyRiceSeedsIfNeeded(0)
				if S.bagCount("rice_seed") > 0 then
					S.VUI.setStatus("ปลูกข้าวช่อง " .. tostring(idx))
					r = S.hrp()
					if r and Vector3.new(cp.X - r.Position.X, 0, cp.Z - r.Position.Z).Magnitude > 4 then
						S.Travel.goTo(cp + Vector3.new(0, 2, 0), 3.2, "ปลูกข้าว", function() return not S.Cfg.Rice end)
					end
					if S.R.RiceAct then pcall(function() S.R.RiceAct:FireServer("cell", pid, idx, "plant") end) end
					didRice = true
					task.wait(0.85 + (tonumber(S.Cfg.RiceDelayMs) or 250) / 1000)
				end
			end
		end
		if not didRice then
			S.VUI.setStatus("นาข้าว: รอข้าวโต...")
			task.wait(1.5)
		end
	end

	-- ---------------------------------------------------------------------
	-- 9.4 FISH TRAPS (FishingExpansion exact 2-arg TrapSync + CheckTrapSite)
	-- ---------------------------------------------------------------------
	local trapData = { owned = 0, traps = {}, max = 5, synced = false }
	S.TrapState = trapData
	if S.R.TrapSync and S.R.TrapSync:IsA("RemoteEvent") then
		S.trackConn(S.R.TrapSync.OnClientEvent:Connect(function(kind, d)
			local tbl = (kind == "Sync" and type(d) == "table") and d or (type(kind) == "table" and kind or nil)
			if tbl then
				trapData.owned = tonumber(tbl.owned) or trapData.owned
				trapData.max = tonumber(tbl.max) or trapData.max
				if type(tbl.traps) == "table" then trapData.traps = tbl.traps end
				trapData.synced = true
			end
		end))
		if S.R.TrapAct then task.spawn(function() pcall(function() S.R.TrapAct:FireServer("Sync") end) end) end
	end

	function S.ModeFns.TrapOnce()
		local r = S.hrp()
		if not r then return false end
		if S.R.TrapAct then pcall(function() S.R.TrapAct:FireServer("Sync") end); task.wait(0.3) end
		local did = false
		local srvNow = workspace:GetServerTimeNow()
		for _, t in ipairs(trapData.traps or {}) do
			if type(t) == "table" and t.id and (t.ready or (tonumber(t.readyAt) or math.huge) <= srvNow) then
				local tp = typeof(t.pos) == "Vector3" and t.pos or Vector3.new(-301, 6, 225)
				S.VUI.setStatus("ไซดักปลา: ไปเก็บปลา...")
				S.Travel.goTo(tp, 9, "เก็บไซดักปลา")
				if S.R.TrapAct then pcall(function() S.R.TrapAct:FireServer("Collect", { id = t.id }) end) end
				did = true
				task.wait(0.6)
				if S.R.TrapAct then pcall(function() S.R.TrapAct:FireServer("Sync") end) end
			end
		end
		local targetMax = math.min(tonumber(S.Cfg.BuyTrapQty) or 5, tonumber(trapData.max) or 5)
		if #(trapData.traps or {}) < targetMax then
			if (trapData.owned or 0) <= 0 and not S.hasTool("FishTrap") and S.Cfg.AutoBuyGear then
				S.ensureTool("FishTrap", 100)
			end
			if (trapData.owned or 0) > 0 or S.hasTool("FishTrap") then
				S.equipBagItem("FishTrap")
				S.Travel.goTo(Vector3.new(-301, 6, 225), 10, "วางไซดักปลา")
				r = S.hrp()
				if r then
					S.equipBagItem("FishTrap")
					local placePos = r.Position + r.CFrame.LookVector * 7
					local ch = S.char()
					local ignore = ch and { ch } or {}
					if S.TrapConfig and type(S.TrapConfig.CheckTrapSite) == "function" then
						local foundSite = false
						for _, rad in ipairs({ 6, 9, 12 }) do
							for ang = 0, 330, 30 do
								local cand = r.Position + Vector3.new(math.sin(math.rad(ang)), 0, math.cos(math.rad(ang))) * rad
								local okC, valid, hitPos = pcall(S.TrapConfig.CheckTrapSite, cand, ignore)
								if okC and valid then
									local candPos = typeof(hitPos) == "Vector3" and hitPos or cand
									local tooClose = false
									for _, existing in ipairs(CollectionService:GetTagged("FishTrap")) do
										local ep = nodePos(existing)
										if ep and (ep - candPos).Magnitude < 5.5 then tooClose = true; break end
									end
									if not tooClose then
										placePos = candPos
										foundSite = true
										break
									end
								end
							end
							if foundSite then break end
						end
					end
					if S.R.TrapAct then pcall(function() S.R.TrapAct:FireServer("Place", { pos = placePos }) end) end
					did = true
					task.wait(1.35)
					if S.R.TrapAct then pcall(function() S.R.TrapAct:FireServer("Sync") end) end
				end
			end
		end
		return did
	end
	S.ModeFns.Trap = function()
		if not S.Cfg.Trap then return end
		S.ModeFns.TrapOnce()
		task.wait(1.5)
	end

	-- ---------------------------------------------------------------------
	-- 9.5 HERB FORAGING (CollectionService:GetTagged("ForagePlant"))
	-- ---------------------------------------------------------------------
	local function herbAllowed(name)
		local n = name:lower()
		if n:find("basil") or n:find("กะเพรา") then return S.Cfg.Herb_basil end
		if n:find("chili") or n:find("พริก") then return S.Cfg.Herb_chili end
		if n:find("mush") or n:find("เห็ด") then return S.Cfg.Herb_mushroom end
		if n:find("turm") or n:find("ขมิ้น") then return S.Cfg.Herb_turmeric end
		return true
	end

	function S.ModeFns.HerbOnce()
		local r = S.hrp()
		if not r then return false end
		local bestP, bestPos, bestD = nil, nil, math.huge
		for _, node in ipairs(CollectionService:GetTagged("ForagePlant")) do
			if node.Parent and node:IsDescendantOf(workspace) then
				local d = node:FindFirstChildWhichIsA("ProximityPrompt", true)
				if d and d.Enabled then
					local infoStr = node.Name .. " " .. d.ObjectText .. " " .. d.ActionText
					if herbAllowed(infoStr) then
						local p = nodePos(node)
						if p and not hasOtherPlayerNear(p, S.Cfg.AvoidRadius) then
							local dist = (p - r.Position).Magnitude
							if dist < bestD then bestD = dist; bestP = d; bestPos = p end
						end
					end
				end
			end
		end
		if not bestP then
			S.Travel.goTo(Vector3.new(-12, 33, -980), 20, "ป่าสมุนไพร")
			return false
		end
		S.VUI.setStatus("เก็บสมุนไพร: " .. (bestP.ObjectText ~= "" and bestP.ObjectText or bestP.ActionText))
		S.Travel.goTo(bestPos, 5, "สมุนไพร")
		if bestP.Parent and bestP.Enabled then
			Exec.triggerPrompt(bestP)
		end
		task.wait(0.45)
		return true
	end
	S.ModeFns.Herb = function()
		if not S.Cfg.Herb then return end
		if S.bagFull() and S.Cfg.SellWhenFull then S.doSell(false); return end
		S.ModeFns.HerbOnce()
		task.wait(0.4)
	end

	-- ---------------------------------------------------------------------
	-- 9.6 GRAVE DIGGING ("Available"/"Cleared" + GraveZombies clear + MinReaction)
	-- ---------------------------------------------------------------------
	local graveBusy, graveBusyAt = false, 0
	local function isGraveActive()
		return S.Cfg.Grave or (S.Cfg.DayLoop and S.Cfg.DayGrave)
	end
	if S.R.GraveEvt and S.R.GraveEvt:IsA("RemoteEvent") then
		S.trackConn(S.R.GraveEvt.OnClientEvent:Connect(function(kind, payload)
			if not isGraveActive() then return end
			if kind == "digStart" then
				graveBusy = true
				graveBusyAt = tick()
				S.VUI.setStatus("ขุดหลุมศพ: กำลังขุดมินิเกม...")
			elseif kind == "digEnd" or kind == "lootClosed" then
				graveBusy = false
			elseif (kind == "target" or kind == "hitWindow" or kind == "pulse") and type(payload) == "table" and payload.id and S.R.GraveReq then
				graveBusy = true
				graveBusyAt = tick()
				local dur = tonumber(payload.dur) or 0.95
				local minReact = (S.GraveConfig and S.GraveConfig.Minigame and tonumber(S.GraveConfig.Minigame.MinReaction)) or 0.12
				local waitT = math.clamp(dur * 0.34, math.max(minReact + 0.06, 0.18), math.max(0.24, dur - 0.2))
				task.delay(waitT, function()
					if S.alive and isGraveActive() then
						pcall(function() S.R.GraveReq:FireServer("hit", payload.id) end)
					end
				end)
			elseif (kind == "lootOpen" or kind == "loot") and type(payload) == "table" and S.R.GraveReq then
				graveBusy = true
				graveBusyAt = tick()
				S.VUI.setStatus("ขุดหลุมศพ: กำลังเก็บสมบัติ...")
				local slots = type(payload.slots) == "table" and payload.slots or payload
				task.spawn(function()
					local holdSec = (tonumber(payload.hold) or (S.GraveConfig and tonumber(S.GraveConfig.ClaimHoldSeconds)) or 3) + 0.12
					local lootMap = S.GraveConfig and S.GraveConfig.LootByKey
					for idx, item in ipairs(slots) do
						if not S.alive or not isGraveActive() then break end
						local key = type(item) == "string" and item or tostring(item.key or item.id or "")
						local pr = (lootMap and lootMap[key] and tonumber(lootMap[key].sell)) or (type(item) == "table" and tonumber(item.price or item.value)) or 0
						if not S.Cfg.GraveSkipCheap or pr >= 100 or pr == 0 then
							pcall(function() S.R.GraveReq:FireServer("holdStart", idx) end)
							task.wait(holdSec)
							pcall(function() S.R.GraveReq:FireServer("holdDone", idx) end)
							task.wait(0.14)
						end
					end
					pcall(function() S.R.GraveReq:FireServer("closeLoot") end)
					graveBusy = false
				end)
			end
		end))
	end

	local function getMyGraveZombie(gravePos)
		local gz = workspace:FindFirstChild("GraveZombies")
		if not gz then return nil end
		local r = S.hrp()
		local best, bestD = nil, math.huge
		for _, z in ipairs(gz:GetChildren()) do
			if z:IsA("Model") and z.Parent then
				local owner = z:GetAttribute("OwnerUserId")
				local rp = z:FindFirstChild("HumanoidRootPart") or z.PrimaryPart or z:FindFirstChildWhichIsA("BasePart")
				if rp then
					local owned = (owner == lp.UserId) or (not owner and gravePos and (rp.Position - gravePos).Magnitude <= 28)
					if owned then
						local d = r and (rp.Position - r.Position).Magnitude or 0
						if d < bestD then bestD = d; best = { m = z, rp = rp } end
					end
				end
			end
		end
		return best
	end

	local function clearGraveZombies(gravePos)
		if not S.Combat or type(S.Combat.fireAt) ~= "function" then return false end
		local z = getMyGraveZombie(gravePos)
		if not z then return false end
		S.VUI.setStatus("ขุดหลุมศพ: กำจัดผีซอมบี้เฝ้าหลุม...")
		local tStart = tick()
		while S.alive and isGraveActive() and tick() - tStart < 45 do
			local r, h = S.hrp(), S.hum()
			if not r or not h or h.Health <= 0 then return false end
			z = getMyGraveZombie(gravePos)
			if not z then break end
			local zp = z.rp.Position
			local weap, kind = S.Combat.pickWeapon()
			if weap then
				local d = (zp - r.Position).Magnitude
				if kind == "sword" then
					if d > 6.5 then h:MoveTo(zp) end
				else
					-- Kite away from melee zombies while staying inside ArenaRadius (30 studs)
					if d < 10 then
						local away = Vector3.new(r.Position.X - zp.X, 0, r.Position.Z - zp.Z)
						away = away.Magnitude > 0.1 and away.Unit or Vector3.new(0, 0, 1)
						local cand = r.Position + away * 12
						if gravePos and Vector3.new(cand.X - gravePos.X, 0, cand.Z - gravePos.Z).Magnitude > 23 then
							local backDir = Vector3.new(gravePos.X - zp.X, 0, gravePos.Z - zp.Z)
							cand = backDir.Magnitude > 0.1 and (gravePos + backDir.Unit * 16) or gravePos
						end
						h:MoveTo(cand)
					elseif gravePos and Vector3.new(r.Position.X - gravePos.X, 0, r.Position.Z - gravePos.Z).Magnitude > 24 then
						h:MoveTo(gravePos)
					elseif S.Combat.hasClearShot and not S.Combat.hasClearShot(r.Position + Vector3.new(0, 1.5, 0), zp, z.m) then
						h:MoveTo(zp)
					end
				end
				S.Combat.fireAt(zp, z.m)
			end
			task.wait(0.16)
		end
		return getMyGraveZombie(gravePos) == nil
	end

	function S.ModeFns.GraveOnce()
		local h = S.hum()
		if not h or h.Health <= 0 then graveBusy = false; return false end
		if graveBusy then
			if tick() - graveBusyAt > 90 then
				graveBusy = false
			else
				task.wait(0.4)
				return true
			end
		end
		local r = S.hrp()
		if not r then return false end
		local clk = Lighting.ClockTime
		if clk >= 5 and clk < 19 then
			S.VUI.setStatus("ขุดหลุมศพ: รอกลางคืน (19:00-05:00)")
			return false
		end
		if not S.hasTool("Shovel") and not S.ensureTool("Shovel", 250) then
			S.VUI.setStatus("ขุดหลุมศพ: ไม่มีจอบ (ซื้อที่ร้านชำ 250)")
			return false
		end
		local gravesFolder = workspace:FindFirstChild("ThaiCemetery") and workspace.ThaiCemetery:FindFirstChild("DigGraves")
		if not gravesFolder or #gravesFolder:GetChildren() == 0 then
			S.Travel.goTo(Vector3.new(894, 15, -1018), 15, "สุสานโบราณ")
			return false
		end

		-- If zombies from an interrupted grave are still chasing us, clear them first
		local activeZ = getMyGraveZombie(nil)
		if activeZ then
			clearGraveZombies(activeZ.rp.Position)
		end

		local bestPr, bestPos, bestScore = nil, nil, math.huge
		local bestModel = nil
		for _, g in ipairs(gravesFolder:GetChildren()) do
			local gst = tostring(g:GetAttribute("GraveState") or "")
			local own = g:GetAttribute("OwnerUserId")
			local canPick = (gst == "Cleared" and (own == nil or own == 0 or own == lp.UserId))
				or gst == "Available" or gst == "Idle" or gst == "Ready" or gst == ""
			if canPick then
				local pr = g:FindFirstChildWhichIsA("ProximityPrompt", true)
				if pr and pr.Enabled then
					local gp = nodePos(g)
					if gp then
						local d = (gp - r.Position).Magnitude
						local score = (gst == "Cleared" and own == lp.UserId) and (d - 5000) or d
						if score < bestScore then
							bestScore = score; bestPr = pr; bestPos = gp; bestModel = g
						end
					end
				end
			end
		end
		if not bestPr or not bestPos then
			S.VUI.setStatus("ขุดหลุมศพ: รอหลุมพร้อมให้ขุด...")
			return false
		end

		S.VUI.setStatus("ขุดหลุมศพ: เดินไปหลุมศพ...")
		S.equipBagItem("Shovel")
		S.Travel.goTo(bestPos, 5.5, "ขุดหลุมศพ")
		if not isGraveActive() then return false end
		if bestPr.Parent and bestPr.Enabled then
			S.equipBagItem("Shovel")
			task.wait(0.15)
			Exec.triggerPrompt(bestPr)
			local tSpawn = tick()
			while S.alive and isGraveActive() and not graveBusy and not getMyGraveZombie(bestPos) and tick() - tSpawn < 1.8 do
				task.wait(0.2)
			end
			if getMyGraveZombie(bestPos) then
				clearGraveZombies(bestPos)
				if not isGraveActive() then return false end
				S.Travel.walkTo(bestPos, 5.5, function() return not isGraveActive() end)
				S.equipBagItem("Shovel")
				local tWait = tick()
				while S.alive and isGraveActive() and not graveBusy and tick() - tWait < 3.0 do
					local gstNow = bestModel and bestModel:GetAttribute("GraveState")
					if bestPr.Parent and bestPr.Enabled and (gstNow == "Cleared" or gstNow == "Available" or gstNow == "Ready") then
						Exec.triggerPrompt(bestPr)
						task.wait(0.8)
						break
					end
					task.wait(0.25)
				end
			end
			return true
		end
		return false
	end
	S.ModeFns.Grave = function()
		if not S.Cfg.Grave then return end
		if not S.ModeFns.GraveOnce() then task.wait(1.5) end
	end

	-- ---------------------------------------------------------------------
	-- 9.7 ELEPHANT MISSION (Exact State schema: Needs, Canes, InWater, ElephantPos)
	-- ---------------------------------------------------------------------
	local eleState, eleStateAt = nil, 0
	if S.R.EmState and S.R.EmState:IsA("RemoteEvent") then
		S.trackConn(S.R.EmState.OnClientEvent:Connect(function(st)
			if type(st) == "table" then eleState = st; eleStateAt = tick() end
		end))
	end

	function S.ModeFns.ElephantOnce()
		local r = S.hrp()
		if not r then return false end
		local shopPos = Vector3.new(-821, 17, 620)
		local info = (eleState and tick() - eleStateAt <= 2.5) and eleState or nil
		if (not info or info.Active == nil) and S.R.EmAct then
			local prevAt = eleStateAt
			local ok, res = pcall(function() return S.R.EmAct:InvokeServer("state") end)
			if ok and type(res) == "table" then
				info = res; eleState = res; eleStateAt = tick()
			else
				local tWait = tick()
				while S.alive and eleStateAt == prevAt and tick() - tWait < 0.45 do task.wait(0.05) end
				if eleState and tick() - eleStateAt <= 2.5 then info = eleState end
			end
		end
		if (not info or (info.Active == nil and info.Mine == nil)) and S.R.EmInfo then
			local ok, res = pcall(function() return S.R.EmInfo:InvokeServer() end)
			if ok and type(res) == "table" then info = res end
		end
		local active = info and (info.Active or info.active or info.Mine)
		if not active then
			local canRent = (not info) or (info.CanRent == true or info.canRent == true)
			if not canRent then
				S.VUI.setStatus("ดูแลช้าง: ติดคูลดาวน์/มีคนเช่าอยู่")
				return false
			end
			S.Travel.goTo(shopPos, 8, "ค่ายช้าง")
			if S.R.EmRent then pcall(function() S.R.EmRent:InvokeServer() end); task.wait(0.8) end
			return true
		end
		local rentals = workspace:FindFirstChild("ElephantRentals")
		local liveEle = (rentals and rentals:FindFirstChild("ThaiElephant_" .. lp.UserId)) or CollectionService:GetTagged("ThaiElephant")[1]
		local liveElePos = liveEle and nodePos(liveEle) or (typeof(info.ElephantPos) == "Vector3" and info.ElephantPos or shopPos)
		local needs = info.Needs or {}
		local needFeed = (needs.Hunger and needs.Hunger.Active) or info.needFood
		local needWater = (needs.Thirst and needs.Thirst.Active) or (needs.Bath and needs.Bath.Active)
		local canesHave = math.max(tonumber(info.Canes) or 0, S.bagCount("sugarcane"))
		local function findCaneSpot()
			local myR = S.hrp()
			local sp, spr, bestD = Vector3.new(-1118.3, 26.6, 1020.7), nil, math.huge
			if myR and (myR.Position - sp).Magnitude > 160 then
				S.Travel.goTo(sp, 20, "ไร่อ้อยเลี้ยงช้าง")
			end
			myR = S.hrp()
			for _, src in ipairs({ workspace:FindFirstChild("SugarcaneCutSpots"), workspace:FindFirstChild("SugarcaneField_1800", true) }) do
				if src then
					for _, pr in ipairs(src:GetDescendants()) do
						if pr:IsA("ProximityPrompt") and pr.Enabled then
							local candP = nodePos(pr.Parent)
							if candP then
								local d = myR and (candP - myR.Position).Magnitude or 0
								if d < bestD then bestD = d; spr = pr; sp = candP end
							end
						end
					end
					if spr then break end
				end
			end
			return sp, spr
		end
		if needWater and not info.InWater then
			local wObj = workspace:FindFirstChild("WaterForElephant", true)
			local wp = wObj and nodePos(wObj) or Vector3.new(-860, 14, 650)
			S.Travel.goTo(wp, 10, "พาช้างลงเล่นน้ำ/ดื่มน้ำ")
		elseif needFeed then
			if canesHave < 1 then
				local sp, spr = findCaneSpot()
				if spr and spr.Parent and spr.Enabled then
					S.Travel.goTo(sp, 6, "ตัดอ้อยเลี้ยงช้าง")
					Exec.triggerPrompt(spr)
					task.wait(0.8)
				end
			end
			rentals = workspace:FindFirstChild("ElephantRentals")
			liveEle = (rentals and rentals:FindFirstChild("ThaiElephant_" .. lp.UserId)) or CollectionService:GetTagged("ThaiElephant")[1]
			liveElePos = liveEle and nodePos(liveEle) or liveElePos
			r = S.hrp()
			if r and (r.Position - liveElePos).Magnitude > 14 then S.Travel.goTo(liveElePos, 10, "เดินไปป้อนอ้อยช้าง") end
			if S.R.EmAct then pcall(function() S.R.EmAct:InvokeServer("feed") end) end
		elseif canesHave < 2 then
			local sp, spr = findCaneSpot()
			if sp and spr and spr.Parent and spr.Enabled then
				S.Travel.goTo(sp, 6, "เก็บอ้อยสำรองให้ช้าง")
				Exec.triggerPrompt(spr)
				task.wait(0.6)
			end
		elseif (r.Position - liveElePos).Magnitude > 26 then
			S.Travel.goTo(liveElePos, 14, "เดินตามช้าง")
		end
		task.wait(0.75)
		return true
	end
	S.ModeFns.Elephant = function()
		if not S.Cfg.Elephant then return end
		S.ModeFns.ElephantOnce()
		task.wait(0.6)
	end

	-- ---------------------------------------------------------------------
	-- 9.8 TEMPLE SWEEPING
	-- ---------------------------------------------------------------------
	local sweepDone = setmetatable({}, { __mode = "k" })
	S.ModeFns.Sweep = function()
		if not S.Cfg.Sweep then return end
		local r = S.hrp()
		if not r then return end
		local function holdingBroom()
			local ch = S.char()
			local t = ch and ch:FindFirstChildOfClass("Tool")
			return t and (t:GetAttribute("IsBroom") == true or t.Name:lower():find("broom"))
		end
		local function ensureBroom()
			if holdingBroom() then return true end
			if S.hasTool("Broom") then
				S.equipBagItem("Broom")
				task.wait(0.25)
				if holdingBroom() then return true end
			end
			return false
		end
		local function findBroomPrompt()
			for _, p in ipairs(CollectionService:GetTagged("BroomPickupPrompt")) do
				if p:IsA("ProximityPrompt") and p.Enabled then return p end
			end
			for _, p in ipairs(workspace:GetDescendants()) do
				if p:IsA("ProximityPrompt") and (p.Name == "BroomPrompt" or CollectionService:HasTag(p, "BroomPickupPrompt")) and p.Enabled then
					return p
				end
			end
			return nil
		end
		local broomPos = Vector3.new(-131, 26, -316)
		if not ensureBroom() then
			local bp = findBroomPrompt()
			local targetB = (bp and bp.Parent and nodePos(bp.Parent)) or broomPos
			S.Travel.goTo(targetB, 4.5, "หยิบไม้กวาดลานวัด")
			bp = findBroomPrompt()
			if bp and bp.Enabled then Exec.triggerPrompt(bp) end
			for _ = 1, 12 do
				task.wait(0.15)
				if ensureBroom() then break end
			end
		end
		if not holdingBroom() then task.wait(0.4); return end
		local trash = {}
		r = S.hrp()
		for _, pr in ipairs(CollectionService:GetTagged("SweepPrompt")) do
			if pr:IsA("ProximityPrompt") and pr.Enabled and not (sweepDone[pr] and tick() < sweepDone[pr]) then
				local p = nodePos(pr.Parent)
				if p and not hasOtherPlayerNear(p, S.Cfg.AvoidRadius) then
					table.insert(trash, { pr = pr, pos = p, d = r and (r.Position - p).Magnitude or 0 })
				end
			end
		end
		if #trash == 0 then
			S.Travel.goTo(broomPos, 15, "ลานวัด")
			task.wait(1)
			return
		end
		table.sort(trash, function(a, b) return a.d < b.d end)
		for _, item in ipairs(trash) do
			if not S.Cfg.Sweep then break end
			if item.pr.Parent and item.pr.Enabled then
				ensureBroom()
				S.Travel.goTo(item.pos, 4.5, "กวาดลานวัด")
				if item.pr.Parent and item.pr.Enabled then
					ensureBroom()
					Exec.triggerPrompt(item.pr)
					sweepDone[item.pr] = tick() + 12
				end
				task.wait((tonumber(S.Cfg.SweepDelayMs) or 450) / 1000)
			end
		end
	end

	-- ---------------------------------------------------------------------
	-- 9.9 PHYSICAL CULTIVATION (Exact VEXORA_VX / NewKGK Train Parity)
	-- ---------------------------------------------------------------------
	local cultCache, cultCacheAt = nil, 0
	local cultRuntime = {
		punches = 0, brace = false, braceDone = false, braceOk = nil,
		courseDone = false, courseOk = nil, lastPromoteTry = 0, runLaps = 0,
		skip = setmetatable({}, { __mode = "k" }),
	}
	local cultCfgCache, combatCtrlCache = nil, nil
	local function getCultCfg()
		if not cultCfgCache then
			local m = S.rem("PhysicalCultivation", "Config")
			if m then pcall(function() cultCfgCache = require(m) end) end
		end
		return cultCfgCache
	end
	local function getCombatCtrl()
		if not combatCtrlCache then
			local m = S.rem("Combat", "Client", "CombatController")
			if m then pcall(function() combatCtrlCache = require(m) end) end
		end
		return combatCtrlCache
	end
	local function getPingHalf()
		local okPing, pingMs = pcall(function() return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() end)
		return (okPing and type(pingMs) == "number") and (pingMs / 2000) or 0.04
	end

	function S.cultGetState(force)
		if not S.R.CultReq then return cultCache end
		if force or not cultCache or tick() - cultCacheAt > 2.5 then
			local ok, res = pcall(function() return S.R.CultReq:InvokeServer("get") end)
			if ok and type(res) == "table" then
				cultCache = res.state or res
				cultCacheAt = tick()
			end
		end
		return cultCache
	end

	local TRAIN_AUTO_STATS = { punches = true, tests = true, runDist = true, trackDist = true, courses = true }
	local function trainProgress(st, line)
		local cfg = getCultCfg()
		if not (cfg and st and st.ranks and st.stats) then return 0, nil, false, false, false end
		local def = cfg.PROMOTE and cfg.PROMOTE[line] and cfg.PROMOTE[line][(tonumber(st.ranks[line]) or 1) + 1]
		if not def then return 1, nil, true, true, false end
		local sum, n, met, manual = 0, 0, true, false
		for _, need in ipairs(def.need or {}) do
			local have = tonumber(st.stats[need[1]]) or 0
			sum = sum + math.min(1, have / math.max(need[2], 1))
			n = n + 1
			if have < need[2] then
				met = false
				if not TRAIN_AUTO_STATS[need[1]] then manual = true end
			end
		end
		local qDone = not def.quest or (type(st.quests) == "table" and st.quests[line .. "_" .. ((tonumber(st.ranks[line]) or 1) + 1)] ~= nil)
		if def.quest then
			sum = sum + (qDone and 1 or 0)
			n = n + 1
		end
		return (n > 0 and (sum / n) or 1), def, met, qDone, manual
	end

	local function walkToTrainerIfFar()
		local cfg = getCultCfg()
		local tTag = (cfg and cfg.TAG and cfg.TAG.Trainer) or "CultTrainer"
		local range = (cfg and cfg.TRAINER_RANGE) or 25
		local r = S.hrp()
		for _, tr in ipairs(CollectionService:GetTagged(tTag)) do
			local tp = nodePos(tr)
			if r and tp and Vector3.new(tp.X - r.Position.X, 0, tp.Z - r.Position.Z).Magnitude > (range - 7) then
				S.VUI.setStatus("วิชากาย: เดินไปหาครูฝึกเพื่อเลื่อนขั้น...")
				S.Travel.walkTo(tp + Vector3.new(-4, 0, 0), 5, function() return not S.Cfg.Train end)
			end
			break
		end
	end

	function S.cultPromoteAll()
		local st = S.cultGetState(true)
		if not st or not S.R.CultReq then return 0 end
		local got = 0
		for _, line in ipairs({ "Strength", "Durability", "Agility", "Stamina" }) do
			local _, def, met, qDone = trainProgress(st, line)
			if def and met and qDone then
				walkToTrainerIfFar()
				local ok, res = pcall(function() return S.R.CultReq:InvokeServer("promote", line) end)
				if ok and (res == true or (type(res) == "table" and res.ok)) then
					got = got + 1
					if type(res) == "table" and type(res.state) == "table" then
						cultCache = res.state
						cultCacheAt = tick()
					end
					S.VUI.notify("วิชากาย: เลื่อนขั้นสาย " .. line .. " สำเร็จ!", 3)
				end
			end
		end
		return got
	end

	if S.R.CultEvt and S.R.CultEvt:IsA("RemoteEvent") then
		S.trackConn(S.R.CultEvt.OnClientEvent:Connect(function(kind, data)
			if kind == "state" and type(data) == "table" then
				cultCache = data
				cultCacheAt = tick()
			elseif kind == "punch" and type(data) == "table" then
				if data.by == nil or data.by == lp then
					cultRuntime.punches = cultRuntime.punches + 1
				end
			elseif kind == "brace_begin" then
				cultRuntime.brace = true
				cultRuntime.braceDone = false
				cultRuntime.braceOk = nil
			elseif kind == "ram" and type(data) == "table" and data.who == lp and cultRuntime.brace and S.Cfg.Train and S.R.CultEvt then
				local waitT = math.max(0, (tonumber(data.at) or workspace:GetServerTimeNow()) - workspace:GetServerTimeNow() - getPingHalf())
				task.delay(waitT, function()
					if S.alive and cultRuntime.brace and S.Cfg.Train then
						pcall(function() S.R.CultEvt:FireServer("brace") end)
					end
				end)
			elseif kind == "brace_end" and type(data) == "table" then
				cultRuntime.brace = false
				cultRuntime.braceDone = true
				cultRuntime.braceOk = (data.ok == true and data.fainted ~= true)
			elseif kind == "course" and type(data) == "table" and data.i == 1 then
				cultRuntime.courseDone = false
				cultRuntime.courseOk = nil
			elseif kind == "course_end" then
				cultRuntime.courseDone = true
				cultRuntime.courseOk = true
			end
		end))
	end

	local function setTrainFists(wantOn)
		local c = S.char()
		local h = S.hum()
		if not c or not h or h.Health <= 0 then return not wantOn end
		local cur = (c:GetAttribute("FistsEquipped") == true)
		if cur == wantOn then return true end
		if wantOn then S.unequipTool(); task.wait(0.12) end
		local cc = getCombatCtrl()
		if cc and type(cc.Press) == "function" then
			pcall(cc.Press, "ToggleFists")
		elseif S.R.CombatInput then
			pcall(function() S.R.CombatInput:FireServer("ToggleFists") end)
		end
		local t0 = tick()
		while S.alive and S.Cfg.Train and tick() - t0 < 2.2 do
			c = S.char()
			if c and (c:GetAttribute("FistsEquipped") == true) == wantOn then return true end
			task.wait(0.08)
		end
		c = S.char()
		return c and (c:GetAttribute("FistsEquipped") == true) == wantOn
	end

	local trainVim = nil
	pcall(function() trainVim = game:GetService("VirtualInputManager") end)
	local trainShiftDown = false
	local function setTrainSprint(wantOn)
		if trainShiftDown == wantOn then return end
		trainShiftDown = wantOn
		if type(S.setCharSprint) == "function" then
			pcall(S.setCharSprint, wantOn)
		end
		if trainVim and not UserInputService.TouchEnabled then
			pcall(function() trainVim:SendKeyEvent(wantOn, Enum.KeyCode.LeftShift, false, game) end)
		end
		local h = S.hum()
		if h and wantOn and h.WalkSpeed < 26 then
			h.WalkSpeed = math.max(tonumber(S.Cfg.WalkBoost) or 26, 26)
		end
	end

	local function trainPick(st)
		if st and type(st.quest) == "table" and (tonumber(st.quest.left) or 0) > 5 then
			local cfg = getCultCfg()
			local q = st.quest
			local qd = cfg and cfg.PROMOTE and cfg.PROMOTE[q.line] and cfg.PROMOTE[q.line][q.rank] and cfg.PROMOTE[q.line][q.rank].quest
			local k = qd and ({ punch = "punch", row = "brace", test = "brace", run = "run", course = "course" })[qd.kind]
			if k then return q.line, k, "ภารกิจ: " .. tostring(qd.name or q.line) end
		end
		local lines = {}
		if S.Cfg.TrainStrength then table.insert(lines, "Strength") end
		if S.Cfg.TrainDurability then table.insert(lines, "Durability") end
		if S.Cfg.TrainAgility then table.insert(lines, "Agility") end
		if S.Cfg.TrainStamina then table.insert(lines, "Stamina") end
		if #lines == 0 then
			if S.Cfg.TrainLine and S.Cfg.TrainLine ~= "Auto" then
				lines = { S.Cfg.TrainLine }
			else
				lines = { "Strength", "Durability", "Agility", "Stamina" }
			end
		end
		local bestLine, bestF, bestKind = nil, -1, nil
		for _, ln in ipairs(lines) do
			local frac, def, met, qDone, manual = trainProgress(st, ln)
			if def and not (met and qDone) then
				local kind = nil
				if met and not qDone then
					if S.Cfg.TrainQuest and not (st and st.quest) then kind = "quest" end
				elseif not manual or not met then
					for _, need in ipairs(def.need or {}) do
						local key = need[1]
						local have = tonumber(st.stats and st.stats[key]) or 0
						if have < need[2] and TRAIN_AUTO_STATS[key] then
							kind = ({ punches = "punch", tests = "brace", runDist = "run", trackDist = "run", courses = "course" })[key]
							if key == "trackDist" then
								local courseNeed = 0
								for _, nn in ipairs(def.need) do if nn[1] == "courses" then courseNeed = nn[2] end end
								if (tonumber(st.stats.courses) or 0) < courseNeed and cultRuntime.runLaps >= 2 then
									kind = "course"
									cultRuntime.runLaps = 0
								end
							end
							break
						end
					end
				end
				if kind and frac > bestF then
					bestLine, bestF, bestKind = ln, frac, kind
				end
			end
		end
		if not bestLine then
			if #lines == 1 then
				local ln = lines[1]
				local k = ({ Strength = "punch", Durability = "brace", Agility = "course", Stamina = "run" })[ln]
				return ln, k, ln
			end
			return nil
		end
		return bestLine, bestKind, bestLine .. " " .. math.floor(bestF * 100) .. "%"
	end

	S.ModeFns.Train = function()
		if not S.Cfg.Train then setTrainSprint(false); return end
		local r = S.hrp()
		if not r then return end
		local cfg = getCultCfg()
		local dojoCenter = (cfg and cfg.TRACK and cfg.TRACK.Center) or Vector3.new(225, 14, 940)
		if Vector3.new(r.Position.X - dojoCenter.X, 0, r.Position.Z - dojoCenter.Z).Magnitude > 110 then
			setTrainSprint(false)
			S.Travel.goTo(Vector3.new(dojoCenter.X + 4, dojoCenter.Y + 3, dojoCenter.Z), 10, "โรงฝึกวิชากาย")
			return
		end
		local st = S.cultGetState(true)
		if not st then task.wait(1); return end

		if S.Cfg.TrainPromote and tick() - cultRuntime.lastPromoteTry > 8 then
			cultRuntime.lastPromoteTry = tick()
			S.cultPromoteAll()
			st = S.cultGetState(true) or st
		end

		local fatigue = tonumber(st.fatigue) or tonumber(lp:GetAttribute("CultFatigue")) or 0
		local injury = tonumber(st.injury) or 0
		local recover = tonumber(st.recover) or 0
		if fatigue >= (tonumber(S.Cfg.TrainRestAt) or 60) or recover > 0 or injury >= 60 then
			setTrainSprint(false)
			setTrainFists(false)
			local restTag = (cfg and cfg.TAG and cfg.TAG.Rest) or "CultRestSpot"
			local bestSpot, bestD = nil, math.huge
			for _, spot in ipairs(CollectionService:GetTagged(restTag)) do
				local sp = nodePos(spot)
				if sp and not hasOtherPlayerNear(sp, 4) then
					local d = (sp - r.Position).Magnitude
					if d < bestD then bestD = d; bestSpot = spot end
				end
			end
			if not bestSpot then S.VUI.setStatus("วิชากาย: รอที่พักว่าง..."); task.wait(2); return end
			local sp = nodePos(bestSpot)
			S.Travel.walkTo(sp + Vector3.new(-3, 0, 0), 3.5, function() return not S.Cfg.Train end)
			local pr = bestSpot:FindFirstChildWhichIsA("ProximityPrompt", true)
			if pr and pr.Enabled then Exec.triggerPrompt(pr) end
			local tRest = tick()
			while S.alive and S.Cfg.Train and tick() - tRest < 140 do
				task.wait(1.4)
				local s2 = S.cultGetState(true)
				if not s2 then break end
				local f2 = tonumber(s2.fatigue) or 0
				local i2 = tonumber(s2.injury) or 0
				local r2 = tonumber(s2.recover) or 0
				S.VUI.setStatus(string.format("วิชากาย: พักฟื้น ล้า %d%% บาดเจ็บ %d%%", math.floor(f2), math.floor(i2)))
				if not s2.resting and tick() - tRest > 3 then break end
				if f2 <= (tonumber(S.Cfg.TrainRestTo) or 8) and i2 <= 25 and r2 <= 0 then break end
			end
			local h = S.hum()
			if h then pcall(function() h:Move(Vector3.new(1, 0, 0), false) end); task.wait(0.45); pcall(function() h:Move(Vector3.zero, false) end) end
			return
		end

		local pickLine, kind, label = trainPick(st)
		if not pickLine then
			S.VUI.setStatus("วิชากาย: ฝึกครบเงื่อนไขที่ออโต้ทำได้แล้ว")
			task.wait(3)
			return
		end
		if kind == "quest" and S.R.CultReq then
			local okQ, resQ = pcall(function() return S.R.CultReq:InvokeServer("quest", pickLine) end)
			if okQ and type(resQ) == "table" and type(resQ.state) == "table" then
				cultCache = resQ.state
				cultCacheAt = tick()
			end
			task.wait(0.8)
			return
		end
		if S.Cfg.TrainQuest and not st.quest and S.R.CultReq then
			pcall(function() S.R.CultReq:InvokeServer("quest", pickLine) end)
		end
		S.VUI.setStatus("วิชากาย · " .. tostring(label))

		if kind == "punch" then
			local pTag = (cfg and cfg.TAG and cfg.TAG.Punch) or "CultPunchTarget"
			local bestTgt, bestD = nil, math.huge
			for _, b in ipairs(CollectionService:GetTagged(pTag)) do
				local bp = nodePos(b)
				if bp and not (cultRuntime.skip[b] and cultRuntime.skip[b] > tick()) and not hasOtherPlayerNear(bp, 8) then
					local d = (bp - r.Position).Magnitude
					if d < bestD then bestD = d; bestTgt = b end
				end
			end
			if not bestTgt then S.VUI.setStatus("วิชากาย: เป้าฝึกมีคนใช้"); task.wait(1.5); return end
			local bp = nodePos(bestTgt)
			local away = Vector3.new(r.Position.X - bp.X, 0, r.Position.Z - bp.Z)
			away = away.Magnitude > 0.1 and away.Unit or Vector3.new(-1, 0, 0)
			local stand = Vector3.new(bp.X + away.X * 4.4, r.Position.Y, bp.Z + away.Z * 4.4)
			S.Travel.walkTo(stand, 2.2, function() return not S.Cfg.Train end)
			r = S.hrp()
			if not r or Vector3.new(bp.X - r.Position.X, 0, bp.Z - r.Position.Z).Magnitude > 7.5 then
				cultRuntime.skip[bestTgt] = tick() + 15
				return
			end
			if not setTrainFists(true) then cultRuntime.skip[bestTgt] = tick() + 8; return end
			local cc = getCombatCtrl()
			local p0 = cultRuntime.punches
			local tStart, lastHit, lastCnt = tick(), tick(), p0
			if cc and type(cc.Press) == "function" then
				pcall(cc.Press, "M1")
			elseif S.R.CombatInput then
				pcall(function() S.R.CombatInput:FireServer("M1", nil) end)
			end
			while S.alive and S.Cfg.Train and tick() - tStart < 18 do
				r = S.hrp(); local h = S.hum()
				if not r or not h or h.Health <= 0 then break end
				local want = Vector3.new(bp.X - r.Position.X, 0, bp.Z - r.Position.Z)
				if want.Magnitude > 0.3 then
					r.CFrame = CFrame.lookAt(r.Position, Vector3.new(bp.X, r.Position.Y, bp.Z))
				end
				if cultRuntime.punches > lastCnt then
					lastCnt = cultRuntime.punches
					lastHit = tick()
				elseif tick() - lastHit > 3.2 then
					if cc and type(cc.Release) == "function" and type(cc.Press) == "function" then
						pcall(cc.Release, "M1"); task.wait(0.18); pcall(cc.Press, "M1")
					elseif S.R.CombatInput then
						pcall(function() S.R.CombatInput:FireServer("M1", nil) end)
					end
					if tick() - lastHit > 6.5 then cultRuntime.skip[bestTgt] = tick() + 20; break end
				end
				task.wait(0.12)
			end
			if cc and type(cc.Release) == "function" then pcall(cc.Release, "M1") end
		elseif kind == "brace" then
			setTrainFists(false)
			local bTag = (cfg and cfg.TAG and cfg.TAG.Brace) or "CultBraceStation"
			local bestRam, bestD = nil, math.huge
			for _, b in ipairs(CollectionService:GetTagged(bTag)) do
				local bp = nodePos(b)
				if bp and not (cultRuntime.skip[b] and cultRuntime.skip[b] > tick()) and not hasOtherPlayerNear(bp, 12) then
					local d = (bp - r.Position).Magnitude
					if d < bestD then bestD = d; bestRam = b end
				end
			end
			if not bestRam then S.VUI.setStatus("วิชากาย: ซุงทดสอบมีคนใช้"); task.wait(1.5); return end
			local rp = nodePos(bestRam)
			S.Travel.walkTo(rp + Vector3.new(0, 0, -5), 2.5, function() return not S.Cfg.Train end)
			r = S.hrp()
			if not r or Vector3.new(rp.X - r.Position.X, 0, rp.Z - r.Position.Z).Magnitude > 8 then
				cultRuntime.skip[bestRam] = tick() + 15
				return
			end
			local pr = bestRam:FindFirstChildWhichIsA("ProximityPrompt", true)
			if not pr or not pr.Enabled then cultRuntime.skip[bestRam] = tick() + 15; return end
			cultRuntime.braceDone, cultRuntime.braceOk = false, nil
			Exec.triggerPrompt(pr)
			local tB = tick()
			while S.alive and S.Cfg.Train and not cultRuntime.braceDone and tick() - tB < 30 do
				if not cultRuntime.brace and tick() - tB > 3.5 then break end
				task.wait(0.1)
			end
			if cultRuntime.brace and not cultRuntime.braceDone then cultRuntime.brace = false end
			task.wait(0.5)
		elseif kind == "course" then
			setTrainFists(false)
			local sTag = (cfg and cfg.TAG and cfg.TAG.Start) or "CultCourseStart"
			local cTag = (cfg and cfg.TAG and cfg.TAG.Checkpoint) or "CultCheckpoint"
			local startDrum = CollectionService:GetTagged(sTag)[1]
			local sp = startDrum and nodePos(startDrum)
			local dojoF = workspace:FindFirstChild("CultivationDojo_1800")
			local cps = {}
			for _, cp in ipairs(CollectionService:GetTagged(cTag)) do
				if cp:IsA("BasePart") and (not dojoF or cp:IsDescendantOf(dojoF)) then
					table.insert(cps, { idx = cp:GetAttribute("Index") or tonumber(cp.Name:match("%d+")) or 0, p = cp.Position })
				end
			end
			table.sort(cps, function(a, b) return a.idx < b.idx end)
			if sp and #cps > 0 then
				S.Travel.walkTo(sp + Vector3.new(-3, 0, 0), 4.5, function() return not S.Cfg.Train end)
				local pr = startDrum:FindFirstChildWhichIsA("ProximityPrompt", true)
				if pr and pr.Enabled then
					cultRuntime.courseDone, cultRuntime.courseOk = false, nil
					Exec.triggerPrompt(pr)
					task.wait(0.35)
					for _, cp in ipairs(cps) do
						if not S.Cfg.Train or cultRuntime.courseDone then break end
						setTrainSprint(true)
						S.Travel.walkTo(cp.p, 3.2, function() return not S.Cfg.Train or cultRuntime.courseDone end)
					end
					local tC = tick()
					while S.alive and S.Cfg.Train and not cultRuntime.courseDone and tick() - tC < 3 do task.wait(0.1) end
					setTrainSprint(false)
				end
			end
		else
			-- Run track laps while sprinting (counts toward BOTH Stamina runDist & Agility trackDist)
			setTrainFists(false)
			local dojoF = workspace:FindFirstChild("CultivationDojo_1800")
			local trackF = dojoF and dojoF:FindFirstChild("Track_ลู่วิ่ง")
			local pts = {}
			if trackF then
				for _, p in ipairs(trackF:GetChildren()) do
					if p.Name == "Track" and p:IsA("BasePart") then table.insert(pts, p.Position) end
				end
			end
			if #pts >= 8 then
				table.sort(pts, function(a, b)
					return math.atan2(a.Z - dojoCenter.Z, a.X - dojoCenter.X) < math.atan2(b.Z - dojoCenter.Z, b.X - dojoCenter.X)
				end)
			else
				pts = { Vector3.new(180, 14, 940), Vector3.new(225, 14, 979), Vector3.new(270, 14, 940), Vector3.new(225, 14, 901) }
			end
			local bi, bd = 1, math.huge
			for i, p in ipairs(pts) do
				local dd = Vector3.new(p.X - r.Position.X, 0, p.Z - r.Position.Z).Magnitude
				if dd < bd then bd = dd; bi = i end
			end
			for k = 1, #pts do
				if not S.Cfg.Train then break end
				local pt = pts[((bi + k - 1) % #pts) + 1]
				local stVal = tonumber(lp:GetAttribute("Stamina")) or 100
				if S.Cfg.InfStamina or stVal > 30 then setTrainSprint(true) elseif stVal < 12 then setTrainSprint(false) end
				S.Travel.walkTo(pt, 4.5, function() return not S.Cfg.Train end)
			end
			setTrainSprint(false)
			cultRuntime.runLaps = cultRuntime.runLaps + 1
		end
		task.wait(0.25)
	end

	-- ---------------------------------------------------------------------
	-- 9.10 DAY LOOP (ฟาร์มวนทั้งวัน)
	-- ---------------------------------------------------------------------
	S.ModeFns.DayLoop = function()
		if not S.Cfg.DayLoop then return end
		local clk = Lighting.ClockTime
		local isNight = (clk >= 19 or clk < 5)
		if isNight and S.Cfg.DayGrave then
			if S.ModeFns.GraveOnce() then return end
		end
		if S.Cfg.DayTrap then S.ModeFns.TrapOnce() end
		if S.Cfg.DayEle then
			local ok, res = pcall(function() return S.R.EmInfo and S.R.EmInfo:InvokeServer() end)
			if ok and type(res) == "table" and (res.Active or res.active or res.CanRent or res.canRent or res.Mine) then
				S.ModeFns.ElephantOnce()
			end
		end
		if S.Cfg.DayHerb then S.ModeFns.HerbOnce() end
		task.wait(0.5)
	end

	-- Master Farm Dispatcher
	S.spawnLoop(function()
		task.wait(0.15)
		if S.Cfg.Mine then S.ModeFns.Mine()
		elseif S.Cfg.DayLoop then S.ModeFns.DayLoop()
		elseif S.Cfg.Trap then S.ModeFns.Trap()
		elseif S.Cfg.Herb then S.ModeFns.Herb()
		elseif S.Cfg.Grave then S.ModeFns.Grave()
		elseif S.Cfg.Elephant then S.ModeFns.Elephant()
		elseif S.Cfg.Wood then S.ModeFns.Wood()
		elseif S.Cfg.Sweep then S.ModeFns.Sweep()
		elseif S.Cfg.Rice then S.ModeFns.Rice()
		elseif S.Cfg.Train then S.ModeFns.Train()
		else task.wait(0.25) end
	end)

	-- MineWatch Stuck Recovery Watcher
	local watchLastPos, watchStillSince, lastSwings = nil, tick(), 0
	S.spawnLoop(function()
		task.wait(2)
		if not (S.Cfg.Mine and S.Cfg.MineWatch) then
			watchStillSince = tick()
			return
		end
		local r = S.hrp()
		if not r then return end
		if not watchLastPos or (r.Position - watchLastPos).Magnitude > 2 or mineStats.swings ~= lastSwings then
			watchLastPos = r.Position
			lastSwings = mineStats.swings
			watchStillSince = tick()
		elseif tick() - watchStillSince >= (tonumber(S.Cfg.MineWatchStill) or 15) then
			watchStillSince = tick()
			if S.Cfg.MineWatchReset then
				local h = S.hum(); if h then h.Health = 0 end
			elseif S.Cfg.MineWatchRecover then
				local h = S.hum(); if h then h.Jump = true end
				S.Travel.stop()
			end
		end
	end)
end)()

-- =========================================================================
-- 10. COMBAT, HUNTING (BOAR / CROC / TIGER / PRETA), SPELLS & MEDITATION
-- =========================================================================
;(function()
	local function getMobParts(m, wantHead)
		if not m or not m.Parent or not m:IsDescendantOf(workspace) then return false end
		if Players:GetPlayerFromCharacter(m) then return false end
		local hp = tonumber(m:GetAttribute("HP"))
		if hp == nil then hp = tonumber(m:GetAttribute("Health")) end
		local h = m:FindFirstChildOfClass("Humanoid")
		if (hp ~= nil and hp <= 0) or (h and h.Health <= 0) then return false end
		local r = m:FindFirstChild("BoarRoot")
			or m:FindFirstChild("TigerRoot")
			or m:FindFirstChild("CrocRoot")
			or m:FindFirstChild("DeerRoot")
			or m:FindFirstChild("HumanoidRootPart")
			or m:FindFirstChild("Torso")
			or m:FindFirstChild("UpperTorso")
			or m.PrimaryPart
			or m:FindFirstChildWhichIsA("BasePart", true)
		if not r then return false end
		local aimPart = r
		if wantHead then
			local head = m:FindFirstChild("Head")
			if not head then
				for _, d in ipairs(m:GetDescendants()) do
					if d:IsA("BasePart") and d.Name:lower():find("head", 1, true) then
						head = d
						break
					end
				end
			end
			aimPart = head or r
		end
		return true, r, h, aimPart
	end

	local function getMobList(kinds)
		local out = {}
		local seen = {}
		local map = {
			boar  = { folder = "WildBoarHerds", tag = "WildBoar" },
			tiger = { folder = "ForestTigers",  tag = "ForestTiger" },
			croc  = { folder = "Crocodiles",    tag = "Crocodile" },
			preta = { folder = "PretaBoss",     tag = "PretaBoss" },
		}
		for _, k in ipairs(kinds) do
			local cfg = map[k]
			if cfg then
				local f = workspace:FindFirstChild(cfg.folder)
				if f then
					for _, m in ipairs(f:GetDescendants()) do
						if m:IsA("Model") and not seen[m] then
							local ok, r, h, aim = getMobParts(m, true)
							if ok then seen[m] = true; table.insert(out, { kind = k, m = m, r = r, h = h, aim = aim }) end
						end
					end
				end
				for _, m in ipairs(CollectionService:GetTagged(cfg.tag)) do
					if m:IsA("Model") and not seen[m] then
						local ok, r, h, aim = getMobParts(m, true)
						if ok then seen[m] = true; table.insert(out, { kind = k, m = m, r = r, h = h, aim = aim }) end
					end
				end
			end
		end
		return out
	end

	-- Weapon selector & reload (checks loaded/reserve ammo before picking a gun)
	local function gunHasAmmo(weap)
		local ammoInfo = S.AMMO[weap]
		if not ammoInfo then return true end
		local loaded = tonumber(lp:GetAttribute(ammoInfo[1])) or 0
		local reserve = ammoInfo[2] and (tonumber(lp:GetAttribute(ammoInfo[2])) or 0) or loaded
		return (loaded > 0 or reserve > 0)
	end

	local function pickCombatWeapon()
		local mode = S.Cfg.CrocWeapon or "Auto"
		local guns = { "Revolver", "FlintlockMusket", "SawedOffShotgun", "Bow" }
		local swords = { "TigerRankSword", "Sword" }
		if mode == "Sword" then
			for _, sw in ipairs(swords) do if S.hasTool(sw) then return sw, "sword" end end
		end
		if mode == "Gun" or mode == "Auto" then
			for _, g in ipairs(guns) do
				if S.hasTool(g) and gunHasAmmo(g) then return g, "gun" end
			end
		end
		if mode == "Auto" then
			for _, sw in ipairs(swords) do if S.hasTool(sw) then return sw, "sword" end end
		end
		return nil, nil
	end

	local shootRC = RaycastParams.new()
	shootRC.FilterType = Enum.RaycastFilterType.Exclude
	shootRC.IgnoreWater = true
	local function hasClearShot(fromPos, targetPos, mobModel)
		local c = S.char()
		shootRC.FilterDescendantsInstances = c and { c, mobModel } or { mobModel }
		local res = workspace:Raycast(fromPos, targetPos - fromPos, shootRC)
		if not res or not res.Instance then return true end
		if not res.Instance.CanCollide and res.Instance.Transparency >= 0.85 then return true end
		return false
	end

	local function fireWeaponAt(targetPos, targetModel)
		local r = S.hrp()
		local c = S.char()
		if not r or not c then return end
		local weap, kind = pickCombatWeapon()
		if not weap then return end
		local tool = S.equipBagItem(weap)
		if not tool then return end

		if kind == "gun" then
			local ammoInfo = S.AMMO[weap]
			local loaded = ammoInfo and tonumber(lp:GetAttribute(ammoInfo[1]) or tool:GetAttribute(ammoInfo[1])) or 1
			local reserve = (ammoInfo and ammoInfo[2]) and (tonumber(lp:GetAttribute(ammoInfo[2])) or 0) or loaded
			if loaded <= 0 then
				if S.Cfg.AutoReload and weap ~= "Bow" and reserve > 0 and not c:GetAttribute("RangedReloading") and not c:GetAttribute("GunReloading") then
					if tick() > S.Croc.reloadUntil then
						S.Croc.reloadUntil = tick() + (weap == "FlintlockMusket" and 3.6 or 2.8)
						if weap == "Revolver" and S.R.GunReload then pcall(function() S.R.GunReload:FireServer() end)
						elseif S.R.RangeReload then pcall(function() S.R.RangeReload:FireServer() end) end
					end
				end
				return
			end
			if not hasClearShot(r.Position + Vector3.new(0, 1.5, 0), targetPos, targetModel) then
				return
			end
		end

		if tick() < S.Croc.nextAt then return end
		r.CFrame = CFrame.lookAt(r.Position, Vector3.new(targetPos.X, r.Position.Y, targetPos.Z))
		if kind == "sword" then
			S.Croc.step = (S.Croc.step % 3) + 1
			if weap == "TigerRankSword" and S.R.TigerSword then
				pcall(function() S.R.TigerSword:FireServer("Attack") end)
			elseif S.R.SwordSlash then
				pcall(function() S.R.SwordSlash:FireServer(S.Croc.step) end)
			end
			S.Croc.nextAt = tick() + 0.42
		elseif weap == "Revolver" then
			if S.R.GunFire then pcall(function() S.R.GunFire:FireServer(targetPos) end) end
			S.Croc.nextAt = tick() + 0.55
		elseif weap == "Bow" then
			if S.R.RangeDraw then pcall(function() S.R.RangeDraw:FireServer(true) end) end
			task.wait(0.32)
			r = S.hrp()
			if not r or not S.alive then return end
			local livePos = targetPos
			if targetModel and targetModel.Parent then
				local okM, mr, _, mAim = getMobParts(targetModel, true)
				if okM and (mAim or mr) then livePos = (mAim or mr).Position end
			end
			local d = (livePos - r.Position).Magnitude
			local aimPt = livePos + Vector3.new(0, 0.5 * 40 * (d / 190) ^ 2, 0)
			if S.R.RangeFire then pcall(function() S.R.RangeFire:FireServer(aimPt) end) end
			S.Croc.nextAt = tick() + 0.45
		else
			if S.R.RangeFire then pcall(function() S.R.RangeFire:FireServer(targetPos) end) end
			S.Croc.nextAt = tick() + (weap == "FlintlockMusket" and 0.7 or 0.4)
		end
	end
	S.Combat = { pickWeapon = pickCombatWeapon, fireAt = fireWeaponAt, getMobParts = getMobParts, hasClearShot = hasClearShot }

	-- Tiger Spawn Alert Watcher
	S.spawnLoop(function()
		task.wait(2.5)
		if not S.Cfg.TigerWatch then return end
		local tigers = getMobList({ "tiger" })
		for _, t in ipairs(tigers) do
			if not S.State.tigerSeen[t.m] then
				S.State.tigerSeen[t.m] = true
				local d = S.hrp() and math.floor((t.r.Position - S.hrp().Position).Magnitude) or 0
				S.VUI.notify("พบเสือ! (ห่าง " .. d .. " studs)", 4)
			end
		end
		for m in pairs(S.State.tigerSeen) do
			if not m.Parent then S.State.tigerSeen[m] = nil end
		end
	end)

	-- Auto Struggle when Croc grabs / Preta grabs
	local pretaGrabbed = false
	local pretaEv = S.rem("PretaBoss", "Remotes", "Event")
	if pretaEv and pretaEv:IsA("RemoteEvent") then
		S.trackConn(pretaEv.OnClientEvent:Connect(function(kind)
			if kind == "Grabbed" then pretaGrabbed = true
			elseif kind == "Released" then pretaGrabbed = false end
		end))
	end
	S.spawnLoop(function()
		task.wait(0.22)
		local c = S.char()
		if not c then pretaGrabbed = false; return end
		if S.Cfg.CrocBreak and (pretaGrabbed or c:GetAttribute("CrocGrabbed") or c:GetAttribute("Grabbed")) then
			if S.R.SwordSlash then pcall(function() S.R.SwordSlash:FireServer(1) end) end
			if S.R.PretaStruggle then pcall(function() S.R.PretaStruggle:FireServer() end) end
		end
	end)

	-- Main Hunting Loop (Boar / Tiger / Croc / Preta)
	S.spawnLoop(function()
		task.wait(0.12)
		if not (S.Cfg.HuntBoar or S.Cfg.HuntTiger or S.Cfg.CrocFight or S.Cfg.HuntPreta) then return end
		local r, h = S.hrp(), S.hum()
		if not r or not h or h.Health <= 0 then return end

		if (h.Health / math.max(h.MaxHealth, 1)) * 100 <= (tonumber(S.Cfg.CrocFleeHp) or 45) then
			if S.Cfg.CrocMove then
				S.VUI.setStatus("ล่าสัตว์: เลือดต่ำ ถอยพัก...")
				local safePos = r.Position + Vector3.new(0, 0, 50)
				h:MoveTo(safePos)
			end
			return
		end

		local kinds = {}
		if S.Cfg.HuntTiger then table.insert(kinds, "tiger") end
		if S.Cfg.HuntBoar then table.insert(kinds, "boar") end
		if S.Cfg.CrocFight then table.insert(kinds, "croc") end
		if S.Cfg.HuntPreta then
			local clk = Lighting.ClockTime
			if clk >= 19 or clk < 5 then table.insert(kinds, "preta") end
		end
		if #kinds == 0 then return end

		local mobs = getMobList(kinds)
		local maxR = math.max(tonumber(S.Cfg.CrocRadius) or 60, 350)
		local best, bestD = nil, math.huge
		for _, item in ipairs(mobs) do
			if item.kind == "preta" then
				local dmg = S.State.pretaDmg[item.m] or tonumber(item.m:GetAttribute("MyDamage")) or 0
				if dmg < 500 then
					local d = (item.r.Position - r.Position).Magnitude
					if d < bestD then bestD = d; best = item end
				end
			else
				local d = (item.r.Position - r.Position).Magnitude
				if d <= maxR and d < bestD then bestD = d; best = item end
			end
		end
		if not best then
			S.VUI.setStatus("ล่าสัตว์: กำลังหาเป้าหมาย...")
			return
		end

		local targetPart = best.aim or best.r
		local targetPos = targetPart.Position
		local dist = (targetPos - r.Position).Magnitude
		local weap, kind = pickCombatWeapon()
		if not weap then
			S.VUI.setStatus("ล่าสัตว์: ไม่มีอาวุธหรือกระสุนหมด")
			return
		end
		local maxGunRange = (weap == "SawedOffShotgun") and 52 or 120
		local idealDist = (kind == "sword") and 5.5 or ((weap == "SawedOffShotgun") and 28 or 45)
		if best.kind == "preta" then idealDist = 90 end

		if S.Cfg.CrocMove and not h.SeatPart then
			if kind == "sword" then
				if dist > 7.5 then
					h:MoveTo(targetPos)
				end
			else
				if dist > maxGunRange then
					h:MoveTo(targetPos + (r.Position - targetPos).Unit * idealDist)
				elseif dist < 14 then
					h:MoveTo(targetPos + (r.Position - targetPos).Unit * 24)
				end
			end
		end
		S.VUI.setStatus("กำลังล่า: " .. best.kind .. string.format(" (%.0f m)", dist))
		if kind == "sword" and dist <= 9.2 then
			fireWeaponAt(targetPos, best.m)
		elseif kind == "gun" and dist <= (weap == "SawedOffShotgun" and 60 or 300) then
			fireWeaponAt(targetPos, best.m)
		end
	end)

	-- ---------------------------------------------------------------------
	-- Auto Spell Chain & InvisKeep & AutoMeditation & AutoSpellTrain (VEXORA_VX ThaiBag "cast" parity)
	-- ---------------------------------------------------------------------
	local spellBar = {}
	if S.R.BagSync and S.R.BagSync:IsA("RemoteEvent") then
		S.trackConn(S.R.BagSync.OnClientEvent:Connect(function(payload)
			if type(payload) == "table" and type(payload.spells) == "table" then
				spellBar = payload.spells
			end
		end))
	end
	local function castSpellById(sid)
		if not S.R.BagAct then return false end
		for slot = 1, 3 do
			local cur = spellBar[slot] or spellBar[tostring(slot)]
			local cid = type(cur) == "table" and tostring(cur.id or "") or tostring(cur or "")
			if cid == sid then
				pcall(function() S.R.BagAct:FireServer("cast", slot) end)
				return true
			end
		end
		local idx, slot = S.bagFind(sid)
		if idx and slot then
			pcall(function() S.R.BagAct:FireServer("spellequip", idx, nil, sid) end)
			task.wait(0.12)
			pcall(function() S.R.BagAct:FireServer("cast", 1) end)
			return true
		end
		return false
	end

	local CHAIN_SLOTS = {
		"spell_kongkraphan", "spell_khwaithanu", "spell_haste",
		"spell_salaiakom", "spell_wato", "spell_mahaut", "spell_zombiesummon",
	}
	S.spawnLoop(function()
		task.wait(0.8)
		local c = S.char()
		if not c then return end
		if c:GetAttribute("SpellPose") or c:GetAttribute("CastingSpell") then return end
		if S.Cfg.InvisKeep and not c:GetAttribute("Invisible") then
			if castSpellById("spell_invis") then task.wait(1.5) end
		end
		if S.Cfg.SpellChain then
			for _, sid in ipairs(CHAIN_SLOTS) do
				if not S.Cfg.SpellChain then break end
				if castSpellById(sid) then
					task.wait(1.2)
				end
			end
		end
	end)

	S.spawnLoop(function()
		task.wait(1.5)
		if not S.Cfg.AutoMeditate or S.mode then return end
		local c = S.char()
		if not c or c:GetAttribute("TempleMeditating") or c:GetAttribute("Meditating") then return end
		local zPos = (S.Cfg.MeditateZone == "lv1") and Vector3.new(-1173, 216, -1026) or Vector3.new(1374, 106, -401)
		local r = S.hrp()
		if not r then return end
		if (r.Position - zPos).Magnitude > 14 then
			S.VUI.setStatus("เดินทางไปแดนสมาธิ...")
			S.Travel.goTo(zPos, 8, "แดนสมาธิ")
			return
		end
		S.VUI.setStatus("กำลังนั่งสมาธิเพิ่มความชำนาญ...")
		if S.R.MysterySit then pcall(function() S.R.MysterySit:FireServer("Sit") end)
		elseif S.R.TempleSit then pcall(function() S.R.TempleSit:FireServer("Sit") end) end
	end)

	-- SpellTeacher Minigame Auto Solver (Stage 1 Ring + Stage 2 Pointer)
	if S.R.SpellTrainUpd and S.R.SpellTrainUpd:IsA("RemoteEvent") then
		S.trackConn(S.R.SpellTrainUpd.OnClientEvent:Connect(function(data)
			if not S.Cfg.AutoTrain or type(data) ~= "table" then return end
			if data.k == "Round" and data.token and S.R.SpellTrainIn then
				local tok = data.token
				task.spawn(function()
					if data.stage == 1 then
						task.wait(math.max(0.05, (tonumber(data.duration) or 1) - 0.02))
						if S.alive and S.Cfg.AutoTrain then
							pcall(function() S.R.SpellTrainIn:FireServer({ k = "Tap", token = tok }) end)
						end
					else
						local period = tonumber(data.period) or 1
						local center = tonumber(data.center) or 0.5
						local zone = tonumber(data.zone) or 0.25
						local t0 = os.clock()
						while S.alive and S.Cfg.AutoTrain and os.clock() - t0 < 8 do
							local ph = ((os.clock() - t0) / period) % 2
							local pos = ph < 1 and ph or (2 - ph)
							if math.abs(pos - center) <= zone * 0.35 then
								pcall(function() S.R.SpellTrainIn:FireServer({ k = "Tap", token = tok }) end)
								break
							end
							RunService.RenderStepped:Wait()
						end
					end
				end)
			end
		end))
	end
end)()

-- =========================================================================
-- 11. AIMBOT FOV (Revolver + Ranged + Bow Ballistics + Non-Stacking Hook)
-- =========================================================================
;(function()
	local reg = _G.__KIGAK_AIM_REG or {}
	_G.__KIGAK_AIM_REG = reg
	reg.cfg = S.Cfg
	reg.alive = true
	S.Aim = reg

	local MOB_FOLDERS = { "WildBoarHerds", "ForestTigers", "Crocodiles", "ForestDeerHerd", "DeerForest", "PretaBoss", "BoneKing", "Jaradee", "GraveZombies" }
	local MOB_TAGS = { "WildBoar", "ForestTiger", "Crocodile", "PretaBoss", "GraveGhost", "WereTiger", "BoneKing", "JaradeeBoss", "Jaradee" }

	local wallRC = RaycastParams.new()
	wallRC.FilterType = Enum.RaycastFilterType.Exclude
	wallRC.IgnoreWater = true

	local function canSee(origin, targetPart, targetModel)
		if not (reg.cfg and reg.cfg.AimVis) then return true end
		local exc = {}
		if lp.Character then table.insert(exc, lp.Character) end
		if targetModel then table.insert(exc, targetModel) end
		local cam = workspace.CurrentCamera
		if cam then table.insert(exc, cam) end
		for _, fxName in ipairs({ "RevolverFX", "RangedFX", "ArrowFX" }) do
			local fx = workspace:FindFirstChild(fxName)
			if fx then table.insert(exc, fx) end
		end
		for _, hModel in ipairs(CollectionService:GetTagged("RideableHorse")) do
			table.insert(exc, hModel)
		end
		for _ = 1, 8 do
			wallRC.FilterDescendantsInstances = exc
			local dir = targetPart.Position - origin
			local res = workspace:Raycast(origin, dir, wallRC)
			if not res or not res.Instance then return true end
			if res.Instance.Name:lower():find("needle", 1, true)
				or not res.Instance.CanCollide
				or res.Instance.Transparency >= 0.7 then
				table.insert(exc, res.Instance)
			else
				return false
			end
		end
		return true
	end

	local function holdingGun()
		local c = S.char()
		local tool = c and c:FindFirstChildOfClass("Tool")
		if not tool then return nil end
		if S.GUNS[tool.Name] then return tool end
		return nil
	end

	local activeTouchInputs = {}
	local touchHoldUntil = 0
	local function isGameUiControl(pos)
		local pg = lp:FindFirstChildOfClass("PlayerGui")
		local hui = Exec.gethui()
		if hui then
			local sm = hui:FindFirstChild("KigakSMenu")
			if sm and sm.Enabled then
				for _, gui in ipairs(hui:GetGuiObjectsAtPosition(pos.X, pos.Y)) do
					if gui:IsDescendantOf(sm) and gui.Visible then return true end
				end
			end
		end
		if pg then
			for _, gName in ipairs({ "TouchGui", "MobileRunGui" }) do
				local g = pg:FindFirstChild(gName)
				if g and g.Enabled then
					for _, gui in ipairs(pg:GetGuiObjectsAtPosition(pos.X, pos.Y)) do
						if gui:IsDescendantOf(g) and gui:IsA("GuiObject") and gui.Visible then return true end
					end
				end
			end
		end
		return false
	end
	S.trackConn(UserInputService.TouchStarted:Connect(function(inp, gp)
		if inp and inp.Position and not isGameUiControl(inp.Position) then
			activeTouchInputs[inp] = true
			touchHoldUntil = tick() + 0.45
		end
	end))
	S.trackConn(UserInputService.TouchEnded:Connect(function(inp)
		if inp then
			if activeTouchInputs[inp] then
				touchHoldUntil = tick() + 0.35
			end
			activeTouchInputs[inp] = nil
		end
	end))

	local function getAimRefPos(cam)
		local vp = cam.ViewportSize
		if not UserInputService.TouchEnabled and UserInputService.MouseEnabled
			and UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
			local c = S.char()
			local isAimingPose = c and (c:GetAttribute("GunAiming") == true or c:GetAttribute("RangedAiming") == true)
			if not isAimingPose and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
				return UserInputService:GetMouseLocation()
			end
		end
		return Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	end

	local function isAimTriggered()
		local cfg = reg.cfg
		if not cfg or not cfg.AimOn then return false end
		local tool = holdingGun()
		if not tool then return false end
		if cfg.AimWhen == "Always" then return true end
		if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
			or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
			return true
		end
		local c = S.char()
		if c and (c:GetAttribute("GunAiming") == true or c:GetAttribute("RangedAiming") == true or c:GetAttribute("BowDrawStart") ~= nil) then
			return true
		end
		if UserInputService.TouchEnabled then
			if next(activeTouchInputs) ~= nil or tick() < touchHoldUntil then
				return true
			end
		end
		return false
	end

	local function resolveAimPart(m, wantPart, isMob)
		if isMob then
			local hp = tonumber(m:GetAttribute("HP"))
			if hp == nil then hp = tonumber(m:GetAttribute("Health")) end
			local h = m:FindFirstChildOfClass("Humanoid")
			if (hp ~= nil and hp <= 0) or (h and h.Health <= 0) then return nil end
			local root = m:FindFirstChild("BoarRoot")
				or m:FindFirstChild("TigerRoot")
				or m:FindFirstChild("CrocRoot")
				or m:FindFirstChild("DeerRoot")
				or m:FindFirstChild("HumanoidRootPart")
				or m:FindFirstChild("Torso")
				or m:FindFirstChild("UpperTorso")
				or m.PrimaryPart
				or m:FindFirstChildWhichIsA("BasePart", true)
			if not root then return nil end
			if wantPart == "Head" then
				local head = m:FindFirstChild("Head")
				if not head then
					for _, d in ipairs(m:GetDescendants()) do
						if d:IsA("BasePart") and d.Name:lower():find("head", 1, true) then
							head = d
							break
						end
					end
				end
				return head or root
			end
			return root
		else
			local h = m:FindFirstChildOfClass("Humanoid")
			local root = m:FindFirstChild("HumanoidRootPart") or m:FindFirstChild("UpperTorso") or m:FindFirstChild("Torso") or m.PrimaryPart
			if not h or h.Health <= 0 or not root then return nil end
			return m:FindFirstChild(wantPart) or root
		end
	end

	local function getBestTarget()
		local cfg = reg.cfg
		if not cfg or not cfg.AimOn then return nil, nil end
		local cam = workspace.CurrentCamera
		if not cam then return nil, nil end
		local center = getAimRefPos(cam)
		local fovRad = tonumber(cfg.AimFov) or 150
		local maxDist = tonumber(cfg.AimDist) or 200
		local wantPart = (cfg.AimPart == "HumanoidRootPart") and "HumanoidRootPart" or "Head"
		local who = cfg.AimWho or "Animals"
		local wantPlayers = (who == "Players" or who == "All")
		local wantAnimals = (who == "Animals" or who == "All")

		local bestPart, bestPos, bestFov = nil, nil, math.huge
		local seen = {}
		local function checkModel(m, isMob)
			if not m or seen[m] or m == lp.Character or not m:IsDescendantOf(workspace) then return end
			seen[m] = true
			if isMob and Players:GetPlayerFromCharacter(m) then return end
			local part = resolveAimPart(m, wantPart, isMob)
			if not part then return end
			local d = (part.Position - cam.CFrame.Position).Magnitude
			if d > maxDist then return end
			local sp, onScr = cam:WorldToViewportPoint(part.Position)
			if not onScr or sp.Z <= 0 then return end
			local sd = (Vector2.new(sp.X, sp.Y) - center).Magnitude
			if sd <= fovRad and sd < bestFov and canSee(cam.CFrame.Position, part, m) then
				bestFov = sd
				bestPart = part
				bestPos = part.Position
			end
		end

		if wantPlayers then
			for _, pl in ipairs(Players:GetPlayers()) do
				if pl ~= lp and pl.Character then checkModel(pl.Character, false) end
			end
		end
		if wantAnimals then
			for _, fn in ipairs(MOB_FOLDERS) do
				local f = workspace:FindFirstChild(fn)
				if f then
					for _, m in ipairs(f:GetChildren()) do
						if m:IsA("Model") then checkModel(m, true) end
					end
					for _, m in ipairs(f:GetDescendants()) do
						if m:IsA("Model") and not seen[m] and (m:FindFirstChild("BoarRoot") or m:FindFirstChild("TigerRoot") or m:FindFirstChild("CrocRoot") or m:FindFirstChildOfClass("Humanoid")) then
							checkModel(m, true)
						end
					end
				end
			end
			for _, tag in ipairs(MOB_TAGS) do
				for _, m in ipairs(CollectionService:GetTagged(tag)) do
					if m:IsA("Model") then checkModel(m, true) end
				end
			end
		end
		return bestPart, bestPos
	end
	reg.getBest = getBestTarget

	-- Visual FOV Circle (Drawing primary + ScreenGui fallback)
	local fovDraw = Exec.newDrawing("Circle")
	if fovDraw then
		pcall(function()
			fovDraw.Thickness = 1.5
			fovDraw.NumSides = 64
			fovDraw.Color = Color3.fromHex("#CB80FF")
			fovDraw.Filled = false
			fovDraw.Transparency = 0.85
			fovDraw.Visible = false
		end)
	end
	local fovGui = Instance.new("ScreenGui")
	fovGui.Name = "KigakFovOverlay"
	fovGui.ResetOnSpawn = false
	fovGui.IgnoreGuiInset = true
	fovGui.DisplayOrder = 95
	fovGui.Parent = Exec.getUiParent()
	local fovFrame = Instance.new("Frame", fovGui)
	fovFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	fovFrame.Position = UDim2.fromScale(0.5, 0.5)
	fovFrame.BackgroundTransparency = 1
	fovFrame.Visible = false
	Instance.new("UICorner", fovFrame).CornerRadius = UDim.new(1, 0)
	local fovStroke = Instance.new("UIStroke", fovFrame)
	fovStroke.Color = Color3.fromHex("#CB80FF")
	fovStroke.Thickness = 1.5
	fovStroke.Transparency = 0.25

	table.insert(S.cleanup, function()
		reg.alive = false
		if fovDraw then pcall(function() fovDraw:Remove() end) end
		if fovGui then pcall(function() fovGui:Destroy() end) end
	end)

	-- Lazy-installed, zero-reentrancy __namecall hook (cached target updated on RenderStepped so mobile FireServer never stalls)
	local cachedFireRems, cachedDrownRems = {}, {}
	local function rebuildNamecallCaches()
		table.clear(cachedFireRems)
		table.clear(cachedDrownRems)
		for _, rootName in ipairs({ "RevolverGun", "RangedWeapons" }) do
			local f = ReplicatedStorage:FindFirstChild(rootName)
			if f then
				for _, d in ipairs(f:GetDescendants()) do
					if d:IsA("RemoteEvent") and d.Name == "Fire" then cachedFireRems[d] = true end
				end
			end
		end
		for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
			if d:IsA("RemoteEvent") and d.Name == "DrownDamage" then cachedDrownRems[d] = true end
		end
	end
	rebuildNamecallCaches()
	reg.cachedPart = nil
	reg.cachedPos = nil
	reg.cachedAt = 0

	reg.onNamecall = function(oldNC, self, method, ...)
		local cfg = reg.cfg
		if not reg.alive or not cfg or (not cfg.AimOn and not cfg.FishBoat) or method ~= "FireServer" then
			return oldNC(self, ...)
		end
		if cachedDrownRems[self] and (cfg.FishBoat or cfg.BoatWarp) then
			return nil
		end
		if cachedFireRems[self] and cfg.AimOn then
			local isOurCall = false
			if Exec.checkcaller then
				local okC, cc = pcall(Exec.checkcaller)
				if okC and cc == true then isOurCall = true end
			end
			if not isOurCall then
				local part = reg.cachedPart
				local pos = (part and part.Parent) and part.Position or reg.cachedPos
				if not pos or tick() - (reg.cachedAt or 0) > 0.35 then
					local okB, bPart, bPos = pcall(reg.getBest)
					if okB and bPart and bPos then
						part, pos = bPart, bPos
					else
						part, pos = nil, nil
					end
				end
				if part and pos then
					local args = { ... }
					local c = lp and lp.Character
					local t = c and c:FindFirstChildOfClass("Tool")
					if t and t.Name == "Bow" and S.hrp() then
						local dist = (pos - S.hrp().Position).Magnitude
						pos = pos + Vector3.new(0, 0.5 * 40 * (dist / 190) ^ 2, 0)
					end
					args[1] = pos
					return oldNC(self, table.unpack(args))
				elseif cfg.AimGuard then
					return nil
				end
			end
		end
		return oldNC(self, ...)
	end

	function reg.ensureHook()
		if reg.hooked then return end
		if Exec.hookmetamethod and Exec.getnamecallmethod then
			reg.hooked = true
			pcall(function()
				local oldNC
				oldNC = Exec.hookmetamethod(game, "__namecall", function(self, ...)
					local method = Exec.getnamecallmethod()
					if type(reg.onNamecall) == "function" then
						return reg.onNamecall(oldNC, self, method, ...)
					end
					return oldNC(self, ...)
				end)
			end)
		end
	end

	S.trackConn(RunService.RenderStepped:Connect(function()
		if not S.alive then return end
		local cfg = S.Cfg
		if (cfg.AimOn or cfg.FishBoat) and not reg.hooked then
			reg.ensureHook()
		end
		local show = cfg.AimOn and cfg.AimCircle
		local r = tonumber(cfg.AimFov) or 150
		local cam = workspace.CurrentCamera
		local refPos = cam and getAimRefPos(cam) or Vector2.zero
		if fovDraw then
			pcall(function()
				fovDraw.Visible = show
				if show and cam then
					fovDraw.Position = refPos
					fovDraw.Radius = r
				end
			end)
			fovFrame.Visible = false
		else
			fovFrame.Visible = show
			if show then
				fovFrame.Position = UDim2.fromOffset(refPos.X, refPos.Y)
				fovFrame.Size = UDim2.fromOffset(r * 2, r * 2)
			end
		end

		if cfg.AimOn and cam then
			local bPart, bPos = getBestTarget()
			reg.cachedPart = bPart
			reg.cachedPos = bPos
			reg.cachedAt = tick()
			if isAimTriggered() and bPart and bPos then
				local sm = tonumber(cfg.AimSmooth) or 0
				local alpha = sm <= 0 and 1 or math.clamp(1 - (sm / 100), 0.06, 1)
				local lockPos = bPos
				local c = S.char()
				local tool = c and c:FindFirstChildOfClass("Tool")
				if tool and tool.Name == "Bow" then
					local dist = (lockPos - cam.CFrame.Position).Magnitude
					lockPos = lockPos + Vector3.new(0, 0.5 * 40 * (dist / 190) ^ 2, 0)
				end
				cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, lockPos), alpha)
			end
		else
			reg.cachedPart = nil
			reg.cachedPos = nil
		end
	end))
end)()

-- =========================================================================
-- 12. ESP ENGINE (VXSuwanaESP - Players, Mobs, Ores, Herbs, Pines, NPCs)
-- =========================================================================
;(function()
	local hui = Exec.gethui()
	local old = hui and hui:FindFirstChild("VXSuwanaESP")
	if old then pcall(function() old:Destroy() end) end

	local espFolder = Instance.new("Folder")
	espFolder.Name = "VXSuwanaESP"
	espFolder.Parent = hui
	S.espFolder = espFolder

	local entries = {}
	local function addOrUpdate(key, adornee, text, col)
		local rec = entries[key]
		if not rec or not rec.bb.Parent then
			local bb = Instance.new("BillboardGui")
			bb.Name = tostring(key)
			bb.Adornee = adornee
			bb.Size = UDim2.fromOffset(140, 32)
			bb.StudsOffset = Vector3.new(0, 2.5, 0)
			bb.AlwaysOnTop = true
			bb.LightInfluence = 0
			bb.Parent = espFolder
			local lbl = Instance.new("TextLabel", bb)
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.BuilderSansBold
			lbl.TextSize = 12
			lbl.TextStrokeTransparency = 0.25
			rec = { bb = bb, lbl = lbl }
			entries[key] = rec
		end
		rec.bb.Adornee = adornee
		rec.lbl.Text = text
		rec.lbl.TextColor3 = col
		rec.seen = true
	end

	S.spawnLoop(function()
		task.wait(0.45)
		local r = S.hrp()
		if not r then return end
		for _, rec in pairs(entries) do rec.seen = false end
		local maxD = tonumber(S.Cfg.ESPDist) or 400
		local pDist = tonumber(S.Cfg.ESPPlayerDist) or 1500

		-- Players
		if S.Cfg.ESPPlayer then
			for _, pl in ipairs(Players:GetPlayers()) do
				if pl ~= lp and pl.Character then
					local pr = pl.Character:FindFirstChild("HumanoidRootPart")
					local h = pl.Character:FindFirstChildOfClass("Humanoid")
					if pr and h and h.Health > 0 then
						local d = (pr.Position - r.Position).Magnitude
						if d <= pDist then
							addOrUpdate("PL_" .. pl.UserId, pr, string.format("%s [%dm]", pl.DisplayName, math.floor(d)), Color3.fromHex("#CB80FF"))
						end
					end
				end
			end
		end

		-- Mobs (Boar / Croc / Tiger / Preta)
		local mobChecks = {
			{ cfg = S.Cfg.ESPHunt,  folder = "WildBoarHerds", tag = "WildBoar",    name = "หมูป่า",  col = Color3.fromRGB(255, 190, 95) },
			{ cfg = S.Cfg.ESPCroc,  folder = "Crocodiles",    tag = "Crocodile",   name = "จระเข้", col = Color3.fromRGB(110, 230, 140) },
			{ cfg = S.Cfg.ESPTiger, folder = "ForestTigers",  tag = "ForestTiger", name = "เสือ",    col = Color3.fromRGB(255, 120, 75) },
			{ cfg = S.Cfg.ESPBoss,  folder = "PretaBoss",     tag = "PretaBoss",   name = "ผีเปรต", col = Color3.fromRGB(255, 70, 120) },
		}
		for _, mc in ipairs(mobChecks) do
			if mc.cfg then
				local seen = {}
				local f = workspace:FindFirstChild(mc.folder)
				if f then
					for _, m in ipairs(f:GetDescendants()) do if m:IsA("Model") then seen[m] = true end end
				end
				for _, m in ipairs(CollectionService:GetTagged(mc.tag)) do if m:IsA("Model") then seen[m] = true end end
				for m in pairs(seen) do
					local pr = m:FindFirstChild("BoarRoot") or m:FindFirstChild("TigerRoot") or m:FindFirstChild("CrocRoot")
						or m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
					local hp = tonumber(m:GetAttribute("HP"))
					if hp == nil then hp = tonumber(m:GetAttribute("Health")) end
					local h = m:FindFirstChildOfClass("Humanoid")
					local isAlive = not ((hp ~= nil and hp <= 0) or (h and h.Health <= 0))
					if pr and isAlive then
						local d = (pr.Position - r.Position).Magnitude
						if d <= math.max(maxD, 1000) then
							addOrUpdate("MOB_" .. m:GetDebugId(), pr, string.format("%s [%dm]", mc.name, math.floor(d)), mc.col)
						end
					end
				end
			end
		end

		-- Ores (Exact MiningClient tag "MiningOre")
		if S.Cfg.ESPOre then
			for _, tag in ipairs({ "MiningOre", "OreNode", "MiningNode", "RedCliffOre" }) do
				for _, node in ipairs(CollectionService:GetTagged(tag)) do
					if node:IsDescendantOf(workspace) then
						local hp = tonumber(node:GetAttribute("HP") or node:GetAttribute("Health"))
						if not hp or hp > 0 then
							local part = node:IsA("BasePart") and node or node:FindFirstChildWhichIsA("BasePart")
							if part then
								local d = (part.Position - r.Position).Magnitude
								if d <= maxD then
									local oid = tostring(node:GetAttribute("OreId") or node.Name)
									addOrUpdate("ORE_" .. node:GetDebugId(), part, string.format("%s [%dm]", oid, math.floor(d)), Color3.fromRGB(115, 220, 255))
								end
							end
						end
					end
				end
			end
		end

		-- Pines
		if S.Cfg.ESPTree then
			for _, tr in ipairs(CollectionService:GetTagged("PineTree")) do
				local part = tr:IsA("BasePart") and tr or tr:FindFirstChildWhichIsA("BasePart")
				if part and (part.Position - r.Position).Magnitude <= maxD then
					addOrUpdate("TREE_" .. tr:GetDebugId(), part, string.format("ต้นสน [%dm]", math.floor((part.Position - r.Position).Magnitude)), Color3.fromRGB(140, 235, 130))
				end
			end
		end

		-- Herbs (Exact ForagingClient tag "ForagePlant")
		if S.Cfg.ESPHerb then
			for _, node in ipairs(CollectionService:GetTagged("ForagePlant")) do
				if node:IsDescendantOf(workspace) then
					local dsc = node:FindFirstChildWhichIsA("ProximityPrompt", true)
					if dsc and dsc.Enabled then
						local part = node:IsA("BasePart") and node or node:FindFirstChildWhichIsA("BasePart")
						if part then
							local d = (part.Position - r.Position).Magnitude
							if d <= maxD then
								addOrUpdate("HERB_" .. node:GetDebugId(), part, string.format("%s [%dm]", dsc.ObjectText ~= "" and dsc.ObjectText or node.Name, math.floor(d)), Color3.fromRGB(180, 255, 140))
							end
						end
					end
				end
			end
		end

		-- NPCs
		if S.Cfg.ESPNpc then
			for _, item in ipairs(S.POI_Groups[3].items) do
				local d = (item.pos - r.Position).Magnitude
				if d <= math.max(maxD, 1500) then
					-- Create small anchor if needed or attach when close
				end
			end
			for _, pr in ipairs(workspace:GetDescendants()) do
				if pr:IsA("ProximityPrompt") and pr.Parent and pr.Parent:IsA("BasePart") and (pr.Name:find("Shop") or pr.Name:find("Buyer") or pr.Name:find("Dealer")) then
					local d = (pr.Parent.Position - r.Position).Magnitude
					if d <= math.max(maxD, 1000) then
						addOrUpdate("NPC_" .. pr:GetDebugId(), pr.Parent, string.format("%s [%dm]", pr.ObjectText ~= "" and pr.ObjectText or pr.ActionText, math.floor(d)), Color3.fromRGB(255, 225, 130))
					end
				end
			end
		end

		for k, rec in pairs(entries) do
			if not rec.seen then
				pcall(function() rec.bb:Destroy() end)
				entries[k] = nil
			end
		end
	end)
end)()

-- =========================================================================
-- 13. QoL, WORLD, VISUALS, ADMIN HOP, ANTI-AFK, HORSE SKIN, MOVEMENT
-- =========================================================================
;(function()
	local QoL = {}
	S.QoL = QoL

	local origAmbient = Lighting.Ambient
	local origBright = Lighting.Brightness
	local origOutdoor = Lighting.OutdoorAmbient
	local origClock = Lighting.ClockTime
	local origShadows = Lighting.GlobalShadows
	local origExposure = Lighting.ExposureCompensation
	local origShiftTop = Lighting.ColorShift_Top
	local origFogEnd = Lighting.FogEnd
	local origZoomMax = lp.CameraMaxZoomDistance
	local origAtmos = nil
	local origPostFx = {}
	local fbWasOn = false

	local function captureOrigFullbright()
		origAmbient = Lighting.Ambient
		origBright = Lighting.Brightness
		origOutdoor = Lighting.OutdoorAmbient
		origClock = Lighting.ClockTime
		origShadows = Lighting.GlobalShadows
		origExposure = Lighting.ExposureCompensation
		origShiftTop = Lighting.ColorShift_Top
		origFogEnd = Lighting.FogEnd
		local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
		if atmo then
			origAtmos = { ref = atmo, Density = atmo.Density, Haze = atmo.Haze, Glare = atmo.Glare }
		end
		table.clear(origPostFx)
		for _, fxName in ipairs({ "NightGrade", "WeatherGrade", "CaveGrade" }) do
			local fx = Lighting:FindFirstChild(fxName)
			if fx and fx:IsA("PostEffect") then
				origPostFx[fx] = fx.Enabled
			end
		end
	end

	local function restoreFullbright()
		Lighting.Ambient = origAmbient
		Lighting.OutdoorAmbient = origOutdoor
		Lighting.Brightness = origBright
		Lighting.ClockTime = origClock
		Lighting.GlobalShadows = origShadows
		Lighting.ExposureCompensation = origExposure
		Lighting.ColorShift_Top = origShiftTop
		Lighting.FogEnd = origFogEnd
		if origAtmos and origAtmos.ref and origAtmos.ref.Parent then
			pcall(function()
				origAtmos.ref.Density = origAtmos.Density
				origAtmos.ref.Haze = origAtmos.Haze
				origAtmos.ref.Glare = origAtmos.Glare
			end)
		end
		for fx, en in pairs(origPostFx) do
			if fx and fx.Parent then fx.Enabled = en end
		end
	end

	local function applyFullbrightFrame()
		-- Override DayNightClient / WeatherClient RenderStepped darkening every frame cleanly
		Lighting.ClockTime = 14
		Lighting.Brightness = 3
		Lighting.GlobalShadows = false
		Lighting.ExposureCompensation = 0.25
		Lighting.Ambient = Color3.fromRGB(220, 220, 220)
		Lighting.OutdoorAmbient = Color3.fromRGB(220, 220, 220)
		Lighting.ColorShift_Top = Color3.fromRGB(255, 255, 255)
		Lighting.FogEnd = 100000
		local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
		if atmo then
			atmo.Density = 0
			atmo.Haze = 0
			atmo.Glare = 0
		end
		for _, fxName in ipairs({ "NightGrade", "WeatherGrade", "CaveGrade" }) do
			local fx = Lighting:FindFirstChild(fxName)
			if fx and fx:IsA("PostEffect") and fx.Enabled then
				fx.Enabled = false
			end
		end
	end

	local function fbTick()
		if not S.alive then return end
		if S.Cfg.Fullbright then
			if not fbWasOn then
				fbWasOn = true
				captureOrigFullbright()
			end
			applyFullbrightFrame()
		elseif fbWasOn then
			fbWasOn = false
			restoreFullbright()
		end
	end
	local function fbTickDeferred()
		if S.Cfg.Fullbright or fbWasOn then
			task.defer(fbTick)
		end
	end
	local hasPreRender = pcall(function()
		S.trackConn(RunService.PreRender:Connect(fbTickDeferred))
	end)
	if not hasPreRender then
		S.trackConn(RunService.RenderStepped:Connect(fbTickDeferred))
	end
	S.trackConn(RunService.RenderStepped:Connect(fbTick))

	table.insert(S.cleanup, function()
		if fbWasOn then
			fbWasOn = false
			pcall(restoreFullbright)
		end
		pcall(function() lp.CameraMaxZoomDistance = origZoomMax end)
	end)

	function QoL.applyWorldVisuals()
		if S.Cfg.Fullbright then
			if not fbWasOn then
				fbWasOn = true
				captureOrigFullbright()
			end
			applyFullbrightFrame()
		elseif fbWasOn then
			fbWasOn = false
			restoreFullbright()
		end
		if S.Cfg.NoBlur then
			for _, eff in ipairs(Lighting:GetChildren()) do
				if eff:IsA("BlurEffect") or eff:IsA("DepthOfFieldEffect") then eff.Enabled = false end
			end
		end
		if S.Cfg.NoRain then
			local rf = workspace:FindFirstChild("Rain") or workspace:FindFirstChild("WeatherRain")
			if rf then pcall(function() rf:ClearAllChildren() end) end
		end
		if S.Cfg.CustomFOV and workspace.CurrentCamera then
			workspace.CurrentCamera.FieldOfView = tonumber(S.Cfg.ViewFOV) or 80
		end
		if S.Cfg.UnlockZoom then
			lp.CameraMaxZoomDistance = tonumber(S.Cfg.MaxZoom) or 120
		else
			lp.CameraMaxZoomDistance = origZoomMax
		end
	end

	function QoL.applySmoothMode(on)
		pcall(function()
			for _, d in ipairs(workspace:GetDescendants()) do
				if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
					d.Enabled = not on
				elseif d:IsA("BasePart") then
					d.CastShadow = not on
				end
			end
		end)
	end

	function QoL.applyNameplate()
		local c = S.char()
		if not c then return end
		for _, bb in ipairs(c:GetDescendants()) do
			if bb:IsA("BillboardGui") then
				for _, lbl in ipairs(bb:GetDescendants()) do
					if lbl:IsA("TextLabel") then
						if S.Cfg.HideUsername and (lbl.Text:find("@") or lbl.Text == lp.Name) then
							lbl.Visible = false
						end
						if S.Cfg.FakeName and S.Cfg.FakeNameText ~= "" then
							lbl.Visible = true
							lbl.Text = S.Cfg.FakeNameText
						end
					end
				end
			end
		end
	end

	-- Horse Skin visual application (local visual swap / demon particle effects)
	function QoL.applyHorseSkin()
		local hModel = S.Travel.getMyHorse()
		if not hModel then return end
		local skin = S.Cfg.HorseSkin or ""
		local prevFx = hModel:FindFirstChild("VexoraSkinFx")
		if prevFx then prevFx:Destroy() end
		if skin == "" or skin == "default" then return end

		local fxF = Instance.new("Folder", hModel)
		fxF.Name = "VexoraSkinFx"
		if skin == "demon" or skin == "nilmangkorn" then
			local col = (skin == "demon") and Color3.fromRGB(255, 110, 30) or Color3.fromRGB(60, 170, 255)
			local root = hModel:FindFirstChild("HumanoidRootPart") or hModel.PrimaryPart
			if root then
				local pe = Instance.new("ParticleEmitter", root)
				pe.Color = ColorSequence.new(col, Color3.fromRGB(20, 20, 25))
				pe.Rate = 25
				pe.Speed = NumberRange.new(2, 5)
				pe.Lifetime = NumberRange.new(0.6, 1.2)
				pe.Size = NumberSequence.new(0.8, 0)
			end
			if not S.Cfg.HorseSkinFxOnly then
				for _, p in ipairs(hModel:GetDescendants()) do
					if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
						p.Color = (skin == "demon") and Color3.fromRGB(28, 12, 16) or Color3.fromRGB(16, 22, 34)
					end
				end
			end
		end
	end

	-- Admin / Mod Join Checker (AdminConfig Role + AdminLevel parity)
	local function checkAdmin(pl)
		if not S.Cfg.AdminHop or pl == lp then return end
		local alv = tonumber(pl:GetAttribute("AdminLevel")) or 0
		local role = tostring(pl:GetAttribute("Rank") or pl:GetAttribute("Role") or ""):lower()
		local isAdm = alv >= 1
			or (role ~= "" and role ~= "villager" and (role:find("admin") or role:find("mod") or role:find("owner") or role:find("dev") or role:find("staff")))
		if not isAdm and game.CreatorType == Enum.CreatorType.User and pl.UserId == game.CreatorId then
			isAdm = true
		elseif not isAdm and game.CreatorType == Enum.CreatorType.Group then
			pcall(function()
				if pl:GetRankInGroup(game.CreatorId) >= 252 then isAdm = true end
			end)
		end
		if isAdm then
			S.VUI.notify("ตรวจพบแอดมิน: " .. pl.Name .. " -> กำลังย้ายเซิร์ฟเวอร์!", 5)
			task.delay(0.5, function()
				pcall(function() TeleportService:Teleport(game.PlaceId, lp) end)
			end)
		end
	end
	for _, pl in ipairs(Players:GetPlayers()) do checkAdmin(pl) end
	S.trackConn(Players.PlayerAdded:Connect(checkAdmin))

	-- Anti-AFK
	local vu = nil
	pcall(function() vu = game:GetService("VirtualUser") end)
	S.trackConn(lp.Idled:Connect(function()
		if S.Cfg.AntiAFK and vu then
			pcall(function()
				vu:CaptureController()
				vu:ClickButton2(Vector2.new())
			end)
		end
	end))

	-- (StarterCharacterScripts) native WalkSpeedMult & upvalue Stamina/Sprint integration (PC + Mobile)
	local stamCacheChar, stamUpFn, stamNumIdx, stamBoolIdx, sprintSetFn, sprintSyncFn = nil, nil, nil, nil, nil, nil
	local function resolveCharScriptHooks()
		local c = S.char()
		if not c then return nil end
		-- Always cache resolved character even when stamUpFn == nil so mobile never rescans Heartbeat 60x/s
		if stamCacheChar == c then return stamUpFn end
		stamCacheChar = c
		stamUpFn, stamNumIdx, stamBoolIdx, sprintSetFn, sprintSyncFn = nil, nil, nil, nil, nil
		if not Exec.getconnections or type(debug) ~= "table" or type(debug.getupvalues) ~= "function" or type(debug.getconstants) ~= "function" then
			return nil
		end
		local okConns, conns = pcall(Exec.getconnections, RunService.Heartbeat)
		if not okConns or type(conns) ~= "table" then return nil end
		for _, conn in ipairs(conns) do
			local fn = conn and conn.Function
			if type(fn) == "function" then
				local okS, src = pcall(function() return tostring(debug.info and debug.info(fn, "sn") or "") end)
				if okS and src:find("StarterCharacter", 1, true) then
					local okU, ups = pcall(debug.getupvalues, fn)
					if okU and type(ups) == "table" then
						for _, uv in pairs(ups) do
							if type(uv) == "function" then
								local okC, cnst = pcall(debug.getconstants, uv)
								if okC and type(cnst) == "table" then
									local hasStam, hasClock = false, false
									for _, cv in ipairs(cnst) do
										if cv == "AmuletStaminaMult" then hasStam = true end
										if cv == "clock" then hasClock = true end
									end
									if hasStam then
										local okU2, u2 = pcall(debug.getupvalues, uv)
										if okU2 and type(u2) == "table" then
											for idx2, val2 in pairs(u2) do
												if type(val2) == "number" and val2 >= 0 and val2 <= 1000 and not stamNumIdx then
													stamNumIdx = idx2
												elseif type(val2) == "boolean" and not stamBoolIdx then
													stamBoolIdx = idx2
												end
											end
											if stamNumIdx then stamUpFn = uv end
										end
									elseif hasClock and #cnst <= 5 then
										sprintSyncFn = uv
									end
								end
							end
						end
					end
					if stamUpFn then break end
				end
			end
		end
		return stamUpFn
	end

	function S.setCharSprint(wantOn)
		local c = S.char()
		local h = S.hum()
		if not c or not h or h.Health <= 0 then return end
		if Exec.getconnections and type(debug) == "table" and type(debug.getupvalues) == "function" and type(debug.setupvalue) == "function" then
			local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
			local mr = pg and pg:FindFirstChild("MobileRunGui")
			local rb = mr and mr:FindFirstChild("RunButton", true)
			if rb then
				local okR, rConns = pcall(Exec.getconnections, rb.Activated)
				if okR and type(rConns) == "table" then
					for _, rc in ipairs(rConns) do
						local fn = rc and rc.Function
						if type(fn) == "function" then
							local okU, ups = pcall(debug.getupvalues, fn)
							if okU and type(ups) == "table" then
								for k, v in pairs(ups) do
									if type(v) == "boolean" then
										pcall(debug.setupvalue, fn, k, wantOn == true)
									elseif type(v) == "function" then
										sprintSetFn = v
									end
								end
								if sprintSetFn then pcall(sprintSetFn) end
							end
						end
					end
				end
			elseif sprintSyncFn and type(debug.getupvalues) == "function" then
				local okU, ups = pcall(debug.getupvalues, sprintSyncFn)
				if okU and type(ups) == "table" then
					for k, v in pairs(ups) do
						if type(v) == "boolean" then
							pcall(debug.setupvalue, sprintSyncFn, k, wantOn == true)
						end
					end
					pcall(sprintSyncFn)
				end
			end
		end
		if h and wantOn and h.WalkSpeed < 26 and not S.Travel.isMounted() then
			h.WalkSpeed = math.max(tonumber(S.Cfg.WalkBoost) or 26, 26)
		end
	end

	local appliedWalkMultChar, lastSetWalkMult = nil, nil
	local function stepCharMods()
		local c = S.char()
		local h = S.hum()
		if not c or not h or h.Health <= 0 then return end
		local mounted = S.Travel and S.Travel.isMounted and S.Travel.isMounted()
		-- Apply WalkBoost via native StarterCharacterScripts WalkSpeedMult attribute + direct WalkSpeed guard
		if not mounted and not S.State.travelBusy then
			local targetSpd = tonumber(S.Cfg.WalkBoost) or 16
			if targetSpd > 16 then
				targetSpd = math.clamp(targetSpd, 16, 40)
				local wantMult = targetSpd / 16
				if appliedWalkMultChar ~= c or lastSetWalkMult ~= wantMult then
					appliedWalkMultChar = c
					lastSetWalkMult = wantMult
					pcall(function() c:SetAttribute("WalkSpeedMult", wantMult) end)
				end
				if h.WalkSpeed < targetSpd - 0.5 and (c:GetAttribute("CombatSpeed") or -1) < 0 then
					h.WalkSpeed = targetSpd
				end
			elseif appliedWalkMultChar == c and lastSetWalkMult ~= nil then
				lastSetWalkMult = nil
				pcall(function() c:SetAttribute("WalkSpeedMult", nil) end)
				if h.WalkSpeed > 26.5 then h.WalkSpeed = 16 end
			end
			if S.Cfg.Sprint and S.mode and h.MoveDirection.Magnitude > 0.1 and h.WalkSpeed < 25.5 then
				pcall(S.setCharSprint, true)
			end
		end
		-- Maintain InfStamina inside both attributes AND StarterCharacterScripts upvalues (u199 / u200)
		if S.Cfg.InfStamina then
			local am = tonumber(c:GetAttribute("AmuletStaminaMult")) or 1
			local cm = tonumber(c:GetAttribute("CultStaminaMult")) or 1
			local maxS = math.max(100 * (am > 0 and am or 1) * (cm > 0 and cm or 1), tonumber(lp:GetAttribute("MaxStamina")) or 100)
			pcall(function() lp:SetAttribute("Stamina", maxS) end)
			pcall(function() c:SetAttribute("Stamina", maxS) end)
			local uFn = resolveCharScriptHooks()
			if uFn and type(debug) == "table" and type(debug.setupvalue) == "function" then
				if stamNumIdx then pcall(debug.setupvalue, uFn, stamNumIdx, maxS) end
				if stamBoolIdx then pcall(debug.setupvalue, uFn, stamBoolIdx, false) end
			end
		end
	end

	local lastCharStepAt = 0
	S.trackConn(RunService.Heartbeat:Connect(function()
		if not S.alive then return end
		local now = os.clock()
		if now - lastCharStepAt < 0.08 then return end
		lastCharStepAt = now
		pcall(stepCharMods)
	end))

	-- Continuous WalkBoost / InfStamina / HorseBoost / BoatBoost / World step
	S.spawnLoop(function()
		task.wait(0.25)
		QoL.applyWorldVisuals()
		QoL.applyNameplate()
		local hm = S.Travel.isMounted()
		if hm and S.Cfg.HorseBoost then
			local mult = math.clamp((tonumber(S.Cfg.HorseSpeed) or 120) / 100, 0.8, 1.47)
			pcall(function()
				hm:SetAttribute("SpeedMultiplier", mult)
				hm:SetAttribute("StaminaMultiplier", 7)
			end)
		end
		-- Boat Speed Boost
		if S.Cfg.BoatBoost then
			for _, b in ipairs(CollectionService:GetTagged("PlayerBoat")) do
				if b:GetAttribute("OwnerUserId") == lp.UserId then
					local mul = math.clamp((tonumber(S.Cfg.BoatSpeed) or 170) / 100, 1, 1.75)
					pcall(function() b:SetAttribute("SpeedMult", mul) end)
				end
			end
		end
	end)

	table.insert(S.cleanup, function()
		Lighting.Ambient = origAmbient
		Lighting.OutdoorAmbient = origOutdoor
		Lighting.Brightness = origBright
		lp.CameraMaxZoomDistance = origZoomMax
	end)
end)()

-- =========================================================================
-- 14. OBSIDIAN CHROME v2.0 UI LIBRARY (100% SUWANA FIX 3 Style & TabSpecs)
-- =========================================================================
local MenuUi = {}
S.MenuUi = MenuUi
local UiKit = {}
S.VUI.UiKit = UiKit

;(function()
	local Theme = S.VUI.Theme
	local menuGui = nil

	local function getUiRoot()
		return Exec.getUiParent()
	end

	local function getViewport()
		local cam = workspace.CurrentCamera
		return cam and cam.ViewportSize or Vector2.new(1280, 720)
	end

	local function round(inst, radius)
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, radius)
		c.Parent = inst
		return c
	end

	local function border(inst, col, thick, trans)
		local s = Instance.new("UIStroke")
		s.Color = col or Theme.Border
		s.Thickness = thick or 1
		s.Transparency = trans or 0
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.Parent = inst
		return s
	end

	local function applyChromeGradient(target, rot)
		local g = Instance.new("UIGradient")
		g.Rotation = rot or 35
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.00, Theme.ChromeDark),
			ColorSequenceKeypoint.new(0.28, Theme.ChromeBright),
			ColorSequenceKeypoint.new(0.50, Theme.ChromeMid),
			ColorSequenceKeypoint.new(0.75, Theme.ChromeBright),
			ColorSequenceKeypoint.new(1.00, Theme.ChromeDark),
		})
		g.Parent = target
		return g
	end

	local function hLine(parent, yScale, yOff, col)
		local line = Instance.new("Frame")
		line.Size = UDim2.new(1, 0, 0, 1)
		line.Position = UDim2.new(0, 0, yScale, yOff)
		line.BackgroundColor3 = col or Theme.Divider
		line.BorderSizePixel = 0
		line.Parent = parent
		return line
	end

	local SHOP_LOGO_B64 = "/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCACAAIADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD8qqKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKMYoAKKKKACiilVS7BVBZicAAcmgBKKkubaWzuJYJ4ngniYpJFIpVkYHBBB5BB7VHQAUUUUAFFAGTiigAooooAKKKKACvsn9ji0+Fv7SGlv8ACL4p6b9j16CJ5PDXizSysGoIgBZ7VzgrOq8uqyBjt3hSMKK+NsVe0PW7/wANazY6tpd1JY6lYzJc21zCcPFIpDKwPqCBTA+tP2jP+CY/xQ+C9rPr3hlF+JPgwAyLqWiRE3MMfrNbZLDA6lC4Hcivj5kKMVYFWBwQRgg1+xvwI/bPt/ih8MbXXdH1WWz8WaRF5+veG9OI+0iNRiee3hcETKABMqgHgPGcEg1X/aK+Cfwv+LGkR+K/iR4Ra3066RLofFr4Ywl4zEwDB9QsgHZMpgmXbKuCD5ijihoVz8r/AIQ/Bfxn8d/GVt4Y8D6Fc65qsxBYQjEUCZwZJZD8saD+8xHpySBX6AfBb4F+EP2bvF0HhvwPolv8fv2lEAaSSIZ8P+FGJx5ssjfLuT+83zEgBQhOD638I/hrq/xU8DHwz8INLuPgH+zwV333jG5Xy/EXihQMGSNn5jjYZ/ev2YbRgFB6B4h+LHwu/Y8+Fs+j+BLez8JeH4c+drEwL3WoT45Zc/PPKf7xzjsAo4aVwbPk34y/CXQvjH4i/wCEc+K+l23ww+MVw7JY+KbJt+ieIJMkYSVsfMT/AMs5CHGRtY5CV8QfGX4E+MvgP4lfRvFulSWbEn7PeIC1tdKO8b4GfdThh3Ar9mvh541+Ff7aHwyuoY/sPifTp0VdT0y9iCzwSdjNF96N88rMh68gmvN/iH8GvEfwk8LXWha/oV18cfgW4JnsLlRP4h8OxAcPCwwbqFOxBEiDoQActiR+NtfUH7OP/BO/4r/tCww6v/Z6eC/BpHmP4i8QK0MbR9S0MRw8vA6jCerivsv9nj4B/BHwfDJ4x+HXhG58dW6ubiLx38REa30TTR95Y7aBkV7uRACCVjwCpzKmDW58Wv2zINC8BX3ibxHrzz2t9EToWiy7YJtWiX7kwgTPlRytggnO2IKSzM+KSVx3Pk/9p3w58Kv2RvCcfgf4eQHxN4/1iA/2h4w1hVee2tTkH7LF9238z5gGwZNmTuGVJ+KK2vGnjDVfiB4q1TxFrdwbrVNRnaeeToMnoqjsoGAB2AA7Vi0gCiiikMKKKKADOaKKKAPRv2fNc8N6F8VtEk8WXGoabos8ot31nSLlre90l24S8hccZjbDFWBDLuHUgj9Vv2adS8Ufsz/Ea5+EXiXXI/EUM9u+v+Fdaij8qHVNPeRjc2xTlVeN9z7ASAGYj5dtfjHX6Afs+fGzTfjt8G/CngLVfFdn4T+MPgfUUuvBmv6rnyZ0Chfs0rDnY6fumXk4SNsNhhVITP1d+IfhqLx9oulXlu1xdaYoDPZwSFVK9Q20dSOR7dq/BX9rvSfiBbftBeJNA8Yz32p3tldyx6XviKRSWe8mFrdAANjKAflHJznJBr9Pfg5+09rvhnxk3grxZYSeEPHWd7+HtSlD2epr187T587ZUbkgKdwwRhsE17Z8Tfhp8MP2uvCf9h+LNKUahGC1tIGEV9Yyf89LeUc9eSOQcfMpptaCR+Cvwh8XeKPAvxH0TUPCPiCTwtrxuo7aLUfOEKRb3CnzS3ymP+8HyuAciv6CvD/jyLS47Vr+9Ou3QjX95aRLDanjmUN1bPLDHy88Zr8uf2kv2LL34OzSt4/iu9Z8Gs2yy+J+gWnmXdjnhE1a1B/ep0HmqQ/HDvxHXGeHPif8bP2LNLtWElj48+F+pI66VqKytfaPMSpwbedSGgcHloW2nghk70lbqNn1j+0d4t8WftN+J7v4Z6NrNt4fs4LIaj4j1aRC1rommn/VW4QYDTT4HykjKDkhCxX8y/jn4g0TxB8QtQbw/d6hq+nW7eQus6tOZbrUWXgzsPuxqcYSNRhVCjk5Ne3fEX9qbRLX9m+y8EeCbzULrxP4qnk1PxxrWoQeVPPctw8SkEgx4OxdpwEDcAyMB8o0NiSCiiipKCiiigAooooAKKKKACvZ/gP+zLqvxs8LeOfFUutWfhPwr4TsGubjWdTjcwS3JGY7VdvO5gGJIB2gDI+YZ89+G/w+1b4peNdL8MaJHG19fy7PNncRw28YGZJpXPCRooZ2Y8BVJr9QPg/8NfCfx51bw18Fvh7cf2r8BPh6yan4s1xEMaeJ9VJ3CHd/EjMu5sZAjQAEYUloR8b2fxf8ffD3wV4f8MfGrwXqPiz4d6rbpqOivrCvb31tGwBS5069ILI2MHadykYBGDX0L8Jv2uD4UsIpdS1u6+I3w/h248RJFs8QaCucKuo24JMyDp56Eg4+8SQg+9viHceDviZBe+DtQ0jTvFehybYpob5FFhGQAAysfulegMeCMcEV+FnxgOleBPjl4sh8AjUdE0bTdUnt9OE8zfaEjVinLHDYbBIDc7WAOecvVC0Z+6Xw/wDjLpnjHwzb3RvrTxN4b1CIpHqVvidJUIwyyL/EOxUjI6EGvE/Hv7KGp/DabVfFHwFj0290TV1La38LNZ2zaFrSfxfZw+Vhlx0U8ZxgqBtP5Z/A79o7xj8H/HVtqGgXDJZ3txGNR0eCLMF8CQDiEcLIR0KAEHGOOK/Z/wAOeJNV0W6Ilsryzt5QGaOaF4knjI4OGHyvg9uQfyqlZi2PzL+PP7NXgfxj8NPEfxN+FOmax4U1Pw3c+T4t+HurRln0h84keF2O8IpIJVt3y5IYbSo+Nc1+y/x4trP9n/4r6V8Zxbi7+HniiFfDfjy38oyRsjKVtrt0AJPykxP7YHJavzA/aa+ENh8H/iheWfh7UYtd8E6ov9peHNYtpBLFdWMhOwbx1eMho3HUMhyBkVLVikeT0UUVIwooooAKKKKACiivpn9j/wCGngiw1D/hbHxevLax8AaDP/oGmXJzJr1+mGWBI+WeKPhpCAQcqnO44APbf2eP2BovCvwps/id8TJXe91yFRongh5JLeK4DndHJqLp8/kBQJmiT5iqqM7mCV7R4g+Imj/Ar4VWfgnSdetfhf4EZ3mvtYurVP7a124kIM08VkgKwqx4VWDbEVF2YUV84/tGf8FNPEvxH1e4Hg+1/syIbki1K8QNJGnpDDyqdjubcx9q+MNf8Rap4r1WfU9Z1G51TUJzukubuVpJG/E/yqtETqz9ZfDnj/U/hJotnqXii+T4n/Bq7Jay+IuiwiS509SeF1GCPnAztMyDgj5hk7R2vxi/Y3+H37VHhCDX7K4gmubi38zTfFWjFJJWTHy78fLcR9sHDLzgrX5WfAD9pvxv+znrzXfhu+W40m4b/T9CvgZLK9TGCHTsSONy4P1GQfv/APZ2+JemeM7q58Vfs06nbeGfFrf6Xr3wQ8Q3G3T9SK8yS6e/AjkxnDRgDpuVRwXe4WPX/gH+yX8If2H9Ni17VZoPHHxJSETtqt4ixxaeNuSYlYlYFHeRiXPOCAcVzXjL9ozxp+0I18/gnUrbw/4JtfMW++Imqx7dOswvDrp8LkfaZBzmVsIpHJGQa8U+Mni6y0fzPE3x6vkiWec3Wn/CnR7szGVwSVbUJlI88g/wAiMYGSTlD8d/Hf8Aai8W/HOZLK6kTRPClsFSy8O6diO1hRfuAhQAxHbgKP4VWjYNz9Gfhx8WND+I3hrxD4Hj8U2/xp8C3kMljqVpMUtNeSLp5yqQqT4IDrIoRsqpy5FeWfEn/gnvafFv4a6hqnw6vpLTxp4cDmfw4Y2jstbXblLq3iPNrcTKgDxY2eajKNg2k/nBpup3mjX8F9p93PY3sDb4ri2kMckbeqsMEH6V9i/s/wD/AAUu8Z/DfUrRPGETeJbaLCDUodqXqp6OOEmHThtrf7WaV09x7HxpPBJazyQzRvFNGxR45FKsrA4IIPQg9qZX2X+2p4X8AfHCC4+Onwhvre4S6YN4w8PRjy7iwuGOBeiE/MIpG4cgEByDk+ZkfGlSMKKKKACiiigAqWa6nuI4UlmkkSFdkSuxIRck4Udhkk4HcmoqKACiiigAq3pOr32gapa6lpl5cafqNrIs1vd2krRyxODkMrKQVIPcVUooA0vEfiTVfF+tXer63qNzq2qXchlnvLuUySSMepLGs2iigAooooAmtbyeyd3tp5Ld2Ro2aJypKsMMpx2IJBHeoaMUUAFFFFABRRRQAUUUUAFGaKKACiiigAooooAKKKKACiiigAooooA//9k="

	local function resolveSssLogoAsset()
		if typeof(getcustomasset) ~= "function" then return nil end
		local function tryLoad(fname)
			local ok, exists = pcall(function() return typeof(isfile) == "function" and isfile(fname) end)
			if ok and exists then
				local okA, asset = pcall(getcustomasset, fname)
				if okA and type(asset) == "string" and asset ~= "" then return asset end
			end
			return nil
		end
		local asset = tryLoad("Kigak_Logo.jpg") or tryLoad("Kigak_Logo.png")
		if asset then return asset end
		if typeof(writefile) == "function" and #SHOP_LOGO_B64 > 100 then
			pcall(writefile, "Kigak_Logo.jpg", Exec.b64Decode(SHOP_LOGO_B64))
			asset = tryLoad("Kigak_Logo.jpg")
			if asset then return asset end
		end
		return tryLoad("KIGAK_V11_Logo.png")
	end

	local function buildBrandEmblem(parent, size, cornerRadius, logoAsset)
		local box = Instance.new("Frame")
		box.Size = UDim2.fromOffset(size, size)
		box.BackgroundColor3 = Color3.fromRGB(4, 5, 8)
		box.BorderSizePixel = 0
		box.ClipsDescendants = true
		box.Parent = parent
		round(box, cornerRadius or 10)
		local rim = border(box, Color3.new(1, 1, 1), 1.4, 0.15)
		applyChromeGradient(rim, 45)
		if logoAsset then
			local img = Instance.new("ImageLabel")
			img.Size = UDim2.new(1, -2, 1, -2)
			img.Position = UDim2.fromOffset(1, 1)
			img.BackgroundTransparency = 1
			img.Image = logoAsset
			img.ScaleType = Enum.ScaleType.Fit
			img.Parent = box
			round(img, math.max(4, (cornerRadius or 10) - 2))
		else
			local glyph = Instance.new("TextLabel")
			glyph.Size = UDim2.fromScale(1, 1)
			glyph.BackgroundTransparency = 1
			glyph.Text = "S"
			glyph.TextColor3 = Theme.ChromeBright
			glyph.Font = Enum.Font.GothamBlack
			glyph.TextSize = math.floor(size * 0.58)
			glyph.Parent = box
			applyChromeGradient(glyph, 90)
		end
		return box
	end

	local dragStates = {}
	local function stopDragSmooth(targetFrame)
		local st = dragStates[targetFrame]
		if st then
			st.dragging = false
			st.active = false
			st.goalX = nil
			st.goalY = nil
			if st.posTween then
				pcall(function() st.posTween:Cancel() end)
				st.posTween = nil
			end
		end
	end

	local function registerMoveTween(targetFrame, tw)
		local st = dragStates[targetFrame]
		if not st then
			st = { dragging = false, goalX = nil, goalY = nil, active = false, posTween = nil }
			dragStates[targetFrame] = st
		elseif st.posTween then
			pcall(function() st.posTween:Cancel() end)
		end
		st.posTween = tw
	end

	local function clampPositionToViewport(frame)
		if not frame or not frame.Parent then return end
		stopDragSmooth(frame)
		local vp = getViewport()
		local sz = frame.AbsoluteSize
		local maxX = math.max(0, vp.X - sz.X)
		local maxY = math.max(0, vp.Y - sz.Y)
		local cur = frame.Position
		frame.Position = UDim2.fromOffset(math.clamp(cur.X.Offset, 0, maxX), math.clamp(cur.Y.Offset, 0, maxY))
	end

	local function bindTap(btn, fn)
		if not btn then return end
		btn.Active = true
		local lastTap = 0
		local touchStartIn, touchStartPos, touchStartAt = nil, Vector3.zero, 0
		local function handleTap()
			local now = os.clock()
			if now - lastTap < 0.16 then return end
			lastTap = now
			fn(btn)
		end
		S.trackConn(btn.Activated:Connect(handleTap))
		S.trackConn(btn.MouseButton1Click:Connect(handleTap))
		-- Direct Touch tap fallback in case ScrollingFrame or mobile executor drops Activated
		S.trackConn(btn.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch then
				touchStartIn = input
				touchStartPos = input.Position
				touchStartAt = os.clock()
			end
		end))
		S.trackConn(btn.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch and touchStartIn == input then
				touchStartIn = nil
				if (input.Position - touchStartPos).Magnitude <= 16 and (os.clock() - touchStartAt) <= 0.55 then
					handleTap()
				end
			end
		end))
	end

	local function pointInGui(obj, x, y)
		if not obj or not obj.Parent or not obj.Visible then return false end
		local p, sz = obj.AbsolutePosition, obj.AbsoluteSize
		return x >= p.X and x <= p.X + sz.X and y >= p.Y and y <= p.Y + sz.Y
	end

	local function makeDraggableClamped(dragHandle, targetFrame, blockChilds)
		local st = dragStates[targetFrame]
		if not st then
			st = { dragging = false, goalX = nil, goalY = nil, active = false, posTween = nil }
			dragStates[targetFrame] = st
			S.trackConn(RunService.RenderStepped:Connect(function(dt)
				if not S.alive or not st.active or not targetFrame.Parent or not targetFrame.Visible then return end
				if st.goalX == nil then return end
				local cur = targetFrame.Position
				local cx, cy = cur.X.Offset, cur.Y.Offset
				local dx, dy = st.goalX - cx, st.goalY - cy
				if math.abs(dx) < 0.35 and math.abs(dy) < 0.35 then
					targetFrame.Position = UDim2.fromOffset(math.floor(st.goalX + 0.5), math.floor(st.goalY + 0.5))
					st.active = false
				else
					local alpha = 1 - math.exp(-math.min(dt, 0.05) * 30)
					targetFrame.Position = UDim2.fromOffset(cx + dx * alpha, cy + dy * alpha)
				end
			end))
		end
		local dragging, moved, activeInput, dragStart, startX, startY, userMoved = false, false, nil, Vector3.zero, 0, 0, false
		S.trackConn(dragHandle.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				if blockChilds then
					for _, ch in ipairs(blockChilds) do
						if pointInGui(ch, input.Position.X, input.Position.Y) then return end
					end
				end
				if st.posTween then
					pcall(function() st.posTween:Cancel() end)
					st.posTween = nil
				end
				dragging, moved, activeInput, dragStart = true, false, input, input.Position
				startX = st.goalX or targetFrame.Position.X.Offset
				startY = st.goalY or targetFrame.Position.Y.Offset
				st.dragging = true
			end
		end))
		S.trackConn(UserInputService.InputChanged:Connect(function(input)
			if not dragging then return end
			if input == activeInput or input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
				local delta = input.Position - dragStart
				local thresh = (activeInput and activeInput.UserInputType == Enum.UserInputType.Touch) and 14 or 6
				if not moved and delta.Magnitude <= thresh then return end
				moved = true
				userMoved = true
				local vp = getViewport()
				local maxX = math.max(0, vp.X - targetFrame.AbsoluteSize.X)
				local maxY = math.max(0, vp.Y - targetFrame.AbsoluteSize.Y)
				st.goalX = math.clamp(startX + delta.X, 0, maxX)
				st.goalY = math.clamp(startY + delta.Y, 0, maxY)
				st.active = true
			end
		end))
		S.trackConn(UserInputService.InputEnded:Connect(function(input)
			if dragging and (input == activeInput or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
				dragging, activeInput = false, nil
				st.dragging = false
			end
		end))
		return function() return moved end, function() return userMoved end
	end

	local function attachRowHover(row)
		row.BackgroundColor3 = Theme.ControlBg
		row.BackgroundTransparency = 1
		S.trackConn(row.MouseEnter:Connect(function()
			TweenService:Create(row, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.65 }):Play()
		end))
		S.trackConn(row.MouseLeave:Connect(function()
			TweenService:Create(row, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
		end))
	end

	local function attachBtnHover(btn, baseCol, hoverCol)
		baseCol = baseCol or Theme.ControlBg
		hoverCol = hoverCol or Theme.ControlHover
		local isTouch = UserInputService.TouchEnabled
		local sc = nil
		if not isTouch then
			sc = btn:FindFirstChildOfClass("UIScale")
			if not sc then sc = Instance.new("UIScale"); sc.Scale = 1; sc.Parent = btn end
		end
		S.trackConn(btn.MouseEnter:Connect(function()
			TweenService:Create(btn, TweenInfo.new(0.15, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { BackgroundColor3 = hoverCol }):Play()
		end))
		S.trackConn(btn.MouseLeave:Connect(function()
			TweenService:Create(btn, TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { BackgroundColor3 = baseCol }):Play()
			if sc then TweenService:Create(sc, TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1 }):Play() end
		end))
		if sc then
			S.trackConn(btn.MouseButton1Down:Connect(function()
				TweenService:Create(sc, TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 0.96 }):Play()
			end))
			S.trackConn(btn.MouseButton1Up:Connect(function()
				TweenService:Create(sc, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			end))
		end
	end

	local function nextOrd(panel)
		panel.nextOrder = panel.nextOrder + 1
		return panel.nextOrder
	end

	function UiKit.CreatePanel(parent, xScale, xOff, wScale, wOff)
		local card = Instance.new("Frame")
		card.Size = UDim2.new(wScale, wOff, 1, 0)
		card.Position = UDim2.new(xScale, xOff, 0, 0)
		card.BackgroundColor3 = Theme.PanelBg
		card.BorderSizePixel = 0
		card.ClipsDescendants = true
		card.Parent = parent
		round(card, 11)
		border(card, Theme.Border, 1)
		local cGrad = Instance.new("UIGradient")
		cGrad.Rotation = 90
		cGrad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(220, 224, 234)),
		})
		cGrad.Parent = card

		local sf = Instance.new("ScrollingFrame")
		sf.Size = UDim2.fromScale(1, 1)
		sf.BackgroundTransparency = 1
		sf.BorderSizePixel = 0
		sf.ScrollBarThickness = 4
		sf.ScrollBarImageColor3 = Theme.ChromeDark
		sf.ScrollBarImageTransparency = 0.25
		sf.ScrollingEnabled = true
		sf.AutomaticCanvasSize = Enum.AutomaticSize.Y
		sf.CanvasSize = UDim2.new(0, 0, 0, 0)
		sf.Parent = card
		S.trackConn(sf.MouseEnter:Connect(function()
			TweenService:Create(sf, TweenInfo.new(0.16, Enum.EasingStyle.Quad), { ScrollBarImageTransparency = 0 }):Play()
		end))
		S.trackConn(sf.MouseLeave:Connect(function()
			TweenService:Create(sf, TweenInfo.new(0.22, Enum.EasingStyle.Quad), { ScrollBarImageTransparency = 0.25 }):Play()
		end))

		local lay = Instance.new("UIListLayout")
		lay.SortOrder = Enum.SortOrder.LayoutOrder
		lay.Padding = UDim.new(0, 0)
		lay.Parent = sf

		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 14)
		pad.PaddingRight = UDim.new(0, 14)
		pad.PaddingTop = UDim.new(0, 10)
		pad.PaddingBottom = UDim.new(0, 14)
		pad.Parent = sf

		return { card = card, scroll = sf, nextOrder = 0, syncList = {}, closeDropdowns = {} }
	end

	function UiKit.AddHeader(panel, titleText)
		local row = Instance.new("Frame")
		row.LayoutOrder = nextOrd(panel)
		row.Size = UDim2.new(1, 0, 0, 34)
		row.BackgroundTransparency = 1
		row.Parent = panel.scroll

		local bar = Instance.new("Frame")
		bar.Size = UDim2.fromOffset(3, 14)
		bar.Position = UDim2.new(0, 0, 0.5, -7)
		bar.BackgroundColor3 = Theme.ChromeBright
		bar.BorderSizePixel = 0
		bar.Parent = row
		round(bar, 2)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -12, 1, -2)
		lbl.Position = UDim2.fromOffset(10, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = titleText
		lbl.TextColor3 = Theme.ChromeBright
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 13
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Parent = row

		hLine(row, 1, -1, Theme.Divider)
		return lbl
	end

	function UiKit.AddToggle(panel, labelText, getFn, setFn)
		local row = Instance.new("Frame")
		row.LayoutOrder = nextOrd(panel)
		row.Size = UDim2.new(1, 0, 0, 40)
		row.BorderSizePixel = 0
		row.Parent = panel.scroll
		round(row, 6)
		attachRowHover(row)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -54, 1, -1)
		lbl.Position = UDim2.fromOffset(4, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Theme.TextMain
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Font = Enum.Font.GothamMedium
		lbl.TextSize = 14
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Parent = row

		local sw = Instance.new("TextButton")
		sw.Size = UDim2.fromOffset(44, 22)
		sw.Position = UDim2.new(1, -46, 0.5, -11)
		sw.Text = ""
		sw.AutoButtonColor = false
		sw.Parent = row
		round(sw, 11)
		local swStroke = border(sw, Theme.ControlBorder, 1)

		local thumb = Instance.new("Frame")
		thumb.Size = UDim2.fromOffset(16, 16)
		thumb.BorderSizePixel = 0
		thumb.Parent = sw
		round(thumb, 8)

		local cur = false
		local function paint(val, smooth)
			cur = val == true
			local bg = cur and Theme.SwitchOn or Theme.SwitchOff
			local thPos = cur and UDim2.fromOffset(25, 3) or UDim2.fromOffset(3, 3)
			local thCol = cur and Theme.ThumbOn or Theme.ThumbOff
			local stCol = cur and Theme.ChromeBright or Theme.ControlBorder
			if smooth then
				local ti = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				TweenService:Create(sw, ti, { BackgroundColor3 = bg }):Play()
				TweenService:Create(thumb, TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = thPos, BackgroundColor3 = thCol }):Play()
				TweenService:Create(swStroke, ti, { Color = stCol }):Play()
			else
				sw.BackgroundColor3 = bg
				thumb.Position = thPos
				thumb.BackgroundColor3 = thCol
				swStroke.Color = stCol
			end
		end

		paint(getFn(), false)
		bindTap(sw, function()
			local nextVal = not cur
			local ok, ret = pcall(setFn, nextVal)
			if ok and ret ~= false then
				paint(nextVal, true)
			else
				paint(getFn(), true)
			end
			S.save()
		end)
		hLine(row, 1, -1, Theme.Divider)
		table.insert(panel.syncList, function()
			local realVal = getFn() == true
			if realVal ~= cur then paint(realVal, true) end
		end)
		return sw
	end

	function UiKit.AddSlider(panel, labelText, minVal, maxVal, stepVal, getFn, setFn, formatFn)
		local row = Instance.new("Frame")
		row.LayoutOrder = nextOrd(panel)
		row.Size = UDim2.new(1, 0, 0, 52)
		row.BorderSizePixel = 0
		row.Parent = panel.scroll
		round(row, 6)
		attachRowHover(row)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -86, 0, 22)
		lbl.Position = UDim2.fromOffset(4, 5)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Theme.TextMain
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Font = Enum.Font.GothamMedium
		lbl.TextSize = 13
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Parent = row

		local valLbl = Instance.new("TextLabel")
		valLbl.Size = UDim2.fromOffset(80, 22)
		valLbl.Position = UDim2.new(1, -82, 0, 5)
		valLbl.BackgroundTransparency = 1
		valLbl.TextColor3 = Theme.ChromeBright
		valLbl.TextXAlignment = Enum.TextXAlignment.Right
		valLbl.Font = Enum.Font.GothamBold
		valLbl.TextSize = 12
		valLbl.Parent = row

		local hitArea = Instance.new("TextButton")
		hitArea.Size = UDim2.new(1, -8, 0, 24)
		hitArea.Position = UDim2.fromOffset(4, 24)
		hitArea.BackgroundTransparency = 1
		hitArea.Text = ""
		hitArea.AutoButtonColor = false
		hitArea.Active = true
		hitArea.Parent = row

		local track = Instance.new("Frame")
		track.Size = UDim2.new(1, 0, 0, 5)
		track.Position = UDim2.new(0, 0, 0.5, -2)
		track.BackgroundColor3 = Theme.SwitchOff
		track.BorderSizePixel = 0
		track.Parent = hitArea
		round(track, 3)

		local fill = Instance.new("Frame")
		fill.Size = UDim2.new(0, 0, 1, 0)
		fill.BackgroundColor3 = Theme.ChromeBright
		fill.BorderSizePixel = 0
		fill.Parent = track
		round(fill, 3)
		applyChromeGradient(fill, 0)

		local knob = Instance.new("Frame")
		knob.Size = UDim2.fromOffset(13, 13)
		knob.AnchorPoint = Vector2.new(0.5, 0.5)
		knob.Position = UDim2.new(0, 0, 0.5, 0)
		knob.BackgroundColor3 = Theme.ChromeBright
		knob.BorderSizePixel = 0
		knob.Parent = track
		round(knob, 7)
		border(knob, Theme.WindowBg, 1.5)

		local lastShown = nil
		local function paint(v, smooth)
			local clamped = math.clamp(tonumber(v) or minVal, minVal, maxVal)
			local ratio = (maxVal > minVal) and ((clamped - minVal) / (maxVal - minVal)) or 0
			if smooth then
				local ti = TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
				TweenService:Create(fill, ti, { Size = UDim2.new(ratio, 0, 1, 0) }):Play()
				TweenService:Create(knob, ti, { Position = UDim2.new(ratio, 0, 0.5, 0) }):Play()
			else
				fill.Size = UDim2.new(ratio, 0, 1, 0)
				knob.Position = UDim2.new(ratio, 0, 0.5, 0)
			end
			valLbl.Text = formatFn and formatFn(clamped) or tostring(clamped)
			lastShown = clamped
		end

		local function applyFromX(screenX)
			local ax = track.AbsolutePosition.X
			local aw = math.max(1, track.AbsoluteSize.X)
			local ratio = math.clamp((screenX - ax) / aw, 0, 1)
			local raw = minVal + (maxVal - minVal) * ratio
			local snapped = minVal + math.floor(((raw - minVal) / stepVal) + 0.5) * stepVal
			snapped = math.clamp(snapped, minVal, maxVal)
			if stepVal < 1 then
				snapped = math.floor(snapped * 100 + 0.5) / 100
			else
				snapped = math.floor(snapped + 0.5)
			end
			if snapped ~= lastShown then
				pcall(setFn, snapped)
				paint(snapped, true)
			end
		end

		local sliding, slideInput = false, nil
		S.trackConn(hitArea.MouseEnter:Connect(function()
			TweenService:Create(knob, TweenInfo.new(0.12, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(15, 15) }):Play()
		end))
		S.trackConn(hitArea.MouseLeave:Connect(function()
			if not sliding then
				TweenService:Create(knob, TweenInfo.new(0.15, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(13, 13) }):Play()
			end
		end))
		S.trackConn(hitArea.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				sliding, slideInput = true, input
				if panel.scroll then panel.scroll.ScrollingEnabled = false end
				TweenService:Create(knob, TweenInfo.new(0.10, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(16, 16) }):Play()
				applyFromX(input.Position.X)
			end
		end))
		S.trackConn(UserInputService.InputChanged:Connect(function(input)
			if sliding and (input == slideInput or input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
				applyFromX(input.Position.X)
			end
		end))
		S.trackConn(UserInputService.InputEnded:Connect(function(input)
			if sliding and (input == slideInput or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
				sliding, slideInput = false, nil
				if panel.scroll then panel.scroll.ScrollingEnabled = true end
				TweenService:Create(knob, TweenInfo.new(0.14, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(13, 13) }):Play()
				S.save()
			end
		end))

		paint(getFn(), false)
		hLine(row, 1, -1, Theme.Divider)
		table.insert(panel.syncList, function()
			if not sliding then
				local realVal = getFn()
				if realVal ~= lastShown then paint(realVal, true) end
			end
		end)
	end

	function UiKit.AddDropdown(panel, labelText, options, getFn, setFn)
		local row = Instance.new("Frame")
		row.LayoutOrder = nextOrd(panel)
		row.Size = UDim2.new(1, 0, 0, 40)
		row.BorderSizePixel = 0
		row.Parent = panel.scroll
		round(row, 6)
		attachRowHover(row)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -146, 1, -1)
		lbl.Position = UDim2.fromOffset(4, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Theme.TextMain
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Font = Enum.Font.GothamMedium
		lbl.TextSize = 13
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Parent = row

		local boxBtn = Instance.new("TextButton")
		boxBtn.Size = UDim2.fromOffset(136, 26)
		boxBtn.Position = UDim2.new(1, -138, 0.5, -13)
		boxBtn.BackgroundColor3 = Theme.ControlBg
		boxBtn.Text = ""
		boxBtn.AutoButtonColor = false
		boxBtn.Parent = row
		round(boxBtn, 6)
		border(boxBtn, Theme.ControlBorder, 1)
		attachBtnHover(boxBtn, Theme.ControlBg, Theme.ControlHover)

		local curLbl = Instance.new("TextLabel")
		curLbl.Size = UDim2.new(1, -24, 1, 0)
		curLbl.Position = UDim2.fromOffset(8, 0)
		curLbl.BackgroundTransparency = 1
		curLbl.TextColor3 = Theme.TextMain
		curLbl.TextXAlignment = Enum.TextXAlignment.Left
		curLbl.Font = Enum.Font.GothamMedium
		curLbl.TextSize = 12
		curLbl.TextTruncate = Enum.TextTruncate.AtEnd
		curLbl.Parent = boxBtn

		local arrow = Instance.new("TextLabel")
		arrow.Size = UDim2.fromOffset(16, 26)
		arrow.Position = UDim2.new(1, -18, 0, 0)
		arrow.BackgroundTransparency = 1
		arrow.Text = "v"
		arrow.TextColor3 = Theme.TextMuted
		arrow.Font = Enum.Font.GothamBold
		arrow.TextSize = 11
		arrow.Parent = boxBtn

		local visCount = math.min(#options, 8)
		local targetDrawerH = visCount * 28 + 8
		local drawer = Instance.new("ScrollingFrame")
		drawer.LayoutOrder = nextOrd(panel)
		drawer.Size = UDim2.new(1, 0, 0, 0)
		drawer.CanvasSize = UDim2.new(0, 0, 0, #options * 28 + 8)
		drawer.ScrollBarThickness = (#options > 8) and 3 or 0
		drawer.ScrollBarImageColor3 = Theme.ControlBorder
		drawer.BackgroundColor3 = Theme.DropdownBg
		drawer.BorderSizePixel = 0
		drawer.ClipsDescendants = true
		drawer.Visible = false
		drawer.Parent = panel.scroll
		round(drawer, 6)
		border(drawer, Theme.ControlBorder, 1)

		local dLay = Instance.new("UIListLayout")
		dLay.SortOrder = Enum.SortOrder.LayoutOrder
		dLay.Padding = UDim.new(0, 2)
		dLay.Parent = drawer

		local dPad = Instance.new("UIPadding")
		dPad.PaddingTop = UDim.new(0, 4)
		dPad.PaddingBottom = UDim.new(0, 4)
		dPad.PaddingLeft = UDim.new(0, 4)
		dPad.PaddingRight = UDim.new(0, 4)
		dPad.Parent = drawer

		local optBtns, isOpen, animSeq = {}, false, 0
		local function refreshLabel()
			local curKey = getFn()
			local foundLabel = tostring(curKey)
			for _, opt in ipairs(options) do
				local k = type(opt) == "table" and opt.key or opt
				local l = type(opt) == "table" and opt.label or opt
				local active = (k == curKey)
				if active then foundLabel = l end
				local ob = optBtns[k]
				if ob then
					ob.BackgroundColor3 = active and Theme.ActiveNav or Theme.DropdownBg
					ob.TextColor3 = active and Theme.ChromeBright or Theme.TextMuted
				end
			end
			curLbl.Text = foundLabel
		end

		local function setDrawerOpen(open)
			if isOpen == open then return end
			isOpen = open
			animSeq = animSeq + 1
			local mySeq = animSeq
			TweenService:Create(arrow, TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Rotation = open and 180 or 0 }):Play()
			if open then
				drawer.Visible = true
				TweenService:Create(drawer, TweenInfo.new(0.20, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Size = UDim2.new(1, 0, 0, targetDrawerH) }):Play()
			else
				local tw = TweenService:Create(drawer, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = UDim2.new(1, 0, 0, 0) })
				tw:Play()
				task.delay(0.16, function()
					if animSeq == mySeq and not isOpen and drawer.Parent then
						drawer.Visible = false
					end
				end)
			end
		end

		local function closeSelf() setDrawerOpen(false) end
		table.insert(panel.closeDropdowns, closeSelf)

		for i, opt in ipairs(options) do
			local k = type(opt) == "table" and opt.key or opt
			local l = type(opt) == "table" and opt.label or opt
			local ob = Instance.new("TextButton")
			ob.LayoutOrder = i
			ob.Size = UDim2.new(1, 0, 0, 26)
			ob.BackgroundColor3 = Theme.DropdownBg
			ob.BorderSizePixel = 0
			ob.Text = "  " .. l
			ob.TextColor3 = Theme.TextMuted
			ob.TextXAlignment = Enum.TextXAlignment.Left
			ob.Font = Enum.Font.GothamMedium
			ob.TextSize = 12
			ob.AutoButtonColor = false
			ob.Parent = drawer
			round(ob, 5)
			optBtns[k] = ob

			S.trackConn(ob.MouseEnter:Connect(function()
				TweenService:Create(ob, TweenInfo.new(0.12, Enum.EasingStyle.Quad), { BackgroundColor3 = Theme.ControlHover }):Play()
			end))
			S.trackConn(ob.MouseLeave:Connect(function()
				local bg = (getFn() == k) and Theme.ActiveNav or Theme.DropdownBg
				TweenService:Create(ob, TweenInfo.new(0.14, Enum.EasingStyle.Quad), { BackgroundColor3 = bg }):Play()
			end))
			bindTap(ob, function()
				pcall(setFn, k, l)
				closeSelf()
				refreshLabel()
				S.save()
			end)
		end

		bindTap(boxBtn, function()
			local nextOpen = not isOpen
			if nextOpen then
				for _, fn in ipairs(panel.closeDropdowns) do
					if fn ~= closeSelf then pcall(fn) end
				end
			end
			setDrawerOpen(nextOpen)
			refreshLabel()
		end)

		refreshLabel()
		hLine(row, 1, -1, Theme.Divider)
		table.insert(panel.syncList, refreshLabel)
		return boxBtn
	end

	function UiKit.AddButton(panel, labelText, btnText, onClick, isDanger)
		local row = Instance.new("Frame")
		row.LayoutOrder = nextOrd(panel)
		row.Size = UDim2.new(1, 0, 0, 40)
		row.BorderSizePixel = 0
		row.Parent = panel.scroll
		round(row, 6)
		attachRowHover(row)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -122, 1, -1)
		lbl.Position = UDim2.fromOffset(4, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Theme.TextMain
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Font = Enum.Font.GothamMedium
		lbl.TextSize = 13
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Parent = row

		local baseCol = isDanger and Color3.fromRGB(64, 24, 30) or Theme.ControlBg
		local hovCol = isDanger and Theme.Danger or Theme.ControlHover
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.fromOffset(112, 26)
		btn.Position = UDim2.new(1, -114, 0.5, -13)
		btn.BackgroundColor3 = baseCol
		btn.Text = btnText
		btn.TextColor3 = Theme.ChromeBright
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 12
		btn.AutoButtonColor = false
		btn.Parent = row
		round(btn, 6)
		border(btn, isDanger and Theme.Danger or Theme.ControlBorder, 1)
		attachBtnHover(btn, baseCol, hovCol)

		bindTap(btn, function() pcall(onClick, btn) end)

		hLine(row, 1, -1, Theme.Divider)
		return btn
	end

	function UiKit.AddKeybind(panel, labelText, getFn, setFn)
		local row = Instance.new("Frame")
		row.LayoutOrder = nextOrd(panel)
		row.Size = UDim2.new(1, 0, 0, 40)
		row.BorderSizePixel = 0
		row.Parent = panel.scroll
		round(row, 6)
		attachRowHover(row)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -128, 1, -1)
		lbl.Position = UDim2.fromOffset(4, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Theme.TextMain
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Font = Enum.Font.GothamMedium
		lbl.TextSize = 13
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Parent = row

		local btn = Instance.new("TextButton")
		btn.Size = UDim2.fromOffset(116, 26)
		btn.Position = UDim2.new(1, -118, 0.5, -13)
		btn.BackgroundColor3 = Theme.ControlBg
		btn.Text = "[ " .. tostring(getFn()) .. " ]"
		btn.TextColor3 = Theme.TextMain
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 12
		btn.AutoButtonColor = false
		btn.Parent = row
		round(btn, 6)
		border(btn, Theme.ControlBorder, 1)
		attachBtnHover(btn, Theme.ControlBg, Theme.ControlHover)

		local listening = false
		bindTap(btn, function()
			if listening then return end
			listening = true
			btn.Text = "[ กดปุ่ม... ]"
			btn.TextColor3 = Theme.AccentGlow
			local conn
			conn = UserInputService.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
					listening = false
					if conn and conn.Connected then conn:Disconnect() end
					pcall(setFn, input.KeyCode.Name)
					btn.Text = "[ " .. tostring(input.KeyCode.Name) .. " ]"
					btn.TextColor3 = Theme.TextMain
					S.save()
				end
			end)
			S.trackConn(conn)
		end)
		hLine(row, 1, -1, Theme.Divider)
		table.insert(panel.syncList, function()
			if not listening then
				local txt = "[ " .. tostring(getFn()) .. " ]"
				if btn.Text ~= txt then btn.Text = txt end
			end
		end)
		return btn
	end

	function UiKit.AddInput(panel, labelText, placeholder, getFn, btnText, onSubmit)
		local row = Instance.new("Frame")
		row.LayoutOrder = nextOrd(panel)
		row.Size = UDim2.new(1, 0, 0, 42)
		row.BorderSizePixel = 0
		row.Parent = panel.scroll
		round(row, 6)
		attachRowHover(row)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(0.35, -4, 1, -1)
		lbl.Position = UDim2.fromOffset(4, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Theme.TextMain
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Font = Enum.Font.GothamMedium
		lbl.TextSize = 12
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Parent = row

		local box = Instance.new("TextBox")
		box.Size = UDim2.new(0.65, -78, 0, 26)
		box.Position = UDim2.new(0.35, 2, 0.5, -13)
		box.BackgroundColor3 = Theme.ControlBg
		box.ClipsDescendants = true
		box.PlaceholderText = placeholder or ""
		local lastSynced = tostring(getFn() or "")
		box.Text = lastSynced
		box.TextColor3 = Theme.TextMain
		box.PlaceholderColor3 = Theme.TextMuted
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.Font = Enum.Font.GothamMedium
		box.TextSize = 12
		box.ClearTextOnFocus = false
		box.Parent = row
		round(box, 6)
		border(box, Theme.ControlBorder, 1)
		local bPad = Instance.new("UIPadding")
		bPad.PaddingLeft = UDim.new(0, 7)
		bPad.PaddingRight = UDim.new(0, 7)
		bPad.Parent = box

		local btn = Instance.new("TextButton")
		btn.Size = UDim2.fromOffset(68, 26)
		btn.Position = UDim2.new(1, -70, 0.5, -13)
		btn.BackgroundColor3 = Theme.ControlBg
		btn.Text = btnText or "ตกลง"
		btn.TextColor3 = Theme.ChromeBright
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 12
		btn.AutoButtonColor = false
		btn.Parent = row
		round(btn, 6)
		border(btn, Theme.ControlBorder, 1)
		attachBtnHover(btn, Theme.ControlBg, Theme.ControlHover)

		bindTap(btn, function() pcall(onSubmit, box.Text, box); S.save() end)
		S.trackConn(box.FocusLost:Connect(function(enterPressed)
			if enterPressed then pcall(onSubmit, box.Text, box); S.save() end
		end))
		hLine(row, 1, -1, Theme.Divider)
		table.insert(panel.syncList, function()
			local realTxt = tostring(getFn() or "")
			if realTxt ~= lastSynced then
				lastSynced = realTxt
				if not box:IsFocused() then box.Text = realTxt end
			end
		end)
		return box
	end

	function UiKit.AddInfo(panel, labelText, getFn)
		local row = Instance.new("Frame")
		row.LayoutOrder = nextOrd(panel)
		row.Size = UDim2.new(1, 0, 0, 36)
		row.BackgroundTransparency = 1
		row.Parent = panel.scroll

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(0.42, 0, 1, -1)
		lbl.Position = UDim2.fromOffset(4, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Theme.TextMuted
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Font = Enum.Font.GothamMedium
		lbl.TextSize = 12
		lbl.Parent = row

		local val = Instance.new("TextLabel")
		val.Size = UDim2.new(0.58, -4, 1, -1)
		val.Position = UDim2.new(0.42, 0, 0, 0)
		val.BackgroundTransparency = 1
		val.Text = tostring(getFn())
		val.TextColor3 = Theme.ChromeBright
		val.TextXAlignment = Enum.TextXAlignment.Right
		val.Font = Enum.Font.GothamBold
		val.TextSize = 12
		val.TextTruncate = Enum.TextTruncate.AtEnd
		val.Parent = row

		hLine(row, 1, -1, Theme.Divider)
		table.insert(panel.syncList, function()
			local nextTxt = tostring(getFn())
			if val.Text ~= nextTxt then val.Text = nextTxt end
		end)
		return val
	end

	-- Expose UI builders on MenuUi for modular TabBuilders + Create
	local TabBuilders = {}
	local Cfg = S.Cfg

	TabBuilders.Fish = function(left, right)
		UiKit.AddHeader(left, "ตกปลาอัตโนมัติ (V1 · เล่นมินิเกมเอง)")
		UiKit.AddToggle(left, "เปิดตกปลาริมฝั่งอัตโนมัติ", function() return Cfg.AutoFish end, function(v)
			Cfg.AutoFish = v
			if v then
				Cfg.FishBoat = false
				S.Fish.auto.caught, S.Fish.auto.lost = 0, 0
				S.VUI.setStatus("เริ่มทำงาน: ตกปลาริมฝั่ง")
				if S.Fish.equipBestRod then task.spawn(S.Fish.equipBestRod) end
			else
				S.Fish.auto.release()
				S.VUI.setStatus("พร้อมใช้งาน")
			end
			S.VUI.refreshAll()
		end)
		UiKit.AddToggle(left, "เหวี่ยงเบ็ดเองอัตโนมัติ", function() return Cfg.AutoFishCast end, function(v)
			Cfg.AutoFishCast = v
			S.VUI.setStatus(v and "เปิดเหวี่ยงเบ็ดอัตโนมัติ" or "ปิดเหวี่ยงอัตโนมัติ — รอเหวี่ยงเอง")
		end)
		local rodOpts = { { key = "", label = "ดีที่สุดที่มี (อัตโนมัติ)" } }
		for _, rd in ipairs(S.rodDB) do
			table.insert(rodOpts, { key = rd.id, label = rd.nameTh .. " · โชค " .. tostring(rd.luck) })
		end
		UiKit.AddDropdown(left, "เลือกเบ็ดที่ใช้", rodOpts, function() return Cfg.FishRod end, function(k) Cfg.FishRod = k end)
		UiKit.AddInfo(left, "สถานะตกปลา", function() return S.Fish.auto.getSummary() end)
		UiKit.AddButton(left, "หยิบเบ็ดที่ดีที่สุดทันที", "หยิบเบ็ด", function()
			task.spawn(function()
				if S.Fish.equipBestRod then S.Fish.equipBestRod() end
				S.VUI.setStatus("สลับเบ็ดที่ดีที่สุดแล้ว")
			end)
		end)
		UiKit.AddButton(left, "ตรวจสอบหน้าต่างตกปลา", "เช็ค GUI", function()
			S.Fish.auto.dumpGui()
		end)

		UiKit.AddHeader(left, "ตกปลาด้วยเรือ (โซนโชค +30%)")
		UiKit.AddToggle(left, "เปิดวนลูปเรือตกปลาอัตโนมัติ", function() return Cfg.FishBoat end, function(v)
			Cfg.FishBoat = v
			if v then
				Cfg.AutoFish = false
				S.VUI.setStatus("เริ่มทำงาน: เรือตกปลา")
				if S.Fish.equipBestRod then task.spawn(S.Fish.equipBestRod) end
			else
				S.Travel.stop(true)
				S.Fish.auto.release()
				S.VUI.setStatus("พร้อมใช้งาน")
				task.spawn(function() pcall(S.Fish.boat.exitCleanly) end)
			end
			S.VUI.refreshAll()
		end)
		UiKit.AddInfo(left, "สถานะเรือ", function()
			return string.format("%s (รอบ %d)", tostring(S.Fish.boat.status), tonumber(S.Fish.boat.cycles) or 0)
		end)
		UiKit.AddButton(left, "ตั้งจุดตกปลา = ตำแหน่งที่ยืน", "ตั้งจุดนี้", function()
			local ok, msg = S.Fish.boat.setSpot()
			S.VUI.notify(msg or (ok and "ตั้งจุดตกปลาเรือแล้ว" or "ตั้งจุดไม่สำเร็จ"), 3)
		end)
		UiKit.AddButton(left, "คืนค่าจุดตกปลาเริ่มต้น", "รีเซ็ตจุด", function()
			S.Fish.boat.spot = S.Fish.boat.defaultSpot
			Cfg.FishBoatSpot = false
			Cfg.FishBoatCustom = nil
			S.save()
			S.VUI.notify("รีเซ็ตจุดตกปลาเรือเป็นค่าเริ่มต้นแล้ว", 3)
		end)

		UiKit.AddHeader(right, "ตั้งค่าขายปลาอัตโนมัติ")
		UiKit.AddToggle(right, "ขายปลาอัตโนมัติเมื่อครบจำนวน", function() return Cfg.FishSellAuto end, function(v)
			Cfg.FishSellAuto = v
		end)
		UiKit.AddSlider(right, "จำนวนปลาที่เริ่มไปขาย", 1, 50, 1, function() return Cfg.FishSellAt end, function(v)
			Cfg.FishSellAt = v
		end, function(v) return tostring(v) .. " ตัว" end)
		UiKit.AddToggle(right, "ขายเสร็จกลับมาตกที่เดิม", function() return Cfg.FishSellReturn end, function(v)
			Cfg.FishSellReturn = v
		end)
		UiKit.AddToggle(right, "ขายปลาธรรมดา (Common)", function() return Cfg.FishSellCommon end, function(v)
			Cfg.FishSellCommon = v
		end)
		UiKit.AddToggle(right, "ขายปลาหายาก (Rare)", function() return Cfg.FishSellRare end, function(v)
			Cfg.FishSellRare = v
		end)
		UiKit.AddToggle(right, "ขายปลาล้ำค่า (Epic+)", function() return Cfg.FishSellEpic end, function(v)
			Cfg.FishSellEpic = v
		end)
		UiKit.AddInfo(right, "ปลาในย่าม", function()
			local tot, sellable = S.Fish.sell.count()
			return string.format("รวม %d (ขายได้ %d)", tot, sellable)
		end)
		UiKit.AddButton(right, "ไปขายปลาตอนนี้ทันที", "ขายปลา", function()
			task.spawn(function()
				if S.Fish.sell.busy then
					S.VUI.notify("กำลังขายปลาอยู่", 2)
				else
					S.Fish.sell.trip(nil)
				end
			end)
		end)
	end

	TabBuilders.Mine = function(left, right)
		UiKit.AddHeader(left, "ระบบขุดแร่อัตโนมัติ (ถ้ำแร่)")
		UiKit.AddToggle(left, "เปิดขุดแร่อัตโนมัติ (ถ้ำแร่)", function() return Cfg.Mine and Cfg.MineSite == "cave" end, function(v)
			if v then Cfg.MineSite = "cave" end
			S.setMode("Mine", v)
		end)
		UiKit.AddDropdown(left, "ระดับความเนียน", {
			{ key = "legit", label = "เนียนสุด (เหมือนคนจริง)" },
			{ key = "balanced", label = "สมดุล (เนียน + ไว)" },
			{ key = "fast", label = "ขุดไว (เต็มสปีด)" },
			{ key = "custom", label = "กำหนดเอง" },
		}, function() return Cfg.MinePreset end, function(k) S.applyMinePreset(k); S.VUI.refreshAll() end)
		UiKit.AddToggle(left, "ตัดท่าทุบ ขุดไวขึ้น (Fast Mine)", function() return Cfg.FastMineAnim end, function(v) Cfg.FastMineAnim = v; Cfg.MinePreset = "custom" end)
		UiKit.AddSlider(left, "จังหวะขุด (%)", 60, 150, 5, function() return Cfg.MineSpeedPct end, function(v) Cfg.MineSpeedPct = v; Cfg.MinePreset = "custom" end, function(v) return tostring(v) .. "%" end)
		UiKit.AddSlider(left, "พักสุ่มระหว่างทุบ (ms)", 0, 600, 20, function() return Cfg.MineJitterMs end, function(v) Cfg.MineJitterMs = v; Cfg.MinePreset = "custom" end, function(v) return tostring(v) .. " ms" end)
		UiKit.AddSlider(left, "รอหลังแร่แตก (ms)", 0, 1500, 50, function() return Cfg.MineNodeDelayMs end, function(v) Cfg.MineNodeDelayMs = v; Cfg.MinePreset = "custom" end, function(v) return tostring(v) .. " ms" end)
		UiKit.AddToggle(left, "หันตัวช้าแบบคน", function() return Cfg.MineSmoothTurn end, function(v) Cfg.MineSmoothTurn = v; Cfg.MinePreset = "custom" end)
		UiKit.AddToggle(left, "แวะพักเป็นช่วงๆ", function() return Cfg.MineRandomBreak end, function(v) Cfg.MineRandomBreak = v; Cfg.MinePreset = "custom" end)
		UiKit.AddToggle(left, "สุ่มก้อนแร่ใกล้ๆ", function() return Cfg.MineNaturalPick end, function(v) Cfg.MineNaturalPick = v; Cfg.MinePreset = "custom" end)
		UiKit.AddToggle(left, "วิ่งระหว่างจุด", function() return Cfg.MineWalkBetween ~= false end, function(v) Cfg.MineWalkBetween = v end)
		UiKit.AddToggle(left, "หลบจุดที่มีคนอื่น", function() return Cfg.AvoidPlayers end, function(v) Cfg.AvoidPlayers = v end)
		UiKit.AddSlider(left, "ระยะหลบคนอื่น (studs)", 10, 80, 5, function() return Cfg.AvoidRadius end, function(v) Cfg.AvoidRadius = v end, function(v) return tostring(v) .. " studs" end)
		UiKit.AddToggle(left, "เลือกแร่แพงก่อน", function() return Cfg.MineRareFirst end, function(v) Cfg.MineRareFirst = v end)
		UiKit.AddToggle(left, "ขายอัตโนมัติเมื่อย่ามเต็ม", function() return Cfg.SellWhenFull end, function(v) Cfg.SellWhenFull = v end)
		UiKit.AddToggle(left, "ย่ามเต็มแล้วรีตัวกลับเมือง", function() return Cfg.ResetWhenFull end, function(v) Cfg.ResetWhenFull = v end)

		local pickOpts = { { key = 0, label = "ไม่ซื้ออัตโนมัติ" } }
		for _, pk in ipairs(S.pickLv) do
			table.insert(pickOpts, { key = pk.level, label = "Lv." .. pk.level .. " " .. pk.nameTh .. " (" .. pk.price .. ")" })
		end
		table.insert(pickOpts, { key = -1, label = "ดีสุดเท่าที่เงินถึง" })
		UiKit.AddHeader(right, "อีเต้อ & เห็นแร่ทะลุ")
		UiKit.AddDropdown(right, "อีเต้อที่อยากได้ (ซื้อไล่ทีละขั้น)", pickOpts, function() return tonumber(Cfg.PickTarget) or 0 end, function(k) Cfg.PickTarget = k end)
		UiKit.AddToggle(right, "เห็นแร่ทะลุ", function() return Cfg.ESPOre end, function(v) Cfg.ESPOre = v end)

		UiKit.AddHeader(right, "เลือกชนิดแร่ (ถ้ำแร่)")
		for _, o in ipairs({
			{ id = "copper", label = "ขุดแร่ทองแดง (Copper)" },
			{ id = "iron", label = "ขุดแร่เหล็ก (Iron)" },
			{ id = "gold", label = "ขุดแร่ทองคำ (Gold)" },
			{ id = "diamond", label = "ขุดแร่เพชร (Diamond)" },
			{ id = "emerald", label = "ขุดแร่มรกต (Emerald)" },
		}) do
			UiKit.AddToggle(right, o.label, function() return Cfg.Ores[o.id] ~= false end, function(v) Cfg.Ores[o.id] = v end)
		end

		UiKit.AddHeader(right, "ไม่ขายแร่ (เก็บเข้าตัว)")
		for _, o in ipairs({
			{ id = "copper", label = "ไม่ขายทองแดง" },
			{ id = "iron", label = "ไม่ขายเหล็ก" },
			{ id = "gold", label = "ไม่ขายทองคำ" },
			{ id = "diamond", label = "ไม่ขายเพชร" },
			{ id = "emerald", label = "ไม่ขายมรกต" },
		}) do
			UiKit.AddToggle(right, o.label, function() return S.MineKeepOres[o.id] == true end, function(v) S.MineKeepOres[o.id] = v end)
		end

		UiKit.AddHeader(right, "เฝ้าตรวจ & เดินทางถ้ำแร่")
		UiKit.AddToggle(right, "เปิดเฝ้าตรวจตัวละครติด (MineWatch)", function() return Cfg.MineWatch end, function(v) Cfg.MineWatch = v end)
		UiKit.AddToggle(right, "กู้คืนอัตโนมัติเมื่อติด/นิ่ง", function() return Cfg.MineWatchRecover end, function(v) Cfg.MineWatchRecover = v end)
		UiKit.AddInfo(right, "จำนวนแร่ที่ขุดได้", function() return tostring((S.MineStats and S.MineStats.mined) or 0) .. " ก้อน" end)
		UiKit.AddButton(right, "ไปปากถ้ำแร่ทันที", "ไปปากถ้ำ", function()
			task.spawn(S.Travel.goTo, Vector3.new(-963, 31, -871), 10, "ปากถ้ำแร่")
		end)
	end

	TabBuilders.RedCliff = function(left, right)
		UiKit.AddHeader(left, "ระบบฟาร์มแร่ (เหมืองผาแดง)")
		UiKit.AddToggle(left, "เปิดขุดแร่อัตโนมัติ (เหมืองผาแดง)", function() return Cfg.Mine and Cfg.MineSite == "redcliff" end, function(v)
			if v then Cfg.MineSite = "redcliff" end
			S.setMode("Mine", v)
		end)
		UiKit.AddDropdown(left, "โซนผาแดง", {
			{ key = "all", label = "ผาแดง: ทุกโซน" },
			{ key = "outside", label = "ผาแดง: นอกถ้ำ (ลานเปิด)" },
			{ key = "inside", label = "ผาแดง: ในถ้ำ" },
		}, function() return Cfg.RedZone end, function(k) Cfg.RedZone = k end)
		UiKit.AddToggle(left, "ตัดท่าทุบ ขุดไวขึ้น (Fast Mine)", function() return Cfg.FastMineAnim end, function(v) Cfg.FastMineAnim = v; Cfg.MinePreset = "custom" end)
		UiKit.AddSlider(left, "จังหวะขุด (%)", 60, 150, 5, function() return Cfg.MineSpeedPct end, function(v) Cfg.MineSpeedPct = v; Cfg.MinePreset = "custom" end, function(v) return tostring(v) .. "%" end)
		UiKit.AddToggle(left, "เลือกแร่แพงก่อน", function() return Cfg.MineRareFirst end, function(v) Cfg.MineRareFirst = v end)
		UiKit.AddToggle(left, "วิ่งระหว่างจุด", function() return Cfg.MineWalkBetween ~= false end, function(v) Cfg.MineWalkBetween = v end)
		UiKit.AddToggle(left, "ขายอัตโนมัติเมื่อย่ามเต็ม", function() return Cfg.SellWhenFull end, function(v) Cfg.SellWhenFull = v end)
		UiKit.AddToggle(left, "ย่ามเต็มแล้วรีตัวกลับเมือง", function() return Cfg.ResetWhenFull end, function(v) Cfg.ResetWhenFull = v end)

		UiKit.AddHeader(right, "เลือกชนิดแร่ (เหมืองผาแดง)")
		for _, o in ipairs({
			{ id = "chad", label = "ขุดแร่ชาด (Lv.4)" },
			{ id = "ruby", label = "ขุดแร่ทับทิมสยาม (Lv.6)" },
			{ id = "sapphire", label = "ขุดแร่ไพลินจันท์ (Lv.7)" },
			{ id = "leklai", label = "ขุดแร่เหล็กไหล (Lv.8 กลางคืน)" },
			{ id = "nagagem", label = "ขุดแร่แก้วพญานาค (Lv.10)" },
		}) do
			UiKit.AddToggle(right, o.label, function() return Cfg.Ores[o.id] ~= false end, function(v) Cfg.Ores[o.id] = v end)
		end

		UiKit.AddHeader(right, "ไม่ขายแร่ (เก็บเข้าตัว)")
		for _, o in ipairs({
			{ id = "chad", label = "ไม่ขายชาดผาแดง" },
			{ id = "ruby", label = "ไม่ขายทับทิม" },
			{ id = "sapphire", label = "ไม่ขายไพลิน" },
			{ id = "leklai", label = "ไม่ขายเหล็กไหล" },
			{ id = "nagagem", label = "ไม่ขายแก้วพญานาค" },
		}) do
			UiKit.AddToggle(right, o.label, function() return S.MineKeepOres[o.id] == true end, function(v) S.MineKeepOres[o.id] = v end)
		end

		UiKit.AddHeader(right, "ตีบวกอีเต้อ & เดินทาง")
		UiKit.AddToggle(right, "ออโต้ตีบวกอีเต้ออัตโนมัติ", function() return Cfg.AutoForge end, function(v) Cfg.AutoForge = v end)
		UiKit.AddButton(right, "เช็ค/ตีบวกอีเต้อทันที", "ตีบวกอีเต้อ", function()
			task.spawn(S.Eco.tryForgePickaxe, true)
		end)
		UiKit.AddButton(right, "ไปเหมืองผาแดงทันที", "ไปผาแดง", function()
			task.spawn(S.Travel.goTo, Vector3.new(-5244, 220, -3750), 15, "เหมืองผาแดง")
		end)
	end

	TabBuilders.Jobs = function(left, right)
		UiKit.AddHeader(left, "ออโต้ตัดไม้สน (ป่าสน)")
		UiKit.AddToggle(left, "เปิดออโต้ตัดไม้สน", function() return Cfg.Wood end, function(v) S.setMode("Wood", v) end)
		UiKit.AddSlider(left, "หน่วงเวลาหลังตัดแต่ละต้น", 0, 2000, 50, function() return Cfg.WoodDelayMs end, function(v) Cfg.WoodDelayMs = v end, function(v) return tostring(v) .. " ms" end)
		UiKit.AddSlider(left, "สุ่มจังหวะกดมินิเกมตัดไม้", 0, 150, 5, function() return Cfg.WoodJitterMs end, function(v) Cfg.WoodJitterMs = v end, function(v) return tostring(v) .. " ms" end)
		UiKit.AddToggle(left, "เห็นต้นสนทะลุ", function() return Cfg.ESPTree end, function(v) Cfg.ESPTree = v end)

		UiKit.AddHeader(left, "ออโต้กวาดลานวัด")
		UiKit.AddToggle(left, "เปิดออโต้กวาดลานวัด", function() return Cfg.Sweep end, function(v) S.setMode("Sweep", v) end)
		UiKit.AddSlider(left, "หน่วงเวลาหลังกวาดแต่ละจุด", 0, 2000, 50, function() return Cfg.SweepDelayMs end, function(v) Cfg.SweepDelayMs = v end, function(v) return tostring(v) .. " ms" end)

		UiKit.AddHeader(right, "ออโต้ทำนาข้าว")
		UiKit.AddToggle(right, "เปิดออโต้ทำนาข้าว", function() return Cfg.Rice end, function(v) S.setMode("Rice", v) end)
		UiKit.AddToggle(right, "จองแปลงนาว่างอัตโนมัติ", function() return Cfg.RiceClaim end, function(v) Cfg.RiceClaim = v end)
		UiKit.AddToggle(right, "เกี่ยวข้าวสุกอัตโนมัติ", function() return Cfg.RiceHarvest end, function(v) Cfg.RiceHarvest = v end)
		UiKit.AddToggle(right, "ปลูกข้าวอัตโนมัติ", function() return Cfg.RicePlant end, function(v) Cfg.RicePlant = v end)
		UiKit.AddToggle(right, "ซื้อเมล็ดพันธุ์อัตโนมัติเมื่อหมด", function() return Cfg.RiceBuySeeds end, function(v) Cfg.RiceBuySeeds = v end)
		UiKit.AddSlider(right, "จำนวนซื้อเมล็ดต่อรอบ", 5, 100, 5, function() return Cfg.SeedBuy end, function(v) Cfg.SeedBuy = v end, function(v) return tostring(v) .. " ถุง" end)
		UiKit.AddSlider(right, "พักสุ่มระหว่างช่อง (ms)", 100, 1000, 50, function() return Cfg.RiceDelayMs end, function(v) Cfg.RiceDelayMs = v end, function(v) return tostring(v) .. " ms" end)
	end

	TabBuilders.FarmJobs = function(left, right)
		UiKit.AddHeader(left, "งานฟาร์มอัตโนมัติ & ฟาร์มวนทั้งวัน")
		UiKit.AddToggle(left, "เปิดฟาร์มวนทั้งวัน (กลางวัน/กลางคืน)", function() return Cfg.DayLoop end, function(v) S.setMode("DayLoop", v) end)
		UiKit.AddToggle(left, "กลางวัน: ไซดักปลา", function() return Cfg.DayTrap end, function(v) Cfg.DayTrap = v end)
		UiKit.AddToggle(left, "กลางวัน: เก็บสมุนไพร", function() return Cfg.DayHerb end, function(v) Cfg.DayHerb = v end)
		UiKit.AddToggle(left, "กลางคืน: ขุดหลุมศพ", function() return Cfg.DayGrave end, function(v) Cfg.DayGrave = v end)
		UiKit.AddToggle(left, "รับงานช้างเมื่อพร้อม", function() return Cfg.DayEle end, function(v) Cfg.DayEle = v end)
		UiKit.AddToggle(left, "วาง/เก็บไซดักปลาเอง", function() return Cfg.Trap end, function(v) S.setMode("Trap", v) end)
		UiKit.AddToggle(left, "รับงานดูแลช้างเอง (5,000/รอบ)", function() return Cfg.Elephant end, function(v) S.setMode("Elephant", v) end)
		UiKit.AddToggle(left, "ขุดหลุมศพอัตโนมัติ (กลางคืน)", function() return Cfg.Grave end, function(v) S.setMode("Grave", v) end)
		UiKit.AddToggle(left, "ข้ามของถูก (สุสาน)", function() return Cfg.GraveSkipCheap end, function(v) Cfg.GraveSkipCheap = v end)

		UiKit.AddHeader(right, "เก็บสมุนไพร (5 เหรียญ/ชิ้น)")
		UiKit.AddToggle(right, "เก็บสมุนไพรเอง", function() return Cfg.Herb end, function(v) S.setMode("Herb", v) end)
		UiKit.AddToggle(right, "เห็นสมุนไพรทะลุ", function() return Cfg.ESPHerb end, function(v) Cfg.ESPHerb = v end)
		UiKit.AddToggle(right, "เก็บใบกะเพรา", function() return Cfg.Herb_basil end, function(v) Cfg.Herb_basil = v end)
		UiKit.AddToggle(right, "เก็บพริกขี้หนู", function() return Cfg.Herb_chili end, function(v) Cfg.Herb_chili = v end)
		UiKit.AddToggle(right, "เก็บเห็ดป่า", function() return Cfg.Herb_mushroom end, function(v) Cfg.Herb_mushroom = v end)
		UiKit.AddToggle(right, "เก็บขมิ้น", function() return Cfg.Herb_turmeric end, function(v) Cfg.Herb_turmeric = v end)
	end

	TabBuilders.Hunting = function(left, right)
		UiKit.AddHeader(left, "สัตว์ที่จะล่า")
		UiKit.AddToggle(left, "ล่าหมูป่าอัตโนมัติ (หนัง 300 + เนื้อ 250)", function() return Cfg.HuntBoar end, function(v) Cfg.HuntBoar = v; if v then S.VUI.setStatus("เริ่มทำงาน: ล่าหมูป่า") end end)
		UiKit.AddToggle(left, "เห็นหมูป่าทะลุ", function() return Cfg.ESPHunt end, function(v) Cfg.ESPHunt = v end)
		UiKit.AddToggle(left, "ล่าจระเข้อัตโนมัติ (หนัง 500 + เนื้อ 400)", function() return Cfg.CrocFight end, function(v) Cfg.CrocFight = v; if v then S.VUI.setStatus("เริ่มทำงาน: ล่าจระเข้") end end)
		UiKit.AddToggle(left, "เห็นจระเข้ทะลุ", function() return Cfg.ESPCroc end, function(v) Cfg.ESPCroc = v end)
		UiKit.AddToggle(left, "โดนคาบแล้วสู้กลับให้หลุด", function() return Cfg.CrocBreak end, function(v) Cfg.CrocBreak = v end)
		UiKit.AddToggle(left, "ล่าเสืออัตโนมัติ (หนัง 15,000 + เนื้อ 10,000)", function() return Cfg.HuntTiger end, function(v) Cfg.HuntTiger = v; if v then S.VUI.setStatus("เริ่มทำงาน: ล่าเสือ") end end)
		UiKit.AddToggle(left, "แจ้งเตือนเมื่อเสือโผล่", function() return Cfg.TigerWatch end, function(v) Cfg.TigerWatch = v end)
		UiKit.AddToggle(left, "เห็นเสือทะลุ", function() return Cfg.ESPTiger end, function(v) Cfg.ESPTiger = v end)
		UiKit.AddToggle(left, "ยิงผีเปรตเอารางวัล (กลางคืน)", function() return Cfg.HuntPreta end, function(v) Cfg.HuntPreta = v; if v then S.VUI.setStatus("เริ่มทำงาน: ยิงผีเปรต") end end)
		UiKit.AddToggle(left, "เห็นผีเปรตทะลุ", function() return Cfg.ESPBoss end, function(v) Cfg.ESPBoss = v end)

		UiKit.AddHeader(right, "อาวุธ & การเอาตัวรอด")
		UiKit.AddToggle(right, "ถอยเว้นระยะเอง", function() return Cfg.CrocMove end, function(v) Cfg.CrocMove = v end)
		UiKit.AddDropdown(right, "อาวุธที่ใช้", {
			{ key = "Auto", label = "อัตโนมัติ (ปืนก่อน)" },
			{ key = "Gun", label = "ปืนเท่านั้น" },
			{ key = "Sword", label = "มีด/ดาบล้วน" },
		}, function() return Cfg.CrocWeapon end, function(k) Cfg.CrocWeapon = k end)
		UiKit.AddToggle(right, "รีโหลดกระสุนเองตลอด", function() return Cfg.AutoReload end, function(v) Cfg.AutoReload = v end)
		UiKit.AddSlider(right, "ระยะมองหาเป้า (studs)", 20, 200, 5, function() return Cfg.CrocRadius end, function(v) Cfg.CrocRadius = v end, function(v) return tostring(v) .. " m" end)
		UiKit.AddSlider(right, "ถอยเมื่อเลือดเหลือ", 10, 120, 5, function() return Cfg.CrocFleeHp end, function(v) Cfg.CrocFleeHp = v end, function(v) return tostring(v) .. " HP" end)
	end

	TabBuilders.TrainMed = function(left, right)
		UiKit.AddHeader(left, "ออโต้ฝึกวิชากาย (โรงฝึก)")
		UiKit.AddToggle(left, "เปิดออโต้ฝึกวิชากาย", function() return Cfg.Train end, function(v) S.setMode("Train", v) end)
		UiKit.AddDropdown(left, "สายวิชาที่ต้องการฝึก", {
			{ key = "Auto", label = "อัตโนมัติทุกสาย" },
			{ key = "Strength", label = "พลังหมัด (ต่อยเป้า)" },
			{ key = "Durability", label = "ความทนทาน (ซุง)" },
			{ key = "Agility", label = "ความว่องไว (ด่าน)" },
			{ key = "Stamina", label = "พละกำลัง (วิ่งลู่)" },
		}, function() return Cfg.TrainLine end, function(k) Cfg.TrainLine = k end)
		UiKit.AddToggle(left, "เลื่อนขั้นวิชากายอัตโนมัติ", function() return Cfg.TrainPromote end, function(v) Cfg.TrainPromote = v end)
		UiKit.AddToggle(left, "รับภารกิจเลื่อนขั้นอัตโนมัติ", function() return Cfg.TrainQuest end, function(v) Cfg.TrainQuest = v end)
		UiKit.AddSlider(left, "พักฟื้นเมื่อความล้าถึง", 20, 90, 5, function() return Cfg.TrainRestAt end, function(v) Cfg.TrainRestAt = v end, function(v) return tostring(v) .. "%" end)
		UiKit.AddButton(left, "เช็คขั้นวิชากายล่าสุด", "ตรวจสอบ", function()
			local st = S.cultGetState()
			S.VUI.notify(st and string.format("วิชากาย · ล้า %d%%", math.floor(tonumber(st.fatigue) or 0)) or "ยังไม่มีข้อมูลวิชากาย", 3)
		end)
		UiKit.AddButton(left, "เลื่อนขั้นวิชากายทันที", "เลื่อนขั้น", function()
			local n = S.cultPromoteAll()
			S.VUI.notify(n > 0 and ("เลื่อนขั้นสำเร็จ " .. n .. " สาย!") or "ยังไม่ครบเงื่อนไข", 3)
		end)

		UiKit.AddHeader(right, "อาคม · สมาธิ · เสบียงอัตโนมัติ")
		UiKit.AddToggle(right, "ร่ายอาคมต่อเนื่อง (Spell Chain)", function() return Cfg.SpellChain end, function(v) Cfg.SpellChain = v end)
		UiKit.AddToggle(right, "หายตัวต่อเนื่อง (InvisKeep)", function() return Cfg.InvisKeep end, function(v) Cfg.InvisKeep = v end)
		UiKit.AddDropdown(right, "แดนสมาธิที่จะไปนั่ง", {
			{ key = "lv3", label = "แดนสมาธิ Lv.3 (+20%)" },
			{ key = "lv1", label = "แดนสมาธิ Lv.1 (+5%)" },
		}, function() return Cfg.MeditateZone end, function(k) Cfg.MeditateZone = k end)
		UiKit.AddToggle(right, "นั่งสมาธิเพิ่มความชำนาญเอง", function() return Cfg.AutoMeditate end, function(v) Cfg.AutoMeditate = v; if v then S.VUI.setStatus("เริ่มทำงาน: นั่งสมาธิ") end end)
		UiKit.AddToggle(right, "ฝึกอาคมเอง (มินิเกมครู)", function() return Cfg.AutoTrain end, function(v) Cfg.AutoTrain = v end)
		UiKit.AddToggle(right, "กินข้าว/น้ำอัตโนมัติจากย่าม", function() return Cfg.AutoEat end, function(v) Cfg.AutoEat = v end)
		UiKit.AddToggle(right, "ซื้อข้าว/น้ำอัตโนมัติเมื่อหมด", function() return Cfg.AutoBuyFood end, function(v) Cfg.AutoBuyFood = v end)
		UiKit.AddSlider(right, "กินข้าวเมื่อหิว <", 10, 100, 5, function() return Cfg.EatBelow end, function(v) Cfg.EatBelow = v end, function(v) return tostring(v) .. "%" end)
		UiKit.AddSlider(right, "ดื่มน้ำเมื่อกระหาย <", 20, 95, 5, function() return Cfg.DrinkBelow end, function(v) Cfg.DrinkBelow = v end, function(v) return tostring(v) .. "%" end)
		UiKit.AddButton(right, "ไปซื้อข้าว & น้ำตอนนี้", "ซื้อเสบียง", function() task.spawn(S.Eco.buyFood, true) end)
	end

	TabBuilders.CombatEsp = function(left, right)
		UiKit.AddHeader(left, "ช่วยเล็ง & ควบคุมกระสุน (AIMBOT ปืน + ธนู)")
		UiKit.AddToggle(left, "เปิดล็อกเป้า (ทุกปืน + ธนู)", function() return Cfg.AimOn end, function(v)
			Cfg.AimOn = v
			if v and S.Aim and S.Aim.ensureHook then S.Aim.ensureHook() end
		end)
		UiKit.AddDropdown(left, "ล็อกอะไร", {
			{ key = "Animals", label = "สัตว์และผีเท่านั้น" },
			{ key = "Players", label = "คนเท่านั้น" },
			{ key = "All", label = "ทั้งคนและสัตว์" },
		}, function() return Cfg.AimWho end, function(k) Cfg.AimWho = k end)
		UiKit.AddDropdown(left, "ล็อกตอนไหน", {
			{ key = "Hold", label = "ตอนกดเล็ง / ยิง" },
			{ key = "Always", label = "ตลอดที่ถือปืน" },
		}, function() return Cfg.AimWhen end, function(k) Cfg.AimWhen = k end)
		UiKit.AddDropdown(left, "จุดที่ล็อก", {
			{ key = "Head", label = "หัว (แรง x2)" },
			{ key = "HumanoidRootPart", label = "ลำตัว (Root)" },
		}, function() return Cfg.AimPart end, function(k) Cfg.AimPart = k end)
		UiKit.AddToggle(left, "ไม่ล็อกทะลุกำแพง", function() return Cfg.AimVis end, function(v) Cfg.AimVis = v end)
		UiKit.AddToggle(left, "กันเสียกระสุน (ไม่มีเป้าในวง = ไม่ยิง)", function() return Cfg.AimGuard end, function(v) Cfg.AimGuard = v end)
		UiKit.AddToggle(left, "แสดงวง FOV", function() return Cfg.AimCircle end, function(v) Cfg.AimCircle = v end)
		UiKit.AddSlider(left, "ขนาดวง FOV", 30, 500, 10, function() return Cfg.AimFov end, function(v) Cfg.AimFov = v end, function(v) return tostring(v) .. " px" end)
		UiKit.AddSlider(left, "ระยะล็อกไกลสุด (studs)", 30, 500, 10, function() return Cfg.AimDist end, function(v) Cfg.AimDist = v end, function(v) return tostring(v) .. " studs" end)
		UiKit.AddSlider(left, "ความนุ่ม (0 = ล็อกทันที)", 0, 95, 5, function() return Cfg.AimSmooth end, function(v) Cfg.AimSmooth = v end, function(v) return tostring(v) .. "%" end)

		UiKit.AddHeader(right, "มองทะลุ (ESP) & ความเร็วตัวละคร")
		UiKit.AddToggle(right, "มองทะลุผู้เล่น (ESP Player)", function() return Cfg.ESPPlayer end, function(v) Cfg.ESPPlayer = v end)
		UiKit.AddSlider(right, "ระยะแสดงผล ESP ผู้เล่น", 50, 3000, 50, function() return Cfg.ESPPlayerDist end, function(v) Cfg.ESPPlayerDist = v end, function(v) return tostring(v) .. " m" end)
		UiKit.AddToggle(right, "เห็น NPC / ร้านค้าทะลุ", function() return Cfg.ESPNpc end, function(v) Cfg.ESPNpc = v end)
		UiKit.AddSlider(right, "ระยะมองทะลุทั่วไป", 50, 1000, 25, function() return Cfg.ESPDist end, function(v) Cfg.ESPDist = v end, function(v) return tostring(v) .. " m" end)
		UiKit.AddSlider(right, "ความเร็วเดิน/วิ่ง (WalkSpeed)", 16, 40, 1, function() return Cfg.WalkBoost end, function(v) Cfg.WalkBoost = v end, function(v) return tostring(v) end)
	end

	TabBuilders.ShopCode = function(left, right)
		UiKit.AddHeader(left, "ขายของ · ซื้ออุปกรณ์ · รางวัล")
		UiKit.AddToggle(left, "ขายของอัตโนมัติตามรอบเวลา", function() return Cfg.AutoSell end, function(v) Cfg.AutoSell = v end)
		UiKit.AddSlider(left, "รอบเวลาขายของ (วินาที)", 30, 600, 10, function() return Cfg.SellEvery end, function(v) Cfg.SellEvery = v end, function(v) return tostring(v) .. " วิ" end)
		UiKit.AddToggle(left, "ย่ามเต็มแล้วไปขายอัตโนมัติ", function() return Cfg.SellWhenFull end, function(v) Cfg.SellWhenFull = v end)
		local selNoSell = S.NoSellCatalog[1].id
		local noSellOpts = {}
		for _, cat in ipairs(S.NoSellCatalog) do table.insert(noSellOpts, { key = cat.id, label = cat.label }) end
		UiKit.AddDropdown(left, "เลือกของที่ไม่ขาย", noSellOpts, function() return selNoSell end, function(k) selNoSell = k end)
		UiKit.AddButton(left, "เพิ่มเข้ารายการไม่ขาย", "ไม่ขายชิ้นนี้", function()
			Cfg.NoSell = Cfg.NoSell or {}
			for _, id in ipairs(Cfg.NoSell) do if id == selNoSell then return end end
			table.insert(Cfg.NoSell, selNoSell)
			S.save()
			S.VUI.notify("เพิ่ม " .. tostring(selNoSell) .. " เข้ารายการไม่ขายแล้ว", 2.5)
		end)
		UiKit.AddButton(left, "ลบออกจากรายการไม่ขาย", "ให้ขายได้", function()
			Cfg.NoSell = Cfg.NoSell or {}
			for i = #Cfg.NoSell, 1, -1 do if Cfg.NoSell[i] == selNoSell then table.remove(Cfg.NoSell, i) end end
			S.save()
			S.VUI.notify("ลบ " .. tostring(selNoSell) .. " ออกจากรายการไม่ขายแล้ว", 2.5)
		end)
		UiKit.AddButton(left, "ไปขายของตอนนี้ (เก็บข้าว/น้ำไว้)", "ขายของ", function() task.spawn(S.doSell, true) end)
		UiKit.AddToggle(left, "ไม่มีอุปกรณ์แล้วซื้อเองอัตโนมัติ", function() return Cfg.AutoBuyGear end, function(v) Cfg.AutoBuyGear = v end)
		UiKit.AddSlider(left, "เงินติดตัวขั้นต่ำ (พัน)", 0, 100, 1, function() return Cfg.MoneyKeepK end, function(v) Cfg.MoneyKeepK = v end, function(v) return tostring(v) .. "k" end)
		UiKit.AddToggle(left, "รับรางวัลรายวันอัตโนมัติ", function() return Cfg.AutoDaily end, function(v) Cfg.AutoDaily = v end)
		UiKit.AddButton(left, "กดรับรางวัลรายวันทันที", "รับรางวัล", function() task.spawn(S.Eco.claimAllRewards, true) end)
		UiKit.AddInfo(left, "เงินปัจจุบันในตัว", function() return "฿" .. tostring(S.getMoney()) end)

		UiKit.AddHeader(right, "ลงทุนพ่อค้าเร่ (ตลาดม้า 1,000,000)")
		UiKit.AddToggle(right, "ลงทุนพ่อค้าเร่ออโต้ (+10%/ชม.)", function() return Cfg.MerchantAuto end, function(v) Cfg.MerchantAuto = v end)
		UiKit.AddInput(right, "เกณฑ์เงินเริ่มลงทุน", "เช่น 1500000", function() return tostring(Cfg.MerchantThreshold) end, "ตั้งค่า", function(txt)
			local n = tonumber(txt)
			if n and n >= 1000000 then Cfg.MerchantThreshold = n end
		end)
		UiKit.AddInfo(right, "สถานะพ่อค้าเร่", function()
			local st = S.Eco and S.Eco.merchantState
			if not st then return "-" end
			if st.investedAt > 0 then
				local rem = math.max(0, 3600 - (os.time() - st.investedAt))
				return rem > 0 and string.format("รอ %02d:%02d (รอบ %d)", rem // 60, rem % 60, st.rounds) or "ครบเวลา พร้อมรับคืน!"
			end
			return "พร้อมลงทุน (รอบ " .. tostring(st.rounds) .. ")"
		end)
		UiKit.AddButton(right, "ไปกดพ่อค้าเร่ตอนนี้", "ไปพ่อค้าเร่", function() task.spawn(S.Eco.doMerchantVisit) end)

		UiKit.AddHeader(right, "กรอกโค้ดรับรางวัล (Redeem Codes)")
		local codes = {
			"RELEASE", "SORRY", "1KPLAYER", "10KVISITS", "BETAGAME", "100KVISITS",
			"SHUTDOWN", "100KMONEY", "UPDATE1", "IMSORRYAIYA", "SORRYSLOW",
			"1000JOINS", "SORRYX2", "99REROLL", "DEMONHORSE", "ILOVEAIYA", "SORRYAIYA2",
		}
		local codeStatus = string.format("พร้อมแลก (%d โค้ด)", #codes)
		local codeInfo = UiKit.AddInfo(right, "สถานะแลกโค้ด", function() return codeStatus end)
		UiKit.AddButton(right, string.format("กรอกโค้ดทั้งหมด (%d โค้ด)", #codes), "แลกทั้งหมด", function()
			task.spawn(function()
				if not S.R.Rewards then S.R.Rewards = S.rem("PlayerRewards", "Remotes", "Request") end
				local okN = 0
				for i, c in ipairs(codes) do
					codeStatus = string.format("กำลังแลก (%d/%d): %s", i, #codes, c)
					codeInfo.Text = codeStatus
					if S.R.Rewards then
						local ok = pcall(function() return S.R.Rewards:InvokeServer("redeem", c) end)
						if ok then okN = okN + 1 end
					end
					task.wait(0.15)
				end
				codeStatus = string.format("แลกเสร็จสิ้น (%d/%d)", okN, #codes)
				codeInfo.Text = codeStatus
			end)
		end)
		UiKit.AddInput(right, "กรอกโค้ดเอง", "พิมพ์โค้ด เช่น 100KMONEY", function() return "" end, "แลกโค้ด", function(code)
			task.spawn(function()
				if not S.R.Rewards then S.R.Rewards = S.rem("PlayerRewards", "Remotes", "Request") end
				local clean = tostring(code or ""):gsub("%s+", "")
				if clean ~= "" and S.R.Rewards then
					local ok, res = pcall(function() return S.R.Rewards:InvokeServer("redeem", clean) end)
					codeStatus = clean .. ": " .. (ok and tostring(type(res) == "table" and (res.msg or res.ok) or res) or "ไม่สำเร็จ")
					codeInfo.Text = codeStatus
				end
			end)
		end)
	end

	TabBuilders.Travel = function(left, right)
		UiKit.AddHeader(left, "ตั้งค่าการเดินทาง & ม้า / เรือ")
		UiKit.AddButton(left, "หยุดการเดินทางทันที", "หยุดเดินทาง", function() S.Travel.stop() end)
		UiKit.AddDropdown(left, "วิธีเดินทางหลัก", {
			{ key = "tween", label = "ทวีนม้า (เร็ว)" },
			{ key = "ride", label = "ขี่ม้า (เนียน ความเร็วปกติ)" },
		}, function() return Cfg.TravelMode end, function(k) Cfg.TravelMode = k end)
		UiKit.AddToggle(left, "ใช้ม้าเดินทางไกล (อัตโนมัติ)", function() return Cfg.HorseRide end, function(v) Cfg.HorseRide = v end)
		UiKit.AddSlider(left, "ความเร็วทวีนม้า (st/s)", 25, 75, 1, function() return Cfg.TweenSpeed end, function(v) Cfg.TweenSpeed = v end, function(v) return tostring(v) .. " st/s" end)
		UiKit.AddToggle(left, "เร่งความเร็วม้า", function() return Cfg.HorseBoost end, function(v) Cfg.HorseBoost = v end)
		UiKit.AddSlider(left, "ความเร็วม้า (%)", 80, 140, 5, function() return Cfg.HorseSpeed end, function(v) Cfg.HorseSpeed = v end, function(v) return tostring(v) .. "%" end)
		UiKit.AddToggle(left, "ม้านิลมังกรวิ่งข้ามน้ำ", function() return Cfg.DragonWater end, function(v) Cfg.DragonWater = v end)
		UiKit.AddDropdown(left, "สกินม้า (เห็นแค่เรา)", {
			{ key = "default", label = "ม้าเดิมของเรา" },
			{ key = "demon", label = "ม้าปีศาจ" },
			{ key = "nilmangkorn", label = "ม้านิลมังกร" },
			{ key = "royal", label = "ม้าหลวง" },
			{ key = "war", label = "ม้าศึก" },
			{ key = "village", label = "ม้าบ้าน" },
		}, function() return Cfg.HorseSkin end, function(k) Cfg.HorseSkin = k; S.QoL.applyHorseSkin() end)
		UiKit.AddToggle(left, "วาปเรือเดินทางไว (Boat Warp)", function() return Cfg.BoatWarp end, function(v) Cfg.BoatWarp = v end)
		UiKit.AddToggle(left, "เร่งความเร็วเรือพาย", function() return Cfg.BoatBoost end, function(v) Cfg.BoatBoost = v end)
		UiKit.AddSlider(left, "ความเร็วเรือพาย (%)", 100, 170, 5, function() return Cfg.BoatSpeed end, function(v) Cfg.BoatSpeed = v end, function(v) return tostring(v) .. "%" end)
		UiKit.AddButton(left, "ตั้งจุดเกิดที่เมืองใกล้ตัว", "ตั้งจุดเกิด", function()
			local r = S.hrp()
			if not r then return end
			local town = S.Travel.nearestTown(r.Position)
			if town then
				Cfg.PreferredSpawnTown = town.id
				if S.R.SpawnSelect then pcall(function() S.R.SpawnSelect:FireServer("Choose", town.id) end) end
				S.save()
				S.VUI.notify("ตั้งจุดเกิดเป็น " .. town.name, 3)
			end
		end)
		UiKit.AddButton(left, "รีตัวละคร (กลับจุดเกิด)", "รีเซ็ตตัว", function()
			local h = S.hum(); if h then h.Health = 0 end
		end)

		UiKit.AddHeader(right, "ค้นหา & วาร์ปด่วน (กดซ้ำหรือกดหยุด)")
		UiKit.AddInput(right, "ค้นหาชื่อสถานที่", "พิมพ์ เช่น พรานป่า, เกลือ...", function() return "" end, "เดินทาง", function(query)
			local q = string.lower(tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""))
			if q == "" then return end
			for _, grp in ipairs(S.POI_Groups) do
				for _, entry in ipairs(grp.items) do
					if string.find(string.lower(entry.name), q, 1, true) then
						S.Travel.stop(true)
						task.wait(0.05)
						task.spawn(S.Travel.goTo, S.resolvePOI(entry), 8, entry.name)
						return
					end
				end
			end
			S.VUI.notify("ไม่พบสถานที่ชื่อ: " .. tostring(query), 2.5)
		end)

		for _, grp in ipairs(S.POI_Groups) do
			UiKit.AddHeader(right, grp.cat)
			for _, entry in ipairs(grp.items) do
				UiKit.AddButton(right, entry.name, "เดินทาง", function()
					if S.State.travelBusy and S.State.travelGoal == entry.name then
						S.Travel.stop()
						return
					end
					S.Travel.stop(true)
					task.wait(0.05)
					task.spawn(S.Travel.goTo, S.resolvePOI(entry), 8, entry.name)
				end)
			end
		end
	end

	TabBuilders.VisualSys = function(left, right)
		UiKit.AddHeader(left, "ปรับแต่งภาพ & สภาพแวดล้อม")
		UiKit.AddToggle(left, "โหมดลื่น (ลดแลค / Boost FPS)", function() return Cfg.BoostFPS end, function(v)
			Cfg.BoostFPS = v
			S.QoL.applySmoothMode(v)
		end)
		UiKit.AddToggle(left, "แมพสว่างตลอดเวลา (Fullbright)", function() return Cfg.Fullbright end, function(v)
			Cfg.Fullbright = v
			S.QoL.applyWorldVisuals()
		end)
		UiKit.AddToggle(left, "ปิดภาพเบลอ (No Blur)", function() return Cfg.NoBlur end, function(v) Cfg.NoBlur = v end)
		UiKit.AddToggle(left, "ปิดฝน (No Rain)", function() return Cfg.NoRain end, function(v) Cfg.NoRain = v end)
		UiKit.AddToggle(left, "ปรับมุมกล้อง (Custom FOV)", function() return Cfg.CustomFOV end, function(v) Cfg.CustomFOV = v end)
		UiKit.AddSlider(left, "มุมกล้อง (FOV)", 40, 120, 1, function() return Cfg.ViewFOV end, function(v) Cfg.ViewFOV = v end, function(v) return tostring(v) end)
		UiKit.AddToggle(left, "ซูมออกได้ไกล (Unlock Zoom)", function() return Cfg.UnlockZoom end, function(v) Cfg.UnlockZoom = v end)
		UiKit.AddSlider(left, "ซูมไกลสุด", 20, 400, 10, function() return Cfg.MaxZoom end, function(v) Cfg.MaxZoom = v end, function(v) return tostring(v) end)

		UiKit.AddHeader(left, "ตัวละคร & ปลอมชื่อ")
		UiKit.AddToggle(left, "วิ่งไม่เหนื่อย (Inf Stamina)", function() return Cfg.InfStamina end, function(v) Cfg.InfStamina = v end)
		UiKit.AddToggle(left, "กด Shift วิ่งอัตโนมัติขณะฟาร์ม", function() return Cfg.Sprint end, function(v) Cfg.Sprint = v end)
		UiKit.AddToggle(left, "ซ่อนชื่อ @Roblox", function() return Cfg.HideUsername end, function(v) Cfg.HideUsername = v end)
		UiKit.AddToggle(left, "ปลอมชื่อในเกม (Fake Name)", function() return Cfg.FakeName end, function(v) Cfg.FakeName = v end)
		UiKit.AddInput(left, "ตั้งชื่อปลอม", "พิมพ์ชื่อที่ต้องการ...", function() return Cfg.FakeNameText end, "ตั้งชื่อ", function(txt)
			Cfg.FakeNameText = tostring(txt or "")
			if Cfg.FakeNameText ~= "" then Cfg.FakeName = true end
		end)

		UiKit.AddHeader(right, "ความปลอดภัย & กันแอดมิน")
		UiKit.AddToggle(right, "เช็คคนใกล้ก่อนวาป (300 studs)", function() return Cfg.WarpNearCheck end, function(v) Cfg.WarpNearCheck = v end)
		UiKit.AddToggle(right, "เจอแอดมิน = ออกเซิร์ฟทันที", function() return Cfg.AdminHop end, function(v) Cfg.AdminHop = v end)
		UiKit.AddToggle(right, "กันโดนเตะ AFK (Anti-AFK)", function() return Cfg.AntiAFK end, function(v) Cfg.AntiAFK = v end)

		UiKit.AddHeader(right, "ตั้งค่าเมนู & Config")
		UiKit.AddToggle(right, "ขนาด UI ปรับอัตโนมัติ", function() return Cfg.UIScaleAuto end, function(v) Cfg.UIScaleAuto = v end)
		UiKit.AddButton(right, "บันทึกการตั้งค่าลงไฟล์", "Save Config", function()
			S.save()
			S.VUI.notify("บันทึกการตั้งค่าแล้ว!", 2.5)
		end)
		local shareBoxRef = nil
		UiKit.AddButton(right, "แชร์ Config (คัดลอกโค้ด)", "Export Config", function()
			local code = S.exportConfig()
			if not code then
				S.VUI.notify("สร้างโค้ด Config ไม่สำเร็จ", 2.5)
				return
			end
			if shareBoxRef then shareBoxRef.Text = code end
			local copied = Exec.setclipboard(code)
			if copied then
				S.VUI.notify("คัดลอกโค้ด Config แล้ว! นำไปแชร์ได้เลย", 3)
			else
				S.VUI.notify("สร้างโค้ด Config แล้ว! ก๊อปจากช่องด้านล่างได้เลย", 3.5)
			end
		end)
		shareBoxRef = UiKit.AddInput(right, "นำเข้า Config (วางโค้ด)", "วาง KIGAK1:... หรือ JSON", function() return "" end, "Import", function(txt, box)
			local ok, info = S.importConfig(txt)
			if ok then
				if box then box.Text = "" end
				S.VUI.notify("นำเข้า Config สำเร็จ (" .. tostring(info) .. " ค่า)!", 3)
			else
				S.VUI.notify("นำเข้าไม่สำเร็จ: " .. tostring(info), 3.5)
			end
		end)
		UiKit.AddButton(right, "รีเซ็ตตั้งค่าทั้งหมดเป็น Default", "Reset Default", function()
			S.resetConfig(true)
			S.VUI.notify("รีเซ็ตการตั้งค่าทั้งหมดกลับเป็น Default แล้ว!", 3)
		end, true)
		UiKit.AddKeybind(right, "ปุ่มลัดเปิด/ปิดเมนู", function() return Cfg.MenuToggleKeyName or "RightShift" end, function(kcName)
			Cfg.MenuToggleKeyName = kcName
			S.VUI.notify("เปลี่ยนปุ่มเมนูเป็น " .. tostring(kcName), 2.5)
		end)
		UiKit.AddButton(right, "ปิดสคริปต์ทั้งหมด", "ปิดสคริปต์", function()
			if typeof(_G.__KIGAK_SUWANA_SHUTDOWN) == "function" then _G.__KIGAK_SUWANA_SHUTDOWN() end
		end, true)
	end

	local function getPingText()
		local ok, val = pcall(function() return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() end)
		if ok and type(val) == "number" then return string.format("%dms", math.floor(val + 0.5)) end
		return "?ms"
	end

	function MenuUi.Create()
		local gui = Instance.new("ScreenGui")
		gui.Name = "KigakSMenu"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 10
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		gui.Enabled = false
		gui.Parent = getUiRoot()
		menuGui = gui
		MenuUi.Gui = gui
		S.guiRefs.mainGui = gui

		local vp = getViewport()
		local isMob = UserInputService.TouchEnabled or not UserInputService.KeyboardEnabled or vp.X < 920 or vp.Y < 560
		local wWide = isMob and ((vp.X < 540) and math.clamp(math.floor(vp.X * 0.86), 270, 420) or math.clamp(math.floor(vp.X * 0.54), 290, 430))
			or math.clamp(math.floor(vp.X * 0.64), 700, 880)
		local hWide = isMob and math.clamp(math.floor(vp.Y * 0.50), 175, 240)
			or math.clamp(math.floor(vp.Y * 0.72), 450, 560)
		local function calcBaseScale(curVp)
			-- Keep native 1:1 Scale on mobile so nested UIScales never shift button hitboxes
			if not isMob or Cfg.UIScaleAuto == false then return 1 end
			if curVp.X < 400 or curVp.Y < 260 then
				return math.clamp(math.min((curVp.X - 16) / wWide, (curVp.Y * 0.54) / hWide, 1), 0.78, 1)
			end
			return 1
		end
		local winBaseScale = calcBaseScale(vp)
		local startX = math.max(8, math.floor((vp.X - wWide * winBaseScale) * 0.5))
		local startY = isMob and 6 or math.max(20, math.floor((vp.Y - hWide) * 0.5))

		local win = Instance.new("Frame")
		win.Name = "MainWindow"
		win.Size = UDim2.fromOffset(wWide, hWide)
		win.Position = UDim2.fromOffset(startX, startY)
		win.BackgroundColor3 = Theme.WindowBg
		win.BorderSizePixel = 0
		win.ClipsDescendants = true
		win.Parent = gui
		round(win, 14)
		local winStroke = border(win, Color3.new(1, 1, 1), 2, 0)
		local winStrokeGrad = applyChromeGradient(winStroke, 30)
		winStrokeGrad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.00, Color3.fromRGB(16, 18, 24)),
			ColorSequenceKeypoint.new(0.32, Color3.fromRGB(54, 60, 78)),
			ColorSequenceKeypoint.new(0.48, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.52, Color3.fromRGB(224, 232, 250)),
			ColorSequenceKeypoint.new(0.68, Color3.fromRGB(54, 60, 78)),
			ColorSequenceKeypoint.new(1.00, Color3.fromRGB(16, 18, 24)),
		})

		local logoAsset = resolveSssLogoAsset()
		local floatSize = isMob and 40 or 52
		local function defaultMobileFloatPos(curVp)
			local fx = math.clamp(math.floor(curVp.X * 0.23), 138, math.max(138, math.floor(curVp.X * 0.36)))
			return UDim2.fromOffset(fx, 8)
		end

		local reopenBtn = Instance.new("TextButton")
		reopenBtn.Name = "ReopenFloatingButton"
		reopenBtn.Size = UDim2.fromOffset(floatSize, floatSize)
		reopenBtn.Position = isMob and defaultMobileFloatPos(vp) or UDim2.fromOffset(startX, startY)
		reopenBtn.BackgroundColor3 = Color3.fromRGB(5, 6, 9)
		reopenBtn.Text = ""
		reopenBtn.AutoButtonColor = false
		reopenBtn.Active = true
		reopenBtn.Visible = false
		reopenBtn.ZIndex = 30
		reopenBtn.Parent = gui
		round(reopenBtn, isMob and 12 or 15)
		local floatStroke = border(reopenBtn, Color3.new(1, 1, 1), 2, 0)
		local floatGrad = applyChromeGradient(floatStroke, 45)
		floatGrad.Color = winStrokeGrad.Color

		local floatInner = buildBrandEmblem(reopenBtn, floatSize - 6, 12, logoAsset)
		floatInner.Position = UDim2.fromOffset(3, 3)
		floatInner.ZIndex = 31
		for _, d in ipairs(floatInner:GetDescendants()) do
			if d:IsA("GuiObject") then d.ZIndex = 31 end
		end

		local floatDot = Instance.new("Frame")
		floatDot.Size = UDim2.fromOffset(11, 11)
		floatDot.Position = UDim2.new(1, -13, 1, -13)
		floatDot.BackgroundColor3 = Theme.AccentGlow
		floatDot.BorderSizePixel = 0
		floatDot.ZIndex = 33
		floatDot.Parent = reopenBtn
		round(floatDot, 6)
		border(floatDot, Theme.WindowBg, 2)

		local sideW = isMob and 114 or 188
		local topH = isMob and 54 or 70
		local topContentY = isMob and 60 or 78
		local botH = isMob and 24 or 30
		local sidebar = Instance.new("Frame")
		sidebar.Size = UDim2.new(0, sideW, 1, 0)
		sidebar.BackgroundColor3 = Theme.SidebarBg
		sidebar.BorderSizePixel = 0
		sidebar.Parent = win

		local sideSep = Instance.new("Frame")
		sideSep.Size = UDim2.new(0, 1, 1, 0)
		sideSep.Position = UDim2.new(1, -1, 0, 0)
		sideSep.BackgroundColor3 = Theme.Border
		sideSep.BorderSizePixel = 0
		sideSep.Parent = sidebar

		local brandBox = Instance.new("Frame")
		brandBox.Size = UDim2.new(1, 0, 0, isMob and 54 or 68)
		brandBox.BackgroundTransparency = 1
		brandBox.Parent = sidebar

		local sideLogo = buildBrandEmblem(brandBox, isMob and 30 or 38, isMob and 15 or 19, logoAsset)
		sideLogo.Position = UDim2.fromOffset(isMob and 8 or 12, isMob and 12 or 15)

		local brandTitle = Instance.new("TextLabel")
		brandTitle.Size = UDim2.new(1, isMob and -44 or -60, 0, isMob and 16 or 20)
		brandTitle.Position = UDim2.fromOffset(isMob and 43 or 58, isMob and 10 or 15)
		brandTitle.BackgroundTransparency = 1
		brandTitle.Text = "สคริปขี้กาก HUB"
		brandTitle.TextColor3 = Theme.ChromeBright
		brandTitle.TextXAlignment = Enum.TextXAlignment.Left
		brandTitle.Font = Enum.Font.GothamBlack
		brandTitle.TextSize = isMob and 13 or 15
		brandTitle.Parent = brandBox

		local brandSub = Instance.new("TextLabel")
		brandSub.Size = UDim2.new(1, isMob and -44 or -56, 0, 14)
		brandSub.Position = UDim2.fromOffset(isMob and 43 or 58, isMob and 28 or 36)
		brandSub.BackgroundTransparency = 1
		brandSub.Text = isMob and "เวอร์ชันขอทาน" or "สคริปขี้กาก • เถื่อนแจกฟรี"
		brandSub.TextColor3 = Theme.ChromeMid
		brandSub.TextXAlignment = Enum.TextXAlignment.Left
		brandSub.Font = Enum.Font.GothamBold
		brandSub.TextSize = isMob and 9 or 10
		brandSub.TextTruncate = Enum.TextTruncate.AtEnd
		brandSub.Parent = brandBox

		hLine(brandBox, 1, -1, Theme.Border)

		local sideFooter = Instance.new("Frame")
		sideFooter.Size = UDim2.new(1, 0, 0, isMob and 42 or 54)
		sideFooter.Position = UDim2.new(0, 0, 1, isMob and -42 or -54)
		sideFooter.BackgroundTransparency = 1
		sideFooter.Parent = sidebar
		hLine(sideFooter, 0, 0, Theme.Border)

		local sideStatusLbl = Instance.new("TextLabel")
		sideStatusLbl.Size = UDim2.new(1, -24, 0, 18)
		sideStatusLbl.Position = UDim2.fromOffset(isMob and 8 or 14, isMob and 5 or 8)
		sideStatusLbl.BackgroundTransparency = 1
		sideStatusLbl.Text = "สถานะ: พร้อมใช้งาน"
		sideStatusLbl.TextColor3 = Theme.TextMuted
		sideStatusLbl.TextXAlignment = Enum.TextXAlignment.Left
		sideStatusLbl.Font = Enum.Font.GothamMedium
		sideStatusLbl.TextSize = isMob and 10 or 12
		sideStatusLbl.TextTruncate = Enum.TextTruncate.AtEnd
		sideStatusLbl.Parent = sideFooter

		local sideDot = Instance.new("Frame")
		sideDot.Size = UDim2.fromOffset(7, 7)
		sideDot.Position = UDim2.new(1, -14, 0, isMob and 10 or 15)
		sideDot.BackgroundColor3 = Theme.AccentGlow
		sideDot.BorderSizePixel = 0
		sideDot.Parent = sideFooter
		round(sideDot, 4)

		local sideUserLbl = Instance.new("TextLabel")
		sideUserLbl.Size = UDim2.new(1, -16, 0, 16)
		sideUserLbl.Position = UDim2.fromOffset(isMob and 8 or 14, isMob and 22 or 29)
		sideUserLbl.BackgroundTransparency = 1
		sideUserLbl.Text = "ผู้ใช้: " .. tostring(lp.Name)
		sideUserLbl.TextColor3 = Theme.TextMuted
		sideUserLbl.TextXAlignment = Enum.TextXAlignment.Left
		sideUserLbl.Font = Enum.Font.Gotham
		sideUserLbl.TextSize = isMob and 10 or 12
		sideUserLbl.TextTruncate = Enum.TextTruncate.AtEnd
		sideUserLbl.Parent = sideFooter

		local navScroll = Instance.new("ScrollingFrame")
		navScroll.Size = UDim2.new(1, -1, 1, isMob and -98 or -124)
		navScroll.Position = UDim2.fromOffset(0, isMob and 55 or 69)
		navScroll.BackgroundTransparency = 1
		navScroll.BorderSizePixel = 0
		navScroll.ScrollBarThickness = 3
		navScroll.ScrollBarImageColor3 = Theme.ChromeDark
		navScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		navScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
		navScroll.Parent = sidebar

		local navLay = Instance.new("UIListLayout")
		navLay.SortOrder = Enum.SortOrder.LayoutOrder
		navLay.Padding = UDim.new(0, 3)
		navLay.Parent = navScroll

		local navPad = Instance.new("UIPadding")
		navPad.PaddingTop = UDim.new(0, 8)
		navPad.PaddingBottom = UDim.new(0, 8)
		navPad.PaddingLeft = UDim.new(0, 6)
		navPad.PaddingRight = UDim.new(0, 6)
		navPad.Parent = navScroll

		local mainArea = Instance.new("Frame")
		mainArea.Size = UDim2.new(1, -sideW, 1, 0)
		mainArea.Position = UDim2.fromOffset(sideW, 0)
		mainArea.BackgroundTransparency = 1
		mainArea.ClipsDescendants = true
		mainArea.Parent = win

		local topHeader = Instance.new("Frame")
		topHeader.Size = UDim2.new(1, 0, 0, topH)
		topHeader.BackgroundTransparency = 1
		topHeader.Parent = mainArea
		hLine(topHeader, 1, -1, Theme.Border)

		local headerTitle = Instance.new("TextLabel")
		headerTitle.Size = UDim2.new(1, isMob and -216 or -264, 0, isMob and 22 or 26)
		headerTitle.Position = UDim2.fromOffset(isMob and 12 or 18, isMob and 6 or 11)
		headerTitle.BackgroundTransparency = 1
		headerTitle.Text = "ตกปลาอัตโนมัติ"
		headerTitle.TextColor3 = Theme.ChromeBright
		headerTitle.TextXAlignment = Enum.TextXAlignment.Left
		headerTitle.Font = Enum.Font.GothamBold
		headerTitle.TextSize = isMob and 15 or 19
		headerTitle.TextTruncate = Enum.TextTruncate.AtEnd
		headerTitle.Parent = topHeader

		local headerMeta = Instance.new("Frame")
		headerMeta.Size = UDim2.new(1, isMob and -16 or -130, 0, 20)
		headerMeta.Position = UDim2.fromOffset(isMob and 12 or 18, isMob and 30 or 39)
		headerMeta.BackgroundTransparency = 1
		headerMeta.ClipsDescendants = true
		headerMeta.Parent = topHeader

		local metaLay = Instance.new("UIListLayout")
		metaLay.FillDirection = Enum.FillDirection.Horizontal
		metaLay.VerticalAlignment = Enum.VerticalAlignment.Center
		metaLay.SortOrder = Enum.SortOrder.LayoutOrder
		metaLay.Padding = UDim.new(0, 8)
		metaLay.Parent = headerMeta

		local activeBadge = Instance.new("Frame")
		activeBadge.LayoutOrder = 1
		activeBadge.Size = UDim2.fromOffset(74, 20)
		activeBadge.BackgroundColor3 = Theme.BadgeBg
		activeBadge.BorderSizePixel = 0
		activeBadge.Parent = headerMeta
		round(activeBadge, 10)
		border(activeBadge, Theme.BadgeBorder, 1)

		local badgeDot = Instance.new("Frame")
		badgeDot.Size = UDim2.fromOffset(5, 5)
		badgeDot.Position = UDim2.new(0, 8, 0.5, -2)
		badgeDot.BackgroundColor3 = Theme.AccentGlow
		badgeDot.BorderSizePixel = 0
		badgeDot.Parent = activeBadge
		round(badgeDot, 3)

		local badgeTxt = Instance.new("TextLabel")
		badgeTxt.Size = UDim2.new(1, -18, 1, 0)
		badgeTxt.Position = UDim2.fromOffset(17, 0)
		badgeTxt.BackgroundTransparency = 1
		badgeTxt.Text = "พร้อม"
		badgeTxt.TextColor3 = Theme.ChromeBright
		badgeTxt.TextXAlignment = Enum.TextXAlignment.Left
		badgeTxt.Font = Enum.Font.GothamBold
		badgeTxt.TextSize = 11
		badgeTxt.Parent = activeBadge

		local headerSub = Instance.new("TextLabel")
		headerSub.LayoutOrder = 2
		headerSub.Size = UDim2.new(1, -84, 1, 0)
		headerSub.BackgroundTransparency = 1
		headerSub.Text = "ตกปลา · ขายปลา · เรือโซนโชค +30%"
		headerSub.TextColor3 = Theme.TextMuted
		headerSub.TextXAlignment = Enum.TextXAlignment.Left
		headerSub.Font = Enum.Font.GothamMedium
		headerSub.TextSize = 12
		headerSub.TextTruncate = Enum.TextTruncate.AtEnd
		headerSub.Parent = headerMeta

		local function makeWinBtn(txt, xOff, hoverCol)
			local b = Instance.new("TextButton")
			b.Size = UDim2.fromOffset(26, 24)
			b.Position = UDim2.new(1, xOff, 0, 12)
			b.BackgroundColor3 = Theme.ControlBg
			b.BackgroundTransparency = 0.45
			b.Text = txt
			b.TextColor3 = Theme.TextMuted
			b.Font = Enum.Font.GothamBold
			b.TextSize = 12
			b.AutoButtonColor = false
			b.Parent = topHeader
			round(b, 6)
			border(b, Theme.Border, 1)
			S.trackConn(b.MouseEnter:Connect(function()
				local ti = TweenInfo.new(0.14, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				TweenService:Create(b, ti, { BackgroundTransparency = 0, BackgroundColor3 = hoverCol or Theme.ControlHover }):Play()
				TweenService:Create(b, ti, { TextColor3 = Theme.ChromeBright }):Play()
			end))
			S.trackConn(b.MouseLeave:Connect(function()
				local ti = TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				TweenService:Create(b, ti, { BackgroundTransparency = 0.45, BackgroundColor3 = Theme.ControlBg }):Play()
				TweenService:Create(b, ti, { TextColor3 = Theme.TextMuted }):Play()
			end))
			return b
		end

		local hideBtn = makeWinBtn("—", isMob and -68 or -66, Theme.ControlHover)
		local closeBtn = makeWinBtn("×", isMob and -34 or -36, Theme.Danger)
		if isMob then
			hideBtn.Size = UDim2.fromOffset(30, 24)
			closeBtn.Size = UDim2.fromOffset(30, 24)
			hideBtn.Position = UDim2.new(1, -68, 0, 6)
			closeBtn.Position = UDim2.new(1, -34, 0, 6)
		end

		local modePills, switchViewMode, pillBarRef = {}, nil, nil
		do
			local pillBar = Instance.new("Frame")
			pillBarRef = pillBar
			pillBar.Size = UDim2.fromOffset(isMob and 126 or 172, isMob and 24 or 26)
			pillBar.Position = UDim2.new(1, isMob and -198 or -248, 0, isMob and 6 or 11)
			pillBar.BackgroundColor3 = Theme.SidebarBg
			pillBar.BorderSizePixel = 0
			pillBar.Parent = topHeader
			round(pillBar, 7)
			border(pillBar, Theme.Border, 1)

			local pLay = Instance.new("UIListLayout")
			pLay.FillDirection = Enum.FillDirection.Horizontal
			pLay.HorizontalAlignment = Enum.HorizontalAlignment.Center
			pLay.VerticalAlignment = Enum.VerticalAlignment.Center
			pLay.Padding = UDim.new(0, isMob and 2 or 3)
			pLay.Parent = pillBar

			for idx, mName in ipairs({ "Home", "Page", "About" }) do
				local pb = Instance.new("TextButton")
				pb.LayoutOrder = idx
				pb.Size = UDim2.fromOffset(isMob and 39 or 53, isMob and 18 or 20)
				pb.BackgroundColor3 = Theme.ControlHover
				pb.BackgroundTransparency = (mName == "Page") and 0 or 1
				pb.Text = mName
				pb.TextColor3 = (mName == "Page") and Theme.ChromeBright or Theme.TextMuted
				pb.Font = Enum.Font.GothamBold
				pb.TextSize = isMob and 10 or 11
				pb.AutoButtonColor = false
				pb.Parent = pillBar
				round(pb, 5)
				modePills[mName] = pb
			end
		end

		local contentHost = Instance.new("Frame")
		contentHost.Size = UDim2.new(1, isMob and -16 or -24, 1, -(topContentY + botH + 4))
		contentHost.Position = UDim2.fromOffset(isMob and 8 or 12, topContentY)
		contentHost.BackgroundTransparency = 1
		contentHost.ClipsDescendants = true
		contentHost.Parent = mainArea

		local contentScale = Instance.new("UIScale")
		contentScale.Scale = 1
		contentScale.Parent = contentHost

		local bottomBar = Instance.new("Frame")
		bottomBar.Size = UDim2.new(1, 0, 0, botH)
		bottomBar.Position = UDim2.new(0, 0, 1, -botH)
		bottomBar.BackgroundTransparency = 1
		bottomBar.Parent = mainArea
		hLine(bottomBar, 0, 0, Theme.Border)

		local teleLbl = Instance.new("TextLabel")
		teleLbl.Size = UDim2.new(1, isMob and -72 or -138, 1, 0)
		teleLbl.Position = UDim2.fromOffset(isMob and 10 or 16, 0)
		teleLbl.BackgroundTransparency = 1
		teleLbl.Text = "Ping: ?ms  •  FPS: 60  •  พร้อม"
		teleLbl.TextColor3 = Theme.TextMuted
		teleLbl.TextXAlignment = Enum.TextXAlignment.Left
		teleLbl.Font = Enum.Font.GothamMedium
		teleLbl.TextSize = isMob and 10 or 12
		teleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		teleLbl.Parent = bottomBar

		local keyStatusLbl = Instance.new("TextLabel")
		keyStatusLbl.Name = "KeyStatusLabel"
		keyStatusLbl.Size = UDim2.fromOffset(isMob and 140 or 220, botH)
		keyStatusLbl.AnchorPoint = Vector2.new(1, 0)
		keyStatusLbl.Position = UDim2.new(1, -10, 0, 0)
		keyStatusLbl.BackgroundTransparency = 1
		keyStatusLbl.Text = "สถานะ : กำลังตรวจสอบ"
		keyStatusLbl.TextColor3 = Theme.ChromeMid
		keyStatusLbl.TextXAlignment = Enum.TextXAlignment.Right
		keyStatusLbl.Font = Enum.Font.GothamBold
		keyStatusLbl.TextSize = isMob and 10 or 11
		keyStatusLbl.Parent = bottomBar

		local lastKeyStatusText = ""
		local lastReserveRight = 0
		local function formatKeyStatusText()
			if not S.State.KeyVerified then
				return "สถานะ : กำลังตรวจสอบ"
			end
			local exp = tonumber(S.State.KeyExpiresAt) or 0
			if exp <= 0 then
				return "สถานะ : ถาวร"
			end
			local left = math.max(0, math.floor(exp - os.time()))
			if left <= 0 then
				return "สถานะ : หมดอายุ"
			end
			local d = math.floor(left / 86400)
			local h = math.floor((left % 86400) / 3600)
			local m = math.floor((left % 3600) / 60)
			local s = left % 60
			if d > 0 then
				return string.format("สถานะ : %d วัน %02d:%02d:%02d", d, h, m, s)
			end
			return string.format("สถานะ : %02d:%02d:%02d", h, m, s)
		end

		function MenuUi.UpdateKeyStatus()
			if not S.alive or not menuGui or not menuGui.Parent or not win.Visible then
				return
			end
			local nextText = formatKeyStatusText()
			if nextText ~= lastKeyStatusText then
				lastKeyStatusText = nextText
				keyStatusLbl.Text = nextText
			end
			local measuredW = math.ceil(keyStatusLbl.TextBounds.X)
			local minRes = isMob and 72 or 90
			local reserveRight = math.max(minRes, (measuredW > 0 and measuredW or minRes) + 20)
			if reserveRight ~= lastReserveRight then
				lastReserveRight = reserveRight
				teleLbl.Size = UDim2.new(1, -((isMob and 10 or 16) + reserveRight), 1, 0)
			end
		end

		local tabSpecs = {
			{ id = 1, nav = "ตกปลา (ไอ้เบ๊ปลา)", title = "ตกปลาอัตโนมัติ · สายเบ๊", sub = "ตกปลา · ขายปลา · เรือโซนโชค +30%", build = TabBuilders.Fish },
			{ id = 2, nav = "ขุดแร่ (ขุดเหมือนหมา)", title = "ขุดแร่อัตโนมัติ (ถ้ำแร่)", sub = "ฟาร์มแร่ถ้ำ · ทองแดง เหล็ก ทอง เพชร มรกต", build = TabBuilders.Mine },
			{ id = 3, nav = "เหมืองผาแดง (ขี้กาก)", title = "ฟาร์มเหมืองผาแดง", sub = "แร่ผาแดง · ออโต้ตีบวกอีเต้อ", build = TabBuilders.RedCliff },
			{ id = 4, nav = "ตัดไม้-นา (ชาวนาควาย)", title = "ตัดไม้ · กวาดลาน · นาข้าว", sub = "ตัดต้นสน · กวาดลานวัด · ปลูก/เกี่ยวข้าว", build = TabBuilders.Jobs },
			{ id = 5, nav = "งานฟาร์ม (ไอ้ขี้เกียจ)", title = "งานฟาร์มอัตโนมัติ", sub = "ไซดักปลา · เก็บสมุนไพร · ดูแลช้าง · ขุดหลุมศพ", build = TabBuilders.FarmJobs },
			{ id = 6, nav = "ล่าสัตว์ (พรานกาก)", title = "ล่าสัตว์อัตโนมัติ", sub = "หมูป่า · เสือ · จระเข้ · ผีเปรต · อาวุธ & เอาตัวรอด", build = TabBuilders.Hunting },
			{ id = 7, nav = "ฝึก & สมาธิ (ไอ้อ่อน)", title = "ฝึกวิชากาย · อาคม · สมาธิ", sub = "ฝึกโรงฝึก · ร่ายอาคม · นั่งสมาธิ · กินน้ำ/ข้าว", build = TabBuilders.TrainMed },
			{ id = 8, nav = "ต่อสู้-ESP (ตีนผี)", title = "ต่อสู้ & มองทะลุ (ESP)", sub = "ช่วยเล็ง · มองทะลุ · เดินเร็ว", build = TabBuilders.CombatEsp },
			{ id = 9, nav = "ขาย & โค้ด (ขอทาน)", title = "ขายของ · พ่อค้าเร่ · แลกโค้ด", sub = "ขายของ · ลงทุน 1M · รางวัลรายวัน · โค้ด", build = TabBuilders.ShopCode },
			{ id = 10, nav = "วาร์ป (ขาลาก)", title = "วาร์ป & เดินทาง", sub = "ทวีนม้า/ขี่ม้า · เรือ · จุดสำคัญทั่วแมพ", build = TabBuilders.Travel },
			{ id = 11, nav = "ภาพ & ระบบ (เครื่องเน่า)", title = "ปรับภาพ & ความปลอดภัย", sub = "ปรับภาพ · ปลอมชื่อ · กันแอดมิน · ตั้งค่า", build = TabBuilders.VisualSys },
		}

		local tabPages, navRefs, activeTab = {}, {}, 1
		local homePage, aboutPage

		do
			local function mkCard(parent, pos, size)
				local f = Instance.new("Frame")
				f.Position = pos
				f.Size = size
				f.BackgroundColor3 = Theme.PanelBg
				f.BorderSizePixel = 0
				f.Parent = parent
				round(f, 10)
				border(f, Theme.Border, 1)
				return f
			end
			local function mkLbl(parent, text, pos, size, font, tsize, col, xalign)
				local l = Instance.new("TextLabel")
				l.Position = pos
				l.Size = size
				l.BackgroundTransparency = 1
				l.Text = text
				l.Font = font or Enum.Font.GothamMedium
				l.TextSize = tsize or 12
				l.TextColor3 = col or Theme.TextMain
				l.TextXAlignment = xalign or Enum.TextXAlignment.Left
				l.TextWrapped = true
				l.Parent = parent
				return l
			end

			homePage = Instance.new("Frame")
			homePage.Size = UDim2.fromScale(1, 1)
			homePage.BackgroundTransparency = 1
			homePage.Visible = false
			homePage.Parent = contentHost

			local hero = mkCard(homePage, UDim2.fromOffset(0, 0), isMob and UDim2.new(1, 0, 0.62, -4) or UDim2.new(1, 0, 0.56, -5))
			mkLbl(hero, "WELCOME TO", UDim2.fromOffset(isMob and 12 or 22, isMob and 8 or 16), UDim2.new(1, -24, 0, 14), Enum.Font.GothamBold, isMob and 9 or 11, Theme.TextMuted)
			mkLbl(hero, "สคริปขี้กาก HUB  •  ไอ้ก๊อป SSS", UDim2.fromOffset(isMob and 12 or 22, isMob and 20 or 34), UDim2.new(1, -24, 0, isMob and 24 or 34), Enum.Font.GothamBlack, isMob and 17 or 25, Theme.ChromeBright)
			if not isMob then
				local heroSub = mkLbl(hero, "ยกสคริปเขามาทั้งดุ้น แปะชื่อตัวเองซะงั้น — ไอ้หน้าด้าน 🤡", UDim2.fromOffset(22, 72), UDim2.new(1, -44, 0, 26), Enum.Font.GothamMedium, 13, Theme.TextMuted)
				heroSub.LineHeight = 1.18
			end

			local goFarmBtn = Instance.new("TextButton")
			goFarmBtn.Size = isMob and UDim2.new(0.48, -10, 0, 26) or UDim2.fromOffset(146, 34)
			goFarmBtn.Position = isMob and UDim2.new(0, 10, 1, -60) or UDim2.new(0, 22, 1, -50)
			goFarmBtn.BackgroundColor3 = Theme.ChromeBright
			goFarmBtn.Text = isMob and "เปิดเมนูฟาร์ม →" or "เปิดเมนูฟาร์ม  →"
			goFarmBtn.TextColor3 = Color3.fromRGB(14, 14, 18)
			goFarmBtn.Font = Enum.Font.GothamBold
			goFarmBtn.TextSize = isMob and 11 or 13
			goFarmBtn.AutoButtonColor = false
			goFarmBtn.Parent = hero
			round(goFarmBtn, 7)
			attachBtnHover(goFarmBtn, Theme.ChromeBright, Color3.fromRGB(224, 224, 232))
			bindTap(goFarmBtn, function()
				if switchViewMode then switchViewMode("Page") end
			end)

			local saveQuickBtn = Instance.new("TextButton")
			saveQuickBtn.Size = isMob and UDim2.new(0.48, -10, 0, 26) or UDim2.fromOffset(118, 34)
			saveQuickBtn.Position = isMob and UDim2.new(0.5, 4, 1, -60) or UDim2.new(0, 176, 1, -50)
			saveQuickBtn.BackgroundColor3 = Theme.ControlBg
			saveQuickBtn.Text = "บันทึก Config"
			saveQuickBtn.TextColor3 = Theme.TextMain
			saveQuickBtn.Font = Enum.Font.GothamBold
			saveQuickBtn.TextSize = isMob and 11 or 12
			saveQuickBtn.AutoButtonColor = false
			saveQuickBtn.Parent = hero
			round(saveQuickBtn, 7)
			border(saveQuickBtn, Theme.ControlBorder, 1)
			attachBtnHover(saveQuickBtn, Theme.ControlBg, Theme.ControlHover)
			bindTap(saveQuickBtn, function()
				S.save()
				S.VUI.notify("บันทึกการตั้งค่าแล้ว!", 2.5)
			end)

			local shareQuickBtn = Instance.new("TextButton")
			shareQuickBtn.Size = isMob and UDim2.new(0.48, -10, 0, 26) or UDim2.fromOffset(112, 34)
			shareQuickBtn.Position = isMob and UDim2.new(0, 10, 1, -30) or UDim2.new(0, 302, 1, -50)
			shareQuickBtn.BackgroundColor3 = Theme.ControlBg
			shareQuickBtn.Text = "แชร์ Config"
			shareQuickBtn.TextColor3 = Theme.ChromeBright
			shareQuickBtn.Font = Enum.Font.GothamBold
			shareQuickBtn.TextSize = isMob and 11 or 12
			shareQuickBtn.AutoButtonColor = false
			shareQuickBtn.Parent = hero
			round(shareQuickBtn, 7)
			border(shareQuickBtn, Theme.ControlBorder, 1)
			attachBtnHover(shareQuickBtn, Theme.ControlBg, Theme.ControlHover)
			bindTap(shareQuickBtn, function()
				local code = S.exportConfig()
				if code and Exec.setclipboard(code) then
					S.VUI.notify("คัดลอกโค้ด Config แล้ว! แชร์ได้เลย", 3)
				elseif code then
					S.VUI.notify("ไปที่แท็บ ภาพ & ระบบ เพื่อคัดลอกโค้ด Config", 3)
				end
			end)

			local resetQuickBtn = Instance.new("TextButton")
			resetQuickBtn.Size = isMob and UDim2.new(0.48, -10, 0, 26) or UDim2.fromOffset(116, 34)
			resetQuickBtn.Position = isMob and UDim2.new(0.5, 4, 1, -30) or UDim2.new(0, 422, 1, -50)
			resetQuickBtn.BackgroundColor3 = Color3.fromRGB(64, 24, 30)
			resetQuickBtn.Text = "รีเซ็ต Default"
			resetQuickBtn.TextColor3 = Theme.ChromeBright
			resetQuickBtn.Font = Enum.Font.GothamBold
			resetQuickBtn.TextSize = isMob and 11 or 12
			resetQuickBtn.AutoButtonColor = false
			resetQuickBtn.Parent = hero
			round(resetQuickBtn, 7)
			border(resetQuickBtn, Theme.Danger, 1)
			attachBtnHover(resetQuickBtn, Color3.fromRGB(64, 24, 30), Theme.Danger)
			bindTap(resetQuickBtn, function()
				S.resetConfig(true)
				S.VUI.notify("รีเซ็ตการตั้งค่าทั้งหมดกลับเป็น Default แล้ว!", 3)
			end)

			local infoYScale = isMob and 0.62 or 0.56
			local infoHScale = isMob and 0.38 or 0.44
			local infoLeft = mkCard(homePage, UDim2.new(0, 0, infoYScale, 4), UDim2.new(0.5, -4, infoHScale, -4))
			mkLbl(infoLeft, "ข้อมูลผู้เล่น", UDim2.fromOffset(isMob and 10 or 16, isMob and 6 or 12), UDim2.new(1, -20, 0, 18), Enum.Font.GothamBold, isMob and 12 or 14, Theme.ChromeBright)
			local infoLeftBody = mkLbl(infoLeft, "ชื่อ: " .. tostring(lp.Name) .. "\nMap: SUWANA", UDim2.fromOffset(isMob and 10 or 16, isMob and 26 or 40), UDim2.new(1, -20, 1, isMob and -28 or -50), Enum.Font.GothamMedium, isMob and 11 or 13, Theme.TextMuted)
			infoLeftBody.LineHeight = 1.2

			local infoRight = mkCard(homePage, UDim2.new(0.5, 4, infoYScale, 4), UDim2.new(0.5, -4, infoHScale, -4))
			mkLbl(infoRight, isMob and "ชุมชน" or "DISCORD  •  สคริปขี้กาก", UDim2.fromOffset(isMob and 10 or 16, isMob and 6 or 13), UDim2.new(1, -20, 0, 18), Enum.Font.GothamBold, isMob and 12 or 14, Theme.ChromeBright)
			if not isMob then
				mkLbl(infoRight, "discord.gg/rBRvcQFMfb", UDim2.fromOffset(16, 37), UDim2.new(1, -32, 0, 18), Enum.Font.GothamMedium, 12, Theme.TextMuted)
			end

			local dcBtn = Instance.new("TextButton")
			dcBtn.Size = UDim2.new(1, isMob and -20 or -32, 0, isMob and 26 or 34)
			dcBtn.Position = UDim2.new(0, isMob and 10 or 16, 1, isMob and -32 or -48)
			dcBtn.BackgroundColor3 = Color3.fromRGB(88, 101, 242)
			dcBtn.Text = isMob and "Discord →" or "คัดลอกลิงก์ Discord  →"
			dcBtn.TextColor3 = Color3.new(1, 1, 1)
			dcBtn.Font = Enum.Font.GothamBold
			dcBtn.TextSize = isMob and 11 or 13
			dcBtn.AutoButtonColor = false
			dcBtn.Parent = infoRight
			round(dcBtn, 8)
			attachBtnHover(dcBtn, Color3.fromRGB(88, 101, 242), Color3.fromRGB(108, 120, 255))
			bindTap(dcBtn, function()
				Exec.setclipboard("https://discord.gg/rBRvcQFMfb")
				S.VUI.notify("คัดลอกลิงก์ Discord แล้ว!", 2.5)
			end)

			aboutPage = Instance.new("Frame")
			aboutPage.Size = UDim2.fromScale(1, 1)
			aboutPage.BackgroundTransparency = 1
			aboutPage.Visible = false
			aboutPage.Parent = contentHost

			local aboutCard = mkCard(aboutPage, UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1))
			local abScroll = Instance.new("ScrollingFrame")
			abScroll.Size = UDim2.new(1, -24, 1, -24)
			abScroll.Position = UDim2.fromOffset(12, 12)
			abScroll.BackgroundTransparency = 1
			abScroll.BorderSizePixel = 0
			abScroll.ScrollBarThickness = 4
			abScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
			abScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
			abScroll.Parent = aboutCard
			local abLay = Instance.new("UIListLayout")
			abLay.SortOrder = Enum.SortOrder.LayoutOrder
			abLay.Padding = UDim.new(0, 8)
			abLay.Parent = abScroll

			local function abLine(txt, col, font, tsize, h)
				local l = Instance.new("TextLabel")
				l.LayoutOrder = #abScroll:GetChildren()
				l.Size = UDim2.new(1, -8, 0, h or 20)
				l.BackgroundTransparency = 1
				l.Text = txt
				l.TextColor3 = col or Theme.TextMuted
				l.Font = font or Enum.Font.GothamMedium
				l.TextSize = tsize or 13
				l.LineHeight = 1.2
				l.TextXAlignment = Enum.TextXAlignment.Left
				l.TextWrapped = true
				l.AutomaticSize = Enum.AutomaticSize.Y
				l.Parent = abScroll
				return l
			end
			abLine("เวอร์ชันขี้โม้  •  สคริปขี้กาก HUB", Theme.ChromeBright, Enum.Font.GothamBlack, 18, 26)
			abLine("OBSIDIAN CHROME ULTRA  |  ปุ่มลัด: [RightShift] ซ่อน/เปิด  |  ลากหัวข้อเมนูเพื่อย้ายหน้าต่างได้อิสระ", Theme.TextMuted, Enum.Font.GothamMedium, 13, 22)

			abLine(" ", Theme.TextMuted, Enum.Font.GothamMedium, 6, 8)
			abLine("สรุปการอัปเดตล่าสุด (Changelog)", Theme.ChromeBright, Enum.Font.GothamBold, 15, 22)

			local fixCol = Color3.fromRGB(248, 113, 113)
			local addCol = Color3.fromRGB(74, 222, 128)
			abLine("— [แก้ไข / Fixed] —", Theme.TextPrimary, Enum.Font.GothamBold, 13, 20)
			abLine("- [แก้ไข] ระบบทวีนไกล (สไลด์ตามแนวเขา, ไม่ทะลุ/ค้างใต้ภูเขา, ไม่ดึงกลับ, ไม่ปีนต้นไม้)", fixCol, Enum.Font.GothamMedium, 13, 20)
			abLine("- [แก้ไข] แก้เดินเข้าถ้ำแร่อัตโนมัติ, แก้ติดหลุมริมน้ำ, และแก้หมุนม้ากับที่เวลาเจอรั้ว", fixCol, Enum.Font.GothamMedium, 13, 20)
			abLine("- [แก้ไข] ระบบขุดศพ (Grave), งานฟาร์ม (เหมือง/ไม้/ข้าว/กับดัก/สมุนไพร/ช้าง/กวาดลาน/ฝึกกาย) และล่าสัตว์ใต้น้ำ", fixCol, Enum.Font.GothamMedium, 13, 20)
			abLine("- [แก้ไข] ระบบ Aimbot ล็อกเฉพาะสัตว์/ผี และแก้สถานะค้าง 'หยุดทำงาน/หยุดเดินทาง' เมื่อสลับโหมด", fixCol, Enum.Font.GothamMedium, 13, 20)
			abLine("- [แก้ไข] ปรับฟอนต์ภาษาไทยให้คมชัด อ่านง่าย และไม่ตัดข้อความในช่องพิมพ์", fixCol, Enum.Font.GothamMedium, 13, 20)

			abLine(" ", Theme.TextMuted, Enum.Font.GothamMedium, 6, 8)
			abLine("— [เพิ่มเติม / Added] —", Theme.TextPrimary, Enum.Font.GothamBold, 13, 20)
			abLine("+ [เพิ่ม] ระบบไต่หน้าผา Terrain อัตโนมัติเมื่อติดหลุมหรือมุมอับ (cliffClimb) + Pathfinding ข้ามรั้ว", addCol, Enum.Font.GothamMedium, 13, 20)
			abLine("+ [เพิ่ม] แอนิเมชันย้ายหน้าต่างและเปลี่ยนหมวดหมู่ UI แบบสมูธ (OBSIDIAN CHROME v2.0)", addCol, Enum.Font.GothamMedium, 13, 20)
			abLine("+ [เพิ่ม] ระบบแชร์ / นำเข้า Config (KIGAK1) และปุ่มรีเซ็ตค่าเป็น Default ใหม่ (TweenSpeed 50, HorseSpeed 100)", addCol, Enum.Font.GothamMedium, 13, 20)
			abLine("- [แก้ไข] รองรับมือถือ 100% (Touch UI/สไลเดอร์/ปุ่มไม่ทับ HUD เกม, AutoFish Touch, กิน/ดื่มครบทุกเมนู, InfStamina/WalkBoost, ลงม้า, ทวีนจุดตกปลาไม่เดินวน)", fixCol, Enum.Font.GothamMedium, 13, 20)
		end

		local switchSeq, lastViewKey, lastSlideOrd = 0, "Page:1", 1
		switchViewMode = function(modeName)
			switchSeq = switchSeq + 1
			local mySeq = switchSeq
			local ti = TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			for mName, pb in pairs(modePills) do
				local on = (mName == modeName)
				TweenService:Create(pb, ti, {
					BackgroundTransparency = on and 0 or 1,
					TextColor3 = on and Theme.ChromeBright or Theme.TextMuted,
				}):Play()
			end
			local newKey = modeName == "Page" and ("Page:" .. tostring(activeTab)) or modeName
			local newOrd = (modeName == "Home") and 0 or ((modeName == "About") and 99 or activeTab)
			local changed = (newKey ~= lastViewKey)
			local dir = (newOrd >= lastSlideOrd) and 1 or -1
			lastViewKey, lastSlideOrd = newKey, newOrd

			homePage.Visible = (modeName == "Home")
			aboutPage.Visible = (modeName == "About")
			for _, s in ipairs(tabSpecs) do
				tabPages[s.id].frame.Visible = (modeName == "Page" and s.id == activeTab)
			end
			if changed then
				local enterTi = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				local xOffC = isMob and 8 or 12
				local hOffX = isMob and 12 or 18
				local htY = isMob and 6 or 11
				local hmY = isMob and 30 or 39
				if not isMob then contentScale.Scale = 0.968 end
				contentHost.Position = (modeName == "Page" and dir ~= 0)
					and UDim2.fromOffset(xOffC + dir * 24, topContentY)
					or UDim2.fromOffset(xOffC, topContentY + 14)
				if not isMob then TweenService:Create(contentScale, enterTi, { Scale = 1 }):Play() end
				TweenService:Create(contentHost, enterTi, { Position = UDim2.fromOffset(xOffC, topContentY) }):Play()
				headerTitle.Position = UDim2.fromOffset(hOffX + 8, htY)
				headerMeta.Position = UDim2.fromOffset(hOffX + 8, hmY)
				TweenService:Create(headerTitle, enterTi, { Position = UDim2.fromOffset(hOffX, htY) }):Play()
				TweenService:Create(headerMeta, enterTi, { Position = UDim2.fromOffset(hOffX, hmY) }):Play()
			end
			if modeName == "Home" then
				headerTitle.Text = "สคริปขี้กาก HUB  •  HOME"
				headerSub.Text = "หน้าหลัก · ข้อมูลผู้เล่น & ชุมชน Discord"
				activeBadge.Visible = false
			elseif modeName == "About" then
				headerTitle.Text = "ABOUT  •  ULTRA VERSION"
				headerSub.Text = "เวอร์ชัน ULTRA VERSION · OBSIDIAN CHROME v3.0"
				activeBadge.Visible = false
			else
				activeBadge.Visible = true
				for _, s in ipairs(tabSpecs) do
					if s.id == activeTab then
						headerTitle.Text = s.title
						headerSub.Text = s.sub
						break
					end
				end
			end
			if mySeq == switchSeq and modeName == "Page" then
				local p = tabPages[activeTab]
				if p then
					for _, fn in ipairs(p.left.closeDropdowns) do pcall(fn) end
					for _, fn in ipairs(p.right.closeDropdowns) do pcall(fn) end
				end
			end
		end

		for mName, pb in pairs(modePills) do
			bindTap(pb, function() switchViewMode(mName) end)
		end

		for i, spec in ipairs(tabSpecs) do
			local page = Instance.new("Frame")
			page.Size = UDim2.fromScale(1, 1)
			page.BackgroundTransparency = 1
			page.Visible = (i == 1)
			page.Parent = contentHost

			local leftPanel = isMob and UiKit.CreatePanel(page, 0, 0, 1, 0) or UiKit.CreatePanel(page, 0, 0, 0.5, -6)
			local rightPanel = isMob and leftPanel or UiKit.CreatePanel(page, 0.5, 6, 0.5, -6)
			local okBuild, errBuild = pcall(spec.build, leftPanel, rightPanel)
			if not okBuild then warn("[สคริปขี้กาก] Tab build error (" .. tostring(spec.nav) .. "): " .. tostring(errBuild)) end
			tabPages[spec.id] = { frame = page, left = leftPanel, right = rightPanel, spec = spec }

			local navBtn = Instance.new("TextButton")
			navBtn.LayoutOrder = i
			navBtn.Size = UDim2.new(1, 0, 0, isMob and 32 or 36)
			navBtn.BackgroundColor3 = Theme.ActiveNav
			navBtn.BackgroundTransparency = (i == 1) and 0.05 or 1
			navBtn.BorderSizePixel = 0
			navBtn.Text = ""
			navBtn.AutoButtonColor = false
			navBtn.Parent = navScroll
			round(navBtn, 7)

			local bar = Instance.new("Frame")
			bar.AnchorPoint = Vector2.new(0, 0.5)
			bar.Size = UDim2.new(0, 3, 0, (i == 1) and 18 or 0)
			bar.Position = UDim2.new(0, 5, 0.5, 0)
			bar.BackgroundColor3 = Theme.Accent
			bar.BorderSizePixel = 0
			bar.Visible = (i == 1)
			bar.Parent = navBtn
			round(bar, 2)

			local nLbl = Instance.new("TextLabel")
			nLbl.Size = UDim2.new(1, -18, 1, 0)
			nLbl.Position = UDim2.fromOffset(isMob and 13 or 15, 0)
			nLbl.BackgroundTransparency = 1
			nLbl.Text = spec.nav
			nLbl.TextColor3 = (i == 1) and Theme.ChromeBright or Theme.TextMuted
			nLbl.TextXAlignment = Enum.TextXAlignment.Left
			nLbl.Font = (i == 1) and Enum.Font.GothamBold or Enum.Font.GothamMedium
			nLbl.TextSize = isMob and 12 or 14
			nLbl.TextTruncate = Enum.TextTruncate.AtEnd
			nLbl.Parent = navBtn

			navRefs[spec.id] = { btn = navBtn, bar = bar, lbl = nLbl }

			S.trackConn(navBtn.MouseEnter:Connect(function()
				if activeTab ~= spec.id then
					TweenService:Create(navBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad), { BackgroundTransparency = 0.55 }):Play()
					TweenService:Create(nLbl, TweenInfo.new(0.14, Enum.EasingStyle.Quad), { Position = UDim2.fromOffset(isMob and 16 or 18, 0) }):Play()
				end
			end))
			S.trackConn(navBtn.MouseLeave:Connect(function()
				if activeTab ~= spec.id then
					TweenService:Create(navBtn, TweenInfo.new(0.16, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 }):Play()
					TweenService:Create(nLbl, TweenInfo.new(0.16, Enum.EasingStyle.Quad), { Position = UDim2.fromOffset(isMob and 13 or 15, 0) }):Play()
				end
			end))

			bindTap(navBtn, function()
				activeTab = spec.id
				local ti = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				for _, s in ipairs(tabSpecs) do
					local on = (s.id == activeTab)
					local nr = navRefs[s.id]
					TweenService:Create(nr.btn, ti, { BackgroundTransparency = on and 0.05 or 1 }):Play()
					TweenService:Create(nr.lbl, ti, {
						TextColor3 = on and Theme.ChromeBright or Theme.TextMuted,
						Position = UDim2.fromOffset(on and (isMob and 15 or 17) or (isMob and 13 or 15), 0),
					}):Play()
					nr.lbl.Font = on and Enum.Font.GothamBold or Enum.Font.GothamMedium
					if on then
						nr.bar.Visible = true
						nr.bar.Size = UDim2.new(0, 3, 0, 4)
						TweenService:Create(nr.bar, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.new(0, 3, 0, isMob and 16 or 20) }):Play()
					else
						nr.bar.Size = UDim2.new(0, 3, 0, 0)
						nr.bar.Visible = false
					end
				end
				switchViewMode("Page")
				MenuUi.Refresh()
			end)
		end

		makeDraggableClamped(topHeader, win, { hideBtn, closeBtn, pillBarRef })
		makeDraggableClamped(brandBox, win)
		local wasFloatingDragged, hasMovedFloat = makeDraggableClamped(reopenBtn, reopenBtn)
		local isHiddenToFloat, floatSeq = false, 0

		local function getScale(inst)
			local sc = inst:FindFirstChildOfClass("UIScale")
			if not sc then sc = Instance.new("UIScale"); sc.Scale = 1; sc.Parent = inst end
			return sc
		end

		if not UserInputService.TouchEnabled then
			local repSc = getScale(reopenBtn)
			S.trackConn(reopenBtn.MouseEnter:Connect(function()
				if not isHiddenToFloat then return end
				TweenService:Create(repSc, TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1.07 }):Play()
			end))
			S.trackConn(reopenBtn.MouseLeave:Connect(function()
				if not isHiddenToFloat then return end
				TweenService:Create(repSc, TweenInfo.new(0.20, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			end))
			S.trackConn(reopenBtn.MouseButton1Down:Connect(function()
				if not isHiddenToFloat then return end
				TweenService:Create(repSc, TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 0.93 }):Play()
			end))
		end

		local function playWindowOpenAnim(destPos, startScale)
			local riseTi = TweenInfo.new(0.32, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out)
			local cardTi = TweenInfo.new(0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			local tgtScale = calcBaseScale(getViewport())
			winBaseScale = tgtScale
			if not isMob or tgtScale ~= 1 then
				local winSc = getScale(win)
				winSc.Scale = (startScale or 0.88) * tgtScale
				TweenService:Create(winSc, riseTi, { Scale = tgtScale }):Play()
			end
			win.BackgroundTransparency = 0.45
			winStroke.Transparency = 0.85
			sidebar.BackgroundTransparency = 0.45
			win.Position = UDim2.fromOffset(destPos.X.Offset, destPos.Y.Offset + 22)
			if not isMob then contentScale.Scale = 0.95 end
			local xOffC = isMob and 8 or 12
			contentHost.Position = UDim2.fromOffset(xOffC, topContentY + 14)
			win.Visible = true
			local posTw = TweenService:Create(win, riseTi, { Position = destPos, BackgroundTransparency = 0 })
			registerMoveTween(win, posTw)
			posTw:Play()
			TweenService:Create(winStroke, riseTi, { Transparency = 0 }):Play()
			TweenService:Create(sidebar, riseTi, { BackgroundTransparency = 0 }):Play()
			if not isMob then TweenService:Create(contentScale, cardTi, { Scale = 1 }):Play() end
			TweenService:Create(contentHost, cardTi, { Position = UDim2.fromOffset(xOffC, topContentY) }):Play()
		end

		local function setMenuHiddenToFloat(hide)
			if not win or not win.Parent or not reopenBtn or not reopenBtn.Parent then return end
			isHiddenToFloat = hide
			floatSeq = floatSeq + 1
			local myFSeq = floatSeq
			local winSc = (not isMob or winBaseScale ~= 1) and getScale(win) or nil
			local repSc = (not UserInputService.TouchEnabled) and getScale(reopenBtn) or nil
			stopDragSmooth(win)
			stopDragSmooth(reopenBtn)
			local curVp = getViewport()
			if hide then
				if isMob and not hasMovedFloat() then
					reopenBtn.Position = defaultMobileFloatPos(curVp)
				else
					reopenBtn.Position = win.Position
				end
				clampPositionToViewport(reopenBtn)
				if isMob then
					-- Hide window immediately on mobile so invisible animating buttons never swallow game touches
					win.Visible = false
					win.BackgroundTransparency = 0
					winStroke.Transparency = 0
					sidebar.BackgroundTransparency = 0
					if winSc then winSc.Scale = winBaseScale end
				else
					local hideTi = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
					local hideDest = UDim2.fromOffset(win.Position.X.Offset, win.Position.Y.Offset + 22)
					local posTw = TweenService:Create(win, hideTi, { Position = hideDest, BackgroundTransparency = 0.55 })
					registerMoveTween(win, posTw)
					posTw:Play()
					if winSc then TweenService:Create(winSc, hideTi, { Scale = 0.90 * winBaseScale }):Play() end
					TweenService:Create(winStroke, hideTi, { Transparency = 0.90 }):Play()
					TweenService:Create(sidebar, hideTi, { BackgroundTransparency = 0.55 }):Play()
					task.delay(0.21, function()
						if floatSeq == myFSeq and isHiddenToFloat and win.Parent then
							win.Visible = false
							if winSc then winSc.Scale = winBaseScale end
							win.BackgroundTransparency = 0
							winStroke.Transparency = 0
							sidebar.BackgroundTransparency = 0
						end
					end)
				end
				local orbDest = reopenBtn.Position
				reopenBtn.Position = UDim2.fromOffset(orbDest.X.Offset, orbDest.Y.Offset + 10)
				if repSc then repSc.Scale = 0.65 end
				reopenBtn.Visible = true
				local orbTw = TweenService:Create(reopenBtn, TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Position = orbDest })
				registerMoveTween(reopenBtn, orbTw)
				orbTw:Play()
				if repSc then TweenService:Create(repSc, TweenInfo.new(0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play() end
			else
				if repSc then TweenService:Create(repSc, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.72 }):Play() end
				task.delay(isMob and 0.02 or 0.13, function()
					if floatSeq == myFSeq and not isHiddenToFloat and reopenBtn.Parent then
						reopenBtn.Visible = false
						if repSc then repSc.Scale = 1 end
					end
				end)
				if isMob then
					local sc = calcBaseScale(curVp)
					local mx = math.max(8, math.floor((curVp.X - wWide * sc) * 0.5))
					win.Position = UDim2.fromOffset(mx, 6)
				else
					win.Position = reopenBtn.Position
				end
				clampPositionToViewport(win)
				playWindowOpenAnim(win.Position, 0.88)
			end
		end

		S.VUI.onSetOpen = function(open) setMenuHiddenToFloat(not open) end
		S.VUI.onStatusChanged = function() if MenuUi.Refresh then MenuUi.Refresh(false) end end
		table.insert(S.VUI.refreshHooks, function(forceAll) if MenuUi.Refresh then MenuUi.Refresh(forceAll) end end)

		bindTap(hideBtn, function() setMenuHiddenToFloat(true) end)
		bindTap(reopenBtn, function()
			if not wasFloatingDragged() then setMenuHiddenToFloat(false) end
		end)
		bindTap(closeBtn, function()
			if typeof(_G.__KIGAK_SUWANA_SHUTDOWN) == "function" then _G.__KIGAK_SUWANA_SHUTDOWN() end
		end)
		local camConn = workspace.CurrentCamera and workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			if not S.alive or not win.Parent then return end
			local curVp = getViewport()
			local sc = calcBaseScale(curVp)
			winBaseScale = sc
			getScale(win).Scale = sc
			clampPositionToViewport(win)
			clampPositionToViewport(reopenBtn)
		end)
		if camConn then S.trackConn(camConn) end
		S.trackConn(UserInputService.InputBegan:Connect(function(input, gp)
			if gp or not S.alive or not gui.Enabled then return end
			local kc = Enum.KeyCode[Cfg.MenuToggleKeyName or "RightShift"] or Enum.KeyCode.RightShift
			if input.KeyCode == kc then setMenuHiddenToFloat(not isHiddenToFloat) end
		end))

		local fpsFrames, fpsLastAt, currentFps, lastGradAt, lastUiRefresh = 0, os.clock(), 60, 0, 0
		S.trackConn(RunService.RenderStepped:Connect(function()
			if not S.alive then return end
			fpsFrames = fpsFrames + 1
			local now = os.clock()
			if (now - fpsLastAt) >= 0.5 then
				currentFps = math.max(1, math.floor((fpsFrames / (now - fpsLastAt)) + 0.5))
				fpsFrames = 0
				fpsLastAt = now
			end
			if gui.Enabled and (now - lastGradAt) >= 0.033 then
				lastGradAt = now
				local rot = (now * 68) % 360
				if win.Visible then winStrokeGrad.Rotation = rot
				elseif reopenBtn.Visible then floatGrad.Rotation = rot end
			end
			if (now - lastUiRefresh) >= 1.0 then
				lastUiRefresh = now
				MenuUi.Refresh(false)
			elseif MenuUi and MenuUi.UpdateKeyStatus then
				pcall(MenuUi.UpdateKeyStatus)
			end
		end))

		local function anyFeatureActive()
			return Cfg.AutoFish or Cfg.FishBoat or Cfg.FishSellAuto
				or Cfg.Mine or Cfg.Wood or Cfg.Rice or Cfg.Sweep or Cfg.Train or Cfg.DayLoop
				or Cfg.Trap or Cfg.Herb or Cfg.Grave or Cfg.Elephant
				or Cfg.HuntBoar or Cfg.HuntTiger or Cfg.CrocFight or Cfg.HuntPreta
				or Cfg.AutoMeditate or Cfg.AimOn or Cfg.ESPPlayer or Cfg.ESPOre or Cfg.ESPNpc
		end

		function MenuUi.Refresh(forceAll)
			if not S.alive or not menuGui or not menuGui.Parent then return end
			local activeNow = anyFeatureActive()
			local dotCol = activeNow and Theme.ActiveGreen or Theme.AccentGlow
			local dotTi = TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			TweenService:Create(floatDot, dotTi, { BackgroundColor3 = dotCol }):Play()
			if forceAll then
				for _, page in pairs(tabPages) do
					for _, fn in ipairs(page.left.syncList) do pcall(fn) end
					for _, fn in ipairs(page.right.syncList) do pcall(fn) end
				end
			end
			if not win.Visible then return end
			badgeTxt.Text = activeNow and "ทำงาน" or "พร้อม"
			TweenService:Create(badgeDot, dotTi, { BackgroundColor3 = dotCol }):Play()
			sideStatusLbl.Text = activeNow and "สถานะ: กำลังทำงาน" or "สถานะ: พร้อมใช้งาน"
			TweenService:Create(sideDot, dotTi, { BackgroundColor3 = dotCol }):Play()
			sideUserLbl.Text = "ผู้ใช้: " .. (Cfg.HideUsername and "██████" or tostring(lp.Name))
		if not isMob then
			local keyName = Cfg.MenuToggleKeyName or "RightShift"
			teleLbl.Text = string.format("Ping: %s  •  FPS: %d  •  สถานะ: %s  •  กด [%s] ซ่อน/เปิด",
				getPingText(), currentFps, tostring(S.status or "พร้อม"), keyName)
		else
			teleLbl.Text = string.format("%s • %dfps • %s", getPingText(), currentFps, tostring(S.status or "พร้อม"))
		end
			if MenuUi.UpdateKeyStatus then pcall(MenuUi.UpdateKeyStatus) end
			if not forceAll then
				local curPage = tabPages[activeTab]
				if curPage then
					for _, fn in ipairs(curPage.left.syncList) do pcall(fn) end
					for _, fn in ipairs(curPage.right.syncList) do pcall(fn) end
				end
			end
		end

		-- Smooth ULTRA layered opening entrance animation
		function MenuUi.PlayOpenAnim()
			playWindowOpenAnim(UDim2.fromOffset(startX, startY), 0.88)
		end
		playWindowOpenAnim(UDim2.fromOffset(startX, startY), 0.88)
	end
end)()

MenuUi.Create()

-- ==========================================
-- 7.5 ระบบ KEY GATE + LOADING SCREEN (เชื่อมคีย์สินค้า + ตั้งค่าผูกสคริปต์จากเว็บ)
-- ==========================================
do
local GuiRootParent = Exec.gethui() or Exec.getUiParent()
local MenuUi = S.MenuUi
local function setStatus(msg) if S.VUI and S.VUI.setStatus then pcall(S.VUI.setStatus, msg) end end
local RuntimeState = setmetatable({}, {
	__index = function(_, k)
		if k == "Running" then return S.alive end
		return S.State[k]
	end,
	__newindex = function(_, k, v)
		if k == "Running" then S.alive = v else S.State[k] = v end
	end,
})
local function __KIGAK_V11_INIT_GATE()
	local HttpS = game:GetService("HttpService")
	local GTS = game:GetService("TweenService")
	local GUIS = game:GetService("UserInputService")
	local RS = game:GetService("RunService")

	local DEFAULT_PROD_URL = "https://kigak.invalid"
	local DEFAULT_LOCAL_URL = "http://127.0.0.1:3000"
	local CUSTOM_API_URL = (type(getgenv) == "function" and (getgenv().KGK_API_URL or getgenv().__KGK_VAULT_BASE_URL))
		or _G.KGK_API_URL or _G.__KGK_VAULT_BASE_URL
	local KIGAK_V11_SERVER = tostring(CUSTOM_API_URL or DEFAULT_PROD_URL):gsub("/+$", "")
	local KIGAK_V11_SLUG = tostring(
		(type(getgenv) == "function" and (getgenv().KGK_SCRIPT_SLUG or getgenv().KGK_SLUG or getgenv().__KGK_VAULT_SLUG))
		or _G.KGK_SCRIPT_SLUG
		or _G.KGK_SLUG
		or _G.__KGK_VAULT_SLUG
		or "suwana_v1_1"
	)
	local VAULT_PID = (type(getgenv) == "function" and getgenv().__KGK_VAULT_PRODUCT_ID) or _G.__KGK_VAULT_PRODUCT_ID
	local KIGAK_V11_PRODUCT_ID = VAULT_PID ~= nil and tostring(VAULT_PID) or "suwana_v1_1"
	local KIGAK_V11_PRODUCT_NAME = (KIGAK_V11_PRODUCT_ID == "suwana_v1_1" or KIGAK_V11_PRODUCT_ID == "") and "สคริปขี้กาก" or KIGAK_V11_PRODUCT_ID
	local KIGAK_V11_ENABLED = true
	local KIGAK_V11_KEYFILE = "SUWANA_V1_1_Key.txt"

	local function cacheBuster()
		return "?_=" .. tostring(os.time()) .. "_" .. tostring(math.floor((os.clock() * 1000) % 1000000)) .. "_" .. tostring(math.random(10000, 99999))
	end

	local function gateHttpRequest(opts)
		local f = (typeof(request) == "function" and request)
			or (typeof(http_request) == "function" and http_request)
			or (typeof(http) == "table" and typeof(http.request) == "function" and http.request)
			or (typeof(syn) == "table" and typeof(syn.request) == "function" and syn.request)
			or (typeof(fluxus) == "table" and typeof(fluxus.request) == "function" and fluxus.request)
		if f then
			local ok, res = pcall(f, opts)
			if ok and res then return res end
		end
		if tostring(opts.Method or opts.method or "GET"):upper() == "GET" and opts.Url then
			local okGet, body = pcall(function() return game:HttpGet(opts.Url) end)
			if okGet and type(body) == "string" then
				return { StatusCode = 200, Body = body }
			end
		end
		return nil
	end

	local function getHWID()
		local candidates = {
			function() return type(gethwid) == "function" and gethwid() end,
			function() return type(get_hwid) == "function" and get_hwid() end,
			function() return type(syn) == "table" and type(syn.get_hwid) == "function" and syn.get_hwid() end,
			function() return type(fluxus) == "table" and type(fluxus.get_hwid) == "function" and fluxus.get_hwid() end,
			function() return game:GetService("RbxAnalyticsService"):GetClientId() end,
		}
		for _, fn in ipairs(candidates) do
			local ok, val = pcall(fn)
			if ok and type(val) == "string" then
				local cleaned = val:gsub("%s+", ""):upper()
				if #cleaned >= 6 and cleaned ~= "UNKNOWN-HWID" then
					return cleaned
				end
			end
		end
		return "UNKNOWN-HWID"
	end

	local function normalizeKey(raw)
		return tostring(raw or ""):gsub("%s+", ""):upper()
	end

	local function isValidFormat(key)
		return #key == 12 and not key:find("[^A-Z0-9]")
	end

	local function postJson(path, tbl)
		local enc, body = pcall(function() return HttpS:JSONEncode(tbl or {}) end)
		if not enc then return nil, "encode ไม่สำเร็จ" end
		local res = gateHttpRequest({
			Url = KIGAK_V11_SERVER .. path, url = KIGAK_V11_SERVER .. path,
			Method = "POST", method = "POST",
			Headers = { ["Content-Type"] = "application/json", ["content-type"] = "application/json" },
			Body = body, body = body,
		})
		if not res then return nil, "SERVER_OFFLINE" end
		local rawBody = res.Body or res.body or res.content or ""
		local jok, j = pcall(function() return HttpS:JSONDecode(rawBody) end)
		if not jok or type(j) ~= "table" then return nil, "SERVER_BAD_RESPONSE" end
		return j
	end

	local function checkHealthOn(baseUrl)
		local u = baseUrl .. "/api/v1/health" .. cacheBuster()
		local res = gateHttpRequest({
			Url = u,
			url = u,
			Method = "GET",
			method = "GET",
		})
		if not res then return false, "OFFLINE" end
		local code = tonumber(res.StatusCode or res.status_code or res.code) or 0
		if code >= 200 and code < 300 then return true, "ONLINE" end
		return false, "HTTP " .. tostring(code)
	end

	local function pingServer()
		local ok, msg = checkHealthOn(KIGAK_V11_SERVER)
		if ok then return true, msg end
		if not CUSTOM_API_URL and KIGAK_V11_SERVER ~= DEFAULT_LOCAL_URL then
			local okLoc, msgLoc = checkHealthOn(DEFAULT_LOCAL_URL)
			if okLoc then
				KIGAK_V11_SERVER = DEFAULT_LOCAL_URL
				return true, msgLoc
			end
		end
		return false, msg
	end

	local function syncBinding()
		local u = KIGAK_V11_SERVER .. "/api/v1/vault/config/" .. KIGAK_V11_SLUG .. cacheBuster()
		local res = gateHttpRequest({
			Url = u,
			url = u,
			Method = "GET",
			method = "GET",
		})
		if not res then return false end
		local rawBody = res.Body or res.body or res.content or ""
		local jok, j = pcall(function() return HttpS:JSONDecode(rawBody) end)
		if jok and type(j) == "table" and j.ok == true then
			KIGAK_V11_ENABLED = (j.enabled ~= false)
			KIGAK_V11_PRODUCT_ID = tostring(j.productId or "")
			if KIGAK_V11_PRODUCT_ID == "" then
				KIGAK_V11_PRODUCT_NAME = "ทุกสินค้า (Global Key)"
			else
				local pName = tostring(j.productName or ""):gsub("^%s+", ""):gsub("%s+$", "")
				KIGAK_V11_PRODUCT_NAME = (pName ~= "" and pName) or KIGAK_V11_PRODUCT_ID
			end
			return true
		end
		return false
	end

	local function verify(raw)
		pingServer()
		syncBinding()
		if not KIGAK_V11_ENABLED then
			return false, "สคริปต์นี้ถูกปิดใช้งานชั่วคราวโดยแอดมิน (Kill-Switch)"
		end
		local key = normalizeKey(raw)
		if key == "" then
			return false, "กรุณากรอกคีย์ " .. KIGAK_V11_PRODUCT_NAME .. " ก่อนยืนยัน"
		end
		if not isValidFormat(key) then
			return false, "รูปแบบคีย์ไม่ถูกต้อง (ต้องเป็นคีย์ 12 ตัวอักษร)"
		end
		local machine = getHWID()
		if not machine or machine == "UNKNOWN-HWID" then
			return false, "ไม่สามารถอ่าน HWID เครื่องได้ — กรุณาใช้ตัวรันที่รองรับ"
		end
		local j, err = postJson("/api/v1/key/verify", {
			key = key,
			hwid = machine,
			productId = KIGAK_V11_PRODUCT_ID,
		})
		if not j then
			if err == "SERVER_OFFLINE" then
				return false, "เชื่อมต่อเซิร์ฟเวอร์คีย์ไม่ได้ (" .. KIGAK_V11_SERVER .. ")"
			end
			return false, "ข้อมูลตอบกลับจากเซิร์ฟเวอร์คีย์ไม่ถูกต้อง"
		end
		if j.valid ~= true or j.code ~= "OK" then
			return false, tostring(j.message or ("คีย์ไม่ถูกต้อง หรือไม่ใช่คีย์ของ " .. KIGAK_V11_PRODUCT_NAME))
		end
		if KIGAK_V11_PRODUCT_ID ~= "" and tostring(j.productId or "") ~= KIGAK_V11_PRODUCT_ID then
			return false, "คีย์นี้ไม่ใช่ของสินค้า " .. KIGAK_V11_PRODUCT_NAME
		end
		local activeExp = tonumber(j.exp) or 0
		return true, KIGAK_V11_PRODUCT_NAME, activeExp
	end

	_G.__KIGAK_V11_LICENSE = {
		verify = verify,
		hwid = getHWID(),
		pingServer = pingServer,
		syncBinding = syncBinding,
		getBinding = function()
			return {
				server = KIGAK_V11_SERVER,
				slug = KIGAK_V11_SLUG,
				productId = KIGAK_V11_PRODUCT_ID,
				productName = KIGAK_V11_PRODUCT_NAME,
				enabled = KIGAK_V11_ENABLED,
			}
		end,
	}

	local LOGO_PARTS = {
		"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",
		"1vL/i02975kMWoAAAAAASUVORK5CYII=",
	}
	local LOGO_B64 = table.concat(LOGO_PARTS)
	local LOGO_BIG = {
		"200000000000000004300000000000000002",
		"240000000000000044440000000000000041",
		"044300000000000440044000000000004440",
		"004441000000014403204400000000144400",
		"002444400000342044420341000004444100",
		"000444443004400444444014300344444000",
		"000142324444004443444400444433241000",
		"000044240240044342344440043041440000",
		"000004244102443420034444102423300000",
		"000000114444424100001444444401000000",
		"000002103444341000000044444102000000",
		"000000420444442000000244433044000000",
		"000000140344444000000443440340000000",
		"000000043044444400200044420400000000",
		"000000014034344440030002404400000000",
		"000000004403434444004100014000000000",
		"000000000440243444410430002000000000",
		"000000000044014334442044000000000000",
		"000000000003400443444402410000000000",
		"000000000000041044344440044000000000",
		"000000000410004204434444004300000000",
		"000000003404000230243344400400000000",
		"000000004004410002014434440430000000",
		"000000044044443000100443440040000000",
		"000000040244444000000343344043000000",
		"000000420443241000000042344004000000",
		"000001104443443000000444444400200000",
		"000000224302444400014444203422000000",
		"000004442040144441144440040244400000",
		"000044223444004444444400444332440000",
		"000343343004400444443014300343343000",
		"000444400000242044420341000004444000",
		"004431000000004404204400000000144400",
		"034200000000000440044000000000002430",
		"040000000000000044430000000000000140",
		"100000000000000004200000000000000001",
	}
	local LOGO_SMALL = {
		"200000004300000002",
		"142000042130000241",
		"044400424414004430",
		"004443244441244400",
		"000243430044341000",
		"000134400004421000",
		"000424430004432000",
		"000041444000240000",
		"000023144411000000",
		"000000214441300000",
		"000040000444240000",
		"000134400034423000",
		"000234400004433000",
		"000142430044241000",
		"004432244441234400",
		"034300424404003430",
		"041000042130000140",
		"200000004300000002",
	}
	local LOGO_PAL = {
		Color3.fromRGB(0, 0, 0),
		Color3.fromRGB(208, 222, 242),
		Color3.fromRGB(230, 239, 251),
		Color3.fromRGB(246, 250, 255),
		Color3.fromRGB(255, 255, 255),
	}

	local function b64decode(s)
		local B64C = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
		local B64LUT = {}
		for i = 1, #B64C do B64LUT[B64C:sub(i, i)] = i - 1 end
		s = tostring(s):gsub("[^%w%+%/%=]", "")
		local out = {}
		local i = 1
		while i <= #s do
			local a = B64LUT[s:sub(i, i)] or 0
			local b = B64LUT[s:sub(i + 1, i + 1)] or 0
			local cch = s:sub(i + 2, i + 2)
			local dch = s:sub(i + 3, i + 3)
			local c = B64LUT[cch] or 0
			local d = B64LUT[dch] or 0
			out[#out + 1] = string.char(a * 4 + math.floor(b / 16))
			if cch ~= "=" then out[#out + 1] = string.char((b % 16) * 16 + math.floor(c / 4)) end
			if dch ~= "=" then out[#out + 1] = string.char((c % 4) * 64 + d) end
			i = i + 4
		end
		return table.concat(out)
	end

	local logoAsset = nil
	pcall(function()
		if typeof(writefile) ~= "function" or typeof(getcustomasset) ~= "function" then return end
		if #LOGO_B64 < 120 then return end
		writefile("KIGAK_V11_Logo.png", b64decode(LOGO_B64))
		logoAsset = getcustomasset("KIGAK_V11_Logo.png")
	end)

	local function gateLogo(parent, size, name)
		if logoAsset then
			local im = Instance.new("ImageLabel")
			im.Name = name or "Logo"
			im.Image = logoAsset
			im.Size = UDim2.fromOffset(size, size)
			im.BackgroundTransparency = 1
			im.Parent = parent
			return im
		end
		local f = Instance.new("Frame")
		f.Name = name or "Logo"
		f.Size = UDim2.fromOffset(size, size)
		f.BackgroundTransparency = 1
		local grid = size >= 26 and LOGO_BIG or LOGO_SMALL
		local n = #grid
		for y = 1, n do
			local row, x = grid[y], 1
			while x <= n do
				local code = string.sub(row, x, x)
				if code == "0" then
					x = x + 1
				else
					local re = x
					while re < n and string.sub(row, re + 1, re + 1) == code do re = re + 1 end
					local p = Instance.new("Frame")
					p.Size = UDim2.new((re - x + 1) / n, 0, 1 / n, 0)
					p.Position = UDim2.new((x - 1) / n, 0, (y - 1) / n, 0)
					p.BackgroundColor3 = LOGO_PAL[tonumber(code) or 4]
					p.BorderSizePixel = 0
					p.Parent = f
					x = re + 1
				end
			end
		end
		return f
	end

	local function gnew(class, props, parent)
		local o = Instance.new(class)
		for k, v in pairs(props or {}) do o[k] = v end
		if parent then o.Parent = parent end
		return o
	end
	local function gcorner(p, r) return gnew("UICorner", { CornerRadius = UDim.new(0, r or 8) }, p) end
	local function gout(p, col, thick, trans)
		return gnew("UIStroke", {
			Color = col, Thickness = thick or 1, Transparency = trans or 0,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, p)
	end
	local function ggrad(p, stops, rot)
		local pts = {}
		for i, s in ipairs(stops) do pts[i] = ColorSequenceKeypoint.new(s[1], s[2]) end
		return gnew("UIGradient", { Color = ColorSequence.new(pts), Rotation = rot or 0 }, p)
	end

	local FONT_H = Enum.Font.BuilderSansBold
	local FONT_B = Enum.Font.BuilderSansMedium
	local INK = Color3.fromRGB(235, 246, 255)
	local MUTE = Color3.fromRGB(142, 177, 216)
	local CYAN = Color3.fromRGB(74, 218, 236)
	local BLUE = Color3.fromRGB(58, 142, 255)
	local SKY = {
		{ 0.00, Color3.fromRGB(2, 8, 22) },
		{ 0.35, Color3.fromRGB(5, 20, 48) },
		{ 0.70, Color3.fromRGB(10, 42, 92) },
		{ 1.00, Color3.fromRGB(18, 72, 148) },
	}
	local GLOW = {
		{ 0.00, Color3.fromRGB(126, 92, 255) },
		{ 0.28, Color3.fromRGB(58, 142, 255) },
		{ 0.55, Color3.fromRGB(74, 218, 236) },
		{ 0.78, Color3.fromRGB(125, 232, 190) },
		{ 1.00, Color3.fromRGB(126, 92, 255) },
	}

	local function buildGate()
		local gateConns = {}
		local function bindGate(c)
			gateConns[#gateConns + 1] = c
			return c
		end
		local function cleanupGateConns()
			for i = #gateConns, 1, -1 do
				local c = gateConns[i]
				gateConns[i] = nil
				if c and c.Connected then pcall(function() c:Disconnect() end) end
			end
		end

		local serverOk, serverMsg = pingServer()
		if serverOk then syncBinding() end
		local MY_HWID = getHWID()

		local gateGui = gnew("ScreenGui", {
			Name = "KIGAK_V11_KEY_GATE", ResetOnSpawn = false, DisplayOrder = 9000,
			IgnoreGuiInset = true,
		})
		gateGui.Parent = GuiRootParent
		_G.__KIGAK_V11_GATE_GUI = gateGui

		local backdrop = gnew("Frame", {
			Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(2, 8, 22),
			BorderSizePixel = 0,
		}, gateGui)
		ggrad(backdrop, SKY, 72)

		local halo = gnew("Frame", {
			Size = UDim2.fromScale(1.4, 1.4), Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, BorderSizePixel = 0,
		}, backdrop)
		local haloGrad = ggrad(halo, {
			{ 0.00, Color3.fromRGB(0, 0, 0) },
			{ 0.45, Color3.fromRGB(4, 26, 62) },
			{ 0.50, Color3.fromRGB(38, 132, 236) },
			{ 0.55, Color3.fromRGB(4, 26, 62) },
			{ 1.00, Color3.fromRGB(0, 0, 0) },
		}, 0)
		bindGate(RS.RenderStepped:Connect(function()
			if not halo.Parent then return end
			haloGrad.Rotation = (os.clock() * 6) % 360
		end))
		for i = 1, 9 do
			gnew("Frame", {
				Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromScale(0, i / 10),
				BackgroundColor3 = Color3.fromRGB(90, 160, 240), BackgroundTransparency = 0.94,
				BorderSizePixel = 0,
			}, backdrop)
		end

		local shell = gnew("Frame", {
			Name = "GateShell", Size = UDim2.fromOffset(430, 500),
			Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = Color3.fromRGB(3, 12, 30), BackgroundTransparency = 0.12,
			BorderSizePixel = 0, ClipsDescendants = true,
		}, backdrop)
		gcorner(shell, 26)
		ggrad(shell, {
			{ 0.00, Color3.fromRGB(10, 30, 64) },
			{ 0.50, Color3.fromRGB(4, 14, 34) },
			{ 1.00, Color3.fromRGB(8, 26, 58) },
		}, 90)
		local shellGlow = gout(shell, Color3.new(1, 1, 1), 7, 0.72)
		local shellEdge = gout(shell, Color3.new(1, 1, 1), 1.4, 0.14)
		local shellGlowGrad = ggrad(shellGlow, GLOW, 0)
		local shellEdgeGrad = ggrad(shellEdge, GLOW, 0)
		bindGate(RS.RenderStepped:Connect(function()
			if not shell.Parent then return end
			local off = (os.clock() * 0.07) % 1 - 0.5
			for _, g in ipairs({ shellGlowGrad, shellEdgeGrad }) do g.Offset = Vector2.new(off, 0) end
		end))

		local core = gnew("Frame", {
			Size = UDim2.new(1, -14, 1, -14), Position = UDim2.fromOffset(7, 7),
			BackgroundColor3 = Color3.fromRGB(6, 18, 42), BackgroundTransparency = 0.18,
			BorderSizePixel = 0,
		}, shell)
		gcorner(core, 20)
		ggrad(core, {
			{ 0.00, Color3.fromRGB(16, 42, 84) },
			{ 0.55, Color3.fromRGB(6, 18, 42) },
			{ 1.00, Color3.fromRGB(4, 13, 32) },
		}, 90)
		gout(core, Color3.fromRGB(120, 180, 245), 1, 0.65)

		local logoPlate = gnew("Frame", {
			Size = UDim2.fromOffset(148, 148), Position = UDim2.new(0.5, 0, 0, 26),
			AnchorPoint = Vector2.new(0.5, 0), BackgroundColor3 = Color3.fromRGB(3, 12, 28),
			BorderSizePixel = 0,
		}, core)
		gcorner(logoPlate, 74)
		ggrad(logoPlate, {
			{ 0.00, Color3.fromRGB(30, 74, 140) },
			{ 0.50, Color3.fromRGB(5, 20, 48) },
			{ 1.00, Color3.fromRGB(2, 9, 24) },
		}, 90)
		local plateRim = gout(logoPlate, Color3.new(1, 1, 1), 2.2, 0.12)
		ggrad(plateRim, GLOW, 0)
		local logo = gateLogo(logoPlate, 118, "GateLogo")
		logo.AnchorPoint = Vector2.new(0.5, 0.5)
		logo.Position = UDim2.fromScale(0.5, 0.5)
		GTS:Create(logo, TweenInfo.new(2.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
			Size = UDim2.fromOffset(124, 124),
		}):Play()

		gnew("TextLabel", {
			Text = "สคริปขี้กาก", Size = UDim2.new(1, 0, 0, 28),
			Position = UDim2.new(0, 0, 0, 192), BackgroundTransparency = 1,
			Font = FONT_H, TextSize = 23, TextColor3 = INK,
		}, core)
		local subAccessLbl = gnew("TextLabel", {
			Text = "SECURE ACCESS  /  " .. KIGAK_V11_PRODUCT_NAME, Size = UDim2.new(1, 0, 0, 16),
			Position = UDim2.new(0, 0, 0, 220), BackgroundTransparency = 1,
			Font = FONT_B, TextSize = 10, TextColor3 = CYAN,
		}, core)

		local fieldBox = gnew("Frame", {
			Size = UDim2.new(1, -52, 0, 48), Position = UDim2.fromOffset(26, 256),
			BackgroundColor3 = Color3.fromRGB(6, 18, 40), BorderSizePixel = 0,
		}, core)
		gcorner(fieldBox, 12)
		ggrad(fieldBox, {
			{ 0.00, Color3.fromRGB(10, 28, 62) },
			{ 1.00, Color3.fromRGB(4, 12, 30) },
		}, 90)
		local fieldEdge = gout(fieldBox, Color3.fromRGB(90, 160, 240), 1.2, 0.45)
		gnew("TextLabel", {
			Text = "◇", Size = UDim2.fromOffset(18, 48), Position = UDim2.fromOffset(12, 0),
			BackgroundTransparency = 1, Font = FONT_H, TextSize = 13, TextColor3 = CYAN,
		}, fieldBox)
		local input = gnew("TextBox", {
			Text = "", PlaceholderText = "ใส่คีย์ " .. KIGAK_V11_PRODUCT_NAME .. " (12 ตัว) ที่นี่",
			Size = UDim2.new(1, -76, 1, 0), Position = UDim2.fromOffset(36, 0),
			BackgroundTransparency = 1, BorderSizePixel = 0, ClearTextOnFocus = false,
			Font = FONT_B, TextSize = 13, TextColor3 = INK,
			PlaceholderColor3 = Color3.fromRGB(110, 145, 185),
			TextXAlignment = Enum.TextXAlignment.Left, TextEditable = true,
		}, fieldBox)

		local status = gnew("TextLabel", {
			Text = "SERVER: " .. serverMsg .. " · ใส่คีย์ " .. KIGAK_V11_PRODUCT_NAME .. " (12 ตัว) แล้วกดยืนยัน",
			Size = UDim2.new(1, -52, 0, 18), Position = UDim2.fromOffset(26, 310), BackgroundTransparency = 1,
			Font = FONT_B, TextSize = 11,
			TextColor3 = serverOk and Color3.fromRGB(90, 235, 175) or Color3.fromRGB(255, 170, 120),
			TextXAlignment = Enum.TextXAlignment.Left,
		}, core)

		local btn = gnew("TextButton", {
			Text = "", Size = UDim2.new(1, -52, 0, 50), Position = UDim2.fromOffset(26, 338),
			BackgroundColor3 = Color3.fromRGB(30, 120, 230), BorderSizePixel = 0,
			AutoButtonColor = false, Active = true,
		}, core)
		gcorner(btn, 25)
		ggrad(btn, {
			{ 0.00, Color3.fromRGB(26, 102, 220) },
			{ 0.55, Color3.fromRGB(48, 162, 255) },
			{ 1.00, Color3.fromRGB(74, 218, 236) },
		}, 0)
		local btnGlow = gout(btn, CYAN, 3, 0.45)
		gnew("TextLabel", {
			Text = "ยืนยันคีย์", Size = UDim2.new(1, -60, 1, 0), Position = UDim2.fromOffset(18, 0),
			BackgroundTransparency = 1, Font = FONT_H, TextSize = 15,
			TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Center,
		}, btn)
		local btnIcon = gnew("Frame", {
			Size = UDim2.fromOffset(32, 32), Position = UDim2.new(1, -40, 0.5, 0),
			AnchorPoint = Vector2.new(0, 0.5), BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BackgroundTransparency = 0.85, BorderSizePixel = 0,
		}, btn)
		gcorner(btnIcon, 16)
		gnew("TextLabel", {
			Text = "›", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
			Font = FONT_H, TextSize = 22, TextColor3 = Color3.new(1, 1, 1),
		}, btnIcon)

		bindGate(btn.MouseEnter:Connect(function()
			GTS:Create(btn, TweenInfo.new(0.18, Enum.EasingStyle.Quart), { Size = UDim2.new(1, -48, 0, 53), Position = UDim2.fromOffset(24, 336) }):Play()
			GTS:Create(btnGlow, TweenInfo.new(0.18), { Transparency = 0.1 }):Play()
		end))
		bindGate(btn.MouseLeave:Connect(function()
			GTS:Create(btn, TweenInfo.new(0.18, Enum.EasingStyle.Quart), { Size = UDim2.new(1, -52, 0, 50), Position = UDim2.fromOffset(26, 338) }):Play()
			GTS:Create(btnGlow, TweenInfo.new(0.18), { Transparency = 0.45 }):Play()
		end))
		bindGate(btn.InputBegan:Connect(function(inp)
			if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
				GTS:Create(btn, TweenInfo.new(0.08), { Size = UDim2.new(1, -56, 0, 47) }):Play()
			end
		end))

		local hwidBar = gnew("Frame", {
			Size = UDim2.new(1, -52, 0, 28), Position = UDim2.fromOffset(26, 424),
			BackgroundColor3 = Color3.fromRGB(5, 18, 42), BackgroundTransparency = 0.1,
			BorderSizePixel = 0,
		}, core)
		gcorner(hwidBar, 8)
		gout(hwidBar, Color3.fromRGB(80, 150, 230), 1, 0.5)
		gnew("TextLabel", {
			Text = "HWID: " .. MY_HWID:sub(1, 14) .. (#MY_HWID > 14 and "..." or "") .. " · ล็อก HWID เครื่องอัตโนมัติ",
			Size = UDim2.new(1, -76, 1, 0), Position = UDim2.fromOffset(9, 0),
			BackgroundTransparency = 1, Font = FONT_B, TextSize = 9, TextColor3 = MUTE,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, hwidBar)
		local pingBtn = gnew("TextButton", {
			Text = serverOk and "ONLINE" or "OFFLINE", Size = UDim2.fromOffset(52, 20),
			Position = UDim2.new(1, -58, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5),
			BackgroundColor3 = serverOk and Color3.fromRGB(30, 150, 110) or Color3.fromRGB(150, 80, 80),
			BorderSizePixel = 0, Font = FONT_H, TextSize = 8, TextColor3 = INK, AutoButtonColor = false,
		}, hwidBar)
		gcorner(pingBtn, 10)

		local keyHint = gnew("TextLabel", {
			Text = "เฉพาะคีย์สินค้า " .. KIGAK_V11_PRODUCT_NAME .. " · ย้ายเครื่องกด Reset HWID ใน Discord",
			Size = UDim2.new(1, -52, 0, 16), Position = UDim2.fromOffset(26, 404),
			BackgroundTransparency = 1, Font = FONT_B, TextSize = 10, TextColor3 = MUTE,
			TextXAlignment = Enum.TextXAlignment.Center,
		}, core)
		local footerLbl = gnew("TextLabel", {
			Text = "สคริปขี้กาก  ·  " .. KIGAK_V11_PRODUCT_NAME .. "  ·  WHITELIST",
			Size = UDim2.new(1, -52, 0, 16), Position = UDim2.fromOffset(26, 458),
			BackgroundTransparency = 1, Font = FONT_B, TextSize = 9,
			TextColor3 = Color3.fromRGB(86, 128, 176), TextXAlignment = Enum.TextXAlignment.Center,
		}, core)

		local function refreshLabelsFromBinding()
			subAccessLbl.Text = "SECURE ACCESS  /  " .. KIGAK_V11_PRODUCT_NAME
			input.PlaceholderText = "ใส่คีย์ " .. KIGAK_V11_PRODUCT_NAME .. " (12 ตัว) ที่นี่"
			footerLbl.Text = "สคริปขี้กาก HUB  ·  " .. KIGAK_V11_PRODUCT_NAME .. "  ·  WHITELIST"
		end

		bindGate(pingBtn.InputEnded:Connect(function(inp)
			if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
				local sok, smsg = pingServer()
				serverOk, serverMsg = sok, smsg or "OFFLINE"
				if sok then
					syncBinding()
					refreshLabelsFromBinding()
				end
				pingBtn.Text = serverOk and "ONLINE" or "OFFLINE"
				pingBtn.BackgroundColor3 = serverOk and Color3.fromRGB(30, 150, 110) or Color3.fromRGB(150, 80, 80)
			end
		end))

		local busy = false
		local function fmtRemain(exp)
			exp = tonumber(exp) or 0
			if exp == 0 then return "ถาวร" end
			local left = math.max(0, exp - os.time())
			local d = math.floor(left / 86400)
			local h = math.floor((left % 86400) / 3600)
			local m = math.floor((left % 3600) / 60)
			local s = left % 60
			return string.format("%d วัน %02d:%02d:%02d", d, h, m, s)
		end

		local function shake()
			local base = UDim2.fromOffset(26, 256)
			for _, off in ipairs({ -9, 8, -6, 5, -3, 0 }) do
				GTS:Create(fieldBox, TweenInfo.new(0.04), { Position = UDim2.fromOffset(26 + off, 256) }):Play()
				task.wait(0.04)
			end
			fieldBox.Position = base
		end

		local function showLoading()
			local loadGui = gnew("ScreenGui", {
				Name = "KIGAK_V11_LOADING", ResetOnSpawn = false, DisplayOrder = 9500,
				IgnoreGuiInset = true,
			}, GuiRootParent)
			_G.__KIGAK_V11_LOAD_GUI = loadGui
			local bg = gnew("Frame", {
				Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(2, 8, 22), BorderSizePixel = 0,
			}, loadGui)
			ggrad(bg, SKY, 72)
			local lhalo = gnew("Frame", {
				Size = UDim2.fromScale(1.2, 1.2), Position = UDim2.fromScale(0.5, 0.5),
				AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1,
			}, bg)
			local lhg = ggrad(lhalo, {
				{ 0.00, Color3.fromRGB(0, 0, 0) },
				{ 0.48, Color3.fromRGB(6, 30, 72) },
				{ 0.50, Color3.fromRGB(50, 160, 255) },
				{ 0.52, Color3.fromRGB(6, 30, 72) },
				{ 1.00, Color3.fromRGB(0, 0, 0) },
			}, 0)
			local lconn = bindGate(RS.RenderStepped:Connect(function()
				if lhalo.Parent then lhg.Rotation = (os.clock() * 12) % 360 end
			end))

			local card = gnew("Frame", {
				Size = UDim2.fromOffset(400, 340), Position = UDim2.fromScale(0.5, 0.5),
				AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(4, 14, 34),
				BorderSizePixel = 0, ClipsDescendants = true,
			}, bg)
			gcorner(card, 24)
			ggrad(card, {
				{ 0.00, Color3.fromRGB(14, 40, 82) },
				{ 0.50, Color3.fromRGB(5, 18, 44) },
				{ 1.00, Color3.fromRGB(4, 13, 32) },
			}, 90)
			ggrad(gout(card, Color3.new(1, 1, 1), 4, 0.35), GLOW, 0)

			local plate = gnew("Frame", {
				Size = UDim2.fromOffset(124, 124), Position = UDim2.new(0.5, 0, 0, 24),
				AnchorPoint = Vector2.new(0.5, 0), BackgroundColor3 = Color3.fromRGB(3, 12, 28),
				BorderSizePixel = 0,
			}, card)
			gcorner(plate, 62)
			ggrad(gout(plate, Color3.new(1, 1, 1), 2, 0.2), GLOW, 0)
			local llogo = gateLogo(plate, 98, "LoadingLogo")
			llogo.AnchorPoint = Vector2.new(0.5, 0.5)
			llogo.Position = UDim2.fromScale(0.5, 0.5)
			GTS:Create(llogo, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				Size = UDim2.fromOffset(108, 108), Rotation = 8,
			}):Play()

			gnew("TextLabel", {
				Text = "สคริปขี้กาก · " .. KIGAK_V11_PRODUCT_NAME, Size = UDim2.new(1, 0, 0, 24),
				Position = UDim2.new(0, 0, 0, 162), BackgroundTransparency = 1,
				Font = FONT_H, TextSize = 18, TextColor3 = INK,
			}, card)
			local stage = gnew("TextLabel", {
				Text = "กำลังเตรียมระบบ...", Size = UDim2.new(1, 0, 0, 18),
				Position = UDim2.new(0, 0, 0, 186), BackgroundTransparency = 1,
				Font = FONT_B, TextSize = 11, TextColor3 = CYAN,
			}, card)
			local pct = gnew("TextLabel", {
				Text = "0%", Size = UDim2.fromOffset(52, 20), Position = UDim2.new(1, -30, 0, 218),
				AnchorPoint = Vector2.new(1, 0), BackgroundTransparency = 1,
				Font = FONT_H, TextSize = 11, TextColor3 = INK,
			}, card)
			local track = gnew("Frame", {
				Size = UDim2.new(1, -60, 0, 9), Position = UDim2.fromOffset(30, 242),
				BackgroundColor3 = Color3.fromRGB(6, 20, 46), BorderSizePixel = 0,
			}, card)
			gcorner(track, 5)
			gout(track, Color3.fromRGB(80, 150, 230), 1, 0.6)
			local fill = gnew("Frame", {
				Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = CYAN, BorderSizePixel = 0,
			}, track)
			gcorner(fill, 5)
			ggrad(fill, {
				{ 0.00, BLUE }, { 0.55, CYAN }, { 1.00, Color3.fromRGB(190, 245, 255) },
			}, 0)
			gout(fill, CYAN, 3, 0.6)
			gnew("TextLabel", {
				Text = "ตรวจสิทธิ์   ·   โหลดโมดูล   ·   เชื่อมต่อเซิร์ฟเวอร์   ·   พร้อมใช้งาน",
				Size = UDim2.new(1, -40, 0, 18), Position = UDim2.fromOffset(20, 282),
				BackgroundTransparency = 1, Font = FONT_B, TextSize = 9,
				TextColor3 = Color3.fromRGB(120, 160, 205), TextXAlignment = Enum.TextXAlignment.Center,
			}, card)

			local stages = {
				{ 0.00, "กำลังตรวจสอบสิทธิ์..." },
				{ 0.28, "กำลังโหลดโมดูลหลัก..." },
				{ 0.58, "กำลังเชื่อมต่อเซิร์ฟเวอร์..." },
				{ 0.86, "เกือบพร้อมแล้ว..." },
				{ 1.00, "พร้อมใช้งาน" },
			}
			local t0 = os.clock()
			local DUR = 2.2
			while os.clock() - t0 < DUR and RuntimeState.Running do
				local p = math.clamp((os.clock() - t0) / DUR, 0, 1)
				local e = 1 - math.pow(1 - p, 2.2)
				fill.Size = UDim2.new(e, 0, 1, 0)
				pct.Text = math.floor(e * 100) .. "%"
				local label = stages[1][2]
				for _, st in ipairs(stages) do if e >= st[1] then label = st[2] end end
				stage.Text = label
				task.wait()
			end
			fill.Size = UDim2.new(1, 0, 1, 0)
			pct.Text = "100%"
			stage.Text = "พร้อมใช้งาน"
			task.wait(0.2)

			pcall(function() lconn:Disconnect() end)
			local fade = gnew("Frame", {
				Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0.5, 0.5),
				AnchorPoint = Vector2.new(0.5, 0.5),
				BackgroundColor3 = Color3.fromRGB(2, 8, 22), BackgroundTransparency = 1,
				BorderSizePixel = 0, ZIndex = 999,
			}, bg)
			GTS:Create(fade, TweenInfo.new(0.28, Enum.EasingStyle.Quart), { BackgroundTransparency = 0 }):Play()
			task.wait(0.3)
			cleanupGateConns()
			pcall(function() loadGui:Destroy() end)
			pcall(function() gateGui:Destroy() end)
			if MenuUi and MenuUi.Gui and RuntimeState.Running then
				MenuUi.Gui.Enabled = true
				setStatus("ยืนยันคีย์ " .. KIGAK_V11_PRODUCT_NAME .. " สำเร็จ — พร้อมใช้งาน")
				if MenuUi.PlayOpenAnim then pcall(MenuUi.PlayOpenAnim) end
				if MenuUi.Refresh then pcall(MenuUi.Refresh, true) end
				if S.VUI and S.VUI.notify then pcall(S.VUI.notify, "สคริปขี้กากโหลดเสร็จแล้วจ้า ไอ้คนใช้ของเถื่อน 😘", 3) end
			end
			_G.__KIGAK_V11_GATE_GUI = nil
			_G.__KIGAK_V11_LOAD_GUI = nil
		end

		local function tryKey()
			if busy then return end
			local raw = input.Text or ""
			local ok, info, exp = verify(raw)
			refreshLabelsFromBinding()
			if ok then
				busy = true
				RuntimeState.KeyVerified = true
				RuntimeState.KeyExpiresAt = tonumber(exp) or 0
				pcall(function() if writefile then writefile(KIGAK_V11_KEYFILE, (raw:gsub("%s+", ""))) end end)
				local left = fmtRemain(exp)
				status.Text = "สิทธิ์ถูกต้อง (" .. tostring(info) .. ") · เหลือเวลา " .. left .. " — กำลังเข้าสู่ระบบ"
				status.TextColor3 = Color3.fromRGB(90, 235, 175)
				keyHint.Text = "คีย์ " .. KIGAK_V11_PRODUCT_NAME .. " · ล็อก HWID กับเครื่องนี้แล้ว · " .. left
				keyHint.TextColor3 = Color3.fromRGB(90, 235, 175)
				input.TextEditable = false
				GTS:Create(shell, TweenInfo.new(0.3, Enum.EasingStyle.Quart), { Size = UDim2.fromOffset(400, 470) }):Play()
				GTS:Create(shell, TweenInfo.new(0.26, Enum.EasingStyle.Quart), { Position = UDim2.fromScale(0.5, 0.55) }):Play()
				task.wait(0.28)
				showLoading()
			else
				status.Text = info or "คีย์ไม่ถูกต้อง — ลองอีกครั้ง"
				status.TextColor3 = Color3.fromRGB(255, 138, 148)
				keyHint.Text = "คีย์นี้เข้าไม่ได้ — ตรวจสินค้าหรือ HWID ใน Discord"
				keyHint.TextColor3 = Color3.fromRGB(255, 138, 148)
				fieldEdge.Color = Color3.fromRGB(255, 110, 120)
				shake()
				input.Text = ""
				pcall(function() input:CaptureFocus() end)
			end
		end

		bindGate(btn.InputEnded:Connect(function(inp)
			if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
				GTS:Create(btn, TweenInfo.new(0.12, Enum.EasingStyle.Quart), {
					Size = UDim2.new(1, -52, 0, 50), Position = UDim2.fromOffset(26, 338),
				}):Play()
				tryKey()
			end
		end))
		bindGate(GUIS.InputBegan:Connect(function(inp, gpe)
			if gpe or not inp.KeyCode then return end
			if inp.KeyCode == Enum.KeyCode.Return or inp.KeyCode == Enum.KeyCode.KeypadEnter then
				if gateGui and gateGui.Parent then
					tryKey()
				end
			end
		end))

		task.spawn(function()
			local function prefillAndVerify(key)
				local clean = tostring(key or ""):gsub("%s+", ""):upper()
				if #clean == 0 then return false end
				input.Text = clean
				input.TextEditable = true
				status.Text = "พบคีย์ " .. KIGAK_V11_PRODUCT_NAME .. " — กำลังตรวจสอบสิทธิ์และ HWID..."
				status.TextColor3 = Color3.fromRGB(90, 235, 175)
				keyHint.Text = "ตรวจสอบสิทธิ์อัตโนมัติ · " .. KIGAK_V11_PRODUCT_NAME
				keyHint.TextColor3 = Color3.fromRGB(74, 218, 236)
				task.wait(0.15)
				tryKey()
				return true
			end

			local envKey = (type(getgenv) == "function" and (getgenv().Key or getgenv().script_key or getgenv().SCRIPT_KEY))
				or _G.Key or _G.script_key
			if type(envKey) == "string" and #envKey:gsub("%s+", "") > 0 then
				if prefillAndVerify(envKey) then return end
			end

			local restored = false
			pcall(function()
				if isfile and isfile(KIGAK_V11_KEYFILE) then
					local saved = readfile(KIGAK_V11_KEYFILE)
					if type(saved) == "string" and #saved:gsub("%s+", "") > 0 then
						restored = prefillAndVerify(saved)
					end
				end
			end)
			if restored then return end

			input.Text = ""
			input.TextEditable = true
			status.Text = "ใส่คีย์ " .. KIGAK_V11_PRODUCT_NAME .. " (12 ตัว) ในช่องด้านบน แล้วกดยืนยัน"
			status.TextColor3 = Color3.fromRGB(255, 200, 120)
			keyHint.Text = KIGAK_V11_PRODUCT_ID ~= "" and ("ต้องเป็นคีย์จากสินค้า " .. KIGAK_V11_PRODUCT_NAME .. " เท่านั้น") or "ใช้ได้กับทุกคีย์ในระบบ"
			keyHint.TextColor3 = Color3.fromRGB(255, 200, 120)
			pcall(function() input:CaptureFocus() end)
		end)

		_G.__KIGAK_V11_GATE_STOP = function()
			cleanupGateConns()
			pcall(function() gateGui:Destroy() end)
			pcall(function() if _G.__KIGAK_V11_LOAD_GUI then _G.__KIGAK_V11_LOAD_GUI:Destroy() end end)
			_G.__KIGAK_V11_GATE_GUI = nil
			_G.__KIGAK_V11_LOAD_GUI = nil
		end

		if MenuUi and MenuUi.Gui then MenuUi.Gui.Enabled = false end
		shell.Size = UDim2.fromOffset(360, 430)
		shell.BackgroundTransparency = 1
		GTS:Create(shell, TweenInfo.new(0.45, Enum.EasingStyle.Quart), {
			Size = UDim2.fromOffset(430, 500), BackgroundTransparency = 0.12,
		}):Play()
	end

	_G.__KIGAK_V11_OPEN_GATE = function()
		if MenuUi and MenuUi.Gui then MenuUi.Gui.Enabled = true end
	end

	-- key gate bypassed: enable menu directly, no server/key check
	RuntimeState.KeyVerified = true
	RuntimeState.KeyExpiresAt = 0
	if MenuUi and MenuUi.Gui then
		MenuUi.Gui.Enabled = true
		if MenuUi.PlayOpenAnim then pcall(MenuUi.PlayOpenAnim) end
		if MenuUi.Refresh then pcall(MenuUi.Refresh, true) end
	end
end
__KIGAK_V11_INIT_GATE()
end

-- =========================================================================
-- 15. GLOBAL EXPOSURE & CLEAN SHUTDOWN HOOKS
-- =========================================================================
do
	local function shutdown()
		if not S.alive then return end
		S.alive = false
		if typeof(_G.__KIGAK_V11_GATE_STOP) == "function" then pcall(_G.__KIGAK_V11_GATE_STOP) end
		S.State.travelCancel = true
		if S.Fish and S.Fish.auto and S.Fish.auto.release then pcall(S.Fish.auto.release) end
		if S.Fish and S.Fish.boat and S.Fish.boat.keys then pcall(S.Fish.boat.keys) end
		pcall(function() Exec.mouse1(false) end)
		for _, c in ipairs(S.conns) do pcall(function() c:Disconnect() end) end
		table.clear(S.conns)
		for _, fn in ipairs(S.cleanup) do pcall(fn) end
		if S.espFolder then pcall(function() S.espFolder:Destroy() end) end
		if S.guiRefs.mainGui then pcall(function() S.guiRefs.mainGui:Destroy() end) end
		if S.guiRefs.notifyGui then pcall(function() S.guiRefs.notifyGui:Destroy() end) end
		S.save()
	end
	_G.__VX_SUWANA_STOP = shutdown
	_G.__KIGAK_SUWANA_SHUTDOWN = shutdown

	local ge = Exec.getgenv()
	ge.SWX = S
	task.delay(0.4, function()
		if S.alive then S.VUI.refreshAll() end
	end)
end

-- =========================================================================
-- 16. TROLL POPUP (ภาพ + ข้อความกระจอก ตอนรัน)
-- =========================================================================
do
	local gui = Instance.new("ScreenGui")
	gui.Name = "KIGAK_TROLL"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 99999
	gui.IgnoreGuiInset = true
	gui.Parent = Exec.gethui()

	-- เสียงตดเบ่งรัว 30 ครั้งใน 5 วิ เด้งพร้อมกรอบ (id เทสแล้วโหลดได้บน executor)
	task.spawn(function()
		local SS = game:GetService("SoundService")
		local id = "rbxassetid://138132180123464" -- fart สั้น ~0.2s
		for i = 1, 30 do
			local s = Instance.new("Sound")
			s.SoundId = id
			s.Volume = 10
			s.Parent = SS
			local t0 = os.clock()
			repeat task.wait() until s.IsLoaded or (os.clock() - t0 > 1)
			pcall(function() SS:PlayLocalSound(s) end)
			game:GetService("Debris"):AddItem(s, 1)
			task.wait(5 / 30)
		end
	end)

	local shade = Instance.new("Frame")
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	shade.BackgroundTransparency = 1
	shade.BorderSizePixel = 0
	shade.Parent = gui

	local card = Instance.new("Frame")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(420, 470)
	card.BackgroundColor3 = Color3.fromRGB(14, 16, 24)
	card.BorderSizePixel = 0
	card.Parent = gui
	Instance.new("UICorner", card).CornerRadius = UDim.new(0, 16)
	local stroke = Instance.new("UIStroke", card)
	stroke.Color = Color3.fromRGB(255, 70, 90)
	stroke.Thickness = 2

	local img = Instance.new("ImageLabel")
	img.Position = UDim2.fromOffset(20, 20)
	img.Size = UDim2.fromOffset(380, 300)
	img.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	-- รูปควาย (decal สาธารณะ 5314408499) ใช้ได้เลย ไม่ต้องอัป
	img.Image = "rbxassetid://5314408499"
	img.ScaleType = Enum.ScaleType.Crop
	img.Parent = card
	Instance.new("UICorner", img).CornerRadius = UDim.new(0, 12)
	-- ถ้า asset ดิบไม่ขึ้น ลอง rbxthumb
	task.delay(1.2, function()
		if img and img.Parent and not img.IsLoaded then
			img.Image = "rbxthumb://type=Asset&id=5314408499&w=420&h=420"
		end
	end)

	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(20, 330)
	title.Size = UDim2.fromOffset(380, 36)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextSize = 24
	title.TextColor3 = Color3.fromRGB(255, 80, 100)
	title.Text = "สคริปกระจอก SSS โดนยกไปแล้วจ้า 🤡"
	title.Parent = card

	local sub = Instance.new("TextLabel")
	sub.Position = UDim2.fromOffset(20, 368)
	sub.Size = UDim2.fromOffset(380, 48)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.Gotham
	sub.TextSize = 15
	sub.TextWrapped = true
	sub.TextColor3 = Color3.fromRGB(210, 210, 220)
	sub.Text = "key gate อ่อนขนาดนี้ กันใครไม่ได้หรอก ขอบคุณที่แจกฟรีนะครับ 😘"
	sub.Parent = card

	local btn = Instance.new("TextButton")
	btn.AnchorPoint = Vector2.new(0.5, 0)
	btn.Position = UDim2.new(0.5, 0, 0, 420)
	btn.Size = UDim2.fromOffset(200, 36)
	btn.BackgroundColor3 = Color3.fromRGB(255, 70, 90)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 16
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Text = "รับทราบ ไอ้กระจอก"
	btn.Parent = card
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 10)

	local TS = game:GetService("TweenService")
	card.Size = UDim2.fromOffset(0, 0)
	TS:Create(shade, TweenInfo.new(0.3), { BackgroundTransparency = 0.5 }):Play()
	TS:Create(card, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(420, 470) }):Play()

	btn.MouseButton1Click:Connect(function()
		pcall(function() gui:Destroy() end)
	end)
	task.delay(12, function() pcall(function() gui:Destroy() end) end)
end
