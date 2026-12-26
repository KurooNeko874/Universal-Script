return function(ctx)
    local Players         = ctx.Players
    local RunService      = ctx.RunService
    local HttpService     = ctx.HttpService
    local LocalPlayer     = ctx.LocalPlayer
    local notify          = ctx.notify
    local loadRemoteData  = ctx.loadRemoteData
    local KUROO_DATA_BASE = ctx.KUROO_DATA_BASE
    local window          = ctx.window

    local CoreGui = game:GetService("CoreGui")
    local TweenService = game:GetService("TweenService")

    local DISCORD_INVITE = "https://discord.gg/3b2H9RXbS"
    local ICON_RAW_URL   = "https://raw.githubusercontent.com/KurooNeko874/Universal-Script/main/assets/kuroo-icon.png"

    -- Daftar Username Owner (mendapat Tag Khusus Warna Emas "OWNER")
    local OWNER_USERNAMES = {
        ["kurooneko874"] = true,
        ["kurooneko1140"] = true,
    }

    local function isOwnerPlayer(plr)
        if not plr then return false end
        return OWNER_USERNAMES[string.lower(tostring(plr.Name or ""))] == true
    end

    -- Cache daftar UserId member PREMIUM dari Firebase (/kuroohub_premium.json)
    local premiumUsers = {} -- [UserId] = true

    local function isPremiumPlayer(plr)
        if not plr or isOwnerPlayer(plr) then return false end
        return premiumUsers[plr.UserId] == true
    end

    local function getPlayerTagTier(plr)
        if isOwnerPlayer(plr) then return "OWNER" end
        if isPremiumPlayer(plr) then return "PREMIUM" end
        return "USER"
    end

    -- Helper HTTP Request lintas executor
    local function getHttpRequest()
        return (typeof(request) == "function" and request)
            or (typeof(http_request) == "function" and http_request)
            or (syn and typeof(syn.request) == "function" and syn.request)
            or (fluxus and typeof(fluxus.request) == "function" and fluxus.request)
            or (http and typeof(http.request) == "function" and http.request)
            or nil
    end

    local function copyText(str)
        local fn = setclipboard or toclipboard or (Clipboard and Clipboard.set)
        if typeof(fn) == "function" then
            pcall(fn, str)
            return true
        end
        return false
    end

    local function formatAccountAge(days)
        days = tonumber(days) or 0
        local years = math.floor(days / 365)
        local rem = days % 365
        local months = math.floor(rem / 30)
        if years > 0 then
            return string.format("%d Hari (%d Thn %d Bln)", days, years, months)
        elseif months > 0 then
            return string.format("%d Hari (%d Bln)", days, months)
        end
        return string.format("%d Hari", days)
    end

    -- Download & cache ikon bulat KurooHub dari GitHub sekali saja
    local cachedIconAsset = nil
    local function resolveKurooIcon()
        if cachedIconAsset ~= nil then return cachedIconAsset end
        cachedIconAsset = ""
        if typeof(getcustomasset) == "function" and typeof(writefile) == "function" then
            pcall(function()
                if typeof(isfolder) == "function" and typeof(makefolder) == "function" then
                    if not isfolder("KurooUniversal") then makefolder("KurooUniversal") end
                end
                local path = "KurooUniversal/kuroo_tag_icon.png"
                local needDownload = true
                if typeof(isfile) == "function" and isfile(path) then
                    local okR, existing = pcall(readfile, path)
                    if okR and type(existing) == "string" and #existing > 500 then
                        needDownload = false
                    end
                end
                if needDownload then
                    local raw = game:HttpGet(ICON_RAW_URL)
                    if type(raw) == "string" and #raw > 500 then
                        writefile(path, raw)
                    end
                end
                local asset = getcustomasset(path)
                if type(asset) == "string" and asset ~= "" then
                    cachedIconAsset = asset
                end
            end)
        end
        return cachedIconAsset
    end

    -- ========== OVERHEAD CAPSULE TAG SYSTEM (KLIK = TELEPORT) ==========
    local tagEnabled = true
    local selfTagPreview = true
    local larpingSyncEnabled = true

    local tagFolder = Instance.new("Folder")
    tagFolder.Name = "KurooHubOverheadTags"
    local parentedTag = pcall(function() tagFolder.Parent = CoreGui end)
    if not parentedTag or not tagFolder.Parent then
        pcall(function() tagFolder.Parent = LocalPlayer:WaitForChild("PlayerGui") end)
    end

    local activeTags = {}       -- [Player] = { Gui = BillboardGui, CharConn = RBXScriptConnection }
    local kurooPeers = {}       -- [UserId] = { plr = Player, data = table, lastSeen = number }

    local function removeTag(plr)
        local rec = activeTags[plr]
        if not rec then return end
        if rec.CharConn then pcall(function() rec.CharConn:Disconnect() end) end
        if rec.Gui then pcall(function() rec.Gui:Destroy() end) end
        activeTags[plr] = nil
    end

    local function attachTagToCharacter(plr, char)
        if not plr or not char then return end
        local head = char:FindFirstChild("Head") or char:WaitForChild("Head", 5)
        if not head or not head.Parent then return end

        local rec = activeTags[plr]
        if not rec then return end
        if rec.Gui then pcall(function() rec.Gui:Destroy() end) end

        local iconAsset = resolveKurooIcon()
        local tier = getPlayerTagTier(plr)
        local isOwner = (tier == "OWNER")
        local isPrem  = (tier == "PREMIUM")
        rec.Tier = tier

        local bb = Instance.new("BillboardGui")
        bb.Name = "KurooTag_" .. tostring(plr.UserId)
        bb.Adornee = head
        bb.AlwaysOnTop = true
        bb.Active = true
        bb.ResetOnSpawn = false
        bb.ClipsDescendants = false
        bb.LightInfluence = 0
        bb.MaxDistance = math.huge
        bb.StudsOffset = Vector3.new(0, 3.1, 0)
        bb.Size = UDim2.fromOffset((isOwner or isPrem) and 295 or 220, 34)
        bb.Parent = tagFolder

        local baseBg, hoverBg, baseTransp
        if isOwner then
            baseBg = Color3.fromRGB(22, 16, 8)
            hoverBg = Color3.fromRGB(44, 30, 12)
            baseTransp = 0.1
        elseif isPrem then
            -- Ungu Glassmorphism khusus Member PREMIUM
            baseBg = Color3.fromRGB(36, 16, 62)
            hoverBg = Color3.fromRGB(58, 26, 98)
            baseTransp = 0.24
        else
            baseBg = Color3.fromRGB(9, 9, 11)
            hoverBg = Color3.fromRGB(28, 12, 16)
            baseTransp = 0.1
        end

        local pill = Instance.new("TextButton")
        pill.Name = "Capsule"
        pill.AnchorPoint = Vector2.new(0.5, 0.5)
        pill.Position = UDim2.fromScale(0.5, 0.5)
        pill.AutomaticSize = Enum.AutomaticSize.X
        pill.Size = UDim2.fromOffset(0, 28)
        pill.BackgroundColor3 = baseBg
        pill.BackgroundTransparency = baseTransp
        pill.AutoButtonColor = false
        pill.Text = ""
        pill.Parent = bb

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(1, 0)
        corner.Parent = pill

        if isPrem then
            local glassGrad = Instance.new("UIGradient")
            glassGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(92, 42, 156)),
                ColorSequenceKeypoint.new(0.5, Color3.fromRGB(44, 18, 78)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(70, 28, 122)),
            })
            glassGrad.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.14),
                NumberSequenceKeypoint.new(0.5, 0.26),
                NumberSequenceKeypoint.new(1, 0.16),
            })
            glassGrad.Rotation = 25
            glassGrad.Parent = pill
        end

        local stroke = Instance.new("UIStroke")
        if isOwner then
            stroke.Color = Color3.fromRGB(255, 204, 51)
            stroke.Thickness = 2.0
        elseif isPrem then
            stroke.Color = Color3.fromRGB(192, 132, 252)
            stroke.Thickness = 1.9
            stroke.Transparency = 0.12
        else
            stroke.Color = Color3.fromRGB(230, 0, 18)
            stroke.Thickness = 1.6
        end
        stroke.Parent = pill

        local pad = Instance.new("UIPadding")
        pad.PaddingLeft = UDim.new(0, 4)
        pad.PaddingRight = UDim.new(0, 10)
        pad.PaddingTop = UDim.new(0, 3)
        pad.PaddingBottom = UDim.new(0, 3)
        pad.Parent = pill

        local layout = Instance.new("UIListLayout")
        layout.FillDirection = Enum.FillDirection.Horizontal
        layout.VerticalAlignment = Enum.VerticalAlignment.Center
        layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
        layout.Padding = UDim.new(0, 6)
        layout.Parent = pill

        -- Ikon Bulat Avatar Player di sebelah kiri
        local img = Instance.new("ImageLabel")
        img.Name = "AvatarIcon"
        img.Size = UDim2.fromOffset(22, 22)
        img.BackgroundColor3 = Color3.fromRGB(24, 24, 28)
        img.BackgroundTransparency = 0
        img.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(plr.UserId) .. "&w=100&h=100"
        img.ScaleType = Enum.ScaleType.Crop
        img.LayoutOrder = 1
        img.Parent = pill

        local imgCorner = Instance.new("UICorner")
        imgCorner.CornerRadius = UDim.new(1, 0)
        imgCorner.Parent = img

        task.spawn(function()
            local okThumb, thumbUrl = pcall(function()
                return Players:GetUserThumbnailAsync(plr.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
            end)
            if okThumb and type(thumbUrl) == "string" and thumbUrl ~= "" and img and img.Parent then
                img.Image = thumbUrl
            end
        end)

        -- Badge Emas "OWNER" atau Badge Ungu "PREMIUM"
        if isOwner or isPrem then
            local roleBadge = Instance.new("TextLabel")
            roleBadge.Name = isOwner and "OwnerBadge" or "PremiumBadge"
            roleBadge.AutomaticSize = Enum.AutomaticSize.X
            roleBadge.Size = UDim2.fromOffset(0, 18)
            roleBadge.BackgroundColor3 = isOwner and Color3.fromRGB(255, 204, 51) or Color3.fromRGB(147, 51, 234)
            roleBadge.Text = isOwner and "OWNER" or "PREMIUM"
            roleBadge.TextColor3 = isOwner and Color3.fromRGB(18, 12, 4) or Color3.fromRGB(255, 255, 255)
            roleBadge.Font = Enum.Font.GothamBlack
            roleBadge.TextSize = 10
            roleBadge.LayoutOrder = 2
            roleBadge.Parent = pill

            local rbCorner = Instance.new("UICorner")
            rbCorner.CornerRadius = UDim.new(1, 0)
            rbCorner.Parent = roleBadge

            if isPrem then
                local rbGrad = Instance.new("UIGradient")
                rbGrad.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, Color3.fromRGB(192, 132, 252)),
                    ColorSequenceKeypoint.new(1, Color3.fromRGB(124, 58, 237)),
                })
                rbGrad.Rotation = 15
                rbGrad.Parent = roleBadge
            end

            local rbPad = Instance.new("UIPadding")
            rbPad.PaddingLeft = UDim.new(0, 6)
            rbPad.PaddingRight = UDim.new(0, 6)
            rbPad.Parent = roleBadge
        end

        -- Nama Player di sebelah kanan ikon / badge
        local nameLbl = Instance.new("TextLabel")
        nameLbl.Name = "PlayerName"
        nameLbl.AutomaticSize = Enum.AutomaticSize.X
        nameLbl.Size = UDim2.fromOffset(0, 22)
        nameLbl.BackgroundTransparency = 1
        nameLbl.Text = plr.DisplayName
        nameLbl.TextColor3 = isOwner and Color3.fromRGB(255, 224, 112)
            or (isPrem and Color3.fromRGB(233, 213, 255) or Color3.fromRGB(255, 255, 255))
        nameLbl.Font = Enum.Font.GothamBold
        nameLbl.TextSize = 12
        nameLbl.TextXAlignment = Enum.TextXAlignment.Left
        nameLbl.LayoutOrder = 3
        nameLbl.Parent = pill

        -- Hover effect ringan
        pill.MouseEnter:Connect(function()
            pill.BackgroundColor3 = hoverBg
        end)
        pill.MouseLeave:Connect(function()
            pill.BackgroundColor3 = baseBg
        end)

        -- Klik kapsul = Teleport otomatis ke player tersebut!
        pill.MouseButton1Click:Connect(function()
            if plr == LocalPlayer then
                notify("KurooHub Tag", "Ini adalah tanda KurooHub milikmu!", 2)
                return
            end
            local myChar = LocalPlayer.Character
            local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
            local targetChar = plr.Character
            local targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")
            if myRoot and targetRoot then
                myRoot.CFrame = targetRoot.CFrame * CFrame.new(0, 0, 3.5)
                notify("KurooHub Teleport", "Teleport ke " .. plr.DisplayName .. "!", 2)
            else
                notify("KurooHub Teleport", "Karakter target belum siap.", 2)
            end
        end)

        rec.Gui = bb
    end

    local function ensureTag(plr)
        if not plr or not tagEnabled then return end
        if plr == LocalPlayer and not selfTagPreview then return end
        local wantTier = getPlayerTagTier(plr)
        if activeTags[plr] then
            if activeTags[plr].Gui and activeTags[plr].Gui.Parent and activeTags[plr].Tier == wantTier then
                return
            end
        else
            local rec = { Gui = nil, CharConn = nil, Tier = wantTier }
            activeTags[plr] = rec
            rec.CharConn = plr.CharacterAdded:Connect(function(newChar)
                task.wait(0.4)
                if activeTags[plr] and tagEnabled then
                    attachTagToCharacter(plr, newChar)
                end
            end)
        end
        if plr.Character then
            task.spawn(attachTagToCharacter, plr, plr.Character)
        end
    end

    local function refreshAllTags()
        if not tagEnabled then
            local toRemove = {}
            for p in pairs(activeTags) do table.insert(toRemove, p) end
            for _, p in ipairs(toRemove) do removeTag(p) end
            return
        end

        if selfTagPreview then
            ensureTag(LocalPlayer)
        else
            removeTag(LocalPlayer)
        end

        for uid, peer in pairs(kurooPeers) do
            if peer.plr and peer.plr.Parent then
                ensureTag(peer.plr)
            end
        end
    end

    -- ========== CROSS-PLAYER SYNC ENGINE (FIREBASE REALTIME DB REST) ==========
    local syncConfig = loadRemoteData(KUROO_DATA_BASE .. "/sync_config.lua", { FirebaseUrl = "", SharedLarpingUrl = "" })
    local firebaseUrl = ""
    if type(syncConfig) == "table" and type(syncConfig.FirebaseUrl) == "string" then
        firebaseUrl = syncConfig.FirebaseUrl:gsub("/+$", "")
    end
    local sharedLarpingUrl = "https://kurooxhama-default-rtdb.asia-southeast1.firebasedatabase.app"
    if type(syncConfig) == "table" and type(syncConfig.SharedLarpingUrl) == "string" and syncConfig.SharedLarpingUrl ~= "" then
        sharedLarpingUrl = syncConfig.SharedLarpingUrl:gsub("/+$", "")
    end
    local sharedLarpPeers = {} -- [userId] = { plr = Player, lastSeen = number }

    local httpReq = getHttpRequest()
    local syncRunning = true
    local lastPushHash = ""
    local peerCount = 0
    local lastSyncError = nil
    local statusParagraph = nil
    local statusSyncLabel = nil
    local cachedGameName = "Place " .. tostring(game.PlaceId)

    task.spawn(function()
        local mps = ctx.MarketplaceService or game:GetService("MarketplaceService")
        local ok, info = pcall(function()
            return mps:GetProductInfo(game.PlaceId)
        end)
        if ok and type(info) == "table" and type(info.Name) == "string" and info.Name ~= "" then
            cachedGameName = info.Name
        end
    end)

    local function getSyncTime()
        local ok, st = pcall(function() return workspace:GetServerTimeNow() end)
        if ok and type(st) == "number" and st > 1000000 then
            return math.floor(st)
        end
        return os.time()
    end

    local function safeRoomPath()
        local job = tostring(game.JobId or "")
        if job == "" then job = "studio_local" end
        job = job:gsub("[^%w%-_]", "_")
        return string.format("%s/kuroohub_rooms/%s/%s", firebaseUrl, tostring(game.PlaceId), job)
    end

    local function safeSharedLarpRoomPath()
        local job = tostring(game.JobId or "")
        if job == "" then job = "studio_local" end
        job = job:gsub("[^%w%-_]", "_")
        return string.format("%s/shared_larp_rooms/%s/%s", sharedLarpingUrl, tostring(game.PlaceId), job)
    end

    local function updateSyncStatusLabel()
        local ageText = formatAccountAge(LocalPlayer.AccountAge)
        local syncLine
        if firebaseUrl == "" then
            syncLine = "Sync belum diatur"
        elseif not httpReq then
            syncLine = "HTTP tidak didukung"
        elseif lastSyncError then
            syncLine = "Error: " .. tostring(lastSyncError)
        else
            syncLine = string.format("Terhubung • %d user di server ini", peerCount)
        end

        if statusSyncLabel and statusSyncLabel.Parent then
            pcall(function()
                statusSyncLabel.Text = "Sync: " .. syncLine
            end)
        end
        if statusParagraph and statusParagraph.SetDesc then
            local desc = string.format(
                "ID: %d\nUmur Akun: %s\nSync: %s",
                LocalPlayer.UserId,
                ageText,
                syncLine
            )
            pcall(function()
                statusParagraph:SetDesc(desc)
            end)
        end
    end

    local function buildLocalPayload()
        local larpState = { bp = { h = false, kr = false, kl = false }, items = {} }
        if larpingSyncEnabled and ctx.LarpingAPI and typeof(ctx.LarpingAPI.GetLocalState) == "function" then
            local ok, st = pcall(ctx.LarpingAPI.GetLocalState)
            if ok and type(st) == "table" then
                larpState = st
            end
        end
        return {
            u = LocalPlayer.UserId,
            un = LocalPlayer.Name,
            n = LocalPlayer.DisplayName,
            src = "KurooHUB",
            g = cachedGameName,
            v = "1.2.13",
            t = getSyncTime(),
            bp = larpState.bp,
            items = larpState.items,
        }
    end

    local function pushSharedLarpingState()
        if not syncRunning or sharedLarpingUrl == "" or not httpReq then return end
        local url = safeSharedLarpRoomPath() .. "/" .. tostring(LocalPlayer.UserId) .. ".json"
        if not larpingSyncEnabled then
            pcall(function()
                httpReq({ Url = url, Method = "DELETE" })
            end)
            return
        end
        local larpState = { bp = { h = false, kr = false, kl = false }, items = {} }
        if ctx.LarpingAPI and typeof(ctx.LarpingAPI.GetLocalState) == "function" then
            local ok, st = pcall(ctx.LarpingAPI.GetLocalState)
            if ok and type(st) == "table" then
                larpState = st
            end
        end
        local payload = {
            u     = LocalPlayer.UserId,
            un    = LocalPlayer.Name,
            src   = "KurooHUB",
            t     = getSyncTime(),
            bp    = larpState.bp or { h = false, kr = false, kl = false },
            items = larpState.items or {},
        }
        local okEnc, body = pcall(function() return HttpService:JSONEncode(payload) end)
        if not okEnc or type(body) ~= "string" then return end
        pcall(function()
            httpReq({
                Url     = url,
                Method  = "PUT",
                Headers = { ["Content-Type"] = "application/json" },
                Body    = body,
            })
        end)
    end

    local function pushLocalState(force)
        if not syncRunning or not httpReq then return end
        task.spawn(pushSharedLarpingState)
        if firebaseUrl == "" then return end
        local payload = buildLocalPayload()
        local okEnc, body = pcall(function() return HttpService:JSONEncode(payload) end)
        if not okEnc or type(body) ~= "string" then return end

        local url = safeRoomPath() .. "/" .. tostring(LocalPlayer.UserId) .. ".json"
        local okReq, res = pcall(function()
            return httpReq({
                Url = url,
                Method = "PUT",
                Headers = { ["Content-Type"] = "application/json" },
                Body = body,
            })
        end)
        if okReq and type(res) == "table" and tonumber(res.StatusCode) and res.StatusCode >= 400 then
            local errMsg = "HTTP " .. tostring(res.StatusCode) .. " (Cek Rules Firebase!)"
            if lastSyncError ~= errMsg then
                lastSyncError = errMsg
                updateSyncStatusLabel()
            end
        elseif okReq and lastSyncError ~= nil then
            lastSyncError = nil
            updateSyncStatusLabel()
        end
        lastPushHash = body
    end

    local function deleteLocalState()
        if not httpReq then return end
        if firebaseUrl ~= "" then
            local url = safeRoomPath() .. "/" .. tostring(LocalPlayer.UserId) .. ".json"
            pcall(function()
                httpReq({ Url = url, Method = "DELETE" })
            end)
        end
        if sharedLarpingUrl ~= "" then
            local sharedUrl = safeSharedLarpRoomPath() .. "/" .. tostring(LocalPlayer.UserId) .. ".json"
            pcall(function()
                httpReq({ Url = sharedUrl, Method = "DELETE" })
            end)
        end
    end

    local function pollSharedLarpingRoom()
        if not syncRunning or sharedLarpingUrl == "" or not httpReq then return end
        if not larpingSyncEnabled then
            for uid, peer in pairs(sharedLarpPeers) do
                if peer.plr and ctx.LarpingAPI and typeof(ctx.LarpingAPI.ClearRemotePlayer) == "function" then
                    pcall(ctx.LarpingAPI.ClearRemotePlayer, peer.plr)
                end
                sharedLarpPeers[uid] = nil
            end
            return
        end
        local url = safeSharedLarpRoomPath() .. ".json"
        local okReq, res = pcall(function()
            return httpReq({ Url = url, Method = "GET" })
        end)
        if not okReq or type(res) ~= "table" then return end
        if tonumber(res.StatusCode) and res.StatusCode >= 400 then return end

        local seenUids = {}
        if type(res.Body) == "string" and res.Body ~= "null" and res.Body ~= "" then
            local okDec, roomData = pcall(function() return HttpService:JSONDecode(res.Body) end)
            if okDec and type(roomData) == "table" then
                local now = getSyncTime()
                for uidStr, entry in pairs(roomData) do
                    if type(entry) == "table" then
                        local uid = tonumber(entry.u) or tonumber(uidStr)
                        local ts  = tonumber(entry.t) or 0
                        if uid and uid ~= LocalPlayer.UserId and math.abs(now - ts) <= 45 then
                            local plr = Players:GetPlayerByUserId(uid)
                            if plr and plr.Parent then
                                seenUids[uid] = true
                                sharedLarpPeers[uid] = { plr = plr, lastSeen = now }
                                if ctx.LarpingAPI and typeof(ctx.LarpingAPI.ApplyRemoteState) == "function" then
                                    pcall(ctx.LarpingAPI.ApplyRemoteState, plr, entry)
                                end
                            end
                        end
                    end
                end
            end
        end

        for uid, peer in pairs(sharedLarpPeers) do
            if not seenUids[uid] then
                if peer.plr and ctx.LarpingAPI and typeof(ctx.LarpingAPI.ClearRemotePlayer) == "function" then
                    pcall(ctx.LarpingAPI.ClearRemotePlayer, peer.plr)
                end
                sharedLarpPeers[uid] = nil
            end
        end
    end

    local function pollRoomState()
        if not syncRunning or not httpReq then return end
        task.spawn(pollSharedLarpingRoom)
        if firebaseUrl == "" then return end
        local url = safeRoomPath() .. ".json"
        local okReq, res = pcall(function()
            return httpReq({ Url = url, Method = "GET" })
        end)
        if not okReq or type(res) ~= "table" then return end
        if tonumber(res.StatusCode) and res.StatusCode >= 400 then
            local errMsg = "HTTP " .. tostring(res.StatusCode) .. " (Cek Rules Firebase!)"
            if lastSyncError ~= errMsg then
                lastSyncError = errMsg
                updateSyncStatusLabel()
            end
            return
        elseif lastSyncError ~= nil then
            lastSyncError = nil
            updateSyncStatusLabel()
        end
        if type(res.Body) ~= "string" or res.Body == "null" or res.Body == "" then return end

        local okDec, roomData = pcall(function() return HttpService:JSONDecode(res.Body) end)
        if not okDec or type(roomData) ~= "table" then return end

        local now = getSyncTime()
        local seenUids = {}
        local count = 0

        for uidStr, entry in pairs(roomData) do
            if type(entry) == "table" then
                local uid = tonumber(entry.u) or tonumber(uidStr)
                local ts = tonumber(entry.t) or 0
                if uid and uid ~= LocalPlayer.UserId and math.abs(now - ts) <= 42 then
                    local plr = Players:GetPlayerByUserId(uid)
                    if plr and plr.Parent then
                        seenUids[uid] = true
                        count = count + 1
                        kurooPeers[uid] = { plr = plr, data = entry, lastSeen = now }

                        if tagEnabled then
                            ensureTag(plr)
                        end
                    end
                end
            end
        end

        -- Bersihkan peer yang sudah keluar / offline
        for uid, peer in pairs(kurooPeers) do
            if not seenUids[uid] then
                if peer.plr then
                    removeTag(peer.plr)
                end
                kurooPeers[uid] = nil
            end
        end

        if count ~= peerCount then
            peerCount = count
            updateSyncStatusLabel()
        end
    end

    ctx.KurooSync = {
        PushNow = function()
            task.spawn(pushLocalState, true)
        end,
        IsConfigured = function()
            return firebaseUrl ~= "" and httpReq ~= nil
        end,
    }

    -- Bersihkan saat player keluar dari server
    local removingConn = Players.PlayerRemoving:Connect(function(plr)
        removeTag(plr)
        local uid = plr.UserId
        if sharedLarpPeers[uid] then
            if ctx.LarpingAPI and typeof(ctx.LarpingAPI.ClearRemotePlayer) == "function" then
                pcall(ctx.LarpingAPI.ClearRemotePlayer, plr)
            end
            sharedLarpPeers[uid] = nil
        end
        if kurooPeers[uid] then
            kurooPeers[uid] = nil
            peerCount = math.max(0, peerCount - 1)
            updateSyncStatusLabel()
        end
    end)

    -- ========== TAB PLAYER (AVATAR REVIEW + HIDE PLAYER) ==========
    local tabPlayer = window:AddTab({ Name = "Player", Icon = "user" })
    ctx.playerTab = tabPlayer

    -- ========== ENGINE: HIDE / UNHIDE PLAYER (ALL & PER-PLAYER) ==========
    local hideAllPlayers    = false
    local hiddenPlayerIds   = {} -- [UserId] = true
    local unhiddenOverrides = {} -- [UserId] = true (pengecualian saat Hide Semua ON)
    local hiddenCharRecords = {} -- [Player] = { parts={}, decals={}, enabledObjs={}, descConn=nil, charConn=nil }
    local togHideAllRef     = nil
    local syncingHideUI     = false
    local refreshLivePlayerCards = nil

    local function isPlayerShouldBeHidden(plr)
        if not plr or plr == LocalPlayer then return false end
        if hideAllPlayers then
            return not unhiddenOverrides[plr.UserId]
        end
        return hiddenPlayerIds[plr.UserId] == true
    end

    local function applyHideToObject(rec, inst)
        if not inst or not inst.Parent then return end
        if inst:IsA("BasePart") then
            rec.parts[inst] = true
            pcall(function() inst.LocalTransparencyModifier = 1 end)
        elseif inst:IsA("Decal") or inst:IsA("Texture") then
            if rec.decals[inst] == nil then
                rec.decals[inst] = inst.Transparency
            end
            pcall(function() inst.Transparency = 1 end)
        elseif inst:IsA("BillboardGui") or inst:IsA("SurfaceGui") or inst:IsA("Highlight")
            or inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Beam") then
            if rec.enabledObjs[inst] == nil then
                rec.enabledObjs[inst] = inst.Enabled
            end
            pcall(function() inst.Enabled = false end)
        end
    end

    local function restoreHiddenPlayer(plr)
        local rec = hiddenCharRecords[plr]
        if not rec then return end
        if rec.descConn then pcall(function() rec.descConn:Disconnect() end) rec.descConn = nil end
        if rec.charConn then pcall(function() rec.charConn:Disconnect() end) rec.charConn = nil end
        for part in pairs(rec.parts) do
            if part and part.Parent then pcall(function() part.LocalTransparencyModifier = 0 end) end
        end
        for dec, origT in pairs(rec.decals) do
            if dec and dec.Parent then pcall(function() dec.Transparency = origT end) end
        end
        for obj, origEn in pairs(rec.enabledObjs) do
            if obj and obj.Parent then pcall(function() obj.Enabled = origEn end) end
        end
        hiddenCharRecords[plr] = nil
        -- Pulihkan tag kepala KurooHub jika aktif
        if tagEnabled then
            pcall(function() createOrUpdateTag(plr) end)
        end
    end

    local function applyHiddenPlayer(plr)
        if not plr or plr == LocalPlayer then return end
        local rec = hiddenCharRecords[plr]
        if not rec then
            rec = { parts = {}, decals = {}, enabledObjs = {}, descConn = nil, charConn = nil }
            hiddenCharRecords[plr] = rec
        end

        local function hideChar(char)
            if not char or not char.Parent then return end
            if rec.descConn then pcall(function() rec.descConn:Disconnect() end) end
            for _, d in ipairs(char:GetDescendants()) do
                applyHideToObject(rec, d)
            end
            rec.descConn = char.DescendantAdded:Connect(function(d)
                if isPlayerShouldBeHidden(plr) then
                    applyHideToObject(rec, d)
                end
            end)
        end

        if plr.Character then
            hideChar(plr.Character)
        end
        if not rec.charConn then
            rec.charConn = plr.CharacterAdded:Connect(function(char)
                task.defer(function()
                    if isPlayerShouldBeHidden(plr) then
                        hideChar(char)
                    end
                end)
            end)
        end
        -- Sembunyikan juga tag kepala KurooHub milik player yang di-hide
        removeTag(plr)
    end

    local function syncPlayerVisibility(plr)
        if not plr or plr == LocalPlayer then return end
        if isPlayerShouldBeHidden(plr) then
            applyHiddenPlayer(plr)
        else
            restoreHiddenPlayer(plr)
        end
    end

    local function syncAllPlayersVisibility()
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                syncPlayerVisibility(plr)
            end
        end
        if refreshLivePlayerCards then
            refreshLivePlayerCards()
        end
    end

    local function toggleSinglePlayerHide(plr)
        if not plr or plr == LocalPlayer then return end
        local currentlyHidden = isPlayerShouldBeHidden(plr)
        if hideAllPlayers then
            if currentlyHidden then
                unhiddenOverrides[plr.UserId] = true
            else
                unhiddenOverrides[plr.UserId] = nil
            end
        else
            if currentlyHidden then
                hiddenPlayerIds[plr.UserId] = nil
            else
                hiddenPlayerIds[plr.UserId] = true
            end
        end
        syncPlayerVisibility(plr)
        if refreshLivePlayerCards then
            refreshLivePlayerCards()
        end
    end

    local secHidePlr = tabPlayer:AddSection({ Name = "Hide Player" })

    togHideAllRef = secHidePlr:AddToggle({
        Name = "Hide Semua Player",
        Default = false,
        Callback = function(state)
            if syncingHideUI then return end
            hideAllPlayers = state
            table.clear(unhiddenOverrides)
            if not state then
                table.clear(hiddenPlayerIds)
            end
            syncAllPlayersVisibility()
        end,
    })

    secHidePlr:AddButton({
        Name = "Unhide Semua Player",
        Callback = function()
            hideAllPlayers = false
            table.clear(hiddenPlayerIds)
            table.clear(unhiddenOverrides)
            if togHideAllRef and togHideAllRef.Set then
                syncingHideUI = true
                pcall(function() togHideAllRef:Set(false) end)
                syncingHideUI = false
            end
            syncAllPlayersVisibility()
        end,
    })

    -- ========== SECTION: AVATAR REVIEW (KOLEKSI OUTFIT + LIVE PLAYER) ==========
    local secAvatarReview = tabPlayer:AddSection({ Name = "Avatar Review" })

    local avatarTargetInput = secAvatarReview:AddInput({
        Name = "Username / UserId Target",
        Placeholder = "Ketik username Roblox atau pilih Live Player...",
        Default = "",
        Callback = function() end,
    })

    local avatarReviewHolder = nil
    local avatarHeaderLbl    = nil
    local avatarGridFrame    = nil
    local avatarStatusLbl    = nil
    local avatarCards        = {}
    local isFetchingOutfits  = false

    local liveListHolder     = nil
    local liveCountLbl       = nil
    local liveEmptyLbl       = nil
    local livePlayerConns    = {}

    local function getAvatarTheme()
        if ctx.CurrentTheme == "DeathNote" then
            return {
                Accent    = Color3.fromHex("#4F7CAC"),
                CardBg    = Color3.fromHex("#0E121B"),
                CardHover = Color3.fromHex("#182030"),
                TileBg    = Color3.fromHex("#141B29"),
                Text      = Color3.fromHex("#F8FAFC"),
                SubText   = Color3.fromHex("#94A3B8"),
            }
        end
        return {
            Accent    = Color3.fromHex("#E60012"),
            CardBg    = Color3.fromHex("#16161B"),
            CardHover = Color3.fromHex("#221619"),
            TileBg    = Color3.fromHex("#1F1F27"),
            Text      = Color3.fromHex("#FFFFFF"),
            SubText   = Color3.fromHex("#A8A8B3"),
        }
    end

    local function clearAvatarGrid()
        table.clear(avatarCards)
        if avatarGridFrame then
            for _, ch in ipairs(avatarGridFrame:GetChildren()) do
                if not ch:IsA("UIGridLayout") then
                    ch:Destroy()
                end
            end
        end
    end

    local function fetchOutfitsForUserId(uid)
        local urls = {
            string.format("https://avatar.roproxy.com/v2/users/%d/outfits?outfitType=Avatar&page=1&itemsPerPage=50&isEditable=true", uid),
            string.format("https://avatar.roblox.com/v2/users/%d/outfits?outfitType=Avatar&page=1&itemsPerPage=50&isEditable=true", uid),
            string.format("https://avatar.roproxy.com/v2/users/%d/outfits?page=1&itemsPerPage=50", uid),
            string.format("https://avatar.roproxy.com/v1/users/%d/outfits?page=1&itemsPerPage=50&isEditable=true", uid),
            string.format("https://avatar.roblox.com/v1/users/%d/outfits?page=1&itemsPerPage=50&isEditable=true", uid),
        }
        for _, url in ipairs(urls) do
            local rawBody = nil
            if httpReq then
                local ok, res = pcall(function()
                    return httpReq({
                        Url = url,
                        Method = "GET",
                        Headers = { ["Accept"] = "application/json" },
                    })
                end)
                if ok and res and res.StatusCode == 200 and type(res.Body) == "string" then
                    rawBody = res.Body
                end
            else
                local ok, body = pcall(function() return game:HttpGet(url) end)
                if ok and type(body) == "string" then rawBody = body end
            end

            if rawBody then
                local okDec, decoded = pcall(function() return HttpService:JSONDecode(rawBody) end)
                if okDec and type(decoded) == "table" and type(decoded.data) == "table" then
                    return decoded.data
                end
            end
        end
        return nil
    end

    local function addOutfitCardToGrid(idx, thumbUrl, titleText, copyVal, pal)
        if not (avatarGridFrame and avatarGridFrame.Parent) then return end
        local card = Instance.new("TextButton")
        card.Name = "Outfit_" .. tostring(idx)
        card.BackgroundColor3 = pal.CardBg
        card.BackgroundTransparency = 0.06
        card.Text = ""
        card.AutoButtonColor = false
        card.LayoutOrder = idx
        card.Parent = avatarGridFrame

        local cCorner = Instance.new("UICorner")
        cCorner.CornerRadius = UDim.new(0, 8)
        cCorner.Parent = card

        local cStroke = Instance.new("UIStroke")
        cStroke.Color = pal.Accent
        cStroke.Thickness = 1
        cStroke.Transparency = 0.55
        cStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        cStroke.Parent = card

        local imgBg = Instance.new("Frame")
        imgBg.Size = UDim2.new(1, -12, 0, 96)
        imgBg.Position = UDim2.new(0, 6, 0, 6)
        imgBg.BackgroundColor3 = pal.TileBg
        imgBg.BorderSizePixel = 0
        imgBg.Parent = card

        local ibC = Instance.new("UICorner")
        ibC.CornerRadius = UDim.new(0, 6)
        ibC.Parent = imgBg

        local img = Instance.new("ImageLabel")
        img.Size = UDim2.fromScale(1, 1)
        img.BackgroundTransparency = 1
        img.ScaleType = Enum.ScaleType.Fit
        img.Image = thumbUrl
        img.Parent = imgBg

        local nameLbl = Instance.new("TextLabel")
        nameLbl.Size = UDim2.new(1, -10, 0, 24)
        nameLbl.Position = UDim2.new(0, 5, 0, 106)
        nameLbl.BackgroundTransparency = 1
        nameLbl.Text = titleText
        nameLbl.TextColor3 = pal.Text
        nameLbl.Font = Enum.Font.GothamSemibold
        nameLbl.TextSize = 11
        nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
        nameLbl.Parent = card

        table.insert(avatarCards, { Card = card, Stroke = cStroke, ImgBg = imgBg, NameLbl = nameLbl })

        card.MouseButton1Click:Connect(function()
            if copyVal then
                copyText(tostring(copyVal))
                notify("Avatar Review", titleText .. " (ID: " .. tostring(copyVal) .. " disalin)", 2)
            end
        end)
    end

    local function runAvatarReview(overrideInput, overrideUid)
        if isFetchingOutfits then return end
        isFetchingOutfits = true

        task.spawn(function()
            local rawInput = tostring(overrideInput or (avatarTargetInput and avatarTargetInput:Get()) or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^@+", "")
            if rawInput == "" then
                rawInput = LocalPlayer.Name
            end

            if avatarReviewHolder then
                avatarReviewHolder.Visible = true
                clearAvatarGrid()
                if avatarHeaderLbl then avatarHeaderLbl.Text = "Koleksi Avatar @" .. rawInput end
                if avatarStatusLbl then
                    avatarStatusLbl.Text = "Memuat koleksi avatar..."
                    avatarStatusLbl.Visible = true
                end
            end

            local targetUid  = tonumber(overrideUid) or tonumber(rawInput)
            local targetName = rawInput
            if not targetUid then
                local okId, uid = pcall(function()
                    return Players:GetUserIdFromNameAsync(rawInput)
                end)
                if okId and uid then
                    targetUid = uid
                end
            else
                local okNm, nm = pcall(function()
                    return Players:GetNameFromUserIdAsync(targetUid)
                end)
                if okNm and nm then targetName = nm end
            end

            if not targetUid then
                if avatarStatusLbl then
                    avatarStatusLbl.Text = "Username tidak ditemukan."
                    avatarStatusLbl.Visible = true
                end
                isFetchingOutfits = false
                return
            end

            local outfits = fetchOutfitsForUserId(targetUid)
            local pal = getAvatarTheme()

            if not outfits or #outfits == 0 then
                -- Fallback bersih: tampilkan Avatar Aktif player tanpa pesan error mengganggu
                if avatarHeaderLbl then
                    avatarHeaderLbl.Text = string.format("Avatar @%s", targetName)
                end
                if avatarStatusLbl then
                    avatarStatusLbl.Text = "Menampilkan avatar aktif (koleksi outfit belum ada / private)."
                    avatarStatusLbl.Visible = true
                end
                addOutfitCardToGrid(
                    1,
                    "rbxthumb://type=Avatar&id=" .. tostring(targetUid) .. "&w=150&h=150",
                    "Current Avatar",
                    targetUid,
                    pal
                )
                isFetchingOutfits = false
                return
            end

            if avatarHeaderLbl then
                avatarHeaderLbl.Text = string.format("Koleksi Avatar @%s (%d)", targetName, #outfits)
            end
            if avatarStatusLbl then avatarStatusLbl.Visible = false end

            for idx, outfit in ipairs(outfits) do
                local oId   = tonumber(outfit.id) or 0
                local oName = tostring(outfit.name or ("Outfit #" .. idx))
                addOutfitCardToGrid(
                    idx,
                    "rbxthumb://type=Outfit&id=" .. tostring(oId) .. "&w=150&h=150",
                    oName,
                    oId,
                    pal
                )
            end

            isFetchingOutfits = false
        end)
    end

    secAvatarReview:AddButton({
        Name = "Lihat Koleksi Avatar",
        Callback = function()
            runAvatarReview()
        end,
    })

    -- Container Hasil Koleksi Avatar + Live Player List di Server
    do
        local parentContainer = tabPlayer._raw and tabPlayer._raw.UIElements and tabPlayer._raw.UIElements.ContainerFrame
        if parentContainer then
            local pal = getAvatarTheme()
            avatarReviewHolder = Instance.new("Frame")
            avatarReviewHolder.Name = "KurooAvatarReviewHolder"
            avatarReviewHolder.Size = UDim2.new(1, 0, 0, 0)
            avatarReviewHolder.AutomaticSize = Enum.AutomaticSize.Y
            avatarReviewHolder.BackgroundTransparency = 1
            avatarReviewHolder.LayoutOrder = 997
            avatarReviewHolder.Visible = false
            avatarReviewHolder.Parent = parentContainer

            local listLay = Instance.new("UIListLayout")
            listLay.Padding = UDim.new(0, 6)
            listLay.SortOrder = Enum.SortOrder.LayoutOrder
            listLay.Parent = avatarReviewHolder

            avatarHeaderLbl = Instance.new("TextLabel")
            avatarHeaderLbl.Size = UDim2.new(1, 0, 0, 20)
            avatarHeaderLbl.BackgroundTransparency = 1
            avatarHeaderLbl.Text = "Koleksi Avatar (0)"
            avatarHeaderLbl.TextColor3 = pal.Accent
            avatarHeaderLbl.Font = Enum.Font.GothamBold
            avatarHeaderLbl.TextSize = 13
            avatarHeaderLbl.TextXAlignment = Enum.TextXAlignment.Left
            avatarHeaderLbl.LayoutOrder = 0
            avatarHeaderLbl.Parent = avatarReviewHolder

            avatarStatusLbl = Instance.new("TextLabel")
            avatarStatusLbl.Size = UDim2.new(1, 0, 0, 24)
            avatarStatusLbl.BackgroundTransparency = 1
            avatarStatusLbl.Text = ""
            avatarStatusLbl.TextColor3 = pal.SubText
            avatarStatusLbl.Font = Enum.Font.GothamMedium
            avatarStatusLbl.TextSize = 12
            avatarStatusLbl.TextXAlignment = Enum.TextXAlignment.Left
            avatarStatusLbl.Visible = false
            avatarStatusLbl.LayoutOrder = 1
            avatarStatusLbl.Parent = avatarReviewHolder

            avatarGridFrame = Instance.new("Frame")
            avatarGridFrame.Name = "OutfitGrid"
            avatarGridFrame.Size = UDim2.new(1, 0, 0, 0)
            avatarGridFrame.AutomaticSize = Enum.AutomaticSize.Y
            avatarGridFrame.BackgroundTransparency = 1
            avatarGridFrame.LayoutOrder = 2
            avatarGridFrame.Parent = avatarReviewHolder

            local gridLay = Instance.new("UIGridLayout")
            gridLay.CellSize = UDim2.new(0.32, 0, 0, 134)
            gridLay.CellPadding = UDim2.new(0.02, 0, 0, 8)
            gridLay.SortOrder = Enum.SortOrder.LayoutOrder
            gridLay.Parent = avatarGridFrame

            -- LIVE PLAYER DI SERVER (KLIK LANGSUNG LIHAT KOLEKSI AVATAR)
            liveListHolder = Instance.new("Frame")
            liveListHolder.Name = "KurooAvatarLivePlayers"
            liveListHolder.Size = UDim2.new(1, 0, 0, 0)
            liveListHolder.AutomaticSize = Enum.AutomaticSize.Y
            liveListHolder.BackgroundTransparency = 1
            liveListHolder.LayoutOrder = 999
            liveListHolder.Parent = parentContainer

            local lpLayout = Instance.new("UIListLayout")
            lpLayout.Padding = UDim.new(0, 6)
            lpLayout.SortOrder = Enum.SortOrder.LayoutOrder
            lpLayout.Parent = liveListHolder

            liveCountLbl = Instance.new("TextLabel")
            liveCountLbl.Size = UDim2.new(1, 0, 0, 22)
            liveCountLbl.BackgroundTransparency = 1
            liveCountLbl.Text = "Live Player di Map (0)"
            liveCountLbl.TextColor3 = pal.Accent
            liveCountLbl.Font = Enum.Font.GothamBold
            liveCountLbl.TextSize = 13
            liveCountLbl.TextXAlignment = Enum.TextXAlignment.Left
            liveCountLbl.LayoutOrder = 0
            liveCountLbl.Parent = liveListHolder

            liveEmptyLbl = Instance.new("TextLabel")
            liveEmptyLbl.Size = UDim2.new(1, 0, 0, 28)
            liveEmptyLbl.BackgroundTransparency = 1
            liveEmptyLbl.Text = "Tidak ada player yang cocok."
            liveEmptyLbl.TextColor3 = pal.SubText
            liveEmptyLbl.Font = Enum.Font.GothamMedium
            liveEmptyLbl.TextSize = 12
            liveEmptyLbl.Visible = false
            liveEmptyLbl.LayoutOrder = 1
            liveEmptyLbl.Parent = liveListHolder

            local currentLiveQuery = ""
            local function rebuildLivePlayers(filterText)
                local p = getAvatarTheme()
                liveCountLbl.TextColor3 = p.Accent
                liveEmptyLbl.TextColor3 = p.SubText
                currentLiveQuery = string.lower(tostring(filterText or "")):gsub("^%s+", ""):gsub("%s+$", "")

                for _, ch in ipairs(liveListHolder:GetChildren()) do
                    if ch:IsA("TextButton") and ch.Name:sub(1, 8) == "PlrCard_" then
                        ch:Destroy()
                    end
                end

                local matches = {}
                local seen = {}
                for _, plr in ipairs(Players:GetPlayers()) do
                    if not seen[plr.UserId] then
                        seen[plr.UserId] = true
                        local uLow = string.lower(plr.Name)
                        local dLow = string.lower(plr.DisplayName or "")
                        if currentLiveQuery == "" then
                            table.insert(matches, { plr = plr, rank = (plr == LocalPlayer) and 0 or 1 })
                        elseif uLow:sub(1, #currentLiveQuery) == currentLiveQuery or dLow:sub(1, #currentLiveQuery) == currentLiveQuery then
                            table.insert(matches, { plr = plr, rank = 0 })
                        elseif uLow:find(currentLiveQuery, 1, true) or dLow:find(currentLiveQuery, 1, true) then
                            table.insert(matches, { plr = plr, rank = 1 })
                        end
                    end
                end

                table.sort(matches, function(a, b)
                    if a.rank ~= b.rank then return a.rank < b.rank end
                    return string.lower(a.plr.Name) < string.lower(b.plr.Name)
                end)

                liveCountLbl.Text = "Live Player di Map (" .. tostring(#matches) .. ")"
                liveEmptyLbl.Visible = (#matches == 0)

                for idx, entry in ipairs(matches) do
                    local plr = entry.plr
                    local card = Instance.new("TextButton")
                    card.Name = "PlrCard_" .. plr.Name
                    card.Size = UDim2.new(1, 0, 0, 50)
                    card.BackgroundColor3 = p.CardBg
                    card.BackgroundTransparency = 0.08
                    card.Text = ""
                    card.AutoButtonColor = false
                    card.LayoutOrder = idx + 1
                    card.Parent = liveListHolder

                    local cCorner = Instance.new("UICorner")
                    cCorner.CornerRadius = UDim.new(0, 8)
                    cCorner.Parent = card

                    local cStroke = Instance.new("UIStroke")
                    cStroke.Color = p.Accent
                    cStroke.Thickness = 1
                    cStroke.Transparency = 0.65
                    cStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    cStroke.Parent = card

                    local av = Instance.new("ImageLabel")
                    av.Size = UDim2.fromOffset(36, 36)
                    av.Position = UDim2.new(0, 8, 0.5, -18)
                    av.BackgroundColor3 = p.TileBg
                    av.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(plr.UserId) .. "&w=100&h=100"
                    av.ScaleType = Enum.ScaleType.Crop
                    av.Parent = card
                    local avC = Instance.new("UICorner")
                    avC.CornerRadius = UDim.new(1, 0)
                    avC.Parent = av

                    local isOther = (plr ~= LocalPlayer)
                    local isHid   = isOther and isPlayerShouldBeHidden(plr) or false
                    local textPad = isOther and -190 or -124

                    local dispLbl = Instance.new("TextLabel")
                    dispLbl.Size = UDim2.new(1, textPad, 0, 18)
                    dispLbl.Position = UDim2.new(0, 52, 0, 7)
                    dispLbl.BackgroundTransparency = 1
                    dispLbl.Text = plr.DisplayName .. ((plr == LocalPlayer) and " (You)" or (isHid and " [Hidden]" or ""))
                    dispLbl.TextColor3 = isHid and p.SubText or p.Text
                    dispLbl.Font = Enum.Font.GothamBold
                    dispLbl.TextSize = 13
                    dispLbl.TextXAlignment = Enum.TextXAlignment.Left
                    dispLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    dispLbl.Parent = card

                    local userLbl = Instance.new("TextLabel")
                    userLbl.Size = UDim2.new(1, textPad, 0, 14)
                    userLbl.Position = UDim2.new(0, 52, 0, 26)
                    userLbl.BackgroundTransparency = 1
                    userLbl.Text = "@" .. plr.Name
                    userLbl.TextColor3 = p.SubText
                    userLbl.Font = Enum.Font.Gotham
                    userLbl.TextSize = 11
                    userLbl.TextXAlignment = Enum.TextXAlignment.Left
                    userLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    userLbl.Parent = card

                    if isOther then
                        local hideBtn = Instance.new("TextButton")
                        hideBtn.Name = "HideToggleBtn"
                        hideBtn.Size = UDim2.fromOffset(58, 24)
                        hideBtn.Position = UDim2.new(1, -128, 0.5, -12)
                        hideBtn.BackgroundColor3 = isHid and p.Accent or p.TileBg
                        hideBtn.Text = isHid and "Unhide" or "Hide"
                        hideBtn.TextColor3 = p.Text
                        hideBtn.Font = Enum.Font.GothamBold
                        hideBtn.TextSize = 11
                        hideBtn.AutoButtonColor = true
                        hideBtn.Parent = card
                        local hC = Instance.new("UICorner")
                        hC.CornerRadius = UDim.new(0, 6)
                        hC.Parent = hideBtn

                        hideBtn.MouseButton1Click:Connect(function()
                            toggleSinglePlayerHide(plr)
                        end)
                    end

                    local badge = Instance.new("TextButton")
                    badge.Size = UDim2.fromOffset(58, 24)
                    badge.Position = UDim2.new(1, -66, 0.5, -12)
                    badge.BackgroundColor3 = p.Accent
                    badge.Text = "Review"
                    badge.TextColor3 = p.Text
                    badge.Font = Enum.Font.GothamBold
                    badge.TextSize = 11
                    badge.AutoButtonColor = true
                    badge.Parent = card
                    local bC = Instance.new("UICorner")
                    bC.CornerRadius = UDim.new(0, 6)
                    bC.Parent = badge

                    local function triggerReview()
                        if avatarTargetInput and avatarTargetInput.Set then
                            pcall(function() avatarTargetInput:Set(plr.Name, true) end)
                        end
                        runAvatarReview(plr.Name, plr.UserId)
                    end

                    card.MouseEnter:Connect(function()
                        card.BackgroundColor3 = getAvatarTheme().CardHover
                        cStroke.Transparency = 0.1
                    end)
                    card.MouseLeave:Connect(function()
                        card.BackgroundColor3 = getAvatarTheme().CardBg
                        cStroke.Transparency = 0.65
                    end)
                    badge.MouseButton1Click:Connect(triggerReview)
                    card.MouseButton1Click:Connect(triggerReview)
                end
            end

            refreshLivePlayerCards = function()
                rebuildLivePlayers(currentLiveQuery)
            end

            task.defer(function()
                local tb = avatarTargetInput and avatarTargetInput.GetTextBox and avatarTargetInput:GetTextBox()
                if tb then
                    table.insert(livePlayerConns, tb:GetPropertyChangedSignal("Text"):Connect(function()
                        rebuildLivePlayers(tb.Text)
                    end))
                end
            end)

            table.insert(livePlayerConns, Players.PlayerAdded:Connect(function(newPlr)
                task.delay(0.4, function()
                    syncPlayerVisibility(newPlr)
                    rebuildLivePlayers(currentLiveQuery)
                end)
            end))
            table.insert(livePlayerConns, Players.PlayerRemoving:Connect(function(remPlr)
                restoreHiddenPlayer(remPlr)
                task.delay(0.2, function() rebuildLivePlayers(currentLiveQuery) end)
            end))
            rebuildLivePlayers("")

            ctx._themeListeners = ctx._themeListeners or {}
            table.insert(ctx._themeListeners, function()
                local p = getAvatarTheme()
                if avatarHeaderLbl and avatarHeaderLbl.Parent then avatarHeaderLbl.TextColor3 = p.Accent end
                if avatarStatusLbl and avatarStatusLbl.Parent then avatarStatusLbl.TextColor3 = p.SubText end
                for _, item in ipairs(avatarCards) do
                    if item.Card and item.Card.Parent then item.Card.BackgroundColor3 = p.CardBg end
                    if item.Stroke and item.Stroke.Parent then item.Stroke.Color = p.Accent end
                    if item.ImgBg and item.ImgBg.Parent then item.ImgBg.BackgroundColor3 = p.TileBg end
                    if item.NameLbl and item.NameLbl.Parent then item.NameLbl.TextColor3 = p.Text end
                end
                rebuildLivePlayers(currentLiveQuery)
            end)
        end
    end

    -- ========== SECTION TAG & SYNC DIPINDAHKAN KE TAB HOME ==========
    local syncTargetTab = ctx.homeTab or tabPlayer
    local sectionSync = syncTargetTab:AddSection({ Name = "Tag & Sync" })
    sectionSync:AddToggle({
        Name = "Tag Kepala KurooHub",
        Default = true,
        Callback = function(state)
            tagEnabled = state
            refreshAllTags()
        end,
    })

    sectionSync:AddToggle({
        Name = "Tag di Kepala Sendiri",
        Default = true,
        Callback = function(state)
            selfTagPreview = state
            refreshAllTags()
        end,
    })

    sectionSync:AddToggle({
        Name = "Sync Larping",
        Default = true,
        Callback = function(state)
            larpingSyncEnabled = state
            if not state then
                for uid, peer in pairs(sharedLarpPeers) do
                    if peer.plr and ctx.LarpingAPI and typeof(ctx.LarpingAPI.ClearRemotePlayer) == "function" then
                        pcall(ctx.LarpingAPI.ClearRemotePlayer, peer.plr)
                    end
                    sharedLarpPeers[uid] = nil
                end
            end
            task.spawn(pushLocalState, true)
        end,
    })

    -- Inisialisasi awal
    updateSyncStatusLabel()
    task.defer(function()
        resolveKurooIcon()
        refreshAllTags()
    end)

    local function fetchPremiumUsers()
        if not syncRunning or firebaseUrl == "" or not httpReq then return end
        local url = firebaseUrl .. "/kuroohub_premium.json?t=" .. tostring(os.time())
        local okReq, res = pcall(function()
            return httpReq({ Url = url, Method = "GET" })
        end)
        if not okReq or type(res) ~= "table" or type(res.Body) ~= "string" then return end
        if tonumber(res.StatusCode) and res.StatusCode >= 400 then return end

        local nextMap = {}
        if res.Body ~= "" and res.Body ~= "null" then
            local okDec, data = pcall(function() return HttpService:JSONDecode(res.Body) end)
            if okDec and type(data) == "table" then
                local nowSec = getSyncTime()
                for uidStr, entry in pairs(data) do
                    local uid = tonumber(uidStr)
                    if uid and type(entry) == "table" and entry.active == true then
                        local exp = tonumber(entry.expiresAt) or 0
                        if exp == 0 or nowSec < exp then
                            nextMap[uid] = true
                        end
                    end
                end
            end
        end

        local changed = false
        for uid in pairs(nextMap) do
            if not premiumUsers[uid] then changed = true; break end
        end
        if not changed then
            for uid in pairs(premiumUsers) do
                if not nextMap[uid] then changed = true; break end
            end
        end

        premiumUsers = nextMap
        if changed then
            refreshAllTags()
        end
    end

    -- ========== GLOBAL BROADCAST LISTENER (FIREBASE /kuroohub_broadcast.json) ==========
    local lastBroadcastId = nil
    local broadcastGui    = nil

    local function clearBroadcastBanner()
        if broadcastGui then
            pcall(function() broadcastGui:Destroy() end)
            broadcastGui = nil
        end
    end

    local function showBroadcastBanner(titleText, messageText, authorText, durationSec)
        clearBroadcastBanner()
        local dur = math.clamp(tonumber(durationSec) or 10, 4, 30)

        local sg = Instance.new("ScreenGui")
        sg.Name = "KurooHubBroadcastBanner"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 999
        local okP = pcall(function() sg.Parent = CoreGui end)
        if not okP or not sg.Parent then
            pcall(function() sg.Parent = LocalPlayer:WaitForChild("PlayerGui") end)
        end
        broadcastGui = sg

        local banner = Instance.new("Frame")
        banner.Name = "Banner"
        banner.AnchorPoint = Vector2.new(0.5, 0)
        banner.Position = UDim2.new(0.5, 0, 0, -130)
        banner.Size = UDim2.new(0, 430, 0, 0)
        banner.AutomaticSize = Enum.AutomaticSize.Y
        banner.BackgroundColor3 = Color3.fromHex("#14121A")
        banner.BackgroundTransparency = 0.06
        banner.BorderSizePixel = 0
        banner.Parent = sg

        local bCorner = Instance.new("UICorner")
        bCorner.CornerRadius = UDim.new(0, 12)
        bCorner.Parent = banner

        local bStroke = Instance.new("UIStroke")
        bStroke.Color = Color3.fromHex("#E60012")
        bStroke.Thickness = 2
        bStroke.Parent = banner

        local bGrad = Instance.new("UIGradient")
        bGrad.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(48, 14, 22)),
            ColorSequenceKeypoint.new(0.5, Color3.fromRGB(20, 18, 26)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(30, 16, 22)),
        })
        bGrad.Rotation = 18
        bGrad.Parent = banner

        local body = Instance.new("Frame")
        body.Size = UDim2.new(1, 0, 0, 0)
        body.AutomaticSize = Enum.AutomaticSize.Y
        body.BackgroundTransparency = 1
        body.Parent = banner

        local pad = Instance.new("UIPadding")
        pad.PaddingLeft = UDim.new(0, 14)
        pad.PaddingRight = UDim.new(0, 14)
        pad.PaddingTop = UDim.new(0, 10)
        pad.PaddingBottom = UDim.new(0, 14)
        pad.Parent = body

        local list = Instance.new("UIListLayout")
        list.FillDirection = Enum.FillDirection.Vertical
        list.SortOrder = Enum.SortOrder.LayoutOrder
        list.Padding = UDim.new(0, 5)
        list.Parent = body

        -- Baris header (Badge + Judul + Tombol X)
        local topRow = Instance.new("Frame")
        topRow.Size = UDim2.new(1, 0, 0, 22)
        topRow.BackgroundTransparency = 1
        topRow.LayoutOrder = 1
        topRow.Parent = body

        local badge = Instance.new("TextLabel")
        badge.AutomaticSize = Enum.AutomaticSize.X
        badge.Size = UDim2.new(0, 0, 0, 18)
        badge.Position = UDim2.new(0, 0, 0.5, 0)
        badge.AnchorPoint = Vector2.new(0, 0.5)
        badge.BackgroundColor3 = Color3.fromHex("#E60012")
        badge.Text = "BROADCAST"
        badge.TextColor3 = Color3.fromRGB(255, 255, 255)
        badge.Font = Enum.Font.GothamBlack
        badge.TextSize = 10
        badge.Parent = topRow
        Instance.new("UICorner", badge).CornerRadius = UDim.new(1, 0)
        local bp = Instance.new("UIPadding", badge)
        bp.PaddingLeft = UDim.new(0, 7)
        bp.PaddingRight = UDim.new(0, 7)

        local titleLbl = Instance.new("TextLabel")
        titleLbl.Size = UDim2.new(1, -112, 1, 0)
        titleLbl.Position = UDim2.new(0, 82, 0, 0)
        titleLbl.BackgroundTransparency = 1
        titleLbl.Text = tostring(titleText or "PENGUMUMAN KUROOHUB")
        titleLbl.TextColor3 = Color3.fromRGB(255, 216, 102)
        titleLbl.Font = Enum.Font.GothamBold
        titleLbl.TextSize = 13
        titleLbl.TextXAlignment = Enum.TextXAlignment.Left
        titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
        titleLbl.Parent = topRow

        local closeBtn = Instance.new("TextButton")
        closeBtn.Size = UDim2.fromOffset(22, 22)
        closeBtn.Position = UDim2.new(1, -22, 0, 0)
        closeBtn.BackgroundColor3 = Color3.fromRGB(45, 24, 30)
        closeBtn.Text = "X"
        closeBtn.TextColor3 = Color3.fromRGB(255, 220, 220)
        closeBtn.Font = Enum.Font.GothamBold
        closeBtn.TextSize = 11
        closeBtn.Parent = topRow
        Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

        -- Isi pesan
        local msgLbl = Instance.new("TextLabel")
        msgLbl.Size = UDim2.new(1, 0, 0, 0)
        msgLbl.AutomaticSize = Enum.AutomaticSize.Y
        msgLbl.BackgroundTransparency = 1
        msgLbl.Text = tostring(messageText or "")
        msgLbl.TextColor3 = Color3.fromRGB(245, 245, 250)
        msgLbl.Font = Enum.Font.GothamMedium
        msgLbl.TextSize = 13
        msgLbl.TextWrapped = true
        msgLbl.TextXAlignment = Enum.TextXAlignment.Left
        msgLbl.LayoutOrder = 2
        msgLbl.Parent = body

        -- Footer author
        local footLbl = Instance.new("TextLabel")
        footLbl.Size = UDim2.new(1, 0, 0, 14)
        footLbl.BackgroundTransparency = 1
        footLbl.Text = "Dari: " .. tostring(authorText or "KurooNeko (OWNER)")
        footLbl.TextColor3 = Color3.fromRGB(168, 168, 185)
        footLbl.Font = Enum.Font.Gotham
        footLbl.TextSize = 11
        footLbl.TextXAlignment = Enum.TextXAlignment.Left
        footLbl.LayoutOrder = 3
        footLbl.Parent = body

        -- Progress bar waktu tampil
        local progTrack = Instance.new("Frame")
        progTrack.Size = UDim2.new(1, -16, 0, 3)
        progTrack.Position = UDim2.new(0, 8, 1, -5)
        progTrack.BackgroundColor3 = Color3.fromRGB(45, 42, 54)
        progTrack.BorderSizePixel = 0
        progTrack.Parent = banner
        Instance.new("UICorner", progTrack).CornerRadius = UDim.new(1, 0)

        local progFill = Instance.new("Frame")
        progFill.Size = UDim2.new(1, 0, 1, 0)
        progFill.BackgroundColor3 = Color3.fromHex("#E60012")
        progFill.BorderSizePixel = 0
        progFill.Parent = progTrack
        Instance.new("UICorner", progFill).CornerRadius = UDim.new(1, 0)

        local dismissed = false
        local function dismiss()
            if dismissed then return end
            dismissed = true
            if banner and banner.Parent then
                local twOut = TweenService:Create(banner, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
                    Position = UDim2.new(0.5, 0, 0, -140),
                })
                twOut:Play()
                twOut.Completed:Connect(function()
                    if broadcastGui == sg then
                        clearBroadcastBanner()
                    elseif sg and sg.Parent then
                        pcall(function() sg:Destroy() end)
                    end
                end)
            else
                if broadcastGui == sg then clearBroadcastBanner() end
            end
        end

        closeBtn.MouseButton1Click:Connect(dismiss)

        -- Animasi masuk + progress bar
        TweenService:Create(banner, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Position = UDim2.new(0.5, 0, 0, 22),
        }):Play()

        TweenService:Create(progFill, TweenInfo.new(dur, Enum.EasingStyle.Linear), {
            Size = UDim2.new(0, 0, 1, 0),
        }):Play()

        task.delay(dur, dismiss)
        pcall(notify, tostring(titleText or "Broadcast"), tostring(messageText or ""), 5)
    end

    local function pollBroadcast()
        if not syncRunning or firebaseUrl == "" or not httpReq then return end
        local url = firebaseUrl .. "/kuroohub_broadcast.json?t=" .. tostring(os.time())
        local okReq, res = pcall(function()
            return httpReq({ Url = url, Method = "GET" })
        end)
        if not okReq or type(res) ~= "table" or type(res.Body) ~= "string" then return end
        if tonumber(res.StatusCode) and res.StatusCode >= 400 then return end
        if res.Body == "" or res.Body == "null" then return end

        local okDec, data = pcall(function() return HttpService:JSONDecode(res.Body) end)
        if not okDec or type(data) ~= "table" then return end

        local bcId = tostring(data.id or "")
        local msg = tostring(data.message or "")
        if bcId == "" or msg == "" or bcId == lastBroadcastId then return end

        local nowSec = getSyncTime()
        local exp = tonumber(data.expiresAt) or 0
        if exp > 0 and nowSec > exp then
            lastBroadcastId = bcId
            return
        end

        lastBroadcastId = bcId
        task.spawn(showBroadcastBanner, data.title, msg, data.author, data.duration)
    end

    -- Background Sync Loop (Ringan anti-frame-drop: poll tiap 8 detik, heartbeat PUT tiap 16 detik, premium tiap 24 detik)
    if firebaseUrl ~= "" and httpReq then
        task.spawn(function()
            task.wait(1.0)
            local lastHeartbeat = 0
            local lastPremPoll  = 0
            while syncRunning do
                local now = os.clock()
                if (now - lastPremPoll) >= 24 or lastPremPoll == 0 then
                    lastPremPoll = now
                    pcall(fetchPremiumUsers)
                end
                if (now - lastHeartbeat) >= 16 then
                    lastHeartbeat = now
                    pcall(pushLocalState, false)
                end
                pcall(pollRoomState)
                pcall(pollBroadcast)
                task.wait(8)
            end
        end)
    end

    window:OnUnload(function()
        syncRunning = false
        hideAllPlayers = false
        table.clear(hiddenPlayerIds)
        table.clear(unhiddenOverrides)
        for plr in pairs(hiddenCharRecords) do
            restoreHiddenPlayer(plr)
        end
        for _, c in ipairs(livePlayerConns) do
            pcall(function() c:Disconnect() end)
        end
        table.clear(livePlayerConns)
        clearBroadcastBanner()
        if removingConn then pcall(function() removingConn:Disconnect() end) end
        local toRemove = {}
        for p in pairs(activeTags) do table.insert(toRemove, p) end
        for _, p in ipairs(toRemove) do removeTag(p) end
        for _, peer in pairs(kurooPeers) do
            if peer.plr and ctx.LarpingAPI and typeof(ctx.LarpingAPI.ClearRemotePlayer) == "function" then
                pcall(ctx.LarpingAPI.ClearRemotePlayer, peer.plr)
            end
        end
        table.clear(kurooPeers)
        if tagFolder then pcall(function() tagFolder:Destroy() end) end
        task.spawn(deleteLocalState)
    end)
end
