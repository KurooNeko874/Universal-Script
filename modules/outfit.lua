return function(ctx)
    local Players     = ctx.Players
    local RunService  = ctx.RunService
    local LocalPlayer = ctx.LocalPlayer
    local notify      = ctx.notify
    local window      = ctx.window

    -- Folder terpisah di workspace (JANGAN taruh Humanoid ke-2 di dalam Character agar ZERO LAG!)
    local morphFolder = workspace:FindFirstChild("KurooOutfitMorphs")
    if not morphFolder then
        morphFolder = Instance.new("Folder")
        morphFolder.Name = "KurooOutfitMorphs"
        morphFolder.Parent = workspace
    end

    -- ========== ZERO-LAG EXACT-PROPORTION FULL-BODY MORPH ENGINE ==========
    local activeMorphs  = {} -- [Character] = { model = Model, hrp = BasePart, targetHrp = BasePart, motorPairs = { {src, dst} }, hipOffset = number, hiddenParts = {}, hiddenDecals = {} }
    local morphStepConn = nil

    local function ensureMorphLoop()
        if morphStepConn then return end
        morphStepConn = RunService.Stepped:Connect(function()
            local anyActive = false
            for targetChar, rec in pairs(activeMorphs) do
                if not targetChar or not targetChar.Parent or not rec.model or not rec.model.Parent
                    or not rec.targetHrp or not rec.targetHrp.Parent or not rec.hrp or not rec.hrp.Parent then
                    if rec.model then pcall(function() rec.model:Destroy() end) end
                    activeMorphs[targetChar] = nil
                else
                    anyActive = true
                    -- Wajib paksa CanCollide = false setiap Stepped karena Humanoid Roblox otomatis menyalakan collision Head/Torso (penyebab fling!)
                    local cParts = rec.collideParts
                    for i = 1, #cParts do
                        local cp = cParts[i]
                        if cp and cp.CanCollide then
                            cp.CanCollide = false
                        end
                    end
                    -- Kunci posisi root morph persis di posisi karakter asli (sesuaikan tinggi kaki/HipHeight)
                    rec.hrp.CFrame = rec.targetHrp.CFrame * CFrame.new(0, rec.hipOffset, 0)
                    -- Salin seluruh animasi (Motor6D.Transform) 1:1 ke kerangka asli morph (0% tangan/badan meleset!)
                    local pairsList = rec.motorPairs
                    for i = 1, #pairsList do
                        local p = pairsList[i]
                        if p[1] and p[2] then
                            p[2].Transform = p[1].Transform
                        end
                    end
                end
            end
            if not anyActive and morphStepConn then
                morphStepConn:Disconnect()
                morphStepConn = nil
            end
        end)
    end

    local function restoreCharacterOutfit(char)
        if not char then return end
        local rec = activeMorphs[char]
        if rec then
            if rec.model then pcall(function() rec.model:Destroy() end) end
            for _, item in ipairs(rec.hiddenParts) do
                if item.part and item.part.Parent then
                    pcall(function() item.part.Transparency = item.trans end)
                end
            end
            for _, item in ipairs(rec.hiddenDecals) do
                if item.decal and item.decal.Parent then
                    pcall(function() item.decal.Transparency = item.trans end)
                end
            end
            activeMorphs[char] = nil
        end
    end

    local function applyOutfitToCharacter(targetChar, sourceUserId)
        if not targetChar or not targetChar.Parent or not sourceUserId then return false end
        local targetHrp = targetChar:FindFirstChild("HumanoidRootPart")
        local targetHum = targetChar:FindFirstChildOfClass("Humanoid")
        if not targetHrp or not targetHum then return false end

        restoreCharacterOutfit(targetChar)

        -- Muat model avatar utuh & terisolasi dari Roblox (Badan, Kepala, Rambut, Baju, Acc, Layered Clothing 100% presisi!)
        local okMorph, morph = pcall(function()
            return Players:CreateHumanoidModelFromUserId(sourceUserId)
        end)
        if not okMorph or not morph then return false end

        local morphHrp = morph:FindFirstChild("HumanoidRootPart")
        local morphHum = morph:FindFirstChildOfClass("Humanoid")
        if not morphHrp or not morphHum then
            pcall(function() morph:Destroy() end)
            return false
        end

        morph.Name = "Morph_" .. tostring(targetChar.Name)

        -- Matikan semua script & fisika pada morph agar 0% lag & 0% fling
        local collideParts = {}
        for _, d in ipairs(morph:GetDescendants()) do
            if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("TouchTransmitter") or d:IsA("Sound") then
                pcall(function() d:Destroy() end)
            elseif d:IsA("BasePart") then
                d.CanCollide = false
                d.CanTouch = false
                d.CanQuery = false
                d.Massless = true
                d.Anchored = (d == morphHrp)
                table.insert(collideParts, d)
            end
        end
        morphHrp.Transparency = 1

        pcall(function()
            morphHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
            morphHum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
            morphHum.PlatformStand = true
            morphHum.EvaluateStateMachine = false
        end)

        morph.Parent = morphFolder

        -- Sembunyikan visual karakter asli (tetap jaga kerangka, hitbox & animasi asli berjalan mulus!)
        local hiddenParts = {}
        local hiddenDecals = {}
        for _, desc in ipairs(targetChar:GetDescendants()) do
            if desc:IsA("BasePart") and desc.Name ~= "HumanoidRootPart" then
                table.insert(hiddenParts, { part = desc, trans = desc.Transparency })
                pcall(function() desc.Transparency = 1 end)
            elseif desc:IsA("Decal") or desc:IsA("Texture") then
                table.insert(hiddenDecals, { decal = desc, trans = desc.Transparency })
                pcall(function() desc.Transparency = 1 end)
            end
        end

        -- Petakan Motor6D karakter asli -> Motor6D morph berdasarkan nama joint (Waist, Neck, LeftShoulder, RightShoulder, dll)
        local srcMotors = {}
        for _, d in ipairs(targetChar:GetDescendants()) do
            if d:IsA("Motor6D") then
                srcMotors[d.Name] = d
            end
        end

        local motorPairs = {}
        for _, d in ipairs(morph:GetDescendants()) do
            if d:IsA("Motor6D") and srcMotors[d.Name] then
                table.insert(motorPairs, { srcMotors[d.Name], d })
            end
        end

        -- Hitung selisih HipHeight agar kaki morph menapak pas di tanah!
        local hipOffset = (morphHum.HipHeight - targetHum.HipHeight)
        morphHrp.CFrame = targetHrp.CFrame * CFrame.new(0, hipOffset, 0)

        activeMorphs[targetChar] = {
            model        = morph,
            hrp          = morphHrp,
            targetHrp    = targetHrp,
            motorPairs   = motorPairs,
            collideParts = collideParts,
            hipOffset    = hipOffset,
            hiddenParts  = hiddenParts,
            hiddenDecals = hiddenDecals,
        }

        ensureMorphLoop()
        return true
    end

    -- ========== STATE COPY AVATAR & KUROOHUB SYNC API ==========
    local localCopiedUid = nil
    local remoteOutfitState = {} -- [Player] = { uid = number, charConn = RBXScriptConnection }

    local function pushOutfitSync()
        if ctx.KurooSync and typeof(ctx.KurooSync.PushNow) == "function" then
            ctx.KurooSync.PushNow()
        end
    end

    local charAddedConn = LocalPlayer.CharacterAdded:Connect(function(newChar)
        if localCopiedUid then
            newChar:WaitForChild("HumanoidRootPart", 10)
            task.wait(0.6)
            if localCopiedUid then
                task.spawn(applyOutfitToCharacter, newChar, localCopiedUid)
            end
        end
    end)

    ctx.OutfitAPI = {
        GetLocalOutfitUid = function()
            return localCopiedUid
        end,
        ApplyRemoteOutfit = function(plr, outfitUid)
            if not plr or plr == LocalPlayer or not plr.Parent then return end
            local uidNum = tonumber(outfitUid)
            local rec = remoteOutfitState[plr]
            if not uidNum or uidNum <= 0 then
                if rec then
                    if rec.charConn then pcall(function() rec.charConn:Disconnect() end) end
                    if plr.Character then pcall(restoreCharacterOutfit, plr.Character) end
                    remoteOutfitState[plr] = nil
                end
                return
            end
            if rec and rec.uid == uidNum then return end
            if not rec then
                rec = { uid = uidNum, charConn = nil }
                remoteOutfitState[plr] = rec
                rec.charConn = plr.CharacterAdded:Connect(function(newChar)
                    newChar:WaitForChild("HumanoidRootPart", 10)
                    task.wait(0.6)
                    if remoteOutfitState[plr] and remoteOutfitState[plr].uid then
                        task.spawn(applyOutfitToCharacter, newChar, remoteOutfitState[plr].uid)
                    end
                end)
            else
                rec.uid = uidNum
            end
            if plr.Character then
                task.spawn(applyOutfitToCharacter, plr.Character, uidNum)
            end
        end,
        ClearRemoteOutfit = function(plr)
            if not plr then return end
            local rec = remoteOutfitState[plr]
            if not rec then return end
            if rec.charConn then pcall(function() rec.charConn:Disconnect() end) end
            if plr.Character then pcall(restoreCharacterOutfit, plr.Character) end
            remoteOutfitState[plr] = nil
        end,
    }

    -- ========== UI: TAB OUTFIT (ATAS: COPY AVATAR & PREVIEW | BAWAH: LIVE PLAYER LIST) ==========
    local tabOutfit = window:AddTab({ Name = "Outfit", Icon = "shirt" })

    local inspectedUid    = LocalPlayer.UserId
    local inspectedName   = LocalPlayer.Name
    local inspectedDisp   = LocalPlayer.DisplayName
    local updatePreviewFn = nil

    local secCopy = tabOutfit:AddSection({ Name = "Copy Full Avatar (Sync Sesama User KurooHub)" })

    local targetInput = secCopy:AddInput({
        Name = "Cari Player / Ketik Username atau UserId",
        Placeholder = "Ketik untuk filter live player di bawah (atau Enter utk user luar server)...",
        Callback = function(txt)
            local q = tostring(txt or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if q == "" then return end
            task.spawn(function()
                local uid = tonumber(q)
                local uname, disp = q, q
                if uid then
                    local okN, resN = pcall(Players.GetNameFromUserIdAsync, Players, uid)
                    if okN and resN then uname = resN; disp = resN end
                else
                    for _, p in ipairs(Players:GetPlayers()) do
                        if string.lower(p.Name) == string.lower(q) or string.lower(p.DisplayName) == string.lower(q) then
                            uid = p.UserId; uname = p.Name; disp = p.DisplayName
                            break
                        end
                    end
                    if not uid then
                        local okU, resU = pcall(Players.GetUserIdFromNameAsync, Players, q)
                        if okU and resU then uid = resU end
                    end
                end
                if uid and uid > 0 then
                    inspectedUid = uid; inspectedName = uname; inspectedDisp = disp
                    if updatePreviewFn then updatePreviewFn() end
                else
                    notify("Outfit", "Username / UserId tidak ditemukan!", 2.5)
                end
            end)
        end,
    })

    local function doCopyTargetAvatar()
        if not inspectedUid then return end
        local myChar = LocalPlayer.Character
        if not myChar then notify("Outfit", "Karakter belum siap!", 2); return end
        localCopiedUid = inspectedUid
        notify("Outfit", "Menyalin Full Avatar " .. tostring(inspectedDisp) .. "...", 2)
        task.spawn(function()
            local ok = applyOutfitToCharacter(myChar, localCopiedUid)
            if ok then
                pushOutfitSync()
                notify("Outfit", "Full Avatar " .. tostring(inspectedDisp) .. " aktif & tersinkron!", 2.5)
            else
                notify("Outfit", "Gagal memuat avatar target.", 2.5)
            end
        end)
    end

    secCopy:AddButton({
        Name = "Copy Full Avatar Target",
        Desc = "Salin seluruh badan, kepala, rambut, baju & aksesoris target (proporsi 100% pas & tersinkron)",
        Callback = doCopyTargetAvatar,
    })

    secCopy:AddButton({
        Name = "Reset Avatar ke Asli",
        Desc = "Kembalikan avatarmu ke tampilan asli",
        Callback = function()
            localCopiedUid = nil
            if LocalPlayer.Character then
                restoreCharacterOutfit(LocalPlayer.Character)
            end
            pushOutfitSync()
            notify("Outfit", "Avatar dikembalikan ke asli!", 2)
        end,
    })

    -- Preview Card + Live Real-Time Player List (seperti Tab Spectate & Sync!)
    local listConns = {}
    do
        local parentContainer = tabOutfit._raw and tabOutfit._raw.UIElements and tabOutfit._raw.UIElements.ContainerFrame
        if parentContainer then
            -- 1. Kartu Preview Full-Body (di atas daftar player)
            local previewCard = Instance.new("Frame")
            previewCard.Name = "FullBodyCard"
            previewCard.Size = UDim2.new(1, 0, 0, 152)
            previewCard.BackgroundColor3 = Color3.fromHex("#131318")
            previewCard.BackgroundTransparency = 0.06
            previewCard.LayoutOrder = 998
            previewCard.Parent = parentContainer
            local pcC = Instance.new("UICorner"); pcC.CornerRadius = UDim.new(0, 10); pcC.Parent = previewCard
            local pcS = Instance.new("UIStroke"); pcS.Color = Color3.fromHex("#E60012"); pcS.Thickness = 1.4; pcS.Transparency = 0.25; pcS.Parent = previewCard

            local fullImg = Instance.new("ImageLabel")
            fullImg.Name = "FullBodyAvatar"
            fullImg.Size = UDim2.fromOffset(112, 134)
            fullImg.Position = UDim2.new(0, 9, 0.5, -67)
            fullImg.BackgroundColor3 = Color3.fromHex("#09090B")
            fullImg.ScaleType = Enum.ScaleType.Fit
            fullImg.Image = "rbxthumb://type=Avatar&id=" .. tostring(LocalPlayer.UserId) .. "&w=420&h=420"
            fullImg.Parent = previewCard
            local fiC = Instance.new("UICorner"); fiC.CornerRadius = UDim.new(0, 8); fiC.Parent = fullImg
            local fiS = Instance.new("UIStroke"); fiS.Color = Color3.fromHex("#E60012"); fiS.Thickness = 1; fiS.Transparency = 0.5; fiS.Parent = fullImg

            local nameLbl = Instance.new("TextLabel")
            nameLbl.Size = UDim2.new(1, -140, 0, 20)
            nameLbl.Position = UDim2.new(0, 130, 0, 14)
            nameLbl.BackgroundTransparency = 1
            nameLbl.Font = Enum.Font.GothamBold
            nameLbl.TextSize = 14
            nameLbl.TextColor3 = Color3.fromHex("#FFFFFF")
            nameLbl.TextXAlignment = Enum.TextXAlignment.Left
            nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
            nameLbl.Text = LocalPlayer.DisplayName
            nameLbl.Parent = previewCard

            local userLbl = Instance.new("TextLabel")
            userLbl.Size = UDim2.new(1, -140, 0, 16)
            userLbl.Position = UDim2.new(0, 130, 0, 36)
            userLbl.BackgroundTransparency = 1
            userLbl.Font = Enum.Font.GothamMedium
            userLbl.TextSize = 11
            userLbl.TextColor3 = Color3.fromHex("#A8A8B3")
            userLbl.TextXAlignment = Enum.TextXAlignment.Left
            userLbl.Text = "@" .. LocalPlayer.Name .. "  |  ID: " .. tostring(LocalPlayer.UserId)
            userLbl.Parent = previewCard

            local infoLbl = Instance.new("TextLabel")
            infoLbl.Size = UDim2.new(1, -140, 0, 38)
            infoLbl.Position = UDim2.new(0, 130, 0, 58)
            infoLbl.BackgroundTransparency = 1
            infoLbl.Font = Enum.Font.Gotham
            infoLbl.TextSize = 11
            infoLbl.TextColor3 = Color3.fromHex("#D4D4DC")
            infoLbl.TextXAlignment = Enum.TextXAlignment.Left
            infoLbl.TextYAlignment = Enum.TextYAlignment.Top
            infoLbl.TextWrapped = true
            infoLbl.Text = "Pilih player di daftar bawah lalu klik Copy Full Avatar!"
            infoLbl.Parent = previewCard

            local quickCopyBtn = Instance.new("TextButton")
            quickCopyBtn.Size = UDim2.new(1, -140, 0, 30)
            quickCopyBtn.Position = UDim2.new(0, 130, 1, -40)
            quickCopyBtn.BackgroundColor3 = Color3.fromHex("#E60012")
            quickCopyBtn.AutoButtonColor = false
            quickCopyBtn.Font = Enum.Font.GothamBold
            quickCopyBtn.TextSize = 12
            quickCopyBtn.TextColor3 = Color3.fromHex("#FFFFFF")
            quickCopyBtn.Text = "Copy Full Avatar Ini"
            quickCopyBtn.Parent = previewCard
            local qcC = Instance.new("UICorner"); qcC.CornerRadius = UDim.new(0, 7); qcC.Parent = quickCopyBtn
            quickCopyBtn.MouseButton1Click:Connect(doCopyTargetAvatar)

            updatePreviewFn = function()
                fullImg.Image = "rbxthumb://type=Avatar&id=" .. tostring(inspectedUid) .. "&w=420&h=420"
                nameLbl.Text = tostring(inspectedDisp)
                userLbl.Text = "@" .. tostring(inspectedName) .. "  |  ID: " .. tostring(inspectedUid)
            end

            -- 2. Daftar Live Player Real-Time (gaya Spectate & Sync!)
            local listHolder = Instance.new("Frame")
            listHolder.Name = "KurooOutfitPlayerList"
            listHolder.Size = UDim2.new(1, 0, 0, 0)
            listHolder.AutomaticSize = Enum.AutomaticSize.Y
            listHolder.BackgroundTransparency = 1
            listHolder.LayoutOrder = 999
            listHolder.Parent = parentContainer

            local holderLayout = Instance.new("UIListLayout")
            holderLayout.Padding = UDim.new(0, 6)
            holderLayout.SortOrder = Enum.SortOrder.LayoutOrder
            holderLayout.Parent = listHolder

            local countLabel = Instance.new("TextLabel")
            countLabel.Name = "PlayerCountHeader"
            countLabel.Size = UDim2.new(1, 0, 0, 22)
            countLabel.BackgroundTransparency = 1
            countLabel.Text = "Live Player di Server (0) — Klik untuk Pilih"
            countLabel.TextColor3 = Color3.fromHex("#E60012")
            countLabel.TextSize = 13
            countLabel.Font = Enum.Font.GothamBold
            countLabel.TextXAlignment = Enum.TextXAlignment.Left
            countLabel.LayoutOrder = 0
            countLabel.Parent = listHolder

            local emptyLabel = Instance.new("TextLabel")
            emptyLabel.Name = "EmptyNotice"
            emptyLabel.Size = UDim2.new(1, 0, 0, 30)
            emptyLabel.BackgroundTransparency = 1
            emptyLabel.Text = "Tidak ada player lain yang cocok."
            emptyLabel.TextColor3 = Color3.fromHex("#A8A8B3")
            emptyLabel.TextSize = 12
            emptyLabel.Font = Enum.Font.GothamMedium
            emptyLabel.Visible = false
            emptyLabel.LayoutOrder = 1
            emptyLabel.Parent = listHolder

            local currentQuery = ""
            local cardRefs = {}

            local function updateHighlights()
                for uid, info in pairs(cardRefs) do
                    local isSel = (uid == inspectedUid)
                    if info.Stroke then
                        info.Stroke.Thickness = isSel and 2 or 1
                        info.Stroke.Transparency = isSel and 0 or 0.65
                    end
                    if info.Badge then
                        info.Badge.BackgroundColor3 = isSel and Color3.fromHex("#E60012") or Color3.fromHex("#24242E")
                        info.Badge.Text = isSel and "Dipilih" or "Pilih"
                    end
                end
            end

            local function rebuildCards(filterText)
                currentQuery = string.lower(tostring(filterText or "")):gsub("^%s+", ""):gsub("%s+$", "")

                for _, child in ipairs(listHolder:GetChildren()) do
                    if child:IsA("TextButton") and child.Name:sub(1, 8) == "PlrCard_" then
                        child:Destroy()
                    end
                end
                table.clear(cardRefs)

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

                countLabel.Text = "Live Player di Server (" .. tostring(#matches) .. ") — Klik untuk Pilih"
                emptyLabel.Visible = (#matches == 0)

                for idx, entry in ipairs(matches) do
                    local plr = entry.plr
                    local card = Instance.new("TextButton")
                    card.Name = "PlrCard_" .. plr.Name
                    card.Size = UDim2.new(1, 0, 0, 52)
                    card.BackgroundColor3 = Color3.fromHex("#16161B")
                    card.BackgroundTransparency = 0.08
                    card.Text = ""
                    card.AutoButtonColor = false
                    card.LayoutOrder = idx + 1
                    card.Parent = listHolder

                    local corner = Instance.new("UICorner")
                    corner.CornerRadius = UDim.new(0, 8)
                    corner.Parent = card

                    local stroke = Instance.new("UIStroke")
                    stroke.Color = Color3.fromHex("#E60012")
                    stroke.Thickness = 1
                    stroke.Transparency = 0.65
                    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    stroke.Parent = card

                    local avatar = Instance.new("ImageLabel")
                    avatar.Size = UDim2.fromOffset(36, 36)
                    avatar.Position = UDim2.new(0, 8, 0.5, -18)
                    avatar.BackgroundColor3 = Color3.fromHex("#22222A")
                    avatar.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(plr.UserId) .. "&w=100&h=100"
                    avatar.ScaleType = Enum.ScaleType.Crop
                    avatar.Parent = card
                    local avC = Instance.new("UICorner"); avC.CornerRadius = UDim.new(1, 0); avC.Parent = avatar

                    local dispLbl = Instance.new("TextLabel")
                    dispLbl.Size = UDim2.new(1, -124, 0, 18)
                    dispLbl.Position = UDim2.new(0, 52, 0, 8)
                    dispLbl.BackgroundTransparency = 1
                    dispLbl.Text = plr.DisplayName
                    dispLbl.TextColor3 = Color3.fromHex("#FFFFFF")
                    dispLbl.Font = Enum.Font.GothamBold
                    dispLbl.TextSize = 13
                    dispLbl.TextXAlignment = Enum.TextXAlignment.Left
                    dispLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    dispLbl.Parent = card

                    local uLbl = Instance.new("TextLabel")
                    uLbl.Size = UDim2.new(1, -124, 0, 14)
                    uLbl.Position = UDim2.new(0, 52, 0, 27)
                    uLbl.BackgroundTransparency = 1
                    uLbl.Text = "@" .. plr.Name
                    uLbl.TextColor3 = Color3.fromHex("#A8A8B3")
                    uLbl.Font = Enum.Font.Gotham
                    uLbl.TextSize = 11
                    uLbl.TextXAlignment = Enum.TextXAlignment.Left
                    uLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    uLbl.Parent = card

                    local badge = Instance.new("TextLabel")
                    badge.Size = UDim2.fromOffset(58, 24)
                    badge.Position = UDim2.new(1, -66, 0.5, -12)
                    badge.BackgroundColor3 = Color3.fromHex("#24242E")
                    badge.Text = "Pilih"
                    badge.TextColor3 = Color3.fromHex("#FFFFFF")
                    badge.Font = Enum.Font.GothamBold
                    badge.TextSize = 11
                    badge.Parent = card
                    local bC = Instance.new("UICorner"); bC.CornerRadius = UDim.new(0, 6); bC.Parent = badge

                    cardRefs[plr.UserId] = { Stroke = stroke, Badge = badge }

                    card.MouseButton1Click:Connect(function()
                        inspectedUid = plr.UserId
                        inspectedName = plr.Name
                        inspectedDisp = plr.DisplayName
                        targetInput:Set(plr.Name, true)
                        updatePreviewFn()
                        updateHighlights()
                    end)
                end
                updateHighlights()
            end

            -- Filter real-time saat mengetik di kotak pencarian
            task.defer(function()
                local tb = targetInput and targetInput.GetTextBox and targetInput.GetTextBox()
                if tb then
                    table.insert(listConns, tb:GetPropertyChangedSignal("Text"):Connect(function()
                        rebuildCards(tb.Text)
                    end))
                end
            end)

            table.insert(listConns, Players.PlayerAdded:Connect(function()
                task.wait(0.3); rebuildCards(currentQuery)
            end))
            table.insert(listConns, Players.PlayerRemoving:Connect(function(p)
                if ctx.OutfitAPI then ctx.OutfitAPI.ClearRemoteOutfit(p) end
                task.wait(0.1); rebuildCards(currentQuery)
            end))

            updatePreviewFn()
            rebuildCards("")
        end
    end

    window:OnUnload(function()
        localCopiedUid = nil
        if morphStepConn then pcall(function() morphStepConn:Disconnect() end); morphStepConn = nil end
        if charAddedConn then pcall(function() charAddedConn:Disconnect() end) end
        for _, c in ipairs(listConns) do pcall(function() c:Disconnect() end) end
        table.clear(listConns)
        for char in pairs(activeMorphs) do pcall(restoreCharacterOutfit, char) end
        for plr in pairs(remoteOutfitState) do
            if ctx.OutfitAPI then pcall(ctx.OutfitAPI.ClearRemoteOutfit, plr) end
        end
        if morphFolder and morphFolder.Parent then pcall(function() morphFolder:Destroy() end) end
    end)
end
