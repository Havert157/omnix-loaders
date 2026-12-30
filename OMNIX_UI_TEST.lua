-- // OMNIX_UI_TEST.lua v1.6 — TESTE VISUAL DA UI (sem farm, dados falsos)
-- v1.6: banner como PLANO DE FUNDO da janela (nao mais card no topo), abas Morph/Heal/Quest/Raid de preview,
--       AUTO OFF visual no teste. Acento #347BAD extraido do banner (hue 205). Sem ilha/Giro.
--       Nao toca em remotes. So visual.

local NYX_URL = "https://raw.githubusercontent.com/tazasa/nyx-ui/main/Nyx_Library.lua"
local LOADER_BASE = "https://raw.githubusercontent.com/Havert157/omnix-loaders/main/"
local BANNER_URL = LOADER_BASE .. "banner.jpg"
local ACCENT = Color3.fromRGB(52, 123, 173) -- azul do banner (hue 205)

local Players = game:GetService("Players")
local LP = Players.LocalPlayer

local Nyx = loadstring(game:HttpGet(NYX_URL))()
if type(Nyx) ~= "table" or type(Nyx.CreateWindow) ~= "function" then
	error("[UI-TEST] Nyx nao carregou: " .. tostring(Nyx))
end

-- ===== blackout + azul (predominante do banner) =====
pcall(function()
	Nyx.ConfigFolder = "OMNIX_STUDY6/ui_test"
	Nyx:Configure({
		Theme = {
			Background = Color3.fromRGB(4, 7, 11),
			Surface = Color3.fromRGB(8, 13, 19),
			Raised = Color3.fromRGB(12, 18, 26),
			Element = Color3.fromRGB(16, 24, 33),
			Hover = Color3.fromRGB(22, 33, 45),
			Stroke = Color3.fromRGB(34, 50, 66),
			Text = Color3.fromRGB(232, 240, 248),
			SubText = Color3.fromRGB(150, 170, 188),
			Muted = Color3.fromRGB(96, 116, 134),
			Accent = ACCENT,
			Accent2 = ACCENT,
			Backdrop = false,
			GlowPower = 0,
		},
		Font = "Montserrat",
		Roundness = 1.0,         -- arredondado, limpo
		TextScale = 0.95,
		AnimationSpeed = 1.0,
		ReduceMotion = false,
		Effects = false,
		Presets = {
			Smooth = { 9.5, 1 },
			Glide = { 13, 1 },
			Soft = { 8.5, 0.9 },
			Fluid = { 12, 0.85 },
			Snappy = { 16, 0.92 },
		},
		Notifications = { Position = "TopRight", Duration = 3, Look = "Compact", Timer = "Seconds" },
	})
end)

local Win = Nyx:CreateWindow({
	Title = "OMNIX",
	Credit = "Below",
	Subtitle = "raid farm - teste",
	SaveId = "havert-omnix-ui-test",
	Icon = "electricity",
	ToggleKey = "RightShift",
	ToggleButton = "Auto",
	ButtonText = "OMNIX",
	ScreenFill = { 0.94, 0.88 },
	Sidebar = "Auto",
	Hint = true,
	ConfirmClose = false,
	Language = "Auto",
	TopBar = "Classic",
	KeybindList = false,
})

-- ===== banner: local (Downloads/Pictures) > cache > repo publico =====
local function readBannerFile(path, minBytes)
	if type(readfile) ~= "function" then return nil end
	local ok, d = pcall(readfile, path)
	if ok and type(d) == "string" and #d > (minBytes or 500) then return d end
	return nil
end

local function findLocalBanner()
	local dlDirs = { "/sdcard/Download", "/storage/emulated/0/Download", "/workspace/Downloads" }
	local otherDirs = { "/sdcard/Download/Downloads", "/sdcard/Pictures", "/sdcard/Delta/Workspace" }
	local exts = { "jpg", "jpeg", "png", "webp" }
	-- 1) nome canonico banner.*
	for _, dir in ipairs(dlDirs) do
		for _, ext in ipairs(exts) do
			local p = dir .. "/banner." .. ext
			local d = readBannerFile(p, 500)
			if d then return p, d end
		end
	end
	for _, dir in ipairs(otherDirs) do
		for _, ext in ipairs(exts) do
			local p = dir .. "/banner." .. ext
			local d = readBannerFile(p, 500)
			if d then return p, d end
		end
	end
	if type(listfiles) ~= "function" then return nil, nil end
	-- 2) qualquer imagem com "banner" no nome
	for _, dir in ipairs(dlDirs) do
		local ok, files = pcall(listfiles, dir)
		if ok and type(files) == "table" then
			for _, f in ipairs(files) do
				local fp = tostring(f)
				if not fp:find("/", 1, true) then fp = dir .. "/" .. fp end
				local lf = fp:lower()
				if lf:find("banner", 1, true) and (lf:match("%.jpe?g$") or lf:match("%.png$") or lf:match("%.webp$")) then
					local d = readBannerFile(fp, 5000)
					if d then return fp, d end
				end
			end
		end
	end
	-- 3) fallback: maior imagem do Download (so Downloads)
	local bestPath, bestData, bestSize = nil, nil, 0
	for _, dir in ipairs(dlDirs) do
		local ok, files = pcall(listfiles, dir)
		if ok and type(files) == "table" then
			for _, f in ipairs(files) do
				local fp = tostring(f)
				if not fp:find("/", 1, true) then fp = dir .. "/" .. fp end
				local lf = fp:lower()
				if lf:match("%.jpe?g$") or lf:match("%.png$") or lf:match("%.webp$") then
					local d = readBannerFile(fp, 5000)
					if d and #d > bestSize then bestSize, bestPath, bestData = #d, fp, d end
				end
			end
		end
	end
	if bestPath then return bestPath, bestData end
	return nil, nil
end

local function bannerAsset()
	if type(getcustomasset) ~= "function" or type(writefile) ~= "function" then return nil end
	local path = "OMNIX_STUDY6/ui_test/banner.jpg"
	local ok, asset = pcall(function()
		local data = nil
		-- 1) arquivo local novo no Downloads
		local lp, ld = findLocalBanner()
		if ld then data = ld end
		-- 2) cache local
		if not data and type(readfile) == "function" then
			local okr, d = pcall(readfile, path)
			if okr and type(d) == "string" and #d > 500 then data = d end
		end
		-- 3) repo
		if not data then
			local okh, d = pcall(function() return game:HttpGet(BANNER_URL) end)
			if okh and type(d) == "string" and #d > 500 then data = d end
		end
		if not data then error("sem banner") end
		pcall(function() makefolder("OMNIX_STUDY6") end)
		pcall(function() makefolder("OMNIX_STUDY6/ui_test") end)
		writefile(path, data)
		return getcustomasset(path)
	end)
	if ok and type(asset) == "string" then return asset end
	return nil
end

local Farm = Win:AddTab({ Name = "Farm", Icon = "electricity", Description = "raid farm - teste visual" })

local function applyBannerBackground(win, asset)
	if not asset or not win or not win.Gui then return false end
	local ok = pcall(function()
		local rootWin = win.Gui:FindFirstChild("Window", true)
		local body = rootWin and rootWin:FindFirstChild("Body", true)
		if not body then return end
		local old = body:FindFirstChild("OMNIX_BannerBg")
		if old then old:Destroy() end
		for _, c in ipairs(body:GetChildren()) do
			if c.Name == "Backdrop" or c:IsA("CanvasGroup") then c.Visible = false end
			if c:IsA("Frame") and c.Parent == body and c.BackgroundTransparency >= 0.25 and c.BackgroundTransparency <= 0.35 then
				c.BackgroundTransparency = 0.58
			end
		end
		local holder = Instance.new("Frame")
		holder.Name = "OMNIX_BannerBg"
		holder.Size = UDim2.fromScale(1, 1)
		holder.BackgroundTransparency = 1
		holder.ZIndex = 0
		holder.ClipsDescendants = true
		holder.Parent = body
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 16)
		corner.Parent = holder
		local img = Instance.new("ImageLabel")
		img.Name = "BannerImage"
		img.Size = UDim2.fromScale(1, 1)
		img.BackgroundTransparency = 1
		img.Image = asset
		img.ScaleType = Enum.ScaleType.Crop
		img.ImageTransparency = 0.08
		img.ZIndex = 0
		img.Parent = holder
		local shade = Instance.new("Frame")
		shade.Name = "BannerShade"
		shade.Size = UDim2.fromScale(1, 1)
		shade.BackgroundColor3 = Color3.fromRGB(4, 7, 11)
		shade.BackgroundTransparency = 0.5
		shade.BorderSizePixel = 0
		shade.ZIndex = 0
		shade.Parent = holder
		local grad = Instance.new("UIGradient")
		grad.Rotation = 90
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.55, 0.45),
			NumberSequenceKeypoint.new(1, 0.68),
		})
		grad.Parent = shade
	end)
	return ok
end

local asset = bannerAsset()
if asset then
	applyBannerBackground(Win, asset)
end

local S_Auto = Farm:AddSection({ Name = "Auto-Farm", Icon = "play", Side = "Left" })
local S_Stats = Farm:AddSection({ Name = "Raid", Icon = "activity", Side = "Right" })
local S_Acoes = Farm:AddSection({ Name = "Acoes", Icon = "mouse-pointer-click", Side = "Left" })

local sim = { on = true, raid = 1, round = 0, kills = 0, bat = 73, maxBat = 73, lines = 0 }
local LStatus, LLast, LCount

local function lastLine(msg)
	sim.lines = sim.lines + 1
	if LStatus then LStatus:Set(msg) end
	if LLast then LLast:Set(msg) end
	if LCount then LCount:Set("Linhas: " .. sim.lines) end
end

local ToggleSim = S_Auto:AddToggle({
	Name = "Simular raid",
	Tooltip = "Liga/desliga a simulacao (nao faz nada no jogo)",
	Default = true,
	Flag = "sim_raid",
	OffOnClose = false,
	Callback = function(on)
		sim.on = (on == true)
		Nyx:Notify({ Title = "Simulacao", Content = sim.on and "ligada" or "desligada", Type = "info" })
	end,
})
LStatus = S_Auto:AddLabel("Iniciando...")
local PStep = S_Auto:AddProgress({ Name = "Passo da entrada", Max = 8, Value = 0, Format = "Count" })

local Tiles = S_Stats:AddStats({
	Columns = 2,
	{ Name = "Raid", Value = 1, Icon = "flag" },
	{ Name = "Kills", Value = 0, Icon = "skull" },
	{ Name = "Bateria", Value = 73, Icon = "battery-charging" },
	{ Name = "Nivel", Value = 57, Icon = "star" },
})
local PInfo = S_Stats:AddParagraph({ Title = "Estado", Content = "aguardando..." })

S_Acoes:AddButton({ Name = "NOVA ENTRADA (hub)", Callback = function()
	PStep:Set(0, 8)
	task.spawn(function()
		for i = 1, 8 do
			task.wait(0.35)
			PStep:Set(i, 8)
			lastLine("[STEP] " .. i .. "/8 entrada simulada")
		end
		Nyx:Notify({ Title = "Entrada", Content = "8/8 passos (simulado)", Type = "success" })
	end)
end})
S_Acoes:AddButton({ Name = "COPIAR LOG", Callback = function()
	local txt = "log simulado raid=" .. sim.raid .. " kills=" .. sim.kills
	if type(setclipboard) == "function" then pcall(setclipboard, txt) end
	Nyx:Notify({ Title = "Log copiado", Content = txt, Type = "success" })
end})
S_Acoes:AddButton({ Name = "COPIAR ULTIMA RAID", Callback = function()
	Nyx:Notify({ Title = "Sem raid salva", Content = "teste de UI nao salva arquivo", Type = "warning" })
end})

-- preview das abas extras (so visual: botoes mostram notificacao de teste)
local function mockTab(name, icon, desc, sections)
	local tab = Win:AddTab({ Name = name, Icon = icon, Description = desc })
	for i, sec in ipairs(sections) do
		local s2 = tab:AddSection({ Name = sec[1], Icon = sec[2], Side = (i % 2 == 1) and "Left" or "Right" })
		for _, el in ipairs(sec[3]) do
			if el[1] == "button" then
				s2:AddButton({ Name = el[2], Callback = function()
					Nyx:Notify({ Title = el[2], Content = "teste visual (" .. name .. ")", Type = "info" })
				end })
			elseif el[1] == "toggle" then
				s2:AddToggle({ Name = el[2], Default = false, Callback = function(on)
					Nyx:Notify({ Title = el[2], Content = on and "ON" or "OFF", Type = "info" })
				end })
			elseif el[1] == "dropdown" then
				s2:AddDropdown({ Name = el[2], Options = el[3], Default = el[3][1] })
			elseif el[1] == "slider" then
				s2:AddSlider({ Name = el[2], Min = 10, Max = 90, Default = 45, Increment = 5, Suffix = "%" })
			end
		end
	end
end
mockTab("Morph", "users", "Watch / alien / Master Control", {
	{ "Watch", "refresh-cw", { {"dropdown", "Alien", { "xrl8", "diamond", "heatblast", "fourarms", "greymatter" }}, {"button", "MORPH (AlienMorph)"}, {"button", "UNMORPH (AlienUnMorph)"}, {"button", "PEDIR ALIEN (fila)"} } },
	{ "Master Control", "shield", { {"toggle", "Master Control"}, {"button", "Atualizar lista de aliens"}, {"button", "Mostrar alien atual"} } },
})
mockTab("Heal", "heart", "Cura manual + auto-heal", {
	{ "Cura", "heart", { {"dropdown", "Skill de cura", { "Shield", "SoulSiphon", "PrimordialLightSword", "ChromaticDrain", "AtmosphericAbsorption_WH", "RootedInferno", "SwampField" }}, {"button", "CAST HEAL"} } },
	{ "Auto-Heal", "activity", { {"toggle", "Auto curar"}, {"slider", "Curar abaixo de"}, {"button", "Mostrar HP/status"} } },
})
mockTab("Quest", "list-checks", "Quests (UIManager)", {
	{ "Quests", "list-checks", { {"dropdown", "QuestId", { "Quest_1", "Quest_2", "Quest_3" }}, {"button", "SYNC"}, {"button", "READY"}, {"button", "ACCEPT"}, {"button", "TRACK ON"}, {"button", "TRACK OFF"}, {"button", "CLAIM"}, {"button", "ABANDON"}, {"button", "TALK"} } },
	{ "Lista", "refresh-cw", { {"button", "Recarregar quests"} } },
})
mockTab("Raid", "swords", "Sessao de raid / boss / prompt (manual)", {
	{ "Raid / Sessao", "swords", { {"dropdown", "MissionKey", { "Drones_1", "Drones_2", "Animal_1", "Malware", "Vilgax_AF" }}, {"button", "Escolha LOCAL"}, {"button", "Escolha PUBLICO"}, {"button", "Cancelar sessao"}, {"button", "Iniciar (public)"}, {"button", "HostStart"} } },
	{ "Boss / Prompt", "crosshair", { {"button", "Mostrar boss atual"}, {"button", "Hold ultimo prompt"}, {"button", "Recarregar missions"} } },
})

local LogsTab = Win:AddTab({ Name = "Logs", Icon = "file-text" })
local S_Log = LogsTab:AddSection({ Name = "Ultimo evento", Icon = "terminal", Side = "Left" })
LLast = S_Log:AddLabel("...")
LCount = S_Log:AddLabel("Linhas: 0")
local S_Files = LogsTab:AddSection({ Name = "Arquivos", Icon = "folder", Side = "Right" })
S_Files:AddParagraph({ Title = "Logs por raid", Content = "OMNIX_STUDY6/logs/raid_NNN_AAAA-MM-DD_HH-MM-SS.txt (nao usado neste teste)" })

local SetTab = Win:AddTab({ Name = "Ajustes", Icon = "settings" })
pcall(function() SetTab:AddSettings() end)
pcall(function()
	local cfg = SetTab:AddConfigManager({ Name = "Configs" })
	if cfg and cfg.Section then
		cfg.Section:AddButton({ Name = "Fechar UI (Unload)", Callback = function() Nyx:Unload() end })
	end
end)

pcall(function()
	Nyx:AddActionBar({
		ShowOn = "Touch",
		Position = "Top",
		Buttons = {
			{ Text = "SIM", Icon = "refresh-cw", Toggle = "sim_raid" },
			{ Text = "LOG", Icon = "copy", Callback = function() Nyx:Notify({ Title = "LOG", Content = "kills=" .. sim.kills .. " bat=" .. sim.bat, Type = "info" }) end },
			{ Text = "RAID", Icon = "file-down", Callback = function() Nyx:Notify({ Title = "RAID", Content = "raid #" .. sim.raid .. " round " .. sim.round, Type = "info" }) end },
			{ Text = "ENTRAR", Icon = "play", Callback = function() Nyx:Notify({ Title = "ENTRAR", Content = "acao simulada", Type = "info" }) end },
		},
	})
end)

task.spawn(function()
	local alien = "xrl8"
	while true do
		if not sim.on then
			task.wait(0.5)
		else
			for round = 1, 3 do
				if not sim.on then break end
				sim.round = round
				Tiles:Set("Raid", tostring(round) .. "/3")
				lastLine("[RAID] ROUND " .. round .. " INICIADO | alien=" .. alien .. " bat=" .. sim.bat)
				Nyx:Notify({ Title = "Round " .. round, Content = "alien " .. alien .. " | bat " .. sim.bat, Type = "info" })
				local t0 = os.clock()
				local nextKill = t0 + 1.5
				while os.clock() - t0 < 12 do
					if not sim.on then break end
					task.wait(0.5)
					sim.bat = math.max(0, sim.bat - 1)
					if os.clock() >= nextKill then
						nextKill = os.clock() + 3
						sim.kills = sim.kills + 1
						Tiles:Set("Kills", sim.kills)
						lastLine("[KILL] inimigo simulado | kills=" .. sim.kills)
					end
					Tiles:Set("Bateria", sim.bat)
					PInfo:Set(nil, "round=" .. round .. "/3 | alien=" .. alien .. " | bat=" .. sim.bat)
				end
				if not sim.on then break end
				lastLine("[RAID] ROUND " .. round .. " TERMINOU (intervalo) | bat=" .. sim.bat)
				alien = "Human"
				local t1 = os.clock()
				while os.clock() - t1 < 8 do
					if not sim.on then break end
					task.wait(0.5)
					sim.bat = math.min(sim.maxBat, sim.bat + 2)
					Tiles:Set("Bateria", sim.bat)
					PInfo:Set(nil, "round=" .. round .. "/3 | alien=" .. alien .. " | bat=" .. sim.bat)
				end
				alien = "xrl8"
			end
			if sim.on then
				local lv = 57 + sim.raid * 10
				Tiles:Set("Nivel", lv)
				lastLine("[END] Resultado=Complete Round=3/3 kills=" .. sim.kills)
				Nyx:Notify({ Title = "Raid completa", Content = sim.kills .. " kills", Type = "success" })
			end
			task.wait(5)
			sim.raid = sim.raid + 1
			sim.kills = 0
			Tiles:Set("Kills", 0)
			Tiles:Set("Raid", "1/3")
		end
	end
end)

lastLine("[BOOT] TESTE DE UI v1.6 (banner no fundo da janela + abas Morph/Heal/Quest/Raid)")
