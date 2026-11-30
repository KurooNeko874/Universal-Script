return function(ctx)
    local Players            = ctx.Players
    local MarketplaceService = ctx.MarketplaceService
    local LocalPlayer        = ctx.LocalPlayer
    local notify             = ctx.notify
    local window             = ctx.window

    -- ========== CACHE & HELPERS ==========
    local assetNameCache = {} -- [assetId] = string
    local descCache      = {} -- [userId] = HumanoidDescription

    local function copyClipboard(str)
        local fn = setclipboard or toclipboard or (Clipboard and Clipboard.set)
        if typeof(fn) == "function" then
            pcall(fn, tostring(str))
            return true
        end
        return false
    end

    local function getAssetNameAsync(assetId, callback)
        assetId = tonumber(assetId)
        if not assetId or assetId <= 0 then return end
        if assetNameCache[assetId] then
            callback(assetNameCache[assetId])
            return
        end
        task.spawn(function()
            local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, assetId)
            local nm = (ok and type(info) == "table" and info.Name) or ("Asset #" .. tostring(assetId))
            assetNameCache[assetId] = nm
            callback(nm)
        end)
    end

    local function getDescriptionCached(uid)
        if descCache[uid] then return descCache[uid] end
        local ok, desc = pcall(Players.GetHumanoidDescriptionFromUserId, Players, uid)
        if ok and desc then
            descCache[uid] = desc
            return desc
        end
        return nil
    end

    local function parseCommaIds(str)
        local out = {}
        if type(str) ~= "string" or str == "" then return out end
        for token in string.gmatch(str, "[^,]+") do
            local n = tonumber(token:gsub("%D", ""))
            if n and n > 0 then table.insert(out, n) end
        end
        return out
    end

    local function attachAccessoryToChar(char, acc)
        if not char or not acc then return end
        local handle = acc:FindFirstChild("Handle") or acc:FindFirstChildWhichIsA("BasePart", true)
        if not handle then pcall(function() acc:Destroy() end); return end

        for _, d in ipairs(acc:GetDescendants()) do
            if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("TouchTransmitter") then
                pcall(function() d:Destroy() end)
            elseif d:IsA("BasePart") then
                d.CanCollide = false
                d.CanTouch = false
                d.CanQuery = false
                d.Massless = true
                d.Anchored = false
            end
        end

        -- Hapus weld lama dari karakter sumber
        for _, w in ipairs(handle:GetChildren()) do
            if w:IsA("Weld") or w:IsA("WeldConstraint") or w:IsA("Motor6D") then
                w:Destroy()
            end
        end

        local targetPart = char:FindFirstChild("Head")
        local baseC0 = CFrame.new(0, 0.5, 0)
        local accAtt = handle:FindFirstChildOfClass("Attachment")
        if accAtt then
            local charAtt = char:FindFirstChild(accAtt.Name, true)
            if charAtt and charAtt:IsA("Attachment") and charAtt.Parent and charAtt.Parent:IsA("BasePart") then
                targetPart = charAtt.Parent
                baseC0 = charAtt.CFrame * accAtt.CFrame:Inverse()
            end
        end

        if not targetPart then pcall(function() acc:Destroy() end); return end
        acc:SetAttribute("KurooCopiedOutfit", true)
        acc.Parent = char

        local weld = Instance.new("Weld")
        weld.Name = "KurooOutfitWeld"
        weld.Part0 = targetPart
        weld.Part1 = handle
        weld.C0 = baseC0
        weld.Parent = handle
    end

    -- ========== AVATAR CLONER ENGINE (LOCAL + REMOTE SYNC) ==========
    local origSnapshots = {} -- [Character] = { hiddenAccs = {}, clothes = {}, bodyColors = ..., faceTex = string, anims = {} }

    local function restoreCharacterOutfit(char)
        if not char or not char.Parent then return end
        -- Hapus semua objek hasil copy
        for _, child in ipairs(char:GetChildren()) do
            if child:GetAttribute("KurooCopiedOutfit") == true then
                pcall(function() child:Destroy() end)
            end
        end
        local snap = origSnapshots[char]
        if not snap then return end

        -- Tampilkan kembali aksesoris asli
        for _, rec in ipairs(snap.hiddenAccs) do
            if rec.part and rec.part.Parent then
                pcall(function() rec.part.Transparency = rec.origTrans end)
            end
        end
        -- Kembalikan pakaian asli
        for _, cl in ipairs(snap.clothes) do
            if cl.obj and cl.obj.Parent then
                pcall(function()
                    if cl.prop == "ShirtTemplate" then cl.obj.ShirtTemplate = cl.val
                    elseif cl.prop == "PantsTemplate" then cl.obj.PantsTemplate = cl.val
                    elseif cl.prop == "Graphic" then cl.obj.Graphic = cl.val end
                end)
            end
        end
        -- Kembalikan warna kulit asli
        if snap.bodyColors and snap.bodyColors.obj and snap.bodyColors.obj.Parent then
            local bc = snap.bodyColors.obj
            local c = snap.bodyColors.cols
            pcall(function()
                bc.HeadColor3     = c.Head
                bc.TorsoColor3    = c.Torso
                bc.LeftArmColor3  = c.LeftArm
                bc.RightArmColor3 = c.RightArm
                bc.LeftLegColor3  = c.LeftLeg
                bc.RightLegColor3 = c.RightLeg
            end)
        end
        -- Kembalikan wajah asli
        if snap.faceObj and snap.faceObj.Parent and snap.faceTex then
            pcall(function() snap.faceObj.Texture = snap.faceTex end)
        end
        -- Kembalikan animasi asli
        if snap.anims then
            for _, a in ipairs(snap.anims) do
                if a.obj and a.obj.Parent then
                    pcall(function() a.obj.AnimationId = a.id end)
                end
            end
            local animate = char:FindFirstChild("Animate")
            if animate then
                pcall(function() animate.Disabled = true; task.wait(0.05); animate.Disabled = false end)
            end
        end
        origSnapshots[char] = nil
    end

    local function snapshotCharacter(char)
        if origSnapshots[char] then return origSnapshots[char] end
        local snap = { hiddenAccs = {}, clothes = {}, bodyColors = nil, faceObj = nil, faceTex = nil, anims = {} }

        for _, child in ipairs(char:GetChildren()) do
            if child:IsA("Accessory") or child:IsA("Hat") then
                for _, d in ipairs(child:GetDescendants()) do
                    if d:IsA("BasePart") then
                        table.insert(snap.hiddenAccs, { part = d, origTrans = d.Transparency })
                    end
                end
            elseif child:IsA("Shirt") then
                table.insert(snap.clothes, { obj = child, prop = "ShirtTemplate", val = child.ShirtTemplate })
            elseif child:IsA("Pants") then
                table.insert(snap.clothes, { obj = child, prop = "PantsTemplate", val = child.PantsTemplate })
            elseif child:IsA("ShirtGraphic") then
                table.insert(snap.clothes, { obj = child, prop = "Graphic", val = child.Graphic })
            elseif child:IsA("BodyColors") then
                snap.bodyColors = {
                    obj = child,
                    cols = {
                        Head     = child.HeadColor3,
                        Torso    = child.TorsoColor3,
                        LeftArm  = child.LeftArmColor3,
                        RightArm = child.RightArmColor3,
                        LeftLeg  = child.LeftLegColor3,
                        RightLeg = child.RightLegColor3,
                    },
                }
            end
        end

        local head = char:FindFirstChild("Head")
        local face = head and (head:FindFirstChild("face") or head:FindFirstChildOfClass("Decal"))
        if face and face:IsA("Decal") then
            snap.faceObj = face
            snap.faceTex = face.Texture
        end

        local animate = char:FindFirstChild("Animate")
        if animate then
            for _, d in ipairs(animate:GetDescendants()) do
                if d:IsA("Animation") then
                    table.insert(snap.anims, { obj = d, id = d.AnimationId })
                end
            end
        end

        origSnapshots[char] = snap
        return snap
    end

    local function applyOutfitToCharacter(targetChar, sourceUserId)
        if not targetChar or not targetChar.Parent or not sourceUserId then return false end
        restoreCharacterOutfit(targetChar)
        local snap = snapshotCharacter(targetChar)

        -- Sembunyikan aksesoris asli sementara
        for _, rec in ipairs(snap.hiddenAccs) do
            if rec.part and rec.part.Parent then
                pcall(function() rec.part.Transparency = 1 end)
            end
        end

        -- Cek apakah player sumber ada di server saat ini (cloning 100% instan & akurat!)
        local srcPlr = Players:GetPlayerByUserId(sourceUserId)
        local srcChar = srcPlr and srcPlr.Character
        if srcChar and srcChar.Parent then
            -- 1. Warna kulit
            local srcBC = srcChar:FindFirstChildOfClass("BodyColors")
            local dstBC = targetChar:FindFirstChildOfClass("BodyColors")
            if srcBC and dstBC then
                pcall(function()
                    dstBC.HeadColor3     = srcBC.HeadColor3
                    dstBC.TorsoColor3    = srcBC.TorsoColor3
                    dstBC.LeftArmColor3  = srcBC.LeftArmColor3
                    dstBC.RightArmColor3 = srcBC.RightArmColor3
                    dstBC.LeftLegColor3  = srcBC.LeftLegColor3
                    dstBC.RightLegColor3 = srcBC.RightLegColor3
                end)
            end

            -- 2. Pakaian (Shirt, Pants, T-Shirt)
            local srcShirt = srcChar:FindFirstChildOfClass("Shirt")
            local dstShirt = targetChar:FindFirstChildOfClass("Shirt")
            if srcShirt then
                if dstShirt then
                    pcall(function() dstShirt.ShirtTemplate = srcShirt.ShirtTemplate end)
                else
                    local ns = srcShirt:Clone()
                    ns:SetAttribute("KurooCopiedOutfit", true)
                    ns.Parent = targetChar
                end
            end

            local srcPants = srcChar:FindFirstChildOfClass("Pants")
            local dstPants = targetChar:FindFirstChildOfClass("Pants")
            if srcPants then
                if dstPants then
                    pcall(function() dstPants.PantsTemplate = srcPants.PantsTemplate end)
                else
                    local np = srcPants:Clone()
                    np:SetAttribute("KurooCopiedOutfit", true)
                    np.Parent = targetChar
                end
            end

            local srcSG = srcChar:FindFirstChildOfClass("ShirtGraphic")
            local dstSG = targetChar:FindFirstChildOfClass("ShirtGraphic")
            if srcSG then
                if dstSG then
                    pcall(function() dstSG.Graphic = srcSG.Graphic end)
                else
                    local ng = srcSG:Clone()
                    ng:SetAttribute("KurooCopiedOutfit", true)
                    ng.Parent = targetChar
                end
            end

            -- 3. Wajah
            local srcHead = srcChar:FindFirstChild("Head")
            local srcFace = srcHead and (srcHead:FindFirstChild("face") or srcHead:FindFirstChildOfClass("Decal"))
            if srcFace and srcFace:IsA("Decal") and snap.faceObj and snap.faceObj.Parent then
                pcall(function() snap.faceObj.Texture = srcFace.Texture end)
            end

            -- 4. Semua Aksesoris (Kepala -> Kaki)
            for _, child in ipairs(srcChar:GetChildren()) do
                if (child:IsA("Accessory") or child:IsA("Hat")) and child:GetAttribute("KurooCopiedOutfit") ~= true then
                    local okC, cloned = pcall(function() return child:Clone() end)
                    if okC and cloned then
                        attachAccessoryToChar(targetChar, cloned)
                    end
                end
            end

            -- 5. Animasi dari karakter sumber
            local srcAnim = srcChar:FindFirstChild("Animate")
            local dstAnim = targetChar:FindFirstChild("Animate")
            if srcAnim and dstAnim then
                for _, folderName in ipairs({ "idle", "walk", "run", "jump", "fall", "climb", "swim", "swimidle" }) do
                    local sf = srcAnim:FindFirstChild(folderName)
                    local df = dstAnim:FindFirstChild(folderName)
                    if sf and df then
                        for _, sa in ipairs(sf:GetChildren()) do
                            if sa:IsA("Animation") then
                                local da = df:FindFirstChild(sa.Name)
                                if da and da:IsA("Animation") then
                                    pcall(function() da.AnimationId = sa.AnimationId end)
                                end
                            end
                        end
                    end
                end
                pcall(function() dstAnim.Disabled = true; task.wait(0.06); dstAnim.Disabled = false end)
            end
            return true
        end

        -- Fallback jika user sumber tidak ada di server: muat dari HumanoidDescription!
        local desc = getDescriptionCached(sourceUserId)
        if not desc then return false end

        local dstBC = targetChar:FindFirstChildOfClass("BodyColors")
        if dstBC then
            pcall(function()
                dstBC.HeadColor3     = desc.HeadColor
                dstBC.TorsoColor3    = desc.TorsoColor
                dstBC.LeftArmColor3  = desc.LeftArmColor
                dstBC.RightArmColor3 = desc.RightArmColor
                dstBC.LeftLegColor3  = desc.LeftLegColor
                dstBC.RightLegColor3 = desc.RightLegColor
            end)
        end

        local function loadAndApplyAsset(aid)
            if not aid or aid <= 0 then return end
            local okObj, objs = pcall(function() return game:GetObjects("rbxassetid://" .. tostring(aid)) end)
            if not okObj or type(objs) ~= "table" then return end
            for _, o in ipairs(objs) do
                if o:IsA("Accessory") or o:IsA("Hat") then
                    attachAccessoryToChar(targetChar, o)
                elseif o:IsA("Shirt") then
                    local ds = targetChar:FindFirstChildOfClass("Shirt")
                    if ds then ds.ShirtTemplate = o.ShirtTemplate; o:Destroy()
                    else o:SetAttribute("KurooCopiedOutfit", true); o.Parent = targetChar end
                elseif o:IsA("Pants") then
                    local dp = targetChar:FindFirstChildOfClass("Pants")
                    if dp then dp.PantsTemplate = o.PantsTemplate; o:Destroy()
                    else o:SetAttribute("KurooCopiedOutfit", true); o.Parent = targetChar end
                elseif o:IsA("Decal") and snap.faceObj and snap.faceObj.Parent then
                    snap.faceObj.Texture = o.Texture
                    o:Destroy()
                else
                    pcall(function() o:Destroy() end)
                end
            end
        end

        loadAndApplyAsset(desc.Shirt)
        loadAndApplyAsset(desc.Pants)
        loadAndApplyAsset(desc.Face)
        for _, field in ipairs({ "HatAccessory", "HairAccessory", "FaceAccessory", "NeckAccessory", "ShouldersAccessory", "FrontAccessory", "BackAccessory", "WaistAccessory" }) do
            for _, aid in ipairs(parseCommaIds(desc[field])) do
                loadAndApplyAsset(aid)
            end
        end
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

    -- ========== UI: TAB OUTFIT ==========
    local tabOutfit = window:AddTab({ Name = "Outfit", Icon = "shirt" })

    local inspectedUid   = LocalPlayer.UserId
    local inspectedName  = LocalPlayer.Name
    local inspectedDisp  = LocalPlayer.DisplayName
    local inspectToken   = 0
    local renderInspectorFn = nil

    local function getServerPlayerOptions()
        local list = {}
        for _, p in ipairs(Players:GetPlayers()) do
            table.insert(list, p.DisplayName .. " (@" .. p.Name .. ")")
        end
        table.sort(list)
        return list
    end

    local secSelect = tabOutfit:AddSection({ Name = "Inspect & Copy Outfit Player" })

    local plrDropdown = secSelect:AddDropdown({
        Name = "Pilih Player di Server",
        Desc = "Pilih player untuk melihat Full-Body, Item, Badan & Animasi",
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
                    if renderInspectorFn then renderInspectorFn() end
                    return
                end
            end
        end,
    })

    local userSearchInput = secSelect:AddInput({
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
                    -- Cek player di server dulu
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
                    if renderInspectorFn then renderInspectorFn() end
                else
                    notify("Outfit", "Username / UserId tidak ditemukan!", 2.5)
                end
            end)
        end,
    })

    secSelect:AddButton({
        Name = "Copy Avatar Target (Auto-Sync Sesama User KurooHub!)",
        Desc = "Salin seluruh baju, aksesoris, wajah & animasi target ke karaktermu (terlihat oleh sesama user KurooHub)",
        Callback = function()
            if not inspectedUid then return end
            local myChar = LocalPlayer.Character
            if not myChar then notify("Outfit", "Karakter belum siap!", 2); return end
            localCopiedUid = inspectedUid
            notify("Outfit", "Menyalin avatar " .. tostring(inspectedDisp) .. "...", 2)
            task.spawn(function()
                applyOutfitToCharacter(myChar, localCopiedUid)
                pushOutfitSync()
                notify("Outfit", "Avatar " .. tostring(inspectedDisp) .. " aktif & tersinkron ke sesama user KurooHub!", 2.5)
            end)
        end,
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

    -- ========== FULL-BODY INSPECTOR & ITEM LIST (KEPALA -> KAKI + BADAN + ANIMASI) ==========
    local dropConns = {}
    do
        local parentContainer = tabOutfit._raw and tabOutfit._raw.UIElements and tabOutfit._raw.UIElements.ContainerFrame
        if parentContainer then
            local inspectorRoot = Instance.new("Frame")
            inspectorRoot.Name = "KurooOutfitInspector"
            inspectorRoot.Size = UDim2.new(1, 0, 0, 0)
            inspectorRoot.AutomaticSize = Enum.AutomaticSize.Y
            inspectorRoot.BackgroundTransparency = 1
            inspectorRoot.LayoutOrder = 999
            inspectorRoot.Parent = parentContainer

            local rootLayout = Instance.new("UIListLayout")
            rootLayout.Padding = UDim.new(0, 8)
            rootLayout.SortOrder = Enum.SortOrder.LayoutOrder
            rootLayout.Parent = inspectorRoot

            -- Kartu Preview Full-Body
            local previewCard = Instance.new("Frame")
            previewCard.Name = "FullBodyCard"
            previewCard.Size = UDim2.new(1, 0, 0, 176)
            previewCard.BackgroundColor3 = Color3.fromHex("#131318")
            previewCard.BackgroundTransparency = 0.06
            previewCard.LayoutOrder = 1
            previewCard.Parent = inspectorRoot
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
            nameLbl.Position = UDim2.new(0, 152, 0, 14)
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
            userLbl.Position = UDim2.new(0, 152, 0, 38)
            userLbl.BackgroundTransparency = 1
            userLbl.Font = Enum.Font.GothamMedium
            userLbl.TextSize = 12
            userLbl.TextColor3 = Color3.fromHex("#A8A8B3")
            userLbl.TextXAlignment = Enum.TextXAlignment.Left
            userLbl.Text = "@" .. LocalPlayer.Name .. "  |  ID: " .. tostring(LocalPlayer.UserId)
            userLbl.Parent = previewCard

            local summaryLbl = Instance.new("TextLabel")
            summaryLbl.Size = UDim2.new(1, -162, 0, 52)
            summaryLbl.Position = UDim2.new(0, 152, 0, 62)
            summaryLbl.BackgroundTransparency = 1
            summaryLbl.Font = Enum.Font.Gotham
            summaryLbl.TextSize = 11
            summaryLbl.TextColor3 = Color3.fromHex("#D4D4DC")
            summaryLbl.TextXAlignment = Enum.TextXAlignment.Left
            summaryLbl.TextYAlignment = Enum.TextYAlignment.Top
            summaryLbl.TextWrapped = true
            summaryLbl.Text = "Memuat detail item, badan & animasi..."
            summaryLbl.Parent = previewCard

            local quickCopyBtn = Instance.new("TextButton")
            quickCopyBtn.Size = UDim2.new(1, -162, 0, 30)
            quickCopyBtn.Position = UDim2.new(0, 152, 1, -42)
            quickCopyBtn.BackgroundColor3 = Color3.fromHex("#E60012")
            quickCopyBtn.AutoButtonColor = false
            quickCopyBtn.Font = Enum.Font.GothamBold
            quickCopyBtn.TextSize = 12
            quickCopyBtn.TextColor3 = Color3.fromHex("#FFFFFF")
            quickCopyBtn.Text = "Copy Avatar Ini"
            quickCopyBtn.Parent = previewCard
            local qcC = Instance.new("UICorner"); qcC.CornerRadius = UDim.new(0, 7); qcC.Parent = quickCopyBtn

            quickCopyBtn.MouseButton1Click:Connect(function()
                if not inspectedUid then return end
                local myChar = LocalPlayer.Character
                if not myChar then notify("Outfit", "Karakter belum siap!", 2); return end
                localCopiedUid = inspectedUid
                notify("Outfit", "Menyalin avatar " .. tostring(inspectedDisp) .. "...", 2)
                task.spawn(function()
                    applyOutfitToCharacter(myChar, localCopiedUid)
                    pushOutfitSync()
                    notify("Outfit", "Avatar " .. tostring(inspectedDisp) .. " aktif & tersinkron!", 2.5)
                end)
            end)

            -- Container Daftar Item (Kepala -> Kaki, Badan, Animasi)
            local itemsHolder = Instance.new("Frame")
            itemsHolder.Name = "ItemsList"
            itemsHolder.Size = UDim2.new(1, 0, 0, 0)
            itemsHolder.AutomaticSize = Enum.AutomaticSize.Y
            itemsHolder.BackgroundTransparency = 1
            itemsHolder.LayoutOrder = 2
            itemsHolder.Parent = inspectorRoot

            local itemsLayout = Instance.new("UIListLayout")
            itemsLayout.Padding = UDim.new(0, 5)
            itemsLayout.SortOrder = Enum.SortOrder.LayoutOrder
            itemsLayout.Parent = itemsHolder

            local function addCategoryHeader(title, order)
                local h = Instance.new("TextLabel")
                h.Name = "CatHdr_" .. tostring(order)
                h.Size = UDim2.new(1, 0, 0, 22)
                h.BackgroundTransparency = 1
                h.Font = Enum.Font.GothamBold
                h.TextSize = 12
                h.TextColor3 = Color3.fromHex("#E60012")
                h.TextXAlignment = Enum.TextXAlignment.Left
                h.Text = title
                h.LayoutOrder = order
                h.Parent = itemsHolder
            end

            local function addItemRow(slotLabel, assetId, order)
                local row = Instance.new("TextButton")
                row.Name = "ItemRow_" .. tostring(order)
                row.Size = UDim2.new(1, 0, 0, 44)
                row.BackgroundColor3 = Color3.fromHex("#16161B")
                row.BackgroundTransparency = 0.1
                row.AutoButtonColor = false
                row.Text = ""
                row.LayoutOrder = order
                row.Parent = itemsHolder
                local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(0, 7); rc.Parent = row
                local rs = Instance.new("UIStroke"); rs.Color = Color3.fromHex("#2B2B34"); rs.Thickness = 1; rs.Parent = row

                local thumb = Instance.new("ImageLabel")
                thumb.Size = UDim2.fromOffset(34, 34)
                thumb.Position = UDim2.new(0, 6, 0.5, -17)
                thumb.BackgroundColor3 = Color3.fromHex("#0D0D11")
                thumb.Image = "rbxthumb://type=Asset&id=" .. tostring(assetId) .. "&w=100&h=100"
                thumb.ScaleType = Enum.ScaleType.Fit
                thumb.Parent = row
                local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(0, 6); tc.Parent = thumb

                local titleLbl = Instance.new("TextLabel")
                titleLbl.Size = UDim2.new(1, -110, 0, 17)
                titleLbl.Position = UDim2.new(0, 48, 0, 5)
                titleLbl.BackgroundTransparency = 1
                titleLbl.Font = Enum.Font.GothamSemibold
                titleLbl.TextSize = 12
                titleLbl.TextColor3 = Color3.fromHex("#FFFFFF")
                titleLbl.TextXAlignment = Enum.TextXAlignment.Left
                titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
                titleLbl.Text = "Memuat #" .. tostring(assetId) .. "..."
                titleLbl.Parent = row

                local subLbl = Instance.new("TextLabel")
                subLbl.Size = UDim2.new(1, -110, 0, 14)
                subLbl.Position = UDim2.new(0, 48, 0, 24)
                subLbl.BackgroundTransparency = 1
                subLbl.Font = Enum.Font.Gotham
                subLbl.TextSize = 10
                subLbl.TextColor3 = Color3.fromHex("#A8A8B3")
                subLbl.TextXAlignment = Enum.TextXAlignment.Left
                subLbl.Text = slotLabel .. "  |  ID: " .. tostring(assetId)
                subLbl.Parent = row

                local copyTag = Instance.new("TextLabel")
                copyTag.Size = UDim2.fromOffset(52, 22)
                copyTag.Position = UDim2.new(1, -58, 0.5, -11)
                copyTag.BackgroundColor3 = Color3.fromHex("#24242E")
                copyTag.Font = Enum.Font.GothamBold
                copyTag.TextSize = 10
                copyTag.TextColor3 = Color3.fromHex("#FFFFFF")
                copyTag.Text = "Copy ID"
                copyTag.Parent = row
                local ctc = Instance.new("UICorner"); ctc.CornerRadius = UDim.new(0, 5); ctc.Parent = copyTag

                row.MouseButton1Click:Connect(function()
                    if copyClipboard(assetId) then
                        notify("Outfit", "ID " .. tostring(assetId) .. " disalin!", 2)
                    end
                end)

                getAssetNameAsync(assetId, function(realName)
                    if titleLbl and titleLbl.Parent then
                        titleLbl.Text = realName
                    end
                end)
            end

            renderInspectorFn = function()
                inspectToken = inspectToken + 1
                local myToken = inspectToken

                fullImg.Image = "rbxthumb://type=Avatar&id=" .. tostring(inspectedUid) .. "&w=420&h=420"
                nameLbl.Text = tostring(inspectedDisp)
                userLbl.Text = "@" .. tostring(inspectedName) .. "  |  ID: " .. tostring(inspectedUid)
                summaryLbl.Text = "Memuat daftar item dari Kepala sampai Kaki, Badan & Animasi..."

                for _, ch in ipairs(itemsHolder:GetChildren()) do
                    if not ch:IsA("UIListLayout") then ch:Destroy() end
                end

                task.spawn(function()
                    local desc = getDescriptionCached(inspectedUid)
                    if inspectToken ~= myToken then return end
                    if not desc then
                        summaryLbl.Text = "Gagal memuat HumanoidDescription player ini."
                        return
                    end

                    local order = 1
                    local accEntries = {}
                    local seenAcc = {}

                    local accFields = {
                        { "HatAccessory",       "Kepala / Topi" },
                        { "HairAccessory",      "Rambut" },
                        { "FaceAccessory",      "Aksesoris Wajah" },
                        { "NeckAccessory",      "Leher" },
                        { "ShouldersAccessory", "Bahu" },
                        { "FrontAccessory",     "Depan / Dada" },
                        { "BackAccessory",      "Punggung" },
                        { "WaistAccessory",     "Pinggang" },
                    }
                    for _, f in ipairs(accFields) do
                        for _, aid in ipairs(parseCommaIds(desc[f[1]])) do
                            if not seenAcc[aid] then
                                seenAcc[aid] = true
                                table.insert(accEntries, { slot = f[2], id = aid })
                            end
                        end
                    end
                    -- Layered Clothing / Accessories tambahan (jaket, celana 3D, sepatu)
                    local okAcc, layered = pcall(function() return desc:GetAccessories(true) end)
                    if okAcc and type(layered) == "table" then
                        for _, item in ipairs(layered) do
                            local aid = tonumber(item.AssetId)
                            if aid and aid > 0 and not seenAcc[aid] then
                                seenAcc[aid] = true
                                local tName = item.AccessoryType and item.AccessoryType.Name or "Layered Acc"
                                table.insert(accEntries, { slot = tName, id = aid })
                            end
                        end
                    end

                    local clothEntries = {}
                    if desc.Face and desc.Face > 0 then table.insert(clothEntries, { slot = "Wajah (Face)", id = desc.Face }) end
                    if desc.Shirt and desc.Shirt > 0 then table.insert(clothEntries, { slot = "Baju (Shirt)", id = desc.Shirt }) end
                    if desc.GraphicTShirt and desc.GraphicTShirt > 0 then table.insert(clothEntries, { slot = "T-Shirt", id = desc.GraphicTShirt }) end
                    if desc.Pants and desc.Pants > 0 then table.insert(clothEntries, { slot = "Celana (Pants)", id = desc.Pants }) end

                    local bodyEntries = {}
                    local bodyFields = {
                        { "Head",     "Kepala (Head)" },
                        { "Torso",    "Badan (Torso)" },
                        { "LeftArm",  "Tangan Kiri" },
                        { "RightArm", "Tangan Kanan" },
                        { "LeftLeg",  "Kaki Kiri" },
                        { "RightLeg", "Kaki Kanan" },
                    }
                    for _, f in ipairs(bodyFields) do
                        local aid = tonumber(desc[f[1]]) or 0
                        if aid > 0 then table.insert(bodyEntries, { slot = f[2], id = aid }) end
                    end

                    local animEntries = {}
                    local animFields = {
                        { "IdleAnimation",  "Animasi Idle" },
                        { "WalkAnimation",  "Animasi Walk" },
                        { "RunAnimation",   "Animasi Run" },
                        { "JumpAnimation",  "Animasi Jump" },
                        { "FallAnimation",  "Animasi Fall" },
                        { "ClimbAnimation", "Animasi Climb" },
                        { "SwimAnimation",  "Animasi Swim" },
                    }
                    for _, f in ipairs(animFields) do
                        local aid = tonumber(desc[f[1]]) or 0
                        if aid > 0 then table.insert(animEntries, { slot = f[2], id = aid }) end
                    end

                    summaryLbl.Text = string.format(
                        "Aksesoris: %d  |  Pakaian/Wajah: %d\nBody Parts Custom: %d  |  Animasi: %d\nKlik item di bawah untuk Copy Asset ID.",
                        #accEntries, #clothEntries, #bodyEntries, #animEntries
                    )

                    if #accEntries > 0 then
                        addCategoryHeader("Aksesoris (Kepala -> Kaki)", order); order = order + 1
                        for _, it in ipairs(accEntries) do addItemRow(it.slot, it.id, order); order = order + 1 end
                    end

                    if #clothEntries > 0 then
                        addCategoryHeader("Wajah & Pakaian", order); order = order + 1
                        for _, it in ipairs(clothEntries) do addItemRow(it.slot, it.id, order); order = order + 1 end
                    end

                    addCategoryHeader("Badan yang Digunakan (Body Parts)", order); order = order + 1
                    if #bodyEntries > 0 then
                        for _, it in ipairs(bodyEntries) do addItemRow(it.slot, it.id, order); order = order + 1 end
                    else
                        local defL = Instance.new("TextLabel")
                        defL.Size = UDim2.new(1, 0, 0, 22); defL.BackgroundTransparency = 1
                        defL.Font = Enum.Font.Gotham; defL.TextSize = 11; defL.TextColor3 = Color3.fromHex("#A8A8B3")
                        defL.TextXAlignment = Enum.TextXAlignment.Left; defL.Text = "  • Default Roblox Blocky / R15"
                        defL.LayoutOrder = order; order = order + 1; defL.Parent = itemsHolder
                    end

                    addCategoryHeader("Animasi yang Dipakai", order); order = order + 1
                    if #animEntries > 0 then
                        for _, it in ipairs(animEntries) do addItemRow(it.slot, it.id, order); order = order + 1 end
                    else
                        local defA = Instance.new("TextLabel")
                        defA.Size = UDim2.new(1, 0, 0, 22); defA.BackgroundTransparency = 1
                        defA.Font = Enum.Font.Gotham; defA.TextSize = 11; defA.TextColor3 = Color3.fromHex("#A8A8B3")
                        defA.TextXAlignment = Enum.TextXAlignment.Left; defA.Text = "  • Animasi Default Roblox"
                        defA.LayoutOrder = order; order = order + 1; defA.Parent = itemsHolder
                    end
                end)
            end

            -- Auto-refresh dropdown saat player join/leave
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

            renderInspectorFn()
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
