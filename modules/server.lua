return function(ctx)
    local Players         = ctx.Players
    local TeleportService = ctx.TeleportService
    local HttpService     = ctx.HttpService
    local LocalPlayer     = ctx.LocalPlayer
    local notify          = ctx.notify
    local window          = ctx.window

-- ========== Tab Server (Rejoin Server, Pindah Server & Friend Server) ==========
do
local serverTab = window:AddTab({ Name = "Server" })

-- Helper HTTP request lintas executor
local function fetchJsonUrl(url)
    local reqFn = (typeof(request) == "function" and request)
        or (typeof(http_request) == "function" and http_request)
        or (syn and typeof(syn.request) == "function" and syn.request)
        or (fluxus and typeof(fluxus.request) == "function" and fluxus.request)
        or (http and typeof(http.request) == "function" and http.request)
        or nil
    if reqFn then
        local okR, res = pcall(reqFn, { Url = url, Method = "GET", Headers = { ["Accept"] = "application/json" } })
        if okR and type(res) == "table" and type(res.Body) == "string" and #res.Body > 2 then
            local okD, dec = pcall(HttpService.JSONDecode, HttpService, res.Body)
            if okD and type(dec) == "table" then return dec end
        end
    end
    local okG, raw = pcall(function() return game:HttpGet(url) end)
    if okG and type(raw) == "string" and #raw > 2 then
        local okD, dec = pcall(HttpService.JSONDecode, HttpService, raw)
        if okD and type(dec) == "table" then return dec end
    end
    return nil
end

-- ========== REJOIN & PINDAH SERVER (RANDOM / SERVER SEPI) ==========
local function rejoinServer()
    notify("Server", "Rejoin ke server...", 2.5)
    pcall(function()
        TeleportService:Teleport(game.PlaceId, LocalPlayer)
    end)
end

local function doServerHop(preferLowPlayer)
    notify("Pindah Server", preferLowPlayer and "Mencari server paling sepi..." or "Mencari server lain...", 2.5)
    task.spawn(function()
        local sortOrder = preferLowPlayer and "Asc" or "Desc"
        local urls = {
            string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&limit=100", game.PlaceId, sortOrder),
            string.format("https://games.roproxy.com/v1/games/%d/servers/Public?sortOrder=%s&limit=100", game.PlaceId, sortOrder),
        }
        local data = nil
        for _, u in ipairs(urls) do
            local res = fetchJsonUrl(u)
            if res and type(res.data) == "table" and #res.data > 0 then
                data = res.data
                break
            end
        end

        if not data or #data == 0 then
            notify("Pindah Server", "Gagal mengambil daftar server publik.", 3)
            return
        end

        local candidates = {}
        for _, srv in ipairs(data) do
            local id = tostring(srv.id or "")
            local playing = tonumber(srv.playing) or 0
            local maxP = tonumber(srv.maxPlayers) or 0
            if id ~= "" and id ~= game.JobId and playing > 0 and maxP > 0 and playing < maxP then
                table.insert(candidates, { id = id, playing = playing, maxP = maxP })
            end
        end

        if #candidates == 0 then
            notify("Pindah Server", "Tidak ditemukan server lain yang tersedia.", 3)
            return
        end

        local picked
        if preferLowPlayer then
            table.sort(candidates, function(a, b) return a.playing < b.playing end)
            local topN = math.min(3, #candidates)
            picked = candidates[math.random(1, topN)]
        else
            picked = candidates[math.random(1, #candidates)]
        end

        notify("Pindah Server", string.format("Pindah ke server (%d/%d player)...", picked.playing, picked.maxP), 3)
        pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, picked.id, LocalPlayer)
        end)
    end)
end

-- Section 1: Rejoin & Pindah Server
local hopSection = serverTab:AddSection({ Name = "Server" })

hopSection:AddButton({
    Name = "Rejoin Server",
    Desc = "Masuk ulang ke game / server ini",
    Callback = function()
        rejoinServer()
    end,
})

hopSection:AddButton({
    Name = "Pindah Server (Acak)",
    Desc = "Pindah ke server publik lain secara acak",
    Callback = function()
        doServerHop(false)
    end,
})

hopSection:AddButton({
    Name = "Pindah Server (Server Sepi)",
    Desc = "Otomatis pindah ke server publik dengan jumlah player paling sedikit",
    Callback = function()
        doServerHop(true)
    end,
})

-- Section 2: Friend Server (Map Ini)
local serverSection = serverTab:AddSection({ Name = "Friend Server (Map Ini)" })
local refreshFriendServersFn = nil

serverSection:AddButton({
    Name = "Refresh Friend Servers",
    Desc = "Perbarui daftar teman yang sedang online di server lain pada map ini",
    Callback = function()
        if refreshFriendServersFn then
            refreshFriendServersFn(true)
        end
    end,
})

do
    local parentContainer = serverTab._raw and serverTab._raw.UIElements and serverTab._raw.UIElements.ContainerFrame
    if parentContainer then
        local srvHolder = Instance.new("Frame")
        srvHolder.Name = "KurooFriendServerList"
        srvHolder.Size = UDim2.new(1, 0, 0, 0)
        srvHolder.AutomaticSize = Enum.AutomaticSize.Y
        srvHolder.BackgroundTransparency = 1
        srvHolder.LayoutOrder = 999
        srvHolder.Parent = parentContainer

        local srvLayout = Instance.new("UIListLayout")
        srvLayout.Padding = UDim.new(0, 6)
        srvLayout.SortOrder = Enum.SortOrder.LayoutOrder
        srvLayout.Parent = srvHolder

        local headerLbl = Instance.new("TextLabel")
        headerLbl.Size = UDim2.new(1, 0, 0, 22)
        headerLbl.BackgroundTransparency = 1
        headerLbl.Text = "Friend di Map Ini (Memuat...)"
        headerLbl.TextColor3 = Color3.fromHex("#E60012")
        headerLbl.TextSize = 13
        headerLbl.Font = Enum.Font.GothamBold
        headerLbl.TextXAlignment = Enum.TextXAlignment.Left
        headerLbl.LayoutOrder = 0
        headerLbl.Parent = srvHolder

        local emptyLbl = Instance.new("TextLabel")
        emptyLbl.Size = UDim2.new(1, 0, 0, 36)
        emptyLbl.BackgroundTransparency = 1
        emptyLbl.Text = "Belum ada teman online di server lain pada map ini."
        emptyLbl.TextColor3 = Color3.fromHex("#A8A8B3")
        emptyLbl.TextSize = 13
        emptyLbl.Font = Enum.Font.GothamMedium
        emptyLbl.Visible = false
        emptyLbl.LayoutOrder = 1
        emptyLbl.Parent = srvHolder

        local isFetching = false

        refreshFriendServersFn = function(showNotif)
            if isFetching then return end
            isFetching = true
            headerLbl.Text = "Friend di Map Ini (Memuat...)"

            task.spawn(function()
                local ok, onlineFriends = pcall(function()
                    return LocalPlayer:GetFriendsOnline(200)
                end)

                for _, child in ipairs(srvHolder:GetChildren()) do
                    if child:IsA("Frame") and child.Name:sub(1, 8) == "SrvCard_" then
                        child:Destroy()
                    end
                end

                if not ok or type(onlineFriends) ~= "table" then
                    headerLbl.Text = "Friend di Map Ini (Gagal memuat)"
                    emptyLbl.Text = "Gagal mengambil daftar teman online. Coba klik Refresh lagi."
                    emptyLbl.Visible = true
                    isFetching = false
                    return
                end

                local sameMapFriends = {}
                local seenIds = {}
                for _, f in ipairs(onlineFriends) do
                    local uid = f.VisitorId
                    local placeId = tonumber(f.PlaceId)
                    local jobId = f.GameId
                    if f.IsOnline
                        and uid
                        and not seenIds[uid]
                        and placeId == game.PlaceId
                        and type(jobId) == "string"
                        and jobId ~= ""
                        and jobId ~= game.JobId
                    then
                        seenIds[uid] = true
                        table.insert(sameMapFriends, f)
                    end
                end

                table.sort(sameMapFriends, function(a, b)
                    return string.lower(a.DisplayName or a.UserName or "") < string.lower(b.DisplayName or b.UserName or "")
                end)

                headerLbl.Text = "Friend di Map Ini (" .. tostring(#sameMapFriends) .. ")"
                emptyLbl.Text = "Belum ada teman online di server lain pada map ini."
                emptyLbl.Visible = (#sameMapFriends == 0)

                for idx, f in ipairs(sameMapFriends) do
                    local uid = f.VisitorId
                    local uname = tostring(f.UserName or "Unknown")
                    local dname = tostring(f.DisplayName or uname)
                    local targetJobId = tostring(f.GameId)
                    local shortJob = string.sub(targetJobId, 1, 8)

                    local card = Instance.new("Frame")
                    card.Name = "SrvCard_" .. tostring(uid)
                    card.Size = UDim2.new(1, 0, 0, 56)
                    card.BackgroundColor3 = Color3.fromHex("#16161B")
                    card.BackgroundTransparency = 0.08
                    card.LayoutOrder = idx + 1
                    card.Parent = srvHolder

                    local corner = Instance.new("UICorner")
                    corner.CornerRadius = UDim.new(0, 8)
                    corner.Parent = card

                    local stroke = Instance.new("UIStroke")
                    stroke.Thickness = 1
                    stroke.Transparency = 0.55
                    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    stroke.Color = Color3.fromHex("#E60012")
                    stroke.Parent = card

                    local avatar = Instance.new("ImageLabel")
                    avatar.Size = UDim2.new(0, 40, 0, 40)
                    avatar.Position = UDim2.new(0, 8, 0.5, 0)
                    avatar.AnchorPoint = Vector2.new(0, 0.5)
                    avatar.BackgroundColor3 = Color3.fromHex("#0D0D11")
                    avatar.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(uid) .. "&w=100&h=100"
                    avatar.Parent = card

                    local avCorner = Instance.new("UICorner")
                    avCorner.CornerRadius = UDim.new(1, 0)
                    avCorner.Parent = avatar

                    local avStroke = Instance.new("UIStroke")
                    avStroke.Thickness = 1.5
                    avStroke.Color = Color3.fromHex("#E60012")
                    avStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    avStroke.Parent = avatar

                    local dispLbl = Instance.new("TextLabel")
                    dispLbl.Size = UDim2.new(1, -138, 0, 18)
                    dispLbl.Position = UDim2.new(0, 56, 0, 8)
                    dispLbl.BackgroundTransparency = 1
                    dispLbl.Text = dname
                    dispLbl.TextColor3 = Color3.fromHex("#FFFFFF")
                    dispLbl.TextSize = 14
                    dispLbl.Font = Enum.Font.GothamSemibold
                    dispLbl.TextXAlignment = Enum.TextXAlignment.Left
                    dispLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    dispLbl.Parent = card

                    local subLbl = Instance.new("TextLabel")
                    subLbl.Size = UDim2.new(1, -138, 0, 16)
                    subLbl.Position = UDim2.new(0, 56, 0, 29)
                    subLbl.BackgroundTransparency = 1
                    subLbl.Text = "@" .. uname .. "  |  #" .. shortJob
                    subLbl.TextColor3 = Color3.fromHex("#A8A8B3")
                    subLbl.TextSize = 12
                    subLbl.Font = Enum.Font.GothamMedium
                    subLbl.TextXAlignment = Enum.TextXAlignment.Left
                    subLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    subLbl.Parent = card

                    local joinBtn = Instance.new("TextButton")
                    joinBtn.Size = UDim2.new(0, 74, 0, 30)
                    joinBtn.Position = UDim2.new(1, -10, 0.5, 0)
                    joinBtn.AnchorPoint = Vector2.new(1, 0.5)
                    joinBtn.BackgroundColor3 = Color3.fromHex("#E60012")
                    joinBtn.Text = "Join"
                    joinBtn.TextColor3 = Color3.fromHex("#FFFFFF")
                    joinBtn.TextSize = 12
                    joinBtn.Font = Enum.Font.GothamBold
                    joinBtn.AutoButtonColor = false
                    joinBtn.Parent = card

                    local jCorner = Instance.new("UICorner")
                    jCorner.CornerRadius = UDim.new(0, 6)
                    jCorner.Parent = joinBtn

                    joinBtn.MouseEnter:Connect(function()
                        joinBtn.BackgroundColor3 = Color3.fromHex("#FF1E2D")
                    end)
                    joinBtn.MouseLeave:Connect(function()
                        joinBtn.BackgroundColor3 = Color3.fromHex("#E60012")
                    end)
                    joinBtn.MouseButton1Click:Connect(function()
                        notify("Server", "Masuk ke server " .. dname .. "...", 2.5)
                        pcall(function()
                            TeleportService:TeleportToPlaceInstance(game.PlaceId, targetJobId, LocalPlayer)
                        end)
                    end)
                end

                if showNotif then
                    notify("Server", "Ditemukan " .. tostring(#sameMapFriends) .. " teman di server lain.", 2)
                end
                isFetching = false
            end)
        end

        refreshFriendServersFn(false)
    end
end
end
end
