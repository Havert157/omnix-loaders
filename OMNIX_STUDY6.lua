-- // OMNIX_STUDY6.lua v7.9.0 (banner como plano de fundo da UI + abas Morph/Heal/Quest/Raid + AUTO OFF corrigido)
-- AUTO-FARM da raid Drones_1 (Defense of the Earth) sem nenhuma acao manual:
--   1) HUB: entra sozinho (Camper -> Aceitar -> Local -> HostStart) e agenda
--      auto-exec no proximo servidor via queue_on_teleport (run.lua local/URL).
--   2) RAID: ao nascer no servidor da raid (phase=raid), vira xrl8 quando
--      possivel, acha inimigos em workspace.Enemys, acompanha com TP curto,
--      bate com Remotes.Character.PVP.Punch (combo 1..4 + alvo) ate matar.
--   3) BATERIA: AlienMorph so aceita com Battery >= 45 (RechargeValue).
--      xrl8 drena ~1/s; Humano recarrega ~2/s. Na raid o servidor RECUSA
--      AlienUnMorph (retorna false) - confirmado no log da raid 001 - entao
--      manual unmorph nao existe na raid: o script morfa so quando ha
--      inimigos/rodada e fica xrl8 ate a bateria zerar; quando zera o jogo
--      forca Human e recarrega ~2/s no intervalo. Humano com inimigos:
--      recua (nao morre) e volta a morfar quando Battery >= 45.
--   4) FIM: vota "Return" no EndMission -> volta pro hub -> AUTO re-entra.
--   5) Log persistente em arquivo + clipboard (so o final).
--      No fim da raid (EndMission) cria a pasta OMNIX_STUDY6/logs e salva
--      cada raid com nome unico: logs/raid_001_2026-12-29_19-31-45.txt
--      (nunca sobrescreve), e joga o final no clipboard.
--      Botao COPIAR ULTIMA RAID re-copia o arquivo mais recente.
--   6) UI: Nyx UI (MIT, mobile-first, single-file) carregada via loadstring;
--      no celular: botao flutuante OMNIX + action bar no topo (AUTO/LOG/RAID/ENTRAR).
--      Abas Farm (toggle AUTO, passo, status, tiles, acoes), Logs e Ajustes
--      (tema, configs). Nucleo fala so com o adapter UI.* -> trocar a lib de UI
--      nao mexe no farm. Fallback: painel local se o Nyx nao carregar.

local VERSION = "7.9.0"
local DIR = "OMNIX_STUDY6"
local LOGFILE = DIR .. "/log.txt"
local LOGS_DIR = DIR .. "/logs"
local ULTIMA_PTR = LOGS_DIR .. "/ultima.txt"
local RAID_COUNT = DIR .. "/raid_count.txt"
local STATEFILE = DIR .. "/state.txt"
local AUTOFILE = DIR .. "/auto.txt"
local RUNFILE = DIR .. "/run.lua"
local LOADER_URL = "https://raw.githubusercontent.com/Havert157/omnix-loaders/main/OMNIX_STUDY6.lua"
local MAIN_PLACE = 131073412590872
local TARGET_POS = Vector3.new(-1173, 9, -3452)

local MORPH_ALIEN = "xrl8"
-- RechargeValue do jogo = 45: AlienMorph retorna false com Battery < 45.
-- Abaixo disso o Humano recarrega ~2/s ate passar de 45.
local BATTERY_MIN_MORPH = 45
local PUNCH_PATH = "Remotes.Character.PVP.Punch"
local MORPH_PATH = "Remotes.Character.Morph.AlienMorph"
local UNMORPH_PATH = "Remotes.Character.Morph.AlienUnMorph"
local ENDMISSION_PATH = "Remotes.UIManager.EndMission"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local PPS = game:GetService("ProximityPromptService")
local LP = Players.LocalPlayer

local Logs = {}
local RaidLines = {}
local RaidCapture = false
local UI = {}
local STEP_N, STEP_TOTAL = 0, 8
local DialoguePages = {}
local MissionEvents = {}
local missionKey = nil
local answeredSession = false
local lastPromptRef = nil
local lastClipCount = -1
local lastState = ""
local entryBusy = false
local entryManual = false
local runEntry -- forward
local onEndMissionShow -- forward
local voteReturn -- forward
local doEntryWithRetry -- forward

local Combat = {
	kills = 0,
	combo = 0,
	failStreak = 0,
	lastMorphTry = 0,
	lastMorphLog = 0,
	lastNoEnemyLog = 0,
	lastMoveLog = 0,
	lastUiAt = 0,
	raidStart = os.clock(),
	round = 0,
	endShown = false,
	endPayload = nil,
	voted = false,
	voteTries = 0,
	nextVoteAt = 0,
	enemyLogged = {},
	aliveMap = {},
	objectives = {},
	hitLogCount = 0,
	missCount = 0,
	failCount = 0,
	morphTries = 0,
	morphOk = 0,
	punchOk = 0,
	learned = false,
	roundActive = false,
	lastUnmorphTry = 0,
	lastUnmorphLog = 0,
	unmorphTries = 0,
	unmorphOk = 0,
	unmorphFails = 0,
	unmorphBlocked = false,
	lastAlien = nil,
	forcedUnmorph = 0,
	lastRetreatLog = 0,
	lowBatLog = 0,
	maxBat = 0,
	lastEnemyLogAt = 0,
	lastEnemyCount = -1,
	emptySince = nil,
}

local TOKEN = {}
local STOP = false

local function now() return os.date("%H:%M:%S") end
local function safe(v) local ok, s = pcall(tostring, v); return ok and s or "<err>" end
local function short(v, n)
	local s = safe(v):gsub("[%\n\r\t]", " ")
	n = n or 250
	if #s > n then s = s:sub(1, n) .. "..." end
	return s
end

local function deep(v, depth, seen, budget)
	depth = depth or 2
	seen = seen or {}
	budget = budget or 14
	local t = type(v)
	if t == "table" then
		if seen[v] then return "<rec>" end
		if depth <= 0 then return "{...}" end
		seen[v] = true
		local parts, n = {}, 0
		local ok = pcall(function()
			for k, val in pairs(v) do
				n = n + 1
				if n > budget then parts[#parts + 1] = "..."; break end
				local ks = (type(k) == "string") and k or ("[" .. tostring(k) .. "]")
				parts[#parts + 1] = ks .. "=" .. deep(val, depth - 1, seen, 8)
			end
		end)
		seen[v] = nil
		if not ok then return "{<err>}" end
		return "{" .. table.concat(parts, ", ") .. "}"
	elseif t == "string" then
		local s = v:gsub("[%\n\r\t]", " ")
		if #s > 180 then s = s:sub(1, 180) .. "..." end
		return string.format("%q", s)
	elseif t == "number" or t == "boolean" or t == "nil" then
		return tostring(v)
	elseif t == "userdata" then
		local okn, s = pcall(function() return v:GetFullName() end)
		if okn and type(s) == "string" then return "Inst(" .. s .. ")" end
		local ok2, s2 = pcall(tostring, v)
		return ok2 and s2 or "<userdata>"
	else
		local ok2, s = pcall(tostring, v)
		return ok2 and s or ("<" .. t .. ">")
	end
end

local function dshort(v, n)
	local ok, s = pcall(deep, v, 2)
	if not ok then s = "<deep-err>" end
	n = n or 300
	if #s > n then s = s:sub(1, n) .. "..." end
	return s
end

local function alive()
	if STOP then return false end
	if type(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and type(g) == "table" and g.OMNIX_STUDY6_TOKEN ~= nil and g.OMNIX_STUDY6_TOKEN ~= TOKEN then
			return false
		end
	end
	return true
end

-- ===== arquivos =====
local function ensureDir()
	if type(isfolder) == "function" then
		local ok, v = pcall(isfolder, DIR)
		if ok and v then
			if type(makefolder) == "function" then pcall(makefolder, LOGS_DIR) end
			return
		end
	end
	if type(makefolder) == "function" then
		pcall(makefolder, DIR)
		pcall(makefolder, LOGS_DIR)
	end
end

local function fileWrite(path, content)
	if type(writefile) ~= "function" then return false end
	local ok = pcall(writefile, path, content)
	return ok
end

-- write com retry de pasta (Delta as vezes precisa da pasta criada)
local function writeLog(path, content)
	if type(writefile) ~= "function" then return false end
	local ok = pcall(writefile, path, content)
	if ok then return true end
	if type(makefolder) == "function" then
		pcall(makefolder, DIR)
		pcall(makefolder, LOGS_DIR)
	end
	ok = pcall(writefile, path, content)
	return ok
end

local function fileAppend(line)
	if type(appendfile) == "function" then
		local ok = pcall(appendfile, LOGFILE, line .. "\n")
		if ok then return end
	end
	if type(writefile) == "function" then
		pcall(writefile, LOGFILE, table.concat(Logs, "\n") .. "\n")
	end
end

local function fileRead(path)
	if type(readfile) ~= "function" then return nil end
	local ok, data = pcall(readfile, path)
	if ok and type(data) == "string" then return data end
	return nil
end

local function readPhase()
	local s = fileRead(STATEFILE) or ""
	s = s:gsub("%s+", "")
	if s == "raid" then return "raid" end
	return "idle"
end

local function writePhase(p)
	fileWrite(STATEFILE, p)
end

-- auto repetir raids: ao voltar pro hub com phase=raid, re-entra sozinho
local function readAuto()
	local s = fileRead(AUTOFILE) or "on"
	s = s:gsub("%s+", "")
	return s ~= "off"
end

local function writeAuto(on)
	fileWrite(AUTOFILE, on and "on" or "off")
end

local function loadLogFile()
	local data = fileRead(LOGFILE)
	if not data then return end
	local trimmed = false
	for line in string.gmatch(data, "[^\n]+") do Logs[#Logs + 1] = line end
	if #Logs > 6000 then
		trimmed = true
		local nl = {}
		for i = #Logs - 5999, #Logs do nl[#nl + 1] = Logs[i] end
		Logs = nl
	end
	if trimmed then
		fileWrite(LOGFILE, table.concat(Logs, "\n") .. "\n")
	end
end

-- ===== log + clipboard =====
local function log(tag, msg)
	if not alive() then return end
	local line = "[" .. now() .. "][" .. tag .. "] " .. msg
	if #line > 420 then line = line:sub(1, 417) .. "..." end
	print(line)
	Logs[#Logs + 1] = line
	if RaidCapture then RaidLines[#RaidLines + 1] = line end
	if #Logs > 6000 then table.remove(Logs, 1) end
	pcall(fileAppend, line)
	if UI.setStatus then UI.setStatus(msg) end
	if UI.pushLog then UI.pushLog("[" .. tag .. "] " .. msg) end
	if UI.setCount then UI.setCount(#Logs) end
end

-- copia so o FINAL do log (o clipboard do Android/Delta corta logs grandes,
-- e o corte antigo escondia justamente o combate e o fim da raid)
local function tailOf(lines, maxLines, maxChars)
	maxLines = maxLines or 150
	maxChars = maxChars or 18000
	local picked, used = {}, 0
	for i = #lines, 1, -1 do
		local ln = lines[i]
		if #picked >= maxLines or used + #ln + 1 > maxChars then break end
		picked[#picked + 1] = ln
		used = used + #ln + 1
	end
	local rev = {}
	for i = #picked, 1, -1 do rev[#rev + 1] = picked[i] end
	return table.concat(rev, "\n"), #rev
end

local function tailText(maxLines, maxChars)
	return tailOf(Logs, maxLines, maxChars)
end

local function syncClipboard(force)
	if not alive() then return end
	if type(setclipboard) ~= "function" then return end
	if not force and #Logs == lastClipCount then return end
	lastClipCount = #Logs
	local txt = tailText()
	pcall(setclipboard, txt)
end

-- nome unico por raid: logs/raid_001_2026-12-29_19-31-45.txt
-- numero vem do maior "raid_NNN" existente na pasta (listfiles) ou do contador
local function nextRaidFile()
	local n = 0
	if type(listfiles) == "function" then
		local ok, files = pcall(listfiles, LOGS_DIR)
		if ok and type(files) == "table" then
			for _, f in ipairs(files) do
				local num = string.match(tostring(f), "raid_(%d+)")
				if num then
					local v = tonumber(num)
					if v and v > n then n = v end
				end
			end
		end
	end
	local cv = tonumber((fileRead(RAID_COUNT) or ""):match("%d+")) or 0
	if cv > n then n = cv end
	n = n + 1
	writeLog(RAID_COUNT, tostring(n))
	local stamp = os.date("%Y-%m-%d_%H-%M-%S")
	return string.format("%s/raid_%03d_%s.txt", LOGS_DIR, n, stamp), n
end

-- salva a raid inteira em arquivo (nome unico) e joga o final no clipboard.
-- chamado no EndMission (fim da raid, antes do teleport de volta pro hub).
local function saveRaidLog(stage)
	if #RaidLines == 0 then return end
	if not Combat.raidFile then
		Combat.raidFile, Combat.raidNum = nextRaidFile()
	end
	local full = table.concat(RaidLines, "\n") .. "\n"
	local okFile = writeLog(Combat.raidFile, full)
	writeLog(ULTIMA_PTR, Combat.raidFile)
	local txt, n = tailOf(RaidLines, 150, 18000)
	if type(setclipboard) == "function" then
		pcall(setclipboard, txt)
		lastClipCount = #Logs
	end
	log("LOG_FILE", "raid salva " .. tostring(stage or "") .. ": " ..
		(okFile and Combat.raidFile or "falha") .. " | linhas=" .. #RaidLines ..
		" | clipboard=" .. n)
end

local function copyLastRaid()
	local path = (fileRead(ULTIMA_PTR) or ""):gsub("%s+", "")
	local data = nil
	if #path > 0 then data = fileRead(path) end
	if (not data or #data == 0) and type(listfiles) == "function" then
		-- fallback: procura o raid_NNN mais alto na pasta
		local best, bestN = nil, -1
		local ok, files = pcall(listfiles, LOGS_DIR)
		if ok and type(files) == "table" then
			for _, f in ipairs(files) do
				local num = tonumber(string.match(tostring(f), "raid_(%d+)"))
				if num and num > bestN then bestN = num; best = f end
			end
		end
		if best then data = fileRead(best) end
	end
	if not data or #data == 0 then return false, 0 end
	local lines = {}
	for ln in string.gmatch(data, "[^\n]+") do lines[#lines + 1] = ln end
	local txt, n = tailOf(lines, 150, 18000)
	if type(setclipboard) == "function" then
		pcall(setclipboard, txt)
		lastClipCount = #Logs
		return true, n
	end
	return false, n
end

-- ===== helpers =====
local function gp(root, path)
	local c = root
	for p in string.gmatch(path, "[^%.]+") do c = c and c:FindFirstChild(p) end
	return c
end
local function gv(x) local ok, v = pcall(function() return x.Value end); return ok and v or nil end
local function hrp() local c = LP and LP.Character; return c and (c:FindFirstChild("HumanoidRootPart") or c.PrimaryPart) end
local function hum() local c = LP and LP.Character; return c and c:FindFirstChildOfClass("Humanoid") end
local function getTmp() return gp(LP, "atributos.Temporary.Ominitrix_Properties_Temporary") end
local function getAlien()
	local t = getTmp()
	return t and gv(t:FindFirstChild("ActualAlien")) or nil
end
local function getBattery()
	local t = getTmp()
	local v = t and gv(t:FindFirstChild("Battery"))
	return tonumber(v)
end
local function getPunch() return gp(RS, PUNCH_PATH) end
local function getMorph() return gp(RS, MORPH_PATH) end
local function getUnmorph() return gp(RS, UNMORPH_PATH) end

-- ===== queue_on_teleport =====
local function findQueueFn()
	local names = {"queue_on_teleport", "queueonteleport", "queue_on_tp", "queueontp", "queueteleport"}
	local function check(tbl, prefix)
		if tbl == nil then return nil end
		for _, n in ipairs(names) do
			local ok, v = pcall(function() return tbl[n] end)
			if ok and type(v) == "function" then return v, prefix .. n end
		end
		return nil
	end
	local envs = {}
	if type(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and g ~= nil then envs[#envs + 1] = {g, "getgenv()."} end
	end
	if type(getfenv) == "function" then
		local ok, g = pcall(getfenv, 0)
		if ok and g ~= nil then envs[#envs + 1] = {g, "getfenv(0)."} end
	end
	envs[#envs + 1] = {_G, "_G."}
	for _, e in ipairs(envs) do
		local fn, name = check(e[1], e[2])
		if fn then return fn, name end
		local ok, syn = pcall(function() return e[1].syn end)
		if ok and syn ~= nil then
			local fn2, name2 = check(syn, e[2] .. "syn.")
			if fn2 then return fn2, name2 end
		end
	end
	return nil
end

local function clearQueue()
	local names = {"clear_teleport_queue", "clearteleportqueue"}
	local envs = {}
	if type(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and g ~= nil then envs[#envs + 1] = g end
	end
	envs[#envs + 1] = _G
	for _, env in ipairs(envs) do
		for _, n in ipairs(names) do
			local ok, v = pcall(function() return env[n] end)
			if ok and type(v) == "function" then pcall(v); return true end
		end
		local ok, syn = pcall(function() return env.syn end)
		if ok and syn ~= nil then
			for _, n in ipairs(names) do
				local ok2, v = pcall(function() return syn[n] end)
				if ok2 and type(v) == "function" then pcall(v); return true end
			end
		end
	end
	return false
end

local function cacheRunLua()
	if type(writefile) ~= "function" then return false end
	local ok, src = pcall(function()
		return game:HttpGet(LOADER_URL .. "?t=" .. tostring(math.floor(os.time())))
	end)
	if ok and type(src) == "string" and #src > 200 then
		local okw = pcall(writefile, RUNFILE, src)
		if okw then log("CACHE", "run.lua salvo (" .. #src .. " bytes)") return true end
	end
	log("CACHE", "falha ao baixar run.lua; queue vai usar URL direta")
	return false
end

local function queuePayload()
	-- tenta arquivo local primeiro (sem rede), senao URL.
	-- OMNIX_AUTO_RESUME=true marca que este boot veio do queue_on_teleport
	-- (retorno automatico da raid); SEM a flag = loadstring rodado na mao.
	return "pcall(function() getgenv().OMNIX_AUTO_RESUME = true end)\n" ..
		"local ok, src = pcall(function() return readfile('" .. RUNFILE .. "') end)\n" ..
		"if ok and type(src) == 'string' and #src > 200 then\n" ..
		"  local f = loadstring(src)\n" ..
		"  if f then pcall(f); return end\n" ..
		"end\n" ..
		"loadstring(game:HttpGet('" .. LOADER_URL .. "'))()\n"
end

local function registerQueue()
	local fn, name = findQueueFn()
	if not fn then
		log("QUEUE", "queue_on_teleport INDISPONIVEL neste executor")
		return false
	end
	clearQueue()
	local ok, err = pcall(fn, queuePayload())
	log("QUEUE", tostring(name) .. " -> " .. (ok and "OK (auto-exec no proximo servidor)" or ("ERR " .. short(err, 120))))
	return ok
end

-- ===== UI (adapter) =====
-- O nucleo do farm nao conhece biblioteca de UI: fala so com UI.setStatus,
-- UI.setProgress, UI.setCount, UI.pushLog, UI.refreshInfo, UI.notify.
-- UI principal: Nyx UI (MIT, mobile-first, single-file, 812 icones).
--   https://github.com/tazasa/nyx-ui  ->  no celular: botao flutuante + action bar.
-- Fallback local: painel simples (caso o Nyx nao carregue).
local NYX_URL = "https://raw.githubusercontent.com/tazasa/nyx-ui/main/Nyx_Library.lua"
local NYX_ICON = "electricity"
-- Tema blackout + acento azul extraido do banner (banner.jpg: hue dominante ~205, paleta media #435764).
local ACCENT = Color3.fromRGB(52, 123, 173) -- #347BAD
local BANNER_URL = "https://raw.githubusercontent.com/Havert157/omnix-loaders/main/banner.jpg"
local BANNER_CACHE = DIR .. "/ui/banner.jpg"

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

local function getBannerAsset()
	if type(getcustomasset) ~= "function" or type(writefile) ~= "function" then return nil end
	local ok, asset = pcall(function()
		local data = nil
		local _, ld = findLocalBanner()
		if ld then data = ld end
		if not data then data = readBannerFile(BANNER_CACHE, 500) end
		if not data then
			local okh, d = pcall(function() return game:HttpGet(BANNER_URL) end)
			if okh and type(d) == "string" and #d > 500 then data = d end
		end
		if not data then error("sem banner") end
		pcall(function() makefolder(DIR) end)
		pcall(function() makefolder(DIR .. "/ui") end)
		writefile(BANNER_CACHE, data)
		return getcustomasset(BANNER_CACHE)
	end)
	if ok and type(asset) == "string" then return asset end
	return nil
end

-- coloca o banner como plano de fundo real da janela Nyx (atras de tudo, sem girar)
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
			-- rail (sidebar) e content (paginas) ficam translucidos pra deixar o banner aparecer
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

-- ===== extras manuais: Morph, Heal, Quest, Raid/Boss, Prompt =====
local Manual = {
	autoHeal = false, healFrac = 0.45, healSkill = "Shield", lastHealAt = 0,
	alien = "", quest = "", mission = "", boss = nil, lastPrompt = nil,
}
local HEAL_PATHS = {
	Shield = "AliensPowerRemotes.greymatter.Shield",
	SoulSiphon = "GrimoiresPowerRemotes.Dark_Grimoire.Grimoire_SoulSiphon",
	PrimordialLightSword = "SwordsPowerRemotes.Specific_Attacks.Primordial_Light_Sword",
	ChromaticDrain = "AliensPowerRemotes.chromastone.Chromatic_Drain",
	AtmosphericAbsorption_WH = "AliensPowerRemotes.waterhazard.Atmospheric_Absorption",
	RootedInferno = "AliensPowerRemotes.swampfire.Rooted_Inferno",
	SwampField = "AliensPowerRemotes.swampfire.Swamp_Field",
}
local HEAL_NAMES = {"Shield","SoulSiphon","PrimordialLightSword","ChromaticDrain","AtmosphericAbsorption_WH","RootedInferno","SwampField"}

local function safeRequirePath(path)
	local inst = gp(RS, path)
	if not inst then return nil end
	local ok, res = pcall(require, inst)
	if ok then return res end
	return nil
end

local function listAliens()
	local out, seen = {}, {}
	local function add(n)
		n = tostring(n or "")
		if n ~= "" and not seen[n] then seen[n] = true; out[#out + 1] = n end
	end
	local af = gp(LP, "atributos.Aliens")
	if af then for _, c in ipairs(af:GetChildren()) do add(c.Name) end end
	if #out == 0 then
		local rsA = RS:FindFirstChild("Aliens")
		if rsA then
			for _, folder in ipairs(rsA:GetChildren()) do
				if folder:IsA("Folder") then
					for _, a in ipairs(folder:GetChildren()) do add(a.Name) end
				end
			end
		end
	end
	if #out == 0 then
		for _, n in ipairs({"xrl8","diamond","heatblast","ripjaws","wildmutt","fourarms","greymatter"}) do add(n) end
	end
	table.sort(out)
	return out
end

local function listMissions()
	local list = safeRequirePath("Modules.MissionFunction.MissionsList")
	local keys = {}
	if type(list) == "table" then
		for k, v in pairs(list) do
			if type(v) == "table" then keys[#keys + 1] = tostring(v.Mission_Table_Name or k) end
		end
	end
	if #keys == 0 then
		for _, n in ipairs({"Drones_1","Drones_2","Animal_1","Limaxes_1","Beetle_1","Terror_Florest_1","Vilgax_Attack_1","Knights_1","Dna_Aliens_1","Malware","Vilgax_AF","Zombie_Girls","Deja_Vu","Ultimate_Sacrifice"}) do keys[#keys + 1] = n end
	end
	table.sort(keys)
	return keys
end

local function listQuests()
	local ql = safeRequirePath("Modules.MissionFunction.Quests.QuestList")
	local ids = {}
	if type(ql) == "table" then
		for k, v in pairs(ql) do
			if type(v) == "table" then ids[#ids + 1] = tostring(v.Id or k) end
		end
	end
	table.sort(ids)
	if #ids == 0 then ids[1] = "(sem quests carregadas)" end
	return ids
end

local function manualLog(tag, msg, kind)
	log(tag, msg)
	if UI.notify then UI.notify(tag, msg, kind or "info") end
end

local function manualMorph(name)
	name = tostring(name or "")
	if name == "" then manualLog("MORPH", "selecione um alien primeiro", "warning"); return end
	local m = getMorph()
	if not m then manualLog("MORPH", "remote AlienMorph ausente", "warning"); return end
	Manual.alien = name
	task.spawn(function()
		local ok, ret = pcall(function() return m:InvokeServer(name, 0.3) end)
		manualLog("MORPH", "Morph " .. name .. " -> ok=" .. tostring(ok) .. " ret=" .. short(ret, 80), ok and "success" or "warning")
	end)
end

local function manualUnmorph()
	local un = getUnmorph()
	if not un then manualLog("UNMORPH", "remote AlienUnMorph ausente", "warning"); return end
	task.spawn(function()
		local ok, ret = pcall(function() return un:InvokeServer() end)
		manualLog("UNMORPH", "UnMorph -> ok=" .. tostring(ok) .. " ret=" .. short(ret, 80), (ok and ret ~= false) and "success" or "warning")
	end)
end

local function manualQueueMorph(name)
	name = tostring(name or "")
	if name == "" then return end
	local r = gp(RS, "Remotes.Character.Morph.PedirAlien")
	if not r then manualLog("MORPH", "remote PedirAlien ausente", "warning"); return end
	local ok = pcall(function() r:Fire(name) end)
	manualLog("MORPH", "PedirAlien " .. name .. " -> " .. tostring(ok), ok and "success" or "warning")
end

local function manualMasterControl(on)
	local r = gp(RS, "Remotes.ClassUtils.Ominitrix.Power_MasterControl")
	if not r then manualLog("MC", "remote Power_MasterControl ausente", "warning"); return end
	task.spawn(function()
		local ok, ret = pcall(function() return r:InvokeServer(on == true) end)
		manualLog("MC", "MasterControl=" .. tostring(on == true) .. " -> ok=" .. tostring(ok) .. " ret=" .. short(ret, 60), ok and "success" or "warning")
	end)
end

local function manualCastHeal(name, silent)
	name = tostring(name or Manual.healSkill or "Shield")
	Manual.healSkill = name
	local path = HEAL_PATHS[name]
	local r = path and gp(RS, path)
	if not r then
		if not silent then manualLog("HEAL", "remote de cura ausente: " .. safe(name), "warning") end
		return false
	end
	local ok, ret = pcall(function() return r:InvokeServer() end)
	if not silent or not ok then
		manualLog("HEAL", name .. " -> ok=" .. tostring(ok) .. " ret=" .. short(ret, 60), ok and "success" or "warning")
	end
	return ok
end

local function manualUiSend(category, action, ...)
	local r = gp(RS, "Remotes.UIManager." .. category)
	if not r then manualLog("UI", "remote UIManager." .. category .. " ausente", "warning"); return end
	local args = {...}
	local ok = pcall(function() r:FireServer(action, table.unpack(args)) end)
	manualLog("UI", category .. "." .. tostring(action) .. " -> " .. tostring(ok), ok and "success" or "warning")
end

local function manualMission(method, key, mode)
	local r = gp(RS, "Remotes.UI.Mission_Session")
	if not r then manualLog("RAID", "remote Mission_Session ausente", "warning"); return end
	key = tostring(key or Manual.mission or "")
	if key == "" then manualLog("RAID", "selecione uma raid", "warning"); return end
	Manual.mission = key
	local ok
	if method == "Escolha" then
		ok = pcall(function() r:FireServer("Escolha", key, mode or "Local") end)
	else
		ok = pcall(function() r:FireServer("Iniciar", key) end)
	end
	manualLog("RAID", "Mission_Session " .. method .. " " .. key .. (mode and (" " .. mode) or "") .. " -> " .. tostring(ok), ok and "success" or "warning")
end

local function manualHostStart(key)
	local hs = gp(RS, "Remotes.UI.Mission_HostStart")
	if not hs then manualLog("RAID", "remote Mission_HostStart ausente", "warning"); return end
	key = tostring(key or Manual.mission or "")
	if key == "" then manualLog("RAID", "selecione uma raid", "warning"); return end
	Manual.mission = key
	writePhase("raid")
	local ok = pcall(function() hs:FireServer(key) end)
	manualLog("RAID", "HostStart " .. key .. " -> " .. tostring(ok), ok and "success" or "warning")
end

local function manualHoldPrompt()
	local p = Manual.lastPrompt
	if not p then manualLog("PROMPT", "nenhum prompt visivel ainda", "warning"); return end
	task.spawn(function()
		pcall(function() p:InputHoldBegin() end)
		task.wait((p.HoldDuration or 0) + 0.08)
		pcall(function() p:InputHoldEnd() end)
		manualLog("PROMPT", "hold " .. safe(p.Name) .. " -> enviado", "success")
	end)
end

local function startManualLoops()
	task.spawn(function()
		while alive() do
			task.wait(0.4)
			if Manual.autoHeal and os.clock() - Manual.lastHealAt > 1.2 then
				local h = hum()
				if h and h.Health > 0 and h.MaxHealth > 0 and (h.Health / h.MaxHealth) <= Manual.healFrac then
					Manual.lastHealAt = os.clock()
					manualCastHeal(Manual.healSkill, true)
				end
			end
		end
	end)
end

local function uiCopiarLog()
	if not alive() then return end
	local txt, n = tailText()
	if type(setclipboard) == "function" then
		pcall(setclipboard, txt)
		lastClipCount = #Logs
		log("BTN", "COPIAR LOG: " .. n .. " linhas copiadas")
		if UI.notify then UI.notify("Log copiado", tostring(n) .. " linhas no clipboard", "success") end
	else
		print(txt)
		log("BTN", "COPIAR LOG: sem setclipboard; impresso no console")
	end
end

local function uiCopiarUltima()
	if not alive() then return end
	local ok, n = copyLastRaid()
	if ok then
		log("BTN", "COPIAR ULTIMA RAID: " .. n .. " linhas copiadas")
		if UI.notify then UI.notify("Ultima raid copiada", tostring(n) .. " linhas no clipboard", "success") end
	else
		log("BTN", "COPIAR ULTIMA RAID: nenhuma raid salva em " .. LOGS_DIR)
		if UI.notify then UI.notify("Sem raid salva", LOGS_DIR, "warning") end
	end
end

local function uiNovaEntrada()
	if not alive() then return end
	if game.PlaceId ~= MAIN_PLACE then
		log("BTN", "BLOQUEADO: botao so funciona no hub (place atual " .. tostring(game.PlaceId) .. ")")
		if UI.notify then UI.notify("Bloqueado na raid", "NOVA ENTRADA so funciona no hub", "warning") end
		return
	end
	if entryBusy then
		log("BTN", "entrada ja em andamento...")
		return
	end
	writePhase("idle")
	DialoguePages = {}
	MissionEvents = {}
	answeredSession = false
	missionKey = nil
	STEP_N = 0
	log("BTN", "NOVA ENTRADA: iniciando rotina...")
	task.spawn(function()
		doEntryWithRetry(3, true)
	end)
end

local function makeLegacyUI(title)
	local gui = Instance.new("ScreenGui")
	gui.Name = "OMNIX_STUDY6_UI"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local okP = pcall(function() gui.Parent = game:GetService("CoreGui") end)
	if not okP or not gui.Parent then
		local pg = LP:FindFirstChildOfClass("PlayerGui") or LP:WaitForChild("PlayerGui", 10)
		if pg then gui.Parent = pg end
	end
	if not gui.Parent then return end

	local f = Instance.new("Frame")
	f.Size = UDim2.new(0, 350, 0, 292)
	f.Position = UDim2.new(0, 10, 0, 70)
	f.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
	f.BorderSizePixel = 0
	f.Active = true
	f.Parent = gui
	Instance.new("UICorner", f).CornerRadius = UDim.new(0, 10)

	local t = Instance.new("TextLabel")
	t.Size = UDim2.new(1, -16, 0, 22); t.Position = UDim2.new(0, 8, 0, 6)
	t.BackgroundTransparency = 1; t.TextXAlignment = Enum.TextXAlignment.Left
	t.Font = Enum.Font.GothamBold; t.TextSize = 14; t.TextColor3 = Color3.new(1, 1, 1)
	t.Text = title or ("OMNIX AUTO-FARM v" .. VERSION)
	t.Parent = f

	local st = Instance.new("TextLabel")
	st.Size = UDim2.new(1, -16, 0, 56); st.Position = UDim2.new(0, 8, 0, 30)
	st.BackgroundTransparency = 1; st.TextXAlignment = Enum.TextXAlignment.Left
	st.TextYAlignment = Enum.TextYAlignment.Top; st.TextWrapped = true
	st.Font = Enum.Font.Gotham; st.TextSize = 12; st.TextColor3 = Color3.fromRGB(220, 220, 220)
	st.Text = "Iniciando..."
	st.Parent = f

	local prog = Instance.new("TextLabel")
	prog.Size = UDim2.new(1, -16, 0, 18); prog.Position = UDim2.new(0, 8, 0, 88)
	prog.BackgroundTransparency = 1; prog.TextXAlignment = Enum.TextXAlignment.Left
	prog.Font = Enum.Font.GothamBold; prog.TextSize = 12; prog.TextColor3 = Color3.fromRGB(120, 255, 160)
	prog.Text = ""
	prog.Parent = f

	local lc = Instance.new("TextLabel")
	lc.Size = UDim2.new(1, -16, 0, 18); lc.Position = UDim2.new(0, 8, 0, 106)
	lc.BackgroundTransparency = 1; lc.TextXAlignment = Enum.TextXAlignment.Left
	lc.Font = Enum.Font.Gotham; lc.TextSize = 12; lc.TextColor3 = Color3.fromRGB(180, 180, 180)
	lc.Text = "Linhas: " .. #Logs
	lc.Parent = f

	local function mkBtn(text, col, pos, cb)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0.5, -12, 0, 40)
		b.Position = pos
		b.BackgroundColor3 = col
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Font = Enum.Font.GothamBold; b.TextSize = 13; b.Text = text
		b.TextWrapped = true
		b.Parent = f
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
		b.MouseButton1Click:Connect(function()
			if not alive() then return end
			cb(b)
		end)
		return b
	end

	mkBtn("COPIAR LOG", Color3.fromRGB(50, 50, 62), UDim2.new(0, 8, 0, 128), function()
		uiCopiarLog()
	end)
	local bAuto
	bAuto = mkBtn("AUTO: " .. (readAuto() and "ON" or "OFF"), Color3.fromRGB(42, 62, 48), UDim2.new(0.5, 4, 0, 128), function()
		local nowOn = not readAuto()
		writeAuto(nowOn)
		bAuto.Text = "AUTO: " .. (nowOn and "ON" or "OFF")
		log("BTN", "auto repetir raids = " .. (nowOn and "ON" or "OFF"))
	end)
	mkBtn("NOVA ENTRADA", Color3.fromRGB(48, 44, 62), UDim2.new(0, 8, 0, 174), function()
		uiNovaEntrada()
	end)
	mkBtn("COPIAR ULTIMA RAID", Color3.fromRGB(44, 52, 68), UDim2.new(0.5, 4, 0, 174), function()
		uiCopiarUltima()
	end)

	local info = Instance.new("TextLabel")
	info.Size = UDim2.new(1, -16, 0, 34); info.Position = UDim2.new(0, 8, 0, 222)
	info.BackgroundTransparency = 1; info.TextXAlignment = Enum.TextXAlignment.Left
	info.TextYAlignment = Enum.TextYAlignment.Top; info.TextWrapped = true
	info.Font = Enum.Font.Gotham; info.TextSize = 11; info.TextColor3 = Color3.fromRGB(140, 140, 150)
	info.Parent = f

	local function refreshInfo()
		local where = (game.PlaceId == MAIN_PLACE) and "HUB" or "RAID"
		info.Text = "phase=" .. readPhase() .. " | " .. where .. " place=" .. tostring(game.PlaceId) ..
			" | auto=" .. (readAuto() and "ON" or "OFF") ..
			" | kills=" .. tostring(Combat.kills) ..
			" | alien=" .. safe(getAlien())
	end
	refreshInfo()

	UI = {
		gui = gui,
		setStatus = function(msg) st.Text = msg end,
		setProgress = function(n, total) prog.Text = "Passo: " .. tostring(n) .. "/" .. tostring(total or STEP_TOTAL) end,
		setCount = function(n) lc.Text = "Linhas: " .. tostring(n) end,
		pushLog = function(msg) st.Text = msg end,
		refreshInfo = refreshInfo,
		notify = function(tt, content) st.Text = tostring(tt) .. ": " .. tostring(content) end,
		syncAuto = function(on) bAuto.Text = "AUTO: " .. (on and "ON" or "OFF") end,
	}
end

local function makeNyxUI(NyxLib, title)
	pcall(function()
		NyxLib.ConfigFolder = DIR .. "/ui"
		NyxLib:Configure({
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
			Roundness = 1.0,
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
			Notifications = { Position = "TopRight", Duration = 4, Look = "Compact", Timer = "Seconds" },
		})
	end)
	local Win = NyxLib:CreateWindow({
		Title = "OMNIX AUTO-FARM",
		Credit = "Below",
		Subtitle = "v" .. VERSION .. " - " .. ((game.PlaceId == MAIN_PLACE) and "hub" or "raid"),
		SaveId = "havert-omnix-study6",
		Icon = NYX_ICON,
		ToggleKey = "RightShift",
		ToggleButton = "Auto",
		ButtonText = "OMNIX",
		ScreenFill = { 0.94, 0.88 },
		Sidebar = "Auto",
		Hint = false,
		ConfirmClose = false,
		Language = "Auto",
		TopBar = "Classic",
		KeybindList = true,
	})
	pcall(function()
		local banner = getBannerAsset()
		if banner then applyBannerBackground(Win, banner) end
	end)

	local Farm = Win:AddTab({ Name = "Farm", Icon = "electricity", Description = "Raid Defense of the Earth: " .. MORPH_ALIEN .. " + Punch" })
	local S_Auto = Farm:AddSection({ Name = "Auto-Farm", Icon = "play", Side = "Left" })
	local S_Stats = Farm:AddSection({ Name = "Raid", Icon = "activity", Side = "Right" })
	local S_Acoes = Farm:AddSection({ Name = "Acoes", Icon = "mouse-pointer-click", Side = "Left" })

	local ToggleAuto
	ToggleAuto = S_Auto:AddToggle({
		Name = "Auto repetir raids",
		Tooltip = "Volta pro hub, vota Return e re-entra sozinho",
		Default = readAuto(),
		Flag = "auto_repeat",
		OffOnClose = false,
		Callback = function(on)
			if not alive() then return end
			on = (on == true)
			writeAuto(on)
			log("BTN", "auto repetir raids = " .. (on and "ON" or "OFF"))
			if not on and entryBusy then
				log("AUTO", "AUTO OFF durante a entrada -> cancelando a entrada em andamento")
				if UI.setStatus then UI.setStatus("AUTO OFF: cancelando entrada...") end
			end
		end,
	})
	local LStatus = S_Auto:AddLabel("Iniciando...")
	local PStep = S_Auto:AddProgress({ Name = "Passo da entrada", Max = STEP_TOTAL, Value = STEP_N, Format = "Count" })

	local Tiles = S_Stats:AddStats({
		Columns = 2,
		{ Name = "Raid", Value = "-", Icon = "flag" },
		{ Name = "Kills", Value = 0, Icon = "skull" },
		{ Name = "Bateria", Value = "-", Icon = "battery-charging" },
		{ Name = "Nivel", Value = "-", Icon = "star" },
	})
	local PInfo = S_Stats:AddParagraph({ Title = "Estado", Content = "aguardando..." })

	S_Acoes:AddButton({ Name = "NOVA ENTRADA (hub)", Callback = function() uiNovaEntrada() end })
	S_Acoes:AddButton({ Name = "COPIAR LOG", Callback = function() uiCopiarLog() end })
	S_Acoes:AddButton({ Name = "COPIAR ULTIMA RAID", Callback = function() uiCopiarUltima() end })

	-- ===== aba Morph (Watch / alien / Master Control) =====
	local MorphTab = Win:AddTab({ Name = "Morph", Icon = "users", Description = "Watch / alien / Master Control" })
	local S_Morph = MorphTab:AddSection({ Name = "Watch", Icon = "refresh-cw", Side = "Left" })
	local alienOpts = listAliens()
	if #alienOpts == 0 then alienOpts = { MORPH_ALIEN } end
	local alienDefault = (Manual.alien ~= "" and Manual.alien) or alienOpts[1]
	local DDAlien = S_Morph:AddDropdown({
		Name = "Alien", Options = alienOpts, Default = alienDefault, Flag = "manual_alien",
		Callback = function(v) Manual.alien = v end,
	})
	Manual.alien = alienDefault
	S_Morph:AddButton({ Name = "MORPH (AlienMorph)", Callback = function()
		manualMorph((DDAlien and DDAlien:Get()) or Manual.alien)
	end })
	S_Morph:AddButton({ Name = "UNMORPH (AlienUnMorph)", Callback = function() manualUnmorph() end })
	S_Morph:AddButton({ Name = "PEDIR ALIEN (fila)", Callback = function()
		manualQueueMorph((DDAlien and DDAlien:Get()) or Manual.alien)
	end })
	local S_MC = MorphTab:AddSection({ Name = "Master Control", Icon = "shield", Side = "Right" })
	S_MC:AddToggle({ Name = "Master Control", Default = false, Flag = "manual_mc", Callback = function(on) manualMasterControl(on) end })
	S_MC:AddButton({ Name = "Atualizar lista de aliens", Callback = function()
		local opts = listAliens()
		if #opts > 0 and DDAlien then pcall(function() DDAlien:Refresh(opts, true) end) end
		manualLog("MORPH", "aliens=" .. tostring(#opts) .. " | atual=" .. safe(getAlien()), "info")
	end })
	S_MC:AddButton({ Name = "Mostrar alien atual", Callback = function()
		manualLog("MORPH", "alien=" .. safe(getAlien()) .. " bat=" .. safe(getBattery()) .. " lv=" .. safe(gv(gp(LP, "leaderstats.Level"))), "info")
	end })

	-- ===== aba Heal =====
	local HealTab = Win:AddTab({ Name = "Heal", Icon = "heart", Description = "Cura manual + auto-heal" })
	local S_Heal = HealTab:AddSection({ Name = "Cura", Icon = "heart", Side = "Left" })
	local DDHeal = S_Heal:AddDropdown({
		Name = "Skill de cura", Options = HEAL_NAMES, Default = Manual.healSkill, Flag = "manual_heal",
		Callback = function(v) Manual.healSkill = v end,
	})
	S_Heal:AddButton({ Name = "CAST HEAL", Callback = function()
		manualCastHeal((DDHeal and DDHeal:Get()) or Manual.healSkill)
	end })
	local S_AutoHeal = HealTab:AddSection({ Name = "Auto-Heal", Icon = "activity", Side = "Right" })
	S_AutoHeal:AddToggle({ Name = "Auto curar", Default = false, Flag = "manual_autoheal",
		Tooltip = "Usa a skill escolhida quando o HP cair abaixo do limite",
		Callback = function(on) Manual.autoHeal = (on == true) end })
	S_AutoHeal:AddSlider({ Name = "Curar abaixo de", Min = 10, Max = 90, Default = math.floor(Manual.healFrac * 100), Increment = 5, Suffix = "%",
		Callback = function(v) Manual.healFrac = (tonumber(v) or 45) / 100 end })
	S_AutoHeal:AddButton({ Name = "Mostrar HP/status", Callback = function()
		local h = hum()
		manualLog("HEAL", "HP=" .. (h and string.format("%.0f/%.0f", h.Health, h.MaxHealth) or "?") .. " alien=" .. safe(getAlien()) .. " bat=" .. safe(getBattery()), "info")
	end })

	-- ===== aba Quest =====
	local QuestTab = Win:AddTab({ Name = "Quest", Icon = "list-checks", Description = "Quests (UIManager)" })
	local S_Quest = QuestTab:AddSection({ Name = "Quests", Icon = "list-checks", Side = "Left" })
	local questOpts = listQuests()
	local DDQuest = S_Quest:AddDropdown({
		Name = "QuestId", Options = questOpts, Default = questOpts[1], Flag = "manual_quest",
		Callback = function(v) Manual.quest = v end,
	})
	Manual.quest = questOpts[1] or ""
	local function qid() return (DDQuest and DDQuest:Get()) or Manual.quest end
	S_Quest:AddButton({ Name = "SYNC", Callback = function() manualUiSend("Quests", "Sync") end })
	S_Quest:AddButton({ Name = "READY", Callback = function() manualUiSend("Quests", "Ready") end })
	S_Quest:AddButton({ Name = "ACCEPT", Callback = function() manualUiSend("Quests", "Accept", qid()) end })
	S_Quest:AddButton({ Name = "TRACK ON", Callback = function() manualUiSend("Quests", "Track", qid(), true) end })
	S_Quest:AddButton({ Name = "TRACK OFF", Callback = function() manualUiSend("Quests", "Track", qid(), false) end })
	S_Quest:AddButton({ Name = "CLAIM", Callback = function() manualUiSend("Quests", "Claim", qid()) end })
	S_Quest:AddButton({ Name = "ABANDON", Callback = function() manualUiSend("Quests", "Abandon", qid()) end })
	S_Quest:AddButton({ Name = "TALK", Callback = function() manualUiSend("Quests", "Talk", qid()) end })
	local S_Quest2 = QuestTab:AddSection({ Name = "Lista", Icon = "refresh-cw", Side = "Right" })
	S_Quest2:AddButton({ Name = "Recarregar quests", Callback = function()
		local opts = listQuests()
		if DDQuest then pcall(function() DDQuest:Refresh(opts, true) end) end
		manualLog("QUEST", "quests=" .. tostring(#opts), "info")
	end })

	-- ===== aba Raid (manual / boss / prompt) =====
	local RaidTab = Win:AddTab({ Name = "Raid", Icon = "swords", Description = "Sessao de raid / boss / prompt (manual)" })
	local S_Raid = RaidTab:AddSection({ Name = "Raid / Sessao", Icon = "swords", Side = "Left" })
	local missionOpts = listMissions()
	local missionDefault = (Manual.mission ~= "" and Manual.mission) or "Drones_1"
	local DDMission = S_Raid:AddDropdown({
		Name = "MissionKey", Options = missionOpts, Default = missionDefault, Flag = "manual_mission",
		Callback = function(v) Manual.mission = v end,
	})
	Manual.mission = missionDefault
	local function mid() return (DDMission and DDMission:Get()) or Manual.mission end
	S_Raid:AddButton({ Name = "Escolha LOCAL", Callback = function() manualMission("Escolha", mid(), "Local") end })
	S_Raid:AddButton({ Name = "Escolha PUBLICO", Callback = function() manualMission("Escolha", mid(), "Publico") end })
	S_Raid:AddButton({ Name = "Cancelar sessao", Callback = function() manualMission("Escolha", mid(), "Cancelar") end })
	S_Raid:AddButton({ Name = "Iniciar (public)", Callback = function() manualMission("Iniciar", mid()) end })
	S_Raid:AddButton({ Name = "HostStart", Callback = function() manualHostStart(mid()) end })
	local S_Boss = RaidTab:AddSection({ Name = "Boss / Prompt", Icon = "crosshair", Side = "Right" })
	S_Boss:AddButton({ Name = "Mostrar boss atual", Callback = function() manualLog("BOSS", "Boss=" .. safe(Manual.boss), "info") end })
	S_Boss:AddButton({ Name = "Hold ultimo prompt", Callback = function() manualHoldPrompt() end })
	S_Boss:AddButton({ Name = "Recarregar missions", Callback = function()
		local opts = listMissions()
		if DDMission then pcall(function() DDMission:Refresh(opts, true) end) end
		manualLog("RAID", "missions=" .. tostring(#opts), "info")
	end })

	local LogsTab = Win:AddTab({ Name = "Logs", Icon = "file-text" })
	local S_Log = LogsTab:AddSection({ Name = "Ultimo evento", Icon = "terminal", Side = "Left" })
	local LLast = S_Log:AddLabel("...")
	local LCount = S_Log:AddLabel("Linhas: " .. #Logs)
	local S_Files = LogsTab:AddSection({ Name = "Arquivos", Icon = "folder", Side = "Right" })
	S_Files:AddParagraph({ Title = "Logs por raid", Content = LOGS_DIR .. "/raid_NNN_AAAA-MM-DD_HH-MM-SS.txt" })
	S_Files:AddButton({ Name = "COPIAR LOG", Callback = function() uiCopiarLog() end })
	S_Files:AddButton({ Name = "COPIAR ULTIMA RAID", Callback = function() uiCopiarUltima() end })

	local SetTab = Win:AddTab({ Name = "Ajustes", Icon = "settings" })
	pcall(function() SetTab:AddSettings() end)
	pcall(function()
		local cfg = SetTab:AddConfigManager({ Name = "Configs" })
		if cfg and cfg.Section then
			cfg.Section:AddButton({ Name = "Fechar UI (Unload)", Callback = function() NyxLib:Unload() end })
		end
	end)

	-- barra rapida de toque (so em celular/tablet), no topo: longe dos botoes de movimento do Roblox
	pcall(function()
		NyxLib:AddActionBar({
			ShowOn = "Touch",
			Position = "Top",
			Buttons = {
				{ Text = "AUTO", Icon = "refresh-cw", Toggle = "auto_repeat" },
				{ Text = "LOG", Icon = "copy", Callback = function() uiCopiarLog() end },
				{ Text = "RAID", Icon = "file-down", Callback = function() uiCopiarUltima() end },
				{ Text = "ENTRAR", Icon = "play", Callback = function() uiNovaEntrada() end },
			},
		})
	end)

	local function refreshInfo()
		local where = (game.PlaceId == MAIN_PLACE) and "HUB" or "RAID"
		local lv = gp(LP, "leaderstats.Level")
		lv = lv and gv(lv)
		local bat = getBattery()
		local h = hum()
		pcall(function()
			PInfo:Set(nil, "phase=" .. readPhase() .. " | " .. where ..
				" | auto=" .. (readAuto() and "ON" or "OFF") ..
				" | alien=" .. safe(getAlien()) ..
				" | HP=" .. (h and (math.floor(h.Health) .. "/" .. math.floor(h.MaxHealth)) or "?"))
		end)
		pcall(function()
			Tiles:Set("Raid", tostring(Combat.round or 0))
			Tiles:Set("Kills", Combat.kills or 0)
			Tiles:Set("Bateria", bat and tostring(math.floor(bat)) or "-")
			Tiles:Set("Nivel", lv and tostring(lv) or "-")
		end)
	end

	UI = {
		gui = Win.Gui,
		setStatus = function(msg) pcall(function() LStatus:Set(msg) end) end,
		setProgress = function(n, total) pcall(function() PStep:Set(n or 0, total or STEP_TOTAL) end) end,
		setCount = function(n) pcall(function() LCount:Set("Linhas: " .. tostring(n)) end) end,
		pushLog = function(msg) pcall(function() LLast:Set(msg) end) end,
		refreshInfo = refreshInfo,
		notify = function(tt, content, typ) pcall(function() NyxLib:Notify({ Title = tt, Content = content, Type = typ or "info" }) end) end,
		syncAuto = function(on)
			pcall(function()
				if ToggleAuto:Get() ~= (on == true) then ToggleAuto:Set(on == true, true) end
			end)
		end,
	}
	refreshInfo()
	if title then UI.setStatus(title) end
end

local function makeUI(title)
	local old = LP:FindFirstChild("OMNIX_STUDY6_UI")
	if old then pcall(function() old:Destroy() end) end
	UI = {}
	local okN, NyxLib = pcall(function()
		local loader = loadstring or load
		if type(loader) ~= "function" then error("sem loadstring") end
		if type(game.HttpGet) ~= "function" then error("sem HttpGet") end
		local lib = loader(game:HttpGet(NYX_URL))
		if type(lib) == "function" then lib = lib() end
		if type(lib) == "table" and type(lib.CreateWindow) ~= "function" and type(lib.Nyx) == "table" then lib = lib.Nyx end
		return lib
	end)
	if okN and type(NyxLib) == "table" and type(NyxLib.CreateWindow) == "function" then
		local okB, errB = pcall(makeNyxUI, NyxLib, title)
		if okB and UI.refreshInfo then
			log("UI", "Nyx UI ativa (mobile: botao flutuante OMNIX + action bar no topo)")
			return
		end
		print("[UI] Nyx falhou: " .. short(errB, 200))
		UI = {}
	end
	makeLegacyUI(title)
	if UI.refreshInfo then
		log("UI", "painel local de fallback ativo (Nyx indisponivel)")
	end
end

local function step(label, fn)
	if not alive() then return end
	STEP_N = STEP_N + 1
	if UI.setProgress then UI.setProgress(STEP_N, STEP_TOTAL) end
	log("STEP", "[" .. STEP_N .. "/" .. STEP_TOTAL .. "] " .. label)
	local ok, err = pcall(fn)
	log("STEP", "[" .. STEP_N .. "/" .. STEP_TOTAL .. "] " .. (ok and "OK" or ("ERR: " .. short(err))))
	if ok then task.wait(1.5) end
	return ok, err
end

local function dumpState(reason, force)
	if not alive() then return end
	local lvl = gp(LP, "leaderstats.Level")
	local tmp = getTmp()
	local h = hrp()
	local pos = h and string.format("%.1f,%.1f,%.1f", h.Position.X, h.Position.Y, h.Position.Z) or "nil"
	local hm = hum()
	local hp = hm and string.format("%.0f/%.0f", hm.Health, hm.MaxHealth) or "nil"
	local en = 0
	if game.PlaceId ~= MAIN_PLACE then
		local ef = WS:FindFirstChild("Enemys")
		if ef then
			for _, c in ipairs(ef:GetChildren()) do
				local ch = c:FindFirstChild("Character")
				local hh = ch and ch:FindFirstChildOfClass("Humanoid")
				if hh and hh.Health > 0 then en = en + 1 end
			end
		end
	end
	local s = "lv=" .. safe(gv(lvl)) ..
		" alien=" .. safe(gv(tmp and tmp:FindFirstChild("ActualAlien"))) ..
		" bat=" .. safe(gv(tmp and tmp:FindFirstChild("Battery"))) ..
		" hp=" .. hp .. " pos=" .. pos
	if game.PlaceId ~= MAIN_PLACE then
		s = s .. " en=" .. en .. " raid=" .. tostring(WS:GetAttribute("Raid_Place"))
	end
	if not force and s == lastState then return end
	lastState = s
	log("STATE", reason .. " | " .. s)
end

-- ===== raid: inimigos + combate =====
local function enemyInfo(folder)
	if not folder then return nil end
	local ch = folder:FindFirstChild("Character")
	if not ch and folder:IsA("Model") then ch = folder end
	if not ch then return nil end
	local h = ch:FindFirstChildOfClass("Humanoid") or folder:FindFirstChildOfClass("Humanoid")
	if not h then return nil end
	local root = ch:FindFirstChild("HumanoidRootPart") or ch.PrimaryPart or ch:FindFirstChildWhichIsA("BasePart")
	if not root then return nil end
	return h, root, ch
end

local function listEnemies()
	local out = {}
	local ef = WS:FindFirstChild("Enemys")
	if not ef then return out, nil end
	for _, child in ipairs(ef:GetChildren()) do
		local h, root, ch = enemyInfo(child)
		if h and h.Health > 0 then
			-- AlvoValido do jogo exige CanDamaged == true
			if child:GetAttribute("CanDamaged") == true then
				out[#out + 1] = {folder = child, humanoid = h, root = root, char = ch}
			end
		end
	end
	return out, ef
end

local function logEnemiesOnce(list, ef)
	if not ef then
		if os.clock() - (Combat.lastNoEnemyLog or 0) > 10 then
			Combat.lastNoEnemyLog = os.clock()
			log("RAID", "workspace.Enemys nao existe | Raid_Place=" .. tostring(WS:GetAttribute("Raid_Place")))
		end
		return
	end
	local sigParts = {}
	for _, e in ipairs(list) do
		sigParts[#sigParts + 1] = e.folder.Name .. ":" .. math.floor(e.humanoid.Health)
		if not Combat.enemyLogged[e.folder] then
			Combat.enemyLogged[e.folder] = true
			local p = e.root.Position
			local hpos = hrp() and hrp().Position
			local dist = hpos and (e.root.Position - hpos).Magnitude or -1
			log("ENEMY", "NOVO " .. e.folder.Name ..
				" hp=" .. string.format("%.0f/%.0f", e.humanoid.Health, e.humanoid.MaxHealth) ..
				" dist=" .. string.format("%.0f", dist) ..
				" npc=" .. safe(e.folder:GetAttribute("NPC_Function")) .. "#" .. safe(e.folder:GetAttribute("NPC_ID")) ..
				" pos=" .. string.format("%.1f,%.1f,%.1f", p.X, p.Y, p.Z))
		end
	end
	local sig = table.concat(sigParts, "|")
	local tnow = os.clock()
	-- HP muda a cada hit: loga a lista quando muda a QUANTIDADE de inimigos ou a cada 4s
	if #list > 0 and sig ~= Combat.lastEnemySig
		and (Combat.lastEnemyCount ~= #list or tnow - (Combat.lastEnemyLogAt or 0) >= 4) then
		Combat.lastEnemySig = sig
		Combat.lastEnemyCount = #list
		Combat.lastEnemyLogAt = tnow
		log("RAID", "inimigos ativos=" .. #list .. " [" .. short(sig, 120) .. "]")
	end
end

local function reportDeaths(list)
	local nowSet = {}
	for _, e in ipairs(list) do
		nowSet[e.folder] = true
		local rec = Combat.aliveMap[e.folder]
		if not rec then
			Combat.aliveMap[e.folder] = {name = e.folder.Name, humanoid = e.humanoid}
		else
			rec.humanoid = e.humanoid
		end
	end
	for folder, info in pairs(Combat.aliveMap) do
		if not nowSet[folder] then
			local h = info.humanoid
			local aliveStill = folder.Parent ~= nil and h ~= nil and h.Parent ~= nil and h.Health > 0
			if not aliveStill then
				Combat.kills = Combat.kills + 1
				log("KILL", info.name .. " ELIMINADO | kills=" .. Combat.kills ..
					" | t=" .. string.format("%.1f", os.clock() - Combat.raidStart) .. "s")
				if UI.refreshInfo then UI.refreshInfo() end
			end
			Combat.aliveMap[folder] = nil
		end
	end
end

local function doUnmorph(reason)
	if Combat.unmorphBlocked then return end
	local tnow = os.clock()
	if tnow - (Combat.lastUnmorphTry or 0) < 3 then return end
	Combat.lastUnmorphTry = tnow
	local un = getUnmorph()
	if not un then
		if tnow - (Combat.lastUnmorphLog or 0) > 20 then
			Combat.lastUnmorphLog = tnow
			log("UNMORPH", "remote AlienUnMorph ausente em " .. UNMORPH_PATH)
		end
		return
	end
	Combat.unmorphTries = (Combat.unmorphTries or 0) + 1
	local tryN = Combat.unmorphTries
	local bat = getBattery()
	task.spawn(function()
		local ok, ret = pcall(function() return un:InvokeServer() end)
		-- ret == false = servidor recusou (na raid o untransform manual e bloqueado)
		local rejected = (not ok) or ret == false
		if rejected then
			Combat.unmorphFails = (Combat.unmorphFails or 0) + 1
			if Combat.unmorphFails >= 2 then Combat.unmorphBlocked = true end
		end
		if not rejected or tryN <= 2 then
			log("UNMORPH", "#" .. tryN .. " " .. reason .. " -> ok=" .. tostring(ok) ..
				" ret=" .. short(ret, 40) .. " bat=" .. safe(bat))
		end
		if Combat.unmorphBlocked and tryN <= 2 then
			log("UNMORPH", "servidor recusa na raid (ret=false) -> paro de tentar; fico xrl8 ate a bateria zerar (auto-Human)")
		end
		if not rejected then
			task.delay(1.2, function()
				if not alive() then return end
				local a = getAlien()
				if a == "Human" then
					Combat.unmorphOk = (Combat.unmorphOk or 0) + 1
					log("UNMORPH", "ok -> Human | bat=" .. safe(getBattery()))
				end
			end)
		end
	end)
end

-- Controle de bateria:
--  - AlienMorph so aceita com Battery >= 45 (RechargeValue).
--  - xrl8 drena ~1/s; Humano recarrega ~2/s.
--  - vira xrl8 SO com rodada ativa/inimigos.
--  - na raid o servidor recusa AlienUnMorph (ret=false): apos 2 recusas
--    o script para de tentar; quando a bateria zera o jogo forca Human
--    e recarrega no intervalo. Humano com inimigos = recuar ate Battery>=45.
local function manageForm(enemyCount)
	local tnow = os.clock()
	if Combat.endShown then return end
	local alien = getAlien()
	if alien == nil then return end
	local bat = getBattery()
	if bat and bat > (Combat.maxBat or 0) then Combat.maxBat = bat end

	if Combat.lastAlien == MORPH_ALIEN and alien == "Human" then
		Combat.forcedUnmorph = (Combat.forcedUnmorph or 0) + 1
		log("UNMORPH", "automatico (bateria zerou) -> Human | bat=" .. safe(bat))
	end
	Combat.lastAlien = alien

	if alien == MORPH_ALIEN then
		-- so tenta desmorfa depois de 2.5s sem inimigo, e so enquanto o
		-- servidor nao tiver recusado (na raid ele recusa ret=false)
		if not Combat.unmorphBlocked then
			local emptyFor = Combat.emptySince and (tnow - Combat.emptySince) or 0
			if enemyCount == 0 and emptyFor >= 2.5 then
				doUnmorph("sem inimigos " .. string.format("%.0fs", emptyFor))
			end
		end
		return
	end

	if alien ~= "Human" then
		if tnow - (Combat.lastMorphLog or 0) > 15 then
			Combat.lastMorphLog = tnow
			log("MORPH", "alien atual=" .. safe(alien) .. " (nao Human) - aguardando")
		end
		return
	end

	-- nao morfar no countdown de 35s nem no intervalo entre rounds
	if not Combat.roundActive and enemyCount == 0 then return end

	if bat ~= nil and bat < BATTERY_MIN_MORPH then
		if tnow - (Combat.lowBatLog or 0) > 4 then
			Combat.lowBatLog = tnow
			log("BAT", "recarregando " .. string.format("%.0f", bat) .. "/" .. BATTERY_MIN_MORPH ..
				" (esperando pra virar " .. MORPH_ALIEN .. ")")
		end
		return
	end

	if tnow - Combat.lastMorphTry < 2.5 then return end
	if LP:GetAttribute("Transformando") == true then return end
	local morph = getMorph()
	if not morph then
		if tnow - (Combat.lastMorphLog or 0) > 15 then
			Combat.lastMorphLog = tnow
			log("MORPH", "remote AlienMorph nao encontrado")
		end
		return
	end
	Combat.lastMorphTry = tnow
	Combat.morphTries = (Combat.morphTries or 0) + 1
	local tryN = Combat.morphTries
	-- InvokeServer em thread separada: se o servidor demorar/nao responder,
	-- o loop de combate NAO congela.
	task.spawn(function()
		local ok, ret = pcall(function() return morph:InvokeServer(MORPH_ALIEN, 0.3) end)
		log("MORPH", "#" .. tryN .. " xrl8 -> ok=" .. tostring(ok) .. " ret=" .. short(ret, 60) .. " bat=" .. safe(bat))
	end)
	task.delay(1.5, function()
		if not alive() then return end
		local a = getAlien()
		if a == MORPH_ALIEN then Combat.morphOk = (Combat.morphOk or 0) + 1 end
		if tryN <= 4 or tryN % 5 == 0 then
			log("MORPH", "check #" .. tryN .. " alien=" .. safe(a) .. " bat=" .. safe(getBattery()))
		end
		if UI.refreshInfo then UI.refreshInfo() end
	end)
end

local function retreatFromEnemies(list)
	local root = hrp()
	local c = LP.Character
	if not root or not c then return end
	local myPos = root.Position
	local near, nearD = nil, math.huge
	for _, e in ipairs(list) do
		local d = (e.root.Position - myPos).Magnitude
		if d < nearD then near = e; nearD = d end
	end
	if not near then return end
	if nearD >= 60 then return end
	local away = myPos - near.root.Position
	away = Vector3.new(away.X, 0, away.Z)
	if away.Magnitude < 1 then away = Vector3.new(1, 0, 0) end
	away = away.Unit
	local dest = myPos + away * 45
	pcall(function()
		c:PivotTo(CFrame.lookAt(dest, dest + away))
	end)
	if os.clock() - (Combat.lastRetreatLog or 0) > 3 then
		Combat.lastRetreatLog = os.clock()
		log("FLEE", "recuando sem bateria/forma | dist=" .. string.format("%.0f", nearD) ..
			" bat=" .. safe(getBattery()) .. " alvo=" .. safe(near.folder.Name))
	end
end

local function faceAndApproach(enemyRoot, ename)
	local c = LP.Character
	local root = hrp()
	if not c or not root or not enemyRoot or not enemyRoot.Parent then return false end
	local myPos = root.Position
	local tPos = enemyRoot.Position
	local delta = tPos - myPos
	local flat = Vector3.new(delta.X, 0, delta.Z)
	local hd = flat.Magnitude
	local lookDir
	if hd > 0.2 then
		lookDir = flat.Unit
	else
		lookDir = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		if lookDir.Magnitude < 0.5 then lookDir = Vector3.new(0, 0, 1) else lookDir = lookDir.Unit end
	end
	local needMove = hd > 11 or math.abs(delta.Y) > 7
	local curLook = root.CFrame.LookVector
	local flatLook = Vector3.new(curLook.X, 0, curLook.Z)
	local aligned = flatLook.Magnitude > 0.1 and flatLook.Unit:Dot(lookDir) > 0.96
	if not needMove and aligned then return true end
	local destPos
	if needMove then
		destPos = tPos - lookDir * 4.5 + Vector3.new(0, 0.5, 0)
		if os.clock() - (Combat.lastMoveLog or 0) > 3 then
			Combat.lastMoveLog = os.clock()
			log("MOVE", "acompanhando " .. safe(ename) .. " dist=" .. string.format("%.0f", hd) ..
				" dy=" .. string.format("%.0f", delta.Y))
		end
	else
		destPos = myPos
	end
	local ok = pcall(function()
		c:PivotTo(CFrame.lookAt(destPos, destPos + lookDir))
	end)
	return ok
end

local function doPunch(e)
	local punch = getPunch()
	if not punch or not punch:IsA("RemoteFunction") then
		if os.clock() - (Combat.lastPunchLog or 0) > 10 then
			Combat.lastPunchLog = os.clock()
			log("PUNCH", "remote Punch ausente em " .. PUNCH_PATH)
		end
		return false, 0
	end
	local combo = (Combat.combo % 4) + 1
	local ok, r1, r2, r3 = pcall(function() return punch:InvokeServer(combo, e.folder) end)
	local accepted = ok and (r1 == true or type(r1) == "table")
	local hits = 0
	if ok then
		if type(r1) == "table" then hits = #r1
		elseif type(r2) == "table" then hits = #r2 end
	end
	if accepted then
		-- 3o retorno = slot que o servidor realmente executou (desync de combo)
		local used = combo
		if type(r3) == "number" and r3 >= 1 and r3 <= 4 then used = math.floor(r3) end
		Combat.combo = used
		Combat.punchOk = (Combat.punchOk or 0) + 1
		Combat.failStreak = 0
		if hits > 0 then
			Combat.hitLogCount = Combat.hitLogCount + 1
			if Combat.hitLogCount <= 8 or Combat.hitLogCount % 20 == 0 then
				log("HIT", "combo=" .. combo .. " alvo=" .. safe(e.folder.Name) ..
					" hits=" .. hits .. " hpAlvo=" .. string.format("%.0f", e.humanoid.Health))
			end
		else
			Combat.missCount = Combat.missCount + 1
			if Combat.missCount <= 4 or Combat.missCount % 20 == 0 then
				local myPos = hrp() and hrp().Position
				local dist = myPos and (e.root.Position - myPos).Magnitude or -1
				log("MISS", "combo=" .. combo .. " alvo=" .. safe(e.folder.Name) .. " dist=" .. string.format("%.0f", dist) ..
					" ret=" .. short(r1, 40) .. " r2=" .. short(r2, 60))
			end
		end
	else
		Combat.failCount = Combat.failCount + 1
		Combat.failStreak = Combat.failStreak + 1
		if Combat.failStreak >= 6 then
			Combat.combo = 0
			Combat.failStreak = 0
		end
		if Combat.failCount <= 6 or Combat.failCount % 20 == 0 then
			log("PUNCH", "falhou ok=" .. tostring(ok) .. " r1=" .. short(r1, 80) ..
				" combo=" .. combo .. " alvo=" .. safe(e.folder.Name))
		end
	end
	return accepted, hits
end

onEndMissionShow = function(payload)
	Combat.endShown = true
	Combat.roundActive = false
	Combat.endPayload = payload
	Combat.voted = false
	Combat.voteTries = 0
	Combat.nextVoteAt = os.clock() + 1.5
	if type(payload) == "table" then
		log("END", "Resultado=" .. safe(payload.Resultado) ..
			" Round=" .. safe(payload.Round) .. "/" .. safe(payload.Rounds) ..
			" Missao=" .. safe(payload.Missao) .. " Padrao=" .. safe(payload.Padrao) ..
			" Tempo=" .. safe(payload.Tempo) .. " Tipo=" .. safe(payload.Tipo) ..
			" | full=" .. dshort(payload, 240))
		log("RAIDSUM", "kills=" .. tostring(Combat.kills) ..
			" rounds=" .. tostring(Combat.round) ..
			" morph=" .. tostring(Combat.morphOk) .. "/" .. tostring(Combat.morphTries) ..
			" unmorph=" .. tostring(Combat.unmorphOk) .. "/" .. tostring(Combat.unmorphTries) ..
			" forced=" .. tostring(Combat.forcedUnmorph or 0) ..
			" unmorphBlocked=" .. tostring(Combat.unmorphBlocked) ..
			" maxBat=" .. string.format("%.0f", Combat.maxBat or 0) ..
			" bat=" .. safe(getBattery()) ..
			" punchOk=" .. tostring(Combat.punchOk) ..
			" hits=" .. tostring(Combat.hitLogCount) ..
			" miss=" .. tostring(Combat.missCount) ..
			" fail=" .. tostring(Combat.failCount) ..
			" t=" .. string.format("%.0fs", os.clock() - Combat.raidStart))
	else
		log("END", "payload=" .. dshort(payload, 300))
	end
	if UI.notify then
		local okRes = (type(payload) == "table" and safe(payload.Resultado) == "Complete")
		UI.notify(okRes and "Raid completa" or "Raid terminou",
			"Resultado=" .. (type(payload) == "table" and safe(payload.Resultado) or "?") ..
			" | kills=" .. tostring(Combat.kills) .. " | " .. string.format("%.0fs", os.clock() - Combat.raidStart),
			okRes and "success" or "warning")
	end
	if UI.refreshInfo then UI.refreshInfo() end
	-- salva a raid (arquivo + clipboard) logo apos o END/RAIDSUM e de novo
	-- depois do voto Return, antes do teleport apagar o script
	task.delay(0.7, function()
		if alive() then saveRaidLog("END") end
	end)
	task.delay(2.2, function()
		if alive() and game.PlaceId ~= MAIN_PLACE then saveRaidLog("pre-teleport") end
	end)
end

voteReturn = function()
	Combat.voteTries = (Combat.voteTries or 0) + 1
	Combat.nextVoteAt = os.clock() + 5
	local em = gp(RS, ENDMISSION_PATH)
	if not em then
		log("END", "remote EndMission nao existe em " .. ENDMISSION_PATH)
		return
	end
	local ok, err = pcall(function() em:FireServer("Choose", "Return") end)
	log("END", "voto Return #" .. tostring(Combat.voteTries) .. " ok=" .. tostring(ok) ..
		(ok and "" or (" err=" .. short(err, 80))))
end

local function learnXrl8()
	if Combat.learned then return end
	Combat.learned = true
	if type(decompile) ~= "function" then
		log("LEARN", "decompile ausente neste executor")
		return
	end
	local targets = {
		{"Attacks_AF", "Aliens.OS.xrl8.Scripts.Attacks_AF"},
		{"RapidAttack", "Aliens.OS.xrl8.Grupos.OS10K.Scripts.RapidAttack"},
		{"Super_Cut", "Aliens.OS.xrl8.Grupos.OS10K.Scripts.Super_Cut"},
		{"Tornado", "Aliens.OS.xrl8.Grupos.OS10K.Scripts.Tornado"},
		{"Speed_Shift", "Aliens.OS.xrl8.Grupos.OS10K.Scripts.Speed_Shift"},
		{"Attacks_AF_Grupo", "Aliens.OS.xrl8.Grupos.AF.Scripts.Attacks_AF"},
	}
	local dump = {}
	for _, t in ipairs(targets) do
		local inst = gp(RS, t[2])
		if inst then
			local ok, src = pcall(decompile, inst)
			if ok and type(src) == "string" then
				dump[#dump + 1] = "==== " .. t[1] .. " (" .. #src .. " bytes) ====\n" .. src
				if #src <= 320 then
					-- script curto: joga inteiro numa linha (era onde estavam Remote/args)
					log("LEARN_SRC", t[1] .. ": " .. short(src, 300))
				else
					local count, total = 0, 0
					for line in string.gmatch(src, "[^\r\n]+") do
						local keep = line:find("InvokeServer", 1, true) or line:find("FireServer", 1, true)
							or line:find("DefaultAttackScript", 1, true) or line:find("Remote", 1, true)
							or line:find("Attack_Position_ID", 1, true) or line:find("KeyCode", 1, true)
						if keep then
							count = count + 1
							if total < 12 then
								total = total + 1
								log("LEARN", t[1] .. ": " .. short(line, 180))
							end
						end
					end
					log("LEARN", t[1] .. " matched=" .. count .. " srcLen=" .. #src)
				end
			else
				log("LEARN", t[1] .. " decompile fail: " .. short(src, 90))
			end
		else
			log("LEARN", t[1] .. " nao encontrado")
		end
	end
	if #dump > 0 and type(writefile) == "function" then
		pcall(writefile, DIR .. "/xrl8_src.txt", table.concat(dump, "\n"))
	end
end

local function startCombat()
	task.spawn(function()
		Combat.raidStart = os.clock()
		while alive() and game.PlaceId ~= MAIN_PLACE do
			if Combat.endShown and (Combat.voteTries or 0) < 6 and os.clock() >= (Combat.nextVoteAt or 0) then
				voteReturn()
			end
			local h = hum()
			local root = hrp()
			local alien = getAlien()
			if not h or h.Health <= 0 or not root or alien == nil then
				task.wait(0.5)
			else
				local list, ef = listEnemies()
				if #list > 0 then
					Combat.emptySince = nil
				elseif not Combat.emptySince then
					Combat.emptySince = os.clock()
				end
				logEnemiesOnce(list, ef)
				reportDeaths(list)
				manageForm(#list)
				if Combat.endShown then
					-- raid acabou: para de bater/morfar e espera o teleport de volta
					if os.clock() - Combat.lastUiAt > 2 then
						Combat.lastUiAt = os.clock()
						if UI.refreshInfo then UI.refreshInfo() end
					end
					task.wait(0.4)
				elseif #list > 0 then
					if alien == MORPH_ALIEN then
						local myPos = root.Position
						local best, bestD = nil, math.huge
						for _, e in ipairs(list) do
							local d = (e.root.Position - myPos).Magnitude
							if d < bestD then best = e; bestD = d end
						end
						if best then
							faceAndApproach(best.root, best.folder.Name)
							doPunch(best)
						end
						if os.clock() - Combat.lastUiAt > 2 then
							Combat.lastUiAt = os.clock()
							if UI.refreshInfo then UI.refreshInfo() end
						end
						task.wait((Combat.combo == 4) and 0.80 or 0.45)
					else
						-- Humano/sem bateria: nao entra na cara dos droids; recua e espera os 45
						retreatFromEnemies(list)
						if os.clock() - Combat.lastUiAt > 2 then
							Combat.lastUiAt = os.clock()
							if UI.refreshInfo then UI.refreshInfo() end
						end
						task.wait(0.35)
					end
				else
					if os.clock() - Combat.lastNoEnemyLog > 10 then
						Combat.lastNoEnemyLog = os.clock()
						local bits = {}
						for id, txt in pairs(Combat.objectives) do bits[#bits + 1] = tostring(id) .. "=" .. safe(txt) end
						table.sort(bits)
						log("RAID", "sem inimigos | round=" .. tostring(Combat.round) ..
							" | bat=" .. safe(getBattery()) ..
							" | obj=[" .. short(table.concat(bits, "; "), 160) .. "]")
					end
					if os.clock() - Combat.lastUiAt > 2 then
						Combat.lastUiAt = os.clock()
						if UI.refreshInfo then UI.refreshInfo() end
					end
					task.wait(0.5)
				end
			end
		end
	end)
end

-- ===== hooks =====
local function hookEverything()
	if not alive() then return end
	local dlg = gp(RS, "Remotes.UIManager.Dialogues")
	if dlg and dlg.OnClientEvent then
		dlg.OnClientEvent:Connect(function(action, payload)
			if not alive() then return end
			log("EVT[Dialogues]", "action=" .. safe(action) .. " | " .. dshort(payload, 240))
			if action == "Show" and type(payload) == "table" then
				table.insert(DialoguePages, payload)
			end
		end)
	end
	local ms = gp(RS, "Remotes.UI.Mission_Session")
	if ms and ms.OnClientEvent then
		ms.OnClientEvent:Connect(function(action, payload)
			if not alive() then return end
			log("EVT[Mission_Session]", "action=" .. safe(action) .. " | " .. dshort(payload, 400))
			table.insert(MissionEvents, {action, payload})
			if safe(action) == "Escolher" and type(payload) == "table" and payload.Key then
				missionKey = payload.Key
				log("AUTO", "Key capturada: " .. safe(missionKey))
				if not answeredSession then
					answeredSession = true
					task.wait(0.6)
					local ok = pcall(function() ms:FireServer("Escolha", payload.Key, "Local") end)
					log("AUTO_SESSION", "Escolha Local -> " .. tostring(ok))
				end
			end
		end)
	end
	for _, e in ipairs({
		{"Quests", "Remotes.UIManager.Quests"},
		{"Notifications", "Remotes.UIManager.Notifications"},
		{"BigConfirm", "Remotes.UIManager.BigConfirm"},
		{"Objectives", "Remotes.UIManager.Objectives"},
		{"Waypoints", "Remotes.UIManager.Waypoints"},
		{"Event_Warner", "Remotes.UI.Event_Warner"},
		{"Bind_Boss", "Remotes.UI.Bind_Boss_To_Bar"},
		{"EndMission", "Remotes.UIManager.EndMission"},
	}) do
		local tag, path = e[1], e[2]
		local r = gp(RS, path)
		if r and r.OnClientEvent then
			r.OnClientEvent:Connect(function(...)
				if not alive() then return end
				local args = {...}
				local line
				if tag == "Quests" and args[1] == "Sync" and type(args[2]) == "table" then
					local q = args[2]
					local track = {}
					if type(q.Tracked) == "table" then
						for _, tv in ipairs(q.Tracked) do track[#track + 1] = safe(tv) end
					end
					local active = {}
					if type(q.Active) == "table" then
						for k in pairs(q.Active) do active[#active + 1] = safe(k) end
					end
					line = "Sync lv=" .. safe(q.Level) .. " class=" .. safe(q.Class) ..
						" team=" .. safe(q.Team) .. " omni=" .. safe(q.Omnitrix) ..
						" tracked=[" .. table.concat(track, ",") .. "]" ..
						" active=[" .. short(table.concat(active, ","), 60) .. "]"
				else
					local parts = {}
					for i = 1, math.min(#args, 6) do parts[#parts + 1] = i .. "=" .. dshort(args[i], 240) end
					line = table.concat(parts, " | ")
				end
				log("EVT[" .. tag .. "]", line)
				if tag == "Bind_Boss" then Manual.boss = args[1] end
				if tag == "EndMission" and safe(args[1]) == "Show" and onEndMissionShow then
					onEndMissionShow(args[2])
				end
				if tag == "Objectives" and type(args[1]) == "string" then
					local act, id, title = args[1], args[2], args[3]
					local key = tonumber(id) or id
					if act == "New" or act == "Modify" then
						if type(title) == "string" then Combat.objectives[key] = title end
					elseif act == "Destroy" then
						Combat.objectives[key] = nil
					end
				end
				if tag == "Notifications" and safe(args[1]) == "Show" and type(args[3]) == "string" then
					local msg = args[3]
					local rd = msg:match("[Rr]ound (%d+) [Ss]tarted")
					if rd then
						Combat.round = tonumber(rd) or Combat.round
						Combat.roundActive = true
						Combat.emptySince = nil
						log("RAID", "ROUND " .. rd .. " INICIADO | alien=" .. safe(getAlien()) .. " bat=" .. safe(getBattery()))
						if UI.notify then UI.notify("Round " .. rd .. " iniciado", "alien=" .. safe(getAlien()) .. " | bat=" .. safe(getBattery()), "info") end
					end
					local rf = msg:match("[Rr]ound (%d+) [Ff]inished")
					if rf then
						Combat.roundActive = false
						log("RAID", "ROUND " .. rf .. " TERMINOU (intervalo) | bat=" .. safe(getBattery()))
						if UI.notify then UI.notify("Round " .. rf .. " terminou", "intervalo ~10s | bat=" .. safe(getBattery()), "info") end
					end
				end
			end)
			log("HOOK", tag .. " OK")
		end
	end
	PPS.PromptShown:Connect(function(p)
		if not alive() then return end
		Manual.lastPrompt = p
		log("PROMPT_EVT", "Shown " .. safe(p.Name) .. " action=" .. safe(p.ActionText) .. " path=" .. safe(p:GetFullName()))
	end)
	PPS.PromptTriggered:Connect(function(p)
		if not alive() then return end
		log("PROMPT_EVT", "Triggered " .. safe(p.Name) .. " path=" .. safe(p:GetFullName()))
	end)
	log("HOOK", "tudo conectado")
end

-- ===== dialogo / camper =====
local function choose(opt, reason)
	local dlg = gp(RS, "Remotes.UIManager.Dialogues")
	if not dlg then return end
	log("CHOOSE", reason .. " -> Choose(Index=" .. safe(opt.Index) .. ") " .. short(opt.Text, 50))
	local ok = pcall(function() dlg:FireServer("Choose", opt.Index) end)
	log("CHOOSE", "ok=" .. tostring(ok))
end

local function findCamperPrompt()
	local npcs = WS:FindFirstChild("NPCS")
	local camper = npcs and npcs:FindFirstChild("Camper")
	if not camper then log("CAMPER", "Camper nao existe"); return nil end
	local prompt = camper:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt then log("CAMPER", "prompt: " .. safe(prompt:GetFullName())) end
	return prompt
end

local function tpInFrontOfPart(part)
	pcall(function()
		LP.Character:PivotTo(CFrame.lookAt(part.Position + Vector3.new(0, 0, 4), part.Position) + Vector3.new(0, 2, 0))
	end)
	log("TP", "frente do Camper OK")
end

local function triggerPrompt(prompt)
	if not prompt then return end
	pcall(function() prompt:InputHoldBegin() end)
	task.wait(0.4)
	pcall(function() prompt:InputHoldEnd() end)
	task.wait(2)
end

-- ===== rotina de entrada (roda so em phase=idle) =====
runEntry = function()
	local entryOk = false
	if not entryManual and not readAuto() then
		log("AUTO", "entrada cancelada: AUTO repetir raids esta OFF")
		return false
	end
	if game.PlaceId ~= MAIN_PLACE then
		log("ENTRY", "BLOQUEADO: fora do hub (place " .. tostring(game.PlaceId) .. ") - rotina de entrada cancelada")
		return false
	end
	STEP_N = 0
	step("estado inicial", function()
		dumpState("boot", true)
	end)

	step("TP pra area Drones_1", function()
		pcall(function() LP.Character:PivotTo(CFrame.new(TARGET_POS + Vector3.new(0, 3, 0))) end)
		log("TP", "Drones_1 area OK")
	end)

	step("localizar prompt do Camper", function()
		local prompt = findCamperPrompt()
		if not prompt then error("sem prompt do Camper") end
		lastPromptRef = prompt
	end)

	step("posicionar em frente ao Camper", function()
		local prompt = lastPromptRef
		local parent = prompt and prompt.Parent
		local part = parent and parent:IsA("BasePart") and parent
		if not part then
			local model = prompt and prompt:FindFirstAncestorOfClass("Model")
			part = model and (model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart"))
		end
		if part then tpInFrontOfPart(part) end
	end)

	step("acionar prompt (talk)", function()
		triggerPrompt(lastPromptRef)
	end)

	step("auto-aceitar dialogo", function()
		if not entryManual and not readAuto() then error("AUTO OFF durante entrada") end
		local t0 = os.clock()
		while #DialoguePages == 0 and os.clock() - t0 < 8 do task.wait(0.4) end
		if #DialoguePages == 0 then error("dialogo nao abriu") end
		local payload = DialoguePages[1]
		log("DLG", "Text=" .. short(payload.Text, 100))
		local options = payload.Options
		if type(options) ~= "table" then error("sem Options") end
		local pick
		for _, opt in ipairs(options) do
			if type(opt) == "table" and opt.Kind == "Accept" then pick = opt; break end
		end
		if not pick then error("sem opcao Accept") end
		choose(pick, "aceitar quest")
		local t1 = os.clock()
		while not answeredSession and os.clock() - t1 < 10 do task.wait(0.3) end
		log("SESSION", "respondido=" .. tostring(answeredSession) .. " key=" .. safe(missionKey))
	end)

	step("preparar auto-exec pos-teleport", function()
		if not entryManual and not readAuto() then error("AUTO OFF durante entrada") end
		cacheRunLua()
		registerQueue()
		syncClipboard(true)
		log("PREP", "log em " .. LOGFILE .. " | clipboard sincronizado | queue pronto")
	end)

	step("HostStart (iniciar raid local)", function()
		if not entryManual and not readAuto() then error("AUTO OFF durante entrada") end
		local key = missionKey or "Drones_1"
		local hs = gp(RS, "Remotes.UI.Mission_HostStart")
		if not hs then error("Mission_HostStart nao existe") end
		-- marca phase=raid ANTES do HostStart: se o teleport matar o script,
		-- o auto-exec no novo servidor entra em modo farm/raid.
		writePhase("raid")
		if UI.refreshInfo then UI.refreshInfo() end
		log("HOSTSTART", "phase=raid gravado; FireServer(" .. safe(key) .. ")")
		local ok = pcall(function() hs:FireServer(key) end)
		log("HOSTSTART", "ok=" .. tostring(ok))
		pcall(fileAppend, "[" .. now() .. "][HOSTSTART] flush pre-teleport")
		syncClipboard(true)
		local h = hrp()
		local before = h and h.Position
		local t0 = os.clock()
		local teleported = false
		while os.clock() - t0 < 12 do
			task.wait(0.4)
			if not alive() then return end
			local hh = hrp()
			if hh and before and (hh.Position - before).Magnitude > 200 then
				teleported = true
				break
			end
		end
		if teleported then
			entryOk = true
			log("HOSTSTART", "teleportou pra raid (thread sobreviveu)")
			syncClipboard(true)
			dumpState("apos-hoststart", true)
		else
			-- HostStart nao teleportou: volta phase pra idle pra permitir nova tentativa
			log("HOSTSTART", "NAO teleportou em 12s; phase volta pra idle")
			writePhase("idle")
			if UI.refreshInfo then UI.refreshInfo() end
			syncClipboard(true)
		end
	end)

	if alive() then
		log("RESUMO", "key=" .. safe(missionKey) .. " answered=" .. tostring(answeredSession) ..
			" pages=" .. #DialoguePages .. " missionEvents=" .. #MissionEvents)
	end
	return entryOk
end

-- entrada com retry: se o dialogo do Camper nao abrir, HostStart falhar ou
-- nao teleportar, tenta a rotina de novo em vez de ficar parado no hub.
doEntryWithRetry = function(maxTries, manual)
	if entryBusy then return false end
	if game.PlaceId ~= MAIN_PLACE then return false end
	entryBusy = true
	entryManual = (manual == true)
	maxTries = maxTries or 4
	for attempt = 1, maxTries do
		if not alive() or game.PlaceId ~= MAIN_PLACE then break end
		if not entryManual and not readAuto() then
			log("AUTO", "entrada cancelada antes da tentativa " .. attempt .. ": AUTO OFF")
			break
		end
		DialoguePages = {}
		MissionEvents = {}
		answeredSession = false
		missionKey = nil
		STEP_N = 0
		if UI.setStatus then UI.setStatus("Entrando na raid (tentativa " .. attempt .. "/" .. maxTries .. ")...") end
		log("ENTRY", "tentativa " .. attempt .. "/" .. maxTries)
		local ok, res = pcall(runEntry)
		if game.PlaceId ~= MAIN_PLACE then
			entryBusy = false
			entryManual = false
			return true
		end
		if ok and res == true then
			entryBusy = false
			entryManual = false
			return true
		end
		log("ENTRY", "tentativa " .. attempt .. " falhou" .. (ok and "" or (": " .. short(res, 160))))
		if not entryManual and not readAuto() then
			log("AUTO", "entrada cancelada apos tentativa " .. attempt .. ": AUTO OFF")
			break
		end
		if attempt < maxTries then
			if UI.setStatus then UI.setStatus("Entrada falhou; nova tentativa em 6s (" .. attempt .. "/" .. maxTries .. ")") end
			log("ENTRY", "nova tentativa em 6s...")
			task.wait(6)
		end
	end
	entryBusy = false
	entryManual = false
	log("ENTRY", "entrada nao concluiu; use o botao NOVA ENTRADA ou rode o loadstring de novo")
	syncClipboard(true)
	return false
end

-- ===== personagem: morte / respawn =====
local function bindChar(c)
	if not c then return end
	local h = c:FindFirstChildOfClass("Humanoid")
	if not h then
		local ok, got = pcall(function() return c:WaitForChild("Humanoid", 5) end)
		if ok then h = got end
	end
	if not h then return end
	h.Died:Connect(function()
		if not alive() then return end
		local p = hrp()
		log("DIED", "personagem MORREU | pos=" ..
			(p and string.format("%.1f,%.1f,%.1f", p.Position.X, p.Position.Y, p.Position.Z) or "nil"))
		syncClipboard(true)
	end)
end

local function hookCharacter()
	if LP.Character then bindChar(LP.Character) end
	LP.CharacterAdded:Connect(function(c)
		if not alive() then return end
		task.wait(1.5)
		if not alive() then return end
		log("CHAR", "spawn/respawn")
		if UI.refreshInfo then UI.refreshInfo() end
		bindChar(c)
		dumpState("respawn", true)
	end)
end

-- ===== observador (roda sempre em background) =====
local function startObservation()
	task.spawn(function()
		while alive() do
			task.wait(3)
			dumpState("obs", false)
			syncClipboard(false)
		end
	end)
	task.spawn(function()
		while alive() do
			task.wait(10)
			dumpState("obs10", false)
		end
	end)
end

-- ===== main =====
local function main()
	ensureDir()
	-- instancia nova assume o controle (invalida loops antigos)
	local resumed = false
	if type(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and type(g) == "table" then
			g.OMNIX_STUDY6_TOKEN = TOKEN
			-- flag setada pelo queue_on_teleport (retorno automatico da raid)
			if g.OMNIX_AUTO_RESUME == true then
				resumed = true
				g.OMNIX_AUTO_RESUME = nil
			end
		end
	end

	if not LP then
		repeat task.wait(0.2) until Players.LocalPlayer
		LP = Players.LocalPlayer
	end
	-- espera personagem (max 10s)
	local tc = os.clock()
	while not hrp() and os.clock() - tc < 10 do task.wait(0.3) end

	local savedPhase = readPhase()
	local inHub = (game.PlaceId == MAIN_PLACE)
	RaidCapture = not inHub
	if RaidCapture then RaidLines = {} end
	local phase = savedPhase
	if not inHub then
		-- qualquer place que nao e o hub = raid (mesmo se arquivo dizia idle)
		phase = "raid"
		if savedPhase ~= "raid" then writePhase("raid") end
	end

	loadLogFile()
	-- entrada nova no hub zera log; retorno de raid mantem historico
	if inHub and savedPhase ~= "raid" then
		if type(writefile) == "function" then pcall(writefile, LOGFILE, "") end
		Logs = {}
	end

	local title
	if not inHub then
		title = "OMNIX AUTO-FARM (raid) v" .. VERSION
	elseif savedPhase == "raid" then
		title = "OMNIX AUTO-FARM (retorno ao hub) v" .. VERSION
	else
		title = "OMNIX AUTO-FARM v" .. VERSION
	end
	makeUI(title)

	if inHub and not resumed and not readAuto() then
		log("AUTO", "loadstring manual no hub com AUTO OFF -> respeitando OFF (nao religa sozinho)")
	end

	log("BOOT", "OMNIX_AUTO_STUDY6 v" .. VERSION .. " phase=" .. phase ..
		" placeId=" .. tostring(game.PlaceId) .. " hub=" .. tostring(inHub) ..
		" resumed=" .. tostring(resumed) ..
		" auto=" .. (readAuto() and "ON" or "OFF") ..
		" player=" .. safe(LP.Name) ..
		" exec=" .. safe((identifyexecutor and identifyexecutor()) or "?"))

	hookEverything()
	hookCharacter()
	registerQueue()
	startObservation()
	startManualLoops()

	-- watchdog do hub: com AUTO ON, se ficar ocioso no hub (entrada falhou,
	-- dialogo do Camper nao abriu, HostStart sem teleport etc.) tenta de novo
	if inHub then
		task.spawn(function()
			while alive() and game.PlaceId == MAIN_PLACE do
				task.wait(5)
				if alive() and game.PlaceId == MAIN_PLACE and not entryBusy and readAuto() then
					log("ENTRY", "watchdog: ocioso no hub com AUTO ON -> tentando entrar na raid")
					doEntryWithRetry(2)
				end
			end
		end)
	end

	if not inHub then
		log("MODE", "place da RAID detectado (placeId=" .. tostring(game.PlaceId) .. ") -> AUTO-FARM " .. MORPH_ALIEN .. " + punch")
		dumpState("pos-teleport", true)
		local ef = WS:FindFirstChild("Enemys")
		log("RAID", "Raid_Place=" .. tostring(WS:GetAttribute("Raid_Place")) ..
			" | Enemys=" .. (ef and ("folder(" .. #ef:GetChildren() .. ")") or "nil") ..
			" | wsAttrs=" .. dshort(WS:GetAttributes(), 260))
		syncClipboard(true)
		if UI.setStatus then UI.setStatus("RAID: auto-farm " .. MORPH_ALIEN .. " + punch ativo") end
		task.spawn(function()
			task.wait(0.8)
			if alive() then learnXrl8() end
		end)
		startCombat()
	elseif savedPhase == "raid" then
		-- voltou ao hub depois de uma raid
		log("MODE", "RETORNO AO HUB detectado (phase era raid) resumed=" .. tostring(resumed))
		writePhase("idle")
		if UI.refreshInfo then UI.refreshInfo() end
		if readAuto() then
			log("AUTO", "auto repetir ON -> re-entrando na raid em 4s")
			task.wait(4)
			if alive() then doEntryWithRetry(4) end
		else
			log("AUTO", "auto repetir OFF (retorno automatico) -> so observando no hub; rode o loadstring pra entrar")
			syncClipboard(true)
		end
	else
		log("MODE", "phase=idle no hub -> rotina de entrada (Camper -> Aceitar -> Local -> HostStart)")
		doEntryWithRetry(4)
		syncClipboard(true)
	end
	log("READY", "auto-farm ativo. Log: clipboard + " .. LOGFILE)
end

local ok, err = pcall(main)
if not ok then
	-- tenta logar mesmo se main falhou
	pcall(function() print("[FATAL] " .. short(err, 400)) end)
end
