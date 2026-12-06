return function(ctx)
    local Players          = ctx.Players
    local UserInputService = ctx.UserInputService
    local HttpService      = ctx.HttpService
    local LocalPlayer      = ctx.LocalPlayer
    local isMobile         = ctx.isMobile
    local getCamera        = ctx.getCamera
    local notify           = ctx.notify
    local window           = ctx.window

    -- ========== HELPER TELEPORT ==========
    local function teleportToCFrame(cf)
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if not root then
            notify("Teleport", "Karakter belum siap!", 2)
            return false
        end
        pcall(function()
            root.AssemblyLinearVelocity = Vector3.zero
            root.CFrame = cf
        end)
        return true
    end

    local function findPlayerByQuery(query)
        local q = string.lower(tostring(query or "")):gsub("^%s+", ""):gsub("%s+$", "")
        if q == "" then return nil end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                if string.lower(p.Name) == q or string.lower(p.DisplayName or "") == q then
                    return p
                end
            end
        end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                local u = string.lower(p.Name)
                local d = string.lower(p.DisplayName or "")
                if u:sub(1, #q) == q or d:sub(1, #q) == q then
                    return p
                end
            end
        end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                if string.find(string.lower(p.Name), q, 1, true)
                    or string.find(string.lower(p.DisplayName or ""), q, 1, true) then
                    return p
                end
            end
        end
        return nil
    end

    local function teleportToPlayer(plr)
        if not plr or not plr.Parent then
            notify("Teleport", "Player tidak ditemukan!", 2)
            return false
        end
        local tChar = plr.Character
        local tRoot = tChar and tChar:FindFirstChild("HumanoidRootPart")
        if not tRoot then
            notify("Teleport", "Karakter " .. plr.DisplayName .. " belum siap!", 2)
            return false
        end
        if teleportToCFrame(tRoot.CFrame * CFrame.new(0, 0, 3.2)) then
            notify("Teleport", "Berhasil teleport ke " .. plr.DisplayName .. "!", 2)
            return true
        end
        return false
    end

    -- ========== 1. CTRL + KLIK TELEPORT (KHUSUS PC) ==========
    local ctrlTpEnabled = false
    local ctrlTpConn = nil

    if not isMobile then
        ctrlTpConn = UserInputService.InputBegan:Connect(function(input, processed)
            if processed or not ctrlTpEnabled then return end
            if input.UserInputType == Enum.UserInputType.MouseButton1 and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
                local cam = getCamera()
                if not cam then return end
                local mouseLoc = UserInputService:GetMouseLocation()
                local ray = cam:ViewportPointToRay(mouseLoc.X, mouseLoc.Y)
                local rp = RaycastParams.new()
                rp.FilterType = Enum.RaycastFilterType.Exclude
                rp.FilterDescendantsInstances = LocalPlayer.Character and { LocalPlayer.Character } or {}
                local hit = workspace:Raycast(ray.Origin, ray.Direction * 1500, rp)
                if hit then
                    teleportToCFrame(CFrame.new(hit.Position + Vector3.new(0, 3, 0)))
                end
            end
        end)
    end

    -- ========== 2. TELEPORT POINT / WAYPOINT (PER-MAP PERSISTENT JSON) ==========
    local WP_FILE = "KurooUniversal/waypoints_" .. tostring(game.PlaceId) .. ".json"
    local waypoints = {} -- [name] = { x, y, z, rx, ry, rz }
    local selectedWaypoint = nil

    local function saveWaypoints()
        if typeof(writefile) ~= "function" then return end
        pcall(function()
            if typeof(isfolder) == "function" and typeof(makefolder) == "function" then
                if not isfolder("KurooUniversal") then makefolder("KurooUniversal") end
            end
            writefile(WP_FILE, HttpService:JSONEncode(waypoints))
        end)
    end

    local function loadWaypoints()
        if typeof(isfile) ~= "function" or typeof(readfile) ~= "function" then return end
        pcall(function()
            if not isfile(WP_FILE) then return end
            local dec = HttpService:JSONDecode(readfile(WP_FILE))
            if type(dec) == "table" then
                waypoints = dec
            end
        end)
    end

    local function getWaypointNames()
        local list = {}
        for nm in pairs(waypoints) do
            table.insert(list, nm)
        end
        table.sort(list)
        if #list == 0 then
            table.insert(list, "(Belum ada titik tersimpan)")
        end
        return list
    end

    loadWaypoints()

    -- ========== UI: TAB TELEPORT ==========
    local tabTP = window:AddTab({ Name = "Teleport", Icon = "map-pin" })

    -- Section 1: Ctrl + Klik
    local secCtrl = tabTP:AddSection({ Name = "Quick Teleport" })
    local isResettingCtrlToggle = false
    local togCtrlTp
    togCtrlTp = secCtrl:AddToggle({
        Name = "Teleport (Ctrl + Klik)",
        Desc = isMobile and "Khusus PC" or nil,
        Default = false,
        Callback = function(state)
            if isResettingCtrlToggle then return end
            if isMobile then
                if state then
                    isResettingCtrlToggle = true
                    if togCtrlTp and togCtrlTp.Set then pcall(function() togCtrlTp:Set(false) end) end
                    isResettingCtrlToggle = false
                    notify("Teleport", "Khusus PC!", 2.5)
                end
                ctrlTpEnabled = false
                return
            end
            ctrlTpEnabled = state
            notify("Teleport (Ctrl + Klik)", state and "ON" or "OFF", 2)
        end,
    })

    -- Section 2: Teleport Point (Simpan Titik)
    local secPoint = tabTP:AddSection({ Name = "Teleport Point" })
    local wpNameInput = secPoint:AddInput({
        Name = "Nama Titik",
        Placeholder = "contoh: Atap / Base",
        Default = "",
    })

    local wpDropdown
    local isRefreshingWp = false

    local function refreshWpDropdown()
        local opts = getWaypointNames()
        if wpDropdown and wpDropdown._raw and wpDropdown._raw.Refresh then
            isRefreshingWp = true
            pcall(function() wpDropdown._raw:Refresh(opts) end)
            isRefreshingWp = false
        end
    end

    secPoint:AddButton({
        Name = "Simpan Posisi",
        Callback = function()
            local char = LocalPlayer.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            if not root then
                notify("Teleport Point", "Karakter belum siap!", 2)
                return
            end
            local rawName = tostring(wpNameInput:Get() or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if rawName == "" then
                local count = 0
                for _ in pairs(waypoints) do count = count + 1 end
                rawName = "Titik " .. tostring(count + 1)
            end
            local pos = root.Position
            local rx, ry, rz = root.CFrame:ToEulerAnglesYXZ()
            waypoints[rawName] = {
                x = pos.X, y = pos.Y, z = pos.Z,
                rx = rx, ry = ry, rz = rz,
            }
            selectedWaypoint = rawName
            saveWaypoints()
            refreshWpDropdown()
            wpNameInput:Set("", true)
            notify("Teleport Point", 'Titik "' .. rawName .. '" disimpan.', 2)
        end,
    })

    wpDropdown = secPoint:AddDropdown({
        Name = "Pilih Titik",
        Options = getWaypointNames(),
        Default = nil,
        Callback = function(name)
            if isRefreshingWp then return end
            if not name or name == "(Belum ada titik tersimpan)" then return end
            local data = waypoints[name]
            if not data then return end
            selectedWaypoint = name
            local cf = CFrame.new(data.x, data.y, data.z) * CFrame.fromEulerAnglesYXZ(data.rx or 0, data.ry or 0, data.rz or 0)
            if teleportToCFrame(cf) then
                notify("Teleport Point", 'Teleport ke "' .. name .. '"', 2)
            end
        end,
    })

    secPoint:AddButton({
        Name = "Hapus Titik Terpilih",
        Callback = function()
            if not selectedWaypoint or not waypoints[selectedWaypoint] then
                notify("Teleport Point", "Pilih titik dulu.", 2)
                return
            end
            local nm = selectedWaypoint
            waypoints[nm] = nil
            selectedWaypoint = nil
            saveWaypoints()
            refreshWpDropdown()
            notify("Teleport Point", 'Titik "' .. nm .. '" dihapus.', 2)
        end,
    })

    secPoint:AddButton({
        Name = "Hapus Semua Titik",
        Callback = function()
            table.clear(waypoints)
            selectedWaypoint = nil
            saveWaypoints()
            refreshWpDropdown()
            notify("Teleport Point", "Semua titik dihapus.", 2)
        end,
    })

    -- Section 3: Teleport ke Player
    local secPlr = tabTP:AddSection({ Name = "Teleport ke Player" })
    local tpUserInput = secPlr:AddInput({
        Name = "Username",
        Placeholder = "Ketik username...",
        Callback = function(txt)
            local p = findPlayerByQuery(txt)
            if p then
                teleportToPlayer(p)
            end
        end,
    })

    secPlr:AddButton({
        Name = "Teleport",
        Callback = function()
            local p = findPlayerByQuery(tpUserInput:Get())
            if p then
                teleportToPlayer(p)
            else
                notify("Teleport", "Player tidak ditemukan.", 2)
            end
        end,
    })

    -- Live Real-Time Player Cards (Avatar + DisplayName + @username + 1-Klik TP)
    local listConns = {}
    do
        local parentContainer = tabTP and tabTP._raw and tabTP._raw.UIElements and tabTP._raw.UIElements.ContainerFrame
        if parentContainer then
            local function getTpPalette()
                if ctx.CurrentTheme == "DeathNote" then
                    return {
                        Accent = Color3.fromHex("#4F7CAC"),
                        CardBg = Color3.fromHex("#0E121B"),
                        CardHover = Color3.fromHex("#182030"),
                        AvatarBg = Color3.fromHex("#1B2434"),
                        Text = Color3.fromHex("#F8FAFC"),
                        SubText = Color3.fromHex("#94A3B8"),
                    }
                end
                return {
                    Accent = Color3.fromHex("#E60012"),
                    CardBg = Color3.fromHex("#16161B"),
                    CardHover = Color3.fromHex("#221619"),
                    AvatarBg = Color3.fromHex("#22222A"),
                    Text = Color3.fromHex("#FFFFFF"),
                    SubText = Color3.fromHex("#A8A8B3"),
                }
            end

            local listHolder = Instance.new("Frame")
            listHolder.Name = "KurooTpPlayerList"
            listHolder.Size = UDim2.new(1, 0, 0, 0)
            listHolder.AutomaticSize = Enum.AutomaticSize.Y
            listHolder.BackgroundTransparency = 1
            listHolder.LayoutOrder = 999
            listHolder.Parent = parentContainer

            local holderLayout = Instance.new("UIListLayout")
            holderLayout.Padding = UDim.new(0, 6)
            holderLayout.SortOrder = Enum.SortOrder.LayoutOrder
            holderLayout.Parent = listHolder

            local initPal = getTpPalette()

            local countLabel = Instance.new("TextLabel")
            countLabel.Name = "PlayerCountHeader"
            countLabel.Size = UDim2.new(1, 0, 0, 22)
            countLabel.BackgroundTransparency = 1
            countLabel.Text = "Live Player di Server (0)"
            countLabel.TextColor3 = initPal.Accent
            countLabel.TextSize = 13
            countLabel.Font = Enum.Font.GothamBold
            countLabel.TextXAlignment = Enum.TextXAlignment.Left
            countLabel.LayoutOrder = 0
            countLabel.Parent = listHolder

            local emptyLabel = Instance.new("TextLabel")
            emptyLabel.Name = "EmptyNotice"
            emptyLabel.Size = UDim2.new(1, 0, 0, 32)
            emptyLabel.BackgroundTransparency = 1
            emptyLabel.Text = "Tidak ada player lain yang cocok."
            emptyLabel.TextColor3 = initPal.SubText
            emptyLabel.TextSize = 13
            emptyLabel.Font = Enum.Font.GothamMedium
            emptyLabel.Visible = false
            emptyLabel.LayoutOrder = 1
            emptyLabel.Parent = listHolder

            local currentQuery = ""

            local function rebuildCards(filterText)
                local pal = getTpPalette()
                countLabel.TextColor3 = pal.Accent
                emptyLabel.TextColor3 = pal.SubText
                currentQuery = string.lower(tostring(filterText or "")):gsub("^%s+", ""):gsub("%s+$", "")

                for _, child in ipairs(listHolder:GetChildren()) do
                    if child:IsA("TextButton") and child.Name:sub(1, 8) == "PlrCard_" then
                        child:Destroy()
                    end
                end

                local matches = {}
                local seenIds = {}
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr ~= LocalPlayer and not seenIds[plr.UserId] then
                        seenIds[plr.UserId] = true
                        local uLow = string.lower(plr.Name)
                        local dLow = string.lower(plr.DisplayName or "")
                        if currentQuery == "" then
                            table.insert(matches, { plr = plr, rank = 1 })
                        elseif uLow:sub(1, #currentQuery) == currentQuery or dLow:sub(1, #currentQuery) == currentQuery then
                            table.insert(matches, { plr = plr, rank = 0 })
                        elseif uLow:find(currentQuery, 1, true) or dLow:find(currentQuery, 1, true) then
                            table.insert(matches, { plr = plr, rank = 1 })
                        end
                    end
                end

                table.sort(matches, function(a, b)
                    if a.rank ~= b.rank then return a.rank < b.rank end
                    return string.lower(a.plr.Name) < string.lower(b.plr.Name)
                end)

                countLabel.Text = "Player di Server (" .. tostring(#matches) .. ")"
                emptyLabel.Visible = (#matches == 0)

                for idx, entry in ipairs(matches) do
                    local plr = entry.plr
                    local card = Instance.new("TextButton")
                    card.Name = "PlrCard_" .. plr.Name
                    card.Size = UDim2.new(1, 0, 0, 52)
                    card.BackgroundColor3 = pal.CardBg
                    card.BackgroundTransparency = 0.08
                    card.Text = ""
                    card.AutoButtonColor = false
                    card.LayoutOrder = idx + 1
                    card.Parent = listHolder

                    local corner = Instance.new("UICorner")
                    corner.CornerRadius = UDim.new(0, 8)
                    corner.Parent = card

                    local stroke = Instance.new("UIStroke")
                    stroke.Color = pal.Accent
                    stroke.Thickness = 1
                    stroke.Transparency = 0.65
                    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    stroke.Parent = card

                    local avatar = Instance.new("ImageLabel")
                    avatar.Size = UDim2.fromOffset(36, 36)
                    avatar.Position = UDim2.new(0, 8, 0.5, -18)
                    avatar.BackgroundColor3 = pal.AvatarBg
                    avatar.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(plr.UserId) .. "&w=100&h=100"
                    avatar.ScaleType = Enum.ScaleType.Crop
                    avatar.Parent = card
                    local avC = Instance.new("UICorner")
                    avC.CornerRadius = UDim.new(1, 0)
                    avC.Parent = avatar

                    local dispLbl = Instance.new("TextLabel")
                    dispLbl.Size = UDim2.new(1, -118, 0, 18)
                    dispLbl.Position = UDim2.new(0, 52, 0, 8)
                    dispLbl.BackgroundTransparency = 1
                    dispLbl.Text = plr.DisplayName
                    dispLbl.TextColor3 = pal.Text
                    dispLbl.Font = Enum.Font.GothamBold
                    dispLbl.TextSize = 13
                    dispLbl.TextXAlignment = Enum.TextXAlignment.Left
                    dispLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    dispLbl.Parent = card

                    local userLbl = Instance.new("TextLabel")
                    userLbl.Size = UDim2.new(1, -118, 0, 14)
                    userLbl.Position = UDim2.new(0, 52, 0, 27)
                    userLbl.BackgroundTransparency = 1
                    userLbl.Text = "@" .. plr.Name
                    userLbl.TextColor3 = pal.SubText
                    userLbl.Font = Enum.Font.Gotham
                    userLbl.TextSize = 11
                    userLbl.TextXAlignment = Enum.TextXAlignment.Left
                    userLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    userLbl.Parent = card

                    local badge = Instance.new("TextLabel")
                    badge.Size = UDim2.fromOffset(52, 24)
                    badge.Position = UDim2.new(1, -60, 0.5, -12)
                    badge.BackgroundColor3 = pal.Accent
                    badge.Text = "TP"
                    badge.TextColor3 = pal.Text
                    badge.Font = Enum.Font.GothamBold
                    badge.TextSize = 11
                    badge.Parent = card
                    local bC = Instance.new("UICorner")
                    bC.CornerRadius = UDim.new(0, 6)
                    bC.Parent = badge

                    card.MouseEnter:Connect(function()
                        card.BackgroundColor3 = getTpPalette().CardHover
                        stroke.Transparency = 0.1
                    end)
                    card.MouseLeave:Connect(function()
                        card.BackgroundColor3 = getTpPalette().CardBg
                        stroke.Transparency = 0.65
                    end)
                    card.MouseButton1Click:Connect(function()
                        tpUserInput:Set(plr.Name, true)
                        teleportToPlayer(plr)
                    end)
                end
            end

            ctx._themeListeners = ctx._themeListeners or {}
            table.insert(ctx._themeListeners, function()
                rebuildCards(currentQuery)
            end)

            -- Filter real-time saat mengetik di kotak pencarian
            task.defer(function()
                local tb = tpUserInput and tpUserInput.GetTextBox and tpUserInput.GetTextBox()
                if tb then
                    table.insert(listConns, tb:GetPropertyChangedSignal("Text"):Connect(function()
                        rebuildCards(tb.Text)
                    end))
                end
            end)

            -- Lazy + Debounced update agar join/leave di server ramai 0% membebani CPU!
            local dirtyHidden = false
            local rebuildToken = 0
            local function scheduleRebuild()
                if not parentContainer.Visible then
                    dirtyHidden = true
                    return
                end
                rebuildToken = rebuildToken + 1
                local myTok = rebuildToken
                task.delay(0.65, function()
                    if rebuildToken ~= myTok then return end
                    if not parentContainer or not parentContainer.Parent then return end
                    if not parentContainer.Visible then
                        dirtyHidden = true
                        return
                    end
                    dirtyHidden = false
                    rebuildCards(currentQuery)
                end)
            end

            table.insert(listConns, parentContainer:GetPropertyChangedSignal("Visible"):Connect(function()
                if parentContainer.Visible and dirtyHidden then
                    dirtyHidden = false
                    rebuildCards(currentQuery)
                end
            end))

            table.insert(listConns, Players.PlayerAdded:Connect(scheduleRebuild))
            table.insert(listConns, Players.PlayerRemoving:Connect(scheduleRebuild))

            rebuildCards("")
        end
    end

    window:OnUnload(function()
        ctrlTpEnabled = false
        if ctrlTpConn then pcall(function() ctrlTpConn:Disconnect() end); ctrlTpConn = nil end
        for _, c in ipairs(listConns) do
            pcall(function() c:Disconnect() end)
        end
        table.clear(listConns)
    end)
end
