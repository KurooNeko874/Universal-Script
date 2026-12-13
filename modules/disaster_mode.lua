return function(ctx)
    local Players          = ctx.Players or game:GetService("Players")
    local RunService       = ctx.RunService or game:GetService("RunService")
    local UserInputService = ctx.UserInputService or game:GetService("UserInputService")
    local HttpService      = ctx.HttpService or game:GetService("HttpService")
    local Workspace        = game:GetService("Workspace")
    local LocalPlayer      = ctx.LocalPlayer or Players.LocalPlayer
    local isMobile         = ctx.isMobile or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
    local notify           = ctx.notify or function() end
    local loadRemoteData   = ctx.loadRemoteData
    local KUROO_DATA_BASE  = ctx.KUROO_DATA_BASE
    local window           = ctx.window

    -- =========================================================================
    -- CONSTANTS & STATE
    -- =========================================================================
    local DISASTER_INTERVAL = 300 -- 5 menit sekali random disaster
    local GODZILLA_MAX_HP   = 15000
    local MUTANT_MAX_HP     = 10000
    local ZOMBIE_COUNT      = 50
    local ZOMBIE_MAX_HP     = 120

    local disasterEnabled   = false
    local isUnloaded        = false
    local activeRoundId     = 0
    local activeDisaster    = nil  -- "Godzilla" | "ZombieApocalypse"
    local nextDisasterAt    = 0
    local bossMaxHp         = 0
    local bossRemoteDmg     = 0
    local bossLocalDmg      = 0
    local bossLastSentDmg   = 0
    local bossDead          = false
    local coopPlayerCount   = 1

    local worldFolder       = nil
    local hudGui            = nil
    local bossBarFrame      = nil
    local bossTitleLbl      = nil
    local bossHpFill        = nil
    local bossHpText        = nil
    local timerCoopLbl      = nil
    local weaponHudFrame    = nil
    local weaponNameLbl     = nil
    local weaponAmmoLbl     = nil
    local mobileFireDown    = false

    local godzillaObj       = nil
    local mutantObj         = nil
    local zombies           = {} -- { { model, root, parts, pos, yaw, hp, maxHp, spd, phase, lastHit } }
    local pickups           = {} -- { { kind, model, pos, basePos, active, respawnAt } }
    local projectiles       = {} -- { { part, pos, dir, speed, born, dmg, radius } }
    local activeConns       = {}

    -- Weapon state
    local currentWeaponTool = nil
    local currentWeaponId   = nil -- "DE" | "AK" | "RocketLauncher"
    local weaponMag         = 0
    local weaponReserve     = 0
    local isReloading       = false
    local isMouseFiring     = false
    local lastFireAt        = 0

    local WEAPON_DEFS = {
        DE = {
            name    = "Desert Eagle (DE)",
            damage  = 175,
            magSize = 7,
            reserve = 56,
            rate    = 0.24,
            reload  = 1.25,
            auto    = false,
            range   = 260,
            color   = Color3.fromRGB(255, 225, 110),
        },
        AK = {
            name    = "AK-47 (AK)",
            damage  = 60,
            magSize = 30,
            reserve = 180,
            rate    = 0.095,
            reload  = 1.6,
            auto    = true,
            range   = 280,
            color   = Color3.fromRGB(255, 190, 75),
        },
        RocketLauncher = {
            name    = "Rocket Launcher",
            damage  = 700,
            splash  = 24,
            magSize = 1,
            reserve = 12,
            rate    = 1.1,
            reload  = 1.85,
            auto    = false,
            range   = 320,
            color   = Color3.fromRGB(255, 115, 40),
        },
    }
    local WEAPON_KEYS = { "DE", "AK", "RocketLauncher" }

    -- =========================================================================
    -- HTTP & FIREBASE CO-OP SYNC HELPERS
    -- =========================================================================
    local function getHttpRequest()
        return (typeof(request) == "function" and request)
            or (typeof(http_request) == "function" and http_request)
            or (syn and typeof(syn.request) == "function" and syn.request)
            or (fluxus and typeof(fluxus.request) == "function" and fluxus.request)
            or (http and typeof(http.request) == "function" and http.request)
            or nil
    end

    local cachedFirebaseUrl = nil
    local function getFirebaseBaseUrl()
        if cachedFirebaseUrl ~= nil then return cachedFirebaseUrl end
        local cfg = loadRemoteData and loadRemoteData(KUROO_DATA_BASE .. "/sync_config.lua", nil) or nil
        if type(cfg) == "table" and type(cfg.FirebaseUrl) == "string" and cfg.FirebaseUrl ~= "" then
            cachedFirebaseUrl = cfg.FirebaseUrl:gsub("/+$", "")
        else
            cachedFirebaseUrl = "https://kuroohub-sync-default-rtdb.asia-southeast1.firebasedatabase.app"
        end
        return cachedFirebaseUrl
    end

    local function getRoomBaseUrl()
        local job = tostring(game.JobId or "")
        if job == "" then job = "studio_local" end
        job = job:gsub("[^%w%-_]", "_")
        return string.format("%s/kuroohub_disaster/%s_%s", getFirebaseBaseUrl(), tostring(game.PlaceId), job)
    end

    local function fbGetJson(url)
        local raw = nil
        local req = getHttpRequest()
        if req then
            local ok, res = pcall(function() return req({ Url = url, Method = "GET" }) end)
            if ok and type(res) == "table" and type(res.Body) == "string" then raw = res.Body end
        end
        if not raw then
            local ok, b = pcall(function() return game:HttpGet(url) end)
            if ok and type(b) == "string" then raw = b end
        end
        if not raw or raw == "" or raw == "null" then return nil end
        local okD, dec = pcall(function() return HttpService:JSONDecode(raw) end)
        return (okD and type(dec) == "table") and dec or nil
    end

    local function fbPutJson(url, tbl)
        local req = getHttpRequest()
        if not req then return end
        local okE, body = pcall(function() return HttpService:JSONEncode(tbl) end)
        if not okE then return end
        pcall(function()
            req({
                Url     = url,
                Method  = "PUT",
                Headers = { ["Content-Type"] = "application/json" },
                Body    = body,
            })
        end)
    end

    local function fbDelete(url)
        local req = getHttpRequest()
        if not req then return end
        pcall(function() req({ Url = url, Method = "DELETE" }) end)
    end

    -- =========================================================================
    -- 3D PART HELPERS (Kuroo Standard — Faceted, Matte, Zero AssetId)
    -- =========================================================================
    local function ensureWorldFolder()
        if worldFolder and worldFolder.Parent then return worldFolder end
        worldFolder = Instance.new("Folder")
        worldFolder.Name = "KurooDisasterMode_World"
        worldFolder.Parent = Workspace
        return worldFolder
    end

    local function setupPart(p, name, size, color, mat, queryable)
        p.Name = name
        p.Size = size
        p.Color = color
        p.Material = mat or Enum.Material.Slate
        p.TopSurface = Enum.SurfaceType.Smooth
        p.BottomSurface = Enum.SurfaceType.Smooth
        p.Anchored = true
        p.CanCollide = false
        p.CanTouch = false
        p.CanQuery = (queryable == true)
        p.CastShadow = true
        pcall(function() p.Massless = true end)
        return p
    end

    local function mkBlock(parent, name, size, color, mat, queryable)
        local p = setupPart(Instance.new("Part"), name, size, color, mat, queryable)
        p.Parent = parent
        return p
    end

    local function mkWedge(parent, name, size, color, mat, queryable)
        local w = setupPart(Instance.new("WedgePart"), name, size, color, mat, queryable)
        w.Parent = parent
        return w
    end

    local function getLocalRoot()
        local c = LocalPlayer and LocalPlayer.Character
        return c and c:FindFirstChild("HumanoidRootPart") or nil
    end

    local function getLocalHum()
        local c = LocalPlayer and LocalPlayer.Character
        return c and c:FindFirstChildOfClass("Humanoid") or nil
    end

    local groundRayParams = RaycastParams.new()
    groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
    groundRayParams.IgnoreWater = true

    local function refreshRayFilter()
        local list = {}
        if worldFolder then table.insert(list, worldFolder) end
        for _, p in ipairs(Players:GetPlayers()) do
            if p.Character then table.insert(list, p.Character) end
        end
        groundRayParams.FilterDescendantsInstances = list
    end

    local function findGroundY(x, yRef, z)
        refreshRayFilter()
        local hit = Workspace:Raycast(Vector3.new(x, (yRef or 50) + 35, z), Vector3.new(0, -140, 0), groundRayParams)
        if hit then return hit.Position.Y end
        return (yRef or 0) - 3
    end

    -- Deteksi air asli di map (Terrain Water Voxels + Part Water) untuk spawn Godzilla!
    local function findWaterSpawnPosition(nearPos)
        local bestPos = nil
        local bestDist = math.huge
        local ref = nearPos or Vector3.new(0, 10, 0)

        -- 1. Cek BasePart air di Workspace (Water material atau nama mengandung water/sea/ocean/lake/river/danau/laut)
        for _, inst in ipairs(Workspace:GetDescendants()) do
            if inst:IsA("BasePart") and (not worldFolder or not inst:IsDescendantOf(worldFolder)) then
                local low = string.lower(inst.Name)
                local isWaterPart = (inst.Material == Enum.Material.Water)
                    or low == "water"
                    or low:find("ocean", 1, true)
                    or low:find("sea", 1, true)
                    or low:find("lake", 1, true)
                    or low:find("river", 1, true)
                    or low:find("danau", 1, true)
                    or low:find("laut", 1, true)
                    or low:find("pool", 1, true)
                if isWaterPart and inst.Size.X >= 10 and inst.Size.Z >= 10 then
                    local surfaceY = inst.Position.Y + (inst.Size.Y * 0.5)
                    local clampedX = math.clamp(ref.X, inst.Position.X - inst.Size.X * 0.35, inst.Position.X + inst.Size.X * 0.35)
                    local clampedZ = math.clamp(ref.Z, inst.Position.Z - inst.Size.Z * 0.35, inst.Position.Z + inst.Size.Z * 0.35)
                    local cand = Vector3.new(clampedX, surfaceY, clampedZ)
                    local d = (cand - ref).Magnitude
                    if d < bestDist then
                        bestDist = d
                        bestPos = cand
                    end
                end
            end
        end

        -- 2. Cek Terrain Water via ReadVoxels di grid sekitar player
        if not bestPos and Workspace.Terrain then
            pcall(function()
                local step = 28
                for ring = 1, 5 do
                    local rad = ring * step
                    for a = 0, 11 do
                        local ang = (a / 12) * math.pi * 2
                        local cx = math.floor((ref.X + math.cos(ang) * rad) / 4) * 4
                        local cz = math.floor((ref.Z + math.sin(ang) * rad) / 4) * 4
                        local reg = Region3.new(
                            Vector3.new(cx - 4, math.floor((ref.Y - 40) / 4) * 4, cz - 4),
                            Vector3.new(cx + 4, math.floor((ref.Y + 20) / 4) * 4, cz + 4)
                        )
                        local mats = Workspace.Terrain:ReadVoxels(reg, 4)
                        local sz = mats.Size
                        for y = sz.Y, 1, -1 do
                            if mats[1][y][1] == Enum.Material.Water then
                                local wy = reg.CFrame.Position.Y - (reg.Size.Y * 0.5) + (y * 4)
                                local cand = Vector3.new(cx, wy, cz)
                                local d = (cand - ref).Magnitude
                                if d < bestDist then
                                    bestDist = d
                                    bestPos = cand
                                end
                                break
                            end
                        end
                    end
                    if bestPos then break end
                end
            end)
        end

        return bestPos
    end

    local function spawnBurstVFX(worldPos, colorMain, scale, count)
        scale = scale or 1
        local holder = Instance.new("Part")
        holder.Name = "KurooDisasterBurst"
        holder.Size = Vector3.new(1, 1, 1)
        holder.Transparency = 1
        holder.Anchored = true
        holder.CanCollide = false
        holder.CanTouch = false
        holder.CanQuery = false
        holder.CFrame = CFrame.new(worldPos)
        holder.Parent = ensureWorldFolder()

        local pe = Instance.new("ParticleEmitter")
        pe.Texture = "rbxassetid://243660364"
        pe.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), colorMain or Color3.fromRGB(255, 130, 45))
        pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2 * scale), NumberSequenceKeypoint.new(1, 5.5 * scale) })
        pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
        pe.Lifetime = NumberRange.new(0.45, 0.9)
        pe.Speed = NumberRange.new(6 * scale, 18 * scale)
        pe.SpreadAngle = Vector2.new(180, 180)
        pe.Drag = 3.5
        pe.Rate = 0
        pe.Parent = holder
        pe:Emit(count or 28)

        task.delay(1.3, function()
            if holder and holder.Parent then pcall(function() holder:Destroy() end) end
        end)
    end

    -- =========================================================================
    -- HUD: TOP-CENTER BOSS HP BAR + WEAPON/AMMO HUD
    -- =========================================================================
    local function destroyHud()
        mobileFireDown = false
        if hudGui and hudGui.Parent then pcall(function() hudGui:Destroy() end) end
        hudGui, bossBarFrame, bossTitleLbl, bossHpFill, bossHpText, timerCoopLbl = nil, nil, nil, nil, nil, nil
        weaponHudFrame, weaponNameLbl, weaponAmmoLbl = nil, nil, nil
    end

    local function ensureHud()
        if hudGui and hudGui.Parent then return end
        local pg = LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not pg then return end

        local sg = Instance.new("ScreenGui")
        sg.Name = "KurooDisasterModeHUD"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 40
        sg.Parent = pg
        hudGui = sg

        -- 1. TOP-CENTER BOSS HP BAR
        local bf = Instance.new("Frame")
        bf.Name = "BossBar"
        bf.Size = UDim2.fromOffset(420, 66)
        bf.Position = UDim2.new(0.5, -210, 0, 16)
        bf.BackgroundColor3 = Color3.fromRGB(14, 14, 19)
        bf.BackgroundTransparency = 0.14
        bf.BorderSizePixel = 0
        bf.Visible = false
        bf.Parent = sg
        bossBarFrame = bf

        local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 10); bc.Parent = bf
        local bs = Instance.new("UIStroke"); bs.Color = Color3.fromRGB(230, 0, 18); bs.Thickness = 1.6; bs.Parent = bf

        local bt = Instance.new("TextLabel")
        bt.Size = UDim2.new(1, -20, 0, 22)
        bt.Position = UDim2.fromOffset(10, 4)
        bt.BackgroundTransparency = 1
        bt.Font = Enum.Font.GothamBlack
        bt.TextSize = 14
        bt.TextColor3 = Color3.fromRGB(255, 255, 255)
        bt.Text = "BOSS"
        bt.Parent = bf
        bossTitleLbl = bt

        local barBg = Instance.new("Frame")
        barBg.Size = UDim2.new(1, -24, 0, 16)
        barBg.Position = UDim2.fromOffset(12, 28)
        barBg.BackgroundColor3 = Color3.fromRGB(32, 32, 42)
        barBg.BorderSizePixel = 0
        barBg.Parent = bf
        local bbgC = Instance.new("UICorner"); bbgC.CornerRadius = UDim.new(0, 6); bbgC.Parent = barBg

        local fill = Instance.new("Frame")
        fill.Size = UDim2.fromScale(1, 1)
        fill.BackgroundColor3 = Color3.fromRGB(230, 28, 46)
        fill.BorderSizePixel = 0
        fill.Parent = barBg
        local fC = Instance.new("UICorner"); fC.CornerRadius = UDim.new(0, 6); fC.Parent = fill
        bossHpFill = fill

        local hpTxt = Instance.new("TextLabel")
        hpTxt.Size = UDim2.fromScale(1, 1)
        hpTxt.BackgroundTransparency = 1
        hpTxt.Font = Enum.Font.GothamBold
        hpTxt.TextSize = 11
        hpTxt.TextColor3 = Color3.fromRGB(255, 255, 255)
        hpTxt.TextStrokeTransparency = 0.35
        hpTxt.Text = "0 / 0"
        hpTxt.Parent = barBg
        bossHpText = hpTxt

        local subLbl = Instance.new("TextLabel")
        subLbl.Size = UDim2.new(1, -20, 0, 16)
        subLbl.Position = UDim2.fromOffset(10, 46)
        subLbl.BackgroundTransparency = 1
        subLbl.Font = Enum.Font.GothamMedium
        subLbl.TextSize = 11
        subLbl.TextColor3 = Color3.fromRGB(185, 195, 210)
        subLbl.Text = "Co-op: 1 Player • Next Disaster: 05:00"
        subLbl.Parent = bf
        timerCoopLbl = subLbl

        -- 2. BOTTOM-RIGHT WEAPON & AMMO HUD (PC + Mobile Fire/Reload)
        local wf = Instance.new("Frame")
        wf.Name = "WeaponHUD"
        wf.Size = UDim2.fromOffset(210, isMobile and 94 or 58)
        wf.Position = UDim2.new(1, -226, 1, isMobile and -118 or -82)
        wf.BackgroundColor3 = Color3.fromRGB(14, 14, 19)
        wf.BackgroundTransparency = 0.16
        wf.BorderSizePixel = 0
        wf.Parent = sg
        weaponHudFrame = wf
        local wc = Instance.new("UICorner"); wc.CornerRadius = UDim.new(0, 10); wc.Parent = wf
        local ws = Instance.new("UIStroke"); ws.Color = Color3.fromRGB(230, 0, 18); ws.Thickness = 1.4; ws.Parent = wf

        local wn = Instance.new("TextLabel")
        wn.Size = UDim2.new(1, -16, 0, 20)
        wn.Position = UDim2.fromOffset(8, 6)
        wn.BackgroundTransparency = 1
        wn.Font = Enum.Font.GothamBold
        wn.TextSize = 13
        wn.TextColor3 = Color3.fromRGB(255, 255, 255)
        wn.TextXAlignment = Enum.TextXAlignment.Left
        wn.Text = "Weapon: -"
        wn.Parent = wf
        weaponNameLbl = wn

        local wa = Instance.new("TextLabel")
        wa.Size = UDim2.new(1, -16, 0, 22)
        wa.Position = UDim2.fromOffset(8, 28)
        wa.BackgroundTransparency = 1
        wa.Font = Enum.Font.GothamBlack
        wa.TextSize = 14
        wa.TextColor3 = Color3.fromRGB(255, 210, 75)
        wa.TextXAlignment = Enum.TextXAlignment.Left
        wa.Text = "Ammo: 0 / 0  [R]"
        wa.Parent = wf
        weaponAmmoLbl = wa

        if isMobile then
            local fireBtn = Instance.new("TextButton")
            fireBtn.Size = UDim2.fromOffset(102, 30)
            fireBtn.Position = UDim2.fromOffset(8, 56)
            fireBtn.BackgroundColor3 = Color3.fromRGB(220, 32, 46)
            fireBtn.Font = Enum.Font.GothamBold
            fireBtn.TextSize = 12
            fireBtn.TextColor3 = Color3.new(1, 1, 1)
            fireBtn.Text = "TEMBAK"
            fireBtn.Parent = wf
            local fbc = Instance.new("UICorner"); fbc.CornerRadius = UDim.new(0, 7); fbc.Parent = fireBtn
            fireBtn.MouseButton1Down:Connect(function() mobileFireDown = true end)
            fireBtn.MouseButton1Up:Connect(function() mobileFireDown = false end)
            fireBtn.MouseLeave:Connect(function() mobileFireDown = false end)

            local relBtn = Instance.new("TextButton")
            relBtn.Size = UDim2.fromOffset(86, 30)
            relBtn.Position = UDim2.fromOffset(116, 56)
            relBtn.BackgroundColor3 = Color3.fromRGB(48, 52, 66)
            relBtn.Font = Enum.Font.GothamBold
            relBtn.TextSize = 12
            relBtn.TextColor3 = Color3.new(1, 1, 1)
            relBtn.Text = "RELOAD"
            relBtn.Parent = wf
            local rbc = Instance.new("UICorner"); rbc.CornerRadius = UDim.new(0, 7); rbc.Parent = relBtn
            relBtn.MouseButton1Click:Connect(function()
                if not isReloading and currentWeaponId then
                    task.spawn(function()
                        local def = WEAPON_DEFS[currentWeaponId]
                        if not def or weaponReserve <= 0 or weaponMag >= def.magSize then return end
                        isReloading = true
                        task.wait(def.reload)
                        local need = def.magSize - weaponMag
                        local take = math.min(need, weaponReserve)
                        weaponMag = weaponMag + take
                        weaponReserve = weaponReserve - take
                        isReloading = false
                    end)
                end
            end)
        end
    end

    local function updateBossHud()
        if not bossBarFrame or not bossBarFrame.Parent then return end
        local totalDmg = bossRemoteDmg + bossLocalDmg
        local curHp = math.max(0, bossMaxHp - totalDmg)
        local remain = math.max(0, math.floor(nextDisasterAt - os.time()))
        local mm = math.floor(remain / 60)
        local ss = remain % 60

        if activeDisaster and bossMaxHp > 0 and not bossDead then
            bossBarFrame.Visible = true
            local isGodzilla = (activeDisaster == "Godzilla")
            bossTitleLbl.Text = isGodzilla and "GODZILLA • KAIJU BOSS" or string.format("MUTANT ZOMBIE • BOSS  (Zombies: %d)", #zombies)
            bossHpFill.BackgroundColor3 = isGodzilla and Color3.fromRGB(46, 195, 255) or Color3.fromRGB(80, 225, 76)
            bossHpFill.Size = UDim2.new(math.clamp(curHp / math.max(1, bossMaxHp), 0, 1), 0, 1, 0)
            bossHpText.Text = string.format("%d / %d HP", math.floor(curHp), math.floor(bossMaxHp))
            timerCoopLbl.Text = string.format("Co-op: %d Player(s)  •  Next Random Disaster: %02d:%02d", coopPlayerCount, mm, ss)
        elseif disasterEnabled then
            bossBarFrame.Visible = true
            bossTitleLbl.Text = "DISASTER CLEARED! STAND BY..."
            bossHpFill.BackgroundColor3 = Color3.fromRGB(235, 190, 50)
            bossHpFill.Size = UDim2.new(math.clamp(remain / DISASTER_INTERVAL, 0, 1), 0, 1, 0)
            bossHpText.Text = string.format("Next Disaster in %02d:%02d", mm, ss)
            timerCoopLbl.Text = string.format("Co-op: %d Player(s) Connected", coopPlayerCount)
        else
            bossBarFrame.Visible = false
        end

        if weaponNameLbl and weaponAmmoLbl then
            local def = currentWeaponId and WEAPON_DEFS[currentWeaponId]
            weaponNameLbl.Text = def and def.name or "Weapon: None"
            weaponAmmoLbl.Text = isReloading and "RELOADING..." or string.format("Ammo: %d / %d  [R]", weaponMag, weaponReserve)
        end
    end

    -- =========================================================================
    -- 1. 3D GODZILLA KAIJU BOSS (WATER-ONLY + ATOMIC BREATH)
    -- =========================================================================
    local function destroyGodzilla()
        if godzillaObj then
            if godzillaObj.beamModel then pcall(function() godzillaObj.beamModel:Destroy() end) end
            if godzillaObj.model then pcall(function() godzillaObj.model:Destroy() end) end
            godzillaObj = nil
        end
    end

    local function buildGodzilla(waterPos)
        destroyGodzilla()
        local s = 2.4
        local model = Instance.new("Model")
        model.Name = "KurooDisaster_Godzilla"

        local C_SCALE  = Color3.fromRGB(36, 40, 46)
        local C_DARK   = Color3.fromRGB(22, 26, 32)
        local C_BELLY  = Color3.fromRGB(62, 66, 70)
        local C_SPINE  = Color3.fromRGB(48, 56, 68)
        local C_GLOW   = Color3.fromRGB(50, 220, 255)
        local C_TOOTH  = Color3.fromRGB(228, 224, 208)
        local MAT_SC   = Enum.Material.Slate
        local MAT_ARM  = Enum.Material.Cobblestone

        local function addP(list, p, cf)
            p:SetAttribute("KurooDisasterTarget", "Boss")
            table.insert(list, { part = p, offset = cf })
        end

        local bodyParts, headParts, jawParts, spines, tailSegs = {}, {}, {}, {}, {}

        -- Torso & dada lapis baja Kaiju (queryable = true supaya bisa ditembak senjata!)
        addP(bodyParts, mkBlock(model, "TorsoCore",   Vector3.new(4.4 * s, 6.2 * s, 4.2 * s), C_SCALE, MAT_SC, true), CFrame.new(0, 5.2 * s, 0))
        addP(bodyParts, mkWedge(model, "UpperBack",   Vector3.new(3.8 * s, 2.2 * s, 3.6 * s), C_DARK, MAT_ARM, true), CFrame.new(0, 8.8 * s, 0.5 * s))
        addP(bodyParts, mkBlock(model, "BellyArmor",  Vector3.new(3.4 * s, 5.4 * s, 1.1 * s), C_BELLY, MAT_ARM, true), CFrame.new(0, 4.8 * s, -2.0 * s))
        addP(bodyParts, mkBlock(model, "NeckColumn",  Vector3.new(2.8 * s, 3.6 * s, 2.8 * s), C_SCALE, MAT_SC, true), CFrame.new(0, 9.8 * s, -1.1 * s) * CFrame.Angles(math.rad(-14), 0, 0))
        addP(bodyParts, mkBlock(model, "Pelvis",      Vector3.new(5.0 * s, 3.2 * s, 4.6 * s), C_SCALE, MAT_SC, true), CFrame.new(0, 1.8 * s, 0.4 * s))

        -- Paha & lengan bercakar
        for _, sx in ipairs({ -1, 1 }) do
            local tag = sx < 0 and "L" or "R"
            addP(bodyParts, mkBlock(model, "Thigh" .. tag,   Vector3.new(2.2 * s, 4.2 * s, 2.8 * s), C_SCALE, MAT_SC, true), CFrame.new(sx * 2.7 * s, 0.8 * s, 0.3 * s))
            addP(bodyParts, mkBlock(model, "ArmUp" .. tag,   Vector3.new(1.3 * s, 2.8 * s, 1.5 * s), C_DARK, MAT_SC, true), CFrame.new(sx * 2.6 * s, 6.4 * s, -1.2 * s) * CFrame.Angles(math.rad(35), 0, sx * math.rad(-16)))
            addP(bodyParts, mkBlock(model, "Forearm" .. tag, Vector3.new(1.1 * s, 2.2 * s, 1.2 * s), C_SCALE, MAT_SC, true), CFrame.new(sx * 2.7 * s, 5.1 * s, -2.6 * s) * CFrame.Angles(math.rad(72), 0, 0))
            addP(bodyParts, mkWedge(model, "Claw" .. tag,    Vector3.new(0.95 * s, 0.55 * s, 1.1 * s), C_TOOTH, Enum.Material.Marble, false), CFrame.new(sx * 2.7 * s, 4.7 * s, -3.7 * s))
        end

        -- Kepala Godzilla buas + mata menyala + rahang bawah berengsel untuk Atomic Breath
        addP(headParts, mkBlock(model, "Skull",       Vector3.new(2.4 * s, 1.8 * s, 2.8 * s), C_SCALE, MAT_SC, true), CFrame.new(0, 0.55 * s, -0.8 * s))
        addP(headParts, mkWedge(model, "Snout",       Vector3.new(1.9 * s, 1.2 * s, 2.4 * s), C_DARK, MAT_ARM, true), CFrame.new(0, 0.35 * s, -2.9 * s))
        for _, sx in ipairs({ -1, 1 }) do
            local tag = sx < 0 and "L" or "R"
            addP(headParts, mkWedge(model, "Brow" .. tag, Vector3.new(0.75 * s, 0.42 * s, 1.2 * s), C_DARK, MAT_ARM, false), CFrame.new(sx * 0.92 * s, 1.18 * s, -1.4 * s) * CFrame.Angles(0, 0, sx * math.rad(-18)))
            addP(headParts, mkBlock(model, "Eye" .. tag,  Vector3.new(0.32 * s, 0.28 * s, 0.38 * s), C_GLOW, Enum.Material.Neon, false), CFrame.new(sx * 1.15 * s, 0.85 * s, -1.55 * s))
        end
        addP(jawParts, mkBlock(model, "LowerJaw", Vector3.new(1.75 * s, 0.72 * s, 2.8 * s), C_BELLY, MAT_SC, true), CFrame.new(0, -0.32 * s, -1.65 * s))
        for i = -2, 2 do
            addP(jawParts, mkWedge(model, "Fang" .. (i + 3), Vector3.new(0.22 * s, 0.42 * s, 0.22 * s), C_TOOTH, Enum.Material.Marble, false), CFrame.new(i * 0.34 * s, 0.14 * s, -2.5 * s))
        end

        -- 7 Duri Punggung (Dorsal Spines — menyala neon cyan saat charge Atomic Breath!)
        local spineOffsets = {
            { y = 2.6, z = 2.6, sz = 1.6 },
            { y = 4.2, z = 2.4, sz = 2.2 },
            { y = 5.9, z = 2.3, sz = 2.7 },
            { y = 7.6, z = 2.1, sz = 2.5 },
            { y = 9.1, z = 1.4, sz = 1.9 },
            { y = 10.2, z = 0.5, sz = 1.4 },
            { y = 11.1, z = -0.3, sz = 1.0 },
        }
        for i, sp in ipairs(spineOffsets) do
            local p = mkWedge(model, "DorsalSpine" .. i, Vector3.new(0.65 * s, sp.sz * s, 1.55 * s), C_SPINE, MAT_ARM, true)
            p:SetAttribute("KurooDisasterTarget", "Boss")
            table.insert(spines, { part = p, offset = CFrame.new(0, sp.y * s, sp.z * s) * CFrame.Angles(math.rad(-26), math.rad(180), 0) })
        end

        -- Ekor Kaiju panjang memecah air (5 segmen)
        for i = 1, 5 do
            local w = (2.8 - i * 0.42) * s
            local l = 3.2 * s
            local p = mkBlock(model, "Tail" .. i, Vector3.new(w, w * 0.85, l), (i % 2 == 0) and C_DARK or C_SCALE, MAT_SC, true)
            p:SetAttribute("KurooDisasterTarget", "Boss")
            table.insert(tailSegs, { part = p, len = l })
        end

        -- Riak / gelombang air di sekitar pinggang Godzilla
        local waterRing = mkBlock(model, "WaterWake", Vector3.new(13 * s, 0.25, 13 * s), Color3.fromRGB(165, 225, 255), Enum.Material.Neon, false)
        waterRing.Transparency = 0.55
        Instance.new("CylinderMesh", waterRing)

        -- Atomic Breath Beam Parts (disembunyikan saat tidak menembak)
        local beamModel = Instance.new("Model")
        beamModel.Name = "GodzillaAtomicBreath"
        local beamCore = mkBlock(beamModel, "BeamCore", Vector3.new(1.8, 1.8, 1), Color3.fromRGB(220, 252, 255), Enum.Material.Neon, false)
        beamCore.Transparency = 1
        local beamOuter = mkBlock(beamModel, "BeamOuter", Vector3.new(4.2, 4.2, 1), C_GLOW, Enum.Material.Neon, false)
        beamOuter.Transparency = 1
        local impactOrb = mkBlock(beamModel, "ImpactOrb", Vector3.new(10, 10, 10), C_GLOW, Enum.Material.Neon, false)
        impactOrb.Shape = Enum.PartType.Ball
        impactOrb.Transparency = 1
        beamModel.Parent = ensureWorldFolder()

        model.Parent = ensureWorldFolder()

        godzillaObj = {
            model       = model,
            beamModel   = beamModel,
            beamCore    = beamCore,
            beamOuter   = beamOuter,
            impactOrb   = impactOrb,
            waterRing   = waterRing,
            bodyParts   = bodyParts,
            headParts   = headParts,
            jawParts    = jawParts,
            spines      = spines,
            tailSegs    = tailSegs,
            basePos     = waterPos,
            yaw         = 0,
            scale       = s,
            sinkOffset  = 0,
            nextBreath  = os.clock() + 5.5,
            breathPhase = "idle", -- "idle" | "charge" | "fire"
            phaseStart  = 0,
            aimPos      = waterPos + Vector3.new(0, 4, -40),
            lastDmgTick = 0,
        }
        spawnBurstVFX(waterPos, Color3.fromRGB(120, 215, 255), 3.0, 50)
    end

    local function updateGodzilla(dt, now)
        local g = godzillaObj
        if not g or not g.model or not g.model.Parent then return end
        local s = g.scale

        if bossDead then
            g.sinkOffset = math.min(35 * s, g.sinkOffset + dt * 9.5)
            g.beamCore.Transparency = 1
            g.beamOuter.Transparency = 1
            g.impactOrb.Transparency = 1
        end

        -- Cari player terdekat untuk diarahkan
        local nearestRoot, nearestDist = nil, math.huge
        for _, p in ipairs(Players:GetPlayers()) do
            local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
            local h = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
            if r and h and h.Health > 0 then
                local d = (r.Position - g.basePos).Magnitude
                if d < nearestDist then
                    nearestDist = d
                    nearestRoot = r
                end
            end
        end

        if nearestRoot and not bossDead then
            local toPlr = nearestRoot.Position - g.basePos
            local desiredYaw = math.atan2(-toPlr.X, -toPlr.Z)
            local diff = math.atan2(math.sin(desiredYaw - g.yaw), math.cos(desiredYaw - g.yaw))
            g.yaw = g.yaw + diff * math.clamp(dt * (g.breathPhase == "fire" and 0.9 or 2.2), 0, 1)
        end

        local bobY = math.sin(now * 1.35) * 0.65 - g.sinkOffset
        local rootCF = CFrame.new(g.basePos + Vector3.new(0, bobY, 0)) * CFrame.Angles(0, g.yaw, 0) * CFrame.Angles(g.sinkOffset > 0 and math.rad(g.sinkOffset * 1.4) or 0, 0, 0)

        for _, it in ipairs(g.bodyParts) do it.part.CFrame = rootCF * it.offset end
        g.waterRing.CFrame = CFrame.new(g.basePos + Vector3.new(0, 0.25, 0))
        g.waterRing.Size = Vector3.new((13 + math.sin(now * 2.5) * 1.2) * s, 0.22, (13 + math.sin(now * 2.5) * 1.2) * s)

        -- Atomic Breath State Machine
        local jawOpenRad = 0.08
        local chargeRatio = 0
        if not bossDead then
            if g.breathPhase == "idle" and now >= g.nextBreath and nearestRoot and nearestDist < 260 then
                g.breathPhase = "charge"
                g.phaseStart = now
                g.aimPos = nearestRoot.Position
            elseif g.breathPhase == "charge" then
                chargeRatio = math.clamp((now - g.phaseStart) / 2.2, 0, 1)
                jawOpenRad = 0.12 + chargeRatio * 0.45
                if nearestRoot then g.aimPos = g.aimPos:Lerp(nearestRoot.Position, math.clamp(dt * 4, 0, 1)) end
                if chargeRatio >= 1 then
                    g.breathPhase = "fire"
                    g.phaseStart = now
                end
            elseif g.breathPhase == "fire" then
                chargeRatio = 1
                jawOpenRad = 0.65
                if nearestRoot then g.aimPos = g.aimPos:Lerp(nearestRoot.Position, math.clamp(dt * 1.6, 0, 1)) end
                if (now - g.phaseStart) >= 2.5 then
                    g.breathPhase = "idle"
                    g.nextBreath = now + 7.5
                    g.beamCore.Transparency = 1
                    g.beamOuter.Transparency = 1
                    g.impactOrb.Transparency = 1
                end
            end
        end

        -- Kepala & Rahang
        local headCF = rootCF * CFrame.new(0, 11.4 * s, -1.8 * s) * CFrame.Angles(math.sin(now * 1.5) * 0.04, 0, 0)
        for _, it in ipairs(g.headParts) do it.part.CFrame = headCF * it.offset end
        local jawCF = headCF * CFrame.new(0, -0.35 * s, -0.2 * s) * CFrame.Angles(-jawOpenRad, 0, 0)
        for _, it in ipairs(g.jawParts) do it.part.CFrame = jawCF * it.offset end

        -- Duri Punggung menyala berurutan saat charge Atomic Breath!
        local glowColor = Color3.fromRGB(50, 225, 255)
        local offColor  = Color3.fromRGB(48, 56, 68)
        for i, sp in ipairs(g.spines) do
            sp.part.CFrame = rootCF * sp.offset
            local thresh = (i - 1) / math.max(1, #g.spines)
            if chargeRatio > thresh then
                sp.part.Material = Enum.Material.Neon
                sp.part.Color = glowColor
            else
                sp.part.Material = Enum.Material.Cobblestone
                sp.part.Color = offColor
            end
        end

        -- Ekor mengayun
        local tailCF = rootCF * CFrame.new(0, 1.2 * s, 2.4 * s)
        for i, seg in ipairs(g.tailSegs) do
            local sway = math.sin(now * 2.1 - i * 0.65) * math.rad(12)
            tailCF = tailCF * CFrame.Angles(math.rad(-4), sway, 0)
            seg.part.CFrame = tailCF * CFrame.new(0, 0, seg.len * 0.5)
            tailCF = tailCF * CFrame.new(0, 0, seg.len * 0.9)
        end

        -- Tembak Laser Atomic Breath
        if g.breathPhase == "fire" and not bossDead then
            local mouthPos = (headCF * CFrame.new(0, -0.2 * s, -3.4 * s)).Position
            local dir = (g.aimPos - mouthPos)
            local dist = math.clamp(dir.Magnitude, 15, 240)
            local unitDir = (dir.Magnitude > 0.1) and dir.Unit or rootCF.LookVector
            local endPos = mouthPos + unitDir * dist
            local midPos = (mouthPos + endPos) * 0.5
            local beamCF = CFrame.lookAt(midPos, endPos)

            local pulse = 1 + math.sin(now * 35) * 0.18
            g.beamCore.Size = Vector3.new(2.0 * pulse, 2.0 * pulse, dist)
            g.beamCore.CFrame = beamCF
            g.beamCore.Transparency = 0.05

            g.beamOuter.Size = Vector3.new(4.8 * pulse, 4.8 * pulse, dist)
            g.beamOuter.CFrame = beamCF
            g.beamOuter.Transparency = 0.48

            g.impactOrb.Size = Vector3.new(9 * pulse, 9 * pulse, 9 * pulse)
            g.impactOrb.CFrame = CFrame.new(endPos)
            g.impactOrb.Transparency = 0.32

            -- Damage ke LocalPlayer jika terkena sinar Atomic Breath
            local myRoot = getLocalRoot()
            local myHum  = getLocalHum()
            if myRoot and myHum and myHum.Health > 0 and (now - g.lastDmgTick) >= 0.35 then
                local toMe = myRoot.Position - mouthPos
                local proj = math.clamp(toMe:Dot(unitDir), 0, dist)
                local closestPt = mouthPos + unitDir * proj
                if (myRoot.Position - closestPt).Magnitude <= 6.5 then
                    g.lastDmgTick = now
                    pcall(function() myHum:TakeDamage(14) end)
                end
            end
        end
    end

    -- =========================================================================
    -- 2. ZOMBIE APOCALYPSE (~50 ZOMBIES + 1 MUTANT BOSS)
    -- =========================================================================
    local function clearZombiesAndMutant()
        for _, z in ipairs(zombies) do
            if z.model then pcall(function() z.model:Destroy() end) end
        end
        table.clear(zombies)
        if mutantObj then
            if mutantObj.model then pcall(function() mutantObj.model:Destroy() end) end
            mutantObj = nil
        end
    end

    local function spawnOneZombie(spawnPos, idx)
        local model = Instance.new("Model")
        model.Name = "KurooZombie_" .. tostring(idx)

        local C_SKIN  = (idx % 3 == 0) and Color3.fromRGB(92, 114, 78) or Color3.fromRGB(78, 98, 72)
        local C_SHIRT = (idx % 2 == 0) and Color3.fromRGB(48, 52, 58) or Color3.fromRGB(64, 48, 42)
        local C_PANTS = Color3.fromRGB(34, 36, 42)
        local C_EYE   = Color3.fromRGB(205, 255, 85)

        local torso = mkBlock(model, "Torso", Vector3.new(1.8, 2.0, 1.0), C_SHIRT, Enum.Material.Fabric, true)
        local head  = mkBlock(model, "Head",  Vector3.new(1.25, 1.25, 1.25), C_SKIN, Enum.Material.Slate, true)
        local eyeL  = mkBlock(model, "EyeL",  Vector3.new(0.22, 0.16, 0.12), C_EYE, Enum.Material.Neon, false)
        local eyeR  = mkBlock(model, "EyeR",  Vector3.new(0.22, 0.16, 0.12), C_EYE, Enum.Material.Neon, false)
        local armL  = mkBlock(model, "ArmL",  Vector3.new(0.65, 1.85, 0.65), C_SKIN, Enum.Material.Slate, false)
        local armR  = mkBlock(model, "ArmR",  Vector3.new(0.65, 1.85, 0.65), C_SKIN, Enum.Material.Slate, false)
        local legL  = mkBlock(model, "LegL",  Vector3.new(0.75, 1.9, 0.75), C_PANTS, Enum.Material.Fabric, false)
        local legR  = mkBlock(model, "LegR",  Vector3.new(0.75, 1.9, 0.75), C_PANTS, Enum.Material.Fabric, false)

        torso:SetAttribute("KurooDisasterTarget", "Zombie")
        torso:SetAttribute("KurooZombieIndex", idx)
        head:SetAttribute("KurooDisasterTarget", "Zombie")
        head:SetAttribute("KurooZombieIndex", idx)

        model.Parent = ensureWorldFolder()

        local z = {
            id       = idx,
            model    = model,
            torso    = torso,
            head     = head,
            eyeL     = eyeL,
            eyeR     = eyeR,
            armL     = armL,
            armR     = armR,
            legL     = legL,
            legR     = legR,
            pos      = spawnPos,
            yaw      = math.random() * math.pi * 2,
            hp       = ZOMBIE_MAX_HP,
            maxHp    = ZOMBIE_MAX_HP,
            spd      = 10 + (idx % 6) * 1.4,
            phase    = math.random() * 6.28,
            lastHit  = 0,
            lastGnd  = 0,
            alive    = true,
        }
        table.insert(zombies, z)
    end

    local function buildMutantBoss(spawnPos)
        local s = 2.35
        local model = Instance.new("Model")
        model.Name = "KurooDisaster_MutantBoss"

        local C_FLESH = Color3.fromRGB(58, 72, 52)
        local C_DARK  = Color3.fromRGB(36, 44, 34)
        local C_RAGS  = Color3.fromRGB(44, 38, 36)
        local C_TOXIC = Color3.fromRGB(92, 255, 72)

        local function addP(list, p, cf)
            p:SetAttribute("KurooDisasterTarget", "Boss")
            table.insert(list, { part = p, offset = cf })
        end

        local bodyParts = {}
        -- Tubuh Mutant Boss bungkuk kekar asimetris + pustula neon toxic
        addP(bodyParts, mkBlock(model, "Torso",       Vector3.new(3.2 * s, 3.0 * s, 2.2 * s), C_FLESH, Enum.Material.Slate, true), CFrame.new(0, 4.1 * s, 0) * CFrame.Angles(math.rad(14), 0, 0))
        addP(bodyParts, mkWedge(model, "HunchBack",   Vector3.new(2.9 * s, 1.4 * s, 2.4 * s), C_DARK, Enum.Material.Cobblestone, true), CFrame.new(0, 5.7 * s, 0.55 * s))
        addP(bodyParts, mkBlock(model, "Pelvis",      Vector3.new(2.5 * s, 1.4 * s, 1.7 * s), C_RAGS, Enum.Material.Fabric, true), CFrame.new(0, 2.3 * s, 0.1 * s))
        addP(bodyParts, mkBlock(model, "Head",        Vector3.new(1.5 * s, 1.5 * s, 1.6 * s), C_FLESH, Enum.Material.Slate, true), CFrame.new(0, 5.4 * s, -1.45 * s))
        addP(bodyParts, mkBlock(model, "Jaw",         Vector3.new(1.25 * s, 0.55 * s, 1.3 * s), C_DARK, Enum.Material.Slate, true), CFrame.new(0, 4.65 * s, -1.75 * s) * CFrame.Angles(math.rad(-18), 0, 0))
        addP(bodyParts, mkBlock(model, "EyeL",        Vector3.new(0.28 * s, 0.22 * s, 0.15 * s), C_TOXIC, Enum.Material.Neon, false), CFrame.new(-0.42 * s, 5.55 * s, -2.28 * s))
        addP(bodyParts, mkBlock(model, "EyeR",        Vector3.new(0.28 * s, 0.22 * s, 0.15 * s), C_TOXIC, Enum.Material.Neon, false), CFrame.new(0.42 * s, 5.55 * s, -2.28 * s))

        -- Pustula & urat hijau toxic menyala
        addP(bodyParts, mkBlock(model, "ToxicCore",   Vector3.new(1.1 * s, 1.2 * s, 0.35 * s), C_TOXIC, Enum.Material.Neon, false), CFrame.new(0, 4.2 * s, -1.08 * s))
        addP(bodyParts, mkBlock(model, "ToxicPodL",   Vector3.new(0.85 * s, 0.85 * s, 0.85 * s), C_TOXIC, Enum.Material.Neon, false), CFrame.new(-1.35 * s, 5.65 * s, 0.35 * s))
        addP(bodyParts, mkBlock(model, "ToxicPodR",   Vector3.new(1.05 * s, 1.05 * s, 1.05 * s), C_TOXIC, Enum.Material.Neon, false), CFrame.new(1.45 * s, 5.85 * s, 0.15 * s))

        -- Lengan kanan raksasa penghancur (asimetris) & lengan kiri
        local armR = mkBlock(model, "MutantArmR", Vector3.new(1.55 * s, 4.1 * s, 1.55 * s), C_DARK, Enum.Material.Cobblestone, true)
        armR:SetAttribute("KurooDisasterTarget", "Boss")
        local armL = mkBlock(model, "MutantArmL", Vector3.new(0.95 * s, 3.2 * s, 0.95 * s), C_FLESH, Enum.Material.Slate, true)
        armL:SetAttribute("KurooDisasterTarget", "Boss")
        local legL = mkBlock(model, "MutantLegL", Vector3.new(1.05 * s, 2.4 * s, 1.15 * s), C_RAGS, Enum.Material.Fabric, true)
        legL:SetAttribute("KurooDisasterTarget", "Boss")
        local legR = mkBlock(model, "MutantLegR", Vector3.new(1.05 * s, 2.4 * s, 1.15 * s), C_RAGS, Enum.Material.Fabric, true)
        legR:SetAttribute("KurooDisasterTarget", "Boss")

        model.Parent = ensureWorldFolder()

        mutantObj = {
            model     = model,
            bodyParts = bodyParts,
            armR      = armR,
            armL      = armL,
            legL      = legL,
            legR      = legR,
            pos       = spawnPos,
            yaw       = 0,
            scale     = s,
            phase     = 0,
            lastSlam  = 0,
            lastGnd   = 0,
        }
        spawnBurstVFX(spawnPos, C_TOXIC, 2.6, 45)
    end

    local function spawnZombieApocalypse(centerPos)
        clearZombiesAndMutant()
        local gY = findGroundY(centerPos.X, centerPos.Y, centerPos.Z)
        buildMutantBoss(Vector3.new(centerPos.X, gY, centerPos.Z))

        for i = 1, ZOMBIE_COUNT do
            local ang = (i / ZOMBIE_COUNT) * math.pi * 2 + (i % 5) * 0.17
            local rad = 22 + (i % 7) * 9
            local zx = centerPos.X + math.cos(ang) * rad
            local zz = centerPos.Z + math.sin(ang) * rad
            local zy = findGroundY(zx, centerPos.Y, zz)
            spawnOneZombie(Vector3.new(zx, zy, zz), i)
        end
    end

    local function updateZombiesAndMutant(dt, now)
        local myRoot = getLocalRoot()
        local myHum  = getLocalHum()
        local targetPos = myRoot and myRoot.Position or nil

        -- Update 50 Zombies (ringan & terpisah agar tidak menumpuk)
        local aliveCount = 0
        for i = #zombies, 1, -1 do
            local z = zombies[i]
            if not z.alive or not z.model or not z.model.Parent then
                if z.model and z.model.Parent then pcall(function() z.model:Destroy() end) end
                table.remove(zombies, i)
            else
                aliveCount = aliveCount + 1
                if targetPos then
                    local toMe = Vector3.new(targetPos.X - z.pos.X, 0, targetPos.Z - z.pos.Z)
                    local dist = toMe.Magnitude
                    if dist > 2.4 then
                        local dir = toMe.Unit
                        z.pos = z.pos + dir * (z.spd * dt)
                        z.yaw = math.atan2(-dir.X, -dir.Z)
                    elseif myHum and myHum.Health > 0 and (now - z.lastHit) >= 1.1 then
                        z.lastHit = now
                        pcall(function() myHum:TakeDamage(8) end)
                    end
                    if (now - z.lastGnd) >= 0.35 then
                        z.lastGnd = now
                        z.pos = Vector3.new(z.pos.X, findGroundY(z.pos.X, targetPos.Y, z.pos.Z), z.pos.Z)
                    end
                end

                z.phase = z.phase + dt * 7.5
                local sw = math.sin(z.phase) * 0.45
                local cf = CFrame.new(z.pos) * CFrame.Angles(0, z.yaw, 0)
                z.torso.CFrame = cf * CFrame.new(0, 2.85 + math.abs(math.sin(z.phase)) * 0.12, 0) * CFrame.Angles(math.rad(10), 0, 0)
                z.head.CFrame  = z.torso.CFrame * CFrame.new(0, 1.55, -0.1)
                z.eyeL.CFrame  = z.head.CFrame * CFrame.new(-0.28, 0.1, -0.64)
                z.eyeR.CFrame  = z.head.CFrame * CFrame.new(0.28, 0.1, -0.64)
                z.armL.CFrame  = z.torso.CFrame * CFrame.new(-1.22, 0.35, -0.78) * CFrame.Angles(math.rad(78) + sw * 0.2, 0, 0)
                z.armR.CFrame  = z.torso.CFrame * CFrame.new(1.22, 0.35, -0.78) * CFrame.Angles(math.rad(78) - sw * 0.2, 0, 0)
                z.legL.CFrame  = cf * CFrame.new(-0.48, 0.95, 0) * CFrame.Angles(sw, 0, 0)
                z.legR.CFrame  = cf * CFrame.new(0.48, 0.95, 0) * CFrame.Angles(-sw, 0, 0)
            end
        end

        -- Update Mutant Boss
        local m = mutantObj
        if m and m.model and m.model.Parent then
            if bossDead then
                spawnBurstVFX(m.pos + Vector3.new(0, 6, 0), Color3.fromRGB(92, 255, 72), 3.0, 55)
                pcall(function() m.model:Destroy() end)
                mutantObj = nil
                return
            end

            local s = m.scale
            if targetPos then
                local toMe = Vector3.new(targetPos.X - m.pos.X, 0, targetPos.Z - m.pos.Z)
                local dist = toMe.Magnitude
                if dist > 6.5 then
                    local dir = toMe.Unit
                    m.pos = m.pos + dir * (13.5 * dt)
                    m.yaw = math.atan2(-dir.X, -dir.Z)
                elseif myHum and myHum.Health > 0 and (now - m.lastSlam) >= 1.6 then
                    m.lastSlam = now
                    pcall(function() myHum:TakeDamage(22) end)
                    spawnBurstVFX(m.pos + Vector3.new(0, 1.5, 0), Color3.fromRGB(92, 255, 72), 2.2, 30)
                end
                if (now - m.lastGnd) >= 0.25 then
                    m.lastGnd = now
                    m.pos = Vector3.new(m.pos.X, findGroundY(m.pos.X, targetPos.Y, m.pos.Z), m.pos.Z)
                end
            end

            m.phase = m.phase + dt * 5.2
            local sw = math.sin(m.phase) * 0.42
            local cf = CFrame.new(m.pos + Vector3.new(0, math.abs(math.sin(m.phase)) * 0.35, 0)) * CFrame.Angles(0, m.yaw, 0)
            for _, it in ipairs(m.bodyParts) do it.part.CFrame = cf * it.offset end
            m.armR.CFrame = cf * CFrame.new(2.2 * s, 3.6 * s, -0.4 * s) * CFrame.Angles(math.rad(35) - sw, 0, math.rad(-10))
            m.armL.CFrame = cf * CFrame.new(-2.0 * s, 3.7 * s, -0.3 * s) * CFrame.Angles(math.rad(25) + sw, 0, math.rad(8))
            m.legL.CFrame = cf * CFrame.new(-0.85 * s, 1.2 * s, 0) * CFrame.Angles(sw, 0, 0)
            m.legR.CFrame = cf * CFrame.new(0.85 * s, 1.2 * s, 0) * CFrame.Angles(-sw, 0, 0)
        end
    end

    -- =========================================================================
    -- 3. GROUND PICKUPS (MEDKIT & AMMO CRATE)
    -- =========================================================================
    local function clearPickups()
        for _, pk in ipairs(pickups) do
            if pk.model then pcall(function() pk.model:Destroy() end) end
        end
        table.clear(pickups)
    end

    local function buildPickup(kind, pos)
        local model = Instance.new("Model")
        model.Name = "KurooPickup_" .. kind
        local parts = {}
        local function addP(p, off) table.insert(parts, { part = p, offset = off }) end

        if kind == "Medkit" then
            addP(mkBlock(model, "Case",   Vector3.new(2.2, 1.2, 1.5), Color3.fromRGB(240, 244, 248), Enum.Material.SmoothPlastic, false), CFrame.new(0, 0.9, 0))
            addP(mkBlock(model, "CrossH", Vector3.new(0.9, 0.14, 0.32), Color3.fromRGB(230, 30, 42), Enum.Material.Neon, false), CFrame.new(0, 1.54, 0))
            addP(mkBlock(model, "CrossV", Vector3.new(0.32, 0.14, 0.9), Color3.fromRGB(230, 30, 42), Enum.Material.Neon, false), CFrame.new(0, 1.54, 0))
            addP(mkBlock(model, "Handle", Vector3.new(0.8, 0.25, 0.22), Color3.fromRGB(50, 54, 62), Enum.Material.Metal, false), CFrame.new(0, 1.62, -0.62))
        else
            addP(mkBlock(model, "Box",    Vector3.new(2.2, 1.25, 1.45), Color3.fromRGB(72, 86, 56), Enum.Material.Metal, false), CFrame.new(0, 0.9, 0))
            addP(mkBlock(model, "Stripe", Vector3.new(2.26, 0.24, 1.5), Color3.fromRGB(245, 196, 48), Enum.Material.Neon, false), CFrame.new(0, 1.05, 0))
            addP(mkBlock(model, "Latch",  Vector3.new(0.45, 0.45, 0.18), Color3.fromRGB(36, 38, 42), Enum.Material.Metal, false), CFrame.new(0, 1.1, -0.76))
        end

        model.Parent = ensureWorldFolder()
        table.insert(pickups, {
            kind      = kind,
            model     = model,
            parts     = parts,
            basePos   = pos,
            active    = true,
            respawnAt = 0,
        })
    end

    local function spawnGroundPickups(centerPos)
        clearPickups()
        for i = 1, 6 do
            local ang1 = (i / 6) * math.pi * 2
            local mx = centerPos.X + math.cos(ang1) * (16 + (i % 3) * 14)
            local mz = centerPos.Z + math.sin(ang1) * (16 + (i % 3) * 14)
            buildPickup("Medkit", Vector3.new(mx, findGroundY(mx, centerPos.Y, mz), mz))

            local ang2 = ang1 + 0.52
            local ax = centerPos.X + math.cos(ang2) * (20 + ((i + 1) % 3) * 14)
            local az = centerPos.Z + math.sin(ang2) * (20 + ((i + 1) % 3) * 14)
            buildPickup("Ammo", Vector3.new(ax, findGroundY(ax, centerPos.Y, az), az))
        end
    end

    local function updatePickups(now)
        local myRoot = getLocalRoot()
        local myHum  = getLocalHum()
        for _, pk in ipairs(pickups) do
            if not pk.active then
                if now >= pk.respawnAt then
                    pk.active = true
                    for _, it in ipairs(pk.parts) do it.part.Transparency = 0 end
                end
            else
                local cf = CFrame.new(pk.basePos + Vector3.new(0, math.sin(now * 2.5) * 0.25, 0)) * CFrame.Angles(0, now * 1.4, 0)
                for _, it in ipairs(pk.parts) do it.part.CFrame = cf * it.offset end

                if myRoot and (myRoot.Position - pk.basePos).Magnitude <= 5.2 then
                    if pk.kind == "Medkit" and myHum and myHum.Health > 0 and myHum.Health < myHum.MaxHealth then
                        myHum.Health = math.min(myHum.MaxHealth, myHum.Health + 45)
                        pk.active = false
                        pk.respawnAt = now + 20
                        for _, it in ipairs(pk.parts) do it.part.Transparency = 1 end
                        spawnBurstVFX(pk.basePos + Vector3.new(0, 1.2, 0), Color3.fromRGB(60, 235, 110), 0.9, 16)
                        notify("Medkit", "+45 HP dipulihkan!", 1.8)
                    elseif pk.kind == "Ammo" and currentWeaponId then
                        local def = WEAPON_DEFS[currentWeaponId]
                        if def then
                            weaponReserve = weaponReserve + def.magSize * 2
                            pk.active = false
                            pk.respawnAt = now + 18
                            for _, it in ipairs(pk.parts) do it.part.Transparency = 1 end
                            spawnBurstVFX(pk.basePos + Vector3.new(0, 1.2, 0), Color3.fromRGB(255, 205, 55), 0.9, 16)
                            notify("Ammo", "+" .. tostring(def.magSize * 2) .. " peluru!", 1.8)
                        end
                    end
                end
            end
        end
    end

    -- =========================================================================
    -- 4. PROCEDURAL 3D WEAPONS (DE, AK, ROCKET LAUNCHER) + DAMAGE ENGINE
    -- =========================================================================
    local function dealBossDamage(amount)
        if bossDead or bossMaxHp <= 0 then return end
        bossLocalDmg = bossLocalDmg + amount
        if (bossRemoteDmg + bossLocalDmg) >= bossMaxHp then
            bossDead = true
            notify("VICTORY!", (activeDisaster == "Godzilla" and "GODZILLA" or "MUTANT ZOMBIE BOSS") .. " berhasil dikalahkan!", 4)
        end
    end

    local function damageHitTarget(hitPart, dmg)
        if not hitPart then return false end
        local kind = hitPart:GetAttribute("KurooDisasterTarget")
        if kind == "Boss" then
            dealBossDamage(dmg)
            return true
        elseif kind == "Zombie" then
            local zIdx = hitPart:GetAttribute("KurooZombieIndex")
            for _, z in ipairs(zombies) do
                if z.alive and z.id == zIdx then
                    z.hp = z.hp - dmg
                    if z.hp <= 0 then
                        z.alive = false
                        spawnBurstVFX(z.pos + Vector3.new(0, 2.5, 0), Color3.fromRGB(92, 200, 72), 1.0, 14)
                    end
                    return true
                end
            end
        end
        return false
    end

    local function spawnTracer(fromPos, toPos, color, thickness)
        local dist = (toPos - fromPos).Magnitude
        if dist < 0.2 then return end
        local p = mkBlock(ensureWorldFolder(), "Tracer", Vector3.new(thickness or 0.14, thickness or 0.14, dist), color, Enum.Material.Neon, false)
        p.Transparency = 0.2
        p.CFrame = CFrame.lookAt((fromPos + toPos) * 0.5, toPos)
        task.delay(0.06, function()
            if p and p.Parent then pcall(function() p:Destroy() end) end
        end)
    end

    local function explodeRocket(pos, dmg, radius)
        spawnBurstVFX(pos, Color3.fromRGB(255, 115, 35), 2.8, 45)
        -- AoE damage ke semua Zombies
        for _, z in ipairs(zombies) do
            if z.alive and (z.pos - pos).Magnitude <= radius then
                z.hp = z.hp - dmg
                if z.hp <= 0 then
                    z.alive = false
                    spawnBurstVFX(z.pos + Vector3.new(0, 2.5, 0), Color3.fromRGB(92, 200, 72), 1.0, 14)
                end
            end
        end
        -- AoE damage ke Boss (Godzilla / Mutant)
        if godzillaObj and not bossDead and (godzillaObj.basePos + Vector3.new(0, 12, 0) - pos).Magnitude <= (radius + 20) then
            dealBossDamage(dmg)
        elseif mutantObj and not bossDead and (mutantObj.pos + Vector3.new(0, 6, 0) - pos).Magnitude <= (radius + 10) then
            dealBossDamage(dmg)
        end
    end

    local function updateProjectiles(dt, now)
        for i = #projectiles, 1, -1 do
            local pr = projectiles[i]
            local step = pr.dir * (pr.speed * dt)
            local rParams = RaycastParams.new()
            rParams.FilterType = Enum.RaycastFilterType.Exclude
            local flt = { pr.part }
            if LocalPlayer.Character then table.insert(flt, LocalPlayer.Character) end
            rParams.FilterDescendantsInstances = flt

            local hit = Workspace:Raycast(pr.pos, step, rParams)
            if hit or (now - pr.born) >= 4.0 then
                local hitPos = hit and hit.Position or (pr.pos + step)
                explodeRocket(hitPos, pr.dmg, pr.radius)
                if pr.part and pr.part.Parent then pcall(function() pr.part:Destroy() end) end
                table.remove(projectiles, i)
            else
                pr.pos = pr.pos + step
                if pr.part and pr.part.Parent then
                    pr.part.CFrame = CFrame.lookAt(pr.pos, pr.pos + pr.dir)
                end
            end
        end
    end

    local function reloadCurrentWeapon()
        if isReloading or not currentWeaponId then return end
        local def = WEAPON_DEFS[currentWeaponId]
        if not def or weaponReserve <= 0 or weaponMag >= def.magSize then return end
        isReloading = true
        task.spawn(function()
            task.wait(def.reload)
            if currentWeaponId and WEAPON_DEFS[currentWeaponId] then
                local d = WEAPON_DEFS[currentWeaponId]
                local take = math.min(d.magSize - weaponMag, weaponReserve)
                weaponMag = weaponMag + take
                weaponReserve = weaponReserve - take
            end
            isReloading = false
        end)
    end

    local function fireCurrentWeapon()
        if not disasterEnabled or isReloading or not currentWeaponId then return end
        if not currentWeaponTool or currentWeaponTool.Parent ~= LocalPlayer.Character then return end
        local def = WEAPON_DEFS[currentWeaponId]
        local now = os.clock()
        if not def or (now - lastFireAt) < def.rate then return end

        if weaponMag <= 0 then
            reloadCurrentWeapon()
            return
        end

        lastFireAt = now
        weaponMag = weaponMag - 1

        local cam = Workspace.CurrentCamera
        local handle = currentWeaponTool:FindFirstChild("Handle")
        if not cam or not handle then return end

        local muzzlePos = (handle.CFrame * CFrame.new(0, 0.25, -1.6)).Position
        local aimDir = cam.CFrame.LookVector
        if not isMobile then
            local mPos = UserInputService:GetMouseLocation()
            local uRay = cam:ViewportPointToRay(mPos.X, mPos.Y)
            local aimParams = RaycastParams.new()
            aimParams.FilterType = Enum.RaycastFilterType.Exclude
            aimParams.FilterDescendantsInstances = LocalPlayer.Character and { LocalPlayer.Character } or {}
            local aimHit = Workspace:Raycast(uRay.Origin, uRay.Direction * def.range, aimParams)
            local targetPt = aimHit and aimHit.Position or (uRay.Origin + uRay.Direction * def.range)
            aimDir = (targetPt - muzzlePos).Unit
        end

        if currentWeaponId == "RocketLauncher" then
            local rkt = mkBlock(ensureWorldFolder(), "KurooRocket", Vector3.new(0.45, 0.45, 2.0), Color3.fromRGB(255, 130, 40), Enum.Material.Neon, false)
            rkt.CFrame = CFrame.lookAt(muzzlePos, muzzlePos + aimDir)
            local pe = Instance.new("ParticleEmitter")
            pe.Texture = "rbxassetid://243660364"
            pe.Color = ColorSequence.new(Color3.fromRGB(255, 180, 70), Color3.fromRGB(90, 90, 95))
            pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 2.2) })
            pe.Lifetime = NumberRange.new(0.25, 0.45)
            pe.Rate = 45
            pe.Parent = rkt
            table.insert(projectiles, {
                part   = rkt,
                pos    = muzzlePos,
                dir    = aimDir,
                speed  = 115,
                born   = now,
                dmg    = def.damage,
                radius = def.splash or 24,
            })
        else
            local shotParams = RaycastParams.new()
            shotParams.FilterType = Enum.RaycastFilterType.Exclude
            shotParams.FilterDescendantsInstances = LocalPlayer.Character and { LocalPlayer.Character } or {}
            local hit = Workspace:Raycast(muzzlePos, aimDir * def.range, shotParams)
            local endPos = hit and hit.Position or (muzzlePos + aimDir * def.range)
            spawnTracer(muzzlePos, endPos, def.color, currentWeaponId == "DE" and 0.18 or 0.12)
            if hit and hit.Instance then
                if damageHitTarget(hit.Instance, def.damage) then
                    spawnBurstVFX(endPos, def.color, 0.45, 8)
                end
            end
        end

        if weaponMag <= 0 and weaponReserve > 0 then
            reloadCurrentWeapon()
        end
    end

    local function destroyWeaponTool()
        isMouseFiring = false
        mobileFireDown = false
        if currentWeaponTool and currentWeaponTool.Parent then
            pcall(function() currentWeaponTool:Destroy() end)
        end
        currentWeaponTool = nil
        currentWeaponId = nil
    end

    local function giveWeapon(weaponKey)
        destroyWeaponTool()
        local def = WEAPON_DEFS[weaponKey]
        if not def then return end

        local tool = Instance.new("Tool")
        tool.Name = def.name
        tool.RequiresHandle = true
        tool.CanBeDropped = false

        local handle = Instance.new("Part")
        handle.Name = "Handle"
        handle.Size = Vector3.new(0.32, 0.9, 0.42)
        handle.Color = Color3.fromRGB(34, 36, 42)
        handle.Material = Enum.Material.Metal
        handle.CanCollide = false
        handle.Massless = true
        handle.Parent = tool

        local function weldPart(name, size, col, mat, cfOff)
            local p = Instance.new("Part")
            p.Name = name
            p.Size = size
            p.Color = col
            p.Material = mat
            p.CanCollide = false
            p.Massless = true
            p.CFrame = handle.CFrame * cfOff
            p.Parent = tool
            local w = Instance.new("WeldConstraint")
            w.Part0 = handle
            w.Part1 = p
            w.Parent = p
            return p
        end

        if weaponKey == "DE" then
            -- Desert Eagle: matte steel slide & heavy barrel
            weldPart("Slide",  Vector3.new(0.34, 0.42, 1.55), Color3.fromRGB(165, 172, 182), Enum.Material.Metal, CFrame.new(0, 0.46, -0.42))
            weldPart("Barrel", Vector3.new(0.24, 0.24, 0.45), Color3.fromRGB(40, 42, 48), Enum.Material.Metal, CFrame.new(0, 0.48, -1.25))
            weldPart("Guard",  Vector3.new(0.16, 0.28, 0.42), Color3.fromRGB(36, 38, 44), Enum.Material.Metal, CFrame.new(0, 0.14, -0.35))
        elseif weaponKey == "AK" then
            -- AK-47: dark steel receiver, wood stock & handguard, curved mag
            weldPart("Receiver",  Vector3.new(0.36, 0.46, 1.65), Color3.fromRGB(36, 38, 44), Enum.Material.Metal, CFrame.new(0, 0.45, -0.45))
            weldPart("Stock",     Vector3.new(0.30, 0.48, 1.25), Color3.fromRGB(122, 74, 42), Enum.Material.Wood, CFrame.new(0, 0.34, 0.92) * CFrame.Angles(math.rad(-8), 0, 0))
            weldPart("Handguard", Vector3.new(0.34, 0.38, 1.05), Color3.fromRGB(128, 78, 44), Enum.Material.Wood, CFrame.new(0, 0.44, -1.72))
            weldPart("Barrel",    Vector3.new(0.16, 0.16, 1.15), Color3.fromRGB(28, 30, 34), Enum.Material.Metal, CFrame.new(0, 0.48, -2.65))
            weldPart("Mag",       Vector3.new(0.24, 0.95, 0.36), Color3.fromRGB(46, 44, 42), Enum.Material.Metal, CFrame.new(0, -0.18, -0.88) * CFrame.Angles(math.rad(18), 0, 0))
        else
            -- Rocket Launcher: olive drab tube + flared exhaust + warhead tip
            weldPart("Tube",      Vector3.new(0.85, 0.85, 4.4), Color3.fromRGB(68, 84, 54), Enum.Material.Metal, CFrame.new(0, 0.65, -0.55))
            weldPart("Exhaust",   Vector3.new(1.05, 1.05, 0.65), Color3.fromRGB(42, 46, 40), Enum.Material.Metal, CFrame.new(0, 0.65, 1.85))
            weldPart("Warhead",   Vector3.new(0.68, 0.68, 0.85), Color3.fromRGB(200, 62, 36), Enum.Material.Metal, CFrame.new(0, 0.65, -2.95))
            weldPart("Sight",     Vector3.new(0.14, 0.42, 0.14), Color3.fromRGB(34, 36, 40), Enum.Material.Metal, CFrame.new(0.45, 0.95, -1.4))
        end

        tool.Activated:Connect(function()
            fireCurrentWeapon()
        end)

        currentWeaponTool = tool
        currentWeaponId   = weaponKey
        weaponMag         = def.magSize
        weaponReserve     = def.reserve
        isReloading       = false

        local char = LocalPlayer.Character
        local bp   = LocalPlayer:FindFirstChildOfClass("Backpack")
        if char and char:FindFirstChildOfClass("Humanoid") then
            tool.Parent = bp or char
            pcall(function() char:FindFirstChildOfClass("Humanoid"):EquipTool(tool) end)
        elseif bp then
            tool.Parent = bp
        end

        notify("Disaster Weapon", "Senjata didapat: " .. def.name, 2.5)
    end

    local function giveRandomWeapon()
        local pick = WEAPON_KEYS[math.random(1, #WEAPON_KEYS)]
        giveWeapon(pick)
    end

    -- =========================================================================
    -- 5. CO-OP DISASTER MANAGER (5-MENIT RANDOM CYCLE + SHARED BOSS HP)
    -- =========================================================================
    local function startLocalDisasterRound(roundId, dType, spawnPos, nextAt)
        destroyGodzilla()
        clearZombiesAndMutant()

        activeRoundId   = roundId
        activeDisaster  = dType
        nextDisasterAt  = nextAt
        bossRemoteDmg   = 0
        bossLocalDmg    = 0
        bossLastSentDmg = 0
        bossDead        = false

        if dType == "Godzilla" then
            bossMaxHp = GODZILLA_MAX_HP
            buildGodzilla(spawnPos)
            notify("DISASTER: GODZILLA!", "Godzilla muncul di air! Tembak dengan senjata & hindari Atomic Breath!", 4.5)
        else
            bossMaxHp = MUTANT_MAX_HP
            spawnZombieApocalypse(spawnPos)
            notify("DISASTER: ZOMBIE APOCALYPSE!", "50 Zombie & 1 Mutant Boss telah muncul! Bertahan hidup!", 4.5)
        end

        local myRoot = getLocalRoot()
        spawnGroundPickups(myRoot and myRoot.Position or spawnPos)
    end

    local function publishNewDisasterRound(forcedType)
        local myRoot = getLocalRoot()
        local myPos  = myRoot and myRoot.Position or Vector3.new(0, 10, 0)
        local waterPos = findWaterSpawnPosition(myPos)

        local chosen = forcedType
        if not chosen then
            if waterPos then
                chosen = (math.random(1, 2) == 1) and "Godzilla" or "ZombieApocalypse"
            else
                chosen = "ZombieApocalypse"
            end
        elseif chosen == "Godzilla" and not waterPos then
            notify("Godzilla (Air)", "Map ini tidak memiliki area air! Mengalihkan ke Zombie Apocalypse.", 3.5)
            chosen = "ZombieApocalypse"
        end

        local sp = (chosen == "Godzilla" and waterPos) or myPos
        local nowUnix = os.time()
        local newRound = nowUnix
        local nextAt   = nowUnix + DISASTER_INTERVAL

        local payload = {
            roundId      = newRound,
            disasterType = chosen,
            nextSwitchAt = nextAt,
            sx           = math.floor(sp.X * 10) / 10,
            sy           = math.floor(sp.Y * 10) / 10,
            sz           = math.floor(sp.Z * 10) / 10,
            hostUid      = LocalPlayer.UserId,
        }
        fbPutJson(getRoomBaseUrl() .. "/state.json", payload)
        startLocalDisasterRound(newRound, chosen, sp, nextAt)
    end

    local function stopDisasterMode()
        disasterEnabled = false
        for _, c in ipairs(activeConns) do pcall(function() c:Disconnect() end) end
        table.clear(activeConns)
        destroyGodzilla()
        clearZombiesAndMutant()
        clearPickups()
        for _, pr in ipairs(projectiles) do
            if pr.part then pcall(function() pr.part:Destroy() end) end
        end
        table.clear(projectiles)
        destroyWeaponTool()
        destroyHud()
        if worldFolder and worldFolder.Parent then pcall(function() worldFolder:Destroy() end) end
        worldFolder = nil
        activeRoundId = 0
        activeDisaster = nil
        task.spawn(function()
            if LocalPlayer then
                fbDelete(string.format("%s/players/%d.json", getRoomBaseUrl(), LocalPlayer.UserId))
            end
        end)
    end

    local function startDisasterMode()
        if disasterEnabled then return end
        disasterEnabled = true
        ensureWorldFolder()
        ensureHud()
        giveRandomWeapon()

        -- Input PC (hold fire untuk AK, R untuk reload)
        table.insert(activeConns, UserInputService.InputBegan:Connect(function(inp, gp)
            if gp or not disasterEnabled then return end
            if inp.UserInputType == Enum.UserInputType.MouseButton1 then
                isMouseFiring = true
                fireCurrentWeapon()
            elseif inp.KeyCode == Enum.KeyCode.R then
                reloadCurrentWeapon()
            end
        end))

        table.insert(activeConns, UserInputService.InputEnded:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 then
                isMouseFiring = false
            end
        end))

        table.insert(activeConns, LocalPlayer.CharacterAdded:Connect(function()
            task.wait(0.8)
            if disasterEnabled then
                giveRandomWeapon()
            end
        end))

        -- Render/Heartbeat simulation loop
        table.insert(activeConns, RunService.RenderStepped:Connect(function(dt)
            if not disasterEnabled or isUnloaded then return end
            dt = math.min(dt, 0.05)
            local now = os.clock()

            if (isMouseFiring or mobileFireDown) and currentWeaponId then
                local def = WEAPON_DEFS[currentWeaponId]
                if def and (def.auto or mobileFireDown) then
                    fireCurrentWeapon()
                end
            end

            if activeDisaster == "Godzilla" then
                updateGodzilla(dt, now)
            elseif activeDisaster == "ZombieApocalypse" then
                updateZombiesAndMutant(dt, now)
            end

            updatePickups(now)
            updateProjectiles(dt, now)
            updateBossHud()
        end))

        -- Co-op Firebase Sync Loop (terhubung dengan player lain di server yang sama!)
        task.spawn(function()
            local roomUrl = getRoomBaseUrl()
            while disasterEnabled and not isUnloaded do
                local nowUnix = os.time()

                -- 1. Heartbeat kehadiran player ini di Disaster Mode
                fbPutJson(string.format("%s/players/%d.json", roomUrl, LocalPlayer.UserId), {
                    name = LocalPlayer.Name,
                    ts   = nowUnix,
                })

                -- 2. Kirim damage lokal terbaru ke shared boss damage pool
                if activeRoundId > 0 and bossLocalDmg > bossLastSentDmg then
                    bossLastSentDmg = bossLocalDmg
                    fbPutJson(string.format("%s/dmg/%d/%d.json", roomUrl, activeRoundId, LocalPlayer.UserId), {
                        d  = bossLocalDmg,
                        ts = nowUnix,
                    })
                end

                -- 3. Baca seluruh state room co-op
                local room = fbGetJson(roomUrl .. ".json?t=" .. tostring(nowUnix))
                local activePlayers = 1
                if type(room) == "table" and type(room.players) == "table" then
                    local cnt = 0
                    for _, info in pairs(room.players) do
                        if type(info) == "table" and (nowUnix - (tonumber(info.ts) or 0)) <= 35 then
                            cnt = cnt + 1
                        end
                    end
                    activePlayers = math.max(1, cnt)
                end
                coopPlayerCount = activePlayers

                local st = (type(room) == "table" and type(room.state) == "table") and room.state or nil
                if not st or not st.roundId or nowUnix >= (tonumber(st.nextSwitchAt) or 0) then
                    -- Mulai ronde random baru setiap 5 menit (300 detik)
                    publishNewDisasterRound(nil)
                else
                    local rId = tonumber(st.roundId) or 0
                    if rId ~= activeRoundId then
                        local sp = Vector3.new(tonumber(st.sx) or 0, tonumber(st.sy) or 10, tonumber(st.sz) or 0)
                        startLocalDisasterRound(rId, tostring(st.disasterType or "ZombieApocalypse"), sp, tonumber(st.nextSwitchAt) or (nowUnix + DISASTER_INTERVAL))
                    else
                        nextDisasterAt = tonumber(st.nextSwitchAt) or nextDisasterAt
                    end

                    -- Hitung total damage dari player lain (co-op saling bantu bunuh boss!)
                    local otherDmg = 0
                    local dmgMap = (type(room.dmg) == "table") and room.dmg[tostring(activeRoundId)] or nil
                    if type(dmgMap) == "table" then
                        for uidStr, entry in pairs(dmgMap) do
                            local uid = tonumber(uidStr)
                            if uid and uid ~= LocalPlayer.UserId and type(entry) == "table" then
                                otherDmg = otherDmg + (tonumber(entry.d) or 0)
                            end
                        end
                    end
                    bossRemoteDmg = otherDmg
                    if not bossDead and bossMaxHp > 0 and (bossRemoteDmg + bossLocalDmg) >= bossMaxHp then
                        bossDead = true
                        notify("CO-OP VICTORY!", "Tim berhasil mengalahkan Boss!", 4)
                    end
                end

                task.wait(1.8)
            end
        end)
    end

    -- =========================================================================
    -- UI: TAB DISASTER MODE
    -- =========================================================================
    local tabDisaster = window:AddTab({
        Name = "Disaster Mode",
        Icon = "flame",
    })

    local secMain = tabDisaster:AddSection({ Name = "Disaster Mode (Co-op)" })

    secMain:AddToggle({
        Name    = "Aktifkan Disaster Mode",
        Desc    = "Random disaster tiap 5 menit • Co-op sync",
        Default = false,
        Callback = function(state)
            if state then
                startDisasterMode()
            else
                stopDisasterMode()
            end
        end,
    })

    secMain:AddButton({
        Name = "Ganti Senjata (Random)",
        Desc = "DE / AK / Rocket Launcher",
        Callback = function()
            if not disasterEnabled then
                notify("Disaster Mode", "Aktifkan Disaster Mode dulu!", 2.5)
                return
            end
            giveRandomWeapon()
        end,
    })

    secMain:AddButton({
        Name = "Respawn Medkit & Ammo",
        Callback = function()
            if not disasterEnabled then return end
            local r = getLocalRoot()
            if r then
                spawnGroundPickups(r.Position)
                notify("Disaster Mode", "Medkit & Ammo di-spawn di sekitar kamu!", 2)
            end
        end,
    })

    local secTrigger = tabDisaster:AddSection({ Name = "Trigger Manual (Co-op)" })

    secTrigger:AddButton({
        Name = "Spawn Godzilla (Khusus Air)",
        Callback = function()
            if not disasterEnabled then
                notify("Disaster Mode", "Aktifkan Disaster Mode dulu!", 2.5)
                return
            end
            task.spawn(function() publishNewDisasterRound("Godzilla") end)
        end,
    })

    secTrigger:AddButton({
        Name = "Spawn Zombie Apocalypse (50 + Boss)",
        Callback = function()
            if not disasterEnabled then
                notify("Disaster Mode", "Aktifkan Disaster Mode dulu!", 2.5)
                return
            end
            task.spawn(function() publishNewDisasterRound("ZombieApocalypse") end)
        end,
    })

    window:OnUnload(function()
        isUnloaded = true
        stopDisasterMode()
    end)
end
