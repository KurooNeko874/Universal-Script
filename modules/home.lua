return function(ctx)
    local Players             = ctx.Players or game:GetService("Players")
    local Stats               = game:GetService("Stats")
    local LocalizationService = game:GetService("LocalizationService")
    local GuiService          = game:GetService("GuiService")
    local HttpService         = ctx.HttpService or game:GetService("HttpService")
    local LocalPlayer         = ctx.LocalPlayer or Players.LocalPlayer
    local loadRemoteData      = ctx.loadRemoteData
    local KUROO_DATA_BASE     = ctx.KUROO_DATA_BASE
    local notify              = ctx.notify or function() end
    local window              = ctx.window

    local SCRIPT_VERSION      = "v1.2.7"
    local DISCORD_INVITE_CODE = "3b2H9RXbS"
    local DISCORD_INVITE_URL  = "https://discord.gg/" .. DISCORD_INVITE_CODE
    local DISCORD_ICON_URL    = "https://cdn.prod.website-files.com/6257adef93867e50d84d30e2/636e0a6ac3c481f273141736_icon_clyde_white_RGB.png"

    local OWNER_USERNAMES = {
        ["kurooneko874"]  = true,
        ["kurooneko1140"] = true,
    }

    local function getHttpRequest()
        return (typeof(request) == "function" and request)
            or (typeof(http_request) == "function" and http_request)
            or (type(syn) == "table" and typeof(syn.request) == "function" and syn.request)
            or (type(fluxus) == "table" and typeof(fluxus.request) == "function" and fluxus.request)
            or nil
    end

    local function detectExecutorName()
        local ok, name = pcall(function()
            if typeof(identifyexecutor) == "function" then
                local n = identifyexecutor()
                if type(n) == "string" and n ~= "" then return n end
            end
            if typeof(getexecutorname) == "function" then
                local n = getexecutorname()
                if type(n) == "string" and n ~= "" then return n end
            end
            return nil
        end)
        if ok and name then return name end
        return "Unknown"
    end

    local function getLatencyMs()
        local ok, ms = pcall(function()
            local net = Stats and Stats:FindFirstChild("Network")
            local srv = net and net:FindFirstChild("ServerStatsItem")
            local pingItem = srv and srv:FindFirstChild("Data Ping")
            if pingItem then
                return math.floor(tonumber(pingItem:GetValue()) or 0)
            end
            if LocalPlayer and LocalPlayer.GetNetworkPing then
                return math.floor((LocalPlayer:GetNetworkPing() or 0) * 1000)
            end
            return 0
        end)
        return (ok and ms and ms >= 0) and ms or 0
    end

    local function detectRegionCode()
        local ok, code = pcall(function()
            return LocalizationService:GetCountryRegionForPlayerAsync(LocalPlayer)
        end)
        if ok and type(code) == "string" and #code >= 2 then
            return string.upper(code)
        end
        local loc = tostring(LocalizationService.RobloxLocaleId or ""):upper()
        local suffix = loc:match("%-(%a%a)$")
        if suffix then return suffix end
        if loc:sub(1, 2) == "ID" then return "ID" end
        return "GLOBAL"
    end

    local function openDiscordInBrowser()
        local opened = false

        -- 1. Coba fungsi openbrowser bawaan executor (jika tersedia)
        local execOpen = (typeof(openbrowser) == "function" and openbrowser)
            or (typeof(open_browser) == "function" and open_browser)
            or (typeof(browse) == "function" and browse)
        if execOpen then
            local ok = pcall(execOpen, DISCORD_INVITE_URL)
            if ok then opened = true end
        end

        -- 2. Coba GuiService:OpenBrowserWindow (membuka langsung di web browser default)
        if not opened then
            local ok = pcall(function()
                GuiService:OpenBrowserWindow(DISCORD_INVITE_URL)
            end)
            if ok then opened = true end
        end

        -- 3. Kirim invite ke Discord Desktop RPC (jika Discord app terbuka di PC)
        local httpReq = getHttpRequest()
        if httpReq then
            task.spawn(function()
                pcall(function()
                    httpReq({
                        Url = "http://127.0.0.1:6463/rpc?v=1",
                        Method = "POST",
                        Headers = {
                            ["Content-Type"] = "application/json",
                            ["Origin"] = "https://discord.com",
                        },
                        Body = HttpService:JSONEncode({
                            cmd = "INVITE_BROWSER",
                            nonce = HttpService:GenerateGUID(false),
                            args = { code = DISCORD_INVITE_CODE },
                        }),
                    })
                end)
            end)
        end

        if opened then
            notify("Discord", "Membuka Discord di browser...", 2.5)
        else
            -- Fallback terakhir jika executor memblokir OpenBrowserWindow
            pcall(function()
                if typeof(setclipboard) == "function" then
                    setclipboard(DISCORD_INVITE_URL)
                end
            end)
            notify("Discord", "Membuka Discord (" .. DISCORD_INVITE_URL .. ")", 3)
        end
    end

    local function getThemeColors()
        if ctx.CurrentTheme == "DeathNote" then
            return {
                Accent   = Color3.fromHex("#4F7CAC"),
                CardBg   = Color3.fromHex("#0E121B"),
                TileBg   = Color3.fromHex("#141B29"),
                AvatarBg = Color3.fromHex("#080A0F"),
                Text     = Color3.fromHex("#F8FAFC"),
                SubText  = Color3.fromHex("#94A3B8"),
            }
        end
        return {
            Accent   = Color3.fromHex("#E60012"),
            CardBg   = Color3.fromHex("#16161B"),
            TileBg   = Color3.fromHex("#1F1F27"),
            AvatarBg = Color3.fromHex("#0D0D11"),
            Text     = Color3.fromHex("#FFFFFF"),
            SubText  = Color3.fromHex("#A8A8B3"),
        }
    end

    -- ========== BUAT TAB HOME (PALING ATAS, ICON RUMAH) ==========
    local tabHome = window:AddTab({ Name = "Home", Icon = "house" })
    ctx.homeTab = tabHome

    local parentContainer = tabHome and tabHome._raw and tabHome._raw.UIElements and tabHome._raw.UIElements.ContainerFrame
    if not parentContainer then return end

    local pal = getThemeColors()
    local themedCards   = {}
    local themedStrokes = {}
    local themedTiles   = {}
    local themedTexts   = {}
    local themedSubs    = {}
    local themedAccents = {}

    local function makeCard(name, height, order)
        local card = Instance.new("Frame")
        card.Name = name
        card.Size = UDim2.new(1, 0, 0, height)
        card.BackgroundColor3 = pal.CardBg
        card.BackgroundTransparency = 0.06
        card.BorderSizePixel = 0
        card.LayoutOrder = order
        card.Parent = parentContainer

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 10)
        corner.Parent = card

        local stroke = Instance.new("UIStroke")
        stroke.Color = pal.Accent
        stroke.Thickness = 1.2
        stroke.Transparency = 0.45
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Parent = card

        table.insert(themedCards, card)
        table.insert(themedStrokes, stroke)
        return card, stroke
    end

    local function makeSectionHeader(parent, text)
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -24, 0, 18)
        lbl.Position = UDim2.new(0, 12, 0, 10)
        lbl.BackgroundTransparency = 1
        lbl.Text = text
        lbl.TextColor3 = pal.Accent
        lbl.Font = Enum.Font.GothamBold
        lbl.TextSize = 12
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = parent
        table.insert(themedAccents, lbl)
        return lbl
    end

    local function makeStatTile(parent, labelText, initVal, pos, size)
        local tile = Instance.new("Frame")
        tile.Position = pos
        tile.Size = size
        tile.BackgroundColor3 = pal.TileBg
        tile.BackgroundTransparency = 0.1
        tile.BorderSizePixel = 0
        tile.Parent = parent

        local tc = Instance.new("UICorner")
        tc.CornerRadius = UDim.new(0, 8)
        tc.Parent = tile

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -16, 0, 14)
        lbl.Position = UDim2.new(0, 10, 0, 7)
        lbl.BackgroundTransparency = 1
        lbl.Text = labelText
        lbl.TextColor3 = pal.SubText
        lbl.Font = Enum.Font.GothamMedium
        lbl.TextSize = 11
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = tile

        local val = Instance.new("TextLabel")
        val.Size = UDim2.new(1, -16, 0, 20)
        val.Position = UDim2.new(0, 10, 0, 22)
        val.BackgroundTransparency = 1
        val.Text = tostring(initVal)
        val.TextColor3 = pal.Text
        val.Font = Enum.Font.GothamBold
        val.TextSize = 14
        val.TextXAlignment = Enum.TextXAlignment.Left
        val.TextTruncate = Enum.TextTruncate.AtEnd
        val.Parent = tile

        table.insert(themedTiles, tile)
        table.insert(themedSubs, lbl)
        table.insert(themedTexts, val)
        return val
    end

    -- 1. WELCOME CARD (MUKA PLAYER + "Welcome back, <Nama>")
    local welcomeCard = makeCard("KurooHomeWelcome", 82, -10)

    local avFrame = Instance.new("Frame")
    avFrame.Size = UDim2.fromOffset(58, 58)
    avFrame.Position = UDim2.new(0, 12, 0.5, 0)
    avFrame.AnchorPoint = Vector2.new(0, 0.5)
    avFrame.BackgroundColor3 = pal.AvatarBg
    avFrame.Parent = welcomeCard

    local avCorner = Instance.new("UICorner")
    avCorner.CornerRadius = UDim.new(1, 0)
    avCorner.Parent = avFrame

    local avStroke = Instance.new("UIStroke")
    avStroke.Color = pal.Accent
    avStroke.Thickness = 1.6
    avStroke.Transparency = 0.15
    avStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    avStroke.Parent = avFrame
    table.insert(themedStrokes, avStroke)

    local avImg = Instance.new("ImageLabel")
    avImg.Size = UDim2.fromScale(1, 1)
    avImg.BackgroundTransparency = 1
    avImg.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(LocalPlayer.UserId) .. "&w=150&h=150"
    avImg.ScaleType = Enum.ScaleType.Crop
    avImg.Parent = avFrame

    local avImgC = Instance.new("UICorner")
    avImgC.CornerRadius = UDim.new(1, 0)
    avImgC.Parent = avImg

    task.spawn(function()
        local ok, url = pcall(function()
            return Players:GetUserThumbnailAsync(LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
        end)
        if ok and type(url) == "string" and url ~= "" and avImg and avImg.Parent then
            avImg.Image = url
        end
    end)

    local welcomeTitle = Instance.new("TextLabel")
    welcomeTitle.Size = UDim2.new(1, -92, 0, 24)
    welcomeTitle.Position = UDim2.new(0, 82, 0, 18)
    welcomeTitle.BackgroundTransparency = 1
    welcomeTitle.Text = "Welcome back, " .. tostring(LocalPlayer.DisplayName)
    welcomeTitle.TextColor3 = pal.Text
    welcomeTitle.Font = Enum.Font.GothamBold
    welcomeTitle.TextSize = 16
    welcomeTitle.TextXAlignment = Enum.TextXAlignment.Left
    welcomeTitle.TextTruncate = Enum.TextTruncate.AtEnd
    welcomeTitle.Parent = welcomeCard
    table.insert(themedTexts, welcomeTitle)

    local welcomeSub = Instance.new("TextLabel")
    welcomeSub.Size = UDim2.new(1, -92, 0, 16)
    welcomeSub.Position = UDim2.new(0, 82, 0, 44)
    welcomeSub.BackgroundTransparency = 1
    welcomeSub.Text = "@" .. tostring(LocalPlayer.Name)
    welcomeSub.TextColor3 = pal.SubText
    welcomeSub.Font = Enum.Font.GothamMedium
    welcomeSub.TextSize = 12
    welcomeSub.TextXAlignment = Enum.TextXAlignment.Left
    welcomeSub.TextTruncate = Enum.TextTruncate.AtEnd
    welcomeSub.Parent = welcomeCard
    table.insert(themedSubs, welcomeSub)

    -- 2. SERVER OVERVIEW CARD (Players, Max Server, Region, Latency)
    local serverCard = makeCard("KurooHomeServerOverview", 142, -9)
    makeSectionHeader(serverCard, "SERVER OVERVIEW")

    local valPlayers = makeStatTile(serverCard, "Players", tostring(#Players:GetPlayers()), UDim2.new(0, 12, 0, 34), UDim2.new(0.5, -16, 0, 46))
    local valMaxSrv  = makeStatTile(serverCard, "Max Server", tostring(Players.MaxPlayers), UDim2.new(0.5, 4, 0, 34), UDim2.new(0.5, -16, 0, 46))
    local valRegion  = makeStatTile(serverCard, "Region", "...", UDim2.new(0, 12, 0, 86), UDim2.new(0.5, -16, 0, 46))
    local valLatency = makeStatTile(serverCard, "Latency", tostring(getLatencyMs()) .. " ms", UDim2.new(0.5, 4, 0, 86), UDim2.new(0.5, -16, 0, 46))

    task.spawn(function()
        local reg = detectRegionCode()
        if valRegion and valRegion.Parent then
            valRegion.Text = reg
        end
    end)

    -- 3. SESSION CARD (Executor, Access, Version)
    local sessionCard = makeCard("KurooHomeSession", 92, -8)
    makeSectionHeader(sessionCard, "SESSION")

    local valExec    = makeStatTile(sessionCard, "Executor", detectExecutorName(), UDim2.new(0, 12, 0, 34), UDim2.new(0.333, -12, 0, 46))
    local isOwner    = OWNER_USERNAMES[string.lower(tostring(LocalPlayer.Name or ""))] == true
    local valAccess  = makeStatTile(sessionCard, "Access", isOwner and "Owner" or "User", UDim2.new(0.333, 4, 0, 34), UDim2.new(0.333, -8, 0, 46))
    local valVersion = makeStatTile(sessionCard, "Version", SCRIPT_VERSION, UDim2.new(0.666, 0, 0, 34), UDim2.new(0.334, -12, 0, 46))

    -- Hapus valAccess dari themedTexts agar warna khusus Access (Owner/Premium) tidak tertimpa saat ganti theme
    for i = #themedTexts, 1, -1 do
        if themedTexts[i] == valAccess then
            table.remove(themedTexts, i)
            break
        end
    end

    local currentAccessTier = isOwner and "Owner" or "User"
    local function applyAccessDisplay(tier)
        currentAccessTier = tier
        if not valAccess or not valAccess.Parent then return end
        valAccess.Text = tier
        if tier == "Owner" then
            valAccess.TextColor3 = Color3.fromRGB(255, 204, 51)
        elseif tier == "Premium" then
            valAccess.TextColor3 = Color3.fromRGB(192, 132, 252)
        else
            valAccess.TextColor3 = getThemeColors().Text
        end
    end
    applyAccessDisplay(currentAccessTier)

    -- Cek status Premium live dari Firebase
    if not isOwner then
        task.spawn(function()
            local httpReq = getHttpRequest()
            if not httpReq or not loadRemoteData then return end
            local syncCfg = loadRemoteData(KUROO_DATA_BASE .. "/sync_config.lua", { FirebaseUrl = "" })
            local fbUrl = (type(syncCfg) == "table" and type(syncCfg.FirebaseUrl) == "string") and syncCfg.FirebaseUrl:gsub("/+$", "") or ""
            if fbUrl == "" then return end

            local ok, res = pcall(function()
                return httpReq({
                    Url = string.format("%s/kuroohub_premium/%d.json?t=%d", fbUrl, LocalPlayer.UserId, os.time()),
                    Method = "GET",
                })
            end)
            if ok and res and res.StatusCode == 200 and type(res.Body) == "string" and res.Body ~= "null" then
                local okDec, data = pcall(function() return HttpService:JSONDecode(res.Body) end)
                if okDec and type(data) == "table" and data.active == true then
                    local exp = tonumber(data.expiresAt) or 0
                    if exp == 0 or exp > os.time() then
                        applyAccessDisplay("Premium")
                    end
                end
            end
        end)
    end

    -- 4. UPDATE INFORMATION CARD
    local updateCard = makeCard("KurooHomeUpdate", 96, -7)
    makeSectionHeader(updateCard, "UPDATE INFORMATION")

    local updateBody = Instance.new("TextLabel")
    updateBody.Size = UDim2.new(1, -24, 0, 56)
    updateBody.Position = UDim2.new(0, 12, 0, 32)
    updateBody.BackgroundTransparency = 1
    updateBody.Text = "• Tab Disaster Mode (Co-op Godzilla & Zombie Apocalypse)\n• [PREMIUM] Pet 3D Baru: Blue Whale & Cheetah\n• [PREMIUM] Tab VD (Single-Tab Mode & Optimasi)"
    updateBody.TextColor3 = pal.SubText
    updateBody.Font = Enum.Font.Gotham
    updateBody.TextSize = 12
    updateBody.TextWrapped = true
    updateBody.TextXAlignment = Enum.TextXAlignment.Left
    updateBody.TextYAlignment = Enum.TextYAlignment.Top
    updateBody.Parent = updateCard
    table.insert(themedSubs, updateBody)

    -- 5. TOMBOL JOIN DISCORD (WARNA BLURPLE KHAS DISCORD #5865F2 + ICON DISCORD)
    local discordBtn = Instance.new("TextButton")
    discordBtn.Name = "KurooHomeDiscordBtn"
    discordBtn.Size = UDim2.new(1, 0, 0, 44)
    discordBtn.BackgroundColor3 = Color3.fromHex("#5865F2")
    discordBtn.AutoButtonColor = false
    discordBtn.Text = ""
    discordBtn.LayoutOrder = -6
    discordBtn.Parent = parentContainer

    local dCorner = Instance.new("UICorner")
    dCorner.CornerRadius = UDim.new(0, 10)
    dCorner.Parent = discordBtn

    local dStroke = Instance.new("UIStroke")
    dStroke.Color = Color3.fromHex("#7983F5")
    dStroke.Thickness = 1.2
    dStroke.Transparency = 0.25
    dStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    dStroke.Parent = discordBtn

    local dWrap = Instance.new("Frame")
    dWrap.Size = UDim2.new(1, 0, 1, 0)
    dWrap.BackgroundTransparency = 1
    dWrap.Parent = discordBtn

    local dLayout = Instance.new("UIListLayout")
    dLayout.FillDirection = Enum.FillDirection.Horizontal
    dLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    dLayout.VerticalAlignment = Enum.VerticalAlignment.Center
    dLayout.Padding = UDim.new(0, 10)
    dLayout.Parent = dWrap

    local dIcon = Instance.new("ImageLabel")
    dIcon.Size = UDim2.fromOffset(22, 18)
    dIcon.BackgroundTransparency = 1
    dIcon.ScaleType = Enum.ScaleType.Fit
    dIcon.ImageColor3 = Color3.fromRGB(255, 255, 255)
    dIcon.Image = "rbxassetid://18908780151"
    dIcon.Parent = dWrap

    -- Muat icon resmi Discord (Clyde putih) via getcustomasset jika executor mendukung
    task.spawn(function()
        pcall(function()
            if typeof(writefile) == "function" and typeof(getcustomasset) == "function" then
                if typeof(makefolder) == "function" and typeof(isfolder) == "function" and not isfolder("KurooHUB") then
                    makefolder("KurooHUB")
                end
                local iconPath = "KurooHUB/discord_clyde.png"
                if not (typeof(isfile) == "function" and isfile(iconPath)) then
                    local raw = game:HttpGet(DISCORD_ICON_URL)
                    if type(raw) == "string" and #raw > 100 then
                        writefile(iconPath, raw)
                    end
                end
                if typeof(isfile) == "function" and isfile(iconPath) and dIcon and dIcon.Parent then
                    dIcon.Image = getcustomasset(iconPath)
                end
            end
        end)
    end)

    local dLabel = Instance.new("TextLabel")
    dLabel.AutomaticSize = Enum.AutomaticSize.X
    dLabel.Size = UDim2.new(0, 0, 1, 0)
    dLabel.BackgroundTransparency = 1
    dLabel.Text = "Join Discord Server"
    dLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
    dLabel.Font = Enum.Font.GothamBold
    dLabel.TextSize = 14
    dLabel.Parent = dWrap

    discordBtn.MouseEnter:Connect(function()
        discordBtn.BackgroundColor3 = Color3.fromHex("#4752C4")
    end)
    discordBtn.MouseLeave:Connect(function()
        discordBtn.BackgroundColor3 = Color3.fromHex("#5865F2")
    end)
    discordBtn.MouseButton1Click:Connect(openDiscordInBrowser)

    -- ========== THEME SYNC (PERSONA 5 & L DEATH NOTE) ==========
    local function applyHomeTheme()
        local p = getThemeColors()
        for _, c in ipairs(themedCards) do if c and c.Parent then c.BackgroundColor3 = p.CardBg end end
        for _, s in ipairs(themedStrokes) do if s and s.Parent then s.Color = p.Accent end end
        for _, t in ipairs(themedTiles) do if t and t.Parent then t.BackgroundColor3 = p.TileBg end end
        for _, lb in ipairs(themedTexts) do if lb and lb.Parent then lb.TextColor3 = p.Text end end
        for _, sb in ipairs(themedSubs) do if sb and sb.Parent then sb.TextColor3 = p.SubText end end
        for _, ac in ipairs(themedAccents) do if ac and ac.Parent then ac.TextColor3 = p.Accent end end
        if avFrame and avFrame.Parent then avFrame.BackgroundColor3 = p.AvatarBg end
        applyAccessDisplay(currentAccessTier)
    end

    ctx._themeListeners = ctx._themeListeners or {}
    table.insert(ctx._themeListeners, applyHomeTheme)

    -- ========== LIVE UPDATE PLAYERS & LATENCY ==========
    local alive = true
    local pAddConn = Players.PlayerAdded:Connect(function()
        if valPlayers and valPlayers.Parent then
            valPlayers.Text = tostring(#Players:GetPlayers())
        end
    end)
    local pRemConn = Players.PlayerRemoving:Connect(function()
        task.defer(function()
            if valPlayers and valPlayers.Parent then
                valPlayers.Text = tostring(#Players:GetPlayers())
            end
        end)
    end)

    task.spawn(function()
        while alive do
            if valPlayers and valPlayers.Parent then
                valPlayers.Text = tostring(#Players:GetPlayers())
            end
            if valLatency and valLatency.Parent then
                valLatency.Text = tostring(getLatencyMs()) .. " ms"
            end
            task.wait(2)
        end
    end)

    window:OnUnload(function()
        alive = false
        if pAddConn then pcall(function() pAddConn:Disconnect() end) end
        if pRemConn then pcall(function() pRemConn:Disconnect() end) end
    end)
end
