return function(ctx)
    local KurooUI         = ctx.KurooUI
    local Players         = ctx.Players
    local RunService      = ctx.RunService
    local UserInputService= ctx.UserInputService
    local TeleportService = ctx.TeleportService
    local Lighting        = ctx.Lighting
    local ContentProvider = ctx.ContentProvider
    local StarterGui      = ctx.StarterGui
    local VirtualUser     = ctx.VirtualUser
    local HttpService     = ctx.HttpService
    local LocalPlayer     = ctx.LocalPlayer
    local isMobile        = ctx.isMobile
    local getCamera       = ctx.getCamera
    local notify          = ctx.notify
    local loadRemoteData  = ctx.loadRemoteData
    local KUROO_DATA_BASE = ctx.KUROO_DATA_BASE
    local window          = ctx.window
-- ========== BRIGHTNESS SYSTEM ==========
local originalBrightness = Lighting.Brightness

local function setBrightness(val)
    Lighting.Brightness = val
end

local function resetBrightness()
    Lighting.Brightness = originalBrightness
end

-- ========== SKY, SHADER, TIME SET & WEATHER SYSTEM ==========
local OriginalLightingSnapshot = {
    ClockTime                = Lighting.ClockTime,
    Brightness               = Lighting.Brightness,
    Ambient                  = Lighting.Ambient,
    OutdoorAmbient           = Lighting.OutdoorAmbient,
    ColorShift_Top           = Lighting.ColorShift_Top,
    ColorShift_Bottom        = Lighting.ColorShift_Bottom,
    ExposureCompensation     = Lighting.ExposureCompensation,
    EnvironmentDiffuseScale  = Lighting.EnvironmentDiffuseScale,
    EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
    FogColor                 = Lighting.FogColor,
    FogStart                 = Lighting.FogStart,
    FogEnd                   = Lighting.FogEnd,
}

local originalSkyBackups = {}      -- Simpan Sky & Atmosphere asli game agar bisa dikembalikan utuh
local originalEffectStates = {}    -- [Instance] = original Enabled boolean
local hasBackedUpLighting = false
local activeSkyPreset = "Default"
local activeWeatherMode = "Normal"
local weatherPart = nil
local weatherSplashPart = nil
local weatherConn = nil
local Snow3D = { folder = nil, flakes = {} }

-- ========== SEASON & WEATHER AMBIENT AUDIO (AUTO-FALLBACK PUBLIC SFX) ==========
local SeasonAudio = {}
do
    local SoundService = game:GetService("SoundService")
    local TweenService = game:GetService("TweenService")

    local AUDIO_BANKS = {
        WinterWind = {
            "rbxassetid://9056698612",     -- Heavy Wind Ambience 2 (Roblox Official)
            "rbxassetid://6455667685",     -- Wind Sound Effect
            "rbxassetid://9120769331",     -- Wind Ambience Fallback
        },
        HeavyRain = {
            "rbxassetid://137061816250912", -- Rain Sound Effect
            "rbxassetid://88831001122997",  -- Rain Sound Effects
            "rbxassetid://16850883198",     -- Rain Ambience
            "rbxassetid://9056698612",      -- Wind/Storm Fallback
        },
        MistWind = {
            "rbxassetid://6455667685",     -- Soft Wind Ambience
            "rbxassetid://9056698612",     -- Wind Fallback
        },
        JungleBirds = {
            "rbxassetid://9116970949",     -- Morning Forest Birds 6 (Roblox Official)
            "rbxassetid://1237969272",     -- Birds Chirping
            "rbxassetid://9120769331",     -- Nature Ambience Fallback
        },
        ChinaMusic = {
            "rbxassetid://1836751096",     -- Ancient Chinese Story (Roblox Official APM)
            "rbxassetid://1846469822",     -- Chinese Dance (Roblox Official APM)
            "rbxassetid://77405735949036", -- Moon Over the Lotus Pond
            "rbxassetid://127871284892920",-- Temple of Jade Triumph
            "rbxassetid://1839868403",     -- Bamboo and Silk (Fallback)
        },
    }

    local enabled = true
    local volume = 0.45
    local activeSound = nil
    local activeKind = nil
    local playToken = 0

    function SeasonAudio.Stop(instant)
        playToken = playToken + 1
        activeKind = nil
        if not activeSound then return end
        local snd = activeSound
        activeSound = nil
        if instant then
            pcall(function() snd:Stop(); snd:Destroy() end)
        else
            pcall(function()
                TweenService:Create(snd, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Volume = 0 }):Play()
            end)
            task.delay(0.5, function()
                if snd and snd.Parent then
                    pcall(function() snd:Stop(); snd:Destroy() end)
                end
            end)
        end
    end

    function SeasonAudio.Play(kind)
        if not kind or not AUDIO_BANKS[kind] then
            SeasonAudio.Stop(false)
            return
        end
        if activeKind == kind and activeSound and activeSound.Parent then
            pcall(function() activeSound.Volume = enabled and volume or 0 end)
            return
        end

        SeasonAudio.Stop(true)
        activeKind = kind
        playToken = playToken + 1
        local myToken = playToken

        if not enabled then return end

        local ids = AUDIO_BANKS[kind]
        task.spawn(function()
            for _, assetId in ipairs(ids) do
                if playToken ~= myToken or not enabled then return end
                local snd = Instance.new("Sound")
                snd.Name = "KurooSeasonAmbient"
                snd.SoundId = assetId
                snd.Looped = true
                snd.Volume = 0
                snd.PlaybackSpeed = (kind == "MistWind") and 0.82 or ((kind == "WinterWind") and 0.92 or 1.0)
                snd.Parent = SoundService

                local okPlay = pcall(function() snd:Play() end)
                -- Tunggu max 1.8 detik untuk memastikan audio benar-benar ter-load
                local waited = 0
                while waited < 1.8 and playToken == myToken do
                    if snd.IsLoaded and snd.TimeLength > 0 then break end
                    task.wait(0.15)
                    waited = waited + 0.15
                end

                if playToken ~= myToken or not enabled then
                    pcall(function() snd:Stop(); snd:Destroy() end)
                    return
                end

                if okPlay and snd.IsLoaded and snd.TimeLength > 0 then
                    activeSound = snd
                    pcall(function()
                        TweenService:Create(snd, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Volume = volume }):Play()
                    end)
                    return
                else
                    pcall(function() snd:Stop(); snd:Destroy() end)
                end
            end
        end)
    end

    function SeasonAudio.SetEnabled(state)
        enabled = (state == true)
        if not enabled then
            if activeSound and activeSound.Parent then
                pcall(function() activeSound.Volume = 0 end)
            end
        else
            if activeSound and activeSound.Parent then
                pcall(function() activeSound.Volume = volume end)
            elseif activeKind then
                local k = activeKind
                activeKind = nil
                SeasonAudio.Play(k)
            end
        end
    end

    function SeasonAudio.SetVolume(pct)
        volume = math.clamp((tonumber(pct) or 45) / 100, 0, 1)
        if enabled and activeSound and activeSound.Parent then
            pcall(function() activeSound.Volume = volume end)
        end
    end
end

local KUROO_SHADER_NAMES = {
    KurooShaderSky        = true,
    KurooShaderAtmosphere = true,
    KurooShaderBloom      = true,
    KurooShaderCC         = true,
    KurooShaderSunRays    = true,
}

local function backupOriginalLightingObjects()
    if hasBackedUpLighting then return end
    hasBackedUpLighting = true
    for _, child in ipairs(Lighting:GetChildren()) do
        if not KUROO_SHADER_NAMES[child.Name] then
            if child:IsA("Sky") or child:IsA("Atmosphere") then
                table.insert(originalSkyBackups, child)
            elseif child:IsA("PostEffect") then
                originalEffectStates[child] = child.Enabled
            end
        end
    end
end

local function clearKurooShaderObjects()
    for _, child in ipairs(Lighting:GetChildren()) do
        if KUROO_SHADER_NAMES[child.Name] then
            pcall(function() child:Destroy() end)
        end
    end
    local terrain = workspace:FindFirstChildOfClass("Terrain")
    if terrain then
        local kClouds = terrain:FindFirstChild("KurooShaderClouds")
        if kClouds then
            pcall(function() kClouds:Destroy() end)
        end
    end
end

local function restoreOriginalLightingObjects()
    clearKurooShaderObjects()
    for _, origObj in ipairs(originalSkyBackups) do
        pcall(function()
            if origObj and origObj.Parent == nil then
                origObj.Parent = Lighting
            end
        end)
    end
    for eff, wasEnabled in pairs(originalEffectStates) do
        pcall(function()
            if eff and eff.Parent then
                eff.Enabled = wasEnabled
            end
        end)
    end
end

-- Preset Sky & Shader (Dreamcore + 5 Preset Estetik & RTX)
local SkyShaderPresets = loadRemoteData(KUROO_DATA_BASE .. "/sky_shaders.lua", {})

local function applySkyShaderPreset(presetName)
    activeSkyPreset = presetName
    if presetName == "Default" then
        restoreOriginalLightingObjects()
        Lighting.Brightness               = OriginalLightingSnapshot.Brightness
        Lighting.Ambient                  = OriginalLightingSnapshot.Ambient
        Lighting.OutdoorAmbient           = OriginalLightingSnapshot.OutdoorAmbient
        Lighting.ColorShift_Top           = OriginalLightingSnapshot.ColorShift_Top
        Lighting.ColorShift_Bottom        = OriginalLightingSnapshot.ColorShift_Bottom
        Lighting.ExposureCompensation     = OriginalLightingSnapshot.ExposureCompensation
        Lighting.EnvironmentDiffuseScale  = OriginalLightingSnapshot.EnvironmentDiffuseScale
        Lighting.EnvironmentSpecularScale = OriginalLightingSnapshot.EnvironmentSpecularScale
        return
    end

    local preset = SkyShaderPresets[presetName]
    if not preset then return end

    backupOriginalLightingObjects()
    clearKurooShaderObjects()

    -- Sembunyikan sementara Sky/Atmosphere bawaan game agar tidak menumpuk
    for _, origObj in ipairs(originalSkyBackups) do
        pcall(function()
            if origObj and origObj.Parent == Lighting then
                if origObj:IsA("Sky") then
                    if preset.Skybox then
                        origObj.Parent = nil
                    end
                else
                    origObj.Parent = nil
                end
            end
        end)
    end
    for eff in pairs(originalEffectStates) do
        pcall(function()
            if eff and eff.Parent then
                eff.Enabled = false
            end
        end)
    end

    -- Terapkan Lighting
    Lighting.ClockTime                = preset.ClockTime
    Lighting.Brightness               = preset.Brightness
    Lighting.Ambient                  = preset.Ambient
    Lighting.OutdoorAmbient           = preset.Outdoor
    Lighting.ExposureCompensation     = preset.Exposure
    Lighting.EnvironmentDiffuseScale  = 0.85
    Lighting.EnvironmentSpecularScale = 0.9

    -- Buat Skybox baru (hanya jika preset mendefinisikan Skybox custom)
    if preset.Skybox then
        local sky = Instance.new("Sky")
        sky.Name            = "KurooShaderSky"
        sky.SkyboxBk        = preset.Skybox.Bk
        sky.SkyboxDn        = preset.Skybox.Dn
        sky.SkyboxFt        = preset.Skybox.Ft
        sky.SkyboxLf        = preset.Skybox.Lf
        sky.SkyboxRt        = preset.Skybox.Rt
        sky.SkyboxUp        = preset.Skybox.Up
        sky.StarCount       = preset.Skybox.StarCount
        sky.SunAngularSize  = preset.Skybox.SunSize
        sky.MoonAngularSize = preset.Skybox.MoonSize
        sky.CelestialBodiesShown = true
        sky.Parent          = Lighting
    end

    -- Buat Atmosphere
    local atmo = Instance.new("Atmosphere")
    atmo.Name    = "KurooShaderAtmosphere"
    atmo.Density = preset.Atmosphere.Density
    atmo.Offset  = preset.Atmosphere.Offset
    atmo.Color   = preset.Atmosphere.Color
    atmo.Decay   = preset.Atmosphere.Decay
    atmo.Glare   = preset.Atmosphere.Glare
    atmo.Haze    = preset.Atmosphere.Haze
    atmo.Parent  = Lighting

    -- Buat Bloom
    local bloom = Instance.new("BloomEffect")
    bloom.Name      = "KurooShaderBloom"
    bloom.Intensity = preset.Bloom.Intensity
    bloom.Size      = preset.Bloom.Size
    bloom.Threshold = preset.Bloom.Threshold
    bloom.Parent    = Lighting

    -- Buat ColorCorrection
    local cc = Instance.new("ColorCorrectionEffect")
    cc.Name       = "KurooShaderCC"
    cc.Brightness = preset.CC.Brightness
    cc.Contrast   = preset.CC.Contrast
    cc.Saturation = preset.CC.Saturation
    cc.TintColor  = preset.CC.TintColor
    cc.Parent     = Lighting

    -- Buat SunRays
    local rays = Instance.new("SunRaysEffect")
    rays.Name      = "KurooShaderSunRays"
    rays.Intensity = preset.SunRays.Intensity
    rays.Spread    = preset.SunRays.Spread
    rays.Parent    = Lighting

    -- Buat Clouds dinamis di Terrain (jika didukung)
    local terrain = workspace:FindFirstChildOfClass("Terrain")
    if terrain and preset.Clouds then
        pcall(function()
            local clouds = Instance.new("Clouds")
            clouds.Name    = "KurooShaderClouds"
            clouds.Cover   = preset.Clouds.Cover
            clouds.Density = preset.Clouds.Density
            clouds.Color   = preset.Clouds.Color
            clouds.Enabled = true
            clouds.Parent  = terrain
        end)
    end
end

local function setWeatherMode(mode)
    local function clear3DSnowflakes()
        if Snow3D.folder then
            pcall(function() Snow3D.folder:Destroy() end)
            Snow3D.folder = nil
        end
        table.clear(Snow3D.flakes)
    end

    local function create3DSnowflakeModel(parentFolder, scale)
        local m = Instance.new("Model")
        m.Name = "Snowflake3D"
        local root = Instance.new("Part")
        root.Name = "Core"
        root.Size = Vector3.new(scale, scale * 0.14, scale * 0.14)
        root.Color = Color3.fromRGB(245, 250, 255)
        root.Material = Enum.Material.Neon
        root.Anchored = true
        root.CanCollide = false
        root.CanTouch = false
        root.CanQuery = false
        root.CastShadow = false
        root.Parent = m

        for _, deg in ipairs({ 60, -60 }) do
            local arm = root:Clone()
            arm.Name = "Arm"
            arm.Parent = m
            arm:SetAttribute("Angle", math.rad(deg))
        end

        m.PrimaryPart = root
        m.Parent = parentFolder
        return m, root
    end

    activeWeatherMode = mode
    if weatherConn then
        weatherConn:Disconnect()
        weatherConn = nil
    end
    if weatherPart then
        pcall(function() weatherPart:Destroy() end)
        weatherPart = nil
    end
    if weatherSplashPart then
        pcall(function() weatherSplashPart:Destroy() end)
        weatherSplashPart = nil
    end
    clear3DSnowflakes()

    if mode == "Normal" then
        SeasonAudio.Stop(false)
        return
    end

    local part = Instance.new("Part")
    part.Name = "KurooWeatherEmitter"
    part.Anchored = true
    part.CanCollide = false
    part.CanTouch = false
    part.CanQuery = false
    part.Transparency = 1
    part.Size = (mode == "Hujan (Rain)") and Vector3.new(105, 1, 105) or Vector3.new(85, 1, 85)
    part.Parent = workspace
    weatherPart = part

    local pe = Instance.new("ParticleEmitter")
    pe.Name = "KurooWeatherParticles"
    pe.EmissionDirection = Enum.NormalId.Bottom

    if mode == "Hujan (Rain)" then
        -- Hujan SANGAT LEBAT & TEBAL (5 emitter PC / 2 Mobile + cipratan tanah + efek becek genangan air)
        local emitterCount = isMobile and 2 or 5
        local rainRate = isMobile and 190 or 480
        local function applyRainStyle(em)
            em.EmissionDirection = Enum.NormalId.Bottom
            em.Color = ColorSequence.new(Color3.fromRGB(205, 220, 238))
            em.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1),
                NumberSequenceKeypoint.new(0.08, 0.22),
                NumberSequenceKeypoint.new(0.88, 0.25),
                NumberSequenceKeypoint.new(1, 1),
            })
            em.Size = NumberSequence.new(0.56)
            em.Squash = NumberSequence.new(3.6)
            em.Rotation = NumberRange.new(-5, 5)
            em.Speed = NumberRange.new(78, 102)
            em.Acceleration = Vector3.new(0, -48, 0)
            em.Lifetime = NumberRange.new(0.45, 0.62)
            em.Rate = rainRate
            em.SpreadAngle = Vector2.new(3.5, 3.5)
            em.LightInfluence = 0.55
            em.LightEmission = 0.16
        end
        applyRainStyle(pe)
        for idx = 2, emitterCount do
            local extra = Instance.new("ParticleEmitter")
            extra.Name = "KurooWeatherRain_" .. tostring(idx)
            applyRainStyle(extra)
            extra.Parent = part
        end

        -- Layer cipratan air & embun tipis di permukaan tanah sekitar player
        local sp = Instance.new("Part")
        sp.Name = "KurooRainSplashEmitter"
        sp.Anchored = true
        sp.CanCollide = false
        sp.CanTouch = false
        sp.CanQuery = false
        sp.Transparency = 1
        sp.Size = Vector3.new(65, 0.5, 65)
        sp.Parent = workspace
        weatherSplashPart = sp

        local spe = Instance.new("ParticleEmitter")
        spe.Name = "KurooRainSplash"
        spe.EmissionDirection = Enum.NormalId.Top
        spe.Color = ColorSequence.new(Color3.fromRGB(200, 218, 235))
        spe.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.35),
            NumberSequenceKeypoint.new(0.7, 0.65),
            NumberSequenceKeypoint.new(1, 1),
        })
        spe.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.14),
            NumberSequenceKeypoint.new(0.5, 0.28),
            NumberSequenceKeypoint.new(1, 0.08),
        })
        spe.Speed = NumberRange.new(3.5, 7.5)
        spe.Acceleration = Vector3.new(0, -24, 0)
        spe.Lifetime = NumberRange.new(0.22, 0.38)
        spe.SpreadAngle = Vector2.new(45, 45)
        spe.Rate = isMobile and 45 or 140
        spe.Parent = sp

        -- Aktifkan suara hujan deras
        SeasonAudio.Play("HeavyRain")
    elseif mode == "Snowfall (Salju)" then
        -- Built-in Roblox sparkle/snowflake texture (100% pasti tampil di semua executor!)
        pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
        pe.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
        pe.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.05),
            NumberSequenceKeypoint.new(0.85, 0.15),
            NumberSequenceKeypoint.new(1, 1),
        })
        pe.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.45),
            NumberSequenceKeypoint.new(0.5, 0.6),
            NumberSequenceKeypoint.new(1, 0.25),
        })
        pe.Speed = NumberRange.new(9, 15)
        pe.Lifetime = NumberRange.new(3.5, 5.2)
        pe.Rate = 200
        pe.SpreadAngle = Vector2.new(20, 20)
        pe.Rotation = NumberRange.new(0, 360)
        pe.RotSpeed = NumberRange.new(-70, 70)
        pe.Drag = 0
        pe.LightEmission = 0.5

        -- 3D Snowflake Crystal Models (36 keping kristal salju 3D berputar lembut di sekitar player)
        local folder = Instance.new("Folder")
        folder.Name = "KurooSnowflakes3D"
        folder.Parent = workspace
        Snow3D.folder = folder

        local cam = getCamera()
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local origin = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 20, 0)

        for i = 1, 36 do
            local scale = 0.45 + (math.random() * 0.45)
            local mdl, core = create3DSnowflakeModel(folder, scale)
            local arms = {}
            for _, c in ipairs(mdl:GetChildren()) do
                if c ~= core and c:IsA("BasePart") then
                    table.insert(arms, { part = c, ang = c:GetAttribute("Angle") or 0 })
                end
            end
            table.insert(Snow3D.flakes, {
                model = mdl,
                core = core,
                arms = arms,
                offset = Vector3.new(math.random(-42, 42), math.random(-5, 32), math.random(-42, 42)),
                fallSpeed = 4.5 + math.random() * 4.5,
                swayAmp = 1.2 + math.random() * 1.8,
                swayFreq = 0.8 + math.random() * 1.2,
                phase = math.random() * math.pi * 2,
                rotX = math.random() * math.pi * 2,
                rotY = math.random() * math.pi * 2,
                rotSpeedX = (math.random() - 0.5) * 2.2,
                rotSpeedY = (math.random() - 0.5) * 2.6,
            })
            core.CFrame = CFrame.new(origin + Snow3D.flakes[i].offset)
        end
    elseif mode == "Daun Gugur (Autumn)" then
        -- Partikel serpihan daun kering gugur + 3D Falling Dry Leaves berputar tertiup angin
        pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
        pe.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(224, 138, 44)),
            ColorSequenceKeypoint.new(0.5, Color3.fromRGB(196, 86, 32)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(148, 84, 34)),
        })
        pe.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.15),
            NumberSequenceKeypoint.new(0.85, 0.25),
            NumberSequenceKeypoint.new(1, 1),
        })
        pe.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.35),
            NumberSequenceKeypoint.new(0.5, 0.48),
            NumberSequenceKeypoint.new(1, 0.2),
        })
        pe.Speed = NumberRange.new(5, 10)
        pe.Lifetime = NumberRange.new(4.2, 6.2)
        pe.Rate = isMobile and 45 or 85
        pe.SpreadAngle = Vector2.new(32, 32)
        pe.Rotation = NumberRange.new(0, 360)
        pe.RotSpeed = NumberRange.new(-95, 95)
        pe.Drag = 0.2
        pe.LightEmission = 0.08

        local folder = Instance.new("Folder")
        folder.Name = "KurooAutumnLeaves3D"
        folder.Parent = workspace
        Snow3D.folder = folder

        local cam = getCamera()
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local origin = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 20, 0)

        -- Muat model 3D Daun Maple asli dari Roblox Catalog (1x cache, bukan kotak!)
        local MAPLE_LEAF_IDS = { 15670893188, 94252393845260, 11405577298 }
        if not Snow3D.mapleTemplates then
            Snow3D.mapleTemplates = {}
            for _, aid in ipairs(MAPLE_LEAF_IDS) do
                local ok, objs = pcall(function()
                    return game:GetObjects("rbxassetid://" .. tostring(aid))
                end)
                if ok and type(objs) == "table" and #objs > 0 then
                    local h = objs[1]:FindFirstChild("Handle", true) or objs[1]:FindFirstChildWhichIsA("BasePart", true)
                    if h and h:IsA("BasePart") then
                        local tpl = h:Clone()
                        tpl.Name = "MapleLeaf3D"
                        for _, ch in ipairs(tpl:GetChildren()) do
                            if ch:IsA("Attachment") or ch:IsA("Weld") or ch:IsA("WeldConstraint")
                                or ch:IsA("Script") or ch:IsA("LocalScript") or ch:IsA("TouchTransmitter") then
                                ch:Destroy()
                            end
                        end
                        tpl.Anchored = true
                        tpl.CanCollide = false
                        tpl.CanTouch = false
                        tpl.CanQuery = false
                        tpl.CastShadow = false
                        table.insert(Snow3D.mapleTemplates, tpl)
                    end
                    for _, o in ipairs(objs) do pcall(function() o:Destroy() end) end
                end
            end
        end

        local leafCount = isMobile and 24 or 44
        for i = 1, leafCount do
            local sc = 0.85 + math.random() * 0.6
            local leaf = nil
            if Snow3D.mapleTemplates and #Snow3D.mapleTemplates > 0 then
                local tpl = Snow3D.mapleTemplates[math.random(1, #Snow3D.mapleTemplates)]
                leaf = tpl:Clone()
                local sm = leaf:FindFirstChildOfClass("SpecialMesh")
                local curMax = math.max(leaf.Size.X, leaf.Size.Y, leaf.Size.Z, 0.15)
                local mult = (1.15 * sc) / curMax
                if sm then
                    sm.Scale = sm.Scale * mult
                else
                    leaf.Size = leaf.Size * mult
                end
                leaf.Parent = folder
            else
                -- Fallback transparan berbentuk daun maple asli (SurfaceGui)
                leaf = Instance.new("Part")
                leaf.Name = "MapleLeafCard"
                leaf.Size = Vector3.new(1.15 * sc, 1.15 * sc, 0.04)
                leaf.Transparency = 1
                leaf.Anchored = true
                leaf.CanCollide = false
                leaf.CanTouch = false
                leaf.CanQuery = false
                leaf.CastShadow = false
                for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
                    local sg = Instance.new("SurfaceGui")
                    sg.Face = face
                    sg.LightInfluence = 0.7
                    sg.Parent = leaf
                    local img = Instance.new("ImageLabel")
                    img.Size = UDim2.fromScale(1, 1)
                    img.BackgroundTransparency = 1
                    img.Image = "rbxthumb://type=Asset&id=15670893188&w=150&h=150"
                    img.ScaleType = Enum.ScaleType.Fit
                    img.Parent = sg
                end
                leaf.Parent = folder
            end

            table.insert(Snow3D.flakes, {
                model = leaf,
                core = leaf,
                arms = {},
                offset = Vector3.new(math.random(-44, 44), math.random(-4, 32), math.random(-44, 44)),
                fallSpeed = 2.6 + math.random() * 3.0,
                swayAmp = 2.4 + math.random() * 3.0,
                swayFreq = 0.9 + math.random() * 1.1,
                phase = math.random() * math.pi * 2,
                rotX = math.random() * math.pi * 2,
                rotY = math.random() * math.pi * 2,
                rotSpeedX = (math.random() - 0.5) * 3.4,
                rotSpeedY = (math.random() - 0.5) * 3.8,
            })
            leaf.CFrame = CFrame.new(origin + Snow3D.flakes[i].offset)
        end
    end

    pe.Parent = part

    local elapsed = 0
    weatherConn = RunService.RenderStepped:Connect(function(dt)
        if not weatherPart or not weatherPart.Parent then return end
        elapsed = elapsed + dt
        local cam = getCamera()
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local basePos = (root and root.Position) or (cam and cam.CFrame.Position)
        if not basePos then return end

        weatherPart.CFrame = CFrame.new(basePos.X, basePos.Y + 26, basePos.Z)
        if weatherSplashPart and weatherSplashPart.Parent then
            weatherSplashPart.CFrame = CFrame.new(basePos.X, basePos.Y - 2.6, basePos.Z)
        end

        if #Snow3D.flakes > 0 then
            for _, fl in ipairs(Snow3D.flakes) do
                fl.offset = Vector3.new(
                    fl.offset.X,
                    fl.offset.Y - (fl.fallSpeed * dt),
                    fl.offset.Z
                )
                if fl.offset.Y < -10 then
                    fl.offset = Vector3.new(math.random(-42, 42), 28 + math.random(0, 8), math.random(-42, 42))
                end
                fl.rotX = fl.rotX + fl.rotSpeedX * dt
                fl.rotY = fl.rotY + fl.rotSpeedY * dt
                local swayX = math.sin(elapsed * fl.swayFreq + fl.phase) * fl.swayAmp
                local swayZ = math.cos(elapsed * fl.swayFreq * 0.8 + fl.phase) * fl.swayAmp
                local cf = CFrame.new(basePos.X + fl.offset.X + swayX, basePos.Y + fl.offset.Y, basePos.Z + fl.offset.Z + swayZ)
                    * CFrame.Angles(fl.rotX, fl.rotY, 0)
                fl.core.CFrame = cf
                for _, a in ipairs(fl.arms) do
                    a.part.CFrame = cf * CFrame.Angles(0, 0, a.ang)
                end
            end
        end
    end)
end

-- ========== DARKNESS, FOG & CINEMATIC BORDER CONTROLLER ==========
local VisualEnv = {}
do
    local TweenService = game:GetService("TweenService")
    local CoreGui = game:GetService("CoreGui")

    local darknessLevel = 0
    local fogLevel = 0
    local borderEnabled = false
    local borderGui = nil
    local origAtmoSnap = nil -- { inst = Atmosphere, Density = number, Haze = number }

    local function getBaseLighting()
        local p = (activeSkyPreset ~= "Default") and SkyShaderPresets[activeSkyPreset] or nil
        if p then
            return p.Brightness or OriginalLightingSnapshot.Brightness,
                p.Exposure or OriginalLightingSnapshot.ExposureCompensation,
                p.Ambient or OriginalLightingSnapshot.Ambient,
                p.Outdoor or OriginalLightingSnapshot.OutdoorAmbient
        end
        return OriginalLightingSnapshot.Brightness,
            OriginalLightingSnapshot.ExposureCompensation,
            OriginalLightingSnapshot.Ambient,
            OriginalLightingSnapshot.OutdoorAmbient
    end

    function VisualEnv.SetDarkness(pct)
        darknessLevel = math.clamp(tonumber(pct) or 0, 0, 100)
        local baseBright, baseExp, baseAmb, baseOut = getBaseLighting()
        local oldCC = Lighting:FindFirstChild("KurooDarknessCC")

        if darknessLevel <= 0 then
            if oldCC then pcall(function() oldCC:Destroy() end) end
            Lighting.Brightness           = baseBright
            Lighting.ExposureCompensation = baseExp
            Lighting.Ambient              = baseAmb
            Lighting.OutdoorAmbient       = baseOut
            return
        end

        local t = darknessLevel / 100
        Lighting.Brightness           = baseBright * (1 - t)
        Lighting.ExposureCompensation = baseExp - (t * 3.8)
        Lighting.Ambient              = baseAmb:Lerp(Color3.fromRGB(0, 0, 0), t)
        Lighting.OutdoorAmbient       = baseOut:Lerp(Color3.fromRGB(0, 0, 0), t)

        local cc = oldCC
        if not cc then
            cc = Instance.new("ColorCorrectionEffect")
            cc.Name = "KurooDarknessCC"
            cc.Parent = Lighting
        end
        cc.Enabled    = true
        cc.Brightness = -(t * 0.55)
        cc.Contrast   = t * 0.14
        cc.Saturation = -(t * 0.35)
    end

    function VisualEnv.SetFog(pct)
        fogLevel = math.clamp(tonumber(pct) or 0, 0, 100)
        local customAtmo = Lighting:FindFirstChild("KurooCustomFogAtmo")

        if fogLevel <= 0 then
            if customAtmo then pcall(function() customAtmo:Destroy() end) end
            Lighting.FogStart = OriginalLightingSnapshot.FogStart
            Lighting.FogEnd   = OriginalLightingSnapshot.FogEnd
            Lighting.FogColor = OriginalLightingSnapshot.FogColor

            local activeAtmo = Lighting:FindFirstChild("KurooShaderAtmosphere")
            if activeAtmo and activeSkyPreset ~= "Default" and SkyShaderPresets[activeSkyPreset] and SkyShaderPresets[activeSkyPreset].Atmosphere then
                local a = SkyShaderPresets[activeSkyPreset].Atmosphere
                activeAtmo.Density = a.Density
                activeAtmo.Haze    = a.Haze
            elseif origAtmoSnap and origAtmoSnap.inst and origAtmoSnap.inst.Parent then
                origAtmoSnap.inst.Density = origAtmoSnap.Density
                origAtmoSnap.inst.Haze    = origAtmoSnap.Haze
            end
            origAtmoSnap = nil
            return
        end

        local t = fogLevel / 100
        Lighting.FogStart = math.max(0, math.floor(35 * (1 - t)))
        Lighting.FogEnd   = math.floor(1200 * ((1 - t) ^ 2.2) + 18)

        local atmo = Lighting:FindFirstChild("KurooShaderAtmosphere") or Lighting:FindFirstChildOfClass("Atmosphere")
        if atmo and atmo.Name ~= "KurooCustomFogAtmo" then
            if not origAtmoSnap or origAtmoSnap.inst ~= atmo then
                origAtmoSnap = { inst = atmo, Density = atmo.Density, Haze = atmo.Haze }
            end
            atmo.Density = math.clamp(0.22 + t * 0.72, 0, 0.96)
            atmo.Haze    = math.clamp(1.0 + t * 9.0, 0, 10)
        else
            if not customAtmo then
                customAtmo = Instance.new("Atmosphere")
                customAtmo.Name  = "KurooCustomFogAtmo"
                customAtmo.Color = Color3.fromRGB(175, 185, 195)
                customAtmo.Decay = Color3.fromRGB(120, 130, 145)
                customAtmo.Offset = 0.05
                customAtmo.Parent = Lighting
            end
            customAtmo.Density = math.clamp(0.22 + t * 0.72, 0, 0.96)
            customAtmo.Haze    = math.clamp(1.0 + t * 9.0, 0, 10)
        end
    end

    function VisualEnv.SetCinematicBorder(enabled, instant)
        borderEnabled = (enabled == true)
        if not borderEnabled then
            if borderGui then
                local g = borderGui
                borderGui = nil
                if instant then
                    pcall(function() g:Destroy() end)
                else
                    local top = g:FindFirstChild("TopBar")
                    local bot = g:FindFirstChild("BottomBar")
                    local ti = TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
                    if top then pcall(function() TweenService:Create(top, ti, { Size = UDim2.new(1, 0, 0, 0) }):Play() end) end
                    if bot then pcall(function() TweenService:Create(bot, ti, { Size = UDim2.new(1, 0, 0, 0) }):Play() end) end
                    task.delay(0.35, function()
                        if g and g.Parent then pcall(function() g:Destroy() end) end
                    end)
                end
            end
            return
        end

        if borderGui and borderGui.Parent then return end

        local gui = Instance.new("ScreenGui")
        gui.Name = "KurooCinematicBorder"
        gui.IgnoreGuiInset = true
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 1
        local parented = pcall(function() gui.Parent = CoreGui end)
        if not parented or not gui.Parent then
            pcall(function() gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end)
        end
        borderGui = gui

        local barHeight = 0.105

        local top = Instance.new("Frame")
        top.Name = "TopBar"
        top.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        top.BorderSizePixel = 0
        top.Active = false
        top.Position = UDim2.new(0, 0, 0, 0)
        top.Size = instant and UDim2.new(1, 0, barHeight, 0) or UDim2.new(1, 0, 0, 0)
        top.Parent = gui

        local bot = Instance.new("Frame")
        bot.Name = "BottomBar"
        bot.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        bot.BorderSizePixel = 0
        bot.Active = false
        bot.AnchorPoint = Vector2.new(0, 1)
        bot.Position = UDim2.new(0, 0, 1, 0)
        bot.Size = instant and UDim2.new(1, 0, barHeight, 0) or UDim2.new(1, 0, 0, 0)
        bot.Parent = gui

        if not instant then
            local ti = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            pcall(function() TweenService:Create(top, ti, { Size = UDim2.new(1, 0, barHeight, 0) }):Play() end)
            pcall(function() TweenService:Create(bot, ti, { Size = UDim2.new(1, 0, barHeight, 0) }):Play() end)
        end
    end

    function VisualEnv.ResetAll(instant)
        VisualEnv.SetDarkness(0)
        VisualEnv.SetFog(0)
        if instant then
            VisualEnv.SetCinematicBorder(false, true)
        end
    end
end

local function resetAllVisualShaders()
    setWeatherMode("Normal")
    applySkyShaderPreset("Default")
    VisualEnv.ResetAll(false)
    Lighting.ClockTime = OriginalLightingSnapshot.ClockTime
    Lighting.FogColor  = OriginalLightingSnapshot.FogColor
    Lighting.FogStart  = OriginalLightingSnapshot.FogStart
    Lighting.FogEnd    = OriginalLightingSnapshot.FogEnd
end

-- ========== SEASON MODE SYSTEM (CHRISTMAS WINTER: SKY + TERRAIN + PART + SNOW) ==========
local Season = {
    Active = "Normal (OFF)",
}
do
local activeSeasonMode = "Normal (OFF)"
local seasonTerrainSnapshots = {} -- [Enum.Material] = Color3
local seasonPartSnapshots = {}    -- [BasePart] = { Color = Color3, Material = Enum.Material }
local seasonGiftsFolder = nil
local seasonTaskId = 0

local function isCharacterDescendant(inst)
    local curr = inst
    while curr and curr ~= workspace do
        if curr:IsA("Model") and curr:FindFirstChildOfClass("Humanoid") then
            return true
        end
        curr = curr.Parent
    end
    return false
end

local GIFT_PALETTES = {
    { box = Color3.fromRGB(205, 28, 36),  ribbon = Color3.fromRGB(245, 200, 66) }, -- Merah + Emas
    { box = Color3.fromRGB(26, 130, 64),  ribbon = Color3.fromRGB(220, 36, 44)  }, -- Hijau Natal + Merah
    { box = Color3.fromRGB(242, 245, 250),ribbon = Color3.fromRGB(215, 26, 38)  }, -- Putih Salju + Merah
    { box = Color3.fromRGB(38, 102, 195), ribbon = Color3.fromRGB(235, 240, 250)}, -- Biru Winter + Perak
    { box = Color3.fromRGB(228, 178, 42), ribbon = Color3.fromRGB(195, 25, 34)  }, -- Emas + Merah
}

local function clearSeasonGifts()
    if seasonGiftsFolder then
        pcall(function() seasonGiftsFolder:Destroy() end)
        seasonGiftsFolder = nil
    end
end

local function createChristmasGiftModel(pos, yaw, parentFolder)
    local pal = GIFT_PALETTES[math.random(1, #GIFT_PALETTES)]
    local s = 1.9 + math.random() * 1.1 -- Ukuran 1.9 - 3.0 studs
    local h = s * (0.85 + math.random() * 0.25)

    local mdl = Instance.new("Model")
    mdl.Name = "ChristmasGift"

    local baseCF = CFrame.new(pos.X, pos.Y + (h / 2), pos.Z) * CFrame.Angles(0, yaw, 0)

    local box = Instance.new("Part")
    box.Name = "Box"
    box.Size = Vector3.new(s, h, s)
    box.CFrame = baseCF
    box.Color = pal.box
    box.Material = Enum.Material.SmoothPlastic
    box.Anchored = true
    box.CanCollide = false
    box.CanQuery = false
    box.Parent = mdl

    -- Pita melintang 2 arah
    local rib1 = Instance.new("Part")
    rib1.Name = "Ribbon1"
    rib1.Size = Vector3.new(s + 0.08, h + 0.08, s * 0.22)
    rib1.CFrame = baseCF
    rib1.Color = pal.ribbon
    rib1.Material = Enum.Material.SmoothPlastic
    rib1.Anchored = true
    rib1.CanCollide = false
    rib1.CanQuery = false
    rib1.Parent = mdl

    local rib2 = Instance.new("Part")
    rib2.Name = "Ribbon2"
    rib2.Size = Vector3.new(s * 0.22, h + 0.08, s + 0.08)
    rib2.CFrame = baseCF
    rib2.Color = pal.ribbon
    rib2.Material = Enum.Material.SmoothPlastic
    rib2.Anchored = true
    rib2.CanCollide = false
    rib2.CanQuery = false
    rib2.Parent = mdl

    -- Simpul pita (Bow) di atas kado
    for _, ang in ipairs({ 0.45, -0.45 }) do
        local bow = Instance.new("Part")
        bow.Name = "Bow"
        bow.Size = Vector3.new(s * 0.42, s * 0.16, s * 0.22)
        bow.CFrame = baseCF * CFrame.new(ang > 0 and s * 0.14 or -s * 0.14, h * 0.5 + s * 0.1, 0) * CFrame.Angles(0, 0, ang)
        bow.Color = pal.ribbon
        bow.Material = Enum.Material.Neon
        bow.Anchored = true
        bow.CanCollide = false
        bow.CanQuery = false
        bow.Parent = mdl
    end

    local glow = Instance.new("PointLight")
    glow.Color = pal.ribbon
    glow.Brightness = 0.45
    glow.Range = 7
    glow.Parent = box

    mdl.Parent = parentFolder
end

local function spawnRandomChristmasGifts(maxGifts)
    clearSeasonGifts()
    local folder = Instance.new("Folder")
    folder.Name = "KurooSeasonGifts"
    folder.Parent = workspace
    seasonGiftsFolder = folder

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local cam = getCamera()
    local center = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 10, 0)

    local rcParams = RaycastParams.new()
    rcParams.FilterType = Enum.RaycastFilterType.Exclude
    local excludeList = { folder }
    if weatherPart then table.insert(excludeList, weatherPart) end
    if Snow3D.folder then table.insert(excludeList, Snow3D.folder) end
    if char then table.insert(excludeList, char) end
    rcParams.FilterDescendantsInstances = excludeList

    local placed = {}
    local targetCount = maxGifts or 15
    local attempts = 0

    while #placed < targetCount and attempts < 140 do
        attempts = attempts + 1
        local angle = math.random() * math.pi * 2
        local dist = 18 + math.random() * 105
        local rx = center.X + math.cos(angle) * dist
        local rz = center.Z + math.sin(angle) * dist

        local hit = workspace:Raycast(Vector3.new(rx, center.Y + 90, rz), Vector3.new(0, -180, 0), rcParams)
        if hit and hit.Instance and hit.Material ~= Enum.Material.Water and hit.Normal.Y > 0.75 then
            if not isCharacterDescendant(hit.Instance) then
                local tooClose = false
                for _, p in ipairs(placed) do
                    if (p - hit.Position).Magnitude < 18 then
                        tooClose = true
                        break
                    end
                end
                if not tooClose then
                    table.insert(placed, hit.Position)
                    createChristmasGiftModel(hit.Position, math.random() * math.pi * 2, folder)
                end
            end
        end
    end
end

local SEASON_TERRAIN_SNOW_COLORS = {
    [Enum.Material.Grass]       = Color3.fromRGB(240, 246, 255), -- Sekaligus mengubah rumput 3D Terrain jadi putih salju!
    [Enum.Material.LeafyGrass]  = Color3.fromRGB(238, 245, 255),
    [Enum.Material.Ground]      = Color3.fromRGB(232, 240, 250),
    [Enum.Material.Mud]         = Color3.fromRGB(224, 234, 246),
    [Enum.Material.Sand]        = Color3.fromRGB(236, 243, 252),
    [Enum.Material.Rock]        = Color3.fromRGB(205, 218, 232),
    [Enum.Material.Slate]       = Color3.fromRGB(210, 222, 236),
    [Enum.Material.Asphalt]     = Color3.fromRGB(215, 226, 238),
    [Enum.Material.Pavement]    = Color3.fromRGB(222, 232, 244),
    [Enum.Material.CrackedLava] = Color3.fromRGB(205, 218, 232),
}

local SEASON_PART_MATERIALS = {
    [Enum.Material.Grass]      = true,
    [Enum.Material.LeafyGrass] = true,
    [Enum.Material.Ground]     = true,
    [Enum.Material.Mud]        = true,
    [Enum.Material.Sand]       = true,
    [Enum.Material.Rock]       = true,
    [Enum.Material.Slate]      = true,
}

local SEASON_PART_KEYWORDS = {
    "grass", "rumput", "leaf", "leaves", "foliage", "daun", "bush", "ground", "tanah", "dirt", "terrain", "moss",
}

local SEASON_WATER_KEYWORDS = {
    "water", "ocean", "lake", "river", "pond", "pool", "sea", "sungai", "danau", "laut", "kolam",
}

local seasonWaterPropsSnap = nil
local iceWalkPart = nil
local iceWalkConn = nil

local function isWaterPart(part)
    if not part:IsA("BasePart") or part:IsA("Terrain") then return false end
    if part.CanCollide or part.Transparency < 0.08 or part.Transparency >= 0.95 then return false end
    if isCharacterDescendant(part) then return false end
    local lower = string.lower(part.Name)
    for _, kw in ipairs(SEASON_WATER_KEYWORDS) do
        if lower:find(kw, 1, true) then
            return true
        end
    end
    return false
end

local function freezeTerrainWaterToIce(myTaskId)
    local terrain = workspace:FindFirstChildOfClass("Terrain")
    if terrain then
        if not seasonWaterPropsSnap then
            seasonWaterPropsSnap = {
                WaterColor        = terrain.WaterColor,
                WaterWaveSize     = terrain.WaterWaveSize,
                WaterWaveSpeed    = terrain.WaterWaveSpeed,
                WaterTransparency = terrain.WaterTransparency,
                WaterReflectance  = terrain.WaterReflectance,
            }
        end
        -- Bekukan air secara visual (matikan gelombang + warna biru es padat mengkilap) tanpa merusak voxel map!
        pcall(function()
            terrain.WaterWaveSize     = 0
            terrain.WaterWaveSpeed    = 0
            terrain.WaterColor        = Color3.fromRGB(195, 232, 255)
            terrain.WaterTransparency = 0.04
            terrain.WaterReflectance  = 0.85
        end)
    end

    -- Buat pijakan es padat dinamis di permukaan air agar karakter bisa langsung berjalan di atas air beku!
    if iceWalkConn then iceWalkConn:Disconnect(); iceWalkConn = nil end
    if iceWalkPart then pcall(function() iceWalkPart:Destroy() end); iceWalkPart = nil end

    local floor = Instance.new("Part")
    floor.Name = "KurooIceWalkFloor"
    floor.Anchored = true
    floor.CanCollide = true
    floor.CanTouch = false
    floor.CanQuery = false
    floor.CastShadow = false
    floor.Material = Enum.Material.Ice
    floor.Transparency = 1
    floor.Size = Vector3.new(20, 0.5, 20)
    floor.CFrame = CFrame.new(0, -10000, 0)
    floor.Parent = workspace
    iceWalkPart = floor

    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Include
    rp.FilterDescendantsInstances = terrain and { terrain } or {}
    rp.IgnoreWater = false

    iceWalkConn = RunService.Heartbeat:Connect(function()
        if not iceWalkPart or not iceWalkPart.Parent then return end
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local hum  = char and char:FindFirstChildOfClass("Humanoid")
        if not root or not hum then return end

        -- Raycast ke Terrain (termasuk Water!) dari atas karakter ke bawah
        local hit = workspace:Raycast(root.Position + Vector3.new(0, 6, 0), Vector3.new(0, -24, 0), rp)
        if hit and hit.Material == Enum.Material.Water then
            -- Posisikan lantai es tepat di permukaan air
            iceWalkPart.CFrame = CFrame.new(root.Position.X, hit.Position.Y - 0.25, root.Position.Z)
            -- Jika karakter terlanjur masuk air/berenang, angkat ke atas es!
            if hum:GetState() == Enum.HumanoidStateType.Swimming or root.Position.Y < hit.Position.Y + 1.5 then
                pcall(function()
                    root.CFrame = CFrame.new(root.Position.X, hit.Position.Y + 3.2, root.Position.Z) * (root.CFrame - root.CFrame.Position)
                    hum:ChangeState(Enum.HumanoidStateType.Running)
                end)
            end
        else
            iceWalkPart.CFrame = CFrame.new(0, -10000, 0)
        end
    end)
end

local function restoreFrozenWater(instant)
    if iceWalkConn then iceWalkConn:Disconnect(); iceWalkConn = nil end
    if iceWalkPart then pcall(function() iceWalkPart:Destroy() end); iceWalkPart = nil end

    local terrain = workspace:FindFirstChildOfClass("Terrain")
    if terrain and seasonWaterPropsSnap then
        pcall(function()
            terrain.WaterColor        = seasonWaterPropsSnap.WaterColor
            terrain.WaterWaveSize     = seasonWaterPropsSnap.WaterWaveSize
            terrain.WaterWaveSpeed    = seasonWaterPropsSnap.WaterWaveSpeed
            terrain.WaterTransparency = seasonWaterPropsSnap.WaterTransparency
            terrain.WaterReflectance  = seasonWaterPropsSnap.WaterReflectance
        end)
    end
    seasonWaterPropsSnap = nil
end

local function shouldSnowifyPart(part)
    if not part:IsA("BasePart") or part:IsA("Terrain") then return false end
    if part.Name == "KurooWeatherEmitter" or part.Transparency >= 0.95 then return false end
    if isCharacterDescendant(part) then return false end

    if SEASON_PART_MATERIALS[part.Material] then
        return true
    end

    local lower = string.lower(part.Name)
    for _, kw in ipairs(SEASON_PART_KEYWORDS) do
        if lower:find(kw, 1, true) then
            return true
        end
    end
    return false
end

local function restoreSeasonMap(instant)
    restoreFrozenWater(instant)

    local terrain = workspace:FindFirstChildOfClass("Terrain")
    if terrain then
        for mat, origColor in pairs(seasonTerrainSnapshots) do
            pcall(function()
                terrain:SetMaterialColor(mat, origColor)
            end)
        end
    end
    table.clear(seasonTerrainSnapshots)

    local count = 0
    for part, snap in pairs(seasonPartSnapshots) do
        if part and part.Parent then
            pcall(function()
                part.Material = snap.Material
                part.Color = snap.Color
                if snap.Transparency ~= nil then part.Transparency = snap.Transparency end
                if snap.CanCollide ~= nil then part.CanCollide = snap.CanCollide end
            end)
        end
        count = count + 1
        if not instant and count % 350 == 0 then
            task.wait()
        end
    end
    table.clear(seasonPartSnapshots)
end

local function disableSeasonMode(instant)
    seasonTaskId = seasonTaskId + 1
    activeSeasonMode = "Normal (OFF)"
    Season.Active = "Normal (OFF)"
    clearSeasonGifts()
    if Season._StopZoo then pcall(Season._StopZoo) end
    if Season._StopDreamcore then pcall(Season._StopDreamcore) end
    if Season._StopAmazon then pcall(Season._StopAmazon) end
    if Season._StopChina then pcall(Season._StopChina) end
    if Season._RestoreWet then pcall(Season._RestoreWet) end
    SeasonAudio.Stop(instant == true)
    VisualEnv.SetCinematicBorder(false, instant == true)
    restoreSeasonMap(instant == true)
    resetAllVisualShaders()
end

-- ===== TANAH BASAH (efek Musim Hujan: gelap + mengkilap, 100% bisa di-reset) =====
local wetGround = { Parts = {}, Terrain = {}, Conn = nil, Token = 0, S = 1 }
local WET_MATS = {
    [Enum.Material.Grass] = true, [Enum.Material.LeafyGrass] = true, [Enum.Material.Ground] = true,
    [Enum.Material.Mud] = true, [Enum.Material.Sand] = true, [Enum.Material.Sandstone] = true,
    [Enum.Material.Asphalt] = true, [Enum.Material.Pavement] = true, [Enum.Material.Cobblestone] = true,
}
local WET_TERRAIN = {
    Enum.Material.Grass, Enum.Material.LeafyGrass, Enum.Material.Ground, Enum.Material.Mud,
    Enum.Material.Sand, Enum.Material.Sandstone, Enum.Material.Rock, Enum.Material.Slate,
    Enum.Material.Asphalt, Enum.Material.Pavement, Enum.Material.Cobblestone,
}

local function wetColor(c, s)
    local k = 1 - 0.38 * s
    return Color3.new(c.R * k * 0.96, c.G * k * 0.98, c.B * k)
end

local function wetifyPart(d)
    if not d:IsA("BasePart") or d:IsA("Terrain") then return end
    if wetGround.Parts[d] or d.Transparency > 0.9 then return end
    if d:FindFirstChildOfClass("SurfaceAppearance") then return end
    local flatLarge = d.Size.Y <= 6 and d.Size.X >= 20 and d.Size.Z >= 20
    if not (WET_MATS[d.Material] or flatLarge) then return end
    if isCharacterDescendant(d) then return end
    wetGround.Parts[d] = { d.Color, d.Reflectance }
    pcall(function()
        d.Color = wetColor(d.Color, wetGround.S)
        d.Reflectance = math.clamp(math.max(d.Reflectance, 0.06 + 0.16 * wetGround.S), 0, 0.3)
    end)
end

local function restoreWetGround()
    wetGround.Token = wetGround.Token + 1
    if wetGround.Conn then wetGround.Conn:Disconnect(); wetGround.Conn = nil end
    for part, orig in pairs(wetGround.Parts) do
        if part and part.Parent then
            pcall(function()
                part.Color = orig[1]
                part.Reflectance = orig[2]
            end)
        end
    end
    local terrain = workspace:FindFirstChildOfClass("Terrain")
    if terrain then
        for mat, col in pairs(wetGround.Terrain) do
            pcall(function() terrain:SetMaterialColor(mat, col) end)
        end
    end
    wetGround = { Parts = {}, Terrain = {}, Conn = nil, Token = wetGround.Token, S = 1 }
end
Season._RestoreWet = restoreWetGround

local function applyWetGround(strength)
    restoreWetGround()
    wetGround.S = strength or 1
    local token = wetGround.Token
    local terrain = workspace:FindFirstChildOfClass("Terrain")
    if terrain then
        for _, mat in ipairs(WET_TERRAIN) do
            pcall(function()
                local orig = terrain:GetMaterialColor(mat)
                wetGround.Terrain[mat] = orig
                terrain:SetMaterialColor(mat, wetColor(orig, wetGround.S))
            end)
        end
    end
    wetGround.Conn = workspace.DescendantAdded:Connect(wetifyPart)
    task.spawn(function()
        local n = 0
        for _, d in ipairs(workspace:GetDescendants()) do
            if wetGround.Token ~= token then return end
            wetifyPart(d)
            n = n + 1
            if n % 1200 == 0 then task.wait() end
        end
    end)
end

-- ===== CHRISTMAS ZOO: 8 SNOWMAN + 5 RUSA BERJALAN + 1 RUDOLPH PENGIKUT =====
local XmasZoo = (function()
    local Z = { Folder = nil, Conn = nil, Animals = {}, Pet = nil, PetCF = nil, Params = nil, LastChar = nil }
    local rng = Random.new()
    local TAU = math.pi * 2
    local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

    local function mkPart(parent, name, size, color, mat, shape)
        local p = Instance.new("Part")
        p.Name, p.Size, p.Color = name, size, color
        p.Material = mat or Enum.Material.SmoothPlastic
        if shape then p.Shape = shape end
        p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = false, false, false, false, true
        p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
        p.Parent = parent
        return p
    end

    local function mkWeld(p0, p1, c0)
        local w = Instance.new("Weld")
        w.Part0, w.Part1, w.C0 = p0, p1, c0 or CFrame.new()
        w.Parent = p0
        return w
    end

    local function setFilter()
        local list = { Z.Folder }
        if Z.Pet then list[#list + 1] = Z.Pet end
        if LocalPlayer.Character then list[#list + 1] = LocalPlayer.Character end
        if seasonGiftsFolder then list[#list + 1] = seasonGiftsFolder end
        if Snow3D.folder then list[#list + 1] = Snow3D.folder end
        Z.Params.FilterDescendantsInstances = list
        Z.LastChar = LocalPlayer.Character
    end

    local function groundAt(x, z, refY)
        local res = workspace:Raycast(Vector3.new(x, refY + 10, z), Vector3.new(0, -140, 0), Z.Params)
        if res and res.Material ~= Enum.Material.Water then return res.Position.Y end
        return nil
    end

    local function findSpot(center, rmin, rmax)
        for _ = 1, 12 do
            local ang = rng:NextNumber(0, TAU)
            local r = rng:NextNumber(rmin, rmax)
            local x, z = center.X + math.cos(ang) * r, center.Z + math.sin(ang) * r
            local gy = groundAt(x, z, center.Y)
            if gy and math.abs(gy - center.Y) < 16 then return Vector3.new(x, gy, z) end
        end
        return nil
    end

    local function buildSnowman()
        local white, black = rgb(248, 250, 255), rgb(25, 25, 28)
        local m = Instance.new("Model")
        m.Name = "KurooSnowman"
        local base = mkPart(m, "Base", Vector3.new(3.4, 3.4, 3.4), white, Enum.Material.Snow, Enum.PartType.Ball)
        base.Anchored = true
        m.PrimaryPart = base
        local mid = mkPart(m, "Mid", Vector3.new(2.5, 2.5, 2.5), white, Enum.Material.Snow, Enum.PartType.Ball)
        mkWeld(base, mid, CFrame.new(0, 2.3, 0))
        local head = mkPart(m, "Head", Vector3.new(1.8, 1.8, 1.8), white, Enum.Material.Snow, Enum.PartType.Ball)
        mkWeld(base, head, CFrame.new(0, 4.1, 0))
        for _, s in ipairs({ -1, 1 }) do
            local eye = mkPart(m, "Eye", Vector3.new(0.2, 0.2, 0.2), black, nil, Enum.PartType.Ball)
            mkWeld(head, eye, CFrame.new(s * 0.32, 0.22, -0.8))
        end
        local nose = mkPart(m, "Nose", Vector3.new(0.9, 0.22, 0.22), rgb(255, 140, 30), nil, Enum.PartType.Cylinder)
        mkWeld(head, nose, CFrame.new(0, -0.05, -1.0) * CFrame.Angles(0, math.rad(90), 0))
        for i, y in ipairs({ 2.7, 2.3, 1.9 }) do
            local b = mkPart(m, "Button", Vector3.new(0.3, 0.3, 0.3), black, nil, Enum.PartType.Ball)
            mkWeld(base, b, CFrame.new(0, y, i == 2 and -1.2 or -1.15))
        end
        local scarf = mkPart(m, "Scarf", Vector3.new(0.4, 2.0, 2.0), rgb(210, 25, 38), Enum.Material.Fabric, Enum.PartType.Cylinder)
        mkWeld(base, scarf, CFrame.new(0, 3.45, 0) * CFrame.Angles(0, 0, math.rad(90)))
        local brim = mkPart(m, "Brim", Vector3.new(0.15, 1.9, 1.9), black, nil, Enum.PartType.Cylinder)
        mkWeld(base, brim, CFrame.new(0, 4.95, 0) * CFrame.Angles(0, 0, math.rad(90)))
        local crown = mkPart(m, "Crown", Vector3.new(1.0, 1.2, 1.2), black, nil, Enum.PartType.Cylinder)
        mkWeld(base, crown, CFrame.new(0, 5.5, 0) * CFrame.Angles(0, 0, math.rad(90)))
        for _, side in ipairs({ -1, 1 }) do
            local arm = mkPart(m, "Arm", Vector3.new(1.9, 0.18, 0.18), rgb(92, 62, 38), Enum.Material.Wood)
            mkWeld(base, arm, CFrame.new(side * 1.05, 2.7, 0) * CFrame.Angles(0, 0, side * math.rad(30)) * CFrame.new(side * 0.95, 0, 0))
        end
        return m
    end

    local function buildDeer()
        local brown, dark, cream = rgb(150, 105, 66), rgb(112, 76, 46), rgb(236, 224, 205)
        local fab, wood = Enum.Material.Fabric, Enum.Material.Wood
        local m = Instance.new("Model")
        m.Name = "KurooDeer"
        local body = mkPart(m, "Body", Vector3.new(1.4, 1.3, 2.8), brown, fab)
        body.Anchored = true
        m.PrimaryPart = body
        local neck = mkPart(m, "Neck", Vector3.new(0.6, 1.4, 0.6), brown, fab)
        mkWeld(body, neck, CFrame.new(0, 0.7, -1.25) * CFrame.Angles(math.rad(-35), 0, 0))
        local head = mkPart(m, "Head", Vector3.new(0.7, 0.7, 1.1), brown, fab)
        mkWeld(body, head, CFrame.new(0, 1.35, -2.1) * CFrame.Angles(math.rad(15), 0, 0))
        local nose = mkPart(m, "Nose", Vector3.new(0.28, 0.28, 0.28), rgb(20, 20, 20), nil, Enum.PartType.Ball)
        mkWeld(head, nose, CFrame.new(0, -0.05, -0.6))
        for _, s in ipairs({ -1, 1 }) do
            local ear = mkPart(m, "Ear", Vector3.new(0.12, 0.5, 0.28), dark, fab)
            mkWeld(head, ear, CFrame.new(s * 0.38, 0.4, 0.25) * CFrame.Angles(0, 0, -s * math.rad(35)))
            local ant = mkPart(m, "Antler", Vector3.new(0.1, 1.1, 0.1), rgb(205, 185, 150), wood)
            mkWeld(head, ant, CFrame.new(s * 0.22, 0.85, 0.1) * CFrame.Angles(0, 0, -s * math.rad(18)))
            local br = mkPart(m, "AntlerBranch", Vector3.new(0.08, 0.55, 0.08), rgb(205, 185, 150), wood)
            mkWeld(head, br, CFrame.new(s * 0.34, 0.95, -0.1) * CFrame.Angles(math.rad(-30), 0, -s * math.rad(50)))
        end
        local tail = mkPart(m, "Tail", Vector3.new(0.3, 0.4, 0.25), cream, fab)
        mkWeld(body, tail, CFrame.new(0, 0.4, 1.45))
        local legs = {}
        for _, dx in ipairs({ -0.5, 0.5 }) do
            for _, dz in ipairs({ -1.0, 1.0 }) do
                local leg = mkPart(m, "Leg", Vector3.new(0.32, 1.8, 0.32), dark, fab)
                legs[#legs + 1] = { W = mkWeld(body, leg), dx = dx, dz = dz, hy = -0.65, len = 1.8 }
            end
        end
        return m, legs, 2.45
    end

    local function buildPetRudolph()
        local m = Instance.new("Model")
        m.Name = "KurooRudolph"
        local body = mkPart(m, "Body", Vector3.new(1.5, 1.05, 2.1), rgb(125, 82, 50), Enum.Material.Fabric)
        body.Anchored = true
        local head = mkPart(m, "Head", Vector3.new(0.78, 0.78, 0.88), rgb(135, 90, 56), Enum.Material.Fabric)
        head.Anchored = true
        local nose = mkPart(m, "Nose", Vector3.new(0.3, 0.3, 0.3), rgb(230, 20, 30), Enum.Material.Neon, Enum.PartType.Ball)
        nose.Anchored = true
        local pl = Instance.new("PointLight")
        pl.Color, pl.Range, pl.Brightness = rgb(255, 50, 50), 6, 1.8
        pl.Parent = nose
        for i, side in ipairs({ -1, 1 }) do
            local ant = mkPart(m, "Antler" .. i, Vector3.new(0.14, 0.7, 0.14), rgb(95, 65, 38), Enum.Material.Wood)
            ant.Anchored = true
            ant:SetAttribute("Side", side)
        end
        for i, dx in ipairs({ -0.52, 0.52 }) do
            for j, dz in ipairs({ -0.75, 0.75 }) do
                local leg = mkPart(m, "Leg" .. i .. j, Vector3.new(0.22, 0.95, 0.22), rgb(100, 68, 42), Enum.Material.Fabric)
                leg.Anchored = true
                leg:SetAttribute("DX", dx)
                leg:SetAttribute("DZ", dz)
            end
        end
        m.PrimaryPart = body
        return m
    end

    local function poseAnimal(a)
        local bob = math.sin(a.Phase * 2) * 0.05 * a.Mv
        for _, l in ipairs(a.Legs) do
            local off = ((l.dx * l.dz) > 0) and 0 or math.pi
            local ang = math.sin(a.Phase + off) * a.Amp * a.Mv
            l.W.C0 = CFrame.new(l.dx, l.hy, l.dz) * CFrame.Angles(ang, 0, 0) * CFrame.new(0, -l.len / 2, 0)
        end
        a.Model:PivotTo(CFrame.new(a.Pos.X, a.Pos.Y + a.BodyH + bob, a.Pos.Z) * CFrame.Angles(0, a.Yaw, 0))
    end

    local function placeAnimal(a, center)
        local spot = findSpot(center, 22, 85)
        if not spot then return false end
        a.Pos, a.GroundY, a.Good = spot, spot.Y, spot
        a.Yaw = rng:NextNumber(0, TAU)
        a.State, a.Timer, a.Mv = "idle", rng:NextNumber(0.5, 3.5), 0
        return true
    end

    local function stepAnimal(a, dt, t, ppos)
        if not a.Model.Parent then return end
        if ppos and (a.Pos - ppos).Magnitude > 170 then
            if placeAnimal(a, ppos) then poseAnimal(a) end
            return
        end
        if a.State == "idle" then
            a.Timer = a.Timer - dt
            if a.Timer <= 0 then
                local picked = false
                for _ = 1, 6 do
                    local ang = rng:NextNumber(0, TAU)
                    local dist = rng:NextNumber(8, 24)
                    local tx, tz = a.Pos.X + math.cos(ang) * dist, a.Pos.Z + math.sin(ang) * dist
                    local gy = groundAt(tx, tz, a.Pos.Y)
                    if gy and math.abs(gy - a.Pos.Y) < 6 then
                        a.Target, a.State, picked = Vector3.new(tx, gy, tz), "walk", true
                        break
                    end
                end
                if not picked then a.Timer = 1.5 end
            end
        else
            local to = Vector3.new(a.Target.X - a.Pos.X, 0, a.Target.Z - a.Pos.Z)
            if to.Magnitude < 1.2 then
                a.State, a.Timer = "idle", rng:NextNumber(2.0, 6.0)
            else
                local dir = to.Unit
                local want = math.atan2(-dir.X, -dir.Z)
                local diff = (want - a.Yaw + math.pi) % TAU - math.pi
                a.Yaw = a.Yaw + math.clamp(diff, -3 * dt, 3 * dt)
                if math.abs(diff) < 1.2 then
                    local fx, fz = -math.sin(a.Yaw), -math.cos(a.Yaw)
                    a.Pos = Vector3.new(a.Pos.X + fx * a.Speed * dt, a.Pos.Y, a.Pos.Z + fz * a.Speed * dt)
                end
            end
        end
        if t - a.LastRay > 0.1 then
            a.LastRay = t
            local gy = groundAt(a.Pos.X, a.Pos.Z, a.Pos.Y)
            if gy and math.abs(gy - a.GroundY) < 7 then
                a.GroundY, a.Good = gy, a.Pos
            elseif a.Good then
                a.Pos, a.State, a.Timer = a.Good, "idle", 1
            end
        end
        a.Pos = Vector3.new(a.Pos.X, a.Pos.Y + (a.GroundY - a.Pos.Y) * math.min(dt * 10, 1), a.Pos.Z)
        a.Mv = a.Mv + (((a.State == "walk") and 1 or 0) - a.Mv) * math.min(dt * 8, 1)
        a.Phase = a.Phase + dt * a.Speed * 1.5 * (0.2 + 0.8 * a.Mv)
        poseAnimal(a)
    end

    local function updatePet(t, dt)
        local m = Z.Pet
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local body = m and m:FindFirstChild("Body")
        if not (root and body) then return end
        local targetCf = root.CFrame * CFrame.new(3.2, 0, 3.5)
        local cur = Z.PetCF or body.CFrame
        local alpha = 1 - math.exp(-dt * 3.2)
        local newPos = cur.Position:Lerp(targetCf.Position, alpha)
        local lookDir = targetCf.Position - newPos
        local flat = Vector3.new(lookDir.X, 0, lookDir.Z)
        local facing = flat.Magnitude > 0.1 and CFrame.lookAt(newPos, newPos + flat) or CFrame.new(newPos)
        local bob = math.sin(t * 4) * 0.08
        local finalCf = facing * CFrame.new(0, 1.5 + bob, 0)
        Z.PetCF = finalCf
        body.CFrame = finalCf
        local head = m:FindFirstChild("Head")
        if head then head.CFrame = finalCf * CFrame.new(0, 0.55, -1.25) end
        local nose = m:FindFirstChild("Nose")
        if nose then nose.CFrame = finalCf * CFrame.new(0, 0.5, -1.7) end
        for i = 1, 2 do
            local ant = m:FindFirstChild("Antler" .. i)
            if ant then
                local side = ant:GetAttribute("Side") or 1
                ant.CFrame = finalCf * CFrame.new(0.25 * side, 0.98, -1.25) * CFrame.Angles(math.rad(20 * side), 0, math.rad(25 * side))
            end
        end
        for i = 1, 2 do
            for j = 1, 2 do
                local leg = m:FindFirstChild("Leg" .. i .. j)
                if leg then
                    local dx, dz = leg:GetAttribute("DX") or 0, leg:GetAttribute("DZ") or 0
                    local step = math.sin(t * 6 + (dx + dz) * 2) * 0.15
                    leg.CFrame = finalCf * CFrame.new(dx, -0.52 + math.abs(step), dz)
                end
            end
        end
    end

    function Z.Stop()
        if Z.Conn then Z.Conn:Disconnect(); Z.Conn = nil end
        if Z.Folder then pcall(function() Z.Folder:Destroy() end); Z.Folder = nil end
        if Z.Pet then pcall(function() Z.Pet:Destroy() end); Z.Pet = nil end
        Z.Animals, Z.PetCF = {}, nil
    end

    function Z.Start()
        Z.Stop()
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not root then return end
        Z.Folder = Instance.new("Folder")
        Z.Folder.Name = "KurooSnowZoo"
        Z.Folder.Parent = workspace
        Z.Params = RaycastParams.new()
        Z.Params.FilterType = Enum.RaycastFilterType.Exclude
        Z.Params.RespectCanCollide = true
        setFilter()

        local c = root.Position
        for _ = 1, 8 do
            local spot = findSpot(c, 12, 75)
            if spot then
                local sm = buildSnowman()
                local dx, dz = c.X - spot.X, c.Z - spot.Z
                sm:PivotTo(CFrame.new(spot.X, spot.Y + 1.6, spot.Z) * CFrame.Angles(0, math.atan2(-dx, -dz) + rng:NextNumber(-0.5, 0.5), 0))
                sm.Parent = Z.Folder
            end
        end
        for _ = 1, 5 do
            local m, legs, h = buildDeer()
            local a = { Model = m, Legs = legs, BodyH = h, Phase = 0, Mv = 0, LastRay = 0, Speed = 7.5, Amp = 0.6 }
            if placeAnimal(a, c) then
                m.Parent = Z.Folder
                poseAnimal(a)
                Z.Animals[#Z.Animals + 1] = a
            else
                m:Destroy()
            end
        end

        local t0 = os.clock()
        Z.Conn = RunService.Heartbeat:Connect(function(dt)
            dt = math.min(dt, 0.1)
            local now = os.clock()
            if LocalPlayer.Character ~= Z.LastChar then setFilter() end
            local r = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local ppos = r and r.Position
            for _, a in ipairs(Z.Animals) do
                pcall(stepAnimal, a, dt, now, ppos)
            end
        end)
    end
    return Z
end)()
Season._StopZoo = XmasZoo.Stop

-- ===== DREAMCORE SYSTEM: BUNGA MAWAR 3D SELURUH MAP + FOG BAWAAN + ENTITY 3X =====
local DreamcoreSys = (function()
    local D = {
        Folder = nil,
        Conn = nil,
        Flowers = {},
        RoseTemplate = nil,
        Entity = nil,
        EntityPos = nil,
        EntityAngle = 0,
        EntityRelocating = false,
        Params = nil,
        LastChar = nil,
        Active = false,
    }
    local rng = Random.new()
    local TAU = math.pi * 2

    -- Asset 3D Red Rose asli dari Roblox Catalog (di-load sekali & di-clone ke seluruh map!)
    local ROSE_ASSET_IDS = { 15142682146, 5945286947, 8592703489 }

    local function getRoseTemplate()
        if D.RoseTemplate ~= nil then
            return D.RoseTemplate or nil
        end
        D.RoseTemplate = false
        for _, aid in ipairs(ROSE_ASSET_IDS) do
            local ok, objs = pcall(function()
                return game:GetObjects("rbxassetid://" .. tostring(aid))
            end)
            if ok and type(objs) == "table" and #objs > 0 then
                local root = objs[1]
                local handle = root:FindFirstChild("Handle", true) or root:FindFirstChildWhichIsA("BasePart", true)
                if handle and handle:IsA("BasePart") then
                    local tpl = handle:Clone()
                    tpl.Name = "DreamRoseMesh"
                    for _, ch in ipairs(tpl:GetChildren()) do
                        if ch:IsA("Attachment") or ch:IsA("Weld") or ch:IsA("WeldConstraint")
                            or ch:IsA("Script") or ch:IsA("LocalScript") or ch:IsA("TouchTransmitter") then
                            ch:Destroy()
                        end
                    end
                    tpl.Anchored = true
                    tpl.CanCollide = false
                    tpl.CanTouch = false
                    tpl.CanQuery = false
                    tpl.CastShadow = false
                    D.RoseTemplate = tpl
                end
                for _, o in ipairs(objs) do pcall(function() o:Destroy() end) end
                if D.RoseTemplate then break end
            end
        end
        return D.RoseTemplate or nil
    end

    local function updateFilter()
        if not D.Params then return end
        local list = {}
        if D.Folder then list[#list + 1] = D.Folder end
        if LocalPlayer.Character then list[#list + 1] = LocalPlayer.Character end
        if weatherPart then list[#list + 1] = weatherPart end
        if Snow3D.folder then list[#list + 1] = Snow3D.folder end
        D.Params.FilterDescendantsInstances = list
        D.LastChar = LocalPlayer.Character
    end

    local function raycastGround(x, z, refY, maxSlope, terrainOnly)
        if not D.Params then return nil end
        local hit = workspace:Raycast(Vector3.new(x, refY + 140, z), Vector3.new(0, -320, 0), D.Params)
        if hit and hit.Instance and hit.Material ~= Enum.Material.Water and hit.Normal.Y > (maxSlope or 0.62) then
            if terrainOnly and not hit.Instance:IsA("Terrain") then
                return nil
            end
            if not isCharacterDescendant(hit.Instance) then
                return hit.Position, hit.Normal
            end
        end
        return nil
    end

    -- Bangun 1 Bunga Mawar 3D (pakai Mesh 3D Mawar asli Catalog, fallback mawar 3D merah berlapis)
    local function buildFlowerModel(parentFolder, roseTpl)
        local sc = 0.85 + rng:NextNumber(0, 0.5)
        if roseTpl then
            local p = roseTpl:Clone()
            p.Name = "KurooDreamRose"
            local sm = p:FindFirstChildOfClass("SpecialMesh")
            local targetH = 2.6 * sc
            local curMax = math.max(p.Size.X, p.Size.Y, p.Size.Z, 0.2)
            local mult = (targetH / curMax)
            if sm then
                sm.Scale = sm.Scale * mult
            else
                p.Size = p.Size * mult
            end
            p.Parent = parentFolder
            return {
                kind = "mesh",
                part = p,
                height = 1.45 * sc,
                pos = Vector3.new(0, -10000, 0),
            }
        end

        -- Fallback mawar merah 3D berlapis (tangkai + daun + kuntum mawar merah)
        local m = Instance.new("Model")
        m.Name = "KurooDreamRose"
        local stem = Instance.new("Part")
        stem.Size = Vector3.new(0.12 * sc, 2.0 * sc, 0.12 * sc)
        stem.Color = Color3.fromRGB(48, 128, 56)
        stem.Material = Enum.Material.SmoothPlastic
        stem.Anchored = true; stem.CanCollide = false; stem.CanTouch = false; stem.CanQuery = false; stem.CastShadow = false
        stem.Parent = m

        local bud = Instance.new("Part")
        bud.Shape = Enum.PartType.Ball
        bud.Size = Vector3.new(0.85 * sc, 0.72 * sc, 0.85 * sc)
        bud.Color = Color3.fromRGB(198, 22, 46)
        bud.Material = Enum.Material.SmoothPlastic
        bud.Anchored = true; bud.CanCollide = false; bud.CanTouch = false; bud.CanQuery = false; bud.CastShadow = false
        bud.Parent = m

        local inner = Instance.new("Part")
        inner.Shape = Enum.PartType.Ball
        inner.Size = Vector3.new(0.52 * sc, 0.56 * sc, 0.52 * sc)
        inner.Color = Color3.fromRGB(145, 10, 28)
        inner.Material = Enum.Material.SmoothPlastic
        inner.Anchored = true; inner.CanCollide = false; inner.CanTouch = false; inner.CanQuery = false; inner.CastShadow = false
        inner.Parent = m

        m.PrimaryPart = stem
        m.Parent = parentFolder
        return {
            kind = "fallback",
            model = m,
            stem = stem,
            bud = bud,
            inner = inner,
            scale = sc,
            pos = Vector3.new(0, -10000, 0),
        }
    end

    local function placeFlower(fl, pos, yaw)
        fl.pos = pos
        if fl.kind == "mesh" then
            fl.part.CFrame = CFrame.new(pos.X, pos.Y + fl.height, pos.Z) * CFrame.Angles(0, yaw, 0)
        else
            local sc = fl.scale
            local baseCF = CFrame.new(pos.X, pos.Y + (1.0 * sc), pos.Z) * CFrame.Angles(0, yaw, 0)
            fl.stem.CFrame = baseCF
            fl.bud.CFrame = baseCF * CFrame.new(0, 1.05 * sc, 0)
            fl.inner.CFrame = baseCF * CFrame.new(0, 1.18 * sc, 0)
        end
    end

    local function spawnFlowerAround(fl, centerPos, minR, maxR)
        for _ = 1, 10 do
            local ang = rng:NextNumber(0, TAU)
            local dist = rng:NextNumber(minR, maxR)
            local tx = centerPos.X + math.cos(ang) * dist
            local tz = centerPos.Z + math.sin(ang) * dist
            -- Khusus Terrain saja (tidak tumbuh di atas part/rumah/jembatan!)
            local gpos = raycastGround(tx, tz, centerPos.Y, 0.62, true)
            if gpos then
                placeFlower(fl, gpos, rng:NextNumber(0, TAU))
                return true
            end
        end
        return false
    end

    -- Entity Avatar "creepy black thin" (Bundle 205811870910940) — diperbesar 3x!
    local function buildBlackEntity(parentFolder)
        local model = nil

        local okModel, created = pcall(function()
            local desc = Instance.new("HumanoidDescription")
            desc.Head     = 75420032360834   -- creepy black thin - Dynamic Head
            desc.Torso    = 78346198466664   -- creepy black thin - Torso
            desc.LeftArm  = 88622514893331   -- creepy black thin - Left Arm
            desc.RightArm = 136016534809267  -- creepy black thin - Right Arm
            desc.LeftLeg  = 77617831382109   -- creepy black thin - Left Leg
            desc.RightLeg = 85691659515653   -- creepy black thin - Right Leg
            desc.HeightScale     = 1.0
            desc.WidthScale      = 1.0
            desc.DepthScale      = 1.0
            desc.HeadScale       = 1.0
            desc.ProportionScale = 1.0
            desc.BodyTypeScale   = 1.0
            return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
        end)

        if okModel and created then
            model = created
            model.Name = "KurooDreamEntity"
            -- Pertahankan tekstur asli wajah & tubuh bundle "creepy black thin", hanya bersihkan script & collision!
            for _, inst in ipairs(model:GetDescendants()) do
                if inst:IsA("Script") or inst:IsA("LocalScript") then
                    pcall(function() inst:Destroy() end)
                elseif inst:IsA("Humanoid") then
                    inst.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
                    inst.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
                    inst.PlatformStand = true
                elseif inst:IsA("BasePart") then
                    inst.CanCollide = false
                    inst.CanTouch = false
                    inst.CanQuery = false
                    inst.CastShadow = true
                    if inst.Name == "HumanoidRootPart" then
                        inst.Transparency = 1
                        inst.Anchored = true
                    else
                        inst.Anchored = false
                    end
                end
            end

            local hrp = model:FindFirstChild("HumanoidRootPart")
            if hrp then model.PrimaryPart = hrp end

            -- Perbesar ukuran entity 3 kali lipat!
            local okScale = pcall(function()
                model:ScaleTo(3.0)
            end)
            if not okScale then
                local hum = model:FindFirstChildOfClass("Humanoid")
                if hum then
                    for _, scName in ipairs({ "BodyHeightScale", "BodyWidthScale", "BodyDepthScale", "HeadScale" }) do
                        local nv = hum:FindFirstChild(scName)
                        if nv and nv:IsA("NumberValue") then nv.Value = nv.Value * 3.0 end
                    end
                end
            end
        else
            -- Fallback jika API bundle sedang gangguan
            model = Instance.new("Model")
            model.Name = "KurooDreamEntity"
            local blackCol = Color3.fromRGB(5, 5, 7)
            local hrp = Instance.new("Part")
            hrp.Name = "HumanoidRootPart"
            hrp.Size = Vector3.new(2, 2, 1)
            hrp.Transparency = 1
            hrp.Anchored = true
            hrp.CanCollide = false
            hrp.CanQuery = false
            hrp.Parent = model
            model.PrimaryPart = hrp

            local function mkSmooth(nm, sz, rel, shape)
                local p = Instance.new("Part")
                p.Name = nm
                p.Size = sz
                if shape then p.Shape = shape end
                p.Color = blackCol
                p.Material = Enum.Material.SmoothPlastic
                p.CanCollide = false
                p.CanTouch = false
                p.CanQuery = false
                p.Parent = model
                local w = Instance.new("Weld")
                w.Part0 = hrp
                w.Part1 = p
                w.C0 = rel
                w.Parent = p
                return p
            end

            mkSmooth("Head", Vector3.new(2.2, 2.5, 2.2), CFrame.new(0, 7.6, 0), Enum.PartType.Ball)
            mkSmooth("UpperTorso", Vector3.new(2.6, 5.2, 1.4), CFrame.new(0, 3.2, 0), Enum.PartType.Ball)
            mkSmooth("LeftLeg", Vector3.new(8.2, 1.1, 1.1), CFrame.new(-0.85, -2.8, 0) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
            mkSmooth("RightLeg", Vector3.new(8.2, 1.1, 1.1), CFrame.new(0.85, -2.8, 0) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
            mkSmooth("LeftArm", Vector3.new(7.8, 0.9, 0.9), CFrame.new(-2.0, 1.8, 0) * CFrame.Angles(0, 0, math.rad(86)), Enum.PartType.Cylinder)
            mkSmooth("RightArm", Vector3.new(7.8, 0.9, 0.9), CFrame.new(2.0, 1.8, 0) * CFrame.Angles(0, 0, math.rad(94)), Enum.PartType.Cylinder)
        end

        -- Aura asap gelap halus di sekitar entity 3x
        local torso = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model.PrimaryPart
        local aura = nil
        if torso then
            aura = Instance.new("ParticleEmitter")
            aura.Name = "EntityShadowAura"
            aura.Texture = "rbxasset://textures/particles/smoke_main.dds"
            aura.Color = ColorSequence.new(Color3.fromRGB(6, 6, 10))
            aura.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1),
                NumberSequenceKeypoint.new(0.3, 0.62),
                NumberSequenceKeypoint.new(1, 1),
            })
            aura.Size = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 4.0),
                NumberSequenceKeypoint.new(1, 8.5),
            })
            aura.Lifetime = NumberRange.new(1.5, 2.5)
            aura.Rate = 8
            aura.Speed = NumberRange.new(0.6, 1.8)
            aura.SpreadAngle = Vector2.new(35, 35)
            aura.Parent = torso
        end

        model.Parent = parentFolder

        -- Hitung offset kaki agar berdiri pas menapak di atas terrain setelah di-scale 3x
        local okBB, bbCF, bbSize = pcall(function() return model:GetBoundingBox() end)
        local pivotYOffset = 8.5
        if okBB and bbCF and bbSize and model.PrimaryPart then
            local bottomY = bbCF.Position.Y - (bbSize.Y * 0.5)
            pivotYOffset = math.max(2.5, model.PrimaryPart.Position.Y - bottomY)
        end

        local visParts = {}
        for _, p in ipairs(model:GetDescendants()) do
            if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
                visParts[#visParts + 1] = p
            end
        end

        return {
            model = model,
            visParts = visParts,
            aura = aura,
            yOffset = pivotYOffset,
        }
    end

    local function setEntityPose(groundPos, lookAtPos)
        if not D.Entity or not D.Entity.model or not D.Entity.model.Parent then return end
        local dx = lookAtPos.X - groundPos.X
        local dz = lookAtPos.Z - groundPos.Z
        local yaw = math.atan2(-dx, -dz)
        local rootCF = CFrame.new(groundPos.X, groundPos.Y + D.Entity.yOffset, groundPos.Z) * CFrame.Angles(0, yaw, 0)
        pcall(function()
            D.Entity.model:PivotTo(rootCF)
        end)
    end

    local function setEntityTransparency(alpha)
        if not D.Entity then return end
        for _, p in ipairs(D.Entity.visParts) do
            if p and p.Parent then
                p.Transparency = alpha
            end
        end
    end

    local function relocateEntity(playerPos, avoidPrevAngle)
        if not D.Entity then return false end
        for _ = 1, 22 do
            local ang = rng:NextNumber(0, TAU)
            if avoidPrevAngle and D.EntityAngle then
                local diff = math.abs(((ang - D.EntityAngle + math.pi) % TAU) - math.pi)
                if diff < 1.1 then
                    ang = (D.EntityAngle + rng:NextNumber(1.4, TAU - 1.4)) % TAU
                end
            end
            -- Spawn random di kejauhan (175 - 255 studs, di atas batas dekat 150 studs)
            local dist = rng:NextNumber(175, 255)
            local tx = playerPos.X + math.cos(ang) * dist
            local tz = playerPos.Z + math.sin(ang) * dist
            local gpos = raycastGround(tx, tz, playerPos.Y, 0.5)
            if gpos then
                D.EntityPos = gpos
                D.EntityAngle = ang
                setEntityPose(gpos, playerPos)
                setEntityTransparency(0)
                if D.Entity.aura then D.Entity.aura.Enabled = true end
                return true
            end
        end
        local ang = ((D.EntityAngle or 0) + rng:NextNumber(1.6, 4.6)) % TAU
        local dist = rng:NextNumber(180, 240)
        local gpos = Vector3.new(playerPos.X + math.cos(ang) * dist, playerPos.Y - 3, playerPos.Z + math.sin(ang) * dist)
        D.EntityPos = gpos
        D.EntityAngle = ang
        setEntityPose(gpos, playerPos)
        setEntityTransparency(0)
        if D.Entity.aura then D.Entity.aura.Enabled = true end
        return true
    end

    function D.Stop()
        D.Active = false
        D.EntityRelocating = false
        if D.Conn then pcall(function() D.Conn:Disconnect() end); D.Conn = nil end
        if D.Folder then pcall(function() D.Folder:Destroy() end); D.Folder = nil end
        table.clear(D.Flowers)
        D.Entity = nil
        D.EntityPos = nil
        D.Params = nil
        D.LastChar = nil
    end

    function D.Start()
        D.Stop()
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local cam = getCamera()
        local origin = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 10, 0)

        D.Active = true
        local folder = Instance.new("Folder")
        folder.Name = "KurooDreamcoreWorld"
        folder.Parent = workspace
        D.Folder = folder

        D.Params = RaycastParams.new()
        D.Params.FilterType = Enum.RaycastFilterType.Exclude
        D.Params.RespectCanCollide = false
        updateFilter()

        -- 1. Spawn Bunga Mawar 3D Dinamis di seluruh map/terrain (async agar UI tidak freeze saat load asset 1x)
        task.spawn(function()
            local roseTpl = getRoseTemplate()
            if not D.Active or not D.Folder or not D.Folder.Parent then return end
            local rNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local curOrigin = (rNow and rNow.Position) or origin
            local flowerCount = isMobile and 36 or 64
            for _ = 1, flowerCount do
                if not D.Active then return end
                local fl = buildFlowerModel(folder, roseTpl)
                spawnFlowerAround(fl, curOrigin, 8, 120)
                D.Flowers[#D.Flowers + 1] = fl
            end
        end)

        -- 2. Spawn Entity Avatar "creepy black thin" (3x lebih besar) secara async
        task.spawn(function()
            if not D.Active or not D.Folder or not D.Folder.Parent then return end
            D.Entity = buildBlackEntity(folder)
            if not D.Active then return end
            local rNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local curOrigin = (rNow and rNow.Position) or origin
            relocateEntity(curOrigin, false)
        end)

        local flowerCheckAccum = 0
        local flowerCursor = 1

        D.Conn = RunService.Heartbeat:Connect(function(dt)
            if not D.Active or not D.Folder or not D.Folder.Parent then return end
            dt = math.min(dt, 0.1)

            if LocalPlayer.Character ~= D.LastChar then
                updateFilter()
            end

            local r = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local ppos = (r and r.Position) or (getCamera() and getCamera().CFrame.Position)
            if not ppos then return end

            -- Recycle bunga mawar yang tertinggal jauh (> 128 studs) ke area baru di seluruh map
            flowerCheckAccum = flowerCheckAccum + dt
            if flowerCheckAccum >= 0.25 and #D.Flowers > 0 then
                flowerCheckAccum = 0
                local batch = math.min(7, #D.Flowers)
                for _ = 1, batch do
                    local fl = D.Flowers[flowerCursor]
                    flowerCursor = (flowerCursor % #D.Flowers) + 1
                    if fl and (fl.pos - ppos).Magnitude > 128 then
                        spawnFlowerAround(fl, ppos, 26, 120)
                    end
                end
            end

            -- Update Entity Hitam 3x: selalu menatap player, hilang & pindah tempat jika jarak < 150 studs!
            if D.Entity and D.EntityPos and not D.EntityRelocating then
                local distToEntity = (D.EntityPos - ppos).Magnitude
                if distToEntity < 150 or distToEntity > 360 then
                    D.EntityRelocating = true
                    task.spawn(function()
                        if D.Entity and D.Entity.aura then
                            pcall(function() D.Entity.aura:Emit(16) end)
                            D.Entity.aura.Enabled = false
                        end
                        for step = 1, 4 do
                            if not D.Active then return end
                            setEntityTransparency(step * 0.25)
                            task.wait(0.03)
                        end
                        setEntityTransparency(1)
                        task.wait(0.35)
                        if not D.Active then return end
                        local rNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                        local curP = (rNow and rNow.Position) or ppos
                        relocateEntity(curP, true)
                        D.EntityRelocating = false
                    end)
                else
                    setEntityPose(D.EntityPos, ppos)
                end
            end
        end)
    end

    return D
end)()
Season._StopDreamcore = DreamcoreSys.Stop

-- ===== HUTAN AMAZON SYSTEM: SEMAK & RUMPUT TINGGI + BUAYA AIR (KILL) + ULAR BERGERAK =====
local AmazonSys = (function()
    local A = {
        Folder = nil,
        Conn = nil,
        Bushes = {},
        Snakes = {},
        Crocs = {},
        TerrainParams = nil,
        WaterParams = nil,
        Active = false,
        LastKillTime = 0,
    }
    local rng = Random.new()
    local TAU = math.pi * 2

    local BUSH_COLORS = {
        Color3.fromRGB(34, 112, 54),
        Color3.fromRGB(46, 134, 62),
        Color3.fromRGB(28, 96, 52),
        Color3.fromRGB(56, 146, 72),
        Color3.fromRGB(38, 118, 74),
    }

    local function raycastTerrainLand(x, z, refY)
        if not A.TerrainParams then return nil end
        local hit = workspace:Raycast(Vector3.new(x, refY + 140, z), Vector3.new(0, -320, 0), A.TerrainParams)
        if hit and hit.Instance and hit.Instance:IsA("Terrain") and hit.Material ~= Enum.Material.Water and hit.Normal.Y > 0.6 then
            return hit.Position
        end
        return nil
    end

    local function raycastTerrainWater(x, z, refY)
        if not A.WaterParams then return nil end
        local hit = workspace:Raycast(Vector3.new(x, refY + 140, z), Vector3.new(0, -320, 0), A.WaterParams)
        if hit and hit.Instance and hit.Instance:IsA("Terrain") and hit.Material == Enum.Material.Water then
            return hit.Position
        end
        return nil
    end

    -- ===== LOADER MODEL 3D ASLI CREATOR STORE (Buaya, Ular, Semak, Rumput Tinggi) =====
    local MODEL_IDS = {
        Croc  = { 9409087825, 14194816286, 9716872760 },          -- Saltwater Crocodile / American Alligator / Nile Crocodile
        Snake = { 4816032095, 132922742857077 },                  -- Green Anaconda (Large Snake)
        Bush  = { 14161520172, 6529890614, 9187118377, 11695478209 }, -- Realistic Bush / Fern Bush 3D
        Grass = { 128368650541272, 117827017412950, 72122300124179, 4655066889 }, -- Tall Grass 3D Mesh
    }
    A.TplCache = A.TplCache or {}

    local HEAD_KEYWORDS = { "head", "jaw", "snout", "mouth", "teeth", "tooth", "eye", "nose" }

    local function isFlatPanel(p)
        if p.ClassName ~= "Part" then return false end
        if p:FindFirstChildWhichIsA("DataModelMesh") then return false end
        local s = p.Size
        return math.min(s.X, s.Y, s.Z) < 0.3 and math.max(s.X, s.Y, s.Z) > 2.5
    end

    local function manualScale(model, root, factor)
        local rootCF = root.CFrame
        for _, p in ipairs(model:GetDescendants()) do
            if p:IsA("BasePart") and p ~= root then
                local rel = rootCF:ToObjectSpace(p.CFrame)
                p.Size = p.Size * factor
                p.CFrame = rootCF * (CFrame.new(rel.Position * factor) * rel.Rotation)
                local sm = p:FindFirstChildWhichIsA("SpecialMesh")
                if sm and sm.MeshType == Enum.MeshType.FileMesh then
                    sm.Scale = sm.Scale * factor
                end
            end
        end
    end

    -- Bersihkan model (hapus script/hitbox/base), anchor semua part, buat root di dasar model menghadap ke depan, lalu skala ke ukuran target
    local function prepareCatalogModel(obj, opts)
        local model = obj
        if not obj:IsA("Model") then
            model = Instance.new("Model")
            obj.Parent = model
        end

        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("ClickDetector") or d:IsA("ProximityPrompt")
                or d:IsA("BillboardGui") or d:IsA("Humanoid") or d:IsA("AnimationController")
                or d:IsA("BodyMover") or d:IsA("Constraint") or d:IsA("ForceField")
                or d:IsA("ParticleEmitter") or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") or d:IsA("Light") then
                pcall(function() d:Destroy() end)
            end
        end

        local parts = {}
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("BasePart") then
                if d.Transparency >= 0.95 or isFlatPanel(d) then
                    pcall(function() d:Destroy() end)
                else
                    parts[#parts + 1] = d
                end
            end
        end
        if #parts == 0 or #parts > (opts.maxParts or 150) then
            pcall(function() model:Destroy() end)
            return nil
        end

        -- Buang part pajangan/alas yang terpisah jauh dari tubuh utama
        if opts.dropOutliers and #parts > 1 then
            local big, bigVol = parts[1], 0
            for _, p in ipairs(parts) do
                local v = p.Size.X * p.Size.Y * p.Size.Z
                if v > bigVol then big, bigVol = p, v end
            end
            local maxD = math.max(big.Size.X, big.Size.Y, big.Size.Z) * 1.6
            local kept = {}
            for _, p in ipairs(parts) do
                if p == big or (p.Position - big.Position).Magnitude <= maxD then
                    kept[#kept + 1] = p
                else
                    pcall(function() p:Destroy() end)
                end
            end
            parts = kept
        end

        for _, p in ipairs(parts) do
            p.Anchored = true
            p.CanCollide = false
            p.CanTouch = false
            p.CanQuery = false
            p.CastShadow = opts.shadow == true
            pcall(function() p.Massless = true end)
        end

        -- Bounding box dunia
        local minV = Vector3.new(math.huge, math.huge, math.huge)
        local maxV = Vector3.new(-math.huge, -math.huge, -math.huge)
        for _, p in ipairs(parts) do
            local cf, hs = p.CFrame, p.Size * 0.5
            for sx = -1, 1, 2 do
                for sy = -1, 1, 2 do
                    for sz = -1, 1, 2 do
                        local w = cf:PointToWorldSpace(Vector3.new(sx * hs.X, sy * hs.Y, sz * hs.Z))
                        minV = Vector3.new(math.min(minV.X, w.X), math.min(minV.Y, w.Y), math.min(minV.Z, w.Z))
                        maxV = Vector3.new(math.max(maxV.X, w.X), math.max(maxV.Y, w.Y), math.max(maxV.Z, w.Z))
                    end
                end
            end
        end
        local size = maxV - minV
        local center = (minV + maxV) * 0.5

        -- Tentukan arah depan (sumbu terpanjang, arah kepala dicari dari nama part)
        local axis = (size.X >= size.Z) and Vector3.new(1, 0, 0) or Vector3.new(0, 0, 1)
        local sign = -1
        for _, p in ipairs(parts) do
            local n = string.lower(p.Name)
            local isHead = false
            for _, kw in ipairs(HEAD_KEYWORDS) do
                if n:find(kw, 1, true) then isHead = true break end
            end
            if isHead then
                local d = (p.Position - center):Dot(axis)
                if math.abs(d) > 0.05 then
                    sign = (d > 0) and 1 or -1
                    break
                end
            end
        end
        local fwd = axis * sign

        local rootPos = Vector3.new(center.X, minV.Y, center.Z)
        local root = Instance.new("Part")
        root.Name = "KurooRoot"
        root.Size = Vector3.new(0.2, 0.2, 0.2)
        root.Transparency = 1
        root.Anchored = true
        root.CanCollide = false
        root.CanTouch = false
        root.CanQuery = false
        root.CastShadow = false
        root.CFrame = CFrame.lookAt(rootPos, rootPos + fwd)
        root.Parent = model
        model.PrimaryPart = root

        local refLen = opts.useHeight and size.Y or math.max(size.X, size.Z)
        local factor = 1
        if opts.target and refLen > 0.01 then
            factor = opts.target / refLen
            local okScale = pcall(function() model:ScaleTo(model:GetScale() * factor) end)
            if not okScale then manualScale(model, root, factor) end
        end
        model.Name = opts.name or model.Name
        return { model = model, height = size.Y * factor, length = math.max(size.X, size.Z) * factor }
    end

    local function loadTemplates(key, opts, maxCount)
        local cached = A.TplCache[key]
        if cached and #cached > 0 then return cached end
        local list = {}
        for _, aid in ipairs(MODEL_IDS[key]) do
            local ok, objs = pcall(function()
                return game:GetObjects("rbxassetid://" .. tostring(aid))
            end)
            if ok and type(objs) == "table" and objs[1] then
                local okP, tpl = pcall(prepareCatalogModel, objs[1], opts)
                for i = 2, #objs do pcall(function() objs[i]:Destroy() end) end
                if okP and tpl then
                    list[#list + 1] = tpl
                    if maxCount and #list >= maxCount then break end
                end
            end
        end
        if #list > 0 then A.TplCache[key] = list end
        return list
    end

    local function buildFoliageFromTpl(parentFolder, tpl)
        local m = tpl.model:Clone()
        local s = rng:NextNumber(0.8, 1.25)
        pcall(function() m:ScaleTo(m:GetScale() * s) end)
        m.Parent = parentFolder
        return { isModel = true, model = m, pos = Vector3.new(0, -10000, 0) }
    end

    -- 1. Semak Lebat & Rumput Tinggi (fallback prosedural jika model Creator Store gagal dimuat)
    local function buildBushOrTallGrass(parentFolder, idx)
        local m = Instance.new("Model")
        m.Name = "KurooAmazonFoliage"
        local sc = 0.9 + rng:NextNumber(0, 0.55)
        local col = BUSH_COLORS[rng:NextInteger(1, #BUSH_COLORS)]
        local parts = {}

        if idx % 2 == 0 then
            -- Semak lebat tropis (3 gumpalan daun membulat)
            local offsets = {
                { Vector3.new(0, 1.5 * sc, 0), Vector3.new(3.6 * sc, 3.0 * sc, 3.6 * sc) },
                { Vector3.new(1.2 * sc, 1.15 * sc, 0.6 * sc), Vector3.new(2.7 * sc, 2.3 * sc, 2.7 * sc) },
                { Vector3.new(-1.1 * sc, 1.2 * sc, -0.7 * sc), Vector3.new(2.5 * sc, 2.4 * sc, 2.5 * sc) },
            }
            for i, o in ipairs(offsets) do
                local p = Instance.new("Part")
                p.Name = "Leaf" .. tostring(i)
                p.Shape = Enum.PartType.Ball
                p.Size = o[2]
                p.Color = col
                p.Material = Enum.Material.Grass
                p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false; p.CastShadow = false
                p.Parent = m
                parts[#parts + 1] = { part = p, rel = CFrame.new(o[1]) }
            end
        else
            -- Rumput & pakis hutan tinggi (5 helai daun pakis melengkung tinggi 3.6 - 5 studs!)
            for i = 1, 5 do
                local ang = (i - 1) * (TAU / 5) + rng:NextNumber(-0.2, 0.2)
                local h = rng:NextNumber(3.4, 4.8) * sc
                local blade = Instance.new("Part")
                blade.Name = "TallGrass" .. tostring(i)
                blade.Size = Vector3.new(0.45 * sc, h, 0.14 * sc)
                blade.Color = col
                blade.Material = Enum.Material.Grass
                blade.Anchored = true; blade.CanCollide = false; blade.CanTouch = false; blade.CanQuery = false; blade.CastShadow = false
                blade.Parent = m
                local rel = CFrame.Angles(0, ang, 0) * CFrame.new(0, h * 0.45, 0.55 * sc) * CFrame.Angles(math.rad(18), 0, 0)
                parts[#parts + 1] = { part = blade, rel = rel }
            end
        end

        m.Parent = parentFolder
        return { model = m, parts = parts, pos = Vector3.new(0, -10000, 0) }
    end

    local function placeBush(b, pos, yaw)
        b.pos = pos
        local rootCF = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
        if b.isModel then
            pcall(function() b.model:PivotTo(rootCF * CFrame.new(0, -0.15, 0)) end)
            return
        end
        for _, it in ipairs(b.parts) do
            it.part.CFrame = rootCF * it.rel
        end
    end

    local function spawnBushAround(b, centerPos, minR, maxR)
        for _ = 1, 8 do
            local ang = rng:NextNumber(0, TAU)
            local dist = rng:NextNumber(minR, maxR)
            local gpos = raycastTerrainLand(centerPos.X + math.cos(ang) * dist, centerPos.Z + math.sin(ang) * dist, centerPos.Y)
            if gpos then
                placeBush(b, gpos, rng:NextNumber(0, TAU))
                return true
            end
        end
        return false
    end

    -- Helper muat 1x template 3D Mesh kepala Buaya & Ular asli dari Roblox Catalog
    local CROC_HEAD_IDS  = { 112028577162861, 138859345787448, 95116787037381 }
    local SNAKE_HEAD_IDS = { 116209197299472, 134150192663062, 12350145559 }

    local function loadCatalogHeadTpl(cacheKey, idList, nameTag)
        if A[cacheKey] ~= nil then
            return A[cacheKey] or nil
        end
        A[cacheKey] = false
        for _, aid in ipairs(idList) do
            local ok, objs = pcall(function()
                return game:GetObjects("rbxassetid://" .. tostring(aid))
            end)
            if ok and type(objs) == "table" and #objs > 0 then
                local h = objs[1]:FindFirstChild("Handle", true) or objs[1]:FindFirstChildWhichIsA("BasePart", true)
                if h and h:IsA("BasePart") then
                    local tpl = h:Clone()
                    tpl.Name = nameTag
                    for _, ch in ipairs(tpl:GetChildren()) do
                        if ch:IsA("Attachment") or ch:IsA("Weld") or ch:IsA("WeldConstraint")
                            or ch:IsA("Script") or ch:IsA("LocalScript") or ch:IsA("TouchTransmitter") then
                            ch:Destroy()
                        end
                    end
                    tpl.Anchored = true
                    tpl.CanCollide = false
                    tpl.CanTouch = false
                    tpl.CanQuery = false
                    tpl.CastShadow = true
                    A[cacheKey] = tpl
                end
                for _, o in ipairs(objs) do pcall(function() o:Destroy() end) end
                if A[cacheKey] then break end
            end
        end
        return A[cacheKey] or nil
    end

    -- 2. Ular Anaconda Amazon Realistis (Kepala Mesh 3D + 14 Segmen Bulat Bersisik Meliuk Alami!)
    local function buildSnake(parentFolder, headTpl)
        local m = Instance.new("Model")
        m.Name = "KurooAmazonSnake"
        local colA = Color3.fromRGB(34, 86, 40)
        local colB = Color3.fromRGB(20, 48, 24)
        local colSpot = Color3.fromRGB(16, 26, 16)
        local segs = {}
        local segCount = 14

        -- Kepala ular realistis (Mesh 3D Catalog, diputar 180° menghadap depan)
        local headPart = nil
        if headTpl then
            headPart = headTpl:Clone()
            local sm = headPart:FindFirstChildOfClass("SpecialMesh")
            local curMax = math.max(headPart.Size.X, headPart.Size.Y, headPart.Size.Z, 0.2)
            local mult = 1.05 / curMax
            if sm then sm.Scale = sm.Scale * mult else headPart.Size = headPart.Size * mult end
            headPart.Parent = m
        else
            headPart = Instance.new("Part")
            headPart.Name = "SnakeHead"
            headPart.Shape = Enum.PartType.Ball
            headPart.Size = Vector3.new(0.75, 0.48, 1.15)
            headPart.Color = colA
            headPart.Material = Enum.Material.Pebble
            headPart.Anchored = true; headPart.CanCollide = false; headPart.CanTouch = false; headPart.CanQuery = false; headPart.CastShadow = false
            headPart.Parent = m
        end

        -- 14 segmen tubuh bulat bersisik yang makin meruncing ke ujung ekor (BUKAN kotak!)
        for i = 1, segCount do
            local t = (i - 1) / (segCount - 1)
            local thick = 0.62 * (1 - t * 0.72)
            local p = Instance.new("Part")
            p.Name = "Seg" .. tostring(i)
            p.Shape = Enum.PartType.Ball
            p.Size = Vector3.new(thick, thick * 0.82, thick * 1.45)
            p.Color = (i % 3 == 0) and colSpot or ((i % 2 == 1) and colA or colB)
            p.Material = Enum.Material.Pebble
            p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false; p.CastShadow = false
            p.Parent = m
            segs[#segs + 1] = p
        end

        -- Lidah merah bercabang menjulur-julur
        local tongue = Instance.new("Part")
        tongue.Name = "Tongue"
        tongue.Size = Vector3.new(0.06, 0.04, 0.55)
        tongue.Color = Color3.fromRGB(220, 28, 42); tongue.Material = Enum.Material.Neon
        tongue.Anchored = true; tongue.CanCollide = false; tongue.CanTouch = false; tongue.CanQuery = false; tongue.CastShadow = false
        tongue.Parent = m

        m.Parent = parentFolder
        return {
            model = m,
            head = headPart,
            hasMeshHead = (headTpl ~= nil),
            segs = segs,
            tongue = tongue,
            pos = Vector3.new(0, -10000, 0),
            yaw = rng:NextNumber(0, TAU),
            target = nil,
            speed = rng:NextNumber(6.5, 9.5),
            phase = rng:NextNumber(0, TAU),
            lastRay = 0,
        }
    end

    local function placeSnakeOnLand(sn, centerPos)
        for _ = 1, 14 do
            local ang = rng:NextNumber(0, TAU)
            local dist = rng:NextNumber(18, 95)
            local gpos = raycastTerrainLand(centerPos.X + math.cos(ang) * dist, centerPos.Z + math.sin(ang) * dist, centerPos.Y)
            if gpos then
                sn.pos = gpos
                sn.yaw = rng:NextNumber(0, TAU)
                sn.target = nil
                return true
            end
        end
        return false
    end

    local function stepSnake(sn, dt, now, ppos)
        if (sn.pos - ppos).Magnitude > 145 or sn.pos.Y < -5000 then
            placeSnakeOnLand(sn, ppos)
            return
        end

        if not sn.target or (Vector3.new(sn.target.X - sn.pos.X, 0, sn.target.Z - sn.pos.Z)).Magnitude < 2.2 then
            for _ = 1, 6 do
                local ang = rng:NextNumber(0, TAU)
                local dist = rng:NextNumber(14, 34)
                local gp = raycastTerrainLand(sn.pos.X + math.cos(ang) * dist, sn.pos.Z + math.sin(ang) * dist, sn.pos.Y)
                if gp then
                    sn.target = gp
                    break
                end
            end
        end

        if sn.target then
            local to = Vector3.new(sn.target.X - sn.pos.X, 0, sn.target.Z - sn.pos.Z)
            if to.Magnitude > 0.5 then
                local dir = to.Unit
                local want = math.atan2(-dir.X, -dir.Z)
                local diff = (want - sn.yaw + math.pi) % TAU - math.pi
                sn.yaw = sn.yaw + math.clamp(diff, -3.5 * dt, 3.5 * dt)
            end
        end

        local fx, fz = -math.sin(sn.yaw), -math.cos(sn.yaw)
        local nx, nz = sn.pos.X + fx * sn.speed * dt, sn.pos.Z + fz * sn.speed * dt
        if now - sn.lastRay > 0.12 then
            sn.lastRay = now
            local gp = raycastTerrainLand(nx, nz, sn.pos.Y)
            if gp then
                sn.pos = Vector3.new(nx, gp.Y + 0.28, nz)
            else
                sn.target = nil
                sn.yaw = sn.yaw + math.pi * 0.75
            end
        else
            sn.pos = Vector3.new(nx, sn.pos.Y, nz)
        end

        sn.phase = sn.phase + dt * 7.8
        local baseCF = CFrame.new(sn.pos) * CFrame.Angles(0, sn.yaw, 0)
        local headSway = math.sin(sn.phase) * 0.25
        local headTurn = math.cos(sn.phase) * math.rad(14)
        local headCF = baseCF * CFrame.new(headSway, 0.12, 0) * CFrame.Angles(0, headTurn, 0)

        if sn.hasMeshHead then
            sn.head.CFrame = headCF * CFrame.Angles(0, math.pi, 0)
        else
            sn.head.CFrame = headCF
        end
        local tongueOut = (math.sin(sn.phase * 1.5) > 0.3) and -0.78 or -0.22
        sn.tongue.CFrame = headCF * CFrame.new(0, -0.04, tongueOut)

        for i, seg in ipairs(sn.segs) do
            local amp = 0.26 + math.min(i, 6) * 0.08
            local sway = math.sin(sn.phase - i * 0.58) * amp
            local slopeAng = math.cos(sn.phase - i * 0.58) * math.rad(20)
            seg.CFrame = baseCF * CFrame.new(sway, 0, i * 0.54) * CFrame.Angles(0, slopeAng, 0)
        end
    end

    -- 3. Buaya Air Amazon Realistis (Kepala Alligator 3D + Tubuh Bersisik Organik + Kaki Mendayung + Ekor 5 Segmen!)
    local function buildCrocodile(parentFolder, headTpl)
        local m = Instance.new("Model")
        m.Name = "KurooAmazonCroc"
        local skinDark  = Color3.fromRGB(36, 56, 30)
        local skinMoss  = Color3.fromRGB(48, 70, 38)
        local skinRidge = Color3.fromRGB(24, 38, 20)
        local bodyParts = {}
        local legs = {}
        local tailSegs = {}

        local function mkP(nm, sz, col, shape, mat)
            local p = Instance.new("Part")
            p.Name = nm; p.Size = sz; p.Color = col
            if shape then p.Shape = shape end
            p.Material = mat or Enum.Material.Cobblestone
            p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false; p.CastShadow = true
            p.Parent = m
            return p
        end

        -- Kepala Buaya Realistis 3D (Catalog Mesh, diputar 180° menghadap depan!)
        local headMesh = nil
        if headTpl then
            headMesh = headTpl:Clone()
            local sm = headMesh:FindFirstChildOfClass("SpecialMesh")
            local curMax = math.max(headMesh.Size.X, headMesh.Size.Y, headMesh.Size.Z, 0.2)
            local mult = 4.2 / curMax
            if sm then sm.Scale = sm.Scale * mult else headMesh.Size = headMesh.Size * mult end
            headMesh.Parent = m
            bodyParts[#bodyParts + 1] = { part = headMesh, rel = CFrame.new(0, 0.22, -4.15) * CFrame.Angles(0, math.pi, 0) }
        else
            bodyParts[#bodyParts + 1] = { part = mkP("Head",  Vector3.new(1.9, 0.92, 2.3), skinDark, Enum.PartType.Ball), rel = CFrame.new(0, 0.12, -3.4) }
            bodyParts[#bodyParts + 1] = { part = mkP("Snout", Vector3.new(1.3, 0.58, 2.7), skinDark, Enum.PartType.Ball), rel = CFrame.new(0, -0.02, -5.1) }
            bodyParts[#bodyParts + 1] = { part = mkP("EyeL",  Vector3.new(0.24, 0.22, 0.24), Color3.fromRGB(255, 215, 35), Enum.PartType.Ball, Enum.Material.Neon), rel = CFrame.new(-0.58, 0.52, -3.5) }
            bodyParts[#bodyParts + 1] = { part = mkP("EyeR",  Vector3.new(0.24, 0.22, 0.24), Color3.fromRGB(255, 215, 35), Enum.PartType.Ball, Enum.Material.Neon), rel = CFrame.new(0.58, 0.52, -3.5) }
        end

        -- Leher & Badan membulat bersisik organik (BUKAN balok kotak!)
        bodyParts[#bodyParts + 1] = { part = mkP("Neck",     Vector3.new(2.05, 1.05, 1.9), skinMoss, Enum.PartType.Ball), rel = CFrame.new(0, 0.04, -2.35) }
        bodyParts[#bodyParts + 1] = { part = mkP("TorsoMid", Vector3.new(2.75, 1.32, 4.9), skinDark, Enum.PartType.Ball), rel = CFrame.new(0, 0.02, 0.15) }
        bodyParts[#bodyParts + 1] = { part = mkP("Hip",      Vector3.new(2.25, 1.12, 2.4), skinMoss, Enum.PartType.Ball), rel = CFrame.new(0, 0.0, 2.25) }

        -- Sisik punggung berduri (osteoderm) ganda sepanjang punggung buaya
        for i = -2, 3 do
            for _, sx in ipairs({ -0.45, 0.45 }) do
                bodyParts[#bodyParts + 1] = {
                    part = mkP("Scute", Vector3.new(0.32, 0.36, 0.62), skinRidge, Enum.PartType.Ball, Enum.Material.Slate),
                    rel = CFrame.new(sx, 0.62, i * 0.78),
                }
            end
        end

        -- 4 Kaki buaya bersendi mendayung saat berenang
        for _, sx in ipairs({ -1.35, 1.35 }) do
            for _, sz in ipairs({ -1.35, 1.75 }) do
                local limb = mkP("Leg", Vector3.new(1.55, 0.62, 0.62), skinRidge, Enum.PartType.Cylinder, Enum.Material.Cobblestone)
                local foot = mkP("Paw", Vector3.new(0.85, 0.28, 1.05), skinDark, Enum.PartType.Ball, Enum.Material.Cobblestone)
                legs[#legs + 1] = { limb = limb, foot = foot, sx = sx, sz = sz }
            end
        end

        -- Ekor berotot 5 segmen meruncing + sisik atas yang mengibas kuat di air
        for i = 1, 5 do
            local w = 1.65 - (i - 1) * 0.28
            local h = 0.95 - (i - 1) * 0.15
            local seg = mkP("Tail" .. tostring(i), Vector3.new(w, h, 1.95), (i % 2 == 1) and skinDark or skinMoss, Enum.PartType.Ball, Enum.Material.Cobblestone)
            local fin = mkP("TailRidge" .. tostring(i), Vector3.new(0.24, 0.38, 1.1), skinRidge, Enum.PartType.Ball, Enum.Material.Slate)
            tailSegs[#tailSegs + 1] = { seg = seg, fin = fin }
        end

        m.Parent = parentFolder
        return {
            model = m,
            parts = bodyParts,
            legs = legs,
            tail = tailSegs,
            pos = Vector3.new(0, -10000, 0),
            yaw = rng:NextNumber(0, TAU),
            phase = rng:NextNumber(0, TAU),
            inWater = false,
            patrolTarget = nil,
            lastWaterSearch = 0,
        }
    end

    local function hideCroc(cr)
        cr.inWater = false
        cr.pos = Vector3.new(0, -10000, 0)
        local farCF = CFrame.new(0, -10000, 0)
        if cr.isModel then
            pcall(function() cr.model:PivotTo(farCF) end)
            return
        end
        for _, it in ipairs(cr.parts) do it.part.CFrame = farCF end
        for _, lg in ipairs(cr.legs) do lg.limb.CFrame = farCF; lg.foot.CFrame = farCF end
        for _, tp in ipairs(cr.tail) do tp.seg.CFrame = farCF; tp.fin.CFrame = farCF end
    end

    -- Buaya model 3D asli Creator Store
    local function buildCrocFromTpl(parentFolder, tpl)
        local m = tpl.model:Clone()
        m.Parent = parentFolder
        return {
            isModel = true,
            model = m,
            height = tpl.height,
            pos = Vector3.new(0, -10000, 0),
            yaw = rng:NextNumber(0, TAU),
            phase = rng:NextNumber(0, TAU),
            inWater = false,
            patrolTarget = nil,
            lastWaterSearch = 0,
        }
    end

    -- Ular Anaconda model 3D asli: istirahat melingkar, menatap player, merayap pelan & menyambar jika didekati
    local function buildSnakeFromTpl(parentFolder, tpl)
        local m = tpl.model:Clone()
        m.Parent = parentFolder
        return {
            isModel = true,
            model = m,
            pos = Vector3.new(0, -10000, 0),
            groundY = 0,
            yaw = rng:NextNumber(0, TAU),
            phase = rng:NextNumber(0, TAU),
            state = "rest",
            timer = rng:NextNumber(4, 10),
            target = nil,
            lungeT = 0,
            lungeCD = 0,
            lastRay = 0,
        }
    end

    local function stepSnakeModel(sn, dt, now, ppos)
        if (sn.pos - ppos).Magnitude > 145 or sn.pos.Y < -5000 then
            if placeSnakeOnLand(sn, ppos) then
                sn.groundY = sn.pos.Y
                sn.state = "rest"
                sn.timer = rng:NextNumber(4, 10)
            end
            return
        end
        sn.phase = sn.phase + dt

        local flat = Vector3.new(ppos.X - sn.pos.X, 0, ppos.Z - sn.pos.Z)
        local distP = flat.Magnitude
        local function turnTo(dir, rate)
            if dir.Magnitude < 0.05 then return end
            local u = dir.Unit
            local want = math.atan2(-u.X, -u.Z)
            local diff = (want - sn.yaw + math.pi) % TAU - math.pi
            sn.yaw = sn.yaw + math.clamp(diff, -rate * dt, rate * dt)
        end

        local lungeOff = 0
        if sn.state == "lunge" then
            sn.lungeT = sn.lungeT + dt
            local t = sn.lungeT / 0.45
            lungeOff = math.sin(math.min(t, 1) * math.pi) * 2.2
            turnTo(flat, 6)
            if t >= 1 then
                sn.state = "rest"
                sn.timer = rng:NextNumber(3, 6)
                sn.lungeCD = now + 1.6
            end
        elseif distP < 7 and now > sn.lungeCD then
            sn.state = "lunge"
            sn.lungeT = 0
        elseif distP < 24 then
            sn.state = "rest"
            turnTo(flat, 2.2)
        elseif sn.state == "rest" then
            sn.timer = sn.timer - dt
            if sn.timer <= 0 then
                for _ = 1, 6 do
                    local ang = rng:NextNumber(0, TAU)
                    local d = rng:NextNumber(8, 20)
                    local gp = raycastTerrainLand(sn.pos.X + math.cos(ang) * d, sn.pos.Z + math.sin(ang) * d, sn.pos.Y)
                    if gp then
                        sn.target = gp
                        sn.state = "crawl"
                        break
                    end
                end
                if sn.state ~= "crawl" then sn.timer = 3 end
            end
        elseif sn.state == "crawl" and sn.target then
            local to = Vector3.new(sn.target.X - sn.pos.X, 0, sn.target.Z - sn.pos.Z)
            if to.Magnitude < 1 then
                sn.state = "rest"
                sn.timer = rng:NextNumber(6, 14)
            else
                turnTo(to, 1.6)
                local spd = 2.4
                local fx, fz = -math.sin(sn.yaw), -math.cos(sn.yaw)
                sn.pos = Vector3.new(sn.pos.X + fx * spd * dt, sn.pos.Y, sn.pos.Z + fz * spd * dt)
            end
        end

        if now - sn.lastRay > 0.15 then
            sn.lastRay = now
            local gp = raycastTerrainLand(sn.pos.X, sn.pos.Z, sn.pos.Y)
            if gp then sn.groundY = gp.Y end
        end
        sn.pos = Vector3.new(sn.pos.X, sn.pos.Y + (sn.groundY - sn.pos.Y) * math.min(dt * 8, 1), sn.pos.Z)

        local breathe = math.sin(sn.phase * 2.2) * 0.035
        local sway = (sn.state == "crawl") and math.sin(sn.phase * 4) * math.rad(6) or 0
        local fx, fz = -math.sin(sn.yaw), -math.cos(sn.yaw)
        local cf = CFrame.new(sn.pos.X + fx * lungeOff, sn.pos.Y - 0.05 + breathe, sn.pos.Z + fz * lungeOff)
            * CFrame.Angles(0, sn.yaw + sway, 0)
        pcall(function() sn.model:PivotTo(cf) end)
    end

    local function findWaterNear(centerPos, maxR)
        for _ = 1, 24 do
            local ang = rng:NextNumber(0, TAU)
            local dist = rng:NextNumber(8, maxR)
            local wp = raycastTerrainWater(centerPos.X + math.cos(ang) * dist, centerPos.Z + math.sin(ang) * dist, centerPos.Y)
            if wp then return wp end
        end
        return nil
    end

    local function stepCroc(cr, dt, now, ppos, myHum)
        if not cr.inWater or (cr.pos - ppos).Magnitude > 190 then
            if now - cr.lastWaterSearch > 1.8 then
                cr.lastWaterSearch = now
                local wp = findWaterNear(ppos, 145)
                if wp then
                    cr.pos = Vector3.new(wp.X, wp.Y - 0.15, wp.Z)
                    cr.yaw = rng:NextNumber(0, TAU)
                    cr.inWater = true
                    cr.patrolTarget = nil
                else
                    hideCroc(cr)
                end
            end
            if not cr.inWater then return end
        end

        local isPlayerNearWater = (myHum and myHum:GetState() == Enum.HumanoidStateType.Swimming)
            or (raycastTerrainWater(ppos.X, ppos.Z, ppos.Y) ~= nil)
        local distToPlr = (cr.pos - ppos).Magnitude
        local targetPos = nil
        local moveSpeed = 7.5

        if isPlayerNearWater and distToPlr < 58 then
            -- Kejar player di air dengan cepat!
            targetPos = ppos
            moveSpeed = 16.5
        else
            if not cr.patrolTarget or (Vector3.new(cr.patrolTarget.X - cr.pos.X, 0, cr.patrolTarget.Z - cr.pos.Z)).Magnitude < 3.5 then
                local wp = findWaterNear(cr.pos, 32)
                if wp then cr.patrolTarget = wp end
            end
            targetPos = cr.patrolTarget
        end

        if targetPos then
            local to = Vector3.new(targetPos.X - cr.pos.X, 0, targetPos.Z - cr.pos.Z)
            if to.Magnitude > 0.6 then
                local dir = to.Unit
                local want = math.atan2(-dir.X, -dir.Z)
                local diff = (want - cr.yaw + math.pi) % TAU - math.pi
                cr.yaw = cr.yaw + math.clamp(diff, -4.2 * dt, 4.2 * dt)

                local fx, fz = -math.sin(cr.yaw), -math.cos(cr.yaw)
                local nx, nz = cr.pos.X + fx * moveSpeed * dt, cr.pos.Z + fz * moveSpeed * dt
                local nextWater = raycastTerrainWater(nx, nz, cr.pos.Y + 6)
                if nextWater then
                    cr.pos = Vector3.new(nx, nextWater.Y - 0.15, nz)
                else
                    cr.patrolTarget = nil
                    cr.yaw = cr.yaw + math.pi * 0.65
                end
            end
        end

        -- Animasi berenang + kaki mendayung + kibasan ekor buaya 5 segmen yang luwes
        cr.phase = cr.phase + dt * (moveSpeed * 0.65)
        local bob = math.sin(cr.phase * 0.6) * 0.08
        local bodyYawSway = math.sin(cr.phase) * math.rad(4.5)
        if cr.isModel then
            -- Model 3D: tubuh setengah tenggelam (mata & punggung di atas air) + goyang berenang
            local sink = (cr.height or 2) * 0.55
            local roll = math.sin(cr.phase * 0.5) * math.rad(2)
            local cf = CFrame.new(cr.pos.X, cr.pos.Y + 0.15 - sink + bob, cr.pos.Z) * CFrame.Angles(0, cr.yaw + bodyYawSway, roll)
            pcall(function() cr.model:PivotTo(cf) end)
        else
        local rootCF = CFrame.new(cr.pos.X, cr.pos.Y + bob, cr.pos.Z) * CFrame.Angles(0, cr.yaw + bodyYawSway, 0)
        for _, it in ipairs(cr.parts) do
            it.part.CFrame = rootCF * it.rel
        end
        for _, lg in ipairs(cr.legs) do
            local off = ((lg.sx * lg.sz) > 0) and 0 or math.pi
            local paddle = math.sin(cr.phase + off) * math.rad(28)
            local sideSign = (lg.sx > 0) and 1 or -1
            local hipCF = rootCF * CFrame.new(lg.sx * 0.88, -0.25, lg.sz) * CFrame.Angles(0, paddle, sideSign * math.rad(-20))
            lg.limb.CFrame = hipCF * CFrame.new(sideSign * 0.45, 0, 0)
            lg.foot.CFrame = hipCF * CFrame.new(sideSign * 0.95, -0.18, -0.15)
        end
        for i, tp in ipairs(cr.tail) do
            local wag = math.sin(cr.phase - i * 0.62) * (0.24 * i)
            local ang = -math.cos(cr.phase - i * 0.62) * math.rad(12 + i * 3)
            local segCF = rootCF * CFrame.new(wag, -0.04, 2.55 + i * 1.42) * CFrame.Angles(0, ang, 0)
            tp.seg.CFrame = segCF
            tp.fin.CFrame = segCF * CFrame.new(0, 0.42 - i * 0.04, 0)
        end
        end

        -- Terkam & bunuh player jika buaya menyentuh (< 6.8 studs) saat di air / tepi air!
        if isPlayerNearWater and distToPlr < 6.8 and myHum and myHum.Health > 0 and (now - A.LastKillTime) > 3.0 then
            A.LastKillTime = now
            pcall(function() myHum.Health = 0 end)
            notify("Hutan Amazon", "Kamu diterkam buaya di air!", 3)
        end
    end

    function A.Stop()
        A.Active = false
        if A.Conn then pcall(function() A.Conn:Disconnect() end); A.Conn = nil end
        if A.Folder then pcall(function() A.Folder:Destroy() end); A.Folder = nil end
        table.clear(A.Bushes)
        table.clear(A.Snakes)
        table.clear(A.Crocs)
        A.TerrainParams = nil
        A.WaterParams = nil
    end

    function A.Start()
        A.Stop()
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local cam = getCamera()
        local origin = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 10, 0)

        A.Active = true
        local folder = Instance.new("Folder")
        folder.Name = "KurooAmazonWorld"
        folder.Parent = workspace
        A.Folder = folder

        A.TerrainParams = RaycastParams.new()
        A.TerrainParams.FilterType = Enum.RaycastFilterType.Include
        A.TerrainParams.FilterDescendantsInstances = terrain and { terrain } or {}
        A.TerrainParams.IgnoreWater = false

        A.WaterParams = RaycastParams.new()
        A.WaterParams.FilterType = Enum.RaycastFilterType.Include
        A.WaterParams.FilterDescendantsInstances = terrain and { terrain } or {}
        A.WaterParams.IgnoreWater = false

        -- 1. Semak & rumput tinggi 3D asli (Creator Store) di Terrain, fallback prosedural
        task.spawn(function()
            local bushTpls  = loadTemplates("Bush",  { useHeight = true, target = 4.2, maxParts = 30, name = "KurooAmazonBush" })
            local grassTpls = loadTemplates("Grass", { useHeight = true, target = 4.6, maxParts = 30, name = "KurooAmazonTallGrass" })
            if not A.Active or not A.Folder or not A.Folder.Parent then return end
            local rNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local curOrigin = (rNow and rNow.Position) or origin

            if #bushTpls > 0 or #grassTpls > 0 then
                local bushCount  = isMobile and 18 or 30
                local grassCount = isMobile and 22 or 40
                for i = 1, bushCount + grassCount do
                    if not A.Active then return end
                    local pool = (i <= bushCount) and bushTpls or grassTpls
                    if #pool == 0 then pool = (#bushTpls > 0) and bushTpls or grassTpls end
                    local b = buildFoliageFromTpl(folder, pool[rng:NextInteger(1, #pool)])
                    spawnBushAround(b, curOrigin, 6, 115)
                    A.Bushes[#A.Bushes + 1] = b
                    if i % 10 == 0 then task.wait() end
                end
            else
                local bushCount = isMobile and 30 or 54
                for i = 1, bushCount do
                    if not A.Active then return end
                    local b = buildBushOrTallGrass(folder, i)
                    spawnBushAround(b, curOrigin, 8, 115)
                    A.Bushes[#A.Bushes + 1] = b
                end
            end
        end)

        -- 2. Ular & Buaya model 3D asli (Creator Store), fallback prosedural
        task.spawn(function()
            local crocTpls  = loadTemplates("Croc",  { target = 11, shadow = true, dropOutliers = true, maxParts = 150, name = "KurooAmazonCroc" }, 1)
            local snakeTpls = loadTemplates("Snake", { target = 4.2, shadow = true, dropOutliers = true, maxParts = 60, name = "KurooAmazonSnake" }, 1)
            local snakeHeadTpl, crocHeadTpl = nil, nil
            if #snakeTpls == 0 then snakeHeadTpl = loadCatalogHeadTpl("SnakeHeadTpl", SNAKE_HEAD_IDS, "RealisticSnakeHead") end
            if #crocTpls == 0 then crocHeadTpl = loadCatalogHeadTpl("CrocHeadTpl", CROC_HEAD_IDS, "RealisticCrocHead") end
            if not A.Active or not A.Folder or not A.Folder.Parent then return end
            local rNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local curOrigin = (rNow and rNow.Position) or origin

            local snakeCount = isMobile and 3 or 5
            for _ = 1, snakeCount do
                if not A.Active then return end
                local sn
                if #snakeTpls > 0 then
                    sn = buildSnakeFromTpl(folder, snakeTpls[1])
                else
                    sn = buildSnake(folder, snakeHeadTpl)
                end
                if placeSnakeOnLand(sn, curOrigin) and sn.isModel then
                    sn.groundY = sn.pos.Y
                end
                A.Snakes[#A.Snakes + 1] = sn
            end

            local crocCount = isMobile and 3 or 4
            for _ = 1, crocCount do
                if not A.Active then return end
                local cr
                if #crocTpls > 0 then
                    cr = buildCrocFromTpl(folder, crocTpls[1])
                else
                    cr = buildCrocodile(folder, crocHeadTpl)
                end
                local wp = findWaterNear(curOrigin, 145)
                if wp then
                    cr.pos = Vector3.new(wp.X, wp.Y - 0.15, wp.Z)
                    cr.inWater = true
                else
                    hideCroc(cr)
                end
                A.Crocs[#A.Crocs + 1] = cr
            end
        end)

        local bushAccum = 0
        local bushCursor = 1

        A.Conn = RunService.Heartbeat:Connect(function(dt)
            if not A.Active or not A.Folder or not A.Folder.Parent then return end
            dt = math.min(dt, 0.1)
            local now = os.clock()
            local c = LocalPlayer.Character
            local r = c and c:FindFirstChild("HumanoidRootPart")
            local h = c and c:FindFirstChildOfClass("Humanoid")
            local ppos = (r and r.Position) or (getCamera() and getCamera().CFrame.Position)
            if not ppos then return end

            -- Recycle semak & rumput tinggi mengikuti player di seluruh terrain
            bushAccum = bushAccum + dt
            if bushAccum >= 0.25 and #A.Bushes > 0 then
                bushAccum = 0
                local batch = math.min(6, #A.Bushes)
                for _ = 1, batch do
                    local b = A.Bushes[bushCursor]
                    bushCursor = (bushCursor % #A.Bushes) + 1
                    if b and (b.pos - ppos).Magnitude > 125 then
                        spawnBushAround(b, ppos, 26, 115)
                    end
                end
            end

            -- Update semua ular darat
            for _, sn in ipairs(A.Snakes) do
                if sn.isModel then
                    pcall(stepSnakeModel, sn, dt, now, ppos)
                else
                    pcall(stepSnake, sn, dt, now, ppos)
                end
            end

            -- Update semua buaya air
            for _, cr in ipairs(A.Crocs) do
                pcall(stepCroc, cr, dt, now, ppos, h)
            end
        end)
    end

    return A
end)()
Season._StopAmazon = AmazonSys.Stop

-- ===== NEGERI BAMBU (CHINA): POHON BAMBU SEMI-REALISTIS (COLLIDE, BERJAUHAN) + PANDA + DAUN BAMBU =====
local ChinaBambooSys = (function()
    local C = {
        Folder = nil,
        Conn = nil,
        Trees = {},
        Pandas = {},
        Leaves = {},
        TerrainParams = nil,
        Active = false,
    }
    local rng = Random.new()
    local TAU = math.pi * 2

    local STALK_COLORS = {
        Color3.fromRGB(96, 152, 64),
        Color3.fromRGB(112, 166, 74),
        Color3.fromRGB(84, 138, 56),
    }
    local LEAF_COLORS = {
        Color3.fromRGB(62, 142, 64),
        Color3.fromRGB(82, 164, 74),
        Color3.fromRGB(52, 124, 56),
        Color3.fromRGB(104, 178, 86),
    }

    local function raycastTerrainLand(x, z, refY)
        if not C.TerrainParams then return nil end
        local hit = workspace:Raycast(Vector3.new(x, refY + 140, z), Vector3.new(0, -320, 0), C.TerrainParams)
        if hit and hit.Instance and hit.Instance:IsA("Terrain") and hit.Material ~= Enum.Material.Water and hit.Normal.Y > 0.65 then
            return hit.Position
        end
        return nil
    end

    -- 1. Pohon Bambu Semi-Realistis (ruas silinder bersekat cincin + cabang & daun bambu runcing, BISA DITABRAK!)
    local function buildBambooTree(parentFolder)
        local m = Instance.new("Model")
        m.Name = "KurooBambooTree"

        local stalkCol = STALK_COLORS[rng:NextInteger(1, #STALK_COLORS)]
        local nodeCol  = Color3.fromRGB(
            math.max(20, math.floor(stalkCol.R * 255 * 0.66)),
            math.max(20, math.floor(stalkCol.G * 255 * 0.70)),
            math.max(20, math.floor(stalkCol.B * 255 * 0.62))
        )

        local segCount = rng:NextInteger(5, 6)
        local baseThick = rng:NextNumber(0.72, 1.02)
        local segLen = rng:NextNumber(3.6, 4.4)
        local leanX = math.rad(rng:NextNumber(-4.5, 4.5))
        local leanZ = math.rad(rng:NextNumber(-4.5, 4.5))

        local parts = {}
        local curY = 0

        for i = 1, segCount do
            local taper = 1 - ((i - 1) / segCount) * 0.32
            local thick = baseThick * taper
            local thisLen = segLen * (0.94 + rng:NextNumber(0, 0.12))

            -- Ruas batang bambu (Cylinder berorientasi vertikal, CanCollide = true agar bisa ditabrak!)
            local seg = Instance.new("Part")
            seg.Name = "Culm" .. tostring(i)
            seg.Shape = Enum.PartType.Cylinder
            seg.Size = Vector3.new(thisLen, thick, thick)
            seg.Color = stalkCol
            seg.Material = Enum.Material.SmoothPlastic
            seg.Anchored = true
            seg.CanCollide = true
            seg.CanTouch = false
            seg.CanQuery = false
            seg.CastShadow = true
            seg.Parent = m
            local segRel = CFrame.Angles(leanX, 0, leanZ) * CFrame.new(0, curY + thisLen * 0.5, 0) * CFrame.Angles(0, 0, math.rad(90))
            parts[#parts + 1] = { part = seg, rel = segRel }

            -- Cincin ruas (Node Ring) gelap realistis di tiap sambungan batang
            local ring = Instance.new("Part")
            ring.Name = "Node" .. tostring(i)
            ring.Shape = Enum.PartType.Cylinder
            ring.Size = Vector3.new(0.22, thick * 1.14, thick * 1.14)
            ring.Color = nodeCol
            ring.Material = Enum.Material.SmoothPlastic
            ring.Anchored = true
            ring.CanCollide = false
            ring.CanTouch = false
            ring.CanQuery = false
            ring.CastShadow = false
            ring.Parent = m
            local ringRel = CFrame.Angles(leanX, 0, leanZ) * CFrame.new(0, curY + thisLen, 0) * CFrame.Angles(0, 0, math.rad(90))
            parts[#parts + 1] = { part = ring, rel = ringRel }

            -- Ranting & rumpun daun bambu runcing di 2-3 ruas teratas
            if i >= segCount - 2 then
                local branchCount = (i == segCount) and 3 or 2
                for b = 1, branchCount do
                    local bAng = (b * (TAU / branchCount)) + (i * 1.15)
                    local twigLen = rng:NextNumber(2.0, 3.2)
                    local twig = Instance.new("Part")
                    twig.Name = "Twig"
                    twig.Shape = Enum.PartType.Cylinder
                    twig.Size = Vector3.new(twigLen, 0.14, 0.14)
                    twig.Color = nodeCol
                    twig.Material = Enum.Material.SmoothPlastic
                    twig.Anchored = true; twig.CanCollide = false; twig.CanTouch = false; twig.CanQuery = false; twig.CastShadow = false
                    twig.Parent = m
                    local twigBase = CFrame.Angles(leanX, 0, leanZ)
                        * CFrame.new(0, curY + thisLen * 0.92, 0)
                        * CFrame.Angles(0, bAng, 0)
                        * CFrame.Angles(math.rad(-42), 0, 0)
                    parts[#parts + 1] = { part = twig, rel = twigBase * CFrame.new(0, 0, -twigLen * 0.5) * CFrame.Angles(0, math.rad(90), 0) }

                    -- 3 helai daun bambu pipih runcing per ranting
                    for lf = -1, 1 do
                        local leaf = Instance.new("Part")
                        leaf.Name = "BambooLeaf"
                        leaf.Size = Vector3.new(0.42, 0.06, 2.35)
                        leaf.Color = LEAF_COLORS[rng:NextInteger(1, #LEAF_COLORS)]
                        leaf.Material = Enum.Material.Grass
                        leaf.Anchored = true; leaf.CanCollide = false; leaf.CanTouch = false; leaf.CanQuery = false; leaf.CastShadow = false
                        leaf.Parent = m
                        local lfRel = twigBase
                            * CFrame.new(0, 0, -twigLen)
                            * CFrame.Angles(math.rad(16), math.rad(lf * 34), 0)
                            * CFrame.new(0, 0, -1.05)
                        parts[#parts + 1] = { part = leaf, rel = lfRel }
                    end
                end
            end

            curY = curY + thisLen
        end

        m.Parent = parentFolder
        return { model = m, parts = parts, pos = Vector3.new(0, -10000, 0) }
    end

    local function placeBambooTree(tr, pos, yaw)
        tr.pos = pos
        local rootCF = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
        for _, it in ipairs(tr.parts) do
            it.part.CFrame = rootCF * it.rel
        end
    end

    -- Pastikan jarak antar pohon bambu BERJAUHAN (>= 26 studs) & tidak menimpa player (>= 12 studs)
    local function isTooCloseToOtherTrees(pos, selfTree, minSpacing)
        for _, other in ipairs(C.Trees) do
            if other ~= selfTree and other.pos.Y > -5000 then
                if (other.pos - pos).Magnitude < minSpacing then
                    return true
                end
            end
        end
        return false
    end

    local function spawnBambooAround(tr, centerPos, minR, maxR)
        for _ = 1, 16 do
            local ang = rng:NextNumber(0, TAU)
            local dist = rng:NextNumber(minR, maxR)
            local tx = centerPos.X + math.cos(ang) * dist
            local tz = centerPos.Z + math.sin(ang) * dist
            local gpos = raycastTerrainLand(tx, tz, centerPos.Y)
            if gpos and (gpos - centerPos).Magnitude >= 12 and not isTooCloseToOtherTrees(gpos, tr, 26) then
                placeBambooTree(tr, gpos, rng:NextNumber(0, TAU))
                return true
            end
        end
        return false
    end

    -- 2. Panda Semi-Realistis (Kepala PBR Panda Asli + Tubuh Beruang Berlekuk + 4 Kaki Sendi Lutut Melangkah Alami!)
    local PANDA_HEAD_IDS = { 93095893223421, 11000358033 }

    local function getPandaHeadTemplate()
        if C.PandaHeadTpl ~= nil then
            return C.PandaHeadTpl or nil
        end
        C.PandaHeadTpl = false
        for _, aid in ipairs(PANDA_HEAD_IDS) do
            local ok, objs = pcall(function()
                return game:GetObjects("rbxassetid://" .. tostring(aid))
            end)
            if ok and type(objs) == "table" and #objs > 0 then
                local h = objs[1]:FindFirstChild("Handle", true) or objs[1]:FindFirstChildWhichIsA("BasePart", true)
                if h and h:IsA("BasePart") then
                    local tpl = h:Clone()
                    tpl.Name = "RealisticPandaHead"
                    for _, ch in ipairs(tpl:GetChildren()) do
                        if ch:IsA("Attachment") or ch:IsA("Weld") or ch:IsA("WeldConstraint")
                            or ch:IsA("Script") or ch:IsA("LocalScript") or ch:IsA("TouchTransmitter") then
                            ch:Destroy()
                        end
                    end
                    tpl.Anchored = true
                    tpl.CanCollide = false
                    tpl.CanTouch = false
                    tpl.CanQuery = false
                    tpl.CastShadow = true
                    C.PandaHeadTpl = tpl
                end
                for _, o in ipairs(objs) do pcall(function() o:Destroy() end) end
                if C.PandaHeadTpl then break end
            end
        end
        return C.PandaHeadTpl or nil
    end

    local function buildPanda(parentFolder, headTpl)
        local m = Instance.new("Model")
        m.Name = "KurooChinaPanda"
        local whiteCol = Color3.fromRGB(244, 242, 236)
        local blackCol = Color3.fromRGB(20, 20, 24)
        local bodyParts = {}
        local headParts = {}
        local legs = {}

        local function mkP(nm, sz, col, shape, mat)
            local p = Instance.new("Part")
            p.Name = nm; p.Size = sz; p.Color = col
            if shape then p.Shape = shape end
            p.Material = mat or Enum.Material.Fabric
            p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false; p.CastShadow = true
            p.Parent = m
            return p
        end

        -- Anatomi badan beruang panda semi-realistis (dada hitam, perut putih besar, pinggul membulat, leher)
        bodyParts[#bodyParts + 1] = { part = mkP("Chest",  Vector3.new(2.35, 2.05, 1.85), blackCol, Enum.PartType.Ball), rel = CFrame.new(0, 1.82, -0.82) }
        bodyParts[#bodyParts + 1] = { part = mkP("Belly",  Vector3.new(2.55, 2.15, 2.55), whiteCol, Enum.PartType.Ball), rel = CFrame.new(0, 1.78, 0.28) }
        bodyParts[#bodyParts + 1] = { part = mkP("Rump",   Vector3.new(2.30, 1.95, 1.90), whiteCol, Enum.PartType.Ball), rel = CFrame.new(0, 1.72, 1.15) }
        bodyParts[#bodyParts + 1] = { part = mkP("Neck",   Vector3.new(1.45, 1.30, 1.35), whiteCol, Enum.PartType.Ball), rel = CFrame.new(0, 2.18, -1.55) }
        bodyParts[#bodyParts + 1] = { part = mkP("Tail",   Vector3.new(0.55, 0.48, 0.55), whiteCol, Enum.PartType.Ball), rel = CFrame.new(0, 1.72, 2.05) }

        -- Kepala: pakai Mesh PBR Realistic Panda Head asli Catalog jika tersedia (bisa menoleh & mengangguk!)
        if headTpl then
            local hp = headTpl:Clone()
            local sm = hp:FindFirstChildOfClass("SpecialMesh")
            local curMax = math.max(hp.Size.X, hp.Size.Y, hp.Size.Z, 0.2)
            local mult = 2.05 / curMax
            if sm then
                sm.Scale = sm.Scale * mult
            else
                hp.Size = hp.Size * mult
            end
            hp.Parent = m
            headParts[#headParts + 1] = { part = hp, rel = CFrame.new(0, 0.12, -0.52) * CFrame.Angles(0, math.pi, 0) }
        else
            headParts[#headParts + 1] = { part = mkP("Head",   Vector3.new(1.88, 1.68, 1.80), whiteCol, Enum.PartType.Ball), rel = CFrame.new(0, 0.12, -0.45) }
            headParts[#headParts + 1] = { part = mkP("Muzzle", Vector3.new(0.92, 0.65, 0.80), whiteCol, Enum.PartType.Ball), rel = CFrame.new(0, -0.14, -1.16) }
            headParts[#headParts + 1] = { part = mkP("Nose",   Vector3.new(0.36, 0.24, 0.22), blackCol, Enum.PartType.Ball, Enum.Material.SmoothPlastic), rel = CFrame.new(0, -0.02, -1.52) }
            for _, s in ipairs({ -1, 1 }) do
                headParts[#headParts + 1] = { part = mkP("Ear",      Vector3.new(0.56, 0.56, 0.34), blackCol, Enum.PartType.Ball), rel = CFrame.new(s * 0.74, 0.84, -0.38) }
                headParts[#headParts + 1] = { part = mkP("EyePatch", Vector3.new(0.46, 0.54, 0.26), blackCol, Enum.PartType.Ball), rel = CFrame.new(s * 0.42, 0.22, -1.18) * CFrame.Angles(0, 0, s * math.rad(-18)) }
                headParts[#headParts + 1] = { part = mkP("Eye",      Vector3.new(0.16, 0.16, 0.16), Color3.fromRGB(12, 12, 14), Enum.PartType.Ball, Enum.Material.SmoothPlastic), rel = CFrame.new(s * 0.40, 0.24, -1.29) }
            end
        end

        -- 4 Kaki bersendi 2 segmen (Paha Atas + Telapak Bawah) yang berayun dari pangkal bahu/pinggul!
        for _, dx in ipairs({ -0.86, 0.86 }) do
            for _, dz in ipairs({ -1.02, 1.12 }) do
                local upper = mkP("UpperLeg", Vector3.new(0.92, 0.78, 0.78), blackCol, Enum.PartType.Cylinder)
                local lower = mkP("LowerLeg", Vector3.new(0.84, 0.72, 0.72), blackCol, Enum.PartType.Cylinder)
                local paw   = mkP("Paw",      Vector3.new(0.76, 0.38, 0.92), blackCol, Enum.PartType.Ball)
                legs[#legs + 1] = {
                    upper = upper,
                    lower = lower,
                    paw = paw,
                    dx = dx,
                    dz = dz,
                    isFront = (dz < 0),
                }
            end
        end

        m.Parent = parentFolder
        return {
            model = m,
            bodyParts = bodyParts,
            headParts = headParts,
            legs = legs,
            pos = Vector3.new(0, -10000, 0),
            groundY = 0,
            yaw = rng:NextNumber(0, TAU),
            state = "idle",
            timer = rng:NextNumber(0.4, 2.0),
            target = nil,
            speed = rng:NextNumber(5.2, 6.8),
            phase = rng:NextNumber(0, TAU),
            idlePhase = rng:NextNumber(0, TAU),
            mv = 0,
            lastRay = 0,
        }
    end

    local function posePanda(pd)
        local walkBob   = math.sin(pd.phase * 2) * 0.10 * pd.mv
        local breathBob = math.sin(pd.idlePhase * 1.8) * 0.03 * (1 - pd.mv)
        local bodyRoll  = math.sin(pd.phase) * math.rad(4.5) * pd.mv
        local bodyPitch = math.cos(pd.phase * 2) * math.rad(2.0) * pd.mv

        local rootCF = CFrame.new(pd.pos.X, pd.pos.Y + walkBob + breathBob, pd.pos.Z)
            * CFrame.Angles(bodyPitch, pd.yaw, bodyRoll)

        for _, it in ipairs(pd.bodyParts) do
            it.part.CFrame = rootCF * it.rel
        end

        -- Animasi kepala: menoleh pelan kiri-kanan saat diam & mengangguk alami saat berjalan
        local headYaw   = math.sin(pd.idlePhase * 0.95) * math.rad(22) * (1 - pd.mv) + math.sin(pd.phase * 0.5) * math.rad(8) * pd.mv
        local headPitch = math.sin(pd.idlePhase * 1.6) * math.rad(8) * (1 - pd.mv) + math.sin(pd.phase * 2) * math.rad(5) * pd.mv
        local neckPivot = rootCF * CFrame.new(0, 2.32, -1.78) * CFrame.Angles(headPitch, headYaw, 0)
        for _, it in ipairs(pd.headParts) do
            it.part.CFrame = neckPivot * it.rel
        end

        -- Animasi 4 kaki melangkah dari sendi bahu/pinggul + tekukan lutut agar tidak kaku!
        for _, l in ipairs(pd.legs) do
            local gaitOff = ((l.dx * l.dz) > 0) and 0 or math.pi
            local hipAngle = math.sin(pd.phase + gaitOff) * math.rad(36) * pd.mv
            local liftPhase = math.max(0, math.cos(pd.phase + gaitOff))
            local kneeBend  = (l.isFront and -1 or 1) * (liftPhase * math.rad(28) * pd.mv)

            local hipPivot = rootCF * CFrame.new(l.dx, 1.48, l.dz) * CFrame.Angles(hipAngle, 0, 0)
            l.upper.CFrame = hipPivot * CFrame.new(0, -0.42, 0) * CFrame.Angles(0, 0, math.rad(90))

            local kneePivot = hipPivot * CFrame.new(0, -0.78, 0) * CFrame.Angles(kneeBend, 0, 0)
            l.lower.CFrame = kneePivot * CFrame.new(0, -0.36, 0) * CFrame.Angles(0, 0, math.rad(90))
            l.paw.CFrame   = kneePivot * CFrame.new(0, -0.70, -0.14)
        end
    end

    local function placePanda(pd, centerPos)
        for _ = 1, 16 do
            local ang = rng:NextNumber(0, TAU)
            local dist = rng:NextNumber(16, 85)
            local gpos = raycastTerrainLand(centerPos.X + math.cos(ang) * dist, centerPos.Z + math.sin(ang) * dist, centerPos.Y)
            if gpos then
                pd.pos = gpos
                pd.groundY = gpos.Y
                pd.yaw = rng:NextNumber(0, TAU)
                pd.state = "idle"
                pd.timer = rng:NextNumber(1.0, 3.5)
                pd.mv = 0
                posePanda(pd)
                return true
            end
        end
        return false
    end

    local function stepPanda(pd, dt, now, ppos)
        if (pd.pos - ppos).Magnitude > 165 or pd.pos.Y < -5000 then
            placePanda(pd, ppos)
            return
        end

        if pd.state == "idle" then
            pd.timer = pd.timer - dt
            if pd.timer <= 0 then
                local picked = false
                for _ = 1, 6 do
                    local ang = rng:NextNumber(0, TAU)
                    local dist = rng:NextNumber(10, 26)
                    local gp = raycastTerrainLand(pd.pos.X + math.cos(ang) * dist, pd.pos.Z + math.sin(ang) * dist, pd.pos.Y)
                    if gp and math.abs(gp.Y - pd.pos.Y) < 7 then
                        pd.target = gp
                        pd.state = "walk"
                        picked = true
                        break
                    end
                end
                if not picked then pd.timer = 1.8 end
            end
        else
            local to = Vector3.new(pd.target.X - pd.pos.X, 0, pd.target.Z - pd.pos.Z)
            if to.Magnitude < 1.4 then
                pd.state = "idle"
                pd.timer = rng:NextNumber(2.5, 6.0)
            else
                local dir = to.Unit
                local want = math.atan2(-dir.X, -dir.Z)
                local diff = (want - pd.yaw + math.pi) % TAU - math.pi
                pd.yaw = pd.yaw + math.clamp(diff, -2.6 * dt, 2.6 * dt)
                if math.abs(diff) < 1.1 then
                    local fx, fz = -math.sin(pd.yaw), -math.cos(pd.yaw)
                    pd.pos = Vector3.new(pd.pos.X + fx * pd.speed * dt, pd.pos.Y, pd.pos.Z + fz * pd.speed * dt)
                end
            end
        end

        if now - pd.lastRay > 0.12 then
            pd.lastRay = now
            local gp = raycastTerrainLand(pd.pos.X, pd.pos.Z, pd.pos.Y)
            if gp and math.abs(gp.Y - pd.groundY) < 8 then
                pd.groundY = gp.Y
            else
                pd.state = "idle"
                pd.timer = 1.5
            end
        end

        pd.pos = Vector3.new(pd.pos.X, pd.pos.Y + (pd.groundY - pd.pos.Y) * math.min(dt * 10, 1), pd.pos.Z)
        pd.mv = pd.mv + (((pd.state == "walk") and 1 or 0) - pd.mv) * math.min(dt * 7, 1)
        pd.phase = pd.phase + dt * pd.speed * 1.15 * pd.mv
        pd.idlePhase = pd.idlePhase + dt
        posePanda(pd)
    end

    -- 3. Efek Daun Pohon Bambu Berjatuhan (helai daun bambu pipih runcing melayang lembut)
    local function spawnFallingBambooLeaves(parentFolder, originPos)
        local leafCount = isMobile and 20 or 36
        for _ = 1, leafCount do
            local sc = rng:NextNumber(0.8, 1.35)
            local lf = Instance.new("Part")
            lf.Name = "FallingBambooLeaf"
            lf.Size = Vector3.new(0.24 * sc, 0.04, 1.05 * sc)
            lf.Color = LEAF_COLORS[rng:NextInteger(1, #LEAF_COLORS)]
            lf.Material = Enum.Material.Grass
            lf.Anchored = true; lf.CanCollide = false; lf.CanTouch = false; lf.CanQuery = false; lf.CastShadow = false
            lf.Parent = parentFolder

            local off = Vector3.new(rng:NextNumber(-46, 46), rng:NextNumber(-2, 34), rng:NextNumber(-46, 46))
            lf.CFrame = CFrame.new(originPos + off)
            C.Leaves[#C.Leaves + 1] = {
                part = lf,
                offset = off,
                fallSpeed = rng:NextNumber(2.2, 4.4),
                swayAmp = rng:NextNumber(2.0, 4.2),
                swayFreq = rng:NextNumber(0.8, 1.6),
                phase = rng:NextNumber(0, TAU),
                rotX = rng:NextNumber(0, TAU),
                rotY = rng:NextNumber(0, TAU),
                rotZ = rng:NextNumber(0, TAU),
                rxSpd = rng:NextNumber(-2.6, 2.6),
                rySpd = rng:NextNumber(-3.2, 3.2),
            }
        end
    end

    function C.Stop()
        C.Active = false
        if C.Conn then pcall(function() C.Conn:Disconnect() end); C.Conn = nil end
        if C.Folder then pcall(function() C.Folder:Destroy() end); C.Folder = nil end
        table.clear(C.Trees)
        table.clear(C.Pandas)
        table.clear(C.Leaves)
        C.TerrainParams = nil
    end

    function C.Start()
        C.Stop()
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local cam = getCamera()
        local origin = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 10, 0)

        C.Active = true
        local folder = Instance.new("Folder")
        folder.Name = "KurooChinaBambooWorld"
        folder.Parent = workspace
        C.Folder = folder

        C.TerrainParams = RaycastParams.new()
        C.TerrainParams.FilterType = Enum.RaycastFilterType.Include
        C.TerrainParams.FilterDescendantsInstances = terrain and { terrain } or {}
        C.TerrainParams.IgnoreWater = false

        -- 1. Pohon bambu semi-realistis berjauhan (>= 26 studs) di seluruh map
        local treeCount = isMobile and 14 or 24
        for _ = 1, treeCount do
            local tr = buildBambooTree(folder)
            spawnBambooAround(tr, origin, 14, 148)
            C.Trees[#C.Trees + 1] = tr
        end

        -- 2. Panda semi-realistis berjalan di terrain (async load kepala PBR Realistic Panda)
        task.spawn(function()
            local headTpl = getPandaHeadTemplate()
            if not C.Active or not C.Folder or not C.Folder.Parent then return end
            local rNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local curOrigin = (rNow and rNow.Position) or origin
            local pandaCount = isMobile and 3 or 4
            for _ = 1, pandaCount do
                if not C.Active then return end
                local pd = buildPanda(folder, headTpl)
                placePanda(pd, curOrigin)
                C.Pandas[#C.Pandas + 1] = pd
            end
        end)

        -- 3. Daun pohon bambu berjatuhan
        spawnFallingBambooLeaves(folder, origin)

        local elapsed = 0
        local treeAccum = 0
        local treeCursor = 1

        C.Conn = RunService.Heartbeat:Connect(function(dt)
            if not C.Active or not C.Folder or not C.Folder.Parent then return end
            dt = math.min(dt, 0.1)
            elapsed = elapsed + dt
            local now = os.clock()

            local r = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local ppos = (r and r.Position) or (getCamera() and getCamera().CFrame.Position)
            if not ppos then return end

            -- Recycle pohon bambu yang tertinggal jauh (> 165 studs) ke area baru di depan player (tetap berjauhan!)
            treeAccum = treeAccum + dt
            if treeAccum >= 0.35 and #C.Trees > 0 then
                treeAccum = 0
                local batch = math.min(3, #C.Trees)
                for _ = 1, batch do
                    local tr = C.Trees[treeCursor]
                    treeCursor = (treeCursor % #C.Trees) + 1
                    if tr and (tr.pos - ppos).Magnitude > 165 then
                        spawnBambooAround(tr, ppos, 48, 152)
                    end
                end
            end

            -- Update semua panda
            for _, pd in ipairs(C.Pandas) do
                pcall(stepPanda, pd, dt, now, ppos)
            end

            -- Update daun bambu berjatuhan
            for _, lf in ipairs(C.Leaves) do
                lf.offset = Vector3.new(lf.offset.X, lf.offset.Y - lf.fallSpeed * dt, lf.offset.Z)
                if lf.offset.Y < -8 then
                    lf.offset = Vector3.new(rng:NextNumber(-46, 46), rng:NextNumber(26, 36), rng:NextNumber(-46, 46))
                end
                lf.rotX = lf.rotX + lf.rxSpd * dt
                lf.rotY = lf.rotY + lf.rySpd * dt
                local sx = math.sin(elapsed * lf.swayFreq + lf.phase) * lf.swayAmp
                local sz = math.cos(elapsed * lf.swayFreq * 0.75 + lf.phase) * lf.swayAmp
                lf.part.CFrame = CFrame.new(ppos.X + lf.offset.X + sx, ppos.Y + lf.offset.Y, ppos.Z + lf.offset.Z + sz)
                    * CFrame.Angles(lf.rotX, lf.rotY, lf.rotZ)
            end
        end)
    end

    return C
end)()
Season._StopChina = ChinaBambooSys.Stop

local function applySeasonMode(modeName)
    seasonTaskId = seasonTaskId + 1
    local myTaskId = seasonTaskId

    if modeName == "Normal (OFF)" or modeName == "Default" then
        disableSeasonMode(false)
        notify("Season Mode", "Map dikembalikan ke kondisi normal.", 2)
        return
    end

    if modeName == "Christmas Winter" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        activeSeasonMode = "Christmas Winter"
        Season.Active = "Christmas Winter"
        notify("Season Mode", "Mengaktifkan Christmas Winter (Sky + Salju 3D + Snowman + Rusa + Kado)...", 2.5)

        -- 1. Skybox Seamless + Winter Atmosphere + Lighting
        if not SkyShaderPresets["Christmas Winter"] then
            SkyShaderPresets["Christmas Winter"] = {
                ClockTime  = 15.8,
                Brightness = 2.45,
                Ambient    = Color3.fromRGB(145, 165, 190),
                Outdoor    = Color3.fromRGB(185, 205, 228),
                Exposure   = 0.14,
                Skybox = {
                    Bk = "rbxassetid://18603249071",
                    Dn = "rbxassetid://18603241716",
                    Ft = "rbxassetid://18603244510",
                    Lf = "rbxassetid://18603245276",
                    Rt = "rbxassetid://18603246382",
                    Up = "rbxassetid://18603261859",
                    StarCount = 3000,
                    SunSize   = 22,
                    MoonSize  = 12,
                },
                Atmosphere = {
                    Density = 0.42,
                    Offset  = 0.15,
                    Color   = Color3.fromRGB(218, 232, 248),
                    Decay   = Color3.fromRGB(165, 195, 228),
                    Glare   = 0.35,
                    Haze    = 2.4,
                },
                Bloom = { Intensity = 0.65, Size = 26, Threshold = 0.88 },
                CC    = { Brightness = 0.03, Contrast = 0.1, Saturation = -0.12, TintColor = Color3.fromRGB(236, 246, 255) },
                SunRays = { Intensity = 0.1, Spread = 0.8 },
                Clouds = { Cover = 0.78, Density = 0.75, Color = Color3.fromRGB(238, 246, 255) },
            }
        end
        applySkyShaderPreset("Christmas Winter")

        -- 2. Hujan Salju Kristal (Model Salju 2-Layer) + Suara Angin Dingin
        setWeatherMode("Snowfall (Salju)")
        SeasonAudio.Play("WinterWind")

        -- 3. Ubah Warna Terrain (Tanah & Rumput 3D jadi Putih Salju Instan!)
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            for mat, snowCol in pairs(SEASON_TERRAIN_SNOW_COLORS) do
                if seasonTerrainSnapshots[mat] == nil then
                    local ok, orig = pcall(function() return terrain:GetMaterialColor(mat) end)
                    if ok and orig then
                        seasonTerrainSnapshots[mat] = orig
                    end
                end
                pcall(function()
                    terrain:SetMaterialColor(mat, snowCol)
                end)
            end
        end

        -- 4. Bekukan Terrain Air -> Es Padat (bisa diinjak!) + Ubah Part Rumput / Tanah / Air secara bertahap
        task.spawn(function()
            freezeTerrainWaterToIce(myTaskId)
            if seasonTaskId ~= myTaskId then return end

            local descendants = workspace:GetDescendants()
            local processed = 0
            for _, inst in ipairs(descendants) do
                if seasonTaskId ~= myTaskId then return end
                if isWaterPart(inst) then
                    if not seasonPartSnapshots[inst] then
                        seasonPartSnapshots[inst] = {
                            Color        = inst.Color,
                            Material     = inst.Material,
                            Transparency = inst.Transparency,
                            CanCollide   = inst.CanCollide,
                        }
                    end
                    pcall(function()
                        inst.Material = Enum.Material.Ice
                        inst.Color = Color3.fromRGB(185, 224, 248)
                        inst.Transparency = 0.15
                        inst.CanCollide = true
                    end)
                elseif shouldSnowifyPart(inst) then
                    if not seasonPartSnapshots[inst] then
                        seasonPartSnapshots[inst] = {
                            Color = inst.Color,
                            Material = inst.Material,
                        }
                    end
                    local isStone = (inst.Material == Enum.Material.Rock or inst.Material == Enum.Material.Slate)
                    pcall(function()
                        inst.Material = Enum.Material.Snow
                        inst.Color = isStone and Color3.fromRGB(222, 234, 248) or Color3.fromRGB(238, 245, 255)
                    end)
                end
                processed = processed + 1
                if processed % 350 == 0 then
                    task.wait()
                end
            end
            if seasonTaskId == myTaskId then
                -- 5. Spawn ~15 kado Natal random + 8 Snowman + 5 Rusa berjalan
                spawnRandomChristmasGifts(15)
                pcall(XmasZoo.Start)
                notify("Season Mode", "Christmas Winter aktif! (Air Beku Jadi Es + Salju 3D + Snowman + Rusa)", 2.5)
            end
        end)
    elseif modeName == "Musim Hujan" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        activeSeasonMode = "Musim Hujan"
        Season.Active = "Musim Hujan"
        notify("Season Mode", "Mengaktifkan Musim Hujan (Mendung + Hujan Deras + Tanah Basah)...", 2.5)

        if not SkyShaderPresets["Musim Hujan"] then
            SkyShaderPresets["Musim Hujan"] = {
                ClockTime  = 15.0,
                Brightness = 1.05,
                Ambient    = Color3.fromRGB(80, 90, 105),
                Outdoor    = Color3.fromRGB(100, 110, 125),
                Exposure   = -0.3,
                Atmosphere = {
                    Density = 0.45,
                    Offset  = 0.1,
                    Color   = Color3.fromRGB(150, 160, 175),
                    Decay   = Color3.fromRGB(100, 110, 125),
                    Glare   = 0,
                    Haze    = 2.4,
                },
                Bloom = { Intensity = 0.3, Size = 22, Threshold = 1.0 },
                CC    = { Brightness = -0.02, Contrast = 0.12, Saturation = -0.3, TintColor = Color3.fromRGB(190, 203, 220) },
                SunRays = { Intensity = 0.0, Spread = 0.5 },
                Clouds = { Cover = 0.95, Density = 0.9, Color = Color3.fromRGB(120, 128, 140) },
            }
        end
        applySkyShaderPreset("Musim Hujan")
        setWeatherMode("Hujan (Rain)")
        applyWetGround(1.0)
        notify("Season Mode", "Musim Hujan aktif sepenuhnya!", 2.5)
    elseif modeName == "Dreamcore" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        setWeatherMode("Normal")
        activeSeasonMode = "Dreamcore"
        Season.Active = "Dreamcore"
        notify("Season", "Mengaktifkan Dreamcore...", 2)

        if not SkyShaderPresets["Dreamcore"] then
            SkyShaderPresets["Dreamcore"] = {
                ClockTime  = 14.8,
                Brightness = 2.55,
                Ambient    = Color3.fromRGB(142, 136, 168),
                Outdoor    = Color3.fromRGB(185, 178, 212),
                Exposure   = 0.16,
                Skybox = {
                    Bk = "rbxassetid://18603249071",
                    Dn = "rbxassetid://18603241716",
                    Ft = "rbxassetid://18603244510",
                    Lf = "rbxassetid://18603245276",
                    Rt = "rbxassetid://18603246382",
                    Up = "rbxassetid://18603261859",
                    StarCount = 4000,
                    SunSize   = 26,
                    MoonSize  = 14,
                },
                Atmosphere = {
                    Density = 0.30,
                    Offset  = 0.12,
                    Color   = Color3.fromRGB(228, 222, 246),
                    Decay   = Color3.fromRGB(164, 158, 206),
                    Glare   = 0.45,
                    Haze    = 2.1,
                },
                Bloom = { Intensity = 0.72, Size = 32, Threshold = 0.84 },
                CC    = { Brightness = 0.03, Contrast = 0.12, Saturation = 0.18, TintColor = Color3.fromRGB(246, 238, 255) },
                SunRays = { Intensity = 0.14, Spread = 0.8 },
                Clouds = { Cover = 0.68, Density = 0.72, Color = Color3.fromRGB(248, 242, 255) },
            }
        end
        applySkyShaderPreset("Dreamcore")
        Lighting.FogColor = Color3.fromRGB(224, 218, 240)
        Lighting.FogStart = 45
        Lighting.FogEnd   = 420

        -- Warna rumput terrain menjadi hijau padang dreamy
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local dreamTerrain = {
                [Enum.Material.Grass]      = Color3.fromRGB(108, 196, 114),
                [Enum.Material.LeafyGrass] = Color3.fromRGB(122, 206, 126),
            }
            for mat, col in pairs(dreamTerrain) do
                if seasonTerrainSnapshots[mat] == nil then
                    local ok, orig = pcall(function() return terrain:GetMaterialColor(mat) end)
                    if ok and orig then seasonTerrainSnapshots[mat] = orig end
                end
                pcall(function() terrain:SetMaterialColor(mat, col) end)
            end
        end

        -- Aktifkan Bunga Mawar 3D dinamis di Terrain + Fog + Entity 3x + Suara Angin
        pcall(DreamcoreSys.Start)
        SeasonAudio.Play("MistWind")
        notify("Season", "Dreamcore aktif!", 2.5)
    elseif modeName == "Hutan Amazon" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        setWeatherMode("Normal")
        activeSeasonMode = "Hutan Amazon"
        Season.Active = "Hutan Amazon"
        notify("Season", "Mengaktifkan Hutan Amazon...", 2)

        if not SkyShaderPresets["Hutan Amazon"] then
            SkyShaderPresets["Hutan Amazon"] = {
                ClockTime  = 11.4,
                Brightness = 2.15,
                Ambient    = Color3.fromRGB(36, 88, 82),
                Outdoor    = Color3.fromRGB(72, 136, 124),
                Exposure   = -0.04,
                Skybox = {
                    Bk = "rbxassetid://18603249071",
                    Dn = "rbxassetid://18603241716",
                    Ft = "rbxassetid://18603244510",
                    Lf = "rbxassetid://18603245276",
                    Rt = "rbxassetid://18603246382",
                    Up = "rbxassetid://18603261859",
                    StarCount = 1500,
                    SunSize   = 22,
                    MoonSize  = 11,
                },
                Atmosphere = {
                    Density = 0.34,
                    Offset  = 0.14,
                    Color   = Color3.fromRGB(110, 182, 168),
                    Decay   = Color3.fromRGB(44, 96, 90),
                    Glare   = 0.35,
                    Haze    = 2.1,
                },
                Bloom = { Intensity = 0.42, Size = 24, Threshold = 0.92 },
                CC    = { Brightness = -0.02, Contrast = 0.14, Saturation = 0.16, TintColor = Color3.fromRGB(218, 248, 240) },
                SunRays = { Intensity = 0.22, Spread = 0.85 },
                Clouds = { Cover = 0.65, Density = 0.75, Color = Color3.fromRGB(220, 242, 238) },
            }
        end
        applySkyShaderPreset("Hutan Amazon")

        -- Warna rumput tropis rimba & air sungai agak keruh kehijauan
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local amazonTerrain = {
                [Enum.Material.Grass]      = Color3.fromRGB(54, 126, 62),
                [Enum.Material.LeafyGrass] = Color3.fromRGB(46, 114, 56),
                [Enum.Material.Ground]     = Color3.fromRGB(78, 66, 46),
                [Enum.Material.Mud]        = Color3.fromRGB(64, 52, 38),
            }
            for mat, col in pairs(amazonTerrain) do
                if seasonTerrainSnapshots[mat] == nil then
                    local ok, orig = pcall(function() return terrain:GetMaterialColor(mat) end)
                    if ok and orig then seasonTerrainSnapshots[mat] = orig end
                end
                pcall(function() terrain:SetMaterialColor(mat, col) end)
            end

            if not seasonWaterPropsSnap then
                seasonWaterPropsSnap = {
                    WaterColor        = terrain.WaterColor,
                    WaterWaveSize     = terrain.WaterWaveSize,
                    WaterWaveSpeed    = terrain.WaterWaveSpeed,
                    WaterTransparency = terrain.WaterTransparency,
                    WaterReflectance  = terrain.WaterReflectance,
                }
            end
            pcall(function()
                terrain.WaterColor        = Color3.fromRGB(58, 86, 52) -- Air sungai Amazon agak keruh
                terrain.WaterTransparency = 0.08
                terrain.WaterReflectance  = 0.18
                terrain.WaterWaveSize     = 0.18
                terrain.WaterWaveSpeed    = 9
            end)
        end

        pcall(AmazonSys.Start)
        SeasonAudio.Play("JungleBirds")
        notify("Season", "Hutan Amazon aktif!", 2.5)
    elseif modeName == "Negeri Bambu (China)" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        setWeatherMode("Normal")
        activeSeasonMode = "Negeri Bambu (China)"
        Season.Active = "Negeri Bambu (China)"
        notify("Season", "Mengaktifkan Negeri Bambu (China)...", 2)

        if not SkyShaderPresets["Negeri Bambu (China)"] then
            SkyShaderPresets["Negeri Bambu (China)"] = {
                ClockTime  = 16.2,
                Brightness = 2.35,
                Ambient    = Color3.fromRGB(92, 128, 102),
                Outdoor    = Color3.fromRGB(142, 178, 148),
                Exposure   = 0.08,
                Skybox = {
                    Bk = "rbxassetid://18603249071",
                    Dn = "rbxassetid://18603241716",
                    Ft = "rbxassetid://18603244510",
                    Lf = "rbxassetid://18603245276",
                    Rt = "rbxassetid://18603246382",
                    Up = "rbxassetid://18603261859",
                    StarCount = 2000,
                    SunSize   = 24,
                    MoonSize  = 11,
                },
                Atmosphere = {
                    Density = 0.28,
                    Offset  = 0.16,
                    Color   = Color3.fromRGB(205, 232, 212),
                    Decay   = Color3.fromRGB(112, 152, 128),
                    Glare   = 0.45,
                    Haze    = 1.8,
                },
                Bloom = { Intensity = 0.52, Size = 26, Threshold = 0.9 },
                CC    = { Brightness = 0.02, Contrast = 0.1, Saturation = 0.12, TintColor = Color3.fromRGB(242, 252, 240) },
                SunRays = { Intensity = 0.24, Spread = 0.88 },
                Clouds = { Cover = 0.58, Density = 0.65, Color = Color3.fromRGB(244, 250, 244) },
            }
        end
        applySkyShaderPreset("Negeri Bambu (China)")

        -- Warna rumput lembah bambu hijau giok lembut
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local chinaTerrain = {
                [Enum.Material.Grass]      = Color3.fromRGB(82, 156, 78),
                [Enum.Material.LeafyGrass] = Color3.fromRGB(72, 144, 70),
            }
            for mat, col in pairs(chinaTerrain) do
                if seasonTerrainSnapshots[mat] == nil then
                    local ok, orig = pcall(function() return terrain:GetMaterialColor(mat) end)
                    if ok and orig then seasonTerrainSnapshots[mat] = orig end
                end
                pcall(function() terrain:SetMaterialColor(mat, col) end)
            end
        end

        pcall(ChinaBambooSys.Start)
        SeasonAudio.Play("JungleBirds")
        notify("Season", "Negeri Bambu (China) aktif!", 2.5)
    elseif modeName == "Musim Gugur (Autumn)" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        activeSeasonMode = "Musim Gugur (Autumn)"
        Season.Active = "Musim Gugur (Autumn)"
        notify("Season Mode", "Mengaktifkan Musim Gugur (Golden Brown + Terrain Autumn + Daun Kering Gugur)...", 2.5)

        if not SkyShaderPresets["Musim Gugur (Autumn)"] then
            SkyShaderPresets["Musim Gugur (Autumn)"] = {
                ClockTime  = 15.2,
                Brightness = 2.2,
                Ambient    = Color3.fromRGB(118, 102, 82),
                Outdoor    = Color3.fromRGB(158, 138, 108),
                Exposure   = 0.05,
                Skybox = {
                    Bk = "rbxassetid://18603249071",
                    Dn = "rbxassetid://18603241716",
                    Ft = "rbxassetid://18603244510",
                    Lf = "rbxassetid://18603245276",
                    Rt = "rbxassetid://18603246382",
                    Up = "rbxassetid://18603261859",
                    StarCount = 2000,
                    SunSize   = 20,
                    MoonSize  = 11,
                },
                Atmosphere = {
                    Density = 0.28,
                    Offset  = 0.2,
                    Color   = Color3.fromRGB(224, 210, 188),
                    Decay   = Color3.fromRGB(178, 154, 124),
                    Glare   = 0.25,
                    Haze    = 1.4,
                },
                Bloom = { Intensity = 0.35, Size = 22, Threshold = 0.96 },
                CC    = { Brightness = 0.01, Contrast = 0.1, Saturation = -0.04, TintColor = Color3.fromRGB(252, 244, 232) },
                SunRays = { Intensity = 0.12, Spread = 0.75 },
                Clouds = { Cover = 0.52, Density = 0.6, Color = Color3.fromRGB(246, 238, 226) },
            }
        end
        applySkyShaderPreset("Musim Gugur (Autumn)")
        setWeatherMode("Daun Gugur (Autumn)")
        SeasonAudio.Play("MistWind")

        -- Ubah warna Terrain menjadi nuansa Golden Brown lembut & natural
        local autumnTerrainColors = {
            [Enum.Material.Grass]      = Color3.fromRGB(154, 128, 78),
            [Enum.Material.LeafyGrass] = Color3.fromRGB(164, 124, 72),
            [Enum.Material.Ground]     = Color3.fromRGB(126, 98, 68),
            [Enum.Material.Mud]        = Color3.fromRGB(108, 84, 58),
            [Enum.Material.Sand]       = Color3.fromRGB(182, 158, 118),
            [Enum.Material.Rock]       = Color3.fromRGB(128, 116, 100),
            [Enum.Material.Slate]      = Color3.fromRGB(122, 112, 98),
            [Enum.Material.Snow]       = Color3.fromRGB(218, 202, 178),
        }
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            for mat, autCol in pairs(autumnTerrainColors) do
                if seasonTerrainSnapshots[mat] == nil then
                    local ok, orig = pcall(function() return terrain:GetMaterialColor(mat) end)
                    if ok and orig then
                        seasonTerrainSnapshots[mat] = orig
                    end
                end
                pcall(function()
                    terrain:SetMaterialColor(mat, autCol)
                end)
            end
        end

        -- Ubah Part rumput / daun / tanah di Workspace menjadi warna musim gugur lembut secara bertahap
        task.spawn(function()
            local foliageCols = {
                Color3.fromRGB(184, 118, 58),
                Color3.fromRGB(196, 154, 76),
                Color3.fromRGB(156, 86, 54),
                Color3.fromRGB(148, 112, 68),
            }
            local descendants = workspace:GetDescendants()
            local processed = 0
            for _, inst in ipairs(descendants) do
                if seasonTaskId ~= myTaskId then return end
                if shouldSnowifyPart(inst) then
                    if not seasonPartSnapshots[inst] then
                        seasonPartSnapshots[inst] = {
                            Color = inst.Color,
                            Material = inst.Material,
                        }
                    end
                    local lname = string.lower(inst.Name)
                    local isFoliage = lname:find("leaf", 1, true) or lname:find("leaves", 1, true)
                        or lname:find("foliage", 1, true) or lname:find("bush", 1, true)
                        or lname:find("tree", 1, true) or lname:find("daun", 1, true)
                        or lname:find("hedge", 1, true)
                    local isStone = (inst.Material == Enum.Material.Rock or inst.Material == Enum.Material.Slate)
                    pcall(function()
                        if isFoliage then
                            inst.Color = foliageCols[math.random(1, #foliageCols)]
                        elseif isStone then
                            inst.Color = Color3.fromRGB(130, 118, 102)
                        else
                            inst.Color = Color3.fromRGB(156, 126, 78)
                        end
                    end)
                end
                processed = processed + 1
                if processed % 350 == 0 then
                    task.wait()
                end
            end
            if seasonTaskId == myTaskId then
                notify("Season Mode", "Musim Gugur (Autumn) aktif sepenuhnya!", 2.5)
            end
        end)
    end
end

Season.Apply = applySeasonMode
Season.Disable = disableSeasonMode
end

-- ========== Tab 3: Visuals ==========
local tabVisuals = window:AddTab({ Name = "Visuals" })

do
local sectionSeason = tabVisuals:AddSection({ Name = "Season Mode" })
local isSyncingSeasonUI = false
local seasonDropdown

seasonDropdown = sectionSeason:AddDropdown({
    Name = "Season",
    Options = {
        "Normal (OFF)",
        "Christmas Winter",
        "Musim Hujan",
        "Dreamcore",
        "Hutan Amazon",
        "Negeri Bambu (China)",
        "Musim Gugur (Autumn)",
    },
    Default = "Normal (OFF)",
    Callback = function(modeName)
        if isSyncingSeasonUI then return end
        Season.Apply(modeName)
    end,
})

sectionSeason:AddToggle({
    Name = "Suara Musim",
    Default = true,
    Callback = function(state)
        SeasonAudio.SetEnabled(state)
    end,
})

sectionSeason:AddSlider({
    Name = "Volume",
    Min = 0,
    Max = 100,
    Default = 45,
    Callback = function(val)
        SeasonAudio.SetVolume(val)
    end,
})

sectionSeason:AddButton({
    Name = "Reset Season",
    Callback = function()
        isSyncingSeasonUI = true
        Season.Disable(false)
        if seasonDropdown then pcall(function() seasonDropdown:Set("Normal (OFF)") end) end
        isSyncingSeasonUI = false
        notify("Season", "Map dikembalikan normal.", 2)
    end,
})
end

local sectionBrightness = tabVisuals:AddSection({ Name = "Lighting" })
local isSyncingEnvUI = false
local darknessSlider, fogSlider, brightnessSlider, cinematicBorderToggle

darknessSlider = sectionBrightness:AddSlider({
    Name = "Kegelapan",
    Min = 0,
    Max = 100,
    Default = 0,
    Callback = function(val)
        if isSyncingEnvUI then return end
        VisualEnv.SetDarkness(val)
    end,
})

fogSlider = sectionBrightness:AddSlider({
    Name = "Kabut",
    Min = 0,
    Max = 100,
    Default = 0,
    Callback = function(val)
        if isSyncingEnvUI then return end
        VisualEnv.SetFog(val)
    end,
})

brightnessSlider = sectionBrightness:AddSlider({
    Name = "Brightness",
    Min = 0,
    Max = 10,
    Default = math.clamp(math.floor(originalBrightness + 0.5), 0, 10),
    Callback = function(val)
        if isSyncingEnvUI then return end
        setBrightness(val)
    end,
})

cinematicBorderToggle = sectionBrightness:AddToggle({
    Name = "Cinematic Border",
    Default = false,
    Callback = function(state)
        if isSyncingEnvUI then return end
        VisualEnv.SetCinematicBorder(state, false)
    end,
})

sectionBrightness:AddButton({
    Name = "Reset Lighting",
    Callback = function()
        isSyncingEnvUI = true
        VisualEnv.ResetAll(false)
        VisualEnv.SetCinematicBorder(false, false)
        resetBrightness()
        if darknessSlider        then pcall(function() darknessSlider:Set(0) end) end
        if fogSlider             then pcall(function() fogSlider:Set(0) end) end
        if brightnessSlider      then pcall(function() brightnessSlider:Set(math.clamp(math.floor(originalBrightness + 0.5), 0, 10)) end) end
        if cinematicBorderToggle then pcall(function() cinematicBorderToggle:Set(false) end) end
        isSyncingEnvUI = false
        notify("Lighting", "Lighting di-reset.", 2)
    end,
})

local sectionShader = tabVisuals:AddSection({ Name = "Sky & Weather" })
local isSyncingShaderUI = false
local skyDropdown, timeSetSlider, weatherDropdown

skyDropdown = sectionShader:AddDropdown({
    Name = "Sky & Shader",
    Options = {
        "Default",
        "Realistic RTX Day",
        "DLSS / Ultra RTX",
        "Cinematic",
        "Senja",
        "Vibrant Anime",
        "Cyberpunk Neon",
        "Classical Sunset Sky",
        "Pink Sky",
        "Cloudy Day Sky",
        "Purple Pink Clouds",
    },
    Default = "Default",
    Callback = function(presetName)
        if isSyncingShaderUI then return end
        applySkyShaderPreset(presetName)
        isSyncingShaderUI = true
        if timeSetSlider then
            timeSetSlider:Set(math.clamp(math.floor(Lighting.ClockTime + 0.5), 0, 24))
        end
        if brightnessSlider then
            brightnessSlider:Set(math.clamp(math.floor(Lighting.Brightness + 0.5), 0, 10))
        end
        isSyncingShaderUI = false
        notify("Sky & Shader", presetName, 2)
    end,
})

timeSetSlider = sectionShader:AddSlider({
    Name = "Jam",
    Min = 0,
    Max = 24,
    Default = math.clamp(math.floor(OriginalLightingSnapshot.ClockTime + 0.5), 0, 24),
    Callback = function(val)
        if isSyncingShaderUI then return end
        Lighting.ClockTime = val
    end,
})

weatherDropdown = sectionShader:AddDropdown({
    Name = "Cuaca",
    Options = {
        "Normal",
        "Hujan (Rain)",
        "Snowfall (Salju)",
        "Daun Gugur (Autumn)",
    },
    Default = "Normal",
    Callback = function(mode)
        if isSyncingShaderUI then return end
        setWeatherMode(mode)
        notify("Cuaca", mode, 2)
    end,
})

sectionShader:AddButton({
    Name = "Reset Visual",
    Callback = function()
        resetAllVisualShaders()
        isSyncingShaderUI = true
        if skyDropdown     then pcall(function() skyDropdown:Set("Default") end) end
        if weatherDropdown then pcall(function() weatherDropdown:Set("Normal") end) end
        if timeSetSlider   then timeSetSlider:Set(math.clamp(math.floor(OriginalLightingSnapshot.ClockTime + 0.5), 0, 24)) end
        if brightnessSlider then brightnessSlider:Set(math.clamp(math.floor(OriginalLightingSnapshot.Brightness + 0.5), 0, 10)) end
        isSyncingShaderUI = false
        notify("Visual", "Visual di-reset.", 2)
    end,
})

local sectionTheme = tabVisuals:AddSection({ Name = "UI Theme" })
sectionTheme:AddDropdown({
    Name = "Tema",
    Options = {
        "Persona5",
        "Dark",
        "Light",
        "Crimson",
        "Midnight",
        "Red",
        "Violet",
        "Indigo",
        "Sky",
        "Emerald",
        "Rose",
        "Amber",
        "Monokai Pro",
        "Cotton Candy",
        "Rainbow",
    },
    Default = "Persona5",
    Callback = function(themeName)
        window:SetTheme(themeName)
        notify("UI Theme", "Tema diganti ke " .. themeName, 2)
    end,
})

sectionTheme:AddColorPicker({
    Name = "Custom Neon Accent",
    Color = Color3.fromRGB(255, 130, 20),
    Callback = function(color)
        window:ModifyTheme({ Neon = color })
    end,
})

    window:OnUnload(function()
        pcall(function()
            if Season and Season.Active ~= "Normal (OFF)" and Season.Disable then
                Season.Disable(true)
            end
        end)
        pcall(function()
            SeasonAudio.Stop(true)
            VisualEnv.ResetAll(true)
            VisualEnv.SetCinematicBorder(false, true)
        end)
    end)
end