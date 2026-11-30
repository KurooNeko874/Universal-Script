return function(ctx)
    local Players     = ctx.Players
    local LocalPlayer = ctx.LocalPlayer
    local notify      = ctx.notify
    local window      = ctx.window

    -- ========== FULL-BODY AVATAR MORPH ENGINE (BADAN + BAJU + ACC + HEAD + LAYERED) ==========
    local origSnapshots = {} -- [Character] = { hiddenParts = { {part, trans} }, hiddenDecals = { {decal, trans} } }

    local function restoreCharacterOutfit(char)
        if not char or not char.Parent then return end
        for _, child in ipairs(char:GetChildren()) do
            if child:GetAttribute("KurooCopiedOutfit") == true then
                pcall(function() child:Destroy() end)
            end
        end
        local snap = origSnapshots[char]
        if not snap then return end

        for _, rec in ipairs(snap.hiddenParts) do
            if rec.part and rec.part.Parent then
                pcall(function() rec.part.Transparency = rec.trans end)
            end
        end
        for _, rec in ipairs(snap.hiddenDecals) do
            if rec.decal and rec.decal.Parent then
                pcall(function() rec.decal.Transparency = rec.trans end)
            end
        end
        origSnapshots[char] = nil
    end

    local function snapshotAndHideOriginal(char)
        if origSnapshots[char] then return origSnapshots[char] end
        local snap = { hiddenParts = {}, hiddenDecals = {} }

        for _, desc in ipairs(char:GetDescendants()) do
            if desc:IsA("BasePart") and desc.Name ~= "HumanoidRootPart" then
                table.insert(snap.hiddenParts, { part = desc, trans = desc.Transparency })
                pcall(function() desc.Transparency = 1 end)
            elseif desc:IsA("Decal") or desc:IsA("Texture") then
                table.insert(snap.hiddenDecals, { decal = desc, trans = desc.Transparency })
                pcall(function() desc.Transparency = 1 end)
            end
        end

        origSnapshots[char] = snap
        return snap
    end

    local R15_LIMBS = {
        "Head",
        "UpperTorso", "LowerTorso",
        "LeftUpperArm", "LeftLowerArm", "LeftHand",
        "RightUpperArm", "RightLowerArm", "RightHand",
        "LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
        "RightUpperLeg", "RightLowerLeg", "RightFoot",
    }

    local R6_TO_R15_MAP = {
        Head        = "Head",
        Torso       = "UpperTorso",
        ["Left Arm"]  = "LeftUpperArm",
        ["Right Arm"] = "RightUpperArm",
        ["Left Leg"]  = "LeftUpperLeg",
        ["Right Leg"] = "RightUpperLeg",
    }

    local function applyOutfitToCharacter(targetChar, sourceUserId)
        if not targetChar or not targetChar.Parent or not sourceUserId then return false end
        restoreCharacterOutfit(targetChar)

        -- Buat model avatar LENGKAP 100% terisolasi dari Roblox (Badan + Dynamic Head + Rambut + Acc + Baju + Layered Clothing!)
        local okMorph, morph = pcall(function()
            return Players:CreateHumanoidModelFromUserId(sourceUserId)
        end)
        if not okMorph or not morph then
            return false
        end

        -- Sembunyikan badan & aksesoris asli targetChar (tetap jaga kerangka Motor6D & Animasi asli!)
        snapshotAndHideOriginal(targetChar)

        local container = Instance.new("Model")
        container.Name = "KurooMorphAvatar"
        container:SetAttribute("KurooCopiedOutfit", true)

        -- Pindahkan Shirt, Pants, ShirtGraphic & BodyColors ke dalam container morph agar langsung mewarnai badan morph!
        for _, child in ipairs(morph:GetChildren()) do
            if child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") or child:IsA("BodyColors") or child:IsA("CharacterMesh") then
                child.Parent = container
            end
        end

        -- Tambahkan Humanoid non-fisik di container? Tidak perlu — Shirt/Pants di Roblox butuh Humanoid di Model!
        -- Jadi kita pasang Shirt/Pants/BodyColors langsung ke container yang punya Humanoid dummy (atau langsung ke targetChar).
        local morphHum = morph:FindFirstChildOfClass("Humanoid")
        if morphHum then
            morphHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
            morphHum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
            morphHum.PlatformStand = true
            morphHum.EvaluateStateMachine = false
            morphHum.Parent = container
        end

        container.Parent = targetChar

        -- Peta limb morph yang sudah di-weld agar aksesoris bisa menempel tepat di posisi badan morph!
        local weldedLimbs = {} -- [limbName] = clonedLimbPart

        local function attachLimb(realLimb, morphLimb)
            if not realLimb or not morphLimb or not morphLimb:IsA("BasePart") then return end
            -- Hapus semua joint/script lama di limb morph
            for _, d in ipairs(morphLimb:GetDescendants()) do
                if d:IsA("JointInstance") or d:IsA("Constraint") or d:IsA("Script") or d:IsA("LocalScript") or d:IsA("TouchTransmitter") then
                    pcall(function() d:Destroy() end)
                end
            end
            morphLimb.Anchored = false
            morphLimb.CanCollide = false
            morphLimb.CanTouch = false
            morphLimb.CanQuery = false
            morphLimb.Massless = true
            morphLimb.CFrame = realLimb.CFrame
            morphLimb.Parent = container

            local wc = Instance.new("WeldConstraint")
            wc.Name = "KurooMorphWeld"
            wc.Part0 = realLimb
            wc.Part1 = morphLimb
            wc.Parent = morphLimb

            weldedLimbs[morphLimb.Name] = morphLimb
        end

        -- Cek apakah targetChar R15 atau R6
        local isR15 = targetChar:FindFirstChild("UpperTorso") ~= nil
        if isR15 then
            for _, limbName in ipairs(R15_LIMBS) do
                local realL = targetChar:FindFirstChild(limbName)
                local morphL = morph:FindFirstChild(limbName)
                if realL and morphL then
                    attachLimb(realL, morphL)
                end
            end
        else
            for r6Name, r15Fallback in pairs(R6_TO_R15_MAP) do
                local realL = targetChar:FindFirstChild(r6Name)
                local morphL = morph:FindFirstChild(r6Name) or morph:FindFirstChild(r15Fallback)
                if realL and morphL then
                    attachLimb(realL, morphL)
                end
            end
        end

        -- Pasang SEMUA Aksesoris & Layered Clothing dari morph ke badan morph yang sudah di-weld!
        for _, child in ipairs(morph:GetChildren()) do
            if child:IsA("Accessory") or child:IsA("Hat") then
                local handle = child:FindFirstChild("Handle") or child:FindFirstChildWhichIsA("BasePart", true)
                if handle then
                    for _, d in ipairs(child:GetDescendants()) do
                        if d:IsA("JointInstance") or d:IsA("Constraint") or d:IsA("Script") or d:IsA("LocalScript") or d:IsA("TouchTransmitter") then
                            pcall(function() d:Destroy() end)
                        elseif d:IsA("BasePart") then
                            d.Anchored = false
                            d.CanCollide = false
                            d.CanTouch = false
                            d.CanQuery = false
                            d.Massless = true
                        end
                    end

                    -- Cari Attachment yang cocok pada badan morph (prioritas) atau badan asli
                    local targetLimb = weldedLimbs["Head"] or targetChar:FindFirstChild("Head")
                    local baseC0 = CFrame.new(0, 0.5, 0)
                    local accAtt = handle:FindFirstChildOfClass("Attachment")
                    if accAtt then
                        local matchAtt = container:FindFirstChild(accAtt.Name, true) or targetChar:FindFirstChild(accAtt.Name, true)
                        if matchAtt and matchAtt:IsA("Attachment") and matchAtt.Parent and matchAtt.Parent:IsA("BasePart") then
                            targetLimb = matchAtt.Parent
                            baseC0 = matchAtt.CFrame * accAtt.CFrame:Inverse()
                        end
                    end

                    if targetLimb then
                        handle.CFrame = targetLimb.CFrame * baseC0
                        child.Parent = container
                        local w = Instance.new("Weld")
                        w.Name = "KurooAccWeld"
                        w.Part0 = targetLimb
                        w.Part1 = handle
                        w.C0 = baseC0
                        w.Parent = handle
                    end
                end
            end
        end

        pcall(function() morph:Destroy() end)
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
            newChar:WaitForChild("Head", 10)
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
                    newChar:WaitForChild("Head", 10)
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

    -- ========== UI: TAB OUTFIT (BERSIH & FOKUS COPY FULL AVATAR + SYNC) ==========
    local tabOutfit = window:AddTab({ Name = "Outfit", Icon = "shirt" })

    local inspectedUid  = LocalPlayer.UserId
    local inspectedName = LocalPlayer.Name
    local inspectedDisp = LocalPlayer.DisplayName
    local updatePreviewFn = nil

    local function getServerPlayerOptions()
        local list = {}
        for _, p in ipairs(Players:GetPlayers()) do
            table.insert(list, p.DisplayName .. " (@" .. p.Name .. ")")
        end
        table.sort(list)
        return list
    end

    local secSelect = tabOutfit:AddSection({ Name = "Copy Full Avatar (Sync Sesama User KurooHub)" })

    local plrDropdown = secSelect:AddDropdown({
        Name = "Pilih Player di Server",
        Desc = "Pilih player untuk preview & copy seluruh avatar (Badan + Baju + Acc + Rambut)",
        Options = getServerPlayerOptions(),
        Default = LocalPlayer.DisplayName .. " (@" .. LocalPlayer.Name .. ")",
        Callback = function(val)
            if not val then return end
            local uname = val:match("@([^%)]+)") or val
            for _, p in ipairs(Players:GetPlayers()) do
                if string.lower(p.Name) == string.lower(uname) then
                    inspectedUid = p.UserId
                    inspectedName = p.Name
                    inspectedDisp = p.DisplayName
                    if updatePreviewFn then updatePreviewFn() end
                    return
                end
            end
        end,
    })

    secSelect:AddInput({
        Name = "Atau Ketik Username / UserId",
        Placeholder = "Ketik username atau UserId lalu Enter...",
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
                notify("Outfit", "Full Avatar " .. tostring(inspectedDisp) .. " aktif & tersinkron ke sesama user KurooHub!", 2.5)
            else
                notify("Outfit", "Gagal memuat model avatar target.", 2.5)
            end
        end)
    end

    secSelect:AddButton({
        Name = "Copy Full Avatar Target",
        Desc = "Salin seluruh badan, kepala, rambut, baju & aksesoris target (terlihat sesama user KurooHub)",
        Callback = doCopyTargetAvatar,
    })

    secSelect:AddButton({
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

    -- Kartu Preview Full-Body Avatar Target
    local dropConns = {}
    do
        local parentContainer = tabOutfit._raw and tabOutfit._raw.UIElements and tabOutfit._raw.UIElements.ContainerFrame
        if parentContainer then
            local previewCard = Instance.new("Frame")
            previewCard.Name = "FullBodyCard"
            previewCard.Size = UDim2.new(1, 0, 0, 178)
            previewCard.BackgroundColor3 = Color3.fromHex("#131318")
            previewCard.BackgroundTransparency = 0.06
            previewCard.LayoutOrder = 999
            previewCard.Parent = parentContainer
            local pcC = Instance.new("UICorner"); pcC.CornerRadius = UDim.new(0, 10); pcC.Parent = previewCard
            local pcS = Instance.new("UIStroke"); pcS.Color = Color3.fromHex("#E60012"); pcS.Thickness = 1.4; pcS.Transparency = 0.25; pcS.Parent = previewCard

            local fullImg = Instance.new("ImageLabel")
            fullImg.Name = "FullBodyAvatar"
            fullImg.Size = UDim2.fromOffset(132, 158)
            fullImg.Position = UDim2.new(0, 10, 0.5, -79)
            fullImg.BackgroundColor3 = Color3.fromHex("#09090B")
            fullImg.ScaleType = Enum.ScaleType.Fit
            fullImg.Image = "rbxthumb://type=Avatar&id=" .. tostring(LocalPlayer.UserId) .. "&w=420&h=420"
            fullImg.Parent = previewCard
            local fiC = Instance.new("UICorner"); fiC.CornerRadius = UDim.new(0, 8); fiC.Parent = fullImg
            local fiS = Instance.new("UIStroke"); fiS.Color = Color3.fromHex("#E60012"); fiS.Thickness = 1; fiS.Transparency = 0.5; fiS.Parent = fullImg

            local nameLbl = Instance.new("TextLabel")
            nameLbl.Size = UDim2.new(1, -162, 0, 22)
            nameLbl.Position = UDim2.new(0, 152, 0, 16)
            nameLbl.BackgroundTransparency = 1
            nameLbl.Font = Enum.Font.GothamBold
            nameLbl.TextSize = 15
            nameLbl.TextColor3 = Color3.fromHex("#FFFFFF")
            nameLbl.TextXAlignment = Enum.TextXAlignment.Left
            nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
            nameLbl.Text = LocalPlayer.DisplayName
            nameLbl.Parent = previewCard

            local userLbl = Instance.new("TextLabel")
            userLbl.Size = UDim2.new(1, -162, 0, 16)
            userLbl.Position = UDim2.new(0, 152, 0, 42)
            userLbl.BackgroundTransparency = 1
            userLbl.Font = Enum.Font.GothamMedium
            userLbl.TextSize = 12
            userLbl.TextColor3 = Color3.fromHex("#A8A8B3")
            userLbl.TextXAlignment = Enum.TextXAlignment.Left
            userLbl.Text = "@" .. LocalPlayer.Name .. "  |  ID: " .. tostring(LocalPlayer.UserId)
            userLbl.Parent = previewCard

            local infoLbl = Instance.new("TextLabel")
            infoLbl.Size = UDim2.new(1, -162, 0, 48)
            infoLbl.Position = UDim2.new(0, 152, 0, 68)
            infoLbl.BackgroundTransparency = 1
            infoLbl.Font = Enum.Font.Gotham
            infoLbl.TextSize = 11
            infoLbl.TextColor3 = Color3.fromHex("#D4D4DC")
            infoLbl.TextXAlignment = Enum.TextXAlignment.Left
            infoLbl.TextYAlignment = Enum.TextYAlignment.Top
            infoLbl.TextWrapped = true
            infoLbl.Text = "Full-Body Morph: Badan, Kepala, Rambut, Baju & Aksesoris 100% tersalin dan otomatis terlihat sesama user KurooHub."
            infoLbl.Parent = previewCard

            local quickCopyBtn = Instance.new("TextButton")
            quickCopyBtn.Size = UDim2.new(1, -162, 0, 32)
            quickCopyBtn.Position = UDim2.new(0, 152, 1, -44)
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

            local function refreshPlrDropdown()
                if plrDropdown and plrDropdown._raw and plrDropdown._raw.Refresh then
                    pcall(function() plrDropdown._raw:Refresh(getServerPlayerOptions()) end)
                end
            end
            table.insert(dropConns, Players.PlayerAdded:Connect(function() task.wait(0.3); refreshPlrDropdown() end))
            table.insert(dropConns, Players.PlayerRemoving:Connect(function(p)
                if ctx.OutfitAPI then ctx.OutfitAPI.ClearRemoteOutfit(p) end
                task.wait(0.1); refreshPlrDropdown()
            end))

            updatePreviewFn()
        end
    end

    window:OnUnload(function()
        localCopiedUid = nil
        if charAddedConn then pcall(function() charAddedConn:Disconnect() end) end
        for _, c in ipairs(dropConns) do pcall(function() c:Disconnect() end) end
        table.clear(dropConns)
        if LocalPlayer.Character then pcall(restoreCharacterOutfit, LocalPlayer.Character) end
        for plr in pairs(remoteOutfitState) do
            if ctx.OutfitAPI then pcall(ctx.OutfitAPI.ClearRemoteOutfit, plr) end
        end
    end)
end
