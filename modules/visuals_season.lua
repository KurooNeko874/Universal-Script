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
        AlienInvasion = {
            "rbxassetid://9114222045",     -- Sci-Fi Deep Ambience (Roblox Official)
            "rbxassetid://9114221890",     -- Space Drone Ambience (Roblox Official)
            "rbxassetid://9056698612",     -- Heavy Wind Drone Fallback (Low Pitch)
            "rbxassetid://6455667685",     -- Wind Fallback
        },
        JurassicEra = {
            "rbxassetid://9116970949",     -- Prehistoric Jungle Ambience (Roblox Official)
            "rbxassetid://9120769331",     -- Deep Forest Wind Ambience
            "rbxassetid://9056698612",     -- Wind Fallback
        },
        NewYearNight = {
            "rbxassetid://6455667685",     -- Soft Winter Night Wind Ambience
            "rbxassetid://9120769331",     -- Night Breeze Fallback
            "rbxassetid://9056698612",     -- Wind Fallback
        },
        DesertWind = {
            "rbxassetid://9056698612",     -- Howling Desert Sandstorm Wind
            "rbxassetid://6455667685",     -- Dry Wind Ambience Fallback
            "rbxassetid://9120769331",     -- Wind Fallback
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
                snd.PlaybackSpeed = (kind == "MistWind") and 0.82 or ((kind == "WinterWind") and 0.92 or ((kind == "AlienInvasion") and 0.62 or ((kind == "JurassicEra") and 0.86 or 1.0)))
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

    function SeasonAudio.IsEnabled()
        return enabled
    end

    function SeasonAudio.GetVolume()
        return enabled and volume or 0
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
        if preset.Skybox.Bk then sky.SkyboxBk = preset.Skybox.Bk end
        if preset.Skybox.Dn then sky.SkyboxDn = preset.Skybox.Dn end
        if preset.Skybox.Ft then sky.SkyboxFt = preset.Skybox.Ft end
        if preset.Skybox.Lf then sky.SkyboxLf = preset.Skybox.Lf end
        if preset.Skybox.Rt then sky.SkyboxRt = preset.Skybox.Rt end
        if preset.Skybox.Up then sky.SkyboxUp = preset.Skybox.Up end
        if preset.Skybox.StarCount ~= nil then sky.StarCount = preset.Skybox.StarCount end
        if preset.Skybox.SunSize ~= nil then sky.SunAngularSize = preset.Skybox.SunSize end
        if preset.Skybox.MoonSize ~= nil then sky.MoonAngularSize = preset.Skybox.MoonSize end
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

local giftSpawnToken = 0

local SKIP_RAY_KEYWORDS = {
    "leaf", "leaves", "foliage", "canopy", "branch", "daun", "cabang",
    "bush", "shrub", "pine", "cemara", "trunk", "batang",
    "barrier", "zone", "region", "trigger", "hitbox", "clip",
}

local function isRayPiercableObstacle(inst)
    if not inst or inst:IsA("Terrain") then return false end
    if inst:IsA("BasePart") then
        if inst.Transparency >= 0.85 or not inst.CanCollide then
            return true
        end
        -- Lantai/tanah besar solid jangan pernah di-skip oleh filter nama
        if inst.Size.X >= 35 and inst.Size.Z >= 35 then
            return false
        end
    end
    local low = string.lower(inst.Name)
    for _, kw in ipairs(SKIP_RAY_KEYWORDS) do
        if low:find(kw, 1, true) then
            return true
        end
    end
    local p = inst.Parent
    if p and p ~= workspace then
        local plow = string.lower(p.Name)
        if plow:find("leaf", 1, true) or plow:find("leaves", 1, true) or plow:find("foliage", 1, true)
            or plow:find("canopy", 1, true) or plow:find("bush", 1, true) or plow:find("daun", 1, true) then
            return true
        end
    end
    return false
end

-- Cek apakah map ini menggunakan Roblox Terrain sebagai tanah (Hutan, Danau, Gunung, dll.)
local function detectTerrainGround(center)
    local terrain = workspace:FindFirstChildOfClass("Terrain")
    if not terrain then return false, nil end
    local rc = RaycastParams.new()
    rc.FilterType = Enum.RaycastFilterType.Include
    rc.FilterDescendantsInstances = { terrain }
    rc.IgnoreWater = false

    local offsets = {
        { 0, 0 }, { 24, 0 }, { -24, 0 }, { 0, 24 }, { 0, -24 },
        { 60, 60 }, { -60, -60 },
    }
    for _, off in ipairs(offsets) do
        local hit = workspace:Raycast(
            Vector3.new(center.X + off[1], center.Y + 90, center.Z + off[2]),
            Vector3.new(0, -280, 0),
            rc
        )
        if hit and hit.Instance == terrain then
            return true, terrain
        end
    end
    return false, terrain
end

-- Raycast tanah khusus TERRAIN (anti nyangkut barrier langit/atap/kanopi!) + fallback aman untuk map non-Terrain
local function findGroundHitSmart(x, z, refY, baseExclude, allowHighFallback, minNormalY, terrainOnly, terrainInst)
    local normMin = minNormalY or 0.52

    -- MODE UTAMA: STRICT TERRAIN ONLY -> 100% kebal barrier langit, part transparan, bangunan, & kanopi pohon!
    if terrainOnly and terrainInst then
        local trc = RaycastParams.new()
        trc.FilterType = Enum.RaycastFilterType.Include
        trc.FilterDescendantsInstances = { terrainInst }
        trc.IgnoreWater = false

        local topY = allowHighFallback and (refY + 420) or (refY + 90)
        local drop = allowHighFallback and 900 or 260
        local hit = workspace:Raycast(Vector3.new(x, topY, z), Vector3.new(0, -drop, 0), trc)
        if hit and hit.Instance == terrainInst then
            if hit.Material == Enum.Material.Water or hit.Material == Enum.Material.Ice then
                return nil
            end
            if hit.Normal.Y >= normMin then
                return hit
            end
        end
        return nil
    end

    -- FALLBACK untuk map yang murni Part (tanpa Terrain, misal Baseplate):
    -- Hanya scan mulai dari refY + 14 (di bawah barrier langit!) dan tolak semua part transparan/non-collide.
    local rc = RaycastParams.new()
    rc.FilterType = Enum.RaycastFilterType.Exclude
    rc.RespectCanCollide = true
    rc.IgnoreWater = false
    local ex = {}
    for i = 1, #baseExclude do ex[i] = baseExclude[i] end
    rc.FilterDescendantsInstances = ex

    local curY = refY + 14
    local endY = refY - 120
    for _ = 1, 5 do
        local rem = curY - endY
        if rem <= 2 then return nil end
        local hit = workspace:Raycast(Vector3.new(x, curY, z), Vector3.new(0, -rem, 0), rc)
        if not hit or not hit.Instance then return nil end
        if hit.Material == Enum.Material.Water or hit.Material == Enum.Material.Ice then return nil end
        local inst = hit.Instance
        local skip = isCharacterDescendant(inst) or isRayPiercableObstacle(inst) or (inst:IsA("BasePart") and inst.Transparency > 0.2)
        if skip then
            table.insert(ex, inst)
            rc.FilterDescendantsInstances = ex
            curY = hit.Position.Y - 0.35
        else
            if hit.Normal.Y >= normMin then
                return hit
            end
            return nil
        end
    end
    return nil
end

local function spawnRandomChristmasGifts(maxGifts)
    clearSeasonGifts()
    giftSpawnToken = giftSpawnToken + 1
    local myToken = giftSpawnToken

    local folder = Instance.new("Folder")
    folder.Name = "KurooSeasonGifts"
    folder.Parent = workspace
    seasonGiftsFolder = folder

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local cam = getCamera()
    local center = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 10, 0)
    local useTerrainOnly, terrainInst = detectTerrainGround(center)

    local excludeList = { folder }
    if weatherPart then table.insert(excludeList, weatherPart) end
    if Snow3D.folder then table.insert(excludeList, Snow3D.folder) end
    if iceWalkPart then table.insert(excludeList, iceWalkPart) end
    if char then table.insert(excludeList, char) end

    -- Sebar kado secara merata mulai dekat player hingga radius 2000 stud keliling KHUSUS DI TERRAIN/TANAH!
    local totalTarget = maxGifts or (isMobile and 80 or 132)
    local rings = {
        { rMin = 14,   rMax = 95,   quota = math.max(14, math.floor(totalTarget * 0.19)), minSep = 11, high = false },
        { rMin = 95,   rMax = 320,  quota = math.max(16, math.floor(totalTarget * 0.21)), minSep = 16, high = true  },
        { rMin = 320,  rMax = 900,  quota = math.max(18, math.floor(totalTarget * 0.24)), minSep = 20, high = true  },
        { rMin = 900,  rMax = 1500, quota = math.max(14, math.floor(totalTarget * 0.18)), minSep = 22, high = true  },
        { rMin = 1500, rMax = 2000, quota = math.max(14, math.floor(totalTarget * 0.18)), minSep = 22, high = true  },
    }

    task.spawn(function()
        local placed = {}
        local rayOps = 0
        for _, ring in ipairs(rings) do
            local ringPlaced = 0
            local attempts = 0
            local maxAttempts = ring.quota * 14
            while ringPlaced < ring.quota and attempts < maxAttempts do
                if giftSpawnToken ~= myToken or not folder.Parent then return end
                attempts = attempts + 1
                rayOps = rayOps + 1
                local angle = math.random() * math.pi * 2
                local u = math.random()
                local dist = math.sqrt(ring.rMin * ring.rMin + u * (ring.rMax * ring.rMax - ring.rMin * ring.rMin))
                local rx = center.X + math.cos(angle) * dist
                local rz = center.Z + math.sin(angle) * dist

                local hit = findGroundHitSmart(rx, rz, center.Y, excludeList, ring.high, 0.52, useTerrainOnly, terrainInst)
                if hit then
                    local tooClose = false
                    for _, p in ipairs(placed) do
                        if (p - hit.Position).Magnitude < ring.minSep then
                            tooClose = true
                            break
                        end
                    end
                    if not tooClose then
                        table.insert(placed, hit.Position)
                        ringPlaced = ringPlaced + 1
                        createChristmasGiftModel(hit.Position, math.random() * math.pi * 2, folder)
                    end
                end
                if rayOps % 20 == 0 then task.wait() end
            end
        end
    end)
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
    local anc = part.Parent
    while anc and anc ~= workspace do
        local an = anc.Name
        if an == "KurooNewYear2027" or an == "KurooSeasonGifts" or an == "KurooXmasZoo" or an == "KurooBuilder_Workspace" or an == "KurooDesertSeason" then
            return false
        end
        anc = anc.Parent
    end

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
    if Season._StopAlien then pcall(Season._StopAlien) end
    if Season._StopJurassic then pcall(Season._StopJurassic) end
    if Season._StopNewYear2027 then pcall(Season._StopNewYear2027, instant == true) end
    if Season._StopDesert then pcall(Season._StopDesert, instant == true) end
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

-- ===== CHRISTMAS ZOO: SNOWMAN (2000 STUD) + POHON NATAL SEMI-REALISTIS + RUSA + BERUANG KUTUB DI ES =====
local XmasZoo = (function()
    local Z = { Folder = nil, Conn = nil, Animals = {}, Bears = {}, Pet = nil, PetCF = nil, Params = nil, WaterParams = nil, LastChar = nil, Token = 0, UseTerrainOnly = false, TerrainInst = nil }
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

    local function mkStaticPart(parent, className, name, size, color, mat, cf)
        local p = Instance.new(className)
        p.Name, p.Size, p.Color = name, size, color
        p.Material = mat or Enum.Material.Fabric
        p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = true, false, false, false, true
        p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
        if cf then p.CFrame = cf end
        p.Parent = parent
        return p
    end

    local function mkWeld(p0, p1, c0)
        local w = Instance.new("Weld")
        w.Part0, w.Part1, w.C0 = p0, p1, c0 or CFrame.new()
        w.Parent = p0
        return w
    end

    local function getExcludeList()
        local list = {}
        if Z.Folder then list[#list + 1] = Z.Folder end
        if Z.Pet then list[#list + 1] = Z.Pet end
        if LocalPlayer.Character then list[#list + 1] = LocalPlayer.Character end
        if seasonGiftsFolder then list[#list + 1] = seasonGiftsFolder end
        if Snow3D.folder then list[#list + 1] = Snow3D.folder end
        if weatherPart then list[#list + 1] = weatherPart end
        if iceWalkPart then list[#list + 1] = iceWalkPart end
        return list
    end

    local function setFilter()
        local list = getExcludeList()
        if Z.Params then Z.Params.FilterDescendantsInstances = list end
        if Z.WaterParams then Z.WaterParams.FilterDescendantsInstances = list end
        Z.LastChar = LocalPlayer.Character
    end

    local function groundAt(x, z, refY, allowHigh)
        local hit = findGroundHitSmart(x, z, refY, getExcludeList(), allowHigh == true, 0.52, Z.UseTerrainOnly, Z.TerrainInst)
        return hit and hit.Position.Y or nil
    end

    -- Deteksi permukaan air yang dibekukan (Terrain Water ATAU Part Air yang berubah jadi Ice)
    local function frozenWaterAt(x, z, refY, searchHeight)
        if not Z.WaterParams then return nil end
        local topY = refY + (searchHeight or 140)
        local span = (searchHeight or 140) * 2.4
        local res = workspace:Raycast(Vector3.new(x, topY, z), Vector3.new(0, -span, 0), Z.WaterParams)
        if res and res.Instance then
            if res.Material == Enum.Material.Water then
                return res.Position.Y
            end
            if res.Material == Enum.Material.Ice and res.Normal.Y > 0.8 then
                local inst = res.Instance
                if seasonPartSnapshots[inst] or isWaterPart(inst) then
                    return res.Position.Y
                end
                local low = string.lower(inst.Name)
                for _, kw in ipairs(SEASON_WATER_KEYWORDS) do
                    if low:find(kw, 1, true) then
                        return res.Position.Y
                    end
                end
            end
        end
        return nil
    end

    local function findSpot(center, rmin, rmax, maxHeightDiff, allowHigh)
        local hLim = maxHeightDiff or 24
        local tries = allowHigh and 28 or 18
        for _ = 1, tries do
            local ang = rng:NextNumber(0, TAU)
            local u = rng:NextNumber(0, 1)
            local r = math.sqrt(rmin * rmin + u * (rmax * rmax - rmin * rmin))
            local x, z = center.X + math.cos(ang) * r, center.Z + math.sin(ang) * r
            local gy = groundAt(x, z, center.Y, allowHigh)
            if gy and math.abs(gy - center.Y) < hLim then return Vector3.new(x, gy, z) end
        end
        return nil
    end

    -- Pohon Natal 3D Semi-Realistis (Nordic Spruce: 7 tingkat dahan rimbun tumpang-tindih tanpa celah + batang & akar tertanam + bintang terpasang rapi + kado di tanah!)
    local function buildChristmasTree(pos, yaw, scale, parentFolder)
        local s = scale or rng:NextNumber(1.0, 1.32)
        local m = Instance.new("Model")
        m.Name = "KurooChristmasTree3D"
        local rootCF = CFrame.new(pos.X, pos.Y, pos.Z) * CFrame.Angles(0, yaw, 0)

        local C_BARK      = rgb(68, 46, 30)
        local C_BARK_DARK = rgb(52, 34, 22)
        local C_PINE_DEEP = rgb(17, 40, 25)
        local C_PINE_DARK = rgb(22, 50, 31)
        local C_PINE_MID  = rgb(30, 64, 40)
        local C_PINE_TIP  = rgb(38, 76, 48)
        local C_SNOW      = rgb(232, 240, 248)
        local C_STAR      = rgb(255, 222, 108)
        local C_BRASS     = rgb(196, 154, 62)
        local BAUBLE_COLS = {
            rgb(176, 26, 36),   -- Merah marun klasik
            rgb(218, 178, 72),  -- Emas sampanye
            rgb(56, 108, 178),  -- Biru es metalik
            rgb(218, 228, 240), -- Perak salju
        }
        local LIGHT_COLS = {
            rgb(255, 214, 122), -- Warm gold
            rgb(255, 178, 96),  -- Warm amber
            rgb(240, 246, 255), -- Warm white
        }

        -- Batang utama tertanam -0.8*s ke tanah (anti melayang di lereng!) + batang inti menyambung penuh ke puncak
        local trunk1 = mkStaticPart(m, "Part", "TrunkLow", Vector3.new(1.85 * s, 5.4 * s, 1.85 * s), C_BARK, Enum.Material.Wood, rootCF * CFrame.new(0, 1.9 * s, 0))
        Instance.new("CylinderMesh", trunk1)
        local trunk2 = mkStaticPart(m, "Part", "TrunkCore", Vector3.new(1.1 * s, 11.6 * s, 1.1 * s), C_BARK_DARK, Enum.Material.Wood, rootCF * CFrame.new(0, 10.0 * s, 0))
        Instance.new("CylinderMesh", trunk2)

        for i = 0, 3 do
            local a = (i / 4) * TAU + 0.35
            local rCF = rootCF * CFrame.Angles(0, a, 0) * CFrame.new(0, 0.55 * s, -1.3 * s) * CFrame.Angles(0, math.rad(180), 0)
            mkStaticPart(m, "WedgePart", "RootFlare", Vector3.new(0.72 * s, 1.8 * s, 1.75 * s), C_BARK_DARK, Enum.Material.Wood, rCF)
        end
        -- Gundukan salju lembut di pangkal pohon (tertanam sedikit agar menyatu di terrain miring)
        local snowSkirt = mkStaticPart(m, "Part", "SnowBase", Vector3.new(7.4 * s, 0.85 * s, 7.4 * s), C_SNOW, Enum.Material.Snow, rootCF * CFrame.new(0, 0.05 * s, 0))
        Instance.new("CylinderMesh", snowSkirt)

        -- 7 Lapisan dahan cemara rapat & saling tumpang-tindih (siluet kerucut alami tanpa celah antar-lapisan!)
        local tiers = {
            { y = 2.9,  rad = 5.7, h = 2.9, w = 2.65, branches = 7, rotOff = 0.00 },
            { y = 4.9,  rad = 5.0, h = 2.8, w = 2.35, branches = 7, rotOff = 0.44 },
            { y = 6.9,  rad = 4.3, h = 2.6, w = 2.10, branches = 6, rotOff = 0.18 },
            { y = 8.8,  rad = 3.6, h = 2.4, w = 1.85, branches = 6, rotOff = 0.65 },
            { y = 10.6, rad = 2.8, h = 2.2, w = 1.55, branches = 5, rotOff = 0.28 },
            { y = 12.3, rad = 2.0, h = 2.0, w = 1.25, branches = 5, rotOff = 0.78 },
            { y = 13.9, rad = 1.3, h = 1.8, w = 0.96, branches = 4, rotOff = 0.35 },
        }

        for ti, tier in ipairs(tiers) do
            -- Inti dedaunan gelap tebal di tengah tier (memberi volume & kedalaman bayangan alami)
            local coreCol = (ti % 2 == 0) and C_PINE_DEEP or C_PINE_DARK
            local core = mkStaticPart(m, "Part", "FoliageCore" .. ti, Vector3.new(tier.rad * 1.28 * s, tier.h * 0.88 * s, tier.rad * 1.28 * s), coreCol, Enum.Material.Grass, rootCF * CFrame.new(0, (tier.y + 0.15) * s, 0))
            Instance.new("CylinderMesh", core)

            for bi = 1, tier.branches do
                local ang = ((bi - 1) / tier.branches) * TAU + tier.rotOff + rng:NextNumber(-0.10, 0.10)
                local bLen = tier.rad * s * rng:NextNumber(0.93, 1.07)
                local bW   = tier.w * s
                local bH   = tier.h * s
                local bCol = (bi % 3 == 0) and C_PINE_TIP or ((bi % 2 == 0) and C_PINE_MID or C_PINE_DARK)
                local droop = math.rad(-14 + rng:NextNumber(-2.5, 2.5))

                -- Dahan cemara menjuntai lembut ke luar (WedgePart facing outward)
                local bCF = rootCF
                    * CFrame.new(0, tier.y * s, 0)
                    * CFrame.Angles(0, ang, 0)
                    * CFrame.new(0, 0.15 * s, -bLen * 0.5)
                    * CFrame.Angles(droop, 0, 0)
                mkStaticPart(m, "WedgePart", "Bough", Vector3.new(bW, bH, bLen), bCol, Enum.Material.Grass, bCF)

                -- Taburan salju tipis alami di punggung atas dahan
                local snowCF = bCF * CFrame.new(0, bH * 0.28, -bLen * 0.12)
                mkStaticPart(m, "WedgePart", "BoughSnow", Vector3.new(bW * 0.66, bH * 0.22, bLen * 0.62), C_SNOW, Enum.Material.Snow, snowCF)

                -- Ornamen bola kaca & lampu natal hangat (lebih jarang di puncak agar proporsional)
                if ti <= 6 then
                    if (bi + ti) % 2 == 0 then
                        local bTip = bCF * CFrame.new(0, -bH * 0.40, -bLen * 0.42)
                        local orb = mkStaticPart(m, "Part", "Bauble", Vector3.new(0.42 * s, 0.42 * s, 0.42 * s), BAUBLE_COLS[((bi + ti) % #BAUBLE_COLS) + 1], Enum.Material.Glass, bTip)
                        orb.Shape = Enum.PartType.Ball
                    else
                        local lTip = bCF * CFrame.new(bW * 0.24, -bH * 0.18, -bLen * 0.34)
                        local bulb = mkStaticPart(m, "Part", "FairyLight", Vector3.new(0.20 * s, 0.20 * s, 0.20 * s), LIGHT_COLS[((bi + ti) % #LIGHT_COLS) + 1], Enum.Material.Neon, lTip)
                        bulb.Shape = Enum.PartType.Ball
                    end
                end
            end
        end

        -- Pucuk cemara menyatu rapat dengan Tier 7 & TrunkCore (SEMUA dikali s 1x -> 0 celah, tidak melayang!)
        local spireBaseY = 15.5 * s
        for i = 0, 4 do
            local spCF = rootCF
                * CFrame.new(0, spireBaseY, 0)
                * CFrame.Angles(0, (i / 5) * TAU, 0)
                * CFrame.new(0, 0, -0.34 * s)
            mkStaticPart(m, "WedgePart", "TopSpire", Vector3.new(0.62 * s, 2.5 * s, 0.92 * s), C_PINE_TIP, Enum.Material.Grass, spCF)
        end
        local spireCap = mkStaticPart(m, "Part", "SpireSnow", Vector3.new(0.55 * s, 0.65 * s, 0.55 * s), C_SNOW, Enum.Material.Snow, rootCF * CFrame.new(0, 16.45 * s, 0))
        Instance.new("CylinderMesh", spireCap)

        -- Tangkai kuningan + Bintang Emas 3D menempel langsung di ujung pucuk (y = 17.25 * s)
        local stem = mkStaticPart(m, "Part", "StarStem", Vector3.new(0.18 * s, 0.65 * s, 0.18 * s), C_BRASS, Enum.Material.Metal, rootCF * CFrame.new(0, 16.85 * s, 0))
        Instance.new("CylinderMesh", stem)

        local starCF = rootCF * CFrame.new(0, 17.35 * s, 0)
        local starA = mkStaticPart(m, "Part", "StarA", Vector3.new(1.25 * s, 1.25 * s, 0.20 * s), C_STAR, Enum.Material.Neon, starCF * CFrame.Angles(0, 0, math.rad(45)))
        mkStaticPart(m, "Part", "StarB", Vector3.new(1.25 * s, 1.25 * s, 0.20 * s), C_STAR, Enum.Material.Neon, starCF)
        mkStaticPart(m, "Part", "StarC", Vector3.new(0.20 * s, 1.25 * s, 1.25 * s), C_STAR, Enum.Material.Neon, starCF * CFrame.Angles(math.rad(45), 0, 0))

        local treeLight = Instance.new("PointLight")
        treeLight.Color = rgb(255, 212, 130)
        treeLight.Brightness = 0.9
        treeLight.Range = 24 * s
        treeLight.Parent = starA

        m.Parent = parentFolder

        -- Letakkan 2 kado Natal tepat di atas permukaan tanah/terrain di bawah pohon natal!
        if seasonGiftsFolder and seasonGiftsFolder.Parent then
            for g = 1, 2 do
                local ga = yaw + (g * 2.2) + rng:NextNumber(-0.4, 0.4)
                local gr = rng:NextNumber(2.8, 4.4) * s
                local gx = pos.X + math.cos(ga) * gr
                local gz = pos.Z + math.sin(ga) * gr
                local gy = groundAt(gx, gz, pos.Y, false) or pos.Y
                createChristmasGiftModel(Vector3.new(gx, gy, gz), rng:NextNumber(0, TAU), seasonGiftsFolder)
            end
        end
        return m
    end

    -- Beruang Kutub 3D Semi-Realistis (Standar roblox-3d-model: faceted matte Fabric/Sand/Slate, 4-tone Arctic fur, berjalan di atas es!)
    local function buildPolarBear(scale)
        local s = scale or rng:NextNumber(1.0, 1.22)
        local m = Instance.new("Model")
        m.Name = "KurooPolarBear3D"

        local C_FUR_TOP   = rgb(226, 224, 218) -- Alabaster punggung
        local C_FUR_MID   = rgb(206, 210, 217) -- Bayangan dingin sisi tubuh
        local C_FUR_SHAD  = rgb(178, 184, 194) -- Shadow sendi / dalam kaki
        local C_FUR_CREAM = rgb(238, 235, 226) -- Dada & moncong hangat
        local C_NOSE      = rgb(30, 32, 36)    -- Hidung & cakar gelap slate
        local C_EYE       = rgb(20, 18, 22)

        local MAT_FUR   = Enum.Material.Fabric
        local MAT_RUFF  = Enum.Material.Sand
        local MAT_SLATE = Enum.Material.Slate

        local bodyParts, headParts, legGroups = {}, {}, {}

        local function addBody(cls, name, size, col, mat, off)
            local p = mkStaticPart(m, cls, name, size, col, mat)
            table.insert(bodyParts, { part = p, offset = off })
            return p
        end
        local function addHead(cls, name, size, col, mat, off)
            local p = mkStaticPart(m, cls, name, size, col, mat)
            table.insert(headParts, { part = p, offset = off })
            return p
        end

        -- Torso beruang kutub kekar + punuk bahu khas Ursus maritimus + pinggul berat + perut berbulu tebal
        addBody("Part",      "Ribcage",      Vector3.new(2.55 * s, 2.25 * s, 3.1 * s),  C_FUR_TOP,   MAT_FUR,  CFrame.new(0, 0.1 * s, -0.35 * s))
        addBody("WedgePart", "ShoulderHump", Vector3.new(2.2 * s,  0.85 * s, 2.25 * s), C_FUR_CREAM, MAT_RUFF, CFrame.new(0, 1.48 * s, -0.75 * s) * CFrame.Angles(0, math.rad(180), 0))
        addBody("Part",      "MidTorso",     Vector3.new(2.7 * s,  2.35 * s, 2.6 * s),  C_FUR_MID,   MAT_FUR,  CFrame.new(0, 0.05 * s, 1.15 * s))
        addBody("WedgePart", "BackSlope",    Vector3.new(2.35 * s, 0.9 * s,  2.1 * s),  C_FUR_TOP,   MAT_FUR,  CFrame.new(0, 1.38 * s, 1.35 * s) * CFrame.Angles(0, math.rad(180), 0))
        addBody("Part",      "Rump",         Vector3.new(2.45 * s, 2.1 * s,  1.65 * s), C_FUR_TOP,   MAT_FUR,  CFrame.new(0, -0.05 * s, 2.55 * s))
        addBody("WedgePart", "RumpDrop",     Vector3.new(2.15 * s, 1.15 * s, 1.1 * s),  C_FUR_MID,   MAT_FUR,  CFrame.new(0, 0.45 * s, 3.35 * s) * CFrame.Angles(0, math.rad(180), 0))
        addBody("Part",      "ChestRuff",    Vector3.new(2.25 * s, 1.55 * s, 1.5 * s),  C_FUR_CREAM, MAT_RUFF, CFrame.new(0, -0.55 * s, -1.55 * s) * CFrame.Angles(math.rad(14), 0, 0))
        addBody("WedgePart", "BellyFur",     Vector3.new(2.3 * s,  0.65 * s, 3.6 * s),  C_FUR_SHAD,  MAT_RUFF, CFrame.new(0, -1.12 * s, 0.85 * s) * CFrame.Angles(math.rad(180), 0, 0))
        -- Leher panjang berotot khas beruang kutub (sedikit merunduk mencari mangsa di es)
        addBody("Part",      "NeckCore",     Vector3.new(1.55 * s, 1.45 * s, 2.05 * s), C_FUR_TOP,   MAT_FUR,  CFrame.new(0, 0.45 * s, -2.45 * s) * CFrame.Angles(math.rad(-12), 0, 0))
        addBody("WedgePart", "NeckCrest",    Vector3.new(1.28 * s, 0.65 * s, 1.85 * s), C_FUR_CREAM, MAT_RUFF, CFrame.new(0, 1.25 * s, -2.25 * s))
        -- Ekor pendek bulat khas beruang
        addBody("Part",      "StubTail",     Vector3.new(0.65 * s, 0.62 * s, 0.72 * s), C_FUR_CREAM, MAT_RUFF, CFrame.new(0, 0.35 * s, 3.55 * s) * CFrame.Angles(math.rad(-28), 0, 0))

        -- Kepala beruang kutub ramping-aerodinamis + moncong panjang + hidung slate gelap + mata dalam di bawah alis + telinga bulat kecil
        addHead("Part",      "Skull",        Vector3.new(1.38 * s, 1.12 * s, 1.45 * s), C_FUR_TOP,   MAT_FUR,  CFrame.new(0, 0.1 * s, -0.35 * s))
        addHead("WedgePart", "Forehead",     Vector3.new(1.18 * s, 0.52 * s, 1.25 * s), C_FUR_CREAM, MAT_FUR,  CFrame.new(0, 0.72 * s, -0.35 * s))
        addHead("Part",      "MuzzleBox",    Vector3.new(0.88 * s, 0.74 * s, 1.35 * s), C_FUR_CREAM, MAT_RUFF, CFrame.new(0, -0.08 * s, -1.52 * s) * CFrame.Angles(math.rad(-6), 0, 0))
        addHead("WedgePart", "NasalBridge",  Vector3.new(0.72 * s, 0.38 * s, 1.28 * s), C_FUR_TOP,   MAT_FUR,  CFrame.new(0, 0.36 * s, -1.48 * s))
        addHead("Part",      "LowerJaw",     Vector3.new(0.72 * s, 0.32 * s, 1.08 * s), C_FUR_MID,   MAT_FUR,  CFrame.new(0, -0.45 * s, -1.35 * s))
        addHead("WedgePart", "NoseLeather",  Vector3.new(0.52 * s, 0.34 * s, 0.38 * s), C_NOSE,      MAT_SLATE,CFrame.new(0, 0.04 * s, -2.26 * s))
        addHead("Part",      "LipLine",      Vector3.new(0.68 * s, 0.11 * s, 0.65 * s), C_NOSE,      MAT_SLATE,CFrame.new(0, -0.32 * s, -1.85 * s))

        for _, sx in ipairs({ -1, 1 }) do
            local tag = sx < 0 and "L" or "R"
            addHead("WedgePart", "Brow" .. tag, Vector3.new(0.36 * s, 0.22 * s, 0.62 * s), C_FUR_MID, MAT_FUR,
                CFrame.new(sx * 0.54 * s, 0.42 * s, -0.88 * s) * CFrame.Angles(0, 0, sx * math.rad(-18)))
            local eye = addHead("Part", "Eye" .. tag, Vector3.new(0.16 * s, 0.16 * s, 0.16 * s), C_EYE, Enum.Material.Glass,
                CFrame.new(sx * 0.56 * s, 0.24 * s, -0.96 * s))
            eye.Shape = Enum.PartType.Ball
            addHead("Part", "Ear" .. tag, Vector3.new(0.34 * s, 0.34 * s, 0.22 * s), C_FUR_MID, MAT_RUFF,
                CFrame.new(sx * 0.58 * s, 0.72 * s, 0.12 * s) * CFrame.Angles(0, sx * math.rad(15), sx * math.rad(-12)))
        end

        -- 4 Kaki Plantigrade tebal bersalju (exact ground math: hipY = 2.45*s, upper = 1.25*s, lower = 1.05*s, pawHalfH = 0.22*s -> tapak pas di Y = 0!)
        local legSpecs = {
            { name = "FL", dx = -0.95 * s, dz = -1.25 * s, phaseOff = 0,          front = true  },
            { name = "FR", dx =  0.95 * s, dz = -1.25 * s, phaseOff = math.pi,    front = true  },
            { name = "BL", dx = -0.98 * s, dz =  2.35 * s, phaseOff = math.pi,    front = false },
            { name = "BR", dx =  0.98 * s, dz =  2.35 * s, phaseOff = 0,          front = false },
        }
        local upLen, loLen, pawH = 1.28 * s, 1.02 * s, 0.44 * s
        for _, ls in ipairs(legSpecs) do
            local upper = mkStaticPart(m, "Part", "LegUp_" .. ls.name, Vector3.new(0.92 * s, upLen, 1.02 * s), C_FUR_TOP, MAT_FUR)
            local lower = mkStaticPart(m, "Part", "LegLo_" .. ls.name, Vector3.new(0.82 * s, loLen, 0.88 * s), C_FUR_MID, MAT_RUFF)
            local paw   = mkStaticPart(m, "Part", "Paw_"   .. ls.name, Vector3.new(0.96 * s, pawH,  1.22 * s), C_FUR_CREAM, MAT_RUFF)
            local claws = mkStaticPart(m, "WedgePart", "Claw_" .. ls.name, Vector3.new(0.76 * s, 0.18 * s, 0.34 * s), C_NOSE, MAT_SLATE)
            table.insert(legGroups, {
                spec = ls, upper = upper, lower = lower, paw = paw, claws = claws,
                upLen = upLen, loLen = loLen, pawH = pawH,
            })
        end

        return {
            Model     = m,
            Scale     = s,
            HipH      = (upLen + loLen + pawH * 0.5) - 0.12 * s,
            BodyParts = bodyParts,
            HeadParts = headParts,
            Legs      = legGroups,
            Pos       = Vector3.zero,
            IceY      = 0,
            Yaw       = 0,
            State     = "idle",
            Timer     = rng:NextNumber(1.5, 4.5),
            Target    = nil,
            Phase     = rng:NextNumber(0, TAU),
            Mv        = 0,
            Speed     = 4.2 * s,
            HeadYaw   = 0,
        }
    end

    local function posePolarBear(b, now)
        local s = b.Scale
        local walkAmp = b.Mv
        local roll = math.sin(b.Phase) * math.rad(3.2) * walkAmp
        local bob  = math.abs(math.cos(b.Phase)) * 0.14 * s * walkAmp
        local rootCF = CFrame.new(b.Pos.X, b.IceY + b.HipH + bob, b.Pos.Z)
            * CFrame.Angles(0, b.Yaw, roll)

        for _, it in ipairs(b.BodyParts) do
            it.part.CFrame = rootCF * it.offset
        end

        -- Kepala sedikit menoleh kiri-kanan pelan saat idle atau berenang pandangan di es
        local lookSway = math.sin(now * 0.85 + b.Phase * 0.15) * math.rad(16) * (1 - 0.55 * walkAmp)
        local headPitch = math.sin(now * 1.3) * math.rad(4) - math.rad(4)
        local headCF = rootCF * CFrame.new(0, 0.52 * s, -3.55 * s) * CFrame.Angles(headPitch, lookSway, 0)
        for _, it in ipairs(b.HeadParts) do
            it.part.CFrame = headCF * it.offset
        end

        for _, lg in ipairs(b.Legs) do
            local sp = lg.spec
            local swing = math.sin(b.Phase + sp.phaseOff) * math.rad(22) * walkAmp
            local knee  = math.max(0, -math.cos(b.Phase + sp.phaseOff)) * math.rad(18) * walkAmp
            local hipCF = rootCF * CFrame.new(sp.dx, -0.18 * s, sp.dz) * CFrame.Angles(swing, 0, 0)
            lg.upper.CFrame = hipCF * CFrame.new(0, -lg.upLen * 0.5, 0)
            local kneeCF = hipCF * CFrame.new(0, -lg.upLen, 0) * CFrame.Angles(-knee, 0, 0)
            lg.lower.CFrame = kneeCF * CFrame.new(0, -lg.loLen * 0.5, 0)
            local ankleCF = kneeCF * CFrame.new(0, -lg.loLen, 0) * CFrame.Angles(-(swing - knee), 0, 0)
            lg.paw.CFrame   = ankleCF * CFrame.new(0, -lg.pawH * 0.45, -0.15 * s)
            lg.claws.CFrame = lg.paw.CFrame * CFrame.new(0, -lg.pawH * 0.28, -0.72 * s)
        end
    end

    local function stepPolarBear(b, dt, now)
        if not b.Model or not b.Model.Parent then return end
        if b.State == "idle" then
            b.Timer = b.Timer - dt
            if b.Timer <= 0 then
                local picked = false
                for _ = 1, 8 do
                    local ang = rng:NextNumber(0, TAU)
                    local dist = rng:NextNumber(12, 34)
                    local tx, tz = b.Pos.X + math.cos(ang) * dist, b.Pos.Z + math.sin(ang) * dist
                    local wy = frozenWaterAt(tx, tz, b.IceY, 24)
                    -- Cek juga titik tengah supaya beruang tetap di atas air beku (tidak naik darat!)
                    local midY = wy and frozenWaterAt((b.Pos.X + tx) * 0.5, (b.Pos.Z + tz) * 0.5, b.IceY, 24) or nil
                    if wy and midY and math.abs(wy - b.IceY) < 4 then
                        b.Target = Vector3.new(tx, wy, tz)
                        b.State = "walk"
                        picked = true
                        break
                    end
                end
                if not picked then b.Timer = 2.0 end
            end
        else
            local to = Vector3.new(b.Target.X - b.Pos.X, 0, b.Target.Z - b.Pos.Z)
            if to.Magnitude < 1.5 then
                b.State = "idle"
                b.Timer = rng:NextNumber(2.5, 6.5)
            else
                local dir = to.Unit
                local want = math.atan2(-dir.X, -dir.Z)
                local diff = (want - b.Yaw + math.pi) % TAU - math.pi
                b.Yaw = b.Yaw + math.clamp(diff, -2.0 * dt, 2.0 * dt)
                if math.abs(diff) < 0.9 then
                    local fx, fz = -math.sin(b.Yaw), -math.cos(b.Yaw)
                    local nx = b.Pos.X + fx * b.Speed * dt
                    local nz = b.Pos.Z + fz * b.Speed * dt
                    local wy = frozenWaterAt(nx, nz, b.IceY, 18)
                    if wy and math.abs(wy - b.IceY) < 4 then
                        b.Pos = Vector3.new(nx, wy, nz)
                        b.IceY = b.IceY + (wy - b.IceY) * math.min(dt * 8, 1)
                    else
                        -- Sampai di tepi es, balik badan / istirahat
                        b.State = "idle"
                        b.Timer = rng:NextNumber(1.5, 3.5)
                    end
                end
            end
        end

        b.Mv = b.Mv + (((b.State == "walk") and 1 or 0) - b.Mv) * math.min(dt * 6, 1)
        b.Phase = b.Phase + dt * (b.Speed * 1.05) * (0.12 + 0.88 * b.Mv)
        posePolarBear(b, now)
    end

    local function buildSnowman(pos, yaw, parentFolder)
        local white, black = rgb(248, 250, 255), rgb(25, 25, 28)
        local m = Instance.new("Model")
        m.Name = "KurooSnowman"
        local baseCF = CFrame.new(pos.X, pos.Y + 1.55, pos.Z) * CFrame.Angles(0, yaw, 0)

        local function smPart(name, size, col, mat, shape, relCF)
            local p = mkStaticPart(m, "Part", name, size, col, mat or Enum.Material.SmoothPlastic, baseCF * relCF)
            if shape then p.Shape = shape end
            return p
        end

        local base = smPart("Base", Vector3.new(3.4, 3.4, 3.4), white, Enum.Material.Snow, Enum.PartType.Ball, CFrame.new())
        m.PrimaryPart = base
        smPart("Mid", Vector3.new(2.5, 2.5, 2.5), white, Enum.Material.Snow, Enum.PartType.Ball, CFrame.new(0, 2.3, 0))
        local headCF = CFrame.new(0, 4.1, 0)
        smPart("Head", Vector3.new(1.8, 1.8, 1.8), white, Enum.Material.Snow, Enum.PartType.Ball, headCF)
        for _, s in ipairs({ -1, 1 }) do
            smPart("Eye", Vector3.new(0.22, 0.22, 0.22), black, nil, Enum.PartType.Ball, headCF * CFrame.new(s * 0.32, 0.22, -0.82))
        end
        smPart("Nose", Vector3.new(0.95, 0.24, 0.24), rgb(255, 140, 30), nil, Enum.PartType.Cylinder, headCF * CFrame.new(0, -0.05, -1.02) * CFrame.Angles(0, math.rad(90), 0))
        for i, y in ipairs({ 2.7, 2.3, 1.9 }) do
            smPart("Button", Vector3.new(0.3, 0.3, 0.3), black, nil, Enum.PartType.Ball, CFrame.new(0, y, i == 2 and -1.22 or -1.16))
        end
        smPart("Scarf", Vector3.new(0.42, 2.05, 2.05), rgb(210, 25, 38), Enum.Material.Fabric, Enum.PartType.Cylinder, CFrame.new(0, 3.45, 0) * CFrame.Angles(0, 0, math.rad(90)))
        smPart("Brim", Vector3.new(0.16, 1.95, 1.95), black, nil, Enum.PartType.Cylinder, CFrame.new(0, 4.95, 0) * CFrame.Angles(0, 0, math.rad(90)))
        smPart("Crown", Vector3.new(1.05, 1.25, 1.25), black, nil, Enum.PartType.Cylinder, CFrame.new(0, 5.5, 0) * CFrame.Angles(0, 0, math.rad(90)))
        for _, side in ipairs({ -1, 1 }) do
            smPart("Arm", Vector3.new(1.9, 0.18, 0.18), rgb(92, 62, 38), Enum.Material.Wood, nil, CFrame.new(side * 1.05, 2.7, 0) * CFrame.Angles(0, 0, side * math.rad(30)) * CFrame.new(side * 0.95, 0, 0))
        end
        m.Parent = parentFolder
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
        Z.Token = Z.Token + 1
        if Z.Conn then Z.Conn:Disconnect(); Z.Conn = nil end
        if Z.Folder then pcall(function() Z.Folder:Destroy() end); Z.Folder = nil end
        if Z.Pet then pcall(function() Z.Pet:Destroy() end); Z.Pet = nil end
        Z.Animals, Z.Bears, Z.PetCF = {}, {}, nil
    end

    function Z.Start()
        Z.Stop()
        local myToken = Z.Token
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not root then return end
        Z.Folder = Instance.new("Folder")
        Z.Folder.Name = "KurooSnowZoo"
        Z.Folder.Parent = workspace

        Z.Params = RaycastParams.new()
        Z.Params.FilterType = Enum.RaycastFilterType.Exclude
        Z.Params.RespectCanCollide = true
        Z.Params.IgnoreWater = false

        Z.WaterParams = RaycastParams.new()
        Z.WaterParams.FilterType = Enum.RaycastFilterType.Exclude
        Z.WaterParams.IgnoreWater = false
        setFilter()

        local c = root.Position
        Z.UseTerrainOnly, Z.TerrainInst = detectTerrainGround(c)

        -- Spawn Rusa berjalan di sekitar player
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

        -- Spawn bertahap (chunked) agar 0 lag:
        -- 1. Pohon Natal 3D Semi-Realistis + Manusia Salju DEKAT PLAYER dulu (langsung terlihat!), lalu sebar merata sampai 2000 stud!
        -- 2. Beruang Kutub 3D Semi-Realistis KHUSUS di atas air yang beku!
        task.spawn(function()
            local placedStatic = {}
            local function isFarEnough(pos, minDist)
                for _, p in ipairs(placedStatic) do
                    if (p - pos).Magnitude < minDist then return false end
                end
                return true
            end

            -- 1. Manusia Salju (dekat 16..95 stud dulu, lalu sebar keliling hingga 2000 stud!)
            local smRings = isMobile and {
                { 16, 95,   6, 13, false },
                { 95, 320,  7, 18, true  },
                { 320, 900, 8, 22, true  },
                { 900, 1500, 7, 24, true },
                { 1500, 2000, 7, 24, true },
            } or {
                { 16, 95,   10, 13, false },
                { 95, 320,  12, 18, true  },
                { 320, 900, 14, 22, true  },
                { 900, 1500, 12, 24, true },
                { 1500, 2000, 12, 24, true },
            }
            for _, rg in ipairs(smRings) do
                for _ = 1, rg[3] do
                    if Z.Token ~= myToken or not Z.Folder or not Z.Folder.Parent then return end
                    local spot = findSpot(c, rg[1], rg[2], rg[5] and 240 or 45, rg[5])
                    if spot and isFarEnough(spot, rg[4]) then
                        table.insert(placedStatic, spot)
                        local dx, dz = c.X - spot.X, c.Z - spot.Z
                        local yaw = math.atan2(-dx, -dz) + rng:NextNumber(-0.5, 0.5)
                        buildSnowman(spot, yaw, Z.Folder)
                    end
                    task.wait()
                end
            end

            -- 2. Pohon Natal 3D Semi-Realistis (dekat 20..110 stud dulu, lalu sebar keliling hingga 2000 stud!)
            local treeRings = isMobile and {
                { 20, 110,  4, 18, false },
                { 110, 380, 4, 24, true  },
                { 380, 950, 5, 28, true  },
                { 950, 1500, 4, 30, true },
                { 1500, 2000, 4, 30, true },
            } or {
                { 20, 110,  6, 18, false },
                { 110, 380, 7, 24, true  },
                { 380, 950, 8, 28, true  },
                { 950, 1500, 7, 30, true },
                { 1500, 2000, 7, 30, true },
            }
            for _, rg in ipairs(treeRings) do
                for _ = 1, rg[3] do
                    if Z.Token ~= myToken or not Z.Folder or not Z.Folder.Parent then return end
                    local spot = findSpot(c, rg[1], rg[2], rg[5] and 240 or 45, rg[5])
                    if spot and isFarEnough(spot, rg[4]) then
                        table.insert(placedStatic, spot)
                        buildChristmasTree(spot, rng:NextNumber(0, TAU), rng:NextNumber(0.95, 1.32), Z.Folder)
                    end
                    task.wait()
                end
            end

            -- 3. Beruang Kutub 3D di atas Air yang Beku (cari Terrain Water & Part Air Beku hingga 2000 stud!)
            local maxBears = isMobile and 4 or 7
            local bearSpots = {}

            -- Prioritas A: cek BasePart air yang dibekukan di seasonPartSnapshots
            for part in pairs(seasonPartSnapshots) do
                if #bearSpots >= maxBears then break end
                if Z.Token ~= myToken or not Z.Folder or not Z.Folder.Parent then return end
                if part and part.Parent and part.Material == Enum.Material.Ice and part.Size.X >= 14 and part.Size.Z >= 14 then
                    if (part.Position - c).Magnitude <= 2000 then
                        for _ = 1, 3 do
                            if #bearSpots >= maxBears then break end
                            local bx = part.Position.X + rng:NextNumber(-part.Size.X * 0.32, part.Size.X * 0.32)
                            local bz = part.Position.Z + rng:NextNumber(-part.Size.Z * 0.32, part.Size.Z * 0.32)
                            local by = part.Position.Y + part.Size.Y * 0.5
                            local cand = Vector3.new(bx, by, bz)
                            local okDist = true
                            for _, ep in ipairs(bearSpots) do
                                if (ep - cand).Magnitude < 24 then okDist = false; break end
                            end
                            if okDist then
                                table.insert(bearSpots, cand)
                            end
                        end
                    end
                end
            end

            -- Prioritas B: scan Terrain Water beku secara bertahap melingkar 24..2000 stud
            if #bearSpots < maxBears then
                local scanRadii = { 35, 75, 130, 210, 320, 460, 650, 900, 1250, 1600, 1950 }
                local checks = 0
                for _, rad in ipairs(scanRadii) do
                    if #bearSpots >= maxBears then break end
                    for seg = 0, 15 do
                        if #bearSpots >= maxBears then break end
                        if Z.Token ~= myToken or not Z.Folder or not Z.Folder.Parent then return end
                        local ang = (seg / 16) * TAU + rng:NextNumber(-0.12, 0.12)
                        local bx = c.X + math.cos(ang) * rad
                        local bz = c.Z + math.sin(ang) * rad
                        local wy = frozenWaterAt(bx, bz, c.Y, 220)
                        if wy then
                            local cand = Vector3.new(bx, wy, bz)
                            local okDist = true
                            for _, ep in ipairs(bearSpots) do
                                if (ep - cand).Magnitude < 26 then okDist = false; break end
                            end
                            if okDist then
                                table.insert(bearSpots, cand)
                            end
                        end
                        checks = checks + 1
                        if checks % 16 == 0 then task.wait() end
                    end
                end
            end

            for _, bPos in ipairs(bearSpots) do
                if Z.Token ~= myToken or not Z.Folder or not Z.Folder.Parent then return end
                local bear = buildPolarBear(rng:NextNumber(1.0, 1.24))
                bear.Pos  = bPos
                bear.IceY = bPos.Y
                bear.Yaw  = rng:NextNumber(0, TAU)
                bear.Model.Parent = Z.Folder
                posePolarBear(bear, os.clock())
                Z.Bears[#Z.Bears + 1] = bear
                task.wait()
            end
        end)

        Z.Conn = RunService.Heartbeat:Connect(function(dt)
            dt = math.min(dt, 0.1)
            local now = os.clock()
            if LocalPlayer.Character ~= Z.LastChar then setFilter() end
            local r = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local ppos = r and r.Position
            for _, a in ipairs(Z.Animals) do
                pcall(stepAnimal, a, dt, now, ppos)
            end
            for _, b in ipairs(Z.Bears) do
                pcall(stepPolarBear, b, dt, now)
            end
        end)
    end
    Z.BuildSnowman = buildSnowman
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

-- ===== HUTAN AMAZON SYSTEM: SEMAK & RUMPUT TINGGI 3D + BUAYA AIR (KILL) + ULAR BERGERAK (100% CUSTOM PART) =====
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

    local BUSH_DARK = {
        Color3.fromRGB(22, 72, 34),
        Color3.fromRGB(26, 82, 38),
        Color3.fromRGB(18, 66, 36),
    }
    local BUSH_MID = {
        Color3.fromRGB(36, 114, 48),
        Color3.fromRGB(44, 128, 54),
        Color3.fromRGB(32, 106, 52),
    }
    local BUSH_BRIGHT = {
        Color3.fromRGB(56, 148, 64),
        Color3.fromRGB(68, 160, 72),
        Color3.fromRGB(48, 138, 68),
    }
    local BERRY_COLORS = {
        Color3.fromRGB(214, 54, 46),
        Color3.fromRGB(238, 178, 38),
        Color3.fromRGB(232, 92, 124),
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

    -- Helper pembentuk Part 3D presisi (Ellipsoid via SpecialMesh.Sphere agar tidak terjepit jadi bola seragam!)
    local function mkBasePart(parent, name, size, color, mat, shadow)
        local p = Instance.new("Part")
        p.Name = name
        p.Size = size
        p.Color = color
        p.Material = mat or Enum.Material.SmoothPlastic
        p.TopSurface = Enum.SurfaceType.Smooth
        p.BottomSurface = Enum.SurfaceType.Smooth
        p.Anchored = true
        p.CanCollide = false
        p.CanTouch = false
        p.CanQuery = false
        p.CastShadow = shadow == true
        pcall(function() p.Massless = true end)
        p.Parent = parent
        return p
    end

    local function mkEllipsoid(parent, name, size, color, mat, shadow)
        local p = mkBasePart(parent, name, size, color, mat, shadow)
        local sm = Instance.new("SpecialMesh")
        sm.MeshType = Enum.MeshType.Sphere
        sm.Parent = p
        return p
    end

    local function mkWedge(parent, name, size, color, mat, shadow)
        local w = Instance.new("WedgePart")
        w.Name = name
        w.Size = size
        w.Color = color
        w.Material = mat or Enum.Material.Grass
        w.TopSurface = Enum.SurfaceType.Smooth
        w.BottomSurface = Enum.SurfaceType.Smooth
        w.Anchored = true
        w.CanCollide = false
        w.CanTouch = false
        w.CanQuery = false
        w.CastShadow = shadow == true
        pcall(function() w.Massless = true end)
        w.Parent = parent
        return w
    end

    -- 1A. Semak Tropis 3D Berlapis (Batang kayu + Inti daun rimbun + 10 Pelepah daun tropis lebar bertingkat, BUKAN 2D / BUKAN bola polos!)
    local function buildTropicalBush(parentFolder)
        local m = Instance.new("Model")
        m.Name = "KurooAmazonBush"
        local sc = rng:NextNumber(0.88, 1.38)
        local cDark   = BUSH_DARK[rng:NextInteger(1, #BUSH_DARK)]
        local cMid    = BUSH_MID[rng:NextInteger(1, #BUSH_MID)]
        local cBright = BUSH_BRIGHT[rng:NextInteger(1, #BUSH_BRIGHT)]
        local woodCol = Color3.fromRGB(72, 48, 30)
        local parts = {}

        -- 3 batang ranting kayu bercabang di dasar semak
        for i = 1, 3 do
            local ang = (i - 1) * (TAU / 3) + rng:NextNumber(-0.35, 0.35)
            local h = rng:NextNumber(1.1, 1.55) * sc
            local stem = mkBasePart(m, "Stem" .. tostring(i), Vector3.new(0.24 * sc, h, 0.24 * sc), woodCol, Enum.Material.Wood, false)
            local rel = CFrame.Angles(0, ang, 0) * CFrame.new(0, h * 0.42, 0.25 * sc) * CFrame.Angles(math.rad(18), 0, 0)
            parts[#parts + 1] = { part = stem, rel = rel }
        end

        -- 3 gumpalan inti daun bawah gelap agar semak tampak padat penuh dari semua sisi
        local coreSpecs = {
            { Vector3.new(0, 1.05 * sc, 0),            Vector3.new(2.55 * sc, 1.65 * sc, 2.45 * sc), cDark },
            { Vector3.new(0.75 * sc, 0.85 * sc, 0.45 * sc),  Vector3.new(1.85 * sc, 1.35 * sc, 1.9 * sc),  cMid },
            { Vector3.new(-0.72 * sc, 0.9 * sc, -0.5 * sc),  Vector3.new(1.9 * sc, 1.4 * sc, 1.75 * sc),   cDark },
        }
        for i, cs in ipairs(coreSpecs) do
            local p = mkEllipsoid(m, "Core" .. tostring(i), cs[2], cs[3], Enum.Material.Grass, false)
            parts[#parts + 1] = { part = p, rel = CFrame.new(cs[1]) }
        end

        -- Cincin luar bawah: 6 daun lebar tropis melengkung keluar (efek 3D nyata)
        for i = 1, 6 do
            local ang = (i - 1) * (TAU / 6) + rng:NextNumber(-0.22, 0.22)
            local len = rng:NextNumber(2.0, 2.7) * sc
            local wid = rng:NextNumber(1.05, 1.4) * sc
            local leaf = mkEllipsoid(m, "FrondLow" .. tostring(i), Vector3.new(wid, 0.24 * sc, len), (i % 2 == 0) and cMid or cBright, Enum.Material.Grass, false)
            local tilt = math.rad(rng:NextNumber(22, 36))
            local roll = math.rad(rng:NextNumber(-14, 14))
            local rel = CFrame.Angles(0, ang, 0)
                * CFrame.new(0, rng:NextNumber(0.95, 1.35) * sc, -len * 0.42)
                * CFrame.Angles(-tilt, 0, roll)
            parts[#parts + 1] = { part = leaf, rel = rel }
        end

        -- Cincin mahkota atas: 4 pelepah daun segar lebih cerah mengarah ke atas
        for i = 1, 4 do
            local ang = (i - 1) * (TAU / 4) + 0.45 + rng:NextNumber(-0.25, 0.25)
            local len = rng:NextNumber(1.65, 2.25) * sc
            local wid = rng:NextNumber(0.85, 1.15) * sc
            local crown = mkEllipsoid(m, "FrondTop" .. tostring(i), Vector3.new(wid, 0.22 * sc, len), cBright, Enum.Material.Grass, false)
            local tilt = math.rad(rng:NextNumber(34, 50))
            local rel = CFrame.Angles(0, ang, 0)
                * CFrame.new(0, rng:NextNumber(1.55, 1.95) * sc, -len * 0.34)
                * CFrame.Angles(tilt, 0, 0)
            parts[#parts + 1] = { part = crown, rel = rel }
        end

        -- Sesekali tambahkan 2 buah beri / kuncup bunga tropis kecil agar semak makin hidup
        if rng:NextNumber() < 0.35 then
            local bCol = BERRY_COLORS[rng:NextInteger(1, #BERRY_COLORS)]
            for i = 1, 2 do
                local ang = rng:NextNumber(0, TAU)
                local bud = mkEllipsoid(m, "Bud" .. tostring(i), Vector3.new(0.28 * sc, 0.28 * sc, 0.28 * sc), bCol, Enum.Material.SmoothPlastic, false)
                local rel = CFrame.Angles(0, ang, 0) * CFrame.new(0, rng:NextNumber(1.55, 2.05) * sc, -rng:NextNumber(0.6, 1.05) * sc)
                parts[#parts + 1] = { part = bud, rel = rel }
            end
        end

        m.Parent = parentFolder
        return { model = m, parts = parts, pos = Vector3.new(0, -10000, 0) }
    end

    -- 1B. Rumput Panjang & Pakis Hutan 3D (9-10 Helai WedgePart Meruncing Alami, Tinggi 3.0 - 5.2 Studs!)
    local function buildTallGrass(parentFolder)
        local m = Instance.new("Model")
        m.Name = "KurooAmazonTallGrass"
        local sc = rng:NextNumber(0.92, 1.32)
        local cDark   = BUSH_DARK[rng:NextInteger(1, #BUSH_DARK)]
        local cMid    = BUSH_MID[rng:NextInteger(1, #BUSH_MID)]
        local cBright = BUSH_BRIGHT[rng:NextInteger(1, #BUSH_BRIGHT)]
        local parts = {}

        -- 3 helai rumput tinggi bagian tengah (lebih tegak & gelap)
        for i = 1, 3 do
            local ang = (i - 1) * (TAU / 3) + rng:NextNumber(-0.35, 0.35)
            local h = rng:NextNumber(3.7, 5.1) * sc
            local blade = mkWedge(m, "InnerBlade" .. tostring(i), Vector3.new(0.16 * sc, h, 0.42 * sc), (i == 1) and cDark or cMid, Enum.Material.Grass, false)
            local tilt = math.rad(rng:NextNumber(8, 16))
            local rel = CFrame.Angles(0, ang, 0)
                * CFrame.new(0, h * 0.46, 0.22 * sc)
                * CFrame.Angles(tilt, 0, math.rad(rng:NextNumber(-8, 8)))
            parts[#parts + 1] = { part = blade, rel = rel }
        end

        -- 6 helai rumput luar melengkung melebar ke segala arah (meruncing tajam di ujung)
        for i = 1, 6 do
            local ang = (i - 1) * (TAU / 6) + rng:NextNumber(-0.24, 0.24)
            local h = rng:NextNumber(2.8, 4.2) * sc
            local blade = mkWedge(m, "OuterBlade" .. tostring(i), Vector3.new(0.14 * sc, h, 0.48 * sc), (i % 2 == 0) and cBright or cMid, Enum.Material.Grass, false)
            local tilt = math.rad(rng:NextNumber(22, 38))
            local rel = CFrame.Angles(0, ang, 0)
                * CFrame.new(0, h * 0.42, 0.52 * sc)
                * CFrame.Angles(tilt, 0, math.rad(rng:NextNumber(-12, 12)))
            parts[#parts + 1] = { part = blade, rel = rel }
        end

        m.Parent = parentFolder
        return { model = m, parts = parts, pos = Vector3.new(0, -10000, 0) }
    end

    local function placeBush(b, pos, yaw)
        b.pos = pos
        local rootCF = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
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

    -- 2. Ular Anaconda / Viper Amazon 3D Custom Part (Kepala Segitiga Berbahaya + Rahang + Mata Menyala + Lidah Bercabang + 16 Segmen Ellipsoid Bersisik Meliuk!)
    local function buildSnake(parentFolder)
        local m = Instance.new("Model")
        m.Name = "KurooAmazonSnake"

        -- Variasi warna alami ular Amazon (Emerald Boa / Green Anaconda)
        local isEmerald = (rng:NextNumber() < 0.45)
        local colMain   = isEmerald and Color3.fromRGB(34, 110, 46) or Color3.fromRGB(52, 82, 38)
        local colDark   = isEmerald and Color3.fromRGB(22, 68, 30)  or Color3.fromRGB(34, 56, 26)
        local colSpot   = Color3.fromRGB(18, 26, 16)
        local colBelly  = Color3.fromRGB(168, 174, 112)
        local colEye    = Color3.fromRGB(255, 198, 28)
        local colTongue = Color3.fromRGB(220, 28, 46)

        local headParts = {}
        local function addH(p, rel)
            headParts[#headParts + 1] = { part = p, rel = rel }
        end

        -- Kepala ular berbentuk berlian/segitiga predator (tengkorak + moncong meruncing + pipi kiri/kanan + rahang bawah + alis + mata + lubang hidung)
        addH(mkEllipsoid(m, "Skull",  Vector3.new(0.78, 0.42, 1.02), colMain,  Enum.Material.Pebble, true),  CFrame.new(0, 0.04, 0.05))
        addH(mkEllipsoid(m, "Snout",  Vector3.new(0.54, 0.30, 0.84), colMain,  Enum.Material.Pebble, true),  CFrame.new(0, -0.02, -0.52))
        addH(mkEllipsoid(m, "CheekL", Vector3.new(0.36, 0.30, 0.72), colDark,  Enum.Material.Pebble, false), CFrame.new(-0.28, -0.01, 0.14) * CFrame.Angles(0, math.rad(18), 0))
        addH(mkEllipsoid(m, "CheekR", Vector3.new(0.36, 0.30, 0.72), colDark,  Enum.Material.Pebble, false), CFrame.new(0.28, -0.01, 0.14)  * CFrame.Angles(0, math.rad(-18), 0))
        addH(mkEllipsoid(m, "Jaw",    Vector3.new(0.50, 0.18, 0.96), colBelly, Enum.Material.SmoothPlastic, false), CFrame.new(0, -0.16, -0.22))

        -- Alis tajam, mata kuning menyala, pupil vertikal hitam, dan lubang hidung
        for _, sx in ipairs({ -1, 1 }) do
            addH(mkEllipsoid(m, "Brow",    Vector3.new(0.16, 0.10, 0.32), colDark, Enum.Material.Pebble, false), CFrame.new(sx * 0.28, 0.18, -0.26) * CFrame.Angles(0, sx * math.rad(-12), sx * math.rad(-16)))
            addH(mkEllipsoid(m, "Eye",     Vector3.new(0.14, 0.14, 0.16), colEye,  Enum.Material.Neon,   false), CFrame.new(sx * 0.27, 0.10, -0.32))
            addH(mkBasePart(m,  "Pupil",   Vector3.new(0.04, 0.11, 0.06), colSpot, Enum.Material.SmoothPlastic, false), CFrame.new(sx * 0.31, 0.10, -0.35))
            addH(mkEllipsoid(m, "Nostril", Vector3.new(0.06, 0.05, 0.08), colSpot, Enum.Material.SmoothPlastic, false), CFrame.new(sx * 0.12, 0.06, -0.78))
        end

        -- Lidah merah bercabang Y (batang + 2 ujung garpu)
        local tongueStem = mkBasePart(m, "TongueStem", Vector3.new(0.05, 0.03, 0.48), colTongue, Enum.Material.SmoothPlastic, false)
        local tongueForkL = mkBasePart(m, "TongueL", Vector3.new(0.04, 0.03, 0.22), colTongue, Enum.Material.SmoothPlastic, false)
        local tongueForkR = mkBasePart(m, "TongueR", Vector3.new(0.04, 0.03, 0.22), colTongue, Enum.Material.SmoothPlastic, false)

        -- 16 segmen tubuh Ellipsoid memanjang saling tumpang tindih mulus (membesar di badan, meruncing halus ke ekor!)
        local segs = {}
        local segCount = 16
        for i = 1, segCount do
            local t = (i - 1) / (segCount - 1)
            local swell = (i <= 4) and (0.54 + i * 0.045) or (0.72 * (1 - ((t - 0.2) / 0.8) * 0.82))
            local w = math.max(0.14, swell)
            local h = w * 0.72
            local len = math.max(0.45, 0.92 - t * 0.35)
            local segCol = (i % 3 == 0) and colSpot or ((i % 2 == 1) and colMain or colDark)
            local seg = mkEllipsoid(m, "Seg" .. tostring(i), Vector3.new(w, h, len), segCol, Enum.Material.Pebble, (i <= 10))
            segs[#segs + 1] = seg
        end

        m.Parent = parentFolder
        return {
            model = m,
            headParts = headParts,
            tongueStem = tongueStem,
            tongueForkL = tongueForkL,
            tongueForkR = tongueForkR,
            segs = segs,
            pos = Vector3.new(0, -10000, 0),
            yaw = rng:NextNumber(0, TAU),
            target = nil,
            speed = rng:NextNumber(6.5, 9.2),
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
                sn.pos = Vector3.new(gpos.X, gpos.Y + 0.26, gpos.Z)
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
                sn.pos = Vector3.new(nx, gp.Y + 0.26, nz)
            else
                sn.target = nil
                sn.yaw = sn.yaw + math.pi * 0.75
            end
        else
            sn.pos = Vector3.new(nx, sn.pos.Y, nz)
        end

        sn.phase = sn.phase + dt * 7.6
        local baseCF = CFrame.new(sn.pos) * CFrame.Angles(0, sn.yaw, 0)
        local headSway = math.sin(sn.phase) * 0.26
        local headTurn = -math.cos(sn.phase) * math.rad(16)
        local headCF = baseCF * CFrame.new(headSway, 0.08, 0) * CFrame.Angles(0, headTurn, 0)

        for _, hp in ipairs(sn.headParts) do
            hp.part.CFrame = headCF * hp.rel
        end

        -- Animasi lidah bercabang menjulur & bergetar cepat
        local flickWave = math.sin(sn.phase * 1.4)
        local tongueZ = (flickWave > 0.25) and (-0.98 - math.sin(sn.phase * 6) * 0.08) or -0.32
        local tongueBase = headCF * CFrame.new(0, -0.05, tongueZ)
        sn.tongueStem.CFrame  = tongueBase
        sn.tongueForkL.CFrame = tongueBase * CFrame.new(-0.06, 0, -0.30) * CFrame.Angles(0, math.rad(26), 0)
        sn.tongueForkR.CFrame = tongueBase * CFrame.new(0.06, 0, -0.30)  * CFrame.Angles(0, math.rad(-26), 0)

        -- Gelombang S-curve mulus di 16 segmen tubuh ular
        for i, seg in ipairs(sn.segs) do
            local amp = 0.26 + math.min(i, 7) * 0.085
            local ph = sn.phase - i * 0.52
            local sway = math.sin(ph) * amp
            local slopeAng = -math.cos(ph) * math.rad(22)
            seg.CFrame = baseCF * CFrame.new(sway, 0, 0.35 + i * 0.46) * CFrame.Angles(0, slopeAng, 0)
        end
    end

    -- 3. Buaya Air Amazon 3D Custom Part (Moncong Panjang + Gigi Tajam + Rahang Menganga Saat Mengejar + Mata Kuning Menyala + Sisik Punggung Osteoderm + 4 Kaki Mendayung + Ekor 6 Segmen Bersirip!)
    local function buildCrocodile(parentFolder)
        local m = Instance.new("Model")
        m.Name = "KurooAmazonCroc"

        local skinDark  = Color3.fromRGB(36, 54, 28)
        local skinMoss  = Color3.fromRGB(48, 68, 36)
        local skinRidge = Color3.fromRGB(22, 34, 18)
        local skinBelly = Color3.fromRGB(136, 142, 96)
        local toothCol  = Color3.fromRGB(238, 234, 214)
        local eyeCol    = Color3.fromRGB(255, 210, 28)
        local pupilCol  = Color3.fromRGB(12, 12, 12)

        local bodyParts = {}
        local jawParts = {}
        local legs = {}
        local tailSegs = {}

        local function addBody(p, rel)
            bodyParts[#bodyParts + 1] = { part = p, rel = rel }
        end
        local function addJaw(p, rel)
            jawParts[#jawParts + 1] = { part = p, rel = rel }
        end

        -- KEPALA & MONCONG ATAS BUAYA (Menghadap ke -Z)
        addBody(mkEllipsoid(m, "Skull",     Vector3.new(2.05, 0.90, 2.05), skinDark, Enum.Material.Cobblestone, true), CFrame.new(0, 0.16, -3.10))
        addBody(mkEllipsoid(m, "SnoutBase", Vector3.new(1.52, 0.56, 2.35), skinDark, Enum.Material.Cobblestone, true), CFrame.new(0, 0.08, -4.65))
        addBody(mkEllipsoid(m, "SnoutTip",  Vector3.new(1.06, 0.44, 1.35), skinMoss, Enum.Material.Cobblestone, true), CFrame.new(0, 0.03, -5.85))

        -- Lubang hidung menonjol di ujung moncong + Tonjolan alis & Mata Kuning Menyala di atas kepala
        for _, sx in ipairs({ -1, 1 }) do
            addBody(mkEllipsoid(m, "NostrilBump", Vector3.new(0.24, 0.18, 0.28), skinRidge, Enum.Material.Slate, false), CFrame.new(sx * 0.24, 0.24, -6.18))
            addBody(mkEllipsoid(m, "EyeSocket",   Vector3.new(0.46, 0.34, 0.56), skinRidge, Enum.Material.Cobblestone, false), CFrame.new(sx * 0.56, 0.56, -3.35))
            addBody(mkEllipsoid(m, "Eye",         Vector3.new(0.24, 0.24, 0.26), eyeCol,    Enum.Material.Neon, false), CFrame.new(sx * 0.62, 0.58, -3.44))
            addBody(mkBasePart(m,  "Pupil",       Vector3.new(0.06, 0.19, 0.08), pupilCol,  Enum.Material.SmoothPlastic, false), CFrame.new(sx * 0.72, 0.58, -3.48))
        end

        -- Gigi taring atas mencuat tajam di tepi rahang
        for i = 1, 4 do
            local zOff = -3.95 - i * 0.52
            local xOff = 0.66 - i * 0.065
            for _, sx in ipairs({ -1, 1 }) do
                addBody(
                    mkWedge(m, "ToothUp", Vector3.new(0.11, 0.26, 0.13), toothCol, Enum.Material.SmoothPlastic, false),
                    CFrame.new(sx * xOff, -0.14, zOff) * CFrame.Angles(math.pi, 0, 0)
                )
            end
        end

        -- RAHANG BAWAH (Berengsel di z = -3.15, bisa menganga saat mengejar player!)
        addJaw(mkEllipsoid(m, "LowerJaw",   Vector3.new(1.32, 0.34, 3.05), skinBelly, Enum.Material.SmoothPlastic, false), CFrame.new(0, -0.14, -1.65))
        addJaw(mkEllipsoid(m, "LowerJawTip",Vector3.new(0.92, 0.26, 1.05), skinMoss,  Enum.Material.Cobblestone,   false), CFrame.new(0, -0.12, -2.75))
        for i = 1, 3 do
            local zOff = -1.05 - i * 0.54
            local xOff = 0.56 - i * 0.06
            for _, sx in ipairs({ -1, 1 }) do
                addJaw(
                    mkWedge(m, "ToothLow", Vector3.new(0.10, 0.22, 0.11), toothCol, Enum.Material.SmoothPlastic, false),
                    CFrame.new(sx * xOff, 0.02, zOff)
                )
            end
        end

        -- LEHER, BADAN BEROTOT & PERUT BUAYA (Ellipsoid proporsional)
        addBody(mkEllipsoid(m, "Neck",     Vector3.new(2.00, 1.00, 1.90), skinMoss,  Enum.Material.Cobblestone, true),  CFrame.new(0, 0.05, -2.05))
        addBody(mkEllipsoid(m, "Torso",    Vector3.new(2.80, 1.26, 4.55), skinDark,  Enum.Material.Cobblestone, true),  CFrame.new(0, 0.02, 0.25))
        addBody(mkEllipsoid(m, "Belly",    Vector3.new(2.25, 0.64, 4.10), skinBelly, Enum.Material.SmoothPlastic, false), CFrame.new(0, -0.34, 0.25))
        addBody(mkEllipsoid(m, "Hip",      Vector3.new(2.15, 1.04, 2.25), skinMoss,  Enum.Material.Cobblestone, true),  CFrame.new(0, 0.00, 2.20))

        -- Barisan ganda sisik punggung berduri (osteoderm WedgePart) dari leher sampai pinggul
        for i = -2, 3 do
            local zPos = i * 0.78
            local yOff = (i == -2 or i == 3) and 0.52 or 0.62
            for _, sx in ipairs({ -0.46, 0.46 }) do
                addBody(
                    mkWedge(m, "Scute", Vector3.new(0.28, 0.36, 0.66), skinRidge, Enum.Material.Slate, false),
                    CFrame.new(sx, yOff, zPos) * CFrame.Angles(0, math.pi, 0)
                )
            end
        end

        -- 4 KAKI BUAYA BERSENDI (Paha + Betis + Telapak Lebar Mendayung)
        for _, sx in ipairs({ -1, 1 }) do
            for _, sz in ipairs({ -1.35, 1.75 }) do
                local upper = mkEllipsoid(m, "Thigh", Vector3.new(1.15, 0.54, 0.64), skinDark,  Enum.Material.Cobblestone, true)
                local lower = mkEllipsoid(m, "Shin",  Vector3.new(0.88, 0.42, 0.52), skinRidge, Enum.Material.Cobblestone, false)
                local foot  = mkEllipsoid(m, "Foot",  Vector3.new(0.82, 0.22, 1.02), skinDark,  Enum.Material.Cobblestone, false)
                legs[#legs + 1] = { upper = upper, lower = lower, foot = foot, sx = sx, sz = sz }
            end
        end

        -- EKOR BEROTOT 6 SEGMEN MERUNCING + SIRIP PUNGGUNG OSTEODERM
        for i = 1, 6 do
            local t = (i - 1) / 5
            local w = 1.72 * (1 - t * 0.76)
            local h = 0.96 * (1 - t * 0.70)
            local len = 1.75 - t * 0.25
            local seg = mkEllipsoid(m, "Tail" .. tostring(i), Vector3.new(w, h, len), (i % 2 == 1) and skinDark or skinMoss, Enum.Material.Cobblestone, (i <= 4))
            local fin = mkWedge(m, "TailFin" .. tostring(i), Vector3.new(0.20, 0.46 * (1 - t * 0.45), len * 0.78), skinRidge, Enum.Material.Slate, false)
            tailSegs[#tailSegs + 1] = { seg = seg, fin = fin, yFin = h * 0.52 }
        end

        m.Parent = parentFolder
        return {
            model = m,
            parts = bodyParts,
            jawParts = jawParts,
            legs = legs,
            tail = tailSegs,
            pos = Vector3.new(0, -10000, 0),
            yaw = rng:NextNumber(0, TAU),
            phase = rng:NextNumber(0, TAU),
            jawOpen = 0,
            inWater = false,
            patrolTarget = nil,
            lastWaterSearch = 0,
        }
    end

    local function hideCroc(cr)
        cr.inWater = false
        cr.pos = Vector3.new(0, -10000, 0)
        local farCF = CFrame.new(0, -10000, 0)
        for _, it in ipairs(cr.parts) do it.part.CFrame = farCF end
        for _, jp in ipairs(cr.jawParts) do jp.part.CFrame = farCF end
        for _, lg in ipairs(cr.legs) do
            lg.upper.CFrame = farCF
            lg.lower.CFrame = farCF
            lg.foot.CFrame = farCF
        end
        for _, tp in ipairs(cr.tail) do tp.seg.CFrame = farCF; tp.fin.CFrame = farCF end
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
                    cr.pos = Vector3.new(wp.X, wp.Y - 0.18, wp.Z)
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
        local isChasing = false

        if isPlayerNearWater and distToPlr < 58 then
            -- Kejar player di air dengan cepat!
            targetPos = ppos
            moveSpeed = 16.5
            isChasing = true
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
                    cr.pos = Vector3.new(nx, nextWater.Y - 0.18, nz)
                else
                    cr.patrolTarget = nil
                    cr.yaw = cr.yaw + math.pi * 0.65
                end
            end
        end

        -- Animasi berenang + rahang menganga saat mengejar + 4 kaki mendayung + ekor 6 segmen mengibas luwes!
        cr.phase = cr.phase + dt * (moveSpeed * 0.68)
        local bob = math.sin(cr.phase * 0.6) * 0.08
        local bodyYawSway = math.sin(cr.phase) * math.rad(4.5)
        local rootCF = CFrame.new(cr.pos.X, cr.pos.Y + bob, cr.pos.Z) * CFrame.Angles(0, cr.yaw + bodyYawSway, 0)

        for _, it in ipairs(cr.parts) do
            it.part.CFrame = rootCF * it.rel
        end

        -- Rahang bawah membuka garang saat mengejar player dekat
        local wantJaw = (isChasing and distToPlr < 22) and math.rad(20 + math.sin(cr.phase * 1.8) * 6) or math.rad(2)
        cr.jawOpen = cr.jawOpen + (wantJaw - cr.jawOpen) * math.min(dt * 8, 1)
        local jawPivot = rootCF * CFrame.new(0, -0.10, -3.15) * CFrame.Angles(-cr.jawOpen, 0, 0)
        for _, jp in ipairs(cr.jawParts) do
            jp.part.CFrame = jawPivot * jp.rel
        end

        -- 4 Kaki buaya bersendi mendayung bergantian
        for _, lg in ipairs(cr.legs) do
            local off = ((lg.sx * lg.sz) > 0) and 0 or math.pi
            local paddle = math.sin(cr.phase + off) * math.rad(28)
            local hipCF = rootCF * CFrame.new(lg.sx * 1.18, -0.22, lg.sz) * CFrame.Angles(0, paddle, lg.sx * math.rad(-16))
            lg.upper.CFrame = hipCF * CFrame.new(lg.sx * 0.42, 0, 0)
            lg.lower.CFrame = hipCF * CFrame.new(lg.sx * 0.92, -0.22, -0.14) * CFrame.Angles(0, lg.sx * math.rad(-22), lg.sx * math.rad(-32))
            lg.foot.CFrame  = hipCF * CFrame.new(lg.sx * 1.18, -0.44, -0.34)
        end

        -- Ekor 6 segmen mengibas mulus seperti gelombang S di air
        for i, tp in ipairs(cr.tail) do
            local ph = cr.phase - i * 0.58
            local wag = math.sin(ph) * (0.22 * i)
            local ang = -math.cos(ph) * math.rad(11 + i * 2.8)
            local segCF = rootCF * CFrame.new(wag, -0.04, 2.35 + i * 1.24) * CFrame.Angles(0, ang, 0)
            tp.seg.CFrame = segCF
            tp.fin.CFrame = segCF * CFrame.new(0, tp.yFin, 0) * CFrame.Angles(0, math.pi, 0)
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

        -- 1. Spawn Semak Tropis 3D & Rumput Panjang 3D (murni Custom Part, khusus di Terrain)
        local bushCount  = isMobile and 14 or 24
        local grassCount = isMobile and 18 or 32
        for i = 1, bushCount + grassCount do
            local b = (i <= bushCount) and buildTropicalBush(folder) or buildTallGrass(folder)
            spawnBushAround(b, origin, 6, 115)
            A.Bushes[#A.Bushes + 1] = b
        end

        -- 2. Spawn Ular Anaconda 3D Custom Part di darat Terrain
        local snakeCount = isMobile and 3 or 5
        for _ = 1, snakeCount do
            local sn = buildSnake(folder)
            placeSnakeOnLand(sn, origin)
            A.Snakes[#A.Snakes + 1] = sn
        end

        -- 3. Spawn Buaya Air 3D Custom Part di kolam/air Terrain
        local crocCount = isMobile and 3 or 4
        for _ = 1, crocCount do
            local cr = buildCrocodile(folder)
            local wp = findWaterNear(origin, 145)
            if wp then
                cr.pos = Vector3.new(wp.X, wp.Y - 0.18, wp.Z)
                cr.inWater = true
            else
                hideCroc(cr)
            end
            A.Crocs[#A.Crocs + 1] = cr
        end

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
                pcall(stepSnake, sn, dt, now, ppos)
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

-- ===== ALIEN INVASION: UFO JATUH DI DANAU RADIOAKTIF + 3 ALIEN BERJALAN + UFO TERBANG + SFX 3D =====
local AlienInvasionSys = (function()
    local A = {
        Folder = nil,
        Conn = nil,
        Token = 0,
        UseTerrainOnly = false,
        TerrainInst = nil,
        LakeCenter = nil,
        CrashModel = nil,
        CrashBlinkers = {},
        Aliens = {},
        FlyingUFOs = {},
        SporePart = nil,
        Sounds = {}, -- { { snd = Sound, baseVol = num, kind = "ufo"|"crash"|"alien" } }
    }
    local rng = Random.new()
    local TAU = math.pi * 2
    local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

    -- Bank audio publik (auto-fallback ke Roblox Official / Core SFX + DSP Flanger/Tremolo/Chorus/PitchShift agar 100% berbunyi di semua game!)
    local SFX_BANKS = {
        ufo_fly = {
            "rbxassetid://9114222045",
            "rbxassetid://9114221890",
            "rbxassetid://9056698612",
            "rbxassetid://12222030",
        },
        ufo_crash = {
            "rbxassetid://9114221890",
            "rbxassetid://9056698612",
            "rbxassetid://12222084",
            "rbxassetid://12222030",
        },
        alien_voice = {
            "rbxassetid://9125713501",
            "rbxassetid://9125712561",
            "rbxassetid://9114488653",
            "rbxassetid://12222058",
            "rbxassetid://12222030",
        },
    }

    local function mkPart(parent, className, name, size, color, mat, cf, shape)
        local p = Instance.new(className or "Part")
        p.Name, p.Size, p.Color = name, size, color
        p.Material = mat or Enum.Material.Metal
        if shape and p:IsA("Part") then
            if shape == "Ellipsoid" then
                local sm = Instance.new("SpecialMesh")
                sm.MeshType = Enum.MeshType.Sphere
                sm.Parent = p
            else
                p.Shape = shape
            end
        end
        p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = true, false, false, false, true
        p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
        if cf then p.CFrame = cf end
        p.Parent = parent
        return p
    end

    local function getVolScale()
        local v = SeasonAudio.GetVolume and SeasonAudio.GetVolume() or 0.45
        return math.clamp(v / 0.45, 0, 2.2)
    end

    local function applySpatialDSP(snd, kind)
        pcall(function()
            if kind == "ufo_fly" then
                local tr = Instance.new("TremoloSoundEffect")
                tr.Frequency, tr.Depth, tr.Duty = 5.4, 0.86, 0.5
                tr.Parent = snd
                local fl = Instance.new("FlangerSoundEffect")
                fl.Rate, fl.Mix, fl.Depth = 1.65, 0.82, 0.85
                fl.Parent = snd
                local ec = Instance.new("EchoSoundEffect")
                ec.Delay, ec.Feedback, ec.WetLevel = 0.22, 0.42, -4
                ec.Parent = snd
            elseif kind == "ufo_crash" then
                local ds = Instance.new("DistortionSoundEffect")
                ds.Level = 0.42
                ds.Parent = snd
                local fl = Instance.new("FlangerSoundEffect")
                fl.Rate, fl.Mix, fl.Depth = 0.85, 0.78, 0.9
                fl.Parent = snd
                local tr = Instance.new("TremoloSoundEffect")
                tr.Frequency, tr.Depth, tr.Duty = 2.6, 0.55, 0.5
                tr.Parent = snd
            elseif kind == "alien_voice" then
                local fl = Instance.new("FlangerSoundEffect")
                fl.Rate, fl.Mix, fl.Depth = 6.8, 0.92, 0.95
                fl.Parent = snd
                local ch = Instance.new("ChorusSoundEffect")
                ch.Rate, ch.Mix, ch.Depth = 8.2, 0.88, 0.92
                ch.Parent = snd
                local ps = Instance.new("PitchShiftSoundEffect")
                ps.Octave = 1.55
                ps.Parent = snd
                local ec = Instance.new("EchoSoundEffect")
                ec.Delay, ec.Feedback, ec.WetLevel = 0.14, 0.45, -2
                ec.Parent = snd
            end
        end)
    end

    -- Pasang suara 3D spatial dengan auto-fallback asset ID agar pasti bunyi
    local function attachLoopingSpatialSFX(parentPart, kind, baseVol, minDist, maxDist, baseSpeed, myToken)
        local entry = { snd = nil, baseVol = baseVol, baseSpeed = baseSpeed or 1.0, kind = kind }
        table.insert(A.Sounds, entry)
        task.spawn(function()
            local bank = SFX_BANKS[kind] or SFX_BANKS.ufo_fly
            for _, assetId in ipairs(bank) do
                if A.Token ~= myToken or not parentPart or not parentPart.Parent then return end
                local snd = Instance.new("Sound")
                snd.Name = "KurooAlienSFX_" .. kind
                snd.SoundId = assetId
                snd.Looped = true
                snd.Volume = baseVol * getVolScale()
                snd.PlaybackSpeed = baseSpeed or 1.0
                snd.RollOffMode = Enum.RollOffMode.InverseTapered
                snd.RollOffMinDistance = minDist or 25
                snd.RollOffMaxDistance = maxDist or 300
                applySpatialDSP(snd, kind)
                snd.Parent = parentPart

                local ok = pcall(function() snd:Play() end)
                local waited = 0
                while waited < 1.5 and A.Token == myToken do
                    if snd.IsLoaded and snd.TimeLength > 0 then break end
                    task.wait(0.15)
                    waited = waited + 0.15
                end
                if A.Token ~= myToken or not parentPart or not parentPart.Parent then
                    pcall(function() snd:Stop(); snd:Destroy() end)
                    return
                end
                if ok and snd.IsLoaded and snd.TimeLength > 0 then
                    entry.snd = snd
                    return
                else
                    pcall(function() snd:Stop(); snd:Destroy() end)
                end
            end
        end)
        return entry
    end

    -- Siapkan sound bank Alien Voice (one-shot chirp/chatter) yang sudah terverifikasi load
    local verifiedAlienSoundId = nil
    local function resolveAlienVoiceId(myToken)
        if verifiedAlienSoundId then return verifiedAlienSoundId end
        local tmp = Instance.new("Part")
        tmp.Anchored, tmp.CanCollide, tmp.Transparency = true, false, 1
        tmp.Position = Vector3.new(0, -5000, 0)
        tmp.Parent = A.Folder
        for _, assetId in ipairs(SFX_BANKS.alien_voice) do
            if A.Token ~= myToken then break end
            local snd = Instance.new("Sound")
            snd.SoundId = assetId
            snd.Volume = 0
            snd.Parent = tmp
            pcall(function() snd:Play() end)
            local w = 0
            while w < 1.2 and A.Token == myToken do
                if snd.IsLoaded and snd.TimeLength > 0 then break end
                task.wait(0.12)
                w = w + 0.12
            end
            local good = (snd.IsLoaded and snd.TimeLength > 0)
            pcall(function() snd:Stop(); snd:Destroy() end)
            if good then
                verifiedAlienSoundId = assetId
                break
            end
        end
        pcall(function() tmp:Destroy() end)
        verifiedAlienSoundId = verifiedAlienSoundId or "rbxassetid://12222058"
        return verifiedAlienSoundId
    end

    local function playAlienChirp(al)
        if not al or not al.Head or not al.Head.Parent then return end
        local vol = 0.65 * getVolScale()
        if vol <= 0.01 then return end
        local snd = Instance.new("Sound")
        snd.Name = "KurooAlienChirp"
        snd.SoundId = verifiedAlienSoundId or "rbxassetid://12222058"
        snd.Volume = vol
        snd.PlaybackSpeed = rng:NextNumber(0.88, 1.48)
        snd.RollOffMode = Enum.RollOffMode.InverseTapered
        snd.RollOffMinDistance = 14
        snd.RollOffMaxDistance = 140
        applySpatialDSP(snd, "alien_voice")
        local ps = snd:FindFirstChildOfClass("PitchShiftSoundEffect")
        if ps then ps.Octave = rng:NextNumber(1.35, 1.85) end
        snd.Parent = al.Head
        pcall(function() snd:Play() end)
        al.SpeakUntil = os.clock() + rng:NextNumber(0.85, 1.45)
        task.delay(2.2, function()
            if snd and snd.Parent then pcall(function() snd:Stop(); snd:Destroy() end) end
        end)
    end

    local function getExcludeList()
        local list = {}
        if A.Folder then list[#list + 1] = A.Folder end
        if LocalPlayer.Character then list[#list + 1] = LocalPlayer.Character end
        if weatherPart then list[#list + 1] = weatherPart end
        if Snow3D.folder then list[#list + 1] = Snow3D.folder end
        if iceWalkPart then list[#list + 1] = iceWalkPart end
        return list
    end

    local function groundAt(x, z, refY, allowHigh)
        local hit = findGroundHitSmart(x, z, refY, getExcludeList(), allowHigh == true, 0.52, A.UseTerrainOnly, A.TerrainInst)
        return hit and hit.Position.Y or nil
    end

    -- Cari pusat danau / air PALING DEKAT dari player (bandingkan Terrain Water vs BasePart Air, ambil yang terdekat!)
    local function findNearestLakeCenter(refPos)
        local partBest, partDist = nil, math.huge

        -- 1. Cek Water BaseParts yang sudah di-snapshot (clamp di dalam part air besar agar dekat player!)
        for part in pairs(seasonPartSnapshots) do
            if part and part.Parent and part:IsA("BasePart") and part.Size.X >= 14 and part.Size.Z >= 14 then
                local low = string.lower(part.Name)
                local isW = (part.Material == Enum.Material.Neon or part.Material == Enum.Material.Water or part.Material == Enum.Material.Glass)
                if not isW then
                    for _, kw in ipairs(SEASON_WATER_KEYWORDS) do
                        if low:find(kw, 1, true) then isW = true; break end
                    end
                end
                if isW then
                    local cx = math.clamp(refPos.X, part.Position.X - part.Size.X * 0.30, part.Position.X + part.Size.X * 0.30)
                    local cz = math.clamp(refPos.Z, part.Position.Z - part.Size.Z * 0.30, part.Position.Z + part.Size.Z * 0.30)
                    local cand = Vector3.new(cx, part.Position.Y + part.Size.Y * 0.5, cz)
                    local d = (cand - refPos).Magnitude
                    if d < partDist and d <= 1800 then
                        partDist = d
                        partBest = cand
                    end
                end
            end
        end

        -- 2. Scan Terrain Water secara radial melingkar (12..1800 stud) — tetap dijalankan agar bisa dibanding jaraknya!
        local terrainBest, terrainDist = nil, math.huge
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local wrc = RaycastParams.new()
            wrc.FilterType = Enum.RaycastFilterType.Include
            wrc.FilterDescendantsInstances = { terrain }
            wrc.IgnoreWater = false

            local radii = { 12, 24, 40, 60, 85, 115, 150, 200, 270, 360, 480, 650, 900, 1300, 1800 }
            local firstWater = nil
            for _, rad in ipairs(radii) do
                if rad > partDist + 40 then break end
                for i = 0, 23 do
                    local ang = (i / 24) * TAU
                    local wx = refPos.X + math.cos(ang) * rad
                    local wz = refPos.Z + math.sin(ang) * rad
                    local hit = workspace:Raycast(Vector3.new(wx, refPos.Y + 220, wz), Vector3.new(0, -480, 0), wrc)
                    if hit and hit.Material == Enum.Material.Water then
                        firstWater = hit.Position
                        break
                    end
                end
                if firstWater then break end
            end

            if firstWater then
                -- Cari titik tengah danau agar UFO jatuh mantap di tengah air!
                local sumX, sumZ, sumY, cnt = firstWater.X, firstWater.Z, firstWater.Y, 1
                for gx = -28, 28, 14 do
                    for gz = -28, 28, 14 do
                        if gx ~= 0 or gz ~= 0 then
                            local h = workspace:Raycast(Vector3.new(firstWater.X + gx, firstWater.Y + 45, firstWater.Z + gz), Vector3.new(0, -100, 0), wrc)
                            if h and h.Material == Enum.Material.Water then
                                sumX = sumX + h.Position.X
                                sumZ = sumZ + h.Position.Z
                                sumY = sumY + h.Position.Y
                                cnt = cnt + 1
                            end
                        end
                    end
                end
                local avg = Vector3.new(sumX / cnt, sumY / cnt, sumZ / cnt)
                local verify = workspace:Raycast(Vector3.new(avg.X, avg.Y + 40, avg.Z), Vector3.new(0, -90, 0), wrc)
                terrainBest = (verify and verify.Material == Enum.Material.Water) and verify.Position or firstWater
                terrainDist = (terrainBest - refPos).Magnitude
            end
        end

        -- Pilih danau yang PALING DEKAT dengan player!
        if terrainBest and terrainDist <= partDist then
            return terrainBest, false
        elseif partBest then
            return partBest, false
        end

        -- 3. Fallback map kering (tanpa danau): jatuhkan di tanah sekitar 48 stud + buat kolam radioaktif hijau!
        for _ = 1, 20 do
            local ang = rng:NextNumber(0, TAU)
            local dist = rng:NextNumber(38, 72)
            local cx, cz = refPos.X + math.cos(ang) * dist, refPos.Z + math.sin(ang) * dist
            local gy = groundAt(cx, cz, refPos.Y, false)
            if gy then
                return Vector3.new(cx, gy, cz), true
            end
        end
        return Vector3.new(refPos.X + 42, refPos.Y - 2, refPos.Z + 42), true
    end

    -- Bangun UFO 3D Terjatuh di Dalam Danau (100% prosedural, miring 24° setengah tenggelam, asap + percikan + cahaya radioaktif!)
    local function buildCrashedUFO(lakePos, isDryFallback, parentFolder, myToken)
        local m = Instance.new("Model")
        m.Name = "KurooCrashedUFO_3D"

        local yaw = rng:NextNumber(0, TAU)
        -- Miring dramatis seperti baru jatuh menabrak air danau
        local crashCF = CFrame.new(lakePos.X, lakePos.Y + 1.45, lakePos.Z) * CFrame.Angles(math.rad(23), yaw, math.rad(-14))

        local C_HULL_DARK = rgb(40, 48, 54)
        local C_HULL_MID  = rgb(64, 76, 84)
        local C_HULL_TRIM = rgb(94, 108, 118)
        local C_SCORCH    = rgb(26, 28, 30)
        local C_RAD_GREEN = rgb(62, 255, 102)
        local C_RAD_LIME  = rgb(138, 255, 92)
        local C_GLASS     = rgb(38, 152, 82)

        -- Inti piringan utama (belahan bawah + atas)
        local core = mkPart(m, "Part", "CrashHullCore", Vector3.new(23.5, 2.8, 23.5), C_HULL_DARK, Enum.Material.Metal, crashCF)
        Instance.new("CylinderMesh", core)
        m.PrimaryPart = core

        local upperDisc = mkPart(m, "Part", "UpperCarapace", Vector3.new(17.2, 2.2, 17.2), C_HULL_MID, Enum.Material.DiamondPlate, crashCF * CFrame.new(0, 1.8, 0))
        Instance.new("CylinderMesh", upperDisc)

        local lowerBelly = mkPart(m, "Part", "LowerBelly", Vector3.new(15.0, 2.0, 15.0), C_SCORCH, Enum.Material.Metal, crashCF * CFrame.new(0, -1.7, 0))
        Instance.new("CylinderMesh", lowerBelly)

        -- Inti reaktor bawah menyala hijau radioaktif di bawah air
        local reactor = mkPart(m, "Part", "ReactorCore", Vector3.new(7.4, 1.4, 7.4), C_RAD_GREEN, Enum.Material.Neon, crashCF * CFrame.new(0, -2.3, 0))
        Instance.new("CylinderMesh", reactor)

        -- 12 Panel tepi miring (WedgePart bevel membentuk piring terbang 12 sisi semi-realistis + lampu plasma tepi)
        A.CrashBlinkers = {}
        for i = 1, 12 do
            local ang = ((i - 1) / 12) * TAU
            local rimCF = crashCF * CFrame.Angles(0, ang, 0) * CFrame.new(0, 0.45, -12.6)
            mkPart(m, "WedgePart", "HullPanel" .. i, Vector3.new(6.8, 2.1, 4.4), (i % 2 == 0) and C_HULL_TRIM or C_HULL_MID, Enum.Material.Metal, rimCF)

            -- Sirip tulang punggung radial di atas hull
            if i % 2 == 1 then
                local ribCF = crashCF * CFrame.Angles(0, ang, 0) * CFrame.new(0, 2.35, -6.8)
                mkPart(m, "WedgePart", "HullRib" .. i, Vector3.new(0.85, 1.3, 7.8), C_HULL_DARK, Enum.Material.Slate, ribCF)
            end

            -- Lampu plasma keliling (sebagian mati/berkedip karena rusak tabrakan!)
            local lCF = crashCF * CFrame.Angles(0, ang + 0.12, 0) * CFrame.new(0, 0.2, -13.9)
            local damaged = (i == 3 or i == 7 or i == 11)
            local lamp = mkPart(m, "Part", "RimLight" .. i, Vector3.new(1.15, 0.55, 0.75), damaged and C_SCORCH or C_RAD_GREEN, damaged and Enum.Material.Metal or Enum.Material.Neon, lCF)
            if not damaged and (i % 3 == 0) then
                table.insert(A.CrashBlinkers, lamp)
            end
        end

        -- Kubah Kokpit Kaca Retak + Konsol Alien Bercahaya di Dalam
        local domeBase = mkPart(m, "Part", "DomeCollar", Vector3.new(9.6, 1.1, 9.6), C_HULL_DARK, Enum.Material.Metal, crashCF * CFrame.new(0, 2.9, 0))
        Instance.new("CylinderMesh", domeBase)
        local dome = mkPart(m, "Part", "CockpitDome", Vector3.new(9.2, 5.2, 9.2), C_GLASS, Enum.Material.Glass, crashCF * CFrame.new(0, 4.1, 0), "Ellipsoid")
        dome.Transparency = 0.34
        local console = mkPart(m, "Part", "AlienConsole", Vector3.new(3.8, 1.8, 3.8), C_RAD_LIME, Enum.Material.Neon, crashCF * CFrame.new(0, 3.8, 0))
        Instance.new("CylinderMesh", console)

        -- Goresan hangus & kepingan puing logam terlempar di sekitar bangkai
        for i = 1, 5 do
            local a = (i / 5) * TAU + 0.5
            local dCF = crashCF * CFrame.Angles(0, a, 0) * CFrame.new(0, 1.2, -rng:NextNumber(8.5, 12.2)) * CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, TAU), rng:NextNumber(-0.4, 0.4))
            mkPart(m, "WedgePart", "ScorchDebris" .. i, Vector3.new(rng:NextNumber(1.4, 2.8), 0.45, rng:NextNumber(2.0, 3.8)), C_SCORCH, Enum.Material.CorrodedMetal, dCF)
        end

        -- Cincin buih / riak air radioaktif menyala tepat di permukaan danau
        local poolSize = isDryFallback and 34 or 29
        local toxicRing = mkPart(m, "Part", "RadioactivePoolGlow", Vector3.new(poolSize, 0.32, poolSize), C_RAD_GREEN, Enum.Material.Neon, CFrame.new(lakePos.X, lakePos.Y + 0.08, lakePos.Z))
        Instance.new("CylinderMesh", toxicRing)
        toxicRing.Transparency = isDryFallback and 0.18 or 0.58

        -- Cahaya hijau radioaktif menerangi seluruh area danau & pantai sekitarnya
        local glow = Instance.new("PointLight")
        glow.Color = rgb(72, 255, 108)
        glow.Brightness = 2.6
        glow.Range = 60
        glow.Parent = dome

        -- Asap kecelakaan REALISTIS berlapis (volumetric billowing smoke + angin alami + uap panas reaktor + kabut danau radioaktif + percikan tajam)
        local SMOKE_TEX = "rbxasset://textures/particles/smoke_main.dds"

        local smokeAnchor = mkPart(m, "Part", "CrashSmokeAnchor", Vector3.new(4.2, 1.4, 4.2), C_SCORCH, Enum.Material.SmoothPlastic, CFrame.new((crashCF * CFrame.new(1.6, 3.8, -2.2)).Position))
        smokeAnchor.Transparency = 1
        local smokeAnchor2 = mkPart(m, "Part", "CrashSmokeAnchor2", Vector3.new(3.4, 1.2, 3.4), C_SCORCH, Enum.Material.SmoothPlastic, CFrame.new((crashCF * CFrame.new(-3.2, 2.2, 2.4)).Position))
        smokeAnchor2.Transparency = 1

        -- Layer 1: Kepulan asap tebal utama (fade-in halus, melambat kena drag, tertiup angin miring alami, menangkap cahaya hijau dari bawah!)
        local function attachPlumeSmoke(host, ratePc, rateMob, scaleMul)
            local sm = Instance.new("ParticleEmitter")
            sm.Name = "RealisticCrashPlume"
            sm.Texture = SMOKE_TEX
            sm.EmissionDirection = Enum.NormalId.Top
            sm.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0.00, rgb(22, 32, 25)),
                ColorSequenceKeypoint.new(0.22, rgb(32, 42, 35)),
                ColorSequenceKeypoint.new(0.62, rgb(44, 52, 46)),
                ColorSequenceKeypoint.new(1.00, rgb(28, 32, 30)),
            })
            sm.Size = NumberSequence.new({
                NumberSequenceKeypoint.new(0.00, 1.8 * scaleMul),
                NumberSequenceKeypoint.new(0.18, 5.2 * scaleMul),
                NumberSequenceKeypoint.new(0.55, 11.8 * scaleMul),
                NumberSequenceKeypoint.new(1.00, 21.0 * scaleMul),
            })
            sm.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0.00, 1.00),
                NumberSequenceKeypoint.new(0.09, 0.42),
                NumberSequenceKeypoint.new(0.36, 0.28),
                NumberSequenceKeypoint.new(0.72, 0.58),
                NumberSequenceKeypoint.new(1.00, 1.00),
            })
            sm.Speed = NumberRange.new(7, 13)
            sm.Drag = 1.55
            sm.Acceleration = Vector3.new(2.8, 1.9, -1.7)
            sm.Lifetime = NumberRange.new(5.5, 8.8)
            sm.Rate = isMobile and rateMob or ratePc
            sm.SpreadAngle = Vector2.new(22, 22)
            sm.Rotation = NumberRange.new(0, 360)
            sm.RotSpeed = NumberRange.new(-32, 32)
            sm.LightInfluence = 0.88
            sm.LightEmission = 0.04
            sm.ZOffset = 0.4
            sm.Parent = host
        end

        attachPlumeSmoke(smokeAnchor, 26, 13, 1.0)
        attachPlumeSmoke(smokeAnchor2, 14, 7, 0.78)

        -- Layer 2: Kabut asap tipis melebar di luar kepulan utama (menciptakan efek asap volumetrik lembut)
        local haze = Instance.new("ParticleEmitter")
        haze.Name = "RealisticSmokeHaze"
        haze.Texture = SMOKE_TEX
        haze.EmissionDirection = Enum.NormalId.Top
        haze.Color = ColorSequence.new(rgb(56, 74, 60), rgb(34, 42, 38))
        haze.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 3.6),
            NumberSequenceKeypoint.new(0.45, 13.5),
            NumberSequenceKeypoint.new(1.00, 25.0),
        })
        haze.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 1.00),
            NumberSequenceKeypoint.new(0.18, 0.68),
            NumberSequenceKeypoint.new(0.65, 0.80),
            NumberSequenceKeypoint.new(1.00, 1.00),
        })
        haze.Speed = NumberRange.new(5, 9)
        haze.Drag = 2.0
        haze.Acceleration = Vector3.new(3.9, 1.3, -2.3)
        haze.Lifetime = NumberRange.new(6.5, 10.5)
        haze.Rate = isMobile and 6 or 12
        haze.SpreadAngle = Vector2.new(34, 34)
        haze.Rotation = NumberRange.new(0, 360)
        haze.RotSpeed = NumberRange.new(-18, 18)
        haze.LightInfluence = 0.9
        haze.LightEmission = 0.06
        haze.Parent = smokeAnchor

        -- Layer 3: Uap reaktor hijau berpendar di pangkal retakan UFO (menerangi bagian bawah asap!)
        local coreSteam = Instance.new("ParticleEmitter")
        coreSteam.Name = "ReactorGlowSteam"
        coreSteam.Texture = SMOKE_TEX
        coreSteam.EmissionDirection = Enum.NormalId.Top
        coreSteam.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.00, rgb(138, 255, 146)),
            ColorSequenceKeypoint.new(0.45, rgb(64, 224, 96)),
            ColorSequenceKeypoint.new(1.00, rgb(28, 72, 42)),
        })
        coreSteam.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 1.5),
            NumberSequenceKeypoint.new(0.50, 4.8),
            NumberSequenceKeypoint.new(1.00, 7.6),
        })
        coreSteam.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 1.00),
            NumberSequenceKeypoint.new(0.15, 0.46),
            NumberSequenceKeypoint.new(0.65, 0.72),
            NumberSequenceKeypoint.new(1.00, 1.00),
        })
        coreSteam.Speed = NumberRange.new(4, 8)
        coreSteam.Drag = 2.4
        coreSteam.Acceleration = Vector3.new(1.4, 1.6, -0.9)
        coreSteam.Lifetime = NumberRange.new(1.3, 2.3)
        coreSteam.Rate = isMobile and 9 or 16
        coreSteam.SpreadAngle = Vector2.new(28, 28)
        coreSteam.Rotation = NumberRange.new(0, 360)
        coreSteam.RotSpeed = NumberRange.new(-42, 42)
        coreSteam.LightInfluence = 0.35
        coreSteam.LightEmission = 0.62
        coreSteam.Parent = smokeAnchor

        -- Layer 4: Uap tipis radioaktif merayap pelan di permukaan danau hijau
        local radMist = Instance.new("ParticleEmitter")
        radMist.Name = "LakeRadioactiveMist"
        radMist.Texture = SMOKE_TEX
        radMist.EmissionDirection = Enum.NormalId.Top
        radMist.Color = ColorSequence.new(rgb(108, 255, 132), rgb(44, 185, 82))
        radMist.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 3.0),
            NumberSequenceKeypoint.new(0.50, 7.8),
            NumberSequenceKeypoint.new(1.00, 12.5),
        })
        radMist.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 1.00),
            NumberSequenceKeypoint.new(0.22, 0.62),
            NumberSequenceKeypoint.new(0.70, 0.78),
            NumberSequenceKeypoint.new(1.00, 1.00),
        })
        radMist.LightInfluence = 0.65
        radMist.LightEmission = 0.42
        radMist.Speed = NumberRange.new(1.4, 3.4)
        radMist.Drag = 2.6
        radMist.Acceleration = Vector3.new(1.4, 0.4, -0.9)
        radMist.Lifetime = NumberRange.new(3.2, 5.4)
        radMist.Rate = isMobile and 10 or 18
        radMist.SpreadAngle = Vector2.new(55, 55)
        radMist.Rotation = NumberRange.new(0, 360)
        radMist.RotSpeed = NumberRange.new(-16, 16)
        radMist.Parent = toxicRing

        -- Layer 5: Percikan listrik korslet tajam memanjang mengikuti arah lemparan
        local sparks = Instance.new("ParticleEmitter")
        sparks.Name = "CrashSparks"
        sparks.Color = ColorSequence.new(rgb(215, 255, 185), rgb(64, 255, 110))
        sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.24), NumberSequenceKeypoint.new(1, 0.04) })
        sparks.Squash = NumberSequence.new(1.85)
        pcall(function() sparks.Orientation = Enum.ParticleOrientation.VelocityParallel end)
        sparks.LightEmission = 1
        sparks.Speed = NumberRange.new(14, 26)
        sparks.Acceleration = Vector3.new(0, -36, 0)
        sparks.Lifetime = NumberRange.new(0.32, 0.78)
        sparks.Rate = isMobile and 7 or 14
        sparks.SpreadAngle = Vector2.new(62, 62)
        sparks.Parent = smokeAnchor

        m.Parent = parentFolder

        -- Suara reaktor UFO jatuh mendengung berat di area danau
        attachLoopingSpatialSFX(core, "ufo_crash", 0.72, 28, 300, 0.52, myToken)

        return m
    end

    -- Bangun Alien 3D Prosedural Semi-Realistis (proporsional, kepala alien sculpted, mata obsidian miring, exosuit inti hijau, kaki & lengan 2-segmen!)
    local function buildAlien(scale)
        local s = scale or rng:NextNumber(0.96, 1.12)
        local m = Instance.new("Model")
        m.Name = "KurooAlien3D"

        local C_SKIN      = rgb(134, 156, 128) -- Kulit abu-zaitun ekstraterestrial matte
        local C_SKIN_DARK = rgb(98, 118, 94)
        local C_SKIN_PALE = rgb(156, 176, 148)
        local C_SUIT      = rgb(34, 42, 46)
        local C_SUIT_TRIM = rgb(58, 72, 78)
        local C_EYE       = rgb(10, 14, 14)
        local C_GLOW      = rgb(76, 255, 112)

        local function part(name, size, col, mat, shape)
            return mkPart(m, "Part", name, size, col, mat or Enum.Material.SmoothPlastic, nil, shape)
        end
        local function wedge(name, size, col, mat)
            return mkPart(m, "WedgePart", name, size, col, mat or Enum.Material.SmoothPlastic)
        end

        -- Pelvis & Torso ramping + Exosuit dada berinti hijau
        local pelvis = part("Pelvis", Vector3.new(1.05 * s, 0.62 * s, 0.72 * s), C_SUIT, Enum.Material.Fabric)
        m.PrimaryPart = pelvis
        local torsoLow = part("TorsoLow", Vector3.new(0.92 * s, 0.95 * s, 0.66 * s), C_SUIT, Enum.Material.Fabric)
        local torsoUp  = part("TorsoUp",  Vector3.new(1.36 * s, 1.15 * s, 0.84 * s), C_SUIT_TRIM, Enum.Material.Slate)
        local chestCore = part("ChestCore", Vector3.new(0.36 * s, 0.42 * s, 0.16 * s), C_GLOW, Enum.Material.Neon)
        local coreLight = Instance.new("PointLight")
        coreLight.Color, coreLight.Brightness, coreLight.Range = C_GLOW, 0.9, 12 * s
        coreLight.Parent = chestCore

        local spine = wedge("BackSpine", Vector3.new(0.42 * s, 1.3 * s, 0.48 * s), C_SUIT, Enum.Material.Metal)
        local neck  = part("Neck", Vector3.new(0.38 * s, 0.62 * s, 0.38 * s), C_SKIN_DARK, Enum.Material.SmoothPlastic)
        Instance.new("CylinderMesh", neck)

        -- Kepala Alien Sculpted (kranium lonjong membesar ke belakang + rahang meruncing + 2 mata almond hitam besar miring)
        local cranium = part("Head", Vector3.new(1.22 * s, 1.28 * s, 1.56 * s), C_SKIN, Enum.Material.SmoothPlastic, "Ellipsoid")
        local jaw     = wedge("Jaw", Vector3.new(0.72 * s, 0.72 * s, 0.82 * s), C_SKIN_PALE, Enum.Material.SmoothPlastic)
        local brow    = part("Brow", Vector3.new(1.12 * s, 0.22 * s, 0.56 * s), C_SKIN_DARK, Enum.Material.SmoothPlastic)
        local eyeL    = part("EyeL", Vector3.new(0.42 * s, 0.54 * s, 0.24 * s), C_EYE, Enum.Material.Glass, "Ellipsoid")
        local eyeR    = part("EyeR", Vector3.new(0.42 * s, 0.54 * s, 0.24 * s), C_EYE, Enum.Material.Glass, "Ellipsoid")
        local glintL  = part("EyeGlintL", Vector3.new(0.11 * s, 0.14 * s, 0.10 * s), C_GLOW, Enum.Material.Neon, Enum.PartType.Ball)
        local glintR  = part("EyeGlintR", Vector3.new(0.11 * s, 0.14 * s, 0.10 * s), C_GLOW, Enum.Material.Neon, Enum.PartType.Ball)

        -- Lengan panjang kurus (2 segmen + tangan)
        local arms = {}
        for _, side in ipairs({ -1, 1 }) do
            local tag = (side < 0) and "L" or "R"
            local sh = part("Shoulder" .. tag, Vector3.new(0.42 * s, 0.42 * s, 0.42 * s), C_SUIT_TRIM, Enum.Material.Metal, Enum.PartType.Ball)
            local up = part("UpperArm" .. tag, Vector3.new(0.26 * s, 1.22 * s, 0.26 * s), C_SKIN, Enum.Material.SmoothPlastic)
            local lo = part("Forearm" .. tag,  Vector3.new(0.22 * s, 1.26 * s, 0.22 * s), C_SKIN_DARK, Enum.Material.SmoothPlastic)
            local hd = wedge("Hand" .. tag,    Vector3.new(0.24 * s, 0.44 * s, 0.34 * s), C_SKIN_PALE, Enum.Material.SmoothPlastic)
            arms[#arms + 1] = { side = side, sh = sh, up = up, lo = lo, hd = hd, uLen = 1.22 * s, lLen = 1.26 * s }
        end

        -- Kaki ramping 2 segmen + telapak menapak tanah tepat
        local legs = {}
        for _, side in ipairs({ -1, 1 }) do
            local tag = (side < 0) and "L" or "R"
            local th = part("Thigh" .. tag, Vector3.new(0.36 * s, 1.48 * s, 0.38 * s), C_SUIT, Enum.Material.Fabric)
            local sh = part("Shin" .. tag,  Vector3.new(0.28 * s, 1.52 * s, 0.30 * s), C_SKIN_DARK, Enum.Material.SmoothPlastic)
            local ft = wedge("Foot" .. tag, Vector3.new(0.36 * s, 0.26 * s, 0.72 * s), C_SUIT_TRIM, Enum.Material.Slate)
            legs[#legs + 1] = { side = side, th = th, sh = sh, ft = ft, tLen = 1.48 * s, sLen = 1.52 * s }
        end

        return {
            Model = m,
            Scale = s,
            Pelvis = pelvis,
            TorsoLow = torsoLow,
            TorsoUp = torsoUp,
            ChestCore = chestCore,
            Spine = spine,
            Neck = neck,
            Head = cranium,
            Jaw = jaw,
            Brow = brow,
            EyeL = eyeL,
            EyeR = eyeR,
            GlintL = glintL,
            GlintR = glintR,
            Arms = arms,
            Legs = legs,
            Pos = Vector3.new(),
            GroundY = 0,
            Yaw = 0,
            HeadYaw = 0,
            State = "idle",
            Timer = rng:NextNumber(1.0, 3.0),
            Target = nil,
            Speed = rng:NextNumber(4.4, 5.8),
            Mv = 0,
            Phase = rng:NextNumber(0, TAU),
            NextChirp = os.clock() + rng:NextNumber(2.5, 6.5),
            SpeakUntil = 0,
            LastRay = 0,
        }
    end

    local function poseAlien(al, now)
        local s = al.Scale
        local mv = al.Mv
        local bob = math.abs(math.sin(al.Phase)) * 0.14 * s * mv + math.sin(now * 2.2 + al.Phase) * 0.03 * s
        local sway = math.sin(al.Phase) * math.rad(4) * mv
        local speaking = (now < al.SpeakUntil)

        -- Pelvis height = tepat tinggi kaki (1.48 + 1.52 + 0.12 = 3.12*s) agar telapak menyentuh terrain!
        local rootCF = CFrame.new(al.Pos.X, al.Pos.Y + 3.08 * s + bob, al.Pos.Z)
            * CFrame.Angles(0, al.Yaw, sway)

        al.Pelvis.CFrame = rootCF
        al.TorsoLow.CFrame = rootCF * CFrame.new(0, 0.72 * s, 0)
        local chestCF = rootCF * CFrame.new(0, 1.62 * s, -0.04 * s) * CFrame.Angles(math.rad(-6), 0, 0)
        al.TorsoUp.CFrame = chestCF
        al.ChestCore.CFrame = chestCF * CFrame.new(0, 0.05 * s, -0.42 * s)
        al.ChestCore.Color = speaking and rgb(140, 255, 130) or rgb(72, 255, 110)
        al.Spine.CFrame = chestCF * CFrame.new(0, 0.05 * s, 0.45 * s)
        al.Neck.CFrame = chestCF * CFrame.new(0, 0.78 * s, -0.04 * s) * CFrame.Angles(math.rad(-10), 0, 0)

        local headTilt = speaking and (math.sin(now * 16) * math.rad(8)) or (math.sin(now * 1.4) * math.rad(4))
        local headCF = chestCF
            * CFrame.new(0, 1.48 * s, -0.14 * s)
            * CFrame.Angles(math.rad(-8) + headTilt, al.HeadYaw, 0)
        al.Head.CFrame = headCF * CFrame.Angles(math.rad(14), 0, 0)
        al.Jaw.CFrame = headCF * CFrame.new(0, -0.52 * s, -0.26 * s) * CFrame.Angles(math.rad(175), 0, 0)
        al.Brow.CFrame = headCF * CFrame.new(0, 0.24 * s, -0.52 * s)
        al.EyeL.CFrame = headCF * CFrame.new(-0.34 * s, -0.04 * s, -0.62 * s) * CFrame.Angles(math.rad(-8), math.rad(18), math.rad(-20))
        al.EyeR.CFrame = headCF * CFrame.new(0.34 * s, -0.04 * s, -0.62 * s) * CFrame.Angles(math.rad(-8), math.rad(-18), math.rad(20))
        al.GlintL.CFrame = headCF * CFrame.new(-0.34 * s, 0.02 * s, -0.74 * s)
        al.GlintR.CFrame = headCF * CFrame.new(0.34 * s, 0.02 * s, -0.74 * s)

        -- Lengan mengayun berlawanan dengan kaki; sedikit terangkat saat berkomunikasi
        for _, arm in ipairs(al.Arms) do
            local phaseOff = (arm.side < 0) and math.pi or 0
            local swing = math.sin(al.Phase + phaseOff) * 0.42 * mv
            local speakLift = speaking and (0.35 + math.sin(now * 10 + arm.side) * 0.14) or 0
            local shCF = chestCF * CFrame.new(arm.side * 0.84 * s, 0.38 * s, 0)
            arm.sh.CFrame = shCF
            local uRot = shCF * CFrame.Angles(swing + speakLift, 0, arm.side * math.rad(-10))
            arm.up.CFrame = uRot * CFrame.new(0, -arm.uLen * 0.5, 0)
            local elbowCF = uRot * CFrame.new(0, -arm.uLen, 0)
            local lRot = elbowCF * CFrame.Angles(math.rad(22) + math.max(0, swing) * 0.4 + speakLift * 0.6, 0, arm.side * math.rad(6))
            arm.lo.CFrame = lRot * CFrame.new(0, -arm.lLen * 0.5, 0)
            arm.hd.CFrame = lRot * CFrame.new(0, -arm.lLen - 0.16 * s, -0.05 * s) * CFrame.Angles(math.rad(165), 0, 0)
        end

        -- Kaki melangkah lembut 2 segmen
        for _, leg in ipairs(al.Legs) do
            local phaseOff = (leg.side < 0) and 0 or math.pi
            local swing = math.sin(al.Phase + phaseOff) * 0.52 * mv
            local kneeBend = math.max(0, -math.cos(al.Phase + phaseOff)) * 0.55 * mv
            local hipCF = rootCF * CFrame.new(leg.side * 0.34 * s, -0.18 * s, 0)
            local thRot = hipCF * CFrame.Angles(swing, 0, 0)
            leg.th.CFrame = thRot * CFrame.new(0, -leg.tLen * 0.5, 0)
            local kneeCF = thRot * CFrame.new(0, -leg.tLen, 0)
            local shRot = kneeCF * CFrame.Angles(-kneeBend, 0, 0)
            leg.sh.CFrame = shRot * CFrame.new(0, -leg.sLen * 0.5, 0)
            leg.ft.CFrame = shRot * CFrame.new(0, -leg.sLen - 0.05 * s, -0.16 * s)
        end
    end

    local function stepAlien(al, dt, now, playerPos)
        if not al.Model or not al.Model.Parent then return end

        -- Cek komunikasi suara alien berkala / saat player mendekat
        if now >= al.NextChirp then
            playAlienChirp(al)
            al.NextChirp = now + rng:NextNumber(4.5, 9.5)
        elseif playerPos and (playerPos - al.Pos).Magnitude < 24 and now > al.SpeakUntil + 3.2 then
            playAlienChirp(al)
            al.NextChirp = now + rng:NextNumber(5.0, 9.0)
        end

        if al.State == "idle" then
            al.Timer = al.Timer - dt
            -- Saat diam, menoleh ke arah player (jika dekat) atau ke arah bangkai UFO di danau
            local lookTarget = (playerPos and (playerPos - al.Pos).Magnitude < 42) and playerPos or A.LakeCenter
            if lookTarget then
                local toL = Vector3.new(lookTarget.X - al.Pos.X, 0, lookTarget.Z - al.Pos.Z)
                if toL.Magnitude > 1 then
                    local want = math.atan2(-toL.X, -toL.Z)
                    local rel = (want - al.Yaw + math.pi) % TAU - math.pi
                    local clamped = math.clamp(rel, -0.75, 0.75)
                    al.HeadYaw = al.HeadYaw + (clamped - al.HeadYaw) * math.min(dt * 4, 1)
                end
            end
            if al.Timer <= 0 then
                local anchor = A.LakeCenter or al.Pos
                for _ = 1, 14 do
                    local ang = rng:NextNumber(0, TAU)
                    local dist = rng:NextNumber(14, 34)
                    local tx = al.Pos.X + math.cos(ang) * dist
                    local tz = al.Pos.Z + math.sin(ang) * dist
                    -- Tetap patroli di sekitar tepi danau (max 95 stud dari danau)
                    if (Vector3.new(tx, anchor.Y, tz) - anchor).Magnitude <= 95 then
                        local gy = groundAt(tx, tz, al.Pos.Y, false)
                        if gy and math.abs(gy - al.Pos.Y) < 12 then
                            al.Target = Vector3.new(tx, gy, tz)
                            al.State = "walk"
                            break
                        end
                    end
                end
                if al.State ~= "walk" then
                    al.Timer = rng:NextNumber(1.2, 2.8)
                end
            end
        else
            al.HeadYaw = al.HeadYaw * math.max(0, 1 - dt * 5)
            local to = Vector3.new(al.Target.X - al.Pos.X, 0, al.Target.Z - al.Pos.Z)
            if to.Magnitude < 1.5 then
                al.State = "idle"
                al.Timer = rng:NextNumber(2.0, 5.2)
            else
                local dir = to.Unit
                local want = math.atan2(-dir.X, -dir.Z)
                local diff = (want - al.Yaw + math.pi) % TAU - math.pi
                al.Yaw = al.Yaw + math.clamp(diff, -2.6 * dt, 2.6 * dt)
                if math.abs(diff) < 1.0 then
                    local fx, fz = -math.sin(al.Yaw), -math.cos(al.Yaw)
                    local nx = al.Pos.X + fx * al.Speed * dt
                    local nz = al.Pos.Z + fz * al.Speed * dt
                    if now - al.LastRay > 0.14 then
                        al.LastRay = now
                        local gy = groundAt(nx, nz, al.Pos.Y, false)
                        if gy and math.abs(gy - al.GroundY) < 8 then
                            al.GroundY = gy
                            al.Pos = Vector3.new(nx, al.Pos.Y, nz)
                        else
                            -- Tepi air atau jurang: berhenti & cari arah baru
                            al.State = "idle"
                            al.Timer = rng:NextNumber(1.0, 2.5)
                        end
                    else
                        al.Pos = Vector3.new(nx, al.Pos.Y, nz)
                    end
                end
            end
        end

        al.Pos = Vector3.new(al.Pos.X, al.Pos.Y + (al.GroundY - al.Pos.Y) * math.min(dt * 10, 1), al.Pos.Z)
        al.Mv = al.Mv + (((al.State == "walk") and 1 or 0) - al.Mv) * math.min(dt * 7, 1)
        al.Phase = al.Phase + dt * (al.Speed * 1.45) * (0.1 + 0.9 * al.Mv)
        poseAlien(al, now)
    end

    -- Bangun UFO Terbang 3D di Langit (piring terbang metalik 12-panel + cincin lampu plasma berputar + sinar traktor hijau + suara UFO!)
    local function buildFlyingUFO(scale, hasBeam, parentFolder, myToken)
        local s = scale or rng:NextNumber(0.95, 1.28)
        local m = Instance.new("Model")
        m.Name = "KurooFlyingUFO_3D"

        local C_HULL      = rgb(46, 54, 62)
        local C_HULL_TRIM = rgb(104, 118, 128)
        local C_DOME      = rgb(34, 124, 92)
        local C_PLASMA    = rgb(72, 255, 142)
        local C_BEAM      = rgb(88, 255, 132)

        local core = mkPart(m, "Part", "HullCore", Vector3.new(19.5 * s, 2.1 * s, 19.5 * s), C_HULL, Enum.Material.Metal)
        Instance.new("CylinderMesh", core)
        m.PrimaryPart = core

        local parts = {} -- { { p = BasePart, off = CFrame } }
        local function addChild(className, name, size, col, mat, off, shape, cyl)
            local p = mkPart(m, className, name, size, col, mat, nil, shape)
            if cyl then Instance.new("CylinderMesh", p) end
            table.insert(parts, { p = p, off = off })
            return p
        end

        addChild("Part", "UpperDeck", Vector3.new(13.5 * s, 1.9 * s, 13.5 * s), C_HULL_TRIM, Enum.Material.Metal, CFrame.new(0, 1.45 * s, 0), nil, true)
        addChild("Part", "LowerDeck", Vector3.new(12.2 * s, 1.5 * s, 12.2 * s), C_HULL, Enum.Material.Metal, CFrame.new(0, -1.35 * s, 0), nil, true)
        local dome = addChild("Part", "GlassDome", Vector3.new(8.2 * s, 4.2 * s, 8.2 * s), C_DOME, Enum.Material.Glass, CFrame.new(0, 2.75 * s, 0), "Ellipsoid", false)
        dome.Transparency = 0.25
        addChild("Part", "BottomThruster", Vector3.new(5.6 * s, 0.9 * s, 5.6 * s), C_PLASMA, Enum.Material.Neon, CFrame.new(0, -2.0 * s, 0), nil, true)

        -- 10 Panel bevel luar + 10 Lampu plasma berputar di cincin tepi
        local ringLights = {}
        for i = 1, 10 do
            local ang = ((i - 1) / 10) * TAU
            addChild("WedgePart", "OuterBevel" .. i, Vector3.new(6.4 * s, 1.65 * s, 3.6 * s), (i % 2 == 0) and C_HULL_TRIM or C_HULL, Enum.Material.Metal, CFrame.Angles(0, ang, 0) * CFrame.new(0, 0.2 * s, -10.5 * s))
            local lp = mkPart(m, "Part", "PlasmaLamp" .. i, Vector3.new(1.1 * s, 0.55 * s, 0.7 * s), C_PLASMA, Enum.Material.Neon)
            table.insert(ringLights, { p = lp, baseAng = ang })
        end

        -- Sinar Traktor Hijau Volumetrik (untuk sebagian UFO patroli di langit!)
        local beamParts = {}
        if hasBeam then
            local b1 = mkPart(m, "Part", "TractorBeamInner", Vector3.new(4.8 * s, 52 * s, 4.8 * s), C_BEAM, Enum.Material.Neon)
            Instance.new("CylinderMesh", b1)
            b1.Transparency = 0.72
            local b2 = mkPart(m, "Part", "TractorBeamOuter", Vector3.new(11.5 * s, 56 * s, 11.5 * s), C_PLASMA, Enum.Material.Neon)
            Instance.new("CylinderMesh", b2)
            b2.Transparency = 0.88
            beamParts = {
                { p = b1, off = CFrame.new(0, -28 * s, 0) },
                { p = b2, off = CFrame.new(0, -30 * s, 0) },
            }
        end

        local uLight = Instance.new("PointLight")
        uLight.Color, uLight.Brightness, uLight.Range = C_PLASMA, 1.8, 52 * s
        uLight.Parent = core

        m.Parent = parentFolder

        -- Suara dengung piring terbang 3D di langit
        local sfxEntry = attachLoopingSpatialSFX(core, "ufo_fly", 0.62, 48, 520, rng:NextNumber(0.88, 1.12), myToken)

        return {
            Model = m,
            Core = core,
            Scale = s,
            Parts = parts,
            RingLights = ringLights,
            BeamParts = beamParts,
            Sfx = sfxEntry,
            OrbitAngle = rng:NextNumber(0, TAU),
            OrbitRadiusX = rng:NextNumber(85, 360),
            OrbitRadiusZ = rng:NextNumber(85, 360),
            OrbitSpeed = (rng:NextNumber(0.11, 0.24)) * ((rng:NextInteger(0, 1) == 0) and 1 or -1),
            Altitude = rng:NextNumber(74, 152),
            BobAmp = rng:NextNumber(4.5, 11.5),
            BobFreq = rng:NextNumber(0.55, 1.05),
            SpinPhase = rng:NextNumber(0, TAU),
            PrevPos = nil,
        }
    end

    local function stepFlyingUFO(u, dt, now, anchor)
        if not u.Core or not u.Core.Parent then return end
        u.OrbitAngle = u.OrbitAngle + u.OrbitSpeed * dt
        u.SpinPhase = u.SpinPhase + dt * 2.4

        local x = anchor.X + math.cos(u.OrbitAngle) * u.OrbitRadiusX
        local z = anchor.Z + math.sin(u.OrbitAngle) * u.OrbitRadiusZ
        local y = anchor.Y + u.Altitude + math.sin(now * u.BobFreq + u.SpinPhase * 0.2) * u.BobAmp
        local pos = Vector3.new(x, y, z)

        local yaw = 0
        local bank = 0
        if u.PrevPos then
            local vel = pos - u.PrevPos
            if vel.Magnitude > 0.01 then
                yaw = math.atan2(-vel.X, -vel.Z)
                bank = (u.OrbitSpeed > 0) and math.rad(11) or math.rad(-11)
            end
        end
        u.PrevPos = pos

        local cf = CFrame.new(pos) * CFrame.Angles(math.rad(-4), yaw, bank)
        u.Core.CFrame = cf
        for _, item in ipairs(u.Parts) do
            item.p.CFrame = cf * item.off
        end
        local s = u.Scale
        for _, rl in ipairs(u.RingLights) do
            local ang = rl.baseAng + u.SpinPhase
            rl.p.CFrame = cf * CFrame.Angles(0, ang, 0) * CFrame.new(0, -0.05 * s, -11.4 * s)
        end
        for idx, bp in ipairs(u.BeamParts) do
            bp.p.CFrame = CFrame.new(pos) * bp.off
            local pulse = 0.5 + 0.5 * math.sin(now * 3.5 + u.SpinPhase)
            bp.p.Transparency = (idx == 1) and (0.66 + 0.14 * pulse) or (0.84 + 0.09 * pulse)
        end

        -- Modulasi Doppler lembut pada suara UFO terbang
        if u.Sfx and u.Sfx.snd and u.Sfx.snd.Parent then
            u.Sfx.snd.PlaybackSpeed = u.Sfx.baseSpeed + math.sin(now * 1.9 + u.OrbitAngle) * 0.14
        end
    end

    function A.Stop()
        A.Token = A.Token + 1
        if A.Conn then A.Conn:Disconnect(); A.Conn = nil end
        for _, entry in ipairs(A.Sounds) do
            if entry.snd then
                pcall(function() entry.snd:Stop(); entry.snd:Destroy() end)
            end
        end
        A.Sounds = {}
        if A.Folder then pcall(function() A.Folder:Destroy() end); A.Folder = nil end
        A.CrashModel = nil
        A.CrashBlinkers = {}
        A.Aliens = {}
        A.FlyingUFOs = {}
        A.SporePart = nil
        A.LakeCenter = nil
    end

    function A.Start()
        A.Stop()
        local myToken = A.Token
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not root then return end

        A.Folder = Instance.new("Folder")
        A.Folder.Name = "KurooAlienInvasion"
        A.Folder.Parent = workspace

        local pPos = root.Position
        A.UseTerrainOnly, A.TerrainInst = detectTerrainGround(pPos)

        -- Partikel spora/debu hijau radioaktif lembut melayang di sekitar player
        local sp = mkPart(A.Folder, "Part", "RadioactiveSporeEmitter", Vector3.new(95, 18, 95), rgb(64, 255, 100), Enum.Material.SmoothPlastic, CFrame.new(pPos + Vector3.new(0, 14, 0)))
        sp.Transparency = 1
        local pe = Instance.new("ParticleEmitter")
        pe.Texture = "rbxassetid://243660364"
        pe.Color = ColorSequence.new(rgb(112, 255, 134), rgb(44, 212, 82))
        pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(0.5, 0.52), NumberSequenceKeypoint.new(1, 0.08) })
        pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.25, 0.35), NumberSequenceKeypoint.new(1, 1) })
        pe.LightEmission = 0.9
        pe.Speed = NumberRange.new(1.5, 4.2)
        pe.Lifetime = NumberRange.new(3.5, 6.2)
        pe.Rate = isMobile and 26 or 52
        pe.SpreadAngle = Vector2.new(180, 180)
        pe.Parent = sp
        A.SporePart = sp

        task.spawn(function()
            -- Verifikasi suara alien di background agar TIDAK menahan spawn UFO & 3 Alien!
            task.spawn(function() resolveAlienVoiceId(myToken) end)

            -- 1. Temukan danau PALING DEKAT & jatuhkan UFO 3D di dalam air radioaktif!
            local lakePos, isDry = findNearestLakeCenter(pPos)
            if A.Token ~= myToken or not A.Folder or not A.Folder.Parent then return end
            A.LakeCenter = lakePos
            A.CrashModel = buildCrashedUFO(lakePos, isDry, A.Folder, myToken)

            -- 2. Spawn 3 Alien 3D berjalan di tepi danau (strict Terrain, langsung muncul!)
            local alienSpots = {}
            local shoreRadii = { { 16, 40 }, { 30, 68 }, { 48, 110 } }
            for _, sr in ipairs(shoreRadii) do
                if #alienSpots >= 3 then break end
                for _ = 1, 36 do
                    if #alienSpots >= 3 then break end
                    local ang = rng:NextNumber(0, TAU)
                    local dist = rng:NextNumber(sr[1], sr[2])
                    local ax = lakePos.X + math.cos(ang) * dist
                    local az = lakePos.Z + math.sin(ang) * dist
                    local gy = groundAt(ax, az, lakePos.Y, true)
                    if gy and math.abs(gy - lakePos.Y) < 42 then
                        local cand = Vector3.new(ax, gy, az)
                        local okD = true
                        for _, ep in ipairs(alienSpots) do
                            if (ep - cand).Magnitude < 10 then okD = false; break end
                        end
                        if okD then
                            table.insert(alienSpots, cand)
                        end
                    end
                end
            end
            -- Fallback tambahan di sekitar player jika danau sangat luas
            while #alienSpots < 3 do
                local found = false
                for _ = 1, 20 do
                    local ang = rng:NextNumber(0, TAU)
                    local dist = rng:NextNumber(14, 42)
                    local ax = pPos.X + math.cos(ang) * dist
                    local az = pPos.Z + math.sin(ang) * dist
                    local gy = groundAt(ax, az, pPos.Y, false)
                    if gy then
                        table.insert(alienSpots, Vector3.new(ax, gy, az))
                        found = true
                        break
                    end
                end
                if not found then break end
            end

            for _, aPos in ipairs(alienSpots) do
                if A.Token ~= myToken or not A.Folder or not A.Folder.Parent then return end
                local al = buildAlien(rng:NextNumber(0.96, 1.12))
                al.Pos = aPos
                al.GroundY = aPos.Y
                local dx, dz = lakePos.X - aPos.X, lakePos.Z - aPos.Z
                al.Yaw = math.atan2(-dx, -dz)
                al.Model.Parent = A.Folder
                poseAlien(al, os.clock())
                A.Aliens[#A.Aliens + 1] = al
            end

            -- 3. Spawn beberapa UFO Terbang 3D di langit (langsung kelihatan di atas danau & pohon + suara UFO!)
            local ufoCount = isMobile and 3 or 5
            for i = 1, ufoCount do
                if A.Token ~= myToken or not A.Folder or not A.Folder.Parent then return end
                local hasBeam = (i <= 2)
                local ufo = buildFlyingUFO(rng:NextNumber(1.0, 1.32), hasBeam, A.Folder, myToken)
                ufo.OrbitAngle = ((i - 1) / ufoCount) * TAU + rng:NextNumber(-0.25, 0.25)
                ufo.OrbitRadiusX = 52 + (i - 1) * 48 + rng:NextNumber(-10, 16)
                ufo.OrbitRadiusZ = 58 + (i - 1) * 44 + rng:NextNumber(-10, 16)
                ufo.Altitude = 46 + (i - 1) * 14 + rng:NextNumber(-4, 6)
                stepFlyingUFO(ufo, 0.016, os.clock(), lakePos)
                A.FlyingUFOs[#A.FlyingUFOs + 1] = ufo
            end

            local distM = math.floor((lakePos - pPos).Magnitude)
            notify("Alien Invasion", string.format("UFO jatuh di danau (%d stud) + %d Alien + %d UFO langit!", distM, #A.Aliens, #A.FlyingUFOs), 3)
        end)

        -- Loop animasi Heartbeat (3 Alien berjalan + UFO terbang + lampu rusak berkedip + sync volume)
        local volTick = 0
        A.Conn = RunService.Heartbeat:Connect(function(dt)
            if A.Token ~= myToken or not A.Folder or not A.Folder.Parent then
                A.Stop()
                return
            end
            dt = math.min(dt, 0.08)
            local now = os.clock()
            local r = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local curPos = r and r.Position or A.LakeCenter

            if A.SporePart and A.SporePart.Parent and curPos then
                A.SporePart.CFrame = CFrame.new(curPos.X, curPos.Y + 14, curPos.Z)
            end

            -- Kedipan lampu rusak di UFO yang jatuh
            for idx, lamp in ipairs(A.CrashBlinkers) do
                if lamp and lamp.Parent then
                    local on = (math.sin(now * (7.5 + idx * 2.3)) > -0.15)
                    lamp.Material = on and Enum.Material.Neon or Enum.Material.Metal
                    lamp.Color = on and rgb(76, 255, 114) or rgb(24, 34, 28)
                end
            end

            for _, al in ipairs(A.Aliens) do
                stepAlien(al, dt, now, curPos)
            end

            local skyAnchor = A.LakeCenter or curPos
            if skyAnchor then
                for _, ufo in ipairs(A.FlyingUFOs) do
                    stepFlyingUFO(ufo, dt, now, skyAnchor)
                end
            end

            -- Sinkronkan volume suara 3D dengan slider Volume & toggle Suara Musim
            volTick = volTick + dt
            if volTick >= 0.35 then
                volTick = 0
                local sc = getVolScale()
                for _, entry in ipairs(A.Sounds) do
                    if entry.snd and entry.snd.Parent then
                        entry.snd.Volume = entry.baseVol * sc
                    end
                end
            end
        end)
    end

    return A
end)()
Season._StopAlien = AlienInvasionSys.Stop

-- ===== JURASSIC ERA: 1 T-REX RAKSASA SEBESAR GODZILLA (KEJAR & MAKAN <= 10 STUD) + PTERODACTYL + FLORA PURBA =====
local JurassicSys = (function()
    local J = {
        Folder = nil,
        Conn = nil,
        Token = 0,
        UseTerrainOnly = false,
        TerrainInst = nil,
        TRex = nil,
        SmallDinos = {},
        Crocs = {},
        Pterodactyls = {},
        PollenPart = nil,
        CameraShake = 0,
    }
    local rng = Random.new()
    local TAU = math.pi * 2
    local SMOKE_TEX = "rbxasset://textures/particles/smoke_main.dds"
    local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

    local function mkPart(parent, className, name, size, color, mat, cf, shape)
        local p = Instance.new(className or "Part")
        p.Name, p.Size, p.Color = name, size, color
        p.Material = mat or Enum.Material.Slate
        if shape and p:IsA("Part") then
            if shape == "Ellipsoid" then
                local sm = Instance.new("SpecialMesh")
                sm.MeshType = Enum.MeshType.Sphere
                sm.Parent = p
            else
                p.Shape = shape
            end
        end
        p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = true, false, false, false, true
        p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
        if cf then p.CFrame = cf end
        p.Parent = parent
        return p
    end

    local function getVolScale()
        local v = SeasonAudio.GetVolume and SeasonAudio.GetVolume() or 0.45
        return math.clamp(v / 0.45, 0, 2.2)
    end

    -- SFX 3D Spasial Purba (100% Public Roblox Core + DSP agar pasti bunyi keras & realistis di semua game!)
    local function playDinoSFX(hostPart, kind, baseVol, maxDist)
        if not hostPart or not hostPart.Parent then return end
        local vol = (baseVol or 0.85) * getVolScale()
        if vol <= 0.01 then return end

        local snd = Instance.new("Sound")
        snd.Name = "KurooJurassicSFX_" .. kind
        snd.Volume = vol
        snd.RollOffMode = Enum.RollOffMode.InverseTapered
        snd.RollOffMinDistance = (kind == "roar" or kind == "stomp") and 38 or 22
        snd.RollOffMaxDistance = maxDist or 420

        if kind == "roar" then
            -- Auman T-Rex menggelegar dalam + echo lembah purba
            snd.SoundId = "rbxassetid://12222084"
            snd.PlaybackSpeed = rng:NextNumber(0.30, 0.38)
            pcall(function()
                local ds = Instance.new("DistortionSoundEffect")
                ds.Level = 0.46
                ds.Parent = snd
                local ps = Instance.new("PitchShiftSoundEffect")
                ps.Octave = 0.72
                ps.Parent = snd
                local ec = Instance.new("EchoSoundEffect")
                ec.Delay, ec.Feedback, ec.WetLevel = 0.28, 0.38, -5
                ec.Parent = snd
            end)
        elseif kind == "stomp" then
            -- Hentakan kaki T-Rex raksasa menggetarkan tanah
            snd.SoundId = "rbxassetid://12222084"
            snd.PlaybackSpeed = rng:NextNumber(0.24, 0.30)
            pcall(function()
                local eq = Instance.new("EqualizerSoundEffect")
                eq.LowGain, eq.MidGain, eq.HighGain = 10, -8, -20
                eq.Parent = snd
            end)
        elseif kind == "chomp" then
            -- Gigitan rahang T-Rex keras!
            snd.SoundId = "rbxassetid://12222058"
            snd.PlaybackSpeed = 0.44
            pcall(function()
                local ds = Instance.new("DistortionSoundEffect")
                ds.Level = 0.52
                ds.Parent = snd
            end)
        elseif kind == "screech" then
            -- Pekikan Pterodactyl melengking di langit
            snd.SoundId = "rbxassetid://12222058"
            snd.PlaybackSpeed = rng:NextNumber(1.65, 2.05)
            pcall(function()
                local ps = Instance.new("PitchShiftSoundEffect")
                ps.Octave = 1.45
                ps.Parent = snd
                local ec = Instance.new("EchoSoundEffect")
                ec.Delay, ec.Feedback, ec.WetLevel = 0.22, 0.35, -4
                ec.Parent = snd
            end)
        elseif kind == "raptor" then
            -- Gonggongan / cicitan cepat Raptor & Dino kecil
            snd.SoundId = "rbxassetid://12222058"
            snd.PlaybackSpeed = rng:NextNumber(1.35, 1.85)
            pcall(function()
                local fl = Instance.new("FlangerSoundEffect")
                fl.Rate, fl.Mix, fl.Depth = 5.5, 0.72, 0.8
                fl.Parent = snd
                local ps = Instance.new("PitchShiftSoundEffect")
                ps.Octave = rng:NextNumber(1.15, 1.45)
                ps.Parent = snd
            end)
        elseif kind == "croc" then
            -- Geraman rendah buaya purba di danau
            snd.SoundId = "rbxassetid://12222084"
            snd.PlaybackSpeed = rng:NextNumber(0.42, 0.54)
            pcall(function()
                local ds = Instance.new("DistortionSoundEffect")
                ds.Level = 0.35
                ds.Parent = snd
            end)
        end

        snd.Parent = hostPart
        pcall(function() snd:Play() end)
        task.delay(3.8, function()
            if snd and snd.Parent then pcall(function() snd:Stop(); snd:Destroy() end) end
        end)
    end

    -- Semburan debu hentakan kaki T-Rex realistis (smoke_main.dds)
    local function spawnStompDust(worldPos, scale)
        if not J.Folder or not J.Folder.Parent then return end
        local holder = mkPart(J.Folder, "Part", "TRexStompDust", Vector3.new(4 * scale, 0.8, 4 * scale), rgb(96, 86, 68), Enum.Material.SmoothPlastic, CFrame.new(worldPos + Vector3.new(0, 0.5, 0)))
        holder.Transparency = 1
        local pe = Instance.new("ParticleEmitter")
        pe.Texture = SMOKE_TEX
        pe.Color = ColorSequence.new(rgb(112, 98, 76), rgb(64, 58, 46))
        pe.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 2.2 * scale),
            NumberSequenceKeypoint.new(0.45, 5.2 * scale),
            NumberSequenceKeypoint.new(1, 8.0 * scale),
        })
        pe.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.45),
            NumberSequenceKeypoint.new(0.65, 0.72),
            NumberSequenceKeypoint.new(1, 1),
        })
        pe.Speed = NumberRange.new(8, 18)
        pe.Drag = 2.6
        pe.Acceleration = Vector3.new(0, 2.2, 0)
        pe.SpreadAngle = Vector2.new(75, 75)
        pe.Rotation = NumberRange.new(0, 360)
        pe.RotSpeed = NumberRange.new(-35, 35)
        pe.Lifetime = NumberRange.new(1.1, 1.9)
        pe.LightInfluence = 0.9
        pe.Rate = 0
        pe.Parent = holder
        pe:Emit(isMobile and 8 or 16)
        task.delay(2.2, function()
            if holder and holder.Parent then pcall(function() holder:Destroy() end) end
        end)
    end

    local function getExcludeList()
        local list = {}
        if J.Folder then list[#list + 1] = J.Folder end
        if LocalPlayer.Character then list[#list + 1] = LocalPlayer.Character end
        if weatherPart then list[#list + 1] = weatherPart end
        if Snow3D.folder then list[#list + 1] = Snow3D.folder end
        if iceWalkPart then list[#list + 1] = iceWalkPart end
        return list
    end

    local function groundAt(x, z, refY, allowHigh)
        local hit = findGroundHitSmart(x, z, refY, getExcludeList(), allowHigh == true, 0.50, J.UseTerrainOnly, J.TerrainInst)
        return hit and hit.Position.Y or nil
    end

    -- Pakis & Palem Purba Raksasa (100% menyambung tanpa celah melayang + 2 lapis daun rimbun + batu lumut pangkal!)
    local function buildPrehistoricFern(pos, yaw, scale, parentFolder)
        local s = scale or rng:NextNumber(1.0, 1.65)
        local m = Instance.new("Model")
        m.Name = "KurooJurassicFern"
        local rootCF = CFrame.new(pos.X, pos.Y, pos.Z) * CFrame.Angles(0, yaw, 0)

        local C_TRUNK      = rgb(64, 48, 32)
        local C_CROWN      = rgb(46, 38, 26)
        local C_FROND_DARK = rgb(26, 62, 28)
        local C_FROND_MID  = rgb(40, 84, 34)
        local C_FROND_TIP  = rgb(58, 104, 42)
        local C_MOSS_ROCK  = rgb(68, 76, 58)

        -- Batang tertanam -0.6*s ke terrain agar tidak pernah melayang di lereng
        local trunk = mkPart(m, "Part", "CycadTrunk", Vector3.new(1.35 * s, 3.8 * s, 1.35 * s), C_TRUNK, Enum.Material.Wood, rootCF * CFrame.new(0, 1.3 * s, 0))
        Instance.new("CylinderMesh", trunk)
        local crown = mkPart(m, "Part", "Crown", Vector3.new(1.85 * s, 1.05 * s, 1.85 * s), C_CROWN, Enum.Material.Cobblestone, rootCF * CFrame.new(0, 3.0 * s, 0))
        Instance.new("CylinderMesh", crown)
        -- Batu lumut di pangkal batang
        mkPart(m, "WedgePart", "MossRock", Vector3.new(2.2 * s, 1.1 * s, 2.0 * s), C_MOSS_ROCK, Enum.Material.Cobblestone, rootCF * CFrame.new(0.85 * s, 0.35 * s, 0.5 * s) * CFrame.Angles(0, 0.8, 0))

        -- 2 Lapisan pelepah daun rapat (ujung daun berengsel tepat di ujung pangkal daun -> 0 celah melayang!)
        local layers = {
            { y = 2.85, pitch = 14, drop = -26, count = 7, len = 5.6, w = 1.45, off = 0.0 },
            { y = 3.25, pitch = 34, drop = -34, count = 6, len = 4.4, w = 1.20, off = 0.48 },
        }
        for li, lay in ipairs(layers) do
            for i = 1, lay.count do
                local ang = ((i - 1) / lay.count) * TAU + lay.off + rng:NextNumber(-0.12, 0.12)
                local fLen = lay.len * s * rng:NextNumber(0.92, 1.08)
                local inLen = fLen * 0.58
                local tipLen = fLen * 0.52
                local col = (li == 2) and C_FROND_TIP or ((i % 2 == 0) and C_FROND_MID or C_FROND_DARK)

                local basePivot = rootCF * CFrame.new(0, lay.y * s, 0) * CFrame.Angles(0, ang, 0) * CFrame.Angles(math.rad(lay.pitch), 0, 0)
                local innerCF = basePivot * CFrame.new(0, 0, -inLen * 0.5)
                mkPart(m, "WedgePart", "FrondIn", Vector3.new(lay.w * s, 0.28 * s, inLen), col, Enum.Material.Grass, innerCF)

                -- Engsel tepat di ujung FrondIn (-inLen * 0.94), lalu tekuk turun & geser maju setengah panjang tip!
                local hingeCF = basePivot * CFrame.new(0, 0, -inLen * 0.94) * CFrame.Angles(math.rad(lay.drop), 0, 0)
                local tipCF = hingeCF * CFrame.new(0, 0, -tipLen * 0.48)
                mkPart(m, "WedgePart", "FrondTip", Vector3.new(lay.w * 0.72 * s, 0.20 * s, tipLen), C_FROND_TIP, Enum.Material.Grass, tipCF)
            end
        end
        m.Parent = parentFolder
        return m
    end

    -- =========================================================================
    -- 1 T-REX RAKSASA SEBESAR GODZILLA (~45-50 STUD TINGGI, ~110 STUD PANJANG!)
    -- 100% Prosedural Faceted Anatomy: Rahang berengsel + 18 Gigi Tajam + Lidah
    -- + Mata Amber Slit + Lapisan Sisik/Stripe + Kaki 3-Segmen Cakar + 7-Segmen Ekor
    -- =========================================================================
    local function buildColossalTRex(scale)
        local s = scale or 3.6 -- Sebesar Godzilla (~45-50 stud tinggi kepala!)
        local m = Instance.new("Model")
        m.Name = "KurooJurassic_TRex"

        -- Palet Sisik Reptil Predator Realistis (Matte Slate/Cobblestone/Sand, anti-plastik!)
        local C_DORSAL = rgb(52, 46, 34)   -- Punggung zaitun-gelap berlapis sisik
        local C_STRIPE = rgb(30, 26, 20)   -- Loreng harimau purba gelap
        local C_FLANK  = rgb(86, 74, 52)   -- Sisi tubuh cokelat-lumut hangat
        local C_BELLY  = rgb(136, 122, 92) -- Perut pucat oker berpasir
        local C_SCUTE  = rgb(40, 36, 28)   -- Duri osteoderm tulang punggung
        local C_GUM    = rgb(116, 44, 46)  -- Gusi & lidah merah gelap
        local C_TOOTH  = rgb(232, 224, 198)-- Taring gading tajam
        local C_CLAW   = rgb(24, 21, 19)   -- Cakar obsidian melengkung
        local C_EYE    = rgb(242, 168, 26) -- Iris emas predator menyala lembut
        local C_PUPIL  = rgb(10, 10, 12)   -- Pupil celah vertikal hitam

        local MAT_ARM = Enum.Material.Cobblestone
        local MAT_SC  = Enum.Material.Slate
        local MAT_BEL = Enum.Material.Sand

        local bodyParts = {}
        local neckLowParts, neckUpParts = {}, {}
        local headParts, jawParts = {}, {}

        local function addPart(list, cls, name, size, col, mat, off, shape)
            local p = mkPart(m, cls, name, size, col, mat, nil, shape)
            table.insert(list, { p = p, off = off })
            return p
        end

        -- 1. TORSO, PELVIS, PUNGGUNG BERLORENG, PERUT, & TULANG OSTEODERM
        local pelvis = addPart(bodyParts, "Part", "Pelvis", Vector3.new(3.8 * s, 3.4 * s, 4.4 * s), C_FLANK, MAT_SC, CFrame.new(0, 0, 0.2 * s))
        m.PrimaryPart = pelvis
        addPart(bodyParts, "WedgePart", "PelvisSlope", Vector3.new(3.3 * s, 1.5 * s, 3.6 * s), C_DORSAL, MAT_ARM, CFrame.new(0, 2.1 * s, 0.9 * s) * CFrame.Angles(0, math.rad(180), 0))
        addPart(bodyParts, "Part", "Ribcage", Vector3.new(4.1 * s, 3.9 * s, 5.4 * s), C_FLANK, MAT_SC, CFrame.new(0, 0.65 * s, -3.4 * s) * CFrame.Angles(math.rad(-6), 0, 0))
        addPart(bodyParts, "WedgePart", "DorsalArch", Vector3.new(3.6 * s, 1.7 * s, 5.2 * s), C_DORSAL, MAT_ARM, CFrame.new(0, 2.75 * s, -3.1 * s))
        addPart(bodyParts, "Part", "ChestCore", Vector3.new(3.5 * s, 3.4 * s, 3.0 * s), C_FLANK, MAT_SC, CFrame.new(0, 1.15 * s, -5.8 * s) * CFrame.Angles(math.rad(-14), 0, 0))
        addPart(bodyParts, "WedgePart", "ChestKeel", Vector3.new(2.8 * s, 1.9 * s, 3.2 * s), C_BELLY, MAT_BEL, CFrame.new(0, -0.8 * s, -5.6 * s) * CFrame.Angles(math.rad(165), 0, 0))
        addPart(bodyParts, "WedgePart", "BellyGastralia", Vector3.new(3.1 * s, 1.5 * s, 5.4 * s), C_BELLY, MAT_BEL, CFrame.new(0, -1.55 * s, -2.5 * s) * CFrame.Angles(math.rad(180), 0, 0))

        -- Loreng predator gelap di punggung & sisi + 7 tonjolan tulang osteoderm punggung
        for i = 0, 4 do
            local lz = 1.2 * s - i * 1.55 * s
            addPart(bodyParts, "Part", "BackStripe" .. i, Vector3.new(4.22 * s, 1.65 * s, 0.55 * s), C_STRIPE, MAT_SC, CFrame.new(0, 1.45 * s + i * 0.14 * s, lz))
        end
        for i = 0, 6 do
            local sz = 2.0 * s - i * 1.35 * s
            addPart(bodyParts, "WedgePart", "Osteoderm" .. i, Vector3.new(0.45 * s, 0.62 * s, 0.95 * s), C_SCUTE, MAT_ARM, CFrame.new(0, 2.65 * s + math.sin(i * 0.45) * 0.55 * s, sz) * CFrame.Angles(0, math.rad(180), 0))
        end

        -- 2. LENGAN KECIL BEROTOT KHAS T-REX (2 JARI BERCAKAR)
        local arms = {}
        for _, side in ipairs({ -1, 1 }) do
            local tag = (side < 0) and "L" or "R"
            local up = mkPart(m, "Part", "ArmUp" .. tag, Vector3.new(0.65 * s, 1.55 * s, 0.72 * s), C_DORSAL, MAT_SC)
            local lo = mkPart(m, "Part", "ArmLo" .. tag, Vector3.new(0.50 * s, 1.25 * s, 0.55 * s), C_FLANK, MAT_SC)
            local cl1 = mkPart(m, "WedgePart", "ArmClawA" .. tag, Vector3.new(0.18 * s, 0.24 * s, 0.65 * s), C_CLAW, Enum.Material.Marble)
            local cl2 = mkPart(m, "WedgePart", "ArmClawB" .. tag, Vector3.new(0.18 * s, 0.24 * s, 0.65 * s), C_CLAW, Enum.Material.Marble)
            arms[#arms + 1] = { side = side, up = up, lo = lo, cl1 = cl1, cl2 = cl2 }
        end

        -- 3. LEHER S-CURVE BEROTOT 2 SEGMEN + TRANSISI KERAH OTOT HALUS (BISA MENUNDUK SAAT MENYERANG/MEMAKAN!)
        addPart(neckLowParts, "Part", "NeckLowCore", Vector3.new(2.85 * s, 2.75 * s, 3.4 * s), C_FLANK, MAT_SC, CFrame.new(0, 0.35 * s, -1.2 * s))
        addPart(neckLowParts, "WedgePart", "NeckLowCrest", Vector3.new(2.25 * s, 1.25 * s, 3.4 * s), C_DORSAL, MAT_ARM, CFrame.new(0, 1.85 * s, -1.15 * s))
        addPart(neckLowParts, "WedgePart", "NeckDewlap", Vector3.new(1.95 * s, 1.25 * s, 3.2 * s), C_BELLY, MAT_BEL, CFrame.new(0, -1.05 * s, -1.2 * s) * CFrame.Angles(0, 0, math.rad(180)))
        addPart(neckLowParts, "Part", "NeckStripe1", Vector3.new(2.94 * s, 1.25 * s, 0.52 * s), C_STRIPE, MAT_SC, CFrame.new(0, 0.8 * s, -1.3 * s))

        addPart(neckUpParts, "Part", "NeckUpCore", Vector3.new(2.55 * s, 2.45 * s, 3.15 * s), C_FLANK, MAT_SC, CFrame.new(0, 0.32 * s, -1.15 * s))
        addPart(neckUpParts, "WedgePart", "NeckUpCrest", Vector3.new(2.05 * s, 1.1 * s, 3.05 * s), C_DORSAL, MAT_ARM, CFrame.new(0, 1.62 * s, -1.1 * s))
        addPart(neckUpParts, "WedgePart", "ThroatSlope", Vector3.new(1.75 * s, 0.95 * s, 2.8 * s), C_BELLY, MAT_BEL, CFrame.new(0, -0.95 * s, -1.15 * s) * CFrame.Angles(0, 0, math.rad(180)))
        addPart(neckUpParts, "Part", "NeckStripe2", Vector3.new(2.64 * s, 1.12 * s, 0.48 * s), C_STRIPE, MAT_SC, CFrame.new(0, 0.68 * s, -1.1 * s))

        -- 4. KEPALA TYRANT SKULL SCULPTED (0 OVERBITE/UNDERBITE BUG, GUSI TERSEMBUNYI DI DALAM, RAHANG RAPAT & HALUS!)
        local skullAnchor = addPart(headParts, "Part", "SkullCranium", Vector3.new(2.82 * s, 2.25 * s, 2.75 * s), C_DORSAL, MAT_ARM, CFrame.new(0, 0.72 * s, -1.05 * s))
        addPart(headParts, "WedgePart", "SkullCrown", Vector3.new(2.52 * s, 1.05 * s, 2.75 * s), C_STRIPE, MAT_ARM, CFrame.new(0, 2.02 * s, -1.25 * s))
        addPart(headParts, "Part", "UpperSnout", Vector3.new(2.18 * s, 1.78 * s, 2.95 * s), C_FLANK, MAT_SC, CFrame.new(0, 0.48 * s, -3.45 * s))
        addPart(headParts, "WedgePart", "SnoutBridge", Vector3.new(1.92 * s, 1.02 * s, 3.15 * s), C_DORSAL, MAT_ARM, CFrame.new(0, 1.56 * s, -3.45 * s))
        -- Ujung moncong menyatu rata tinggi dengan UpperSnout (0 tangga kotak!)
        addPart(headParts, "WedgePart", "SnoutTip", Vector3.new(1.96 * s, 1.76 * s, 1.28 * s), C_FLANK, MAT_SC, CFrame.new(0, 0.47 * s, -5.52 * s))
        addPart(headParts, "WedgePart", "SnoutCap", Vector3.new(1.62 * s, 0.62 * s, 1.15 * s), C_DORSAL, MAT_ARM, CFrame.new(0, 1.38 * s, -5.32 * s))
        -- Bibir atas gelap + langit-langit gusi merah TERSEMBUNYI DI DALAM (hanya kelihatan saat mulut terbuka!)
        addPart(headParts, "Part", "UpperLipTrim", Vector3.new(2.22 * s, 0.34 * s, 4.15 * s), C_DORSAL, MAT_ARM, CFrame.new(0, -0.32 * s, -3.65 * s))
        addPart(headParts, "Part", "UpperPalate", Vector3.new(1.42 * s, 0.24 * s, 3.65 * s), C_GUM, Enum.Material.SmoothPlastic, CFrame.new(0, -0.34 * s, -3.45 * s))

        -- Alis bertanduk (Supraorbital Brow Crests), otot pipi rahang, mata amber tajam + pupil celah vertikal, lubang hidung
        for _, side in ipairs({ -1, 1 }) do
            local tag = (side < 0) and "L" or "R"
            addPart(headParts, "WedgePart", "BrowHorn" .. tag, Vector3.new(0.68 * s, 0.62 * s, 1.65 * s), C_STRIPE, MAT_ARM, CFrame.new(side * 1.16 * s, 1.72 * s, -1.82 * s) * CFrame.Angles(0, 0, side * math.rad(-20)))
            addPart(headParts, "WedgePart", "NasalRidge" .. tag, Vector3.new(0.42 * s, 0.42 * s, 2.35 * s), C_STRIPE, MAT_ARM, CFrame.new(side * 0.64 * s, 1.44 * s, -3.75 * s))
            addPart(headParts, "Part", "JugalCheek" .. tag, Vector3.new(0.58 * s, 1.18 * s, 1.95 * s), C_FLANK, MAT_SC, CFrame.new(side * 1.30 * s, -0.02 * s, -1.35 * s))
            addPart(headParts, "WedgePart", "JawMuscle" .. tag, Vector3.new(0.45 * s, 1.15 * s, 1.45 * s), C_DORSAL, MAT_SC, CFrame.new(side * 1.12 * s, -0.35 * s, -1.45 * s) * CFrame.Angles(0, math.rad(180), 0))
            addPart(headParts, "Part", "EyeSocket" .. tag, Vector3.new(0.32 * s, 0.68 * s, 0.78 * s), C_STRIPE, MAT_SC, CFrame.new(side * 1.30 * s, 0.96 * s, -1.92 * s))
            addPart(headParts, "Part", "EyeIris" .. tag, Vector3.new(0.24 * s, 0.50 * s, 0.52 * s), C_EYE, Enum.Material.Glass, CFrame.new(side * 1.38 * s, 0.96 * s, -1.98 * s), "Ellipsoid")
            addPart(headParts, "Part", "EyePupil" .. tag, Vector3.new(0.26 * s, 0.42 * s, 0.14 * s), C_PUPIL, Enum.Material.SmoothPlastic, CFrame.new(side * 1.41 * s, 0.96 * s, -2.00 * s))
            addPart(headParts, "Part", "Nostril" .. tag, Vector3.new(0.18 * s, 0.28 * s, 0.42 * s), C_STRIPE, MAT_SC, CFrame.new(side * 0.88 * s, 0.86 * s, -5.08 * s))

            -- 5 Gigi Taring Atas per sisi (rapi di sepanjang bibir atas, mengarah ke bawah!)
            for ti = 1, 5 do
                local tz = -1.95 * s - (ti - 1) * 0.80 * s
                local tLen = (ti == 2 or ti == 3) and (0.64 * s) or (0.48 * s)
                addPart(headParts, "WedgePart", "UpTooth" .. tag .. ti, Vector3.new(0.18 * s, tLen, 0.24 * s), C_TOOTH, Enum.Material.Marble, CFrame.new(side * (0.90 - ti * 0.03) * s, -0.62 * s, tz) * CFrame.Angles(0, 0, math.rad(180)))
            end
        end

        -- Rahang Bawah Berengsel RAPI (tutup rapat tepat di bawah moncong, dagu meruncing halus ke atas, 0 tonjolan aneh!)
        addPart(jawParts, "Part", "JawRear", Vector3.new(2.08 * s, 0.92 * s, 2.05 * s), C_FLANK, MAT_SC, CFrame.new(0, -0.34 * s, -0.95 * s))
        addPart(jawParts, "Part", "JawFront", Vector3.new(1.66 * s, 0.78 * s, 2.45 * s), C_BELLY, MAT_BEL, CFrame.new(0, -0.36 * s, -2.95 * s))
        -- Dagu meruncing ke depan-atas dengan Angles(0, 0, rad(180)): sisi atas rata sejajar mulut, sisi belakang menempel rapat JawFront!
        addPart(jawParts, "WedgePart", "JawChin", Vector3.new(1.56 * s, 0.74 * s, 1.05 * s), C_BELLY, MAT_BEL, CFrame.new(0, -0.36 * s, -4.65 * s) * CFrame.Angles(0, 0, math.rad(180)))
        addPart(jawParts, "Part", "LowerGum", Vector3.new(1.28 * s, 0.22 * s, 3.45 * s), C_GUM, Enum.Material.SmoothPlastic, CFrame.new(0, 0.04 * s, -2.75 * s))
        addPart(jawParts, "WedgePart", "Tongue", Vector3.new(0.88 * s, 0.36 * s, 2.45 * s), rgb(138, 56, 62), Enum.Material.SmoothPlastic, CFrame.new(0, 0.22 * s, -2.45 * s) * CFrame.Angles(math.rad(-4), 0, 0))

        for _, side in ipairs({ -1, 1 }) do
            local tag = (side < 0) and "L" or "R"
            for ti = 1, 4 do
                local tz = -1.75 * s - (ti - 1) * 0.80 * s
                local tLen = (ti == 2) and (0.50 * s) or (0.40 * s)
                addPart(jawParts, "WedgePart", "LoTooth" .. tag .. ti, Vector3.new(0.16 * s, tLen, 0.22 * s), C_TOOTH, Enum.Material.Marble, CFrame.new(side * (0.68 - ti * 0.03) * s, 0.22 * s, tz))
            end
        end

        -- 5. KAKI PREDATOR DIGITIGRADE 3-SEGMEN (PAHA BESAR -> BETIS -> PERGELANGAN -> TELAPAK 3 JARI BERCAKAR OBSIDIAN!)
        local legs = {}
        for _, side in ipairs({ -1, 1 }) do
            local tag = (side < 0) and "L" or "R"
            local thigh = mkPart(m, "Part", "Thigh" .. tag, Vector3.new(1.85 * s, 3.4 * s, 2.55 * s), C_FLANK, MAT_SC)
            local thStripe = mkPart(m, "Part", "ThighStripe" .. tag, Vector3.new(1.94 * s, 1.0 * s, 1.5 * s), C_STRIPE, MAT_SC)
            local knee  = mkPart(m, "Part", "Knee" .. tag, Vector3.new(1.42 * s, 1.42 * s, 1.52 * s), C_DORSAL, MAT_ARM, nil, "Ellipsoid")
            local shin  = mkPart(m, "Part", "Shin" .. tag, Vector3.new(1.18 * s, 3.15 * s, 1.38 * s), C_FLANK, MAT_SC)
            local ankle = mkPart(m, "Part", "Ankle" .. tag, Vector3.new(0.92 * s, 1.75 * s, 0.98 * s), C_DORSAL, MAT_ARM)
            local foot  = mkPart(m, "Part", "FootPad" .. tag, Vector3.new(1.75 * s, 0.56 * s, 1.85 * s), C_DORSAL, MAT_ARM)
            local toes = {}
            local toeSpecs = { { -0.58, -1.15, 0.28 }, { 0, -1.35, 0 }, { 0.58, -1.15, -0.28 } }
            for ti, sp in ipairs(toeSpecs) do
                local toe = mkPart(m, "Part", "Toe" .. tag .. ti, Vector3.new(0.46 * s, 0.44 * s, 1.35 * s), C_FLANK, MAT_SC)
                local claw = mkPart(m, "WedgePart", "Talon" .. tag .. ti, Vector3.new(0.32 * s, 0.44 * s, 0.95 * s), C_CLAW, Enum.Material.Marble)
                toes[ti] = { toe = toe, claw = claw, dx = sp[1] * s, dz = sp[2] * s, yaw = sp[3] }
            end
            local dew = mkPart(m, "WedgePart", "DewClaw" .. tag, Vector3.new(0.28 * s, 0.36 * s, 0.72 * s), C_CLAW, Enum.Material.Marble)

            legs[#legs + 1] = {
                side = side,
                thigh = thigh, thStripe = thStripe, knee = knee, shin = shin, ankle = ankle, foot = foot,
                toes = toes, dew = dew,
                tLen = 3.2 * s, sLen = 3.0 * s, aLen = 1.65 * s,
                prevSign = 0,
            }
        end

        -- 6. EKOR PENYEIMBANG BEROTOT 7 SEGMEN + DURI PUNGGUNG
        local tailSegs = {}
        local tailDims = {
            { w = 2.65, h = 2.45, l = 3.2 },
            { w = 2.15, h = 1.98, l = 3.0 },
            { w = 1.72, h = 1.56, l = 2.9 },
            { w = 1.32, h = 1.20, l = 2.8 },
            { w = 0.96, h = 0.88, l = 2.7 },
            { w = 0.66, h = 0.62, l = 2.5 },
            { w = 0.40, h = 0.38, l = 2.3 },
        }
        for i, td in ipairs(tailDims) do
            local seg = mkPart(m, "Part", "TailSeg" .. i, Vector3.new(td.w * s, td.h * s, td.l * s), (i % 2 == 0) and C_DORSAL or C_FLANK, MAT_SC)
            local ridge = mkPart(m, "WedgePart", "TailRidge" .. i, Vector3.new(td.w * 0.32 * s, td.h * 0.36 * s, td.l * 0.75 * s), C_SCUTE, MAT_ARM)
            tailSegs[i] = { seg = seg, ridge = ridge, l = td.l * s, h = td.h * s }
        end

        return {
            Model = m,
            Scale = s,
            HipH = 7.92 * s, -- Tinggi presisi agar telapak 3 jari menapak tanah pas!
            Pelvis = pelvis,
            Skull = skullAnchor,
            BodyParts = bodyParts,
            NeckLowParts = neckLowParts,
            NeckUpParts = neckUpParts,
            HeadParts = headParts,
            JawParts = jawParts,
            Arms = arms,
            Legs = legs,
            TailSegs = tailSegs,
            Pos = Vector3.new(),
            GroundY = 0,
            Yaw = 0,
            State = "patrol", -- "patrol" | "chase" | "roar" | "eat"
            Timer = 2.0,
            Target = nil,
            Speed = 11.5,
            Mv = 0,
            Phase = 0,
            JawOpen = 0.06,
            NeckPitch = 0,
            NextRoar = os.clock() + 4.5,
            EatStart = 0,
            EatVictimHum = nil,
            EatVictimRoot = nil,
            EatKilled = false,
            EatCooldownUntil = 0,
            AlertedPlayer = false,
            LastRay = 0,
            JawWorldPos = Vector3.new(),
        }
    end

    local function poseTRex(tr, now, playerPos)
        local s = tr.Scale
        local mv = tr.Mv
        local bob = math.abs(math.sin(tr.Phase)) * 0.42 * s * mv + math.sin(now * 1.6) * 0.10 * s
        local bodyPitch = math.rad(-5) + math.sin(tr.Phase * 2) * math.rad(2.5) * mv
        local bodyRoll  = math.sin(tr.Phase) * math.rad(3.2) * mv

        local rootCF = CFrame.new(tr.Pos.X, tr.Pos.Y + tr.HipH + bob, tr.Pos.Z)
            * CFrame.Angles(0, tr.Yaw, 0)
            * CFrame.Angles(bodyPitch, 0, bodyRoll)

        for _, it in ipairs(tr.BodyParts) do
            it.p.CFrame = rootCF * it.off
        end

        -- Lengan kecil T-Rex di bawah dada
        for _, arm in ipairs(tr.Arms) do
            local sw = math.sin(tr.Phase + arm.side) * 0.18 * mv
            local shCF = rootCF * CFrame.new(arm.side * 1.68 * s, -0.35 * s, -5.65 * s) * CFrame.Angles(math.rad(26) + sw, 0, arm.side * math.rad(-14))
            arm.up.CFrame = shCF * CFrame.new(0, -0.75 * s, 0)
            local elCF = shCF * CFrame.new(0, -1.42 * s, 0) * CFrame.Angles(math.rad(55), 0, 0)
            arm.lo.CFrame = elCF * CFrame.new(0, -0.58 * s, 0)
            arm.cl1.CFrame = elCF * CFrame.new(-0.14 * s, -1.25 * s, -0.25 * s) * CFrame.Angles(math.rad(-25), 0, 0)
            arm.cl2.CFrame = elCF * CFrame.new(0.14 * s, -1.25 * s, -0.25 * s) * CFrame.Angles(math.rad(-25), 0, 0)
        end

        -- Leher 2 segmen + Kepala + Rahang Berengsel
        local nPitch = tr.NeckPitch
        local headSway = math.sin(tr.Phase) * math.rad(4.5) * mv + math.sin(now * 1.2) * math.rad(2.5)
        local neckLowCF = rootCF
            * CFrame.new(0, 1.55 * s, -6.4 * s)
            * CFrame.Angles(math.rad(34) + nPitch * 0.55, headSway * 0.5, 0)
        for _, it in ipairs(tr.NeckLowParts) do it.p.CFrame = neckLowCF * it.off end

        local neckUpCF = neckLowCF
            * CFrame.new(0, 0.35 * s, -2.55 * s)
            * CFrame.Angles(math.rad(-12) + nPitch * 0.45, headSway * 0.5, 0)
        for _, it in ipairs(tr.NeckUpParts) do it.p.CFrame = neckUpCF * it.off end

        local headCF = neckUpCF
            * CFrame.new(0, 0.45 * s, -2.25 * s)
            * CFrame.Angles(math.rad(-20) + nPitch * 0.25, 0, 0)
        for _, it in ipairs(tr.HeadParts) do it.p.CFrame = headCF * it.off end

        local jawCF = headCF
            * CFrame.new(0, -0.48 * s, -0.52 * s)
            * CFrame.Angles(-tr.JawOpen, 0, 0)
        for _, it in ipairs(tr.JawParts) do it.p.CFrame = jawCF * it.off end

        tr.JawWorldPos = (headCF * CFrame.new(0, -0.65 * s, -3.8 * s)).Position

        -- Kaki Digitigrade 3-Segmen + Deteksi Hentakan Kaki (Debu + Suara + Getaran Kamera!)
        for _, leg in ipairs(tr.Legs) do
            local pOff = (leg.side < 0) and 0 or math.pi
            local sVal = math.sin(tr.Phase + pOff)
            local cVal = math.cos(tr.Phase + pOff)

            local thAng = math.rad(20) + sVal * 0.48 * mv
            local shAng = math.rad(-26) - math.max(0, -cVal) * 0.42 * mv - sVal * 0.22 * mv
            local anAng = math.rad(16) + sVal * 0.16 * mv

            local hipCF = rootCF * CFrame.new(leg.side * 2.15 * s, -0.35 * s, 0.15 * s)
            local thRot = hipCF * CFrame.Angles(thAng, 0, 0)
            leg.thigh.CFrame = thRot * CFrame.new(0, -leg.tLen * 0.5, 0)
            leg.thStripe.CFrame = thRot * CFrame.new(leg.side * 0.05 * s, -leg.tLen * 0.38, 0)

            local kneeCF = thRot * CFrame.new(0, -leg.tLen, 0)
            leg.knee.CFrame = kneeCF
            local shRot = CFrame.new(kneeCF.Position) * CFrame.Angles(0, tr.Yaw, 0) * CFrame.Angles(shAng, 0, 0)
            leg.shin.CFrame = shRot * CFrame.new(0, -leg.sLen * 0.5, 0)

            local hockCF = shRot * CFrame.new(0, -leg.sLen, 0)
            local anRot = CFrame.new(hockCF.Position) * CFrame.Angles(0, tr.Yaw, 0) * CFrame.Angles(anAng, 0, 0)
            leg.ankle.CFrame = anRot * CFrame.new(0, -leg.aLen * 0.5, 0)

            local footPos = (anRot * CFrame.new(0, -leg.aLen, 0)).Position
            local footY = math.max(tr.Pos.Y + 0.28 * s, footPos.Y)
            local footCF = CFrame.new(footPos.X, footY, footPos.Z) * CFrame.Angles(0, tr.Yaw, 0)
            leg.foot.CFrame = footCF

            for _, t in ipairs(leg.toes) do
                local tCF = footCF * CFrame.new(t.dx, -0.04 * s, t.dz) * CFrame.Angles(0, t.yaw, 0)
                t.toe.CFrame = tCF
                t.claw.CFrame = tCF * CFrame.new(0, -0.02 * s, -0.95 * s)
            end
            leg.dew.CFrame = footCF * CFrame.new(0, 0.12 * s, 1.05 * s) * CFrame.Angles(0, math.rad(180), 0)

            -- Trigger efek hentakan kaki raksasa saat kaki menapak ke tanah!
            local curSign = (sVal >= 0) and 1 or -1
            if mv > 0.35 and leg.prevSign == 1 and curSign == -1 then
                local stompPos = Vector3.new(footPos.X, tr.Pos.Y, footPos.Z)
                spawnStompDust(stompPos, s * 0.55)
                playDinoSFX(leg.foot, "stomp", 0.72, 340)
                if playerPos then
                    local dist = (playerPos - stompPos).Magnitude
                    if dist < 160 then
                        J.CameraShake = math.max(J.CameraShake, (1 - dist / 160) * 1.15)
                    end
                end
            end
            leg.prevSign = curSign
        end

        -- Ekor 7 segmen bergoyang alami melawan langkah
        local prevCF = rootCF * CFrame.new(0, 0.45 * s, 2.2 * s)
        for i, ts in ipairs(tr.TailSegs) do
            local wag = math.sin(tr.Phase - i * 0.52 + now * 1.1) * math.rad(7 + i * 2.2) * (0.35 + 0.65 * mv)
            local droop = math.rad(-2 + i * 0.6)
            local segRot = prevCF * CFrame.Angles(droop, wag, 0)
            ts.seg.CFrame = segRot * CFrame.new(0, 0, ts.l * 0.5)
            ts.ridge.CFrame = segRot * CFrame.new(0, ts.h * 0.62, ts.l * 0.48) * CFrame.Angles(0, math.rad(180), 0)
            prevCF = segRot * CFrame.new(0, 0, ts.l * 0.92)
        end
    end

    local function stepTRex(tr, dt, now, playerChar, playerRoot, playerHum)
        if not tr or not tr.Model or not tr.Model.Parent then return end
        local pPos = (playerRoot and playerHum and playerHum.Health > 0) and playerRoot.Position or nil
        local flatDist = math.huge
        local jawDist  = math.huge
        if pPos then
            flatDist = Vector3.new(pPos.X - tr.Pos.X, 0, pPos.Z - tr.Pos.Z).Magnitude
            jawDist  = Vector3.new(pPos.X - tr.JawWorldPos.X, 0, pPos.Z - tr.JawWorldPos.Z).Magnitude
        end

        local wantMv = 0
        local wantJaw = 0.06
        local wantNeck = 0

        -- STATE 1: SEDANG MEMAKAN PLAYER (ANIMASI CHOMP DRAMATIS!)
        if tr.State == "eat" then
            local elapsed = now - tr.EatStart
            wantMv = 0
            if elapsed < 0.28 then
                -- Menunduk cepat & buka rahang selebar-lebarnya!
                wantNeck = math.rad(-58)
                wantJaw = math.rad(56)
            elseif elapsed < 0.85 then
                -- HAP! Rahang mengatup + angkat kepala ke atas membawa player di mulut!
                wantNeck = math.rad(-58) + ((elapsed - 0.28) / 0.57) * math.rad(72)
                wantJaw = math.rad(10)
                if not tr.EatKilled then
                    tr.EatKilled = true
                    playDinoSFX(tr.Skull, "chomp", 1.0, 260)
                    J.CameraShake = math.max(J.CameraShake, 1.8)
                    spawnStompDust(tr.JawWorldPos, tr.Scale * 0.35)
                end
                if tr.EatVictimRoot and tr.EatVictimRoot.Parent and tr.EatVictimHum and tr.EatVictimHum.Health > 0 then
                    pcall(function()
                        tr.EatVictimRoot.CFrame = CFrame.new(tr.JawWorldPos)
                        tr.EatVictimRoot.AssemblyLinearVelocity = Vector3.zero
                    end)
                end
            else
                -- Selesai dimakan -> player mati & T-Rex mengaum kemenangan!
                if tr.EatVictimHum and tr.EatVictimHum.Parent and tr.EatVictimHum.Health > 0 then
                    pcall(function() tr.EatVictimHum.Health = 0 end)
                    notify("Jurassic Era", "Kamu dimakan T-Rex Raksasa!", 3)
                end
                tr.EatVictimHum, tr.EatVictimRoot = nil, nil
                tr.EatCooldownUntil = now + 7.5
                tr.State = "roar"
                tr.Timer = 1.65
                playDinoSFX(tr.Skull, "roar", 1.0, 520)
                J.CameraShake = math.max(J.CameraShake, 1.4)
            end

        -- STATE 2: MENGAUM MENGGELEGAR
        elseif tr.State == "roar" then
            tr.Timer = tr.Timer - dt
            wantMv = 0
            wantNeck = math.rad(28)
            wantJaw = math.rad(46) + math.sin(now * 22) * math.rad(5)
            if tr.Timer <= 0 then
                tr.State = (pPos and flatDist <= 185 and now >= tr.EatCooldownUntil) and "chase" or "patrol"
                tr.NextRoar = now + rng:NextNumber(12, 20)
            end

        -- STATE 3: MENGEJAR PLAYER!
        elseif tr.State == "chase" then
            if not pPos or flatDist > 240 or now < tr.EatCooldownUntil then
                tr.State = "patrol"
                tr.AlertedPlayer = false
                tr.Target = nil
            else
                -- Cek jarak makan: <= 10 stud dari T-Rex / rahangnya!
                if math.min(flatDist, jawDist) <= 10.5 then
                    tr.State = "eat"
                    tr.EatStart = now
                    tr.EatKilled = false
                    tr.EatVictimHum = playerHum
                    tr.EatVictimRoot = playerRoot
                else
                    -- Arahkan badan ke player dan lari mengejar!
                    local toP = Vector3.new(pPos.X - tr.Pos.X, 0, pPos.Z - tr.Pos.Z)
                    if toP.Magnitude > 0.5 then
                        local dir = toP.Unit
                        local wantYaw = math.atan2(-dir.X, -dir.Z)
                        local diff = (wantYaw - tr.Yaw + math.pi) % TAU - math.pi
                        tr.Yaw = tr.Yaw + math.clamp(diff, -2.5 * dt, 2.5 * dt)

                        local chaseSpd = 21.5 -- Lebih cepat dari WalkSpeed normal (16) agar seru dikejar!
                        local fx, fz = -math.sin(tr.Yaw), -math.cos(tr.Yaw)
                        local nx = tr.Pos.X + fx * chaseSpd * dt
                        local nz = tr.Pos.Z + fz * chaseSpd * dt
                        wantMv = 1
                        wantJaw = (math.min(flatDist, jawDist) < 28) and math.rad(34) or math.rad(14)
                        wantNeck = (math.min(flatDist, jawDist) < 28) and math.rad(-26) or math.rad(-10)

                        if now - tr.LastRay > 0.12 then
                            tr.LastRay = now
                            local gy = groundAt(nx, nz, tr.Pos.Y, false)
                            if gy and math.abs(gy - tr.GroundY) < 16 then
                                tr.GroundY = gy
                                tr.Pos = Vector3.new(nx, tr.Pos.Y, nz)
                            else
                                -- Tepi air / jurang: berhenti di tepi & mengaum
                                wantMv = 0
                                if now >= tr.NextRoar then
                                    tr.State = "roar"
                                    tr.Timer = 1.5
                                    playDinoSFX(tr.Skull, "roar", 1.0, 520)
                                end
                            end
                        else
                            tr.Pos = Vector3.new(nx, tr.Pos.Y, nz)
                        end
                    end

                    if now >= tr.NextRoar and math.min(flatDist, jawDist) > 32 then
                        tr.NextRoar = now + rng:NextNumber(10, 16)
                        playDinoSFX(tr.Skull, "roar", 0.95, 520)
                        if flatDist < 150 then J.CameraShake = math.max(J.CameraShake, 0.9) end
                    end
                end
            end

        -- STATE 4: PATROLI DI TERRAIN JURASSIC
        else
            if pPos and flatDist <= 185 and now >= tr.EatCooldownUntil then
                tr.State = "roar"
                tr.Timer = 1.35
                playDinoSFX(tr.Skull, "roar", 1.0, 520)
                J.CameraShake = math.max(J.CameraShake, 1.1)
                if not tr.AlertedPlayer then
                    tr.AlertedPlayer = true
                    notify("Jurassic Era", "T-Rex raksasa melihatmu! Menjauh lebih dari 10 stud atau dimakan!", 3.5)
                end
            else
                if not tr.Target then
                    tr.Timer = tr.Timer - dt
                    if tr.Timer <= 0 then
                        for _ = 1, 14 do
                            local ang = rng:NextNumber(0, TAU)
                            local dist = rng:NextNumber(45, 120)
                            local tx, tz = tr.Pos.X + math.cos(ang) * dist, tr.Pos.Z + math.sin(ang) * dist
                            local gy = groundAt(tx, tz, tr.Pos.Y, true)
                            if gy and math.abs(gy - tr.Pos.Y) < 28 then
                                tr.Target = Vector3.new(tx, gy, tz)
                                break
                            end
                        end
                        if not tr.Target then tr.Timer = 2.0 end
                    end
                else
                    local to = Vector3.new(tr.Target.X - tr.Pos.X, 0, tr.Target.Z - tr.Pos.Z)
                    if to.Magnitude < 6 then
                        tr.Target = nil
                        tr.Timer = rng:NextNumber(2.0, 4.5)
                        if now >= tr.NextRoar then
                            tr.State = "roar"
                            tr.Timer = 1.6
                            playDinoSFX(tr.Skull, "roar", 0.95, 520)
                        end
                    else
                        local dir = to.Unit
                        local wantYaw = math.atan2(-dir.X, -dir.Z)
                        local diff = (wantYaw - tr.Yaw + math.pi) % TAU - math.pi
                        tr.Yaw = tr.Yaw + math.clamp(diff, -1.6 * dt, 1.6 * dt)
                        if math.abs(diff) < 1.1 then
                            local fx, fz = -math.sin(tr.Yaw), -math.cos(tr.Yaw)
                            local nx = tr.Pos.X + fx * tr.Speed * dt
                            local nz = tr.Pos.Z + fz * tr.Speed * dt
                            wantMv = 0.72
                            if now - tr.LastRay > 0.16 then
                                tr.LastRay = now
                                local gy = groundAt(nx, nz, tr.Pos.Y, false)
                                if gy and math.abs(gy - tr.GroundY) < 14 then
                                    tr.GroundY = gy
                                    tr.Pos = Vector3.new(nx, tr.Pos.Y, nz)
                                else
                                    tr.Target = nil
                                    tr.Timer = 1.5
                                end
                            else
                                tr.Pos = Vector3.new(nx, tr.Pos.Y, nz)
                            end
                        end
                    end
                end
            end
        end

        tr.Pos = Vector3.new(tr.Pos.X, tr.Pos.Y + (tr.GroundY - tr.Pos.Y) * math.min(dt * 8, 1), tr.Pos.Z)
        tr.Mv = tr.Mv + (wantMv - tr.Mv) * math.min(dt * 6, 1)
        tr.JawOpen = tr.JawOpen + (wantJaw - tr.JawOpen) * math.min(dt * 12, 1)
        tr.NeckPitch = tr.NeckPitch + (wantNeck - tr.NeckPitch) * math.min(dt * 8, 1)
        local strideSpd = (tr.State == "chase") and 5.2 or 3.1
        tr.Phase = tr.Phase + dt * strideSpd * (0.08 + 0.92 * tr.Mv)
        poseTRex(tr, now, pPos)
    end

    -- =========================================================================
    -- PTERODACTYL (PTERANODON) 3D TERBANG DI LANGIT PURBA + PEKIKAN 3D
    -- =========================================================================
    local function buildPterodactyl(scale, parentFolder)
        local s = scale or rng:NextNumber(1.1, 1.55)
        local m = Instance.new("Model")
        m.Name = "KurooPterodactyl3D"

        local C_BODY = rgb(94, 72, 54)
        local C_MEMB = rgb(124, 96, 68)
        local C_CREST = rgb(138, 62, 42)
        local C_BEAK = rgb(166, 134, 86)

        local body = mkPart(m, "Part", "Body", Vector3.new(1.3 * s, 1.1 * s, 3.4 * s), C_BODY, Enum.Material.Fabric)
        m.PrimaryPart = body
        local neck = mkPart(m, "Part", "Neck", Vector3.new(0.65 * s, 0.72 * s, 1.8 * s), C_BODY, Enum.Material.Fabric)
        local head = mkPart(m, "Part", "Head", Vector3.new(0.75 * s, 0.82 * s, 1.3 * s), C_BODY, Enum.Material.Slate)
        local crest = mkPart(m, "WedgePart", "HeadCrest", Vector3.new(0.32 * s, 0.95 * s, 2.8 * s), C_CREST, Enum.Material.Slate)
        local beak = mkPart(m, "WedgePart", "Beak", Vector3.new(0.45 * s, 0.55 * s, 3.6 * s), C_BEAK, Enum.Material.Slate)

        local wings = {}
        for _, side in ipairs({ -1, 1 }) do
            local tag = (side < 0) and "L" or "R"
            local wIn  = mkPart(m, "WedgePart", "WingIn" .. tag, Vector3.new(5.4 * s, 0.24 * s, 3.2 * s), C_MEMB, Enum.Material.Fabric)
            local wOut = mkPart(m, "WedgePart", "WingOut" .. tag, Vector3.new(5.8 * s, 0.18 * s, 2.2 * s), C_BODY, Enum.Material.Fabric)
            wings[#wings + 1] = { side = side, wIn = wIn, wOut = wOut, iLen = 5.4 * s, oLen = 5.8 * s }
        end

        m.Parent = parentFolder
        return {
            Model = m, Body = body, Neck = neck, Head = head, Crest = crest, Beak = beak, Wings = wings, Scale = s,
            OrbitAngle = rng:NextNumber(0, TAU),
            RadiusX = rng:NextNumber(95, 290),
            RadiusZ = rng:NextNumber(95, 290),
            Speed = rng:NextNumber(0.18, 0.30) * ((rng:NextInteger(0, 1) == 0) and 1 or -1),
            Altitude = rng:NextNumber(62, 128),
            FlapPhase = rng:NextNumber(0, TAU),
            NextScreech = os.clock() + rng:NextNumber(4, 12),
            PrevPos = nil,
        }
    end

    local function stepPterodactyl(pt, dt, now, anchor)
        if not pt.Body or not pt.Body.Parent then return end
        pt.OrbitAngle = pt.OrbitAngle + pt.Speed * dt
        pt.FlapPhase = pt.FlapPhase + dt * 5.2

        local x = anchor.X + math.cos(pt.OrbitAngle) * pt.RadiusX
        local z = anchor.Z + math.sin(pt.OrbitAngle) * pt.RadiusZ
        local y = anchor.Y + pt.Altitude + math.sin(now * 0.9 + pt.OrbitAngle) * 10
        local pos = Vector3.new(x, y, z)

        local yaw = 0
        local bank = 0
        if pt.PrevPos then
            local vel = pos - pt.PrevPos
            if vel.Magnitude > 0.01 then
                yaw = math.atan2(-vel.X, -vel.Z)
                bank = (pt.Speed > 0) and math.rad(16) or math.rad(-16)
            end
        end
        pt.PrevPos = pos

        local s = pt.Scale
        local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, bank)
        pt.Body.CFrame = cf
        pt.Neck.CFrame = cf * CFrame.new(0, 0.15 * s, -2.2 * s)
        pt.Head.CFrame = cf * CFrame.new(0, 0.35 * s, -3.2 * s)
        pt.Crest.CFrame = cf * CFrame.new(0, 0.85 * s, -2.0 * s) * CFrame.Angles(0, math.rad(180), 0)
        pt.Beak.CFrame = cf * CFrame.new(0, 0.25 * s, -5.4 * s)

        -- Kepakan sayap 2 segmen dengan phase lag alami (kadang meluncur/gliding!)
        local glide = (math.sin(now * 0.55 + pt.OrbitAngle) > 0.25) and 0.18 or 1.0
        local inAng = math.sin(pt.FlapPhase) * math.rad(34) * glide
        local outAng = math.sin(pt.FlapPhase - 0.75) * math.rad(28) * glide
        for _, w in ipairs(pt.Wings) do
            local sh = cf * CFrame.new(w.side * 0.65 * s, 0.15 * s, -0.35 * s)
            local inRot = sh * CFrame.Angles(0, 0, w.side * inAng)
            w.wIn.CFrame = inRot * CFrame.new(w.side * w.iLen * 0.5, 0, 0.3 * s) * CFrame.Angles(0, math.rad(180), 0)
            local wr = inRot * CFrame.new(w.side * w.iLen, 0, 0.1 * s)
            local outRot = wr * CFrame.Angles(0, w.side * math.rad(-14), w.side * outAng)
            w.wOut.CFrame = outRot * CFrame.new(w.side * w.oLen * 0.5, 0, 0.45 * s) * CFrame.Angles(0, math.rad(180), 0)
        end

        if now >= pt.NextScreech then
            pt.NextScreech = now + rng:NextNumber(9, 18)
            playDinoSFX(pt.Head, "screech", 0.52, 360)
        end
    end

    -- =========================================================================
    -- DINO KECIL BERJALAN/BERLARI (VELOCIRAPTOR & COMPSOGNATHUS) — RAMAI DI TERRAIN!
    -- =========================================================================
    local function buildSmallDino(kind, scale)
        local isCompy = (kind == "compy")
        local s = scale or (isCompy and rng:NextNumber(0.46, 0.58) or rng:NextNumber(0.88, 1.12))
        local m = Instance.new("Model")
        m.Name = isCompy and "KurooCompy3D" or "KurooRaptor3D"

        local C_BACK  = isCompy and rgb(46, 98, 42) or rgb(64, 78, 44)
        local C_FLANK = isCompy and rgb(76, 128, 54) or rgb(104, 92, 58)
        local C_STRIPE= isCompy and rgb(28, 56, 26) or rgb(38, 34, 24)
        local C_BELLY = isCompy and rgb(146, 162, 108) or rgb(156, 142, 106)
        local C_CREST = isCompy and rgb(96, 148, 56) or rgb(152, 68, 38)
        local C_EYE   = rgb(245, 182, 32)
        local C_CLAW  = rgb(24, 22, 20)

        local bodyParts, headParts = {}, {}
        local function addP(list, cls, name, sz, col, mat, off, shape)
            local p = mkPart(m, cls, name, sz, col, mat, nil, shape)
            table.insert(list, { p = p, off = off })
            return p
        end

        local pelvis = addP(bodyParts, "Part", "Pelvis", Vector3.new(1.15 * s, 1.05 * s, 1.55 * s), C_FLANK, Enum.Material.Slate, CFrame.new(0, 0, 0))
        m.PrimaryPart = pelvis
        addP(bodyParts, "Part", "Torso", Vector3.new(1.22 * s, 1.15 * s, 2.25 * s), C_FLANK, Enum.Material.Slate, CFrame.new(0, 0.25 * s, -1.35 * s) * CFrame.Angles(math.rad(-8), 0, 0))
        addP(bodyParts, "WedgePart", "BackArch", Vector3.new(1.05 * s, 0.55 * s, 2.35 * s), C_BACK, Enum.Material.Cobblestone, CFrame.new(0, 0.95 * s, -1.2 * s))
        addP(bodyParts, "WedgePart", "Belly", Vector3.new(0.92 * s, 0.48 * s, 2.1 * s), C_BELLY, Enum.Material.Sand, CFrame.new(0, -0.45 * s, -1.2 * s) * CFrame.Angles(0, 0, math.rad(180)))
        for i = 0, 2 do
            addP(bodyParts, "Part", "Stripe" .. i, Vector3.new(1.28 * s, 0.55 * s, 0.22 * s), C_STRIPE, Enum.Material.Slate, CFrame.new(0, 0.55 * s, -0.4 * s - i * 0.72 * s))
        end

        -- Leher & Kepala Raptor / Compy
        local neck = mkPart(m, "Part", "Neck", Vector3.new(0.68 * s, 0.85 * s, 1.65 * s), C_FLANK, Enum.Material.Slate)
        local skull = addP(headParts, "Part", "Skull", Vector3.new(0.86 * s, 0.82 * s, 1.15 * s), C_BACK, Enum.Material.Slate, CFrame.new(0, 0.25 * s, -0.45 * s))
        addP(headParts, "WedgePart", "Snout", Vector3.new(0.68 * s, 0.62 * s, 1.55 * s), C_FLANK, Enum.Material.Slate, CFrame.new(0, 0.14 * s, -1.65 * s))
        addP(headParts, "Part", "Jaw", Vector3.new(0.58 * s, 0.30 * s, 1.45 * s), C_BELLY, Enum.Material.Sand, CFrame.new(0, -0.24 * s, -1.35 * s))
        addP(headParts, "WedgePart", "Crest", Vector3.new(0.24 * s, 0.45 * s, 1.15 * s), C_CREST, Enum.Material.Fabric, CFrame.new(0, 0.78 * s, -0.25 * s) * CFrame.Angles(0, math.rad(180), 0))
        for _, side in ipairs({ -1, 1 }) do
            addP(headParts, "Part", "Eye", Vector3.new(0.14 * s, 0.22 * s, 0.22 * s), C_EYE, Enum.Material.Glass, CFrame.new(side * 0.42 * s, 0.36 * s, -0.78 * s), "Ellipsoid")
        end

        -- 2 Lengan bercakar + 2 Kaki pelari cepat (dengan cakar sabit khas Velociraptor!)
        local arms, legs = {}, {}
        for _, side in ipairs({ -1, 1 }) do
            local arm = mkPart(m, "Part", "Arm", Vector3.new(0.24 * s, 0.95 * s, 0.28 * s), C_BACK, Enum.Material.Slate)
            local claw = mkPart(m, "WedgePart", "HandClaw", Vector3.new(0.20 * s, 0.22 * s, 0.48 * s), C_CLAW, Enum.Material.Marble)
            arms[#arms + 1] = { side = side, arm = arm, claw = claw }

            local th = mkPart(m, "Part", "Thigh", Vector3.new(0.52 * s, 1.35 * s, 0.78 * s), C_FLANK, Enum.Material.Slate)
            local sh = mkPart(m, "Part", "Shin", Vector3.new(0.34 * s, 1.38 * s, 0.40 * s), C_BACK, Enum.Material.Slate)
            local ft = mkPart(m, "Part", "Foot", Vector3.new(0.52 * s, 0.24 * s, 0.85 * s), C_BACK, Enum.Material.Slate)
            local sc = mkPart(m, "WedgePart", "SickleClaw", Vector3.new(0.16 * s, 0.32 * s, 0.56 * s), C_CLAW, Enum.Material.Marble)
            legs[#legs + 1] = { side = side, th = th, sh = sh, ft = ft, sc = sc, tLen = 1.28 * s, sLen = 1.32 * s }
        end

        -- Ekor penyeimbang ramping 4 segmen
        local tail = {}
        local tSpecs = { { 0.78, 0.72, 1.45 }, { 0.56, 0.52, 1.45 }, { 0.36, 0.34, 1.40 }, { 0.20, 0.20, 1.35 } }
        for i, td in ipairs(tSpecs) do
            tail[i] = { seg = mkPart(m, "Part", "Tail" .. i, Vector3.new(td[1] * s, td[2] * s, td[3] * s), (i % 2 == 0) and C_BACK or C_FLANK, Enum.Material.Slate), l = td[3] * s }
        end

        return {
            Model = m, Kind = kind, Scale = s, HipH = 2.48 * s,
            BodyParts = bodyParts, Neck = neck, HeadParts = headParts, Skull = skull,
            Arms = arms, Legs = legs, Tail = tail,
            Pos = Vector3.new(), GroundY = 0, Yaw = rng:NextNumber(0, TAU),
            State = "idle", Timer = rng:NextNumber(0.5, 2.5), Target = nil,
            Speed = isCompy and rng:NextNumber(11.5, 15.5) or rng:NextNumber(13.5, 18.5),
            Mv = 0, Phase = rng:NextNumber(0, TAU),
            NextChirp = os.clock() + rng:NextNumber(3, 10),
            LastRay = 0,
        }
    end

    local function poseSmallDino(d, now)
        local s, mv = d.Scale, d.Mv
        local bob = math.abs(math.sin(d.Phase)) * 0.20 * s * mv
        local rootCF = CFrame.new(d.Pos.X, d.Pos.Y + d.HipH + bob, d.Pos.Z) * CFrame.Angles(0, d.Yaw, math.sin(d.Phase) * math.rad(4) * mv)

        for _, it in ipairs(d.BodyParts) do it.p.CFrame = rootCF * it.off end

        local headBob = math.sin(now * 3.2 + d.Phase) * math.rad(6)
        local neckCF = rootCF * CFrame.new(0, 0.65 * s, -2.55 * s) * CFrame.Angles(math.rad(32) + headBob, 0, 0)
        d.Neck.CFrame = neckCF
        local headCF = neckCF * CFrame.new(0, 0.45 * s, -0.82 * s) * CFrame.Angles(math.rad(-26) - headBob * 0.6, math.sin(now * 1.8) * math.rad(10) * (1 - mv * 0.7), 0)
        for _, it in ipairs(d.HeadParts) do it.p.CFrame = headCF * it.off end

        for _, a in ipairs(d.Arms) do
            local aCF = rootCF * CFrame.new(a.side * 0.68 * s, -0.08 * s, -2.05 * s) * CFrame.Angles(math.rad(38) + math.sin(d.Phase + a.side) * 0.25 * mv, 0, 0)
            a.arm.CFrame = aCF * CFrame.new(0, -0.42 * s, 0)
            a.claw.CFrame = aCF * CFrame.new(0, -0.88 * s, -0.18 * s)
        end

        for _, l in ipairs(d.Legs) do
            local off = (l.side < 0) and 0 or math.pi
            local sv = math.sin(d.Phase + off)
            local cv = math.cos(d.Phase + off)
            local hipCF = rootCF * CFrame.new(l.side * 0.66 * s, -0.12 * s, 0.05 * s)
            local thRot = hipCF * CFrame.Angles(math.rad(22) + sv * 0.65 * mv, 0, 0)
            l.th.CFrame = thRot * CFrame.new(0, -l.tLen * 0.5, 0)
            local kneePos = (thRot * CFrame.new(0, -l.tLen, 0)).Position
            local shRot = CFrame.new(kneePos) * CFrame.Angles(0, d.Yaw, 0) * CFrame.Angles(math.rad(-26) - math.max(0, -cv) * 0.5 * mv, 0, 0)
            l.sh.CFrame = shRot * CFrame.new(0, -l.sLen * 0.5, 0)
            local ftPos = (shRot * CFrame.new(0, -l.sLen, 0)).Position
            local ftCF = CFrame.new(ftPos.X, math.max(d.Pos.Y + 0.12 * s, ftPos.Y), ftPos.Z) * CFrame.Angles(0, d.Yaw, 0)
            l.ft.CFrame = ftCF * CFrame.new(0, 0, -0.18 * s)
            l.sc.CFrame = ftCF * CFrame.new(-l.side * 0.22 * s, 0.12 * s, -0.62 * s)
        end

        local prevCF = rootCF * CFrame.new(0, 0.22 * s, 0.78 * s)
        for i, ts in ipairs(d.Tail) do
            local wag = math.sin(d.Phase - i * 0.55 + now * 2.0) * math.rad(6 + i * 2.5)
            local segRot = prevCF * CFrame.Angles(math.rad(2), wag, 0)
            ts.seg.CFrame = segRot * CFrame.new(0, 0, ts.l * 0.5)
            prevCF = segRot * CFrame.new(0, 0, ts.l * 0.92)
        end
    end

    local function stepSmallDino(d, dt, now, playerPos)
        if not d.Model or not d.Model.Parent then return end
        if now >= d.NextChirp then
            d.NextChirp = now + rng:NextNumber(7, 16)
            if playerPos and (playerPos - d.Pos).Magnitude < 110 then
                playDinoSFX(d.Skull, "raptor", (d.Kind == "compy") and 0.35 or 0.52, 130)
            end
        end

        if d.State == "idle" then
            d.Timer = d.Timer - dt
            if d.Timer <= 0 then
                local anchor = playerPos or d.Pos
                for _ = 1, 10 do
                    local ang = rng:NextNumber(0, TAU)
                    local dist = rng:NextNumber(16, 48)
                    local tx, tz = d.Pos.X + math.cos(ang) * dist, d.Pos.Z + math.sin(ang) * dist
                    if (Vector3.new(tx, anchor.Y, tz) - anchor).Magnitude <= 170 then
                        local gy = groundAt(tx, tz, d.Pos.Y, false)
                        if gy and math.abs(gy - d.Pos.Y) < 12 then
                            d.Target = Vector3.new(tx, gy, tz)
                            d.State = "walk"
                            break
                        end
                    end
                end
                if d.State ~= "walk" then d.Timer = rng:NextNumber(1.0, 2.5) end
            end
        else
            local to = Vector3.new(d.Target.X - d.Pos.X, 0, d.Target.Z - d.Pos.Z)
            if to.Magnitude < 2.0 then
                d.State = "idle"
                d.Timer = rng:NextNumber(1.4, 4.0)
            else
                local dir = to.Unit
                local want = math.atan2(-dir.X, -dir.Z)
                local diff = (want - d.Yaw + math.pi) % TAU - math.pi
                d.Yaw = d.Yaw + math.clamp(diff, -4.2 * dt, 4.2 * dt)
                if math.abs(diff) < 1.1 then
                    local fx, fz = -math.sin(d.Yaw), -math.cos(d.Yaw)
                    local nx = d.Pos.X + fx * d.Speed * dt
                    local nz = d.Pos.Z + fz * d.Speed * dt
                    if now - d.LastRay > 0.14 then
                        d.LastRay = now
                        local gy = groundAt(nx, nz, d.Pos.Y, false)
                        if gy and math.abs(gy - d.GroundY) < 8 then
                            d.GroundY = gy
                            d.Pos = Vector3.new(nx, d.Pos.Y, nz)
                        else
                            d.State = "idle"
                            d.Timer = rng:NextNumber(0.8, 2.0)
                        end
                    else
                        d.Pos = Vector3.new(nx, d.Pos.Y, nz)
                    end
                end
            end
        end

        d.Pos = Vector3.new(d.Pos.X, d.Pos.Y + (d.GroundY - d.Pos.Y) * math.min(dt * 10, 1), d.Pos.Z)
        d.Mv = d.Mv + (((d.State == "walk") and 1 or 0) - d.Mv) * math.min(dt * 8, 1)
        d.Phase = d.Phase + dt * (d.Speed * 0.95) * (0.1 + 0.9 * d.Mv)
        poseSmallDino(d, now)
    end

    -- =========================================================================
    -- BUAYA PURBA RAKSASA DI DANAU (SARCOSUCHUS — 3-4 EKOR BERENANG DI AIR!)
    -- =========================================================================
    local function waterAt(x, z, refY)
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local wrc = RaycastParams.new()
            wrc.FilterType = Enum.RaycastFilterType.Include
            wrc.FilterDescendantsInstances = { terrain }
            wrc.IgnoreWater = false
            local hit = workspace:Raycast(Vector3.new(x, refY + 45, z), Vector3.new(0, -110, 0), wrc)
            if hit and hit.Material == Enum.Material.Water then
                return hit.Position.Y
            end
        end
        return nil
    end

    local function findLakeSpotsForCrocs(refPos, maxCrocs)
        local spots = {}
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if not terrain then return spots end

        local wrc = RaycastParams.new()
        wrc.FilterType = Enum.RaycastFilterType.Include
        wrc.FilterDescendantsInstances = { terrain }
        wrc.IgnoreWater = false

        local radii = { 16, 32, 55, 85, 125, 175, 240, 340, 480, 680, 950, 1350 }
        local firstHit = nil
        for _, rad in ipairs(radii) do
            for i = 0, 23 do
                local ang = (i / 24) * TAU
                local wx = refPos.X + math.cos(ang) * rad
                local wz = refPos.Z + math.sin(ang) * rad
                local hit = workspace:Raycast(Vector3.new(wx, refPos.Y + 200, wz), Vector3.new(0, -450, 0), wrc)
                if hit and hit.Material == Enum.Material.Water then
                    firstHit = hit.Position
                    break
                end
            end
            if firstHit then break end
        end
        if not firstHit then return spots end

        -- Cari beberapa titik air di danau yang sama (terpisah min 18 stud)
        table.insert(spots, firstHit)
        for _ = 1, 60 do
            if #spots >= maxCrocs then break end
            local ang = rng:NextNumber(0, TAU)
            local dist = rng:NextNumber(16, 72)
            local cx = firstHit.X + math.cos(ang) * dist
            local cz = firstHit.Z + math.sin(ang) * dist
            local wy = waterAt(cx, cz, firstHit.Y)
            if wy then
                local cand = Vector3.new(cx, wy, cz)
                local ok = true
                for _, sp in ipairs(spots) do
                    if (sp - cand).Magnitude < 18 then ok = false; break end
                end
                if ok then table.insert(spots, cand) end
            end
        end
        return spots
    end

    local function buildLakeCrocodile(scale)
        local s = scale or rng:NextNumber(1.15, 1.48)
        local m = Instance.new("Model")
        m.Name = "KurooJurassicCroc3D"

        local C_BACK  = rgb(34, 48, 30)  -- Sisik lapis baja buaya hijau lumut gelap
        local C_MID   = rgb(52, 68, 42)
        local C_SCUTE = rgb(24, 34, 22)
        local C_BELLY = rgb(124, 118, 86)
        local C_EYE   = rgb(228, 178, 34)
        local C_TOOTH = rgb(232, 226, 204)

        local bodyParts, jawParts = {}, {}
        local function addP(list, cls, name, sz, col, mat, off, shape)
            local p = mkPart(m, cls, name, sz, col, mat, nil, shape)
            table.insert(list, { p = p, off = off })
            return p
        end

        -- Tubuh pipih berlapis sisik osteoderm mengapung di permukaan air danau
        local torso = addP(bodyParts, "Part", "Torso", Vector3.new(2.45 * s, 1.15 * s, 5.4 * s), C_MID, Enum.Material.Cobblestone, CFrame.new(0, 0, 0))
        m.PrimaryPart = torso
        addP(bodyParts, "Part", "Belly", Vector3.new(2.15 * s, 0.55 * s, 5.0 * s), C_BELLY, Enum.Material.Sand, CFrame.new(0, -0.55 * s, 0))
        -- 2 baris punggung osteoderm menonjol di atas air!
        for i = 0, 4 do
            local bz = -1.9 * s + i * 0.95 * s
            for _, side in ipairs({ -1, 1 }) do
                addP(bodyParts, "WedgePart", "BackScute" .. i, Vector3.new(0.46 * s, 0.42 * s, 0.72 * s), C_SCUTE, Enum.Material.Cobblestone, CFrame.new(side * 0.62 * s, 0.72 * s, bz) * CFrame.Angles(0, math.rad(180), 0))
            end
        end

        -- Kepala pipih + moncong panjang bergerigi + tonjolan mata mengintip di atas air!
        local head = addP(bodyParts, "Part", "Head", Vector3.new(1.85 * s, 0.85 * s, 1.85 * s), C_BACK, Enum.Material.Cobblestone, CFrame.new(0, 0.12 * s, -3.45 * s))
        addP(bodyParts, "WedgePart", "SnoutUp", Vector3.new(1.22 * s, 0.58 * s, 3.35 * s), C_BACK, Enum.Material.Cobblestone, CFrame.new(0, 0.14 * s, -5.85 * s))
        addP(bodyParts, "Part", "NoseTip", Vector3.new(1.18 * s, 0.48 * s, 0.72 * s), C_SCUTE, Enum.Material.Cobblestone, CFrame.new(0, 0.08 * s, -7.55 * s))
        for _, side in ipairs({ -1, 1 }) do
            addP(bodyParts, "Part", "EyeBump", Vector3.new(0.45 * s, 0.42 * s, 0.52 * s), C_SCUTE, Enum.Material.Cobblestone, CFrame.new(side * 0.62 * s, 0.62 * s, -3.65 * s))
            addP(bodyParts, "Part", "CrocEye", Vector3.new(0.18 * s, 0.24 * s, 0.26 * s), C_EYE, Enum.Material.Glass, CFrame.new(side * 0.80 * s, 0.64 * s, -3.72 * s), "Ellipsoid")
            -- 6 Gigi gerigi atas per sisi
            for ti = 1, 6 do
                local tz = -4.35 * s - (ti - 1) * 0.52 * s
                addP(bodyParts, "WedgePart", "CToothU" .. ti, Vector3.new(0.12 * s, 0.26 * s, 0.14 * s), C_TOOTH, Enum.Material.Marble, CFrame.new(side * 0.54 * s, -0.18 * s, tz) * CFrame.Angles(0, 0, math.rad(180)))
            end
        end

        -- Rahang bawah buaya berengsel (bisa menganga di air!)
        addP(jawParts, "Part", "CrocJaw", Vector3.new(1.15 * s, 0.36 * s, 4.15 * s), C_BELLY, Enum.Material.Sand, CFrame.new(0, -0.18 * s, -2.05 * s))

        -- 4 Kaki buaya mendayung di samping tubuh
        local legs = {}
        for _, dz in ipairs({ -1.75, 1.75 }) do
            for _, side in ipairs({ -1, 1 }) do
                local leg = mkPart(m, "Part", "CrocLeg", Vector3.new(1.35 * s, 0.45 * s, 0.65 * s), C_MID, Enum.Material.Cobblestone)
                local foot = mkPart(m, "WedgePart", "CrocFoot", Vector3.new(0.95 * s, 0.22 * s, 0.85 * s), C_SCUTE, Enum.Material.Slate)
                legs[#legs + 1] = { side = side, dz = dz * s, leg = leg, foot = foot }
            end
        end

        -- Ekor lapis baja 5 segmen beriak S-wave di air!
        local tail = {}
        local tDims = {
            { 1.75, 0.92, 2.0 }, { 1.35, 0.78, 1.9 }, { 0.98, 0.64, 1.8 }, { 0.64, 0.52, 1.7 }, { 0.34, 0.42, 1.6 }
        }
        for i, td in ipairs(tDims) do
            local seg = mkPart(m, "Part", "CrocTail" .. i, Vector3.new(td[1] * s, td[2] * s, td[3] * s), (i % 2 == 0) and C_BACK or C_MID, Enum.Material.Cobblestone)
            local fin = mkPart(m, "WedgePart", "CrocFin" .. i, Vector3.new(0.24 * s, td[2] * 0.62 * s, td[3] * 0.75 * s), C_SCUTE, Enum.Material.Cobblestone)
            tail[i] = { seg = seg, fin = fin, l = td[3] * s, h = td[2] * s }
        end

        return {
            Model = m, Scale = s, Head = head,
            BodyParts = bodyParts, JawParts = jawParts, Legs = legs, Tail = tail,
            Pos = Vector3.new(), WaterY = 0, Yaw = rng:NextNumber(0, TAU),
            Speed = rng:NextNumber(4.5, 7.2),
            Phase = rng:NextNumber(0, TAU),
            JawOpen = 0,
            RollAngle = 0,
            SinkOffset = 0,
            JawWorldPos = Vector3.new(),
            State = "patrol", -- "patrol" | "chase" | "attack"
            AttackStart = 0,
            AttackKilled = false,
            AttackHum = nil,
            AttackRoot = nil,
            AttackCooldownUntil = 0,
            Alerted = false,
            NextSnap = os.clock() + rng:NextNumber(5, 14),
            SnapUntil = 0,
            TurnTimer = rng:NextNumber(2, 6),
            TurnDir = 0,
        }
    end

    local function poseLakeCrocodile(cr, now)
        local s = cr.Scale
        local bob = math.sin(now * 2.1 + cr.Phase) * 0.12 * s
        local swayYaw = math.sin(cr.Phase) * math.rad(4.5)
        -- Duduk pas di garis air sehingga punggung sisik & mata buaya mengintip realistis di permukaan danau!
        local rootCF = CFrame.new(cr.Pos.X, cr.WaterY - 0.18 * s - cr.SinkOffset + bob, cr.Pos.Z)
            * CFrame.Angles(0, cr.Yaw + swayYaw, cr.RollAngle)

        for _, it in ipairs(cr.BodyParts) do it.p.CFrame = rootCF * it.off end

        local jawCF = rootCF * CFrame.new(0, -0.18 * s, -3.45 * s) * CFrame.Angles(-cr.JawOpen, 0, 0)
        for _, it in ipairs(cr.JawParts) do it.p.CFrame = jawCF * it.off end

        cr.JawWorldPos = (rootCF * CFrame.new(0, 0.05 * s, -5.4 * s)).Position

        for _, l in ipairs(cr.Legs) do
            local pad = math.sin(cr.Phase + (l.dz > 0 and math.pi or 0) + l.side) * math.rad(22)
            local lCF = rootCF * CFrame.new(l.side * 1.45 * s, -0.25 * s, l.dz) * CFrame.Angles(0, l.side * pad, l.side * math.rad(-14))
            l.leg.CFrame = lCF
            l.foot.CFrame = lCF * CFrame.new(l.side * 0.65 * s, -0.12 * s, -0.22 * s)
        end

        -- Gerakan ekor S-wave berenang di permukaan air!
        local prevCF = rootCF * CFrame.new(0, -0.04 * s, 2.65 * s)
        for i, ts in ipairs(cr.Tail) do
            local sw = math.sin(cr.Phase - i * 0.65) * math.rad(14 + i * 3.5)
            local segRot = prevCF * CFrame.Angles(0, sw, 0)
            ts.seg.CFrame = segRot * CFrame.new(0, 0, ts.l * 0.5)
            ts.fin.CFrame = segRot * CFrame.new(0, ts.h * 0.68, ts.l * 0.5) * CFrame.Angles(0, math.rad(180), 0)
            prevCF = segRot * CFrame.new(0, 0, ts.l * 0.90)
        end
    end

    local function stepLakeCrocodile(cr, dt, now, playerRoot, playerHum)
        if not cr.Model or not cr.Model.Parent then return end
        local pPos = (playerRoot and playerHum and playerHum.Health > 0) and playerRoot.Position or nil

        -- Cek apakah player sedang berada di dalam air danau
        local playerInWater = false
        if pPos then
            local st = playerHum:GetState()
            if st == Enum.HumanoidStateType.Swimming then
                playerInWater = true
            else
                local wy = waterAt(pPos.X, pPos.Z, cr.WaterY)
                if wy and pPos.Y <= wy + 3.4 then
                    playerInWater = true
                end
            end
        end

        local wantJaw = 0.02
        local wantSink = 0
        local swimRate = 3.6

        -- STATE 1: MENERKAM & DEATH ROLL DI AIR!
        if cr.State == "attack" then
            local elapsed = now - cr.AttackStart
            swimRate = 8.0
            if elapsed < 0.22 then
                wantJaw = math.rad(46)
                wantSink = 0
            elseif elapsed < 0.85 then
                wantJaw = math.rad(8)
                wantSink = 1.2 * cr.Scale
                cr.RollAngle = (elapsed - 0.22) * 11.5 -- Putaran Death Roll buaya!
                if not cr.AttackKilled then
                    cr.AttackKilled = true
                    playDinoSFX(cr.Head, "chomp", 1.0, 240)
                    spawnStompDust(cr.JawWorldPos, cr.Scale * 0.9)
                    J.CameraShake = math.max(J.CameraShake, 1.55)
                end
                if cr.AttackRoot and cr.AttackRoot.Parent and cr.AttackHum and cr.AttackHum.Health > 0 then
                    pcall(function()
                        cr.AttackRoot.CFrame = CFrame.new(cr.JawWorldPos) * CFrame.Angles(0, cr.Yaw, cr.RollAngle)
                        cr.AttackRoot.AssemblyLinearVelocity = Vector3.zero
                    end)
                end
            else
                if cr.AttackHum and cr.AttackHum.Parent and cr.AttackHum.Health > 0 then
                    pcall(function() cr.AttackHum.Health = 0 end)
                    notify("Jurassic Era", "Kamu diterkam Buaya Purba di dalam air!", 3)
                end
                cr.AttackHum, cr.AttackRoot = nil, nil
                cr.AttackCooldownUntil = now + 6.0
                cr.State = "patrol"
                cr.Alerted = false
                cr.RollAngle = 0
            end

        -- STATE 2: MENGEJAR PLAYER YANG MASUK AIR!
        elseif playerInWater and now >= cr.AttackCooldownUntil then
            local flatDist = Vector3.new(pPos.X - cr.Pos.X, 0, pPos.Z - cr.Pos.Z).Magnitude
            local jawDist  = Vector3.new(pPos.X - cr.JawWorldPos.X, 0, pPos.Z - cr.JawWorldPos.Z).Magnitude
            if flatDist <= 130 then
                cr.State = "chase"
                swimRate = 6.8
                if not cr.Alerted then
                    cr.Alerted = true
                    playDinoSFX(cr.Head, "croc", 0.9, 220)
                end
                if math.min(flatDist, jawDist) <= 8.5 then
                    cr.State = "attack"
                    cr.AttackStart = now
                    cr.AttackKilled = false
                    cr.AttackHum = playerHum
                    cr.AttackRoot = playerRoot
                else
                    local toP = Vector3.new(pPos.X - cr.Pos.X, 0, pPos.Z - cr.Pos.Z)
                    if toP.Magnitude > 0.4 then
                        local dir = toP.Unit
                        local wantYaw = math.atan2(-dir.X, -dir.Z)
                        local diff = (wantYaw - cr.Yaw + math.pi) % TAU - math.pi
                        cr.Yaw = cr.Yaw + math.clamp(diff, -3.6 * dt, 3.6 * dt)
                        local chaseSpd = 15.8 -- Lebih cepat dari berenang biasa agar menegangkan!
                        local fx, fz = -math.sin(cr.Yaw), -math.cos(cr.Yaw)
                        local nx = cr.Pos.X + fx * chaseSpd * dt
                        local nz = cr.Pos.Z + fz * chaseSpd * dt
                        local wy = waterAt(nx, nz, cr.WaterY)
                        if wy then
                            cr.Pos = Vector3.new(nx, wy, nz)
                            cr.WaterY = cr.WaterY + (wy - cr.WaterY) * math.min(dt * 8, 1)
                        end
                    end
                    wantJaw = (jawDist < 20) and math.rad(32) or math.rad(12)
                end
            else
                cr.State = "patrol"
                cr.Alerted = false
            end

        -- STATE 3: PATROLI TENANG DI PERMUKAAN DANAU
        else
            cr.State = "patrol"
            cr.Alerted = false
            cr.RollAngle = cr.RollAngle * math.max(0, 1 - dt * 6)
            cr.TurnTimer = cr.TurnTimer - dt
            if cr.TurnTimer <= 0 then
                cr.TurnTimer = rng:NextNumber(2.5, 6.0)
                cr.TurnDir = rng:NextNumber(-0.45, 0.45)
            end

            local fx, fz = -math.sin(cr.Yaw), -math.cos(cr.Yaw)
            local aheadY = waterAt(cr.Pos.X + fx * 9.5, cr.Pos.Z + fz * 9.5, cr.WaterY)
            if aheadY then
                cr.Yaw = cr.Yaw + cr.TurnDir * dt
                local nx = cr.Pos.X + fx * cr.Speed * dt
                local nz = cr.Pos.Z + fz * cr.Speed * dt
                local curY = waterAt(nx, nz, cr.WaterY)
                if curY then
                    cr.Pos = Vector3.new(nx, curY, nz)
                    cr.WaterY = cr.WaterY + (curY - cr.WaterY) * math.min(dt * 6, 1)
                else
                    cr.Yaw = cr.Yaw + 1.8 * dt
                end
            else
                cr.Yaw = cr.Yaw + 1.65 * dt
            end

            if now >= cr.NextSnap then
                cr.NextSnap = now + rng:NextNumber(8, 18)
                cr.SnapUntil = now + 1.4
                if pPos and (pPos - cr.Pos).Magnitude < 120 then
                    playDinoSFX(cr.Head, "croc", 0.55, 160)
                end
            end
            wantJaw = (now < cr.SnapUntil) and math.rad(28) or 0.02
        end

        cr.SinkOffset = cr.SinkOffset + (wantSink - cr.SinkOffset) * math.min(dt * 7, 1)
        cr.JawOpen = cr.JawOpen + (wantJaw - cr.JawOpen) * math.min(dt * 9, 1)
        cr.Phase = cr.Phase + dt * swimRate
        poseLakeCrocodile(cr, now)
    end

    function J.Stop()
        J.Token = J.Token + 1
        if J.Conn then J.Conn:Disconnect(); J.Conn = nil end
        if J.Folder then pcall(function() J.Folder:Destroy() end); J.Folder = nil end
        J.TRex = nil
        J.SmallDinos = {}
        J.Crocs = {}
        J.Pterodactyls = {}
        J.PollenPart = nil
        J.CameraShake = 0
    end

    function J.Start()
        J.Stop()
        local myToken = J.Token
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not root then return end

        J.Folder = Instance.new("Folder")
        J.Folder.Name = "KurooJurassicEra"
        J.Folder.Parent = workspace

        local pPos = root.Position
        J.UseTerrainOnly, J.TerrainInst = detectTerrainGround(pPos)

        -- Partikel spora/serbuk sari purba hangat melayang lembut di hutan Jurassic
        local pol = mkPart(J.Folder, "Part", "JurassicPollen", Vector3.new(90, 18, 90), rgb(245, 224, 152), Enum.Material.SmoothPlastic, CFrame.new(pPos + Vector3.new(0, 14, 0)))
        pol.Transparency = 1
        local pe = Instance.new("ParticleEmitter")
        pe.Texture = "rbxassetid://243660364"
        pe.Color = ColorSequence.new(rgb(255, 234, 164), rgb(210, 198, 124))
        pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(0.5, 0.36), NumberSequenceKeypoint.new(1, 0.06) })
        pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.25, 0.42), NumberSequenceKeypoint.new(1, 1) })
        pe.LightEmission = 0.5
        pe.Speed = NumberRange.new(1.2, 3.0)
        pe.Lifetime = NumberRange.new(4.0, 7.0)
        pe.Rate = isMobile and 20 or 38
        pe.SpreadAngle = Vector2.new(180, 180)
        pe.Parent = pol
        J.PollenPart = pol

        task.spawn(function()
            -- 1. SPAWN 1 T-REX RAKSASA SEBESAR GODZILLA (strict Terrain, 75..125 stud dari player!)
            local trexPos = nil
            for _, radRange in ipairs({ { 72, 115 }, { 48, 165 }, { 120, 260 } }) do
                if trexPos then break end
                for _ = 1, 28 do
                    local ang = rng:NextNumber(0, TAU)
                    local dist = rng:NextNumber(radRange[1], radRange[2])
                    local tx, tz = pPos.X + math.cos(ang) * dist, pPos.Z + math.sin(ang) * dist
                    local gy = groundAt(tx, tz, pPos.Y, true)
                    if gy and math.abs(gy - pPos.Y) < 48 then
                        trexPos = Vector3.new(tx, gy, tz)
                        break
                    end
                end
            end
            if not trexPos then
                trexPos = Vector3.new(pPos.X + 75, pPos.Y - 2, pPos.Z + 55)
            end
            if J.Token ~= myToken or not J.Folder or not J.Folder.Parent then return end

            local tr = buildColossalTRex(3.6) -- Skala Titan seukuran Godzilla!
            tr.Pos = trexPos
            tr.GroundY = trexPos.Y
            local dx, dz = pPos.X - trexPos.X, pPos.Z - trexPos.Z
            tr.Yaw = math.atan2(-dx, -dz)
            tr.Model.Parent = J.Folder
            poseTRex(tr, os.clock(), pPos)
            J.TRex = tr
            playDinoSFX(tr.Skull, "roar", 1.0, 560)

            -- 2. Spawn Kawanan Dino Kecil di sekitar Terrain (Velociraptor + Compsognathus -> ramai & hidup!)
            local raptorCount = isMobile and 4 or 6
            local compyCount  = isMobile and 3 or 5
            local smallList = {}
            for _ = 1, raptorCount do table.insert(smallList, "raptor") end
            for _ = 1, compyCount  do table.insert(smallList, "compy") end

            for _, kind in ipairs(smallList) do
                if J.Token ~= myToken or not J.Folder or not J.Folder.Parent then return end
                for _ = 1, 18 do
                    local ang = rng:NextNumber(0, TAU)
                    local dist = (kind == "compy") and rng:NextNumber(14, 78) or rng:NextNumber(22, 125)
                    local sx, sz = pPos.X + math.cos(ang) * dist, pPos.Z + math.sin(ang) * dist
                    local gy = groundAt(sx, sz, pPos.Y, true)
                    if gy and math.abs(gy - pPos.Y) < 42 then
                        local sd = buildSmallDino(kind)
                        sd.Pos = Vector3.new(sx, gy, sz)
                        sd.GroundY = gy
                        sd.Model.Parent = J.Folder
                        poseSmallDino(sd, os.clock())
                        J.SmallDinos[#J.SmallDinos + 1] = sd
                        break
                    end
                end
                task.wait()
            end

            -- 3. Spawn 3-4 Buaya Purba Raksasa (Sarcosuchus) berenang di danau terdekat!
            local crocSpots = findLakeSpotsForCrocs(pPos, isMobile and 3 or 4)
            for _, cPos in ipairs(crocSpots) do
                if J.Token ~= myToken or not J.Folder or not J.Folder.Parent then return end
                local cr = buildLakeCrocodile()
                cr.Pos = cPos
                cr.WaterY = cPos.Y
                cr.Model.Parent = J.Folder
                poseLakeCrocodile(cr, os.clock())
                J.Crocs[#J.Crocs + 1] = cr
                task.wait()
            end

            -- 4. Spawn 4-6 Pterodactyl terbang di langit purba
            local ptCount = isMobile and 4 or 6
            for i = 1, ptCount do
                if J.Token ~= myToken or not J.Folder or not J.Folder.Parent then return end
                local pt = buildPterodactyl(rng:NextNumber(1.15, 1.55), J.Folder)
                pt.OrbitAngle = ((i - 1) / ptCount) * TAU
                pt.RadiusX = 75 + (i - 1) * 44
                pt.RadiusZ = 82 + (i - 1) * 40
                pt.Altitude = 52 + (i - 1) * 14
                stepPterodactyl(pt, 0.016, os.clock(), pPos)
                J.Pterodactyls[#J.Pterodactyls + 1] = pt
            end

            -- 5. Sebar Pakis & Palem Purba Raksasa rapat di dekat player hingga 750 stud (0 celah melayang!)
            local fernRings = isMobile and {
                { 14, 85, 10 }, { 85, 280, 8 }, { 280, 720, 7 },
            } or {
                { 14, 85, 16 }, { 85, 280, 14 }, { 280, 720, 12 },
            }
            local placed = {}
            for _, rg in ipairs(fernRings) do
                for _ = 1, rg[3] do
                    if J.Token ~= myToken or not J.Folder or not J.Folder.Parent then return end
                    for _ = 1, 16 do
                        local ang = rng:NextNumber(0, TAU)
                        local dist = rng:NextNumber(rg[1], rg[2])
                        local fx, fz = pPos.X + math.cos(ang) * dist, pPos.Z + math.sin(ang) * dist
                        local gy = groundAt(fx, fz, pPos.Y, rg[2] > 100)
                        if gy then
                            local cand = Vector3.new(fx, gy, fz)
                            local okD = true
                            for _, ep in ipairs(placed) do
                                if (ep - cand).Magnitude < 12 then okD = false; break end
                            end
                            if okD then
                                table.insert(placed, cand)
                                buildPrehistoricFern(cand, rng:NextNumber(0, TAU), rng:NextNumber(1.0, 1.65), J.Folder)
                                break
                            end
                        end
                    end
                    task.wait()
                end
            end

            local distM = math.floor((trexPos - pPos).Magnitude)
            notify("Jurassic Era", string.format("1 T-Rex (%d stud) + %d Dino Kecil + %d Buaya Danau + %d Pterodactyl aktif!", distM, #J.SmallDinos, #J.Crocs, #J.Pterodactyls), 4)
        end)

        -- Loop animasi Heartbeat (T-Rex + Dino Kecil + Buaya Danau + Pterodactyl + getaran langkah)
        J.Conn = RunService.Heartbeat:Connect(function(dt)
            if J.Token ~= myToken or not J.Folder or not J.Folder.Parent then
                J.Stop()
                return
            end
            dt = math.min(dt, 0.08)
            local now = os.clock()
            local char = LocalPlayer.Character
            local r = char and char:FindFirstChild("HumanoidRootPart")
            local h = char and char:FindFirstChildOfClass("Humanoid")
            local curPos = r and r.Position or (J.TRex and J.TRex.Pos)

            if J.PollenPart and J.PollenPart.Parent and curPos then
                J.PollenPart.CFrame = CFrame.new(curPos.X, curPos.Y + 14, curPos.Z)
            end

            if J.TRex then
                stepTRex(J.TRex, dt, now, char, r, h)
            end

            for _, sd in ipairs(J.SmallDinos) do
                stepSmallDino(sd, dt, now, curPos)
            end

            for _, cr in ipairs(J.Crocs) do
                stepLakeCrocodile(cr, dt, now, r, h)
            end

            if curPos then
                for _, pt in ipairs(J.Pterodactyls) do
                    stepPterodactyl(pt, dt, now, curPos)
                end
            end

            -- Getaran halus kamera saat T-Rex melangkah dekat / mengaum
            if J.CameraShake > 0.01 then
                local cam = getCamera()
                if cam then
                    local amp = J.CameraShake * 0.45
                    cam.CFrame = cam.CFrame * CFrame.new(
                        rng:NextNumber(-amp, amp),
                        rng:NextNumber(-amp, amp),
                        0
                    )
                end
                J.CameraShake = math.max(0, J.CameraShake - dt * 3.8)
            end
        end)
    end

    return J
end)()
Season._StopJurassic = JurassicSys.Stop

-- ===== NEW YEAR 2027 SYSTEM: CUSTOM FESTIVAL BUILD + ROADS + RANDOM SNOWMEN + 3D FIREWORKS SHOW =====
local NewYear2027Sys = (function()
    local N = {
        Folder          = nil,
        BuildFolder     = nil,
        SnowmenFolder   = nil,
        FwFolder        = nil,
        Token           = 0,
        CachedData      = nil,
        TerrainUndo     = {},
        CinematicActive = false,
        CinematicToken  = 0,
        CinematicGui    = nil,
        CinematicMusic  = nil,
        SavedCamType    = nil,
        SavedFOV        = nil,
    }

    local HUTAN_PLACE_ID = 17577256698
    local CINEMATIC_BIND_NAME = "KurooNY2027CinematicCam"
    local CINEMATIC_DURATION  = 45.0
    local TAU = math.pi * 2
    local SoundService = game:GetService("SoundService")
    local TweenService = game:GetService("TweenService")
    local CoreGui = game:GetService("CoreGui")

    -- Daftar fallback audio jika assets/about_you.mp3 belum tersedia di repo/executor
    local ABOUT_YOU_FALLBACK_IDS = {
        "rbxassetid://1848354536", -- Relaxed / Nostalgic Cinematic (Roblox Official APM)
        "rbxassetid://1837849285", -- Emotional Piano Strings (Roblox Official APM)
    }

    local FW_COLORS = {
        Color3.fromRGB(255, 212, 68),   -- Emas Tahun Baru
        Color3.fromRGB(255, 72, 92),    -- Merah Festival
        Color3.fromRGB(68, 224, 255),   -- Cyan Neon
        Color3.fromRGB(178, 96, 255),   -- Ungu Royal
        Color3.fromRGB(84, 255, 146),   -- Zamrud Cerah
        Color3.fromRGB(255, 118, 214),  -- Pink Sakura
        Color3.fromRGB(255, 152, 56),   -- Oranye Hangat
    }

    local function stopCinematicMusic(instant)
        local snd = N.CinematicMusic
        N.CinematicMusic = nil
        if not snd then return end
        if instant then
            pcall(function() snd:Stop(); snd:Destroy() end)
        else
            pcall(function()
                TweenService:Create(snd, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Volume = 0 }):Play()
            end)
            task.delay(1.3, function()
                if snd and snd.Parent then pcall(function() snd:Stop(); snd:Destroy() end) end
            end)
        end
    end

    local function resolveAboutYouAsset()
        local getAsset = getcustomasset or getsynasset
        if not getAsset then return nil end

        -- 1. Cek file lokal di workspace executor terlebih dahulu (instan!)
        local localCandidates = {
            "KurooHUB/assets/about_you.mp3",
            "KurooHUB/assets/about_you.ogg",
            "KurooHUB/assets/about_you.wav",
            "about_you.mp3",
            "about_you.ogg",
            "about_you.wav",
        }
        if isfile then
            for _, path in ipairs(localCandidates) do
                local okEx, ex = pcall(isfile, path)
                if okEx and ex then
                    local okA, uri = pcall(getAsset, path)
                    if okA and type(uri) == "string" and #uri > 0 then
                        return uri
                    end
                end
            end
        end

        -- 2. Auto-download dari GitHub repo assets/about_you.mp3 (atau .ogg) & simpan cache lokal
        if writefile then
            local repoRaw = (KUROO_DATA_BASE and KUROO_DATA_BASE:gsub("/data$", ""))
                or "https://raw.githubusercontent.com/KurooNeko874/Universal-Script/main"
            if makefolder then
                pcall(function()
                    if not (isfolder and isfolder("KurooHUB")) then makefolder("KurooHUB") end
                    if not (isfolder and isfolder("KurooHUB/assets")) then makefolder("KurooHUB/assets") end
                end)
            end
            for _, ext in ipairs({ "mp3", "ogg" }) do
                local okDl, raw = pcall(function()
                    return game:HttpGet(repoRaw .. "/assets/about_you." .. ext)
                end)
                if okDl and type(raw) == "string" and #raw > 12000 and not raw:find("404: Not Found", 1, true) then
                    local savePath = "KurooHUB/assets/about_you." .. ext
                    local okW = pcall(writefile, savePath, raw)
                    if okW then
                        local okA, uri = pcall(getAsset, savePath)
                        if okA and type(uri) == "string" and #uri > 0 then
                            return uri
                        end
                    end
                end
            end
        end
        return nil
    end

    local function startAboutYouMusic(cinTok)
        stopCinematicMusic(true)
        if not SeasonAudio.IsEnabled() then return end
        local targetVol = math.clamp(SeasonAudio.GetVolume() * 1.45, 0.25, 1.0)

        task.spawn(function()
            local customUri = resolveAboutYouAsset()
            if N.CinematicToken ~= cinTok or not N.CinematicActive then return end

            local function tryPlayId(soundId)
                local snd = Instance.new("Sound")
                snd.Name = "KurooNY2027_AboutYou"
                snd.SoundId = soundId
                snd.Looped = false
                snd.Volume = 0
                snd.Parent = SoundService
                pcall(function() snd:Play() end)
                return snd
            end

            if customUri then
                local snd = tryPlayId(customUri)
                N.CinematicMusic = snd
                pcall(function()
                    TweenService:Create(snd, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Volume = targetVol }):Play()
                end)
                return
            end

            -- Fallback aman jika file assets/about_you.mp3 belum diupload ke GitHub / workspace
            for _, sid in ipairs(ABOUT_YOU_FALLBACK_IDS) do
                if N.CinematicToken ~= cinTok or not N.CinematicActive then return end
                local snd = tryPlayId(sid)
                local t0 = os.clock()
                while not snd.IsLoaded and (os.clock() - t0) < 2.2 do
                    if N.CinematicToken ~= cinTok or not N.CinematicActive then
                        pcall(function() snd:Stop(); snd:Destroy() end)
                        return
                    end
                    task.wait(0.08)
                end
                if snd.IsLoaded and snd.TimeLength > 1 then
                    N.CinematicMusic = snd
                    pcall(function()
                        TweenService:Create(snd, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Volume = targetVol }):Play()
                    end)
                    return
                else
                    pcall(function() snd:Stop(); snd:Destroy() end)
                end
            end
        end)
    end

    function N.StopCinematic(instant, resumeAmbient)
        local wasActive = N.CinematicActive
        N.CinematicActive = false
        N.CinematicToken = N.CinematicToken + 1

        pcall(function() RunService:UnbindFromRenderStep(CINEMATIC_BIND_NAME) end)
        stopCinematicMusic(instant == true)

        if N.CinematicGui then
            local g = N.CinematicGui
            N.CinematicGui = nil
            pcall(function() g:Destroy() end)
        end

        if wasActive then
            -- Matikan Cinematic Border + kembalikan kamera normal pemain
            pcall(function() VisualEnv.SetCinematicBorder(false, instant == true) end)
            if Season._SyncCinematicBorderUI then pcall(Season._SyncCinematicBorderUI, false) end

            local cam = getCamera()
            if cam then
                pcall(function()
                    cam.CameraType = N.SavedCamType or Enum.CameraType.Custom
                    if N.SavedFOV then cam.FieldOfView = N.SavedFOV end
                    local char = LocalPlayer.Character
                    local hum = char and char:FindFirstChildOfClass("Humanoid")
                    if hum then cam.CameraSubject = hum end
                end)
            end
            N.SavedCamType = nil
            N.SavedFOV = nil

            if resumeAmbient and activeSeasonMode == "New Year 2027" then
                SeasonAudio.Play("NewYearNight")
            end
        end
    end

    local function restorePaintedTerrain()
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain and #N.TerrainUndo > 0 then
            for i = #N.TerrainUndo, 1, -1 do
                local u = N.TerrainUndo[i]
                pcall(function()
                    terrain:WriteVoxels(u.reg, 4, u.mats, u.occs)
                end)
            end
        end
        table.clear(N.TerrainUndo)
    end

    function N.Stop(instant)
        N.Token = N.Token + 1
        N.StopCinematic(instant == true, false)
        if N.Folder then
            pcall(function() N.Folder:Destroy() end)
            N.Folder = nil
            N.BuildFolder = nil
            N.SnowmenFolder = nil
            N.FwFolder = nil
        end
        restorePaintedTerrain()
    end

    local function loadBuildData()
        if N.CachedData then return N.CachedData end

        -- 1. Utamakan ambil dari GitHub data/newyear2027_hutan.json (compact JSON ~360KB, cepat di-decode C++)
        if KUROO_DATA_BASE then
            local ok, decoded = pcall(function()
                local raw = game:HttpGet(KUROO_DATA_BASE .. "/newyear2027_hutan.json")
                if type(raw) == "string" and #raw > 50 then
                    return HttpService:JSONDecode(raw)
                end
            end)
            if ok and type(decoded) == "table" and type(decoded.P) == "table" then
                N.CachedData = decoded
                return decoded
            end
        end

        -- 2. Fallback file lokal executor (jika testing offline / sebelum CDN update)
        if isfile and readfile then
            local okDraft, draft = pcall(function()
                if isfile("KurooBuilder_Drafts/NewYear2027_Hutan.json") then
                    return HttpService:JSONDecode(readfile("KurooBuilder_Drafts/NewYear2027_Hutan.json"))
                end
            end)
            if okDraft and type(draft) == "table" and type(draft.Parts) == "table" then
                N.CachedData = draft
                return draft
            end
        end
        return nil
    end

    -- Cat jalan festival per chunk 32 stud (super cepat + 100% bisa di-undo bersih saat Reset Season!)
    local function applyTerrainStrokesChunked(strokes, matPalette, myToken)
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if not terrain or not strokes or #strokes == 0 then return end

        local CHUNK = 32
        local chunkBuckets = {}
        local chunkOrder = {}

        for i = 1, #strokes do
            local st = strokes[i]
            local sx, sy, sz, sr, smat
            if st[1] ~= nil then
                sx, sy, sz, sr = st[1], st[2], st[3], st[4] or 12
                local mName = matPalette and matPalette[st[5]] or "Ground"
                smat = Enum.Material[mName] or Enum.Material.Ground
            else
                sx, sy, sz, sr = st.x, st.y, st.z, st.r or 12
                smat = Enum.Material[st.mat or "Ground"] or Enum.Material.Ground
            end
            sr = math.clamp(sr, 4, 28)

            local x0 = math.floor((sx - sr) / CHUNK) * CHUNK
            local x1 = math.floor((sx + sr) / CHUNK) * CHUNK
            local y0 = math.floor((sy - sr) / CHUNK) * CHUNK
            local y1 = math.floor((sy + sr) / CHUNK) * CHUNK
            local z0 = math.floor((sz - sr) / CHUNK) * CHUNK
            local z1 = math.floor((sz + sr) / CHUNK) * CHUNK

            local rec = { x = sx, y = sy, z = sz, rSq = sr * sr, mat = smat }
            for cx = x0, x1, CHUNK do
                for cy = y0, y1, CHUNK do
                    for cz = z0, z1, CHUNK do
                        local key = cx .. ":" .. cy .. ":" .. cz
                        local bucket = chunkBuckets[key]
                        if not bucket then
                            bucket = { cx = cx, cy = cy, cz = cz, list = {} }
                            chunkBuckets[key] = bucket
                            chunkOrder[#chunkOrder + 1] = bucket
                        end
                        bucket.list[#bucket.list + 1] = rec
                    end
                end
            end
        end

        for idx, bucket in ipairs(chunkOrder) do
            if N.Token ~= myToken then return end
            local reg = Region3.new(
                Vector3.new(bucket.cx, bucket.cy, bucket.cz),
                Vector3.new(bucket.cx + CHUNK, bucket.cy + CHUNK, bucket.cz + CHUNK)
            ):ExpandToGrid(4)

            local okRead, mats, occs = pcall(function()
                return terrain:ReadVoxels(reg, 4)
            end)
            if okRead and mats and occs then
                local sz = mats.Size
                local minCorner = reg.CFrame.Position - reg.Size * 0.5
                local list = bucket.list
                local nList = #list
                local origCopyM, origCopyO = nil, nil
                local changed = false

                for x = 1, sz.X do
                    local vx = minCorner.X + (x - 0.5) * 4
                    for y = 1, sz.Y do
                        local vy = minCorner.Y + (y - 0.5) * 4
                        for z = 1, sz.Z do
                            local curM = mats[x][y][z]
                            local curO = occs[x][y][z]
                            if curM ~= Enum.Material.Air and curM ~= Enum.Material.Water and curO > 0.05 then
                                local vz = minCorner.Z + (z - 0.5) * 4
                                local targetMat = nil
                                for k = 1, nList do
                                    local st = list[k]
                                    local dx, dy, dz = vx - st.x, vy - st.y, vz - st.z
                                    if (dx * dx + dy * dy + dz * dz) <= st.rSq then
                                        targetMat = st.mat
                                    end
                                end
                                if targetMat and targetMat ~= curM then
                                    if not origCopyM then
                                        -- Snapshot voxel asli chunk tepat sebelum diubah pertama kali
                                        origCopyM, origCopyO = {}, {}
                                        for ax = 1, sz.X do
                                            origCopyM[ax], origCopyO[ax] = {}, {}
                                            for ay = 1, sz.Y do
                                                origCopyM[ax][ay], origCopyO[ax][ay] = {}, {}
                                                for az = 1, sz.Z do
                                                    origCopyM[ax][ay][az] = mats[ax][ay][az]
                                                    origCopyO[ax][ay][az] = occs[ax][ay][az]
                                                end
                                            end
                                        end
                                        origCopyM.Size = sz
                                        origCopyO.Size = sz
                                    end
                                    mats[x][y][z] = targetMat
                                    changed = true
                                end
                            end
                        end
                    end
                end

                if changed then
                    table.insert(N.TerrainUndo, { reg = reg, mats = origCopyM, occs = origCopyO })
                    pcall(function() terrain:WriteVoxels(reg, 4, mats, occs) end)
                end
            end

            if idx % 4 == 0 then task.wait() end
        end
    end

    -- Spawn semua 5.833 part bangunan custom New Year 2027 secara chunked (0 freeze!)
    local function spawnBuildParts(data, parentFolder, myToken)
        local rad = math.rad
        local newV3 = Vector3.new
        local newCF = CFrame.new
        local cfAng = CFrame.Angles
        local rgb = Color3.fromRGB
        local batchSize = isMobile and 65 or 100

        local function createSignGui(part, text)
            local sg = Instance.new("SurfaceGui")
            sg.Name = "KurooSignGui"
            sg.Face = Enum.NormalId.Front
            sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
            sg.PixelsPerStud = 38
            sg.Parent = part
            local lbl = Instance.new("TextLabel")
            lbl.Name = "SignLabel"
            lbl.Size = UDim2.fromScale(1, 1)
            lbl.BackgroundTransparency = 1
            lbl.Font = Enum.Font.GothamBlack
            lbl.TextScaled = true
            lbl.TextColor3 = rgb(255, 216, 86)
            lbl.TextStrokeTransparency = 0.2
            lbl.Text = tostring(text)
            lbl.Parent = sg
        end

        if type(data.P) == "table" then
            -- Format compact JSON (palette-indexed)
            local C, M, K, P = data.C, data.M, data.K, data.P
            local matEnums = {}
            for i = 1, #M do
                matEnums[i] = Enum.Material[M[i]] or Enum.Material.SmoothPlastic
            end
            local colObjs = {}
            for i = 1, #K do
                local kc = K[i]
                colObjs[i] = rgb(kc[1], kc[2], kc[3])
            end

            for i = 1, #P do
                if N.Token ~= myToken or not parentFolder or not parentFolder.Parent then return end
                local r = P[i]
                local cls = C[r[1]] or "Part"
                local p = Instance.new(cls)
                p.Anchored = true
                p.TopSurface = Enum.SurfaceType.Smooth
                p.BottomSurface = Enum.SurfaceType.Smooth
                p.Material = matEnums[r[2]] or Enum.Material.SmoothPlastic
                p.Color = colObjs[r[3]] or rgb(200, 200, 200)
                p.Size = newV3(r[10], r[11], r[12])
                p.CFrame = newCF(r[4], r[5], r[6]) * cfAng(rad(r[7]), rad(r[8]), rad(r[9]))

                local flags = r[13] or 0
                local noCollide = (flags % 2) >= 1
                local hasCyl    = (math.floor(flags / 2) % 2) >= 1
                local isBall    = (math.floor(flags / 4) % 2) >= 1
                local isCylShp  = (math.floor(flags / 8) % 2) >= 1

                p.CanCollide = not noCollide
                if cls == "Part" then
                    if isBall then p.Shape = Enum.PartType.Ball
                    elseif isCylShp then p.Shape = Enum.PartType.Cylinder end
                end
                if hasCyl then
                    Instance.new("CylinderMesh", p)
                end

                local opt = r[14]
                if opt then
                    if opt.sh and cls == "Part" then
                        pcall(function() p.Shape = Enum.PartType[opt.sh] end)
                    end
                    if opt.tr then p.Transparency = opt.tr end
                    if opt.sm then
                        local smd = opt.sm
                        local sm = Instance.new("SpecialMesh")
                        pcall(function() sm.MeshType = Enum.MeshType[smd[1]] end)
                        if smd[2] and #smd[2] > 0 then pcall(function() sm.MeshId = smd[2] end) end
                        if smd[3] and #smd[3] > 0 then pcall(function() sm.TextureId = smd[3] end) end
                        sm.Scale = newV3(smd[4] or 1, smd[5] or 1, smd[6] or 1)
                        sm.Parent = p
                    end
                    if opt.pl then
                        local pld = opt.pl
                        local pl = Instance.new("PointLight")
                        pl.Brightness = pld[1] or 1.8
                        pl.Range = pld[2] or 26
                        pl.Color = rgb(pld[3] or 255, pld[4] or 214, pld[5] or 132)
                        pl.Parent = p
                    end
                    if opt.txt then
                        createSignGui(p, opt.txt)
                    end
                end

                p.Parent = parentFolder
                if i % batchSize == 0 then task.wait() end
            end
        elseif type(data.Parts) == "table" then
            -- Fallback format raw draft JSON
            local SAFE_CLS = { Part = "Part", WedgePart = "WedgePart", CornerWedgePart = "CornerWedgePart", TrussPart = "TrussPart", Seat = "Seat" }
            for i, e in ipairs(data.Parts) do
                if N.Token ~= myToken or not parentFolder or not parentFolder.Parent then return end
                local cls = SAFE_CLS[e.c] or "Part"
                local p = Instance.new(cls)
                p.Anchored = true
                p.TopSurface = Enum.SurfaceType.Smooth
                p.BottomSurface = Enum.SurfaceType.Smooth
                p.Material = Enum.Material[e.mat] or Enum.Material.SmoothPlastic
                p.Color = rgb(e.col[1], e.col[2], e.col[3])
                p.Size = newV3(e.s[1], e.s[2], e.s[3])
                p.CFrame = newCF(e.p[1], e.p[2], e.p[3]) * cfAng(rad(e.r[1]), rad(e.r[2]), rad(e.r[3]))
                p.Transparency = e.tr or 0
                p.CanCollide = (e.cc ~= false)
                if e.sh and cls == "Part" then pcall(function() p.Shape = Enum.PartType[e.sh] end) end
                if e.cm then Instance.new("CylinderMesh", p) end
                if e.sm then
                    local sm = Instance.new("SpecialMesh")
                    pcall(function() sm.MeshType = Enum.MeshType[e.sm.mt] end)
                    if e.sm.id and #e.sm.id > 0 then pcall(function() sm.MeshId = e.sm.id end) end
                    if e.sm.tx and #e.sm.tx > 0 then pcall(function() sm.TextureId = e.sm.tx end) end
                    if e.sm.sc then sm.Scale = newV3(e.sm.sc[1], e.sm.sc[2], e.sm.sc[3]) end
                    sm.Parent = p
                end
                if e.pl then
                    local pl = Instance.new("PointLight")
                    pl.Brightness, pl.Range = e.pl.b, e.pl.rg
                    pl.Color = rgb(e.pl.col[1], e.pl.col[2], e.pl.col[3])
                    pl.Parent = p
                end
                if e.txt then createSignGui(p, e.txt) end
                p.Parent = parentFolder
                if i % batchSize == 0 then task.wait() end
            end
        end
    end

    -- Peluncur Kembang Api 3D Malam Tahun Baru 2027 (roket + ledakan 2-layer + asap smoke_main.dds + flash + SFX 3D)
    local function launchFirework(originPos, myToken)
        task.spawn(function()
            if N.Token ~= myToken or not N.FwFolder or not N.FwFolder.Parent then return end
            local col1 = FW_COLORS[math.random(1, #FW_COLORS)]
            local col2 = FW_COLORS[math.random(1, #FW_COLORS)]

            local rocket = Instance.new("Part")
            rocket.Name = "KurooNY2027Firework"
            rocket.Size = Vector3.new(0.6, 1.5, 0.6)
            rocket.Color = col1
            rocket.Material = Enum.Material.Neon
            rocket.Anchored = true
            rocket.CanCollide = false
            rocket.CanTouch = false
            rocket.CanQuery = false
            rocket.CFrame = CFrame.new(originPos + Vector3.new(0, 2.6, 0))
            rocket.Parent = N.FwFolder

            local trail = Instance.new("ParticleEmitter")
            trail.Color = ColorSequence.new(Color3.fromRGB(255, 240, 175), col1)
            trail.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.72), NumberSequenceKeypoint.new(1, 0.05) })
            trail.LightEmission = 1
            trail.Speed = NumberRange.new(2, 6)
            trail.Lifetime = NumberRange.new(0.35, 0.72)
            trail.Rate = 60
            trail.Parent = rocket

            local targetH = math.random(68, 118)
            local driftX = (math.random() - 0.5) * 24
            local driftZ = (math.random() - 0.5) * 24
            local dur = 1.15 + math.random() * 0.35
            local t0 = os.clock()
            while os.clock() - t0 < dur and rocket.Parent and N.Token == myToken do
                local a = (os.clock() - t0) / dur
                local ease = 1 - (1 - a) * (1 - a)
                rocket.CFrame = CFrame.new(
                    originPos.X + driftX * ease,
                    originPos.Y + 2.6 + targetH * ease,
                    originPos.Z + driftZ * ease
                )
                RunService.Heartbeat:Wait()
            end
            if not rocket.Parent or N.Token ~= myToken then
                pcall(function() rocket:Destroy() end)
                return
            end

            trail.Enabled = false
            rocket.Transparency = 1

            -- Layer 1: Ledakan bintang kembang api utama (chrysanthemum)
            local burst = Instance.new("ParticleEmitter")
            burst.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
                ColorSequenceKeypoint.new(0.25, col1),
                ColorSequenceKeypoint.new(1, col2),
            })
            burst.Size = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1.45),
                NumberSequenceKeypoint.new(0.55, 0.9),
                NumberSequenceKeypoint.new(1, 0.05),
            })
            burst.LightEmission = 1
            burst.Speed = NumberRange.new(28, 62)
            burst.Drag = 2.3
            burst.Acceleration = Vector3.new(0, -17, 0)
            burst.SpreadAngle = Vector2.new(180, 180)
            burst.Lifetime = NumberRange.new(1.25, 2.25)
            burst.Rate = 0
            burst.Parent = rocket
            burst:Emit(isMobile and 70 or 115)

            -- Layer 2: Cincin percikan emas bagian dalam
            local inner = Instance.new("ParticleEmitter")
            inner.Color = ColorSequence.new(Color3.fromRGB(255, 246, 200), Color3.fromRGB(255, 202, 72))
            inner.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0.04) })
            inner.LightEmission = 1
            inner.Speed = NumberRange.new(12, 26)
            inner.Drag = 2.6
            inner.Acceleration = Vector3.new(0, -14, 0)
            inner.SpreadAngle = Vector2.new(180, 180)
            inner.Lifetime = NumberRange.new(0.9, 1.55)
            inner.Rate = 0
            inner.Parent = rocket
            inner:Emit(isMobile and 30 or 50)

            -- Layer 3: Asap kembang api volumetrik halus (smoke_main.dds)
            local smoke = Instance.new("ParticleEmitter")
            smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
            smoke.Color = ColorSequence.new(Color3.fromRGB(220, 224, 236), Color3.fromRGB(140, 148, 168))
            smoke.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1),
                NumberSequenceKeypoint.new(0.2, 0.58),
                NumberSequenceKeypoint.new(0.65, 0.78),
                NumberSequenceKeypoint.new(1, 1),
            })
            smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 6), NumberSequenceKeypoint.new(1, 22) })
            smoke.LightInfluence = 0.85
            smoke.Speed = NumberRange.new(4, 12)
            smoke.Drag = 2.2
            smoke.Acceleration = Vector3.new(2.2, 1.2, -1.4)
            smoke.Rotation = NumberRange.new(0, 360)
            smoke.RotSpeed = NumberRange.new(-25, 25)
            smoke.SpreadAngle = Vector2.new(180, 180)
            smoke.Lifetime = NumberRange.new(2.2, 3.6)
            smoke.Rate = 0
            smoke.Parent = rocket
            smoke:Emit(isMobile and 6 or 12)

            -- Kilatan cahaya langit
            local flash = Instance.new("PointLight")
            flash.Color = col1
            flash.Brightness = 5.5
            flash.Range = 60
            flash.Parent = rocket

            -- Suara ledakan kembang api 3D (mengikuti toggle & volume Suara Musim; lebih lembut saat Cinematic agar lagu About You jernih!)
            if SeasonAudio.IsEnabled() then
                local mult = N.CinematicActive and 0.42 or 1.35
                local vol = math.clamp(SeasonAudio.GetVolume() * mult, 0, 1.2)
                if vol > 0.02 then
                    local boom = Instance.new("Sound")
                    boom.SoundId = "rbxassetid://12222084"
                    boom.Volume = vol
                    boom.PlaybackSpeed = 0.88 + math.random() * 0.42
                    boom.RollOffMaxDistance = 540
                    boom.RollOffMinDistance = 45
                    boom.Parent = rocket
                    pcall(function() boom:Play() end)
                end
            end

            task.delay(0.4, function()
                if flash and flash.Parent then flash.Brightness = 0 end
            end)
            task.delay(3.8, function()
                if rocket and rocket.Parent then pcall(function() rocket:Destroy() end) end
            end)
        end)
    end

    -- Spawn Manusia Salju 3D acak seperti Winter (strict Terrain-only, anti nabrak bangunan/jalan festival!)
    local function spawnRandomSnowmen(myToken)
        if not XmasZoo or not XmasZoo.BuildSnowman then return end
        local folder = N.SnowmenFolder
        if not folder or not folder.Parent then return end

        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local cam = getCamera()
        local center = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 30, 0)
        local useTerrainOnly, terrainInst = detectTerrainGround(center)

        local excludeList = { folder }
        if N.BuildFolder then table.insert(excludeList, N.BuildFolder) end
        if N.FwFolder then table.insert(excludeList, N.FwFolder) end
        if weatherPart then table.insert(excludeList, weatherPart) end
        if Snow3D.folder then table.insert(excludeList, Snow3D.folder) end
        if char then table.insert(excludeList, char) end

        local buildOverlap = OverlapParams.new()
        buildOverlap.FilterType = Enum.RaycastFilterType.Include
        buildOverlap.FilterDescendantsInstances = N.BuildFolder and { N.BuildFolder } or {}

        local smRings = isMobile and {
            { rMin = 18,   rMax = 95,   quota = 6,  minSep = 14, high = false },
            { rMin = 95,   rMax = 320,  quota = 7,  minSep = 18, high = true  },
            { rMin = 320,  rMax = 900,  quota = 8,  minSep = 22, high = true  },
            { rMin = 900,  rMax = 1500, quota = 7,  minSep = 24, high = true  },
            { rMin = 1500, rMax = 2000, quota = 7,  minSep = 24, high = true  },
        } or {
            { rMin = 18,   rMax = 95,   quota = 10, minSep = 14, high = false },
            { rMin = 95,   rMax = 320,  quota = 12, minSep = 18, high = true  },
            { rMin = 320,  rMax = 900,  quota = 14, minSep = 22, high = true  },
            { rMin = 900,  rMax = 1500, quota = 10, minSep = 24, high = true  },
            { rMin = 1500, rMax = 2000, quota = 10, minSep = 24, high = true  },
        }

        local placed = {}
        local rayOps = 0
        for _, ring in ipairs(smRings) do
            local ringPlaced = 0
            local attempts = 0
            local maxAttempts = ring.quota * 16
            while ringPlaced < ring.quota and attempts < maxAttempts do
                if N.Token ~= myToken or not folder.Parent then return end
                attempts = attempts + 1
                rayOps = rayOps + 1

                local angle = math.random() * TAU
                local u = math.random()
                local dist = math.sqrt(ring.rMin * ring.rMin + u * (ring.rMax * ring.rMax - ring.rMin * ring.rMin))
                local rx = center.X + math.cos(angle) * dist
                local rz = center.Z + math.sin(angle) * dist

                local hit = findGroundHitSmart(rx, rz, center.Y, excludeList, ring.high, 0.62, useTerrainOnly, terrainInst)
                if hit and hit.Material ~= Enum.Material.Pavement and hit.Material ~= Enum.Material.Ground then
                    local okSpot = true
                    for _, p in ipairs(placed) do
                        if (p - hit.Position).Magnitude < ring.minSep then
                            okSpot = false
                            break
                        end
                    end
                    -- Jangan spawn di dalam stand/pagar/panggung/bangunan NewYear 2027!
                    if okSpot and N.BuildFolder then
                        local okOv, hits = pcall(function()
                            return workspace:GetPartBoundsInBox(
                                CFrame.new(hit.Position + Vector3.new(0, 3.4, 0)),
                                Vector3.new(6.0, 6.6, 6.0),
                                buildOverlap
                            )
                        end)
                        if okOv and hits and #hits > 0 then
                            okSpot = false
                        end
                    end
                    if okSpot then
                        placed[#placed + 1] = hit.Position
                        ringPlaced = ringPlaced + 1
                        local dx, dz = center.X - hit.Position.X, center.Z - hit.Position.Z
                        local yaw = math.atan2(-dx, -dz) + (math.random() - 0.5)
                        XmasZoo.BuildSnowman(hit.Position, yaw, folder)
                    end
                end
                if rayOps % 16 == 0 then task.wait() end
            end
        end
    end

    -- ========================================================================
    -- CAMERA CINEMATIC 45 DETIK NEW YEAR 2027 + CINEMATIC BORDER + ABOUT YOU
    -- ========================================================================
    local function startCinematic(loadedBuild, launchers, myToken)
        if N.Token ~= myToken then return end
        local cam = getCamera()
        if not cam then return end

        N.StopCinematic(true, false)
        N.CinematicActive = true
        N.CinematicToken = N.CinematicToken + 1
        local cinTok = N.CinematicToken

        N.SavedCamType = cam.CameraType
        N.SavedFOV = cam.FieldOfView

        -- Nyalakan Cinematic Border (wajib aktif selama 45 detik cinematic!) + hentikan angin sementara agar lagu jelas
        SeasonAudio.Stop(false)
        pcall(function() VisualEnv.SetCinematicBorder(true, false) end)
        if Season._SyncCinematicBorderUI then pcall(Season._SyncCinematicBorderUI, true) end

        -- Mulai lagu "About You"
        startAboutYouMusic(cinTok)

        -- Overlay halus: fade transisi antar-shot, judul sinematik, & tombol Skip kecil di bar hitam bawah
        local gui = Instance.new("ScreenGui")
        gui.Name = "KurooNY2027CinematicUI"
        gui.IgnoreGuiInset = true
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 2
        local okP = pcall(function() gui.Parent = CoreGui end)
        if not okP or not gui.Parent then
            pcall(function() gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end)
        end
        N.CinematicGui = gui

        local fadeFrame = Instance.new("Frame")
        fadeFrame.Name = "FadeCurtain"
        fadeFrame.Size = UDim2.fromScale(1, 1)
        fadeFrame.BackgroundColor3 = Color3.new(0, 0, 0)
        fadeFrame.BackgroundTransparency = 0
        fadeFrame.BorderSizePixel = 0
        fadeFrame.Active = false
        fadeFrame.ZIndex = 1
        fadeFrame.Parent = gui

        local titleLbl = Instance.new("TextLabel")
        titleLbl.Name = "TitleMain"
        titleLbl.Size = UDim2.new(0.86, 0, 0, 52)
        titleLbl.AnchorPoint = Vector2.new(0.5, 0.5)
        titleLbl.Position = UDim2.new(0.5, 0, 0.44, 0)
        titleLbl.BackgroundTransparency = 1
        titleLbl.Font = Enum.Font.GothamBlack
        titleLbl.Text = "✦  NEW YEAR 2027  ✦"
        titleLbl.TextColor3 = Color3.fromRGB(255, 226, 134)
        titleLbl.TextStrokeColor3 = Color3.fromRGB(10, 14, 26)
        titleLbl.TextStrokeTransparency = 0.35
        titleLbl.TextSize = isMobile and 26 or 38
        titleLbl.TextTransparency = 1
        titleLbl.ZIndex = 3
        titleLbl.Parent = gui

        local subLbl = Instance.new("TextLabel")
        subLbl.Name = "TitleSub"
        subLbl.Size = UDim2.new(0.8, 0, 0, 26)
        subLbl.AnchorPoint = Vector2.new(0.5, 0.5)
        subLbl.Position = UDim2.new(0.5, 0, 0.505, 0)
        subLbl.BackgroundTransparency = 1
        subLbl.Font = Enum.Font.GothamMedium
        subLbl.Text = "Winter Night Festival"
        subLbl.TextColor3 = Color3.fromRGB(224, 236, 255)
        subLbl.TextStrokeColor3 = Color3.fromRGB(8, 12, 22)
        subLbl.TextStrokeTransparency = 0.45
        subLbl.TextSize = isMobile and 14 or 18
        subLbl.TextTransparency = 1
        subLbl.ZIndex = 3
        subLbl.Parent = gui

        local skipBtn = Instance.new("TextButton")
        skipBtn.Name = "SkipBtn"
        skipBtn.Size = UDim2.fromOffset(108, 28)
        skipBtn.AnchorPoint = Vector2.new(1, 1)
        skipBtn.Position = UDim2.new(1, -18, 1, -12)
        skipBtn.BackgroundColor3 = Color3.fromRGB(20, 22, 30)
        skipBtn.BackgroundTransparency = 0.35
        skipBtn.BorderSizePixel = 0
        skipBtn.Font = Enum.Font.GothamBold
        skipBtn.Text = "Skip  »"
        skipBtn.TextColor3 = Color3.fromRGB(232, 238, 250)
        skipBtn.TextSize = 12
        skipBtn.ZIndex = 5
        skipBtn.Parent = gui
        Instance.new("UICorner", skipBtn).CornerRadius = UDim.new(0, 6)
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(255, 214, 110)
        stroke.Transparency = 0.55
        stroke.Thickness = 1
        stroke.Parent = skipBtn

        skipBtn.MouseButton1Click:Connect(function()
            N.StopCinematic(false, true)
        end)

        -- 6 Shot sinematik mulus (total tepat 45.0 detik!) menampilkan seluruh landmark Festival New Year 2027
        local shots
        if loadedBuild then
            shots = {
                -- Shot 1 (0.0 - 7.5s): Gerbang Utama "WELCOME 2027" + langit malam & kembang api pembuka
                {
                    dur = 7.5,
                    p0 = Vector3.new(72, 46, -1052),  p1 = Vector3.new(14, 41, -1089),
                    l0 = Vector3.new(37, 41, -1070),  l1 = Vector3.new(-18, 40, -1140),
                    fov0 = 66, fov1 = 60,
                },
                -- Shot 2 (7.5 - 15.5s): Air Mancur Batu 4 Tingkat bercahaya & Pohon Sakura salju malam
                {
                    dur = 8.0,
                    p0 = Vector3.new(-42, 43, -1298), p1 = Vector3.new(-92, 47, -1258),
                    l0 = Vector3.new(-70, 38, -1274), l1 = Vector3.new(-90, 45, -1222),
                    fov0 = 62, fov1 = 58,
                },
                -- Shot 3 (15.5 - 23.0s): Pasar Malam, Stand Jualan, Lampion & Area Kafe Barat
                {
                    dur = 7.5,
                    p0 = Vector3.new(-120, 44, -1104), p1 = Vector3.new(-178, 49, -1164),
                    l0 = Vector3.new(-150, 35, -1132), l1 = Vector3.new(-168, 38, -1138),
                    fov0 = 62, fov1 = 60,
                },
                -- Shot 4 (23.0 - 30.5s): Plaza Bukit Utara & Restoran bercahaya
                {
                    dur = 7.5,
                    p0 = Vector3.new(-118, 82, -1418), p1 = Vector3.new(-188, 94, -1428),
                    l0 = Vector3.new(-152, 74, -1462), l1 = Vector3.new(-158, 76, -1472),
                    fov0 = 64, fov1 = 60,
                },
                -- Shot 5 (30.5 - 37.5s): Taman Timur, Pohon Natal 3D & Jalur Bersalju
                {
                    dur = 7.0,
                    p0 = Vector3.new(136, 56, -1058), p1 = Vector3.new(66, 52, -1128),
                    l0 = Vector3.new(94, 43, -1024),  l1 = Vector3.new(58, 42, -1136),
                    fov0 = 62, fov1 = 62,
                },
                -- Shot 6 (37.5 - 45.0s): Grand Finale Panorama Danau Cair Malam & Ledakan Kembang Api!
                {
                    dur = 7.5,
                    p0 = Vector3.new(-22, 52, -1084), p1 = Vector3.new(-62, 108, -1034),
                    l0 = Vector3.new(-28, 48, -1158), l1 = Vector3.new(-55, 68, -1175),
                    fov0 = 64, fov1 = 72,
                },
            }
        else
            -- Fallback map umum (non-Hutan): 3 shot sinematik mengorbit & naik di atas posisi player
            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            local c = (hrp and hrp.Position) or Vector3.new(0, 20, 0)
            shots = {
                {
                    dur = 15.0,
                    p0 = c + Vector3.new(42, 18, 36),  p1 = c + Vector3.new(-36, 24, 42),
                    l0 = c + Vector3.new(0, 6, 0),     l1 = c + Vector3.new(0, 10, 0),
                    fov0 = 66, fov1 = 60,
                },
                {
                    dur = 15.0,
                    p0 = c + Vector3.new(-46, 26, -30), p1 = c + Vector3.new(38, 34, -44),
                    l0 = c + Vector3.new(0, 10, 0),     l1 = c + Vector3.new(0, 14, 0),
                    fov0 = 62, fov1 = 62,
                },
                {
                    dur = 15.0,
                    p0 = c + Vector3.new(35, 36, 35),  p1 = c + Vector3.new(65, 86, 65),
                    l0 = c + Vector3.new(0, 16, 0),    l1 = c + Vector3.new(0, 32, 0),
                    fov0 = 64, fov1 = 72,
                },
            }
        end

        -- Precompute start time setiap shot
        local accum = 0
        for _, sh in ipairs(shots) do
            sh.t0 = accum
            sh.t1 = accum + sh.dur
            accum = sh.t1
        end

        -- Kembang api tersinkronisasi khusus saat pembukaan & finale 45s cinematic!
        if launchers and #launchers > 0 then
            task.delay(1.2, function()
                if N.CinematicToken ~= cinTok or not N.CinematicActive then return end
                for i = 1, math.min(2, #launchers) do
                    launchFirework(launchers[i], myToken)
                    task.wait(0.35)
                end
            end)
            task.delay(37.8, function()
                if N.CinematicToken ~= cinTok or not N.CinematicActive then return end
                for i = 1, #launchers do
                    if N.CinematicToken ~= cinTok or not N.CinematicActive then break end
                    launchFirework(launchers[i], myToken)
                    task.wait(0.32)
                end
            end)
            task.delay(40.6, function()
                if N.CinematicToken ~= cinTok or not N.CinematicActive then return end
                for i = #launchers, 1, -1 do
                    if N.CinematicToken ~= cinTok or not N.CinematicActive then break end
                    launchFirework(launchers[i], myToken)
                    task.wait(0.28)
                end
            end)
        end

        local startClock = os.clock()
        local fadeOutMusicStarted = false

        RunService:BindToRenderStep(CINEMATIC_BIND_NAME, Enum.RenderPriority.Camera.Value + 5, function()
            if not N.CinematicActive or N.CinematicToken ~= cinTok or N.Token ~= myToken then
                N.StopCinematic(true, false)
                return
            end

            local elapsed = os.clock() - startClock
            if elapsed >= CINEMATIC_DURATION then
                N.StopCinematic(false, true)
                return
            end

            -- Fade-out lagu halus 2.8 detik sebelum selesai (42.2s -> 45.0s)
            if not fadeOutMusicStarted and elapsed >= (CINEMATIC_DURATION - 2.8) then
                fadeOutMusicStarted = true
                if N.CinematicMusic and N.CinematicMusic.Parent then
                    pcall(function()
                        TweenService:Create(N.CinematicMusic, TweenInfo.new(2.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Volume = 0 }):Play()
                    end)
                end
            elseif not fadeOutMusicStarted and elapsed > 1.8 and N.CinematicMusic and N.CinematicMusic.Parent then
                local wantVol = SeasonAudio.IsEnabled() and math.clamp(SeasonAudio.GetVolume() * 1.45, 0.25, 1.0) or 0
                if math.abs(N.CinematicMusic.Volume - wantVol) > 0.03 then
                    N.CinematicMusic.Volume = wantVol
                end
            end

            -- Cari shot aktif saat ini
            local sh = shots[#shots]
            for i = 1, #shots do
                if elapsed >= shots[i].t0 and elapsed < shots[i].t1 then
                    sh = shots[i]
                    break
                end
            end

            local localT = math.clamp((elapsed - sh.t0) / sh.dur, 0, 1)
            -- Smooth cubic ease-in-out
            local ease = localT * localT * (3 - 2 * localT)
            local pos  = sh.p0:Lerp(sh.p1, ease)
            local look = sh.l0:Lerp(sh.l1, ease)
            local fov  = sh.fov0 + (sh.fov1 - sh.fov0) * ease

            -- Efek breathing lembut kamera sinematik
            local swayY = math.sin(elapsed * 0.65) * 0.35
            local curCam = getCamera()
            if curCam then
                curCam.CameraType = Enum.CameraType.Scriptable
                curCam.FieldOfView = fov
                curCam.CFrame = CFrame.lookAt(pos + Vector3.new(0, swayY, 0), look)
            end

            -- Crossfade hitam lembut di awal/akhir tiap shot + opening & closing
            local fadeAlpha = 1
            if elapsed < 1.0 then
                fadeAlpha = elapsed / 1.0
            elseif elapsed > (CINEMATIC_DURATION - 1.2) then
                fadeAlpha = (CINEMATIC_DURATION - elapsed) / 1.2
            else
                local edge = math.min(elapsed - sh.t0, sh.t1 - elapsed)
                if edge < 0.35 then
                    fadeAlpha = math.clamp(edge / 0.35, 0.15, 1)
                end
            end
            fadeFrame.BackgroundTransparency = math.clamp(fadeAlpha, 0, 1)

            -- Animasi Judul Pembuka (0.8s - 5.6s) & Judul Penutup (38.8s - 43.8s)
            if elapsed >= 0.8 and elapsed <= 5.6 then
                titleLbl.Text = "✦  NEW YEAR 2027  ✦"
                subLbl.Text = "Winter Night Festival"
                local a = 1
                if elapsed < 1.8 then a = (elapsed - 0.8) / 1.0
                elseif elapsed > 4.4 then a = (5.6 - elapsed) / 1.2 end
                local tr = 1 - math.clamp(a, 0, 1)
                titleLbl.TextTransparency = tr
                subLbl.TextTransparency = tr
            elseif elapsed >= 38.8 and elapsed <= 43.8 then
                titleLbl.Text = "HAPPY NEW YEAR 2027"
                subLbl.Text = "KurooHUB • Winter Night Edition"
                local a = 1
                if elapsed < 39.8 then a = (elapsed - 38.8) / 1.0
                elseif elapsed > 42.6 then a = (43.8 - elapsed) / 1.2 end
                local tr = 1 - math.clamp(a, 0, 1)
                titleLbl.TextTransparency = tr
                subLbl.TextTransparency = tr
            else
                titleLbl.TextTransparency = 1
                subLbl.TextTransparency = 1
            end

            -- Update sisa detik halus pada tombol Skip
            local rem = math.max(0, math.ceil(CINEMATIC_DURATION - elapsed))
            skipBtn.Text = string.format("Skip (%ds) »", rem)
        end)
    end

    function N.Start()
        N.Stop()
        N.Token = N.Token + 1
        local myToken = N.Token

        local rootFolder = Instance.new("Folder")
        rootFolder.Name = "KurooNewYear2027"
        rootFolder.Parent = workspace
        N.Folder = rootFolder

        local buildF = Instance.new("Folder")
        buildF.Name = "Build"
        buildF.Parent = rootFolder
        N.BuildFolder = buildF

        local smF = Instance.new("Folder")
        smF.Name = "Snowmen"
        smF.Parent = rootFolder
        N.SnowmenFolder = smF

        local fwF = Instance.new("Folder")
        fwF.Name = "Fireworks"
        fwF.Parent = rootFolder
        N.FwFolder = fwF

        task.spawn(function()
            local launchers = {}
            local loadedBuild = false

            if game.PlaceId == HUTAN_PLACE_ID then
                local data = loadBuildData()
                if N.Token ~= myToken then return end
                if data then
                    -- 1. Cat jalan festival di Terrain (chunked + bisa di-undo)
                    local strokes = data.T or data.TerrainStrokes
                    if strokes and #strokes > 0 then
                        applyTerrainStrokesChunked(strokes, data.M, myToken)
                    end
                    if N.Token ~= myToken then return end

                    -- 2. Spawn seluruh bangunan festival custom (chunked, 0 lag)
                    spawnBuildParts(data, buildF, myToken)
                    if N.Token ~= myToken then return end
                    loadedBuild = true

                    -- 3. Ambil koordinat 4 Peluncur Kembang Api
                    local rawFw = data.F or data.FireworkLaunchers
                    if type(rawFw) == "table" then
                        for _, f in ipairs(rawFw) do
                            launchers[#launchers + 1] = Vector3.new(f[1], f[2], f[3])
                        end
                    end
                end
            end

            -- 4. Spawn Manusia Salju 3D acak seperti Winter (menghindari area bangunan & jalan)
            task.spawn(function()
                spawnRandomSnowmen(myToken)
            end)

            if N.Token == myToken then
                if loadedBuild then
                    notify("Season Mode", "New Year 2027 aktif! Memulai Camera Cinematic (45s) + About You...", 3.5)
                else
                    notify("Season Mode", "New Year 2027 aktif! Memulai Camera Cinematic (45s)...", 3)
                end
                -- 4b. Jalankan Camera Cinematic 45 detik (Cinematic Border ON + lagu About You!)
                startCinematic(loadedBuild, launchers, myToken)
            end

            -- 5. Pertunjukan Kembang Api 3D berkelanjutan di langit malam!
            local cycle = 0
            while N.Token == myToken and fwF and fwF.Parent do
                cycle = cycle + 1
                local char = LocalPlayer.Character
                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                local pPos = hrp and hrp.Position

                local useLaunchers = false
                if #launchers > 0 then
                    if not pPos then
                        useLaunchers = true
                    else
                        -- Cek apakah player cukup dekat dengan festival (< 950 stud)
                        for _, lp in ipairs(launchers) do
                            if (lp - pPos).Magnitude < 950 then
                                useLaunchers = true
                                break
                            end
                        end
                    end
                end

                if useLaunchers then
                    if cycle % 4 == 0 then
                        -- Grand Volley: 3-4 peluncur menembak bergantian cepat!
                        for i = 1, #launchers do
                            if N.Token ~= myToken then break end
                            launchFirework(launchers[i], myToken)
                            task.wait(0.28)
                        end
                    else
                        local pick = launchers[math.random(1, #launchers)]
                        launchFirework(pick, myToken)
                    end
                elseif pPos then
                    -- Map lain / jauh dari festival: luncurkan kembang api estetik di sekitar pemain
                    local ang = math.random() * TAU
                    local dist = 65 + math.random() * 115
                    local spot = Vector3.new(pPos.X + math.cos(ang) * dist, pPos.Y, pPos.Z + math.sin(ang) * dist)
                    launchFirework(spot, myToken)
                end

                task.wait(2.1 + math.random() * 2.2)
            end
        end)
    end

    return N
end)()
Season._StopNewYear2027 = NewYear2027Sys.Stop

-- ===== PADANG GURUN PASIR SYSTEM (HAPUS PROP + KERINGKAN AIR + ANGIN PASIR 3D + KALAJENGKING + ELANG + TULANG + KAKTUS) =====
local DesertSys = (function()
    local SoundService = game:GetService("SoundService")
    local D = {
        Folder          = nil,
        Token           = 0,
        AnimConn        = nil,
        WindEmitter     = nil,
        GroundWind      = nil,
        BgmSound        = nil,
        Scorpions       = {},
        Eagles          = {},
        Tumbleweeds     = {},
        RemovedProps    = {},
        RemovedLookup   = {},
        PropsCleared    = false,
        WaterSnaps      = {},
        OrigDecoration  = nil,
        TerrainColSnap  = {},
    }

    local TAU = math.pi * 2
    local rng = Random.new()

    local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

    local function mkPart(parent, cls, name, size, col, mat, cf, shape)
        local p = Instance.new(cls or "Part")
        p.Name = name or "Part"
        p.Anchored = true
        p.CanCollide = false
        p.CanTouch = false
        p.CanQuery = false
        p.CastShadow = true
        p.TopSurface = Enum.SurfaceType.Smooth
        p.BottomSurface = Enum.SurfaceType.Smooth
        p.Size = size
        p.Color = col
        p.Material = mat or Enum.Material.Sand
        if shape and p:IsA("Part") then p.Shape = shape end
        if cf then p.CFrame = cf end
        p.Parent = parent
        return p
    end

    local function isCharacterModel(inst)
        return inst and inst:IsA("Model") and inst:FindFirstChildOfClass("Humanoid") ~= nil
    end

    local function isProtectedKuroo(inst)
        local low = string.lower(tostring(inst.Name or ""))
        return low:find("kuroo", 1, true) ~= nil
    end

    -- Daftar part yang dihapus identik dengan mode GODZILLA (Hutan) + air terjun/danau + Boat + Model Sign raksasa HUTAN!
    local function shouldRemoveDesertProp(inst)
        if not inst or isProtectedKuroo(inst) or isCharacterModel(inst) then return false end
        -- Hapus KHUSUS Model "Sign" raksasa (tulisan HUTAN) yang langsung berada di Workspace (BUKAN Folder Sign!)
        if inst.Parent == workspace and inst:IsA("Model") and inst.Name == "Sign" then
            return true
        end
        local low = string.lower(tostring(inst.Name or ""))
        if low == "rope" or low == "ropebridge" or low == "slide"
            or low == "swinglake" or low == "tire swing" or low == "treeswing"
            or low == "treeh plat" or low == "picnic table" or low == "ziplinestructure"
            or low == "teleport body" or low == "waterfall" or low == "water"
            or low == "boat" then
            return true
        end
        if low:find("canopy", 1, true)
            or low:find("zipline", 1, true)
            or low:find("treeh", 1, true)
            or low:find("ropebridge", 1, true)
            or low:find("swinglake", 1, true)
            or low:find("treeswing", 1, true)
            or low:find("tire swing", 1, true)
            or low:find("picnic table", 1, true)
            or low:find("beechwood", 1, true)
            or low:find("pohon", 1, true)
            or low:find("grass", 1, true)
            or low:find("rumput", 1, true)
            or low:find("bush", 1, true)
            or low:find("semak", 1, true)
            or low:find("shrub", 1, true)
            or low:find("fern", 1, true)
            or low:find("foliage", 1, true)
            or low:find("flower", 1, true)
            or low:find("bunga", 1, true)
            or low:find("plant", 1, true)
            or low:find("weed", 1, true)
            or low:find("waterfall", 1, true)
            or low:find("boat", 1, true) then
            return true
        end
        if inst:IsA("Model") and low:find("tree", 1, true) then
            return true
        end
        if inst:IsA("BasePart") and not inst:IsA("Terrain") and inst.Material == Enum.Material.Water then
            return true
        end
        return false
    end

    local function stashProp(obj)
        if not obj or not obj.Parent or D.RemovedLookup[obj] then return false end
        if isProtectedKuroo(obj) or isCharacterModel(obj) then return false end
        D.RemovedLookup[obj] = true
        table.insert(D.RemovedProps, { obj = obj, parent = obj.Parent })
        pcall(function() obj.Parent = nil end)
        return true
    end

    local function clearMapProps(myTok)
        if D.PropsCleared then return end
        D.PropsCleared = true

        local fullClearFolders = {
            { name = "Forest",           keep = { butterfly = true } },
            { name = "Lake",             keep = {} },
            { name = "Canopy Ride",      keep = {} },
            { name = "Canopy Teleport",  keep = {} },
            { name = "ZiplineStructure", keep = {} },
            { name = "Teleport Body",    keep = {} },
        }
        for _, fDef in ipairs(fullClearFolders) do
            if D.Token ~= myTok then return end
            local folder = workspace:FindFirstChild(fDef.name)
            if folder then
                local children = folder:GetChildren()
                for i, ch in ipairs(children) do
                    local low = string.lower(ch.Name)
                    if not fDef.keep[low] then
                        stashProp(ch)
                        if i % 150 == 0 then task.wait() end
                    end
                end
            end
        end

        local checked = 0
        local function scanContainer(container, depth)
            if D.Token ~= myTok or not container or isProtectedKuroo(container) or isCharacterModel(container) then return end
            for _, ch in ipairs(container:GetChildren()) do
                if not D.RemovedLookup[ch] and not isProtectedKuroo(ch) and not isCharacterModel(ch) then
                    checked = checked + 1
                    if shouldRemoveDesertProp(ch) then
                        stashProp(ch)
                    elseif depth < 2 and (ch:IsA("Folder") or ch:IsA("Model")) then
                        scanContainer(ch, depth + 1)
                    end
                    if checked % 250 == 0 then task.wait() end
                end
            end
        end
        scanContainer(workspace, 0)
    end

    local function restoreMapProps(instant)
        if not D.PropsCleared and #D.RemovedProps == 0 then return end
        D.PropsCleared = false
        for i = #D.RemovedProps, 1, -1 do
            local rec = D.RemovedProps[i]
            if rec and rec.obj and rec.parent and rec.parent.Parent then
                pcall(function() rec.obj.Parent = rec.parent end)
            end
            if not instant and i % 160 == 0 then
                task.wait()
            end
        end
        table.clear(D.RemovedProps)
        table.clear(D.RemovedLookup)
    end

    -- Ubah warna & dekorasi Terrain menjadi hamparan pasir gurun (100% reversibel!)
    local function setDesertTerrainColors(enable)
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if not terrain then return end

        if enable then
            if gethiddenproperty and D.OrigDecoration == nil then
                local ok, val = pcall(gethiddenproperty, terrain, "Decoration")
                if ok then D.OrigDecoration = val end
            end
            if sethiddenproperty then
                pcall(sethiddenproperty, terrain, "Decoration", false)
            end
            pcall(function() terrain.Decoration = false end)

            local sandCols = {
                [Enum.Material.Grass]       = rgb(216, 184, 130),
                [Enum.Material.LeafyGrass]  = rgb(208, 174, 120),
                [Enum.Material.Ground]      = rgb(198, 162, 110),
                [Enum.Material.Mud]         = rgb(184, 148, 100),
                [Enum.Material.Sand]        = rgb(228, 198, 144),
                [Enum.Material.Sandstone]   = rgb(192, 154, 108),
                [Enum.Material.Rock]        = rgb(168, 132, 94),
                [Enum.Material.Slate]       = rgb(156, 124, 90),
                [Enum.Material.Cobblestone] = rgb(188, 158, 118),
                [Enum.Material.Pavement]    = rgb(194, 166, 126),
            }
            for mat, col in pairs(sandCols) do
                if D.TerrainColSnap[mat] == nil then
                    local ok, orig = pcall(function() return terrain:GetMaterialColor(mat) end)
                    if ok and orig then D.TerrainColSnap[mat] = orig end
                end
                pcall(function() terrain:SetMaterialColor(mat, col) end)
            end
        else
            local restoreVal = (D.OrigDecoration ~= nil) and D.OrigDecoration or true
            if sethiddenproperty then
                pcall(sethiddenproperty, terrain, "Decoration", restoreVal)
            end
            pcall(function() terrain.Decoration = restoreVal end)
            D.OrigDecoration = nil

            for mat, origCol in pairs(D.TerrainColSnap) do
                pcall(function() terrain:SetMaterialColor(mat, origCol) end)
            end
            table.clear(D.TerrainColSnap)
        end
    end

    -- Hilangkan seluruh Air (Water voxels) di seluruh Terrain map secara reversibel (mulai dari yang terdekat player!)
    local function drainAllTerrainWater(myTok, centerPos)
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if not terrain then return end

        local c = centerPos
        if not c then
            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            c = hrp and hrp.Position or Vector3.new(0, 30, 0)
        end

        local minX, maxX = c.X - 1536, c.X + 1536
        local minY, maxY = c.Y - 128,  c.Y + 192
        local minZ, maxZ = c.Z - 1536, c.Z + 1536

        local okExt, eMinX, eMinY, eMinZ, eMaxX, eMaxY, eMaxZ = pcall(function()
            local ext = terrain.MaxExtents
            return ext.Min.X * 4, ext.Min.Y * 4, ext.Min.Z * 4, ext.Max.X * 4, ext.Max.Y * 4, ext.Max.Z * 4
        end)
        if okExt and eMaxX and eMinX and eMaxX > eMinX and eMaxY > eMinY and eMaxZ > eMinZ then
            minX = math.max(minX, eMinX)
            minY = math.max(minY, eMinY)
            minZ = math.max(minZ, eMinZ)
            maxX = math.min(maxX, eMaxX)
            maxY = math.min(maxY, eMaxY)
            maxZ = math.min(maxZ, eMaxZ)
        end

        local stepXZ = 192
        local stepY  = 128
        local chunks = {}

        for x = minX, maxX - 1, stepXZ do
            for z = minZ, maxZ - 1, stepXZ do
                for y = minY, maxY - 1, stepY do
                    local x2 = math.min(x + stepXZ, maxX)
                    local y2 = math.min(y + stepY,  maxY)
                    local z2 = math.min(z + stepXZ, maxZ)
                    local mx = (x + x2) * 0.5 - c.X
                    local my = (y + y2) * 0.5 - c.Y
                    local mz = (z + z2) * 0.5 - c.Z
                    chunks[#chunks + 1] = {
                        x1 = x, y1 = y, z1 = z,
                        x2 = x2, y2 = y2, z2 = z2,
                        d2 = mx * mx + my * my + mz * mz,
                    }
                end
            end
        end

        -- Urutkan dari chunk TERDEKAT dengan player agar danau di depan mata langsung kering instan!
        table.sort(chunks, function(a, b) return a.d2 < b.d2 end)

        for idx, ch in ipairs(chunks) do
            if D.Token ~= myTok then return end
            local rgn = Region3.new(Vector3.new(ch.x1, ch.y1, ch.z1), Vector3.new(ch.x2, ch.y2, ch.z2)):ExpandToGrid(4)
            local okR, mats, occs = pcall(function() return terrain:ReadVoxels(rgn, 4) end)
            if okR and mats and occs then
                local sz = mats.Size
                local hasWater = false
                for ix = 1, sz.X do
                    local mx = mats[ix]
                    for iy = 1, sz.Y do
                        local mxy = mx[iy]
                        for iz = 1, sz.Z do
                            if mxy[iz] == Enum.Material.Water then
                                hasWater = true
                                break
                            end
                        end
                        if hasWater then break end
                    end
                    if hasWater then break end
                end

                if hasWater then
                    -- Simpan salinan snapshot asli untuk pemulihan 100% saat Reset Season
                    local snapM, snapO = {}, {}
                    for ix = 1, sz.X do
                        local smx, sox = {}, {}
                        local mx, ox = mats[ix], occs[ix]
                        for iy = 1, sz.Y do
                            local smxy, soxy = {}, {}
                            local mxy, oxy = mx[iy], ox[iy]
                            for iz = 1, sz.Z do
                                local mv = mxy[iz]
                                smxy[iz] = mv
                                soxy[iz] = oxy[iz]
                                if mv == Enum.Material.Water then
                                    mxy[iz] = Enum.Material.Air
                                    oxy[iz] = 0
                                end
                            end
                            smx[iy] = smxy
                            sox[iy] = soxy
                        end
                        snapM[ix] = smx
                        snapO[ix] = sox
                    end
                    snapM.Size = sz
                    snapO.Size = sz
                    table.insert(D.WaterSnaps, { rgn = rgn, mats = snapM, occs = snapO })
                    pcall(function() terrain:WriteVoxels(rgn, 4, mats, occs) end)
                end
            end

            if idx % 3 == 0 then task.wait() end
        end
    end

    local function restoreAllTerrainWater(instant)
        if #D.WaterSnaps == 0 then return end
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            for i = #D.WaterSnaps, 1, -1 do
                local s = D.WaterSnaps[i]
                if s and s.rgn and s.mats and s.occs then
                    pcall(function() terrain:WriteVoxels(s.rgn, 4, s.mats, s.occs) end)
                end
                if not instant and i % 4 == 0 then task.wait() end
            end
        end
        table.clear(D.WaterSnaps)
    end

    -- Efek Angin Pasir 3D (Butiran Pasir Terbang + Kabut Debu Pasir + Sapuan Pasir Tanah)
    local function startSandstormWind(parentFolder)
        local p = mkPart(parentFolder, "Part", "KurooDesert_WindEmitter", Vector3.new(95, 22, 95), rgb(218, 186, 134), Enum.Material.Sand, CFrame.new(0, 20, 0))
        p.Transparency = 1
        p.CastShadow = false
        D.WindEmitter = p

        -- Layer 1: Garis butiran pasir tajam menyapu horizontal terbawa angin gurun
        local streaks = Instance.new("ParticleEmitter")
        streaks.Name = "SandStreaks"
        streaks.Texture = "rbxasset://textures/particles/smoke_main.dds"
        streaks.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.0, rgb(232, 204, 150)),
            ColorSequenceKeypoint.new(0.5, rgb(212, 178, 122)),
            ColorSequenceKeypoint.new(1.0, rgb(186, 148, 96)),
        })
        streaks.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0.0, 0.24),
            NumberSequenceKeypoint.new(0.5, 0.34),
            NumberSequenceKeypoint.new(1.0, 0.10),
        })
        streaks.Squash = NumberSequence.new(2.6)
        streaks.Orientation = Enum.ParticleOrientation.VelocityParallel
        streaks.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.0, 1.0),
            NumberSequenceKeypoint.new(0.15, 0.38),
            NumberSequenceKeypoint.new(0.80, 0.45),
            NumberSequenceKeypoint.new(1.0, 1.0),
        })
        streaks.Lifetime = NumberRange.new(1.0, 1.8)
        streaks.Rate = isMobile and 95 or 210
        streaks.Speed = NumberRange.new(26, 44)
        streaks.SpreadAngle = Vector2.new(18, 14)
        streaks.EmissionDirection = Enum.NormalId.Right
        streaks.Acceleration = Vector3.new(38, -3.5, -16)
        streaks.LightInfluence = 0.85
        streaks.Parent = p

        -- Layer 2: Kabut debu angin pasir volumetrik (smoke_main.dds) melayang lebar
        local veil = Instance.new("ParticleEmitter")
        veil.Name = "SandDustVeil"
        veil.Texture = "rbxasset://textures/particles/smoke_main.dds"
        veil.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.0, rgb(224, 192, 138)),
            ColorSequenceKeypoint.new(1.0, rgb(196, 160, 108)),
        })
        veil.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0.0, 8.0),
            NumberSequenceKeypoint.new(0.5, 16.5),
            NumberSequenceKeypoint.new(1.0, 24.0),
        })
        veil.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.0, 1.0),
            NumberSequenceKeypoint.new(0.25, 0.78),
            NumberSequenceKeypoint.new(0.70, 0.84),
            NumberSequenceKeypoint.new(1.0, 1.0),
        })
        veil.Lifetime = NumberRange.new(2.4, 3.8)
        veil.Rate = isMobile and 14 or 28
        veil.Speed = NumberRange.new(18, 30)
        veil.SpreadAngle = Vector2.new(22, 16)
        veil.EmissionDirection = Enum.NormalId.Right
        veil.Acceleration = Vector3.new(24, 0.5, -10)
        veil.Rotation = NumberRange.new(0, 360)
        veil.RotSpeed = NumberRange.new(-24, 24)
        veil.LightInfluence = 0.9
        veil.Parent = p

        -- Layer 3: Sapuan pasir tipis menyapu permukaan tanah dekat kaki pemain
        local gp = mkPart(parentFolder, "Part", "KurooDesert_GroundWind", Vector3.new(75, 1.5, 75), rgb(218, 186, 134), Enum.Material.Sand, CFrame.new(0, 0, 0))
        gp.Transparency = 1
        gp.CastShadow = false
        D.GroundWind = gp

        local drift = Instance.new("ParticleEmitter")
        drift.Name = "GroundSandDrift"
        drift.Texture = "rbxasset://textures/particles/smoke_main.dds"
        drift.Color = ColorSequence.new(rgb(228, 198, 144), rgb(198, 164, 114))
        drift.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0.0, 2.2),
            NumberSequenceKeypoint.new(0.5, 5.2),
            NumberSequenceKeypoint.new(1.0, 7.8),
        })
        drift.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.0, 1.0),
            NumberSequenceKeypoint.new(0.22, 0.68),
            NumberSequenceKeypoint.new(0.78, 0.80),
            NumberSequenceKeypoint.new(1.0, 1.0),
        })
        drift.Lifetime = NumberRange.new(1.4, 2.4)
        drift.Rate = isMobile and 18 or 38
        drift.Speed = NumberRange.new(16, 26)
        drift.SpreadAngle = Vector2.new(14, 8)
        drift.EmissionDirection = Enum.NormalId.Right
        drift.Acceleration = Vector3.new(26, 0.6, -11)
        drift.Rotation = NumberRange.new(0, 360)
        drift.RotSpeed = NumberRange.new(-35, 35)
        drift.LightInfluence = 0.9
        drift.Parent = gp
    end

    -- Raycast permukaan Terrain gurun (mengembalikan posisi & normal)
    local function desertGroundAt(x, z, refY)
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local rc = RaycastParams.new()
            rc.FilterType = Enum.RaycastFilterType.Include
            rc.FilterDescendantsInstances = { terrain }
            rc.IgnoreWater = false
            local hit = workspace:Raycast(Vector3.new(x, (refY or 60) + 180, z), Vector3.new(0, -480, 0), rc)
            if hit then
                if hit.Material == Enum.Material.Water then
                    return nil, nil
                end
                return hit.Position.Y, hit.Normal
            end
        end
        local rc2 = RaycastParams.new()
        rc2.FilterType = Enum.RaycastFilterType.Exclude
        rc2.FilterDescendantsInstances = { D.Folder, LocalPlayer.Character }
        local h2 = workspace:Raycast(Vector3.new(x, (refY or 60) + 120, z), Vector3.new(0, -340, 0), rc2)
        if h2 and h2.Instance and h2.Instance.CanCollide and not isCharacterModel(h2.Instance.Parent) then
            return h2.Position.Y, h2.Normal
        end
        return nil, nil
    end

    -- ===== 1. KAKTUS 3D REALISTIS (3 VARIAN SAGUARO BERUSUK + KAKTUS RUMPUN) =====
    local function buildDesertCactus(parent, pos, yaw, variant, scale)
        local s = scale or rng:NextNumber(0.85, 1.45)
        local m = Instance.new("Model")
        m.Name = "DesertCactus"
        local rootCF = CFrame.new(pos.X, pos.Y, pos.Z) * CFrame.Angles(0, yaw, 0)

        local C_MAIN = (variant == 2) and rgb(64, 106, 56) or ((variant == 3) and rgb(82, 122, 68) or rgb(72, 114, 62))
        local C_RIB  = rgb(52, 88, 46)
        local C_ROCK = rgb(164, 130, 92)

        local function addRibbedStem(cf, h, rad)
            -- Batang kaktus berusuk 2-lapis silang (terlihat berlekuk organik, bukan tabung polos!)
            local p1 = mkPart(m, "Part", "StemA", Vector3.new(rad * 2, h, rad * 1.45), C_MAIN, Enum.Material.Sand, cf)
            p1.CanCollide = true
            mkPart(m, "Part", "StemB", Vector3.new(rad * 1.45, h * 0.98, rad * 2), C_RIB, Enum.Material.Sand, cf)
            -- Puncak membulat kaktus
            mkPart(m, "Part", "Cap", Vector3.new(rad * 1.9, rad * 1.5, rad * 1.9), C_MAIN, Enum.Material.Sand, cf * CFrame.new(0, h * 0.5, 0), Enum.PartType.Ball)
        end

        local function addArm(stemCF, armY, sideAngle, armOut, armUp, armRad)
            local baseA = stemCF * CFrame.new(0, armY, 0) * CFrame.Angles(0, sideAngle, 0)
            -- Siku horizontal keluar
            mkPart(m, "Part", "ArmH", Vector3.new(armOut, armRad * 1.75, armRad * 1.75), C_MAIN, Enum.Material.Sand, baseA * CFrame.new(armOut * 0.5, 0, 0))
            mkPart(m, "Part", "ArmElbow", Vector3.new(armRad * 1.9, armRad * 1.9, armRad * 1.9), C_MAIN, Enum.Material.Sand, baseA * CFrame.new(armOut, 0, 0), Enum.PartType.Ball)
            -- Batang lengan tegak ke atas
            addRibbedStem(baseA * CFrame.new(armOut, armUp * 0.5, 0), armUp, armRad)
        end

        if variant == 1 then
            -- Saguaro klasik 2 lengan asimetris
            local h = 11.5 * s
            local r = 0.88 * s
            addRibbedStem(rootCF * CFrame.new(0, h * 0.5, 0), h, r)
            addArm(rootCF, h * 0.44, 0, 2.3 * s, 4.4 * s, r * 0.78)
            addArm(rootCF, h * 0.58, math.pi + 0.35, 2.0 * s, 3.6 * s, r * 0.74)
        elseif variant == 2 then
            -- Saguaro raksasa 3 lengan
            local h = 14.5 * s
            local r = 0.96 * s
            addRibbedStem(rootCF * CFrame.new(0, h * 0.5, 0), h, r)
            addArm(rootCF, h * 0.38, 0.2,  2.6 * s, 5.4 * s, r * 0.78)
            addArm(rootCF, h * 0.52, 2.4,  2.3 * s, 4.6 * s, r * 0.74)
            addArm(rootCF, h * 0.66, -1.7, 1.9 * s, 3.4 * s, r * 0.70)
        else
            -- Rumpun kaktus gurun + batu pasir di pangkalnya
            addRibbedStem(rootCF * CFrame.new(0, 3.6 * s, 0), 7.2 * s, 0.75 * s)
            addRibbedStem(rootCF * CFrame.new(1.5 * s, 2.4 * s, 0.6 * s) * CFrame.Angles(0, 0, math.rad(-10)), 4.8 * s, 0.62 * s)
            addRibbedStem(rootCF * CFrame.new(-1.3 * s, 2.1 * s, -0.7 * s) * CFrame.Angles(math.rad(8), 0, math.rad(12)), 4.2 * s, 0.58 * s)
            mkPart(m, "Part", "DesertRock", Vector3.new(2.6 * s, 1.1 * s, 2.2 * s), C_ROCK, Enum.Material.Slate, rootCF * CFrame.new(0.4 * s, 0.45 * s, -1.4 * s) * CFrame.Angles(0, math.rad(28), math.rad(8)))
        end

        m.Parent = parent
        return m
    end

    -- ===== 2. TULANG & TENGKORAK RAKSASA GURUN 3D (TERKUBUR SEPARUH DI PASIR) =====
    local function buildDesertBones(parent, pos, yaw, kind, scale)
        local s = scale or rng:NextNumber(0.9, 1.45)
        local m = Instance.new("Model")
        m.Name = "DesertBones"
        local rootCF = CFrame.new(pos.X, pos.Y, pos.Z) * CFrame.Angles(0, yaw, 0)

        local C_BONE  = rgb(222, 212, 188)
        local C_AGED  = rgb(192, 180, 156)
        local C_DARK  = rgb(46, 38, 32)
        local C_HORN  = rgb(156, 138, 112)

        if kind == 1 then
            -- Rangka tulang rusuk & tulang belakang raksasa terkubur separuh di pasir
            for i = 0, 5 do
                local zOff = (-5.5 + i * 2.2) * s
                local curveX = math.sin(i * 0.45) * 0.9 * s
                local vCF = rootCF * CFrame.new(curveX, 0.45 * s, zOff) * CFrame.Angles(0, math.rad(math.cos(i * 0.45) * 14), 0)
                mkPart(m, "Part", "Spine" .. i, Vector3.new(1.1 * s, 0.9 * s, 1.7 * s), C_AGED, Enum.Material.Concrete, vCF)

                -- Sepasang tulang rusuk melengkung keluar dari pasir (sebagian patah alami!)
                for _, side in ipairs({ -1, 1 }) do
                    if not (i == 4 and side == 1) then
                        local ribH = (3.4 - math.abs(i - 2.5) * 0.42) * s
                        local r1 = mkPart(m, "Part", "RibL", Vector3.new(0.36 * s, ribH, 0.44 * s), C_BONE, Enum.Material.Concrete,
                            vCF * CFrame.new(side * 1.45 * s, ribH * 0.42, 0) * CFrame.Angles(0, 0, math.rad(-side * 34)))
                        r1.CanCollide = true
                        if not (i == 1 and side == -1) then
                            mkPart(m, "Part", "RibU", Vector3.new(0.30 * s, ribH * 0.72, 0.38 * s), C_BONE, Enum.Material.Concrete,
                                vCF * CFrame.new(side * 1.65 * s, ribH * 0.95, 0) * CFrame.Angles(0, 0, math.rad(side * 28)))
                        end
                    end
                end
            end
        else
            -- Tengkorak raksasa bertanduk melengkung + tulang paha berserakan
            local skCF = rootCF * CFrame.new(0, 1.15 * s, 0) * CFrame.Angles(math.rad(14), math.rad(12), math.rad(-16))
            mkPart(m, "Part", "Cranium", Vector3.new(2.8 * s, 2.2 * s, 3.2 * s), C_BONE, Enum.Material.Concrete, skCF)
            mkPart(m, "WedgePart", "Snout", Vector3.new(2.1 * s, 1.5 * s, 3.0 * s), C_BONE, Enum.Material.Concrete, skCF * CFrame.new(0, -0.35 * s, 2.8 * s) * CFrame.Angles(0, math.rad(180), 0))
            -- Rongga mata gelap cekung
            mkPart(m, "Part", "EyeSocketL", Vector3.new(0.65 * s, 0.72 * s, 0.78 * s), C_DARK, Enum.Material.Slate, skCF * CFrame.new(-1.22 * s, 0.2 * s, 1.0 * s))
            mkPart(m, "Part", "EyeSocketR", Vector3.new(0.65 * s, 0.72 * s, 0.78 * s), C_DARK, Enum.Material.Slate, skCF * CFrame.new(1.22 * s, 0.2 * s, 1.0 * s))
            -- Sepasang tanduk melengkung besar
            for _, side in ipairs({ -1, 1 }) do
                mkPart(m, "Part", "HornBase", Vector3.new(2.4 * s, 0.65 * s, 0.65 * s), C_HORN, Enum.Material.Concrete,
                    skCF * CFrame.new(side * 2.1 * s, 0.6 * s, -0.7 * s) * CFrame.Angles(0, math.rad(-side * 18), math.rad(side * 20)))
                mkPart(m, "WedgePart", "HornTip", Vector3.new(0.52 * s, 2.6 * s, 0.52 * s), C_HORN, Enum.Material.Concrete,
                    skCF * CFrame.new(side * 3.4 * s, 1.8 * s, -0.2 * s) * CFrame.Angles(math.rad(18), 0, math.rad(-side * 14)))
            end
            -- Tulang paha berserakan di pasir sebelah tengkorak
            local fb = rootCF * CFrame.new(3.2 * s, 0.35 * s, 2.0 * s) * CFrame.Angles(0, math.rad(42), 0)
            mkPart(m, "Part", "FemurShaft", Vector3.new(0.45 * s, 0.45 * s, 3.4 * s), C_AGED, Enum.Material.Concrete, fb)
            mkPart(m, "Part", "FemurEnd1", Vector3.new(0.9 * s, 0.65 * s, 0.75 * s), C_BONE, Enum.Material.Concrete, fb * CFrame.new(0, 0, 1.65 * s), Enum.PartType.Ball)
            mkPart(m, "Part", "FemurEnd2", Vector3.new(0.9 * s, 0.65 * s, 0.75 * s), C_BONE, Enum.Material.Concrete, fb * CFrame.new(0, 0, -1.65 * s), Enum.PartType.Ball)
        end

        m.Parent = parent
        return m
    end

    -- ===== 3. KALAJENGKING 3D REALISTIS & BERANIMASI (MERANGKAK + EKOR BERSENGAT + CAPIT) =====
    local function buildDesertScorpion(parent, scale)
        local s = scale or rng:NextNumber(0.95, 1.35)
        local m = Instance.new("Model")
        m.Name = "DesertScorpion"

        local C_SHELL = rgb(48, 34, 24)
        local C_PLATE = rgb(78, 52, 32)
        local C_JOINT = rgb(118, 78, 42)
        local C_STING = rgb(146, 44, 26)
        local C_EYE   = rgb(22, 18, 16)

        local sc = {
            Model = m, Scale = s,
            Pos = Vector3.zero, GroundY = 0,
            Yaw = rng:NextNumber(0, TAU),
            Speed = rng:NextNumber(5.5, 9.5),
            State = "walk",
            Timer = rng:NextNumber(2.0, 5.0),
            Phase = rng:NextNumber(0, TAU),
            TailSegs = {},
            Legs = {},
            Claws = {},
        }

        -- Tubuh utama & pelat kitin bersegmen
        sc.Body   = mkPart(m, "Part", "Carapace", Vector3.new(1.85 * s, 0.62 * s, 2.4 * s), C_SHELL, Enum.Material.Slate)
        sc.Head   = mkPart(m, "WedgePart", "Head", Vector3.new(1.55 * s, 0.52 * s, 1.15 * s), C_PLATE, Enum.Material.Slate)
        sc.Plate1 = mkPart(m, "Part", "Abdomen1", Vector3.new(1.55 * s, 0.56 * s, 0.85 * s), C_PLATE, Enum.Material.Slate)
        sc.Plate2 = mkPart(m, "Part", "Abdomen2", Vector3.new(1.20 * s, 0.48 * s, 0.80 * s), C_SHELL, Enum.Material.Slate)
        sc.EyeL   = mkPart(m, "Part", "EyeL", Vector3.new(0.18 * s, 0.16 * s, 0.18 * s), C_EYE, Enum.Material.SmoothPlastic, nil, Enum.PartType.Ball)
        sc.EyeR   = mkPart(m, "Part", "EyeR", Vector3.new(0.18 * s, 0.16 * s, 0.18 * s), C_EYE, Enum.Material.SmoothPlastic, nil, Enum.PartType.Ball)

        -- 5 Segmen Ekor Melengkung ke Atas + Sengat Tajam
        local tailSizes = {
            Vector3.new(0.74 * s, 0.48 * s, 0.95 * s),
            Vector3.new(0.64 * s, 0.44 * s, 0.92 * s),
            Vector3.new(0.54 * s, 0.40 * s, 0.88 * s),
            Vector3.new(0.46 * s, 0.38 * s, 0.84 * s),
            Vector3.new(0.44 * s, 0.42 * s, 0.72 * s),
        }
        for i = 1, 5 do
            sc.TailSegs[i] = mkPart(m, "Part", "Tail" .. i, tailSizes[i], (i % 2 == 1) and C_PLATE or C_JOINT, Enum.Material.Slate)
        end
        sc.Stinger = mkPart(m, "WedgePart", "Stinger", Vector3.new(0.24 * s, 0.32 * s, 0.82 * s), C_STING, Enum.Material.Slate)

        -- Sepasang Capit Besar (Kiri & Kanan)
        for _, side in ipairs({ -1, 1 }) do
            sc.Claws[side] = {
                arm    = mkPart(m, "Part", "ClawArm", Vector3.new(0.46 * s, 0.36 * s, 1.35 * s), C_JOINT, Enum.Material.Slate),
                pincer = mkPart(m, "Part", "PincerBody", Vector3.new(0.76 * s, 0.46 * s, 1.15 * s), C_SHELL, Enum.Material.Slate),
                jawOut = mkPart(m, "WedgePart", "JawOut", Vector3.new(0.28 * s, 0.32 * s, 0.95 * s), C_PLATE, Enum.Material.Slate),
                jawIn  = mkPart(m, "WedgePart", "JawIn", Vector3.new(0.24 * s, 0.28 * s, 0.85 * s), C_STING, Enum.Material.Slate),
            }
        end

        -- 8 Kaki Bersegmen (4 kiri, 4 kanan)
        for idx = 1, 4 do
            for _, side in ipairs({ -1, 1 }) do
                table.insert(sc.Legs, {
                    idx = idx, side = side,
                    femur = mkPart(m, "Part", "LegFemur", Vector3.new(0.95 * s, 0.18 * s, 0.20 * s), C_JOINT, Enum.Material.Slate),
                    tibia = mkPart(m, "Part", "LegTibia", Vector3.new(0.18 * s, 0.90 * s, 0.18 * s), C_SHELL, Enum.Material.Slate),
                })
            end
        end

        m.Parent = parent
        return sc
    end

    local function poseScorpion(sc, now)
        local s = sc.Scale
        local bob = (sc.State == "walk") and (math.sin(sc.Phase * 2) * 0.08 * s) or 0
        local bodyCF = CFrame.new(sc.Pos.X, sc.GroundY + 0.62 * s + bob, sc.Pos.Z) * CFrame.Angles(0, sc.Yaw, 0)

        sc.Body.CFrame   = bodyCF
        sc.Head.CFrame   = bodyCF * CFrame.new(0, -0.02 * s, -1.65 * s)
        sc.Plate1.CFrame = bodyCF * CFrame.new(0, 0.02 * s, 1.50 * s)
        sc.Plate2.CFrame = bodyCF * CFrame.new(0, 0.06 * s, 2.22 * s)
        sc.EyeL.CFrame   = bodyCF * CFrame.new(-0.34 * s, 0.24 * s, -1.55 * s)
        sc.EyeR.CFrame   = bodyCF * CFrame.new(0.34 * s, 0.24 * s, -1.55 * s)

        -- Animasi ekor melengkung KE ATAS & ke depan di atas punggung (sudut X negatif mengangkat +Z ke +Y!)
        local sway = math.sin(now * 2.6 + sc.Phase) * 0.14
        local curCF = bodyCF * CFrame.new(0, 0.22 * s, 2.52 * s)
        local pitches = { -36, -40, -44, -42, -32 }
        for i = 1, 5 do
            local pRad = math.rad(pitches[i] + math.sin(now * 3.1 + i * 0.5) * 4)
            curCF = curCF * CFrame.Angles(pRad, sway * 0.25, 0) * CFrame.new(0, 0, 0.42 * s)
            sc.TailSegs[i].CFrame = curCF
            curCF = curCF * CFrame.new(0, 0, 0.42 * s)
        end
        sc.Stinger.CFrame = curCF * CFrame.Angles(math.rad(-26), 0, 0) * CFrame.new(0, 0.04 * s, 0.36 * s)

        -- Animasi capit membuka-menutup lembut
        local pinch = math.sin(now * 3.4 + sc.Phase) * 0.18
        for _, side in ipairs({ -1, 1 }) do
            local c = sc.Claws[side]
            local armCF = bodyCF * CFrame.new(side * 1.15 * s, 0.04 * s, -1.45 * s) * CFrame.Angles(0, math.rad(-side * 28), 0)
            c.arm.CFrame    = armCF * CFrame.new(0, 0, -0.55 * s)
            local pCF = armCF * CFrame.new(0, 0.04 * s, -1.45 * s) * CFrame.Angles(0, math.rad(side * 24), 0)
            c.pincer.CFrame = pCF
            c.jawOut.CFrame = pCF * CFrame.new(side * 0.22 * s, 0, -0.82 * s) * CFrame.Angles(0, math.rad(side * 12) + side * pinch, 0)
            c.jawIn.CFrame  = pCF * CFrame.new(-side * 0.18 * s, 0, -0.78 * s) * CFrame.Angles(0, math.rad(-side * 16) - side * pinch, 0)
        end

        -- Animasi 8 kaki merangkak bergantian
        for _, leg in ipairs(sc.Legs) do
            local zOff = (-0.95 + (leg.idx - 1) * 0.68) * s
            local alt = ((leg.idx + (leg.side > 0 and 1 or 0)) % 2 == 0) and 0 or math.pi
            local swing = (sc.State == "walk") and (math.sin(sc.Phase * 2.4 + alt) * 0.32) or 0
            local lift  = (sc.State == "walk") and (math.max(0, math.cos(sc.Phase * 2.4 + alt)) * 0.22) or 0
            local hipCF = bodyCF * CFrame.new(leg.side * 0.90 * s, -0.05 * s, zOff) * CFrame.Angles(0, swing, math.rad(leg.side * (16 + lift * 45)))
            leg.femur.CFrame = hipCF * CFrame.new(leg.side * 0.45 * s, 0, 0)
            leg.tibia.CFrame = hipCF * CFrame.new(leg.side * 0.92 * s, -0.36 * s, 0) * CFrame.Angles(0, 0, math.rad(-leg.side * 22))
        end
    end

    -- ===== 4. BURUNG ELANG GURUN 3D TERBANG MELAYANG DI ATAS =====
    local function buildDesertEagle(parent, scale)
        local s = scale or rng:NextNumber(1.15, 1.65)
        local m = Instance.new("Model")
        m.Name = "DesertEagle"

        local C_PLUM  = rgb(66, 46, 32)
        local C_DARK  = rgb(38, 28, 22)
        local C_HEAD  = rgb(232, 226, 212)
        local C_BEAK  = rgb(222, 170, 44)

        local eg = {
            Model = m, Scale = s,
            Center = Vector3.zero,
            Radius = rng:NextNumber(85, 225),
            Alt = rng:NextNumber(52, 118),
            Angle = rng:NextNumber(0, TAU),
            AngSpeed = rng:NextNumber(0.18, 0.34) * (rng:NextInteger(0, 1) == 0 and 1 or -1),
            FlapPhase = rng:NextNumber(0, TAU),
            Ellip = rng:NextNumber(0.72, 1.18),
        }

        eg.Torso  = mkPart(m, "Part", "Torso", Vector3.new(1.55 * s, 1.25 * s, 3.8 * s), C_PLUM, Enum.Material.Fabric)
        eg.Chest  = mkPart(m, "WedgePart", "Chest", Vector3.new(1.40 * s, 1.15 * s, 1.45 * s), C_PLUM, Enum.Material.Fabric)
        eg.Head   = mkPart(m, "Part", "Head", Vector3.new(1.05 * s, 1.0 * s, 1.45 * s), C_HEAD, Enum.Material.Fabric)
        eg.Beak   = mkPart(m, "WedgePart", "Beak", Vector3.new(0.44 * s, 0.42 * s, 0.95 * s), C_BEAK, Enum.Material.SmoothPlastic)
        eg.TailC  = mkPart(m, "WedgePart", "TailC", Vector3.new(1.55 * s, 0.22 * s, 2.2 * s), C_HEAD, Enum.Material.Fabric)
        eg.TailL  = mkPart(m, "WedgePart", "TailL", Vector3.new(1.15 * s, 0.20 * s, 2.0 * s), C_HEAD, Enum.Material.Fabric)
        eg.TailR  = mkPart(m, "WedgePart", "TailR", Vector3.new(1.15 * s, 0.20 * s, 2.0 * s), C_HEAD, Enum.Material.Fabric)

        eg.Wings = {}
        for _, side in ipairs({ -1, 1 }) do
            eg.Wings[side] = {
                inner = mkPart(m, "Part", "WingInner", Vector3.new(3.6 * s, 0.28 * s, 2.25 * s), C_PLUM, Enum.Material.Fabric),
                outer = mkPart(m, "WedgePart", "WingOuter", Vector3.new(1.85 * s, 0.22 * s, 3.8 * s), C_DARK, Enum.Material.Fabric),
                tip1  = mkPart(m, "Part", "FeatherTip1", Vector3.new(1.55 * s, 0.14 * s, 0.42 * s), C_DARK, Enum.Material.Fabric),
                tip2  = mkPart(m, "Part", "FeatherTip2", Vector3.new(1.45 * s, 0.14 * s, 0.38 * s), C_DARK, Enum.Material.Fabric),
            }
        end

        m.Parent = parent
        return eg
    end

    local function poseEagle(eg, dt, now)
        local s = eg.Scale
        eg.Angle = eg.Angle + eg.AngSpeed * dt
        local x = eg.Center.X + math.cos(eg.Angle) * eg.Radius
        local z = eg.Center.Z + math.sin(eg.Angle) * eg.Radius * eg.Ellip
        local y = eg.Center.Y + eg.Alt + math.sin(now * 0.65 + eg.FlapPhase) * 6.5

        -- Arah terbang tangensial terhadap orbit lingkaran
        local dx = -math.sin(eg.Angle) * eg.Radius * eg.AngSpeed
        local dz =  math.cos(eg.Angle) * eg.Radius * eg.Ellip * eg.AngSpeed
        local yaw = math.atan2(-dx, -dz)
        local bank = (eg.AngSpeed > 0) and math.rad(18) or math.rad(-18)

        -- Siklus bergantian antara melayang tenang (gliding) dan mengepak kuat (flapping)
        local flapCycle = math.sin(now * 0.42 + eg.FlapPhase)
        local flapAmp = (flapCycle > 0.15) and (math.sin(now * 6.8 + eg.FlapPhase) * 0.52) or (math.sin(now * 1.4 + eg.FlapPhase) * 0.06)

        local rootCF = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(0, 0, bank)
        eg.Torso.CFrame = rootCF
        eg.Chest.CFrame = rootCF * CFrame.new(0, 0.05 * s, -2.5 * s)
        eg.Head.CFrame  = rootCF * CFrame.new(0, 0.18 * s, -2.8 * s)
        eg.Beak.CFrame  = rootCF * CFrame.new(0, 0.08 * s, -3.85 * s) * CFrame.Angles(math.rad(-12), 0, 0)

        eg.TailC.CFrame = rootCF * CFrame.new(0, 0.08 * s, 2.8 * s) * CFrame.Angles(0, math.rad(180), 0)
        eg.TailL.CFrame = rootCF * CFrame.new(-0.75 * s, 0.06 * s, 2.7 * s) * CFrame.Angles(0, math.rad(162), 0)
        eg.TailR.CFrame = rootCF * CFrame.new(0.75 * s, 0.06 * s, 2.7 * s) * CFrame.Angles(0, math.rad(-162), 0)

        for _, side in ipairs({ -1, 1 }) do
            local w = eg.Wings[side]
            local shCF = rootCF * CFrame.new(side * 0.72 * s, 0.18 * s, -0.35 * s) * CFrame.Angles(0, 0, side * flapAmp)
            w.inner.CFrame = shCF * CFrame.new(side * 1.8 * s, 0, 0)
            local outCF = shCF * CFrame.new(side * 3.55 * s, 0, 0.15 * s) * CFrame.Angles(0, 0, side * flapAmp * 0.55)
            w.outer.CFrame = outCF * CFrame.new(side * 1.85 * s, 0, 0) * CFrame.Angles(0, math.rad(-side * 90), 0)
            w.tip1.CFrame  = outCF * CFrame.new(side * 3.75 * s, 0, -0.38 * s) * CFrame.Angles(0, math.rad(side * 14), 0)
            w.tip2.CFrame  = outCF * CFrame.new(side * 3.65 * s, 0, 0.25 * s) * CFrame.Angles(0, math.rad(-side * 10), 0)
        end
    end

    -- ===== 5. BOLA RUMPUT KERING GURUN (TUMBLEWEED 3D BERGULING DITIUP ANGIN) =====
    local WIND_DIR  = Vector3.new(0.92, 0, -0.39).Unit
    local WIND_AXIS = Vector3.new(-WIND_DIR.Z, 0, WIND_DIR.X).Unit -- Sumbu putar tegak lurus arah angin

    local function buildDesertTumbleweed(parent, radius)
        local r = radius or rng:NextNumber(1.85, 2.95)
        local m = Instance.new("Model")
        m.Name = "DesertTumbleweed"

        local hub = mkPart(m, "Part", "Hub", Vector3.new(r * 0.35, r * 0.35, r * 0.35), rgb(138, 108, 64), Enum.Material.Wood, CFrame.new(0, 0, 0), Enum.PartType.Ball)
        hub.Transparency = 1
        hub.CastShadow = false
        m.PrimaryPart = hub

        local twigColors = { rgb(156, 126, 74), rgb(136, 106, 60), rgb(174, 144, 88), rgb(118, 92, 52) }
        local twigCount = isMobile and 12 or 16
        for i = 1, twigCount do
            local col = twigColors[(i % #twigColors) + 1]
            local mat = (i % 3 == 0) and Enum.Material.Fabric or Enum.Material.Wood
            local len = r * rng:NextNumber(1.45, 2.05)
            local thick = r * rng:NextNumber(0.055, 0.088)
            local ox = rng:NextNumber(-r * 0.36, r * 0.36)
            local oy = rng:NextNumber(-r * 0.36, r * 0.36)
            local oz = rng:NextNumber(-r * 0.36, r * 0.36)
            local rx = rng:NextNumber(0, TAU)
            local ry = rng:NextNumber(0, TAU)
            local rz = rng:NextNumber(0, TAU)
            mkPart(m, "Part", "Twig" .. i, Vector3.new(thick, thick, len), col, mat,
                CFrame.new(ox, oy, oz) * CFrame.Angles(rx, ry, rz))
        end

        -- Tambahan 4 ranting lengkung luar agar siluet bola rumput kering terlihat kusut alami
        for i = 1, 4 do
            local ang = (i / 4) * TAU
            local col = twigColors[(i % #twigColors) + 1]
            mkPart(m, "Part", "RimTwig" .. i, Vector3.new(r * 0.07, r * 0.07, r * 1.35), col, Enum.Material.Wood,
                CFrame.Angles(ang, ang * 0.7, ang * 0.4) * CFrame.new(0, r * 0.68, 0))
        end

        m.Parent = parent
        return {
            Model       = m,
            Radius      = r,
            Pos         = Vector3.zero,
            GroundY     = 0,
            Speed       = rng:NextNumber(11.5, 22.0),
            RollAngle   = rng:NextNumber(0, TAU),
            WobbleAxis  = Vector3.new(rng:NextNumber(-0.3, 0.3), 1, rng:NextNumber(-0.3, 0.3)).Unit,
            WobblePhase = rng:NextNumber(0, TAU),
            BouncePhase = rng:NextNumber(0, TAU),
            BounceSpeed = rng:NextNumber(3.4, 5.8),
            BounceAmp   = rng:NextNumber(0.55, 1.55),
            GroundTimer = 0,
        }
    end

    -- ===== 6. MUSIK BGM GURUN PASIR (CUSTOM MP3 GITHUB + CACHE LOKAL + SINKRON VOLUME MUSIM) =====
    local DESERT_AUDIO_BASE = "https://raw.githubusercontent.com/KurooNeko874/Universal-Script/main/assets/"
    local DESERT_AUDIO_CACHE = {}

    local function resolveDesertAudio(fileName)
        if DESERT_AUDIO_CACHE[fileName] then return DESERT_AUDIO_CACHE[fileName] end
        local getAsset = getcustomasset or getsynasset
        if type(getAsset) ~= "function" then return nil end

        local cacheDir = "KurooAudioCache"
        local localPath = cacheDir .. "/" .. fileName
        if makefolder and isfolder and not isfolder(cacheDir) then
            pcall(makefolder, cacheDir)
        end

        local hasLocal = false
        if isfile then
            local okF, ex = pcall(isfile, localPath)
            if okF and ex then
                if readfile then
                    local okR, data = pcall(readfile, localPath)
                    if okR and type(data) == "string" and #data > 10000 then
                        hasLocal = true
                    end
                else
                    hasLocal = true
                end
            end
        end

        if not hasLocal and writefile then
            local url = DESERT_AUDIO_BASE .. fileName
            local bin = nil
            local okG, resG = pcall(function() return game:HttpGet(url) end)
            if okG and type(resG) == "string" and #resG > 10000 then
                bin = resG
            else
                local httpReq = (typeof(request) == "function" and request)
                    or (typeof(http_request) == "function" and http_request)
                    or (syn and typeof(syn.request) == "function" and syn.request)
                    or (fluxus and typeof(fluxus.request) == "function" and fluxus.request)
                    or (http and typeof(http.request) == "function" and http.request)
                if httpReq then
                    local okR, resp = pcall(function() return httpReq({ Url = url, Method = "GET" }) end)
                    if okR and type(resp) == "table" and type(resp.Body) == "string" and #resp.Body > 10000 then
                        bin = resp.Body
                    end
                end
            end
            if bin then
                pcall(writefile, localPath, bin)
                hasLocal = true
            end
        end

        if not hasLocal then return nil end
        local okA, uri = pcall(getAsset, localPath)
        if okA and type(uri) == "string" and uri ~= "" then
            DESERT_AUDIO_CACHE[fileName] = uri
            return uri
        end
        return nil
    end

    local function stopDesertBgm()
        if D.BgmSound then
            pcall(function() D.BgmSound:Stop(); D.BgmSound:Destroy() end)
            D.BgmSound = nil
        end
        for _, ch in ipairs(SoundService:GetChildren()) do
            if ch:IsA("Sound") and ch.Name == "KurooDesert_BGM" then
                pcall(function() ch:Stop(); ch:Destroy() end)
            end
        end
    end

    local function startDesertBgm(myTok)
        stopDesertBgm()
        task.spawn(function()
            local uri = resolveDesertAudio("desert_bgm.mp3")
            if D.Token ~= myTok or not uri then return end
            local snd = Instance.new("Sound")
            snd.Name = "KurooDesert_BGM"
            snd.SoundId = uri
            snd.Looped = true
            snd.Volume = 0
            snd.Parent = SoundService
            D.BgmSound = snd
            pcall(function() snd:Play() end)
            for step = 1, 20 do
                if D.Token ~= myTok or D.BgmSound ~= snd then return end
                local targetVol = SeasonAudio.IsEnabled() and math.clamp(SeasonAudio.GetVolume() * 0.78, 0, 1) or 0
                pcall(function() snd.Volume = targetVol * (step / 20) end)
                task.wait(0.08)
            end
        end)
    end

    -- ===== 7. SPAWN PIRAMIDA 200x200 HASIL EXPORT (data/desert_pyramid_map.lua) =====
    local cachedDesertPyramidData = nil
    local PYRAMID_CENTER_X = -45.18
    local PYRAMID_CENTER_Z = -1106.45
    local PYRAMID_EXCLUSION_R2 = 114 * 114

    local function isInsidePyramidFootprint(x, z)
        if game.PlaceId ~= 17577256698 then return false end
        local dx, dz = x - PYRAMID_CENTER_X, z - PYRAMID_CENTER_Z
        return (dx * dx + dz * dz) < PYRAMID_EXCLUSION_R2
    end

    local function spawnDesertPyramid(parentFolder, myTok)
        if game.PlaceId ~= 17577256698 then return end
        if not cachedDesertPyramidData and type(loadRemoteData) == "function" and type(KUROO_DATA_BASE) == "string" then
            cachedDesertPyramidData = loadRemoteData(KUROO_DATA_BASE .. "/desert_pyramid_map.lua", nil)
        end
        local data = cachedDesertPyramidData
        if type(data) ~= "table" or type(data.Parts) ~= "table" then return end

        local pyrModel = Instance.new("Model")
        pyrModel.Name = "KurooDesert_Pyramid200x200"
        pyrModel.Parent = parentFolder

        for i, e in ipairs(data.Parts) do
            if D.Token ~= myTok or not pyrModel.Parent then return end
            local okP = pcall(function()
                local p = Instance.new(e.c or "Part")
                p.Name = e.n or "PyramidPart"
                p.Anchored = true
                p.CanCollide = (e.cc ~= false)
                p.TopSurface = Enum.SurfaceType.Smooth
                p.BottomSurface = Enum.SurfaceType.Smooth
                p.Size = Vector3.new(e.s[1], e.s[2], e.s[3])
                p.Color = Color3.fromRGB(e.col[1], e.col[2], e.col[3])
                if e.mat and Enum.Material[e.mat] then
                    p.Material = Enum.Material[e.mat]
                end
                if e.sh and p:IsA("Part") and Enum.PartType[e.sh] then
                    p.Shape = Enum.PartType[e.sh]
                end
                if e.tr then p.Transparency = e.tr end
                p.CFrame = CFrame.new(e.p[1], e.p[2], e.p[3])
                    * CFrame.Angles(math.rad(e.r[1]), math.rad(e.r[2]), math.rad(e.r[3]))

                -- PointLight hangat yang seimbang (tidak terlalu silau kena Bloom gurun)
                if type(e.pl) == "table" then
                    local pl = Instance.new("PointLight")
                    pl.Brightness = math.min(tonumber(e.pl.b) or 1.4, 1.45)
                    pl.Range = math.min(tonumber(e.pl.rg) or 40, 48)
                    if type(e.pl.col) == "table" then
                        pl.Color = Color3.fromRGB(e.pl.col[1], e.pl.col[2], e.pl.col[3])
                    end
                    pl.Shadows = false
                    pl.Parent = p
                end

                -- Nyalakan api obor/anglo di dalam & gerbang piramida
                local lowName = string.lower(p.Name)
                if lowName:find("ember", 1, true) or lowName:find("torch", 1, true) then
                    local fire = Instance.new("Fire")
                    fire.Color = Color3.fromRGB(255, 152, 34)
                    fire.SecondaryColor = Color3.fromRGB(255, 56, 12)
                    fire.Heat = 8
                    fire.Size = lowName:find("torch", 1, true) and 3.8 or 6.5
                    fire.Parent = p
                end

                p.Parent = pyrModel
            end)
            if not okP then end
            if i % 40 == 0 then task.wait() end
        end
    end

    function D.Stop(instant)
        D.Token = D.Token + 1
        stopDesertBgm()
        if D.AnimConn then
            pcall(function() D.AnimConn:Disconnect() end)
            D.AnimConn = nil
        end
        D.WindEmitter = nil
        D.GroundWind = nil
        table.clear(D.Scorpions)
        table.clear(D.Eagles)
        table.clear(D.Tumbleweeds)
        if D.Folder then
            pcall(function() D.Folder:Destroy() end)
            D.Folder = nil
        end
        local oldF = workspace:FindFirstChild("KurooDesertSeason")
        if oldF then pcall(function() oldF:Destroy() end) end

        restoreAllTerrainWater(instant == true)
        setDesertTerrainColors(false)
        restoreMapProps(instant == true)
    end

    function D.Start()
        D.Stop(true)
        D.Token = D.Token + 1
        local myTok = D.Token

        local folder = Instance.new("Folder")
        folder.Name = "KurooDesertSeason"
        folder.Parent = workspace
        D.Folder = folder

        pcall(setDesertTerrainColors, true)
        pcall(startSandstormWind, folder)
        pcall(startDesertBgm, myTok)

        local initChar = LocalPlayer.Character
        local initHrp = initChar and initChar:FindFirstChild("HumanoidRootPart")
        local initCenter = initHrp and initHrp.Position or Vector3.new(0, 30, 0)
        if D.WindEmitter and D.WindEmitter.Parent then
            D.WindEmitter.CFrame = CFrame.new(initCenter.X - 24, initCenter.Y + 10, initCenter.Z + 10)
        end
        if D.GroundWind and D.GroundWind.Parent then
            D.GroundWind.CFrame = CFrame.new(initCenter.X - 18, initCenter.Y - 2.2, initCenter.Z + 8)
        end

        -- Jalankan pengeringan air di thread paralel (terdekat player dulu) agar TIDAK memblokir spawn Kaktus/Kalajengking/Elang/Tulang!
        task.spawn(function()
            drainAllTerrainWater(myTok, initCenter)
        end)

        -- Jalankan loop animasi (Angin Pasir + Kalajengking + Elang Terbang) langsung dari awal!
        D.AnimConn = RunService.Heartbeat:Connect(function(dt)
            if D.Token ~= myTok or not folder.Parent then return end
            local cDt = math.min(dt, 0.05)
            local now = os.clock()

            if D.BgmSound and D.BgmSound.Parent then
                local wantVol = SeasonAudio.IsEnabled() and math.clamp(SeasonAudio.GetVolume() * 0.78, 0, 1) or 0
                if math.abs(D.BgmSound.Volume - wantVol) > 0.015 then
                    D.BgmSound.Volume = D.BgmSound.Volume + (wantVol - D.BgmSound.Volume) * math.min(1, cDt * 6)
                end
            end

            local cChar = LocalPlayer.Character
            local cHrp  = cChar and cChar:FindFirstChild("HumanoidRootPart")
            local cam   = workspace.CurrentCamera
            local focus = (cHrp and cHrp.Position) or (cam and cam.CFrame.Position)
            if focus then
                if D.WindEmitter and D.WindEmitter.Parent then
                    D.WindEmitter.CFrame = CFrame.new(focus.X - 24, focus.Y + 10, focus.Z + 10)
                end
                if D.GroundWind and D.GroundWind.Parent then
                    D.GroundWind.CFrame = CFrame.new(focus.X - 18, focus.Y - 2.2, focus.Z + 8)
                end
            end

            -- Update Kalajengking merangkak di pasir
            for _, sc in ipairs(D.Scorpions) do
                sc.Timer = sc.Timer - cDt
                if sc.Timer <= 0 then
                    if sc.State == "walk" then
                        sc.State = "idle"
                        sc.Timer = rng:NextNumber(1.2, 3.0)
                    else
                        sc.State = "walk"
                        sc.Yaw = sc.Yaw + rng:NextNumber(-1.4, 1.4)
                        sc.Timer = rng:NextNumber(2.8, 6.2)
                    end
                end
                if sc.State == "walk" then
                    sc.Phase = sc.Phase + cDt * sc.Speed * 0.72
                    local nx = sc.Pos.X - math.sin(sc.Yaw) * sc.Speed * cDt
                    local nz = sc.Pos.Z - math.cos(sc.Yaw) * sc.Speed * cDt
                    local gy = desertGroundAt(nx, nz, sc.GroundY)
                    if gy and math.abs(gy - sc.GroundY) < 8 then
                        sc.Pos = Vector3.new(nx, gy, nz)
                        sc.GroundY = sc.GroundY + (gy - sc.GroundY) * math.min(1, cDt * 12)
                    else
                        sc.Yaw = sc.Yaw + math.pi * 0.7
                    end
                end
                poseScorpion(sc, now)
            end

            -- Update Burung Elang melayang & mengepak di atas
            for _, eg in ipairs(D.Eagles) do
                poseEagle(eg, cDt, now)
            end

            -- Update Bola Rumput Kering (Tumbleweed) berguling & memantul ditiup angin gurun
            for _, tw in ipairs(D.Tumbleweeds) do
                if tw.Model and tw.Model.Parent then
                    local drift = WIND_DIR * (tw.Speed * cDt)
                    local nx = tw.Pos.X + drift.X
                    local nz = tw.Pos.Z + drift.Z

                    -- Wrap ulang ke sisi hulu angin jika sudah terlalu jauh dari player
                    if focus then
                        local dx, dz = nx - focus.X, nz - focus.Z
                        if (dx * dx + dz * dz) > (245 * 245) then
                            local side = rng:NextNumber(-175, 175)
                            local back = rng:NextNumber(140, 225)
                            nx = focus.X - WIND_DIR.X * back + WIND_AXIS.X * side
                            nz = focus.Z - WIND_DIR.Z * back + WIND_AXIS.Z * side
                            local gyNew = desertGroundAt(nx, nz, focus.Y)
                            if gyNew then tw.GroundY = gyNew end
                        end
                    end

                    tw.GroundTimer = tw.GroundTimer - cDt
                    if tw.GroundTimer <= 0 then
                        tw.GroundTimer = 0.08
                        local gy = desertGroundAt(nx, nz, tw.GroundY)
                        if gy then
                            tw.GroundY = tw.GroundY + (gy - tw.GroundY) * 0.45
                        end
                    end

                    tw.Pos = Vector3.new(nx, tw.GroundY, nz)
                    tw.RollAngle = tw.RollAngle - (tw.Speed * cDt) / math.max(tw.Radius, 0.8)
                    tw.BouncePhase = tw.BouncePhase + cDt * tw.BounceSpeed
                    tw.WobblePhase = tw.WobblePhase + cDt * 1.8

                    local bounceY = math.abs(math.sin(tw.BouncePhase)) * tw.BounceAmp
                    local rollCF = CFrame.fromAxisAngle(WIND_AXIS, tw.RollAngle)
                        * CFrame.fromAxisAngle(tw.WobbleAxis, math.sin(tw.WobblePhase) * 0.28)
                    tw.Model:PivotTo(CFrame.new(tw.Pos.X, tw.GroundY + tw.Radius * 0.92 + bounceY, tw.Pos.Z) * rollCF)
                end
            end
        end)

        task.spawn(function()
            -- 1. Hapus seluruh prop hutan, folder Lake (Boat/Dock/Bench), rumput & Model Sign HUTAN (reversibel!)
            pcall(clearMapProps, myTok)
            if D.Token ~= myTok or not folder.Parent then return end

            -- 1B. Spawn Piramida Mesir Raksasa 200x200 hasil export di Map Hutan!
            pcall(spawnDesertPyramid, folder, myTok)
            if D.Token ~= myTok or not folder.Parent then return end

            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            local center = hrp and hrp.Position or initCenter

            -- 2. Spawn Kaktus 3D di seluruh map (85 PC / 55 Mobile, hindari area dalam Piramida!)
            local cactusCount = isMobile and 55 or 85
            local placedSpots = {}
            local function isFarEnough(x, z, minDist)
                if isInsidePyramidFootprint(x, z) then return false end
                for _, sp in ipairs(placedSpots) do
                    local dx, dz = sp.X - x, sp.Z - z
                    if (dx * dx + dz * dz) < (minDist * minDist) then return false end
                end
                return true
            end

            for i = 1, cactusCount do
                if D.Token ~= myTok or not folder.Parent then return end
                for _ = 1, 14 do
                    local ang = rng:NextNumber(0, TAU)
                    local rad = (i <= 24) and rng:NextNumber(26, 260) or rng:NextNumber(140, 1450)
                    local cx, cz = center.X + math.cos(ang) * rad, center.Z + math.sin(ang) * rad
                    if isFarEnough(cx, cz, 24) then
                        local gy = desertGroundAt(cx, cz, center.Y)
                        if gy then
                            buildDesertCactus(folder, Vector3.new(cx, gy, cz), rng:NextNumber(0, TAU), rng:NextInteger(1, 3))
                            placedSpots[#placedSpots + 1] = Vector3.new(cx, gy, cz)
                            break
                        end
                    end
                end
                if i % 5 == 0 then task.wait() end
            end

            -- 3. Spawn Tulang & Tengkorak Raksasa Gurun (12 PC / 8 Mobile)
            local boneCount = isMobile and 8 or 12
            for i = 1, boneCount do
                if D.Token ~= myTok or not folder.Parent then return end
                for _ = 1, 14 do
                    local ang = rng:NextNumber(0, TAU)
                    local rad = (i <= 5) and rng:NextNumber(30, 180) or rng:NextNumber(140, 720)
                    local bx, bz = center.X + math.cos(ang) * rad, center.Z + math.sin(ang) * rad
                    if isFarEnough(bx, bz, 22) then
                        local gy = desertGroundAt(bx, bz, center.Y)
                        if gy then
                            buildDesertBones(folder, Vector3.new(bx, gy, bz), rng:NextNumber(0, TAU), (i % 2 == 1) and 1 or 2)
                            placedSpots[#placedSpots + 1] = Vector3.new(bx, gy, bz)
                            break
                        end
                    end
                end
                if i % 3 == 0 then task.wait() end
            end

            -- 4. Spawn Kalajengking 3D merangkak di pasir (6 PC / 4 Mobile)
            local scorpCount = isMobile and 4 or 6
            for i = 1, scorpCount do
                if D.Token ~= myTok or not folder.Parent then return end
                for _ = 1, 16 do
                    local ang = rng:NextNumber(0, TAU)
                    local rad = rng:NextNumber(24, 155)
                    local sx, sz = center.X + math.cos(ang) * rad, center.Z + math.sin(ang) * rad
                    if not isInsidePyramidFootprint(sx, sz) then
                        local gy = desertGroundAt(sx, sz, center.Y)
                        if gy then
                            local sc = buildDesertScorpion(folder)
                            sc.Pos = Vector3.new(sx, gy, sz)
                            sc.GroundY = gy
                            poseScorpion(sc, os.clock())
                            D.Scorpions[#D.Scorpions + 1] = sc
                            break
                        end
                    end
                end
                task.wait()
            end

            -- 5. Spawn Burung Elang 3D terbang melayang di langit gurun (6 PC / 4 Mobile)
            local eagleCount = isMobile and 4 or 6
            for _ = 1, eagleCount do
                if D.Token ~= myTok or not folder.Parent then return end
                local eg = buildDesertEagle(folder)
                eg.Center = Vector3.new(center.X + rng:NextNumber(-160, 160), center.Y, center.Z + rng:NextNumber(-160, 160))
                poseEagle(eg, 0, os.clock())
                D.Eagles[#D.Eagles + 1] = eg
            end

            -- 6. Spawn Bola Rumput Kering Gurun (Tumbleweed) berguling ditiup angin (10 PC / 6 Mobile)
            local twCount = isMobile and 6 or 10
            for i = 1, twCount do
                if D.Token ~= myTok or not folder.Parent then return end
                for _ = 1, 12 do
                    local ang = rng:NextNumber(0, TAU)
                    local rad = rng:NextNumber(25, 210)
                    local tx, tz = center.X + math.cos(ang) * rad, center.Z + math.sin(ang) * rad
                    local gy = desertGroundAt(tx, tz, center.Y)
                    if gy then
                        local tw = buildDesertTumbleweed(folder)
                        tw.Pos = Vector3.new(tx, gy, tz)
                        tw.GroundY = gy
                        tw.Model:PivotTo(CFrame.new(tx, gy + tw.Radius * 0.92, tz))
                        D.Tumbleweeds[#D.Tumbleweeds + 1] = tw
                        break
                    end
                end
                if i % 3 == 0 then task.wait() end
            end
        end)
    end

    return D
end)()
Season._StopDesert = DesertSys.Stop

local function applySeasonMode(modeName)
    seasonTaskId = seasonTaskId + 1
    local myTaskId = seasonTaskId

    if modeName == "Normal (OFF)" or modeName == "Default" then
        disableSeasonMode(false)
        notify("Season Mode", "Map dikembalikan ke kondisi normal.", 2)
        return
    end

    if modeName ~= "Padang Gurun Pasir" then
        pcall(DesertSys.Stop, true)
    end

    if modeName == "Christmas Winter" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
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
                -- 5. Spawn kado Natal & Snowman seluas 2000 stud + Pohon Natal 3D Semi-Realistis + Rusa + Beruang Kutub di es!
                spawnRandomChristmasGifts(isMobile and 80 or 132)
                pcall(XmasZoo.Start)
                notify("Season Mode", "Christmas Winter aktif! (Es + Salju 3D + Pohon Natal + Beruang Kutub + Kado/Snowman 2000 stud)", 3)
            end
        end)
    elseif modeName == "Musim Hujan" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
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
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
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
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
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
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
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
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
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
    elseif modeName == "Alien Invasion" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        setWeatherMode("Normal")
        activeSeasonMode = "Alien Invasion"
        Season.Active = "Alien Invasion"
        notify("Season Mode", "Mengaktifkan Alien Invasion (UFO Jatuh + Air Radioaktif + 3 Alien + UFO Langit)...", 2.5)

        if not SkyShaderPresets["Alien Invasion"] then
            SkyShaderPresets["Alien Invasion"] = {
                ClockTime  = 19.35,
                Brightness = 1.55,
                Ambient    = Color3.fromRGB(38, 86, 58),
                Outdoor    = Color3.fromRGB(58, 128, 82),
                Exposure   = 0.08,
                Skybox = {
                    Bk = "rbxassetid://18603249071",
                    Dn = "rbxassetid://18603241716",
                    Ft = "rbxassetid://18603244510",
                    Lf = "rbxassetid://18603245276",
                    Rt = "rbxassetid://18603246382",
                    Up = "rbxassetid://18603261859",
                    StarCount = 4500,
                    SunSize   = 10,
                    MoonSize  = 16,
                },
                Atmosphere = {
                    Density = 0.36,
                    Offset  = 0.14,
                    Color   = Color3.fromRGB(92, 186, 122),
                    Decay   = Color3.fromRGB(24, 62, 40),
                    Glare   = 0.3,
                    Haze    = 2.1,
                },
                Bloom = { Intensity = 0.85, Size = 30, Threshold = 0.82 },
                CC    = { Brightness = 0.01, Contrast = 0.14, Saturation = 0.12, TintColor = Color3.fromRGB(214, 255, 224) },
                SunRays = { Intensity = 0.08, Spread = 0.7 },
                Clouds = { Cover = 0.82, Density = 0.78, Color = Color3.fromRGB(76, 128, 96) },
            }
        end
        applySkyShaderPreset("Alien Invasion")

        -- 1. Ubah air Terrain menjadi HIJAU RADIOAKTIF MENYALA + nuansa tanah terpapar radiasi
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local alienTerrain = {
                [Enum.Material.Grass]      = Color3.fromRGB(64, 108, 68),
                [Enum.Material.LeafyGrass] = Color3.fromRGB(58, 98, 62),
                [Enum.Material.Ground]     = Color3.fromRGB(58, 68, 56),
                [Enum.Material.Mud]        = Color3.fromRGB(48, 62, 46),
            }
            for mat, col in pairs(alienTerrain) do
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
                terrain.WaterColor        = Color3.fromRGB(52, 255, 86) -- Air hijau radioaktif!
                terrain.WaterTransparency = 0.12
                terrain.WaterReflectance  = 0.42
                terrain.WaterWaveSize     = 0.16
                terrain.WaterWaveSpeed    = 7
            end)
        end

        -- 2. Ubah Part Air (jika map pakai BasePart air) jadi hijau radioaktif, lalu jalankan AlienInvasionSys!
        task.spawn(function()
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
                        inst.Material     = Enum.Material.Neon
                        inst.Color        = Color3.fromRGB(52, 245, 78)
                        inst.Transparency = 0.22
                    end)
                end
                processed = processed + 1
                if processed % 400 == 0 then
                    task.wait()
                end
            end
            if seasonTaskId == myTaskId then
                pcall(AlienInvasionSys.Start)
                SeasonAudio.Play("AlienInvasion")
                notify("Season Mode", "Alien Invasion aktif! (UFO Jatuh di Danau Radioaktif + 3 Alien + UFO Langit + SFX)", 3)
            end
        end)
    elseif modeName == "Jurassic Era" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        setWeatherMode("Normal")
        activeSeasonMode = "Jurassic Era"
        Season.Active = "Jurassic Era"
        notify("Season Mode", "Mengaktifkan Jurassic Era (1 T-Rex Raksasa + Pterodactyl + Hutan Purba)...", 2.5)

        if not SkyShaderPresets["Jurassic Era"] then
            SkyShaderPresets["Jurassic Era"] = {
                ClockTime  = 16.65,
                Brightness = 1.65,
                Ambient    = Color3.fromRGB(68, 78, 58),
                Outdoor    = Color3.fromRGB(108, 118, 92),
                Exposure   = -0.06,
                Skybox = {
                    Bk = "rbxassetid://18603249071",
                    Dn = "rbxassetid://18603241716",
                    Ft = "rbxassetid://18603244510",
                    Lf = "rbxassetid://18603245276",
                    Rt = "rbxassetid://18603246382",
                    Up = "rbxassetid://18603261859",
                    StarCount = 1500,
                    SunSize   = 18,
                    MoonSize  = 11,
                },
                Atmosphere = {
                    Density = 0.40,
                    Offset  = 0.14,
                    Color   = Color3.fromRGB(158, 166, 138),
                    Decay   = Color3.fromRGB(88, 96, 74),
                    Glare   = 0.18,
                    Haze    = 2.4,
                },
                Bloom = { Intensity = 0.36, Size = 24, Threshold = 0.94 },
                CC    = { Brightness = -0.02, Contrast = 0.15, Saturation = 0.04, TintColor = Color3.fromRGB(224, 234, 214) },
                SunRays = { Intensity = 0.10, Spread = 0.7 },
                Clouds = { Cover = 0.88, Density = 0.85, Color = Color3.fromRGB(132, 140, 126) },
            }
        end
        applySkyShaderPreset("Jurassic Era")
        setWeatherMode("Hujan (Rain)")
        applyWetGround(0.75)

        -- Warna Terrain hutan purba & air danau rawa zamrud purba
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local jurTerrain = {
                [Enum.Material.Grass]      = Color3.fromRGB(48, 98, 44),
                [Enum.Material.LeafyGrass] = Color3.fromRGB(42, 88, 38),
                [Enum.Material.Ground]     = Color3.fromRGB(78, 62, 42),
                [Enum.Material.Mud]        = Color3.fromRGB(64, 52, 36),
                [Enum.Material.Rock]       = Color3.fromRGB(88, 84, 72),
            }
            for mat, col in pairs(jurTerrain) do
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
                terrain.WaterColor        = Color3.fromRGB(42, 88, 68) -- Air rawa/danau purba
                terrain.WaterTransparency = 0.14
                terrain.WaterReflectance  = 0.22
                terrain.WaterWaveSize     = 0.18
                terrain.WaterWaveSpeed    = 8
            end)
        end

        pcall(JurassicSys.Start)
    elseif modeName == "New Year 2027" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        setWeatherMode("Normal")
        activeSeasonMode = "New Year 2027"
        Season.Active = "New Year 2027"
        notify("Season Mode", "Mengaktifkan New Year 2027 (Malam Bersalju + Festival Hutan + Danau Cair + Snowman + Kembang Api)...", 3)

        -- 1. Suasana Malam Tahun Baru Berbintang + Bloom Hangat (agar neon, lampion, Torii & kembang api menyala memukau!)
        if not SkyShaderPresets["New Year 2027"] then
            SkyShaderPresets["New Year 2027"] = {
                ClockTime  = 23.25,
                Brightness = 1.25,
                Ambient    = Color3.fromRGB(52, 64, 94),
                Outdoor    = Color3.fromRGB(78, 96, 136),
                Exposure   = 0.12,
                Skybox = {
                    StarCount = 5000,
                    SunSize   = 8,
                    MoonSize  = 15,
                },
                Atmosphere = {
                    Density = 0.30,
                    Offset  = 0.12,
                    Color   = Color3.fromRGB(38, 56, 92),
                    Decay   = Color3.fromRGB(16, 24, 46),
                    Glare   = 0.15,
                    Haze    = 1.65,
                },
                Bloom = { Intensity = 0.72, Size = 28, Threshold = 0.82 },
                CC    = { Brightness = 0.02, Contrast = 0.12, Saturation = 0.10, TintColor = Color3.fromRGB(224, 234, 255) },
                SunRays = { Intensity = 0.0, Spread = 0.5 },
                Clouds = { Cover = 0.38, Density = 0.42, Color = Color3.fromRGB(46, 60, 92) },
            }
        end
        applySkyShaderPreset("New Year 2027")

        -- 2. Hujan Salju 3D (Preset Winter) + Suara Malam Musim Dingin
        setWeatherMode("Snowfall (Salju)")
        SeasonAudio.Play("NewYearNight")

        -- 3. Warna Terrain Salju Preset Winter (dengan kontras frost halus pada jalan festival & TANPA membekukan air!)
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            local nyTerrainOverrides = {
                [Enum.Material.Ground]   = Color3.fromRGB(158, 152, 148), -- Jalan tanah festival tetap terbaca di atas salju
                [Enum.Material.Pavement] = Color3.fromRGB(174, 188, 208), -- Trotoar/alun-alun frost
                [Enum.Material.Sand]     = Color3.fromRGB(208, 216, 226), -- Tepi danau berembun salju
            }
            for mat, snowCol in pairs(SEASON_TERRAIN_SNOW_COLORS) do
                if seasonTerrainSnapshots[mat] == nil then
                    local ok, orig = pcall(function() return terrain:GetMaterialColor(mat) end)
                    if ok and orig then
                        seasonTerrainSnapshots[mat] = orig
                    end
                end
                pcall(function()
                    terrain:SetMaterialColor(mat, nyTerrainOverrides[mat] or snowCol)
                end)
            end

            -- AIR TETAP CAIR (TIDAK DIBEKUKAN!) -> Air danau malam reflektif untuk memantulkan Torii Gate & kembang api!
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
                terrain.WaterColor        = Color3.fromRGB(18, 38, 68)
                terrain.WaterTransparency = 0.22
                terrain.WaterReflectance  = 0.72
                terrain.WaterWaveSize     = 0.08
                terrain.WaterWaveSpeed    = 5
            end)
        end

        -- 4. Ubah part rumput/tanah map menjadi salju (LEWATI air & LEWATI bangunan custom KurooNewYear2027!) + Start NewYear2027Sys
        task.spawn(function()
            local descendants = workspace:GetDescendants()
            local processed = 0
            for _, inst in ipairs(descendants) do
                if seasonTaskId ~= myTaskId then return end
                if not isWaterPart(inst) and shouldSnowifyPart(inst) then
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
                pcall(NewYear2027Sys.Start)
            end
        end)
    elseif modeName == "Padang Gurun Pasir" then
        clearSeasonGifts()
        pcall(XmasZoo.Stop)
        pcall(DreamcoreSys.Stop)
        pcall(AmazonSys.Stop)
        pcall(ChinaBambooSys.Stop)
        pcall(AlienInvasionSys.Stop)
        pcall(JurassicSys.Stop)
        pcall(NewYear2027Sys.Stop)
        pcall(DesertSys.Stop, true)
        pcall(restoreWetGround)
        VisualEnv.SetCinematicBorder(false, false)
        restoreSeasonMap(true)
        setWeatherMode("Normal")
        activeSeasonMode = "Padang Gurun Pasir"
        Season.Active = "Padang Gurun Pasir"
        notify("Season Mode", "Mengaktifkan Padang Gurun Pasir (Hapus Pohon & Air + Badai Pasir + Kaktus + Tulang + Kalajengking + Elang)...", 3)

        -- 1. Atmosfer Gurun Pasir Terik & Berdebu Emas
        if not SkyShaderPresets["Padang Gurun Pasir"] then
            SkyShaderPresets["Padang Gurun Pasir"] = {
                ClockTime  = 14.35,
                Brightness = 2.65,
                Ambient    = Color3.fromRGB(168, 134, 92),
                Outdoor    = Color3.fromRGB(224, 184, 128),
                Exposure   = 0.16,
                Skybox = {
                    StarCount = 0,
                    SunSize   = 26,
                    MoonSize  = 10,
                },
                Atmosphere = {
                    Density = 0.36,
                    Offset  = 0.18,
                    Color   = Color3.fromRGB(232, 198, 146),
                    Decay   = Color3.fromRGB(172, 128, 78),
                    Glare   = 0.58,
                    Haze    = 2.35,
                },
                Bloom = { Intensity = 0.42, Size = 22, Threshold = 0.90 },
                CC    = { Brightness = 0.04, Contrast = 0.14, Saturation = 0.08, TintColor = Color3.fromRGB(255, 236, 202) },
                SunRays = { Intensity = 0.28, Spread = 0.72 },
                Clouds = { Cover = 0.18, Density = 0.25, Color = Color3.fromRGB(248, 228, 194) },
            }
        end
        applySkyShaderPreset("Padang Gurun Pasir")

        -- 2. Audio Angin Gurun & Langsung Jalankan DesertSys SEGERA (tanpa menunggu loop BasePart!)
        SeasonAudio.Play("DesertWind")
        local okDesert, errDesert = pcall(DesertSys.Start)
        if not okDesert then
            warn("[KurooDesert] DesertSys.Start error:", errDesert)
        end

        -- 3. Ubah BasePart rumput/tanah map menjadi pasir gurun (untuk map non-terrain) secara paralel
        task.spawn(function()
            local descendants = workspace:GetDescendants()
            local processed = 0
            for _, inst in ipairs(descendants) do
                if seasonTaskId ~= myTaskId then return end
                if not isWaterPart(inst) and shouldSnowifyPart(inst) then
                    if not seasonPartSnapshots[inst] then
                        seasonPartSnapshots[inst] = {
                            Color = inst.Color,
                            Material = inst.Material,
                        }
                    end
                    local isStone = (inst.Material == Enum.Material.Rock or inst.Material == Enum.Material.Slate)
                    pcall(function()
                        inst.Material = isStone and Enum.Material.Sandstone or Enum.Material.Sand
                        inst.Color = isStone and Color3.fromRGB(178, 134, 88) or Color3.fromRGB(218, 182, 126)
                    end)
                end
                processed = processed + 1
                if processed % 350 == 0 then
                    task.wait()
                end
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
        "Alien Invasion",
        "Jurassic Era",
        "New Year 2027",
        "Padang Gurun Pasir",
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

Season._SyncCinematicBorderUI = function(state)
    isSyncingEnvUI = true
    if cinematicBorderToggle then
        pcall(function() cinematicBorderToggle:Set(state == true) end)
    end
    isSyncingEnvUI = false
end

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

local THEME_FILE = "KurooHUB/theme.txt"
local function loadSavedTheme()
    local ok, data = pcall(function()
        if isfile and readfile and isfile(THEME_FILE) then
            return tostring(readfile(THEME_FILE)):gsub("%s+", "")
        end
        return nil
    end)
    if ok and (data == "DeathNote" or data == "Persona5") then
        return data
    end
    return "Persona5"
end

local function saveTheme(themeKey)
    pcall(function()
        if makefolder and isfolder and not isfolder("KurooHUB") then
            makefolder("KurooHUB")
        end
        if writefile then
            writefile(THEME_FILE, themeKey)
        end
    end)
end

local function applyTheme(themeKey, shouldSave)
    ctx.CurrentTheme = themeKey
    if shouldSave then
        saveTheme(themeKey)
    end
    if window and window.SetTheme then
        window:SetTheme(themeKey)
    end
    if type(ctx._themeListeners) == "table" then
        for _, fn in ipairs(ctx._themeListeners) do
            pcall(fn, themeKey)
        end
    end
end

local savedThemeKey = loadSavedTheme()
local savedThemeLabel = (savedThemeKey == "DeathNote") and "L Death Note" or "Persona 5"
ctx.CurrentTheme = savedThemeKey

local sectionTheme = tabVisuals:AddSection({ Name = "Theme" })
local isInitTheme = true
sectionTheme:AddDropdown({
    Name = "UI Theme",
    Options = {
        "Persona 5",
        "L Death Note",
    },
    Default = savedThemeLabel,
    Callback = function(selected)
        if isInitTheme then return end
        local themeKey = (selected == "L Death Note") and "DeathNote" or "Persona5"
        applyTheme(themeKey, true)
        notify("Theme", selected, 2)
    end,
})
isInitTheme = false

if savedThemeKey ~= "Persona5" then
    task.defer(function()
        applyTheme(savedThemeKey, false)
    end)
end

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