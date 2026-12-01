local Assets = require("src.assets")

local Cinematic = {}
Cinematic.__index = Cinematic

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function lerp(a, b, t)
    return a + (b - a) * t
end

-- ============================================================================
-- Easing Functions
-- ============================================================================
local Easings = {}

function Easings.linear(t)
    return clamp(t, 0, 1)
end

function Easings.inQuad(t)
    local x = clamp(t, 0, 1)
    return x * x
end

function Easings.outQuad(t)
    local x = clamp(t, 0, 1)
    return 1 - (1 - x) * (1 - x)
end

function Easings.inOutQuad(t)
    local x = clamp(t, 0, 1)
    if x < 0.5 then
        return 2 * x * x
    end
    local f = -2 * x + 2
    return 1 - (f * f) * 0.5
end

function Easings.outBack(t)
    local x = clamp(t, 0, 1)
    local c1 = 1.70158
    local c3 = c1 + 1.0
    local u = x - 1.0
    return 1.0 + c3 * u * u * u + c1 * u * u
end

function Easings.outBounce(t)
    local x = clamp(t, 0, 1)
    local n1 = 7.5625
    local d1 = 2.75
    if x < 1 / d1 then
        return n1 * x * x
    elseif x < 2 / d1 then
        x = x - 1.5 / d1
        return n1 * x * x + 0.75
    elseif x < 2.5 / d1 then
        x = x - 2.25 / d1
        return n1 * x * x + 0.9375
    else
        x = x - 2.625 / d1
        return n1 * x * x + 0.984375
    end
end

Cinematic.Easings = Easings

local function resolveEasing(spec)
    if type(spec) == "function" then
        return spec
    end
    if type(spec) == "string" and Easings[spec] then
        return Easings[spec]
    end
    return Easings.linear
end

-- ============================================================================
-- Procedural Placeholder Sound Synthesizer (safe when love.audio is disabled)
-- ============================================================================
local soundDataCache = {}
local imagePathCache = {}

local function generatePlaceholderSoundData(preset)
    if not (love and love.sound and love.sound.newSoundData) then
        return nil
    end
    local key = tostring(preset or "chime")
    if soundDataCache[key] ~= nil then
        return soundDataCache[key] or nil
    end

    local sampleRate = 22050
    local duration = 0.35
    if key == "whoosh" then
        duration = 0.42
    elseif key == "fade" then
        duration = 0.75
    elseif key == "pulse" then
        duration = 0.48
    elseif key == "click" or key == "tick" then
        duration = 0.08
    elseif key == "confirm" or key == "alert" then
        duration = 0.44
    end

    local sampleCount = math.max(128, math.floor(sampleRate * duration))
    local ok, data = pcall(love.sound.newSoundData, sampleCount, sampleRate, 16, 1)
    if not ok or not data then
        soundDataCache[key] = false
        return nil
    end

    local noiseState = 1234567
    local function nextNoise()
        noiseState = (1103515245 * noiseState + 12345) % 2147483648
        return (noiseState / 1073741824) - 1.0
    end

    local smoothNoise = 0
    for i = 0, sampleCount - 1 do
        local t = i / sampleRate
        local u = i / math.max(1, sampleCount - 1)
        local env = math.sin(math.min(1, u * 10) * math.pi * 0.5) * ((1 - u) ^ 1.6)
        local sample = 0

        if key == "whoosh" then
            local raw = nextNoise()
            local cutoff = 0.05 + 0.28 * math.sin(u * math.pi)
            smoothNoise = smoothNoise + (raw - smoothNoise) * cutoff
            sample = smoothNoise * math.sin(u * math.pi) * 0.45
        elseif key == "fade" then
            local freq = 140 + 45 * u
            sample = (math.sin(2 * math.pi * freq * t) * 0.6 + math.sin(2 * math.pi * (freq * 1.5) * t) * 0.25)
                * math.sin(u * math.pi) * 0.28
        elseif key == "pulse" then
            local freq = 180 + 140 * (1 - u)
            sample = (math.sin(2 * math.pi * freq * t) + 0.35 * math.sin(2 * math.pi * freq * 2 * t)) * env * 0.34
        elseif key == "click" or key == "tick" then
            local freq = (key == "tick") and 1150 or 880
            sample = math.sin(2 * math.pi * freq * t) * ((1 - u) ^ 3.5) * 0.36
        elseif key == "confirm" or key == "alert" then
            local freq = (u < 0.45) and 523.25 or 659.25
            if key == "alert" then
                freq = (u < 0.5) and 660 or 880
            end
            sample = (math.sin(2 * math.pi * freq * t) * 0.7 + math.sin(2 * math.pi * freq * 2 * t) * 0.2) * env * 0.32
        else
            local f1 = 440
            local f2 = 659.25
            sample = (math.sin(2 * math.pi * f1 * t) * 0.55 + math.sin(2 * math.pi * f2 * t) * 0.45) * env * 0.30
        end

        data:setSample(i, clamp(sample, -0.95, 0.95))
    end

    soundDataCache[key] = data
    return data
end

local function playSoundEvent(ev, activeSources)
    local label = ev.preset or ev.sound or ev.path or "chime"
    if not (love and love.audio and love.audio.newSource) then
        return false, label
    end

    local source = nil
    if type(ev.path) == "string" and love.filesystem and love.filesystem.getInfo(ev.path, "file") ~= nil then
        local ok, src = pcall(love.audio.newSource, ev.path, "static")
        if ok and src then
            source = src
            label = ev.path
        end
    end

    if not source then
        local data = generatePlaceholderSoundData(ev.preset or ev.sound or "chime")
        if data then
            local ok, src = pcall(love.audio.newSource, data, "static")
            if ok and src then
                source = src
            end
        end
    end

    if not source then
        return false, label
    end

    if ev.volume ~= nil and source.setVolume then
        source:setVolume(clamp(ev.volume, 0, 1))
    end
    if ev.pitch ~= nil and source.setPitch then
        source:setPitch(math.max(0.1, ev.pitch))
    end

    local okPlay = pcall(source.play, source)
    if okPlay and activeSources then
        activeSources[#activeSources + 1] = source
    end
    return okPlay, label
end

-- ============================================================================
-- Drawable & Quad Resolution
-- ============================================================================
local function resolveDrawable(texSpec, fallbackW, fallbackH, spriteOpts)
    if texSpec == nil then
        return nil
    end
    if type(texSpec) == "userdata" then
        return texSpec
    end
    if type(texSpec) ~= "string" or texSpec == "" then
        return nil
    end

    if texSpec:find("/", 1, true) or texSpec:find("%.png$") or texSpec:find("%.jpg$") then
        if imagePathCache[texSpec] ~= nil then
            return imagePathCache[texSpec] or nil
        end
        if love.filesystem and love.filesystem.getInfo(texSpec, "file") ~= nil then
            local ok, img = pcall(love.graphics.newImage, texSpec)
            if ok and img then
                imagePathCache[texSpec] = img
                return img
            end
        end
        imagePathCache[texSpec] = false
    end

    return Assets.get(texSpec, fallbackW or 128, fallbackH or 128, spriteOpts)
end

local function resolveQuad(quadSpec, drawable)
    if quadSpec == nil or drawable == nil then
        return nil
    end
    if type(quadSpec) == "userdata" then
        return quadSpec
    end
    if type(quadSpec) == "table" then
        local dw, dh = drawable:getDimensions()
        local qx = quadSpec.x or quadSpec[1] or 0
        local qy = quadSpec.y or quadSpec[2] or 0
        local qw = quadSpec.w or quadSpec[3] or dw
        local qh = quadSpec.h or quadSpec[4] or dh
        return love.graphics.newQuad(qx, qy, math.max(1, qw), math.max(1, qh), math.max(1, dw), math.max(1, dh))
    end
    return nil
end

-- ============================================================================
-- Actor Keyframe Normalization & Sampling
-- ============================================================================
local NUMERIC_PROPS = { "x", "y", "rotation", "scaleX", "scaleY", "ox", "oy", "alpha" }

local function normalizeColor(col)
    if type(col) ~= "table" then
        return nil
    end
    return { col[1] or 1, col[2] or 1, col[3] or 1 }
end

local function buildActor(def, index)
    local rawKeyframes = def.keyframes or {}
    local keyframes = {}
    for kIdx, rawKf in ipairs(rawKeyframes) do
        local kf = {
            t = math.max(0, tonumber(rawKf.t) or 0),
            easing = rawKf.easing,
            x = rawKf.x,
            y = rawKf.y,
            rotation = (rawKf.rotation ~= nil) and rawKf.rotation or rawKf.angle,
            scaleX = (rawKf.scaleX ~= nil) and rawKf.scaleX or rawKf.scale,
            scaleY = (rawKf.scaleY ~= nil) and rawKf.scaleY or rawKf.scale,
            ox = rawKf.ox,
            oy = rawKf.oy,
            alpha = rawKf.alpha,
            color = normalizeColor(rawKf.color),
            texture = rawKf.texture,
            quad = rawKf.quad,
            hasQuad = (rawKf.quad ~= nil) or (rawKf.clearQuad == true),
            clearQuad = (rawKf.clearQuad == true),
            flipX = rawKf.flipX,
            flipY = rawKf.flipY,
            visible = rawKf.visible,
            text = rawKf.text,
            crossfade = rawKf.crossfade,
            _order = kIdx
        }
        keyframes[#keyframes + 1] = kf
    end

    table.sort(keyframes, function(a, b)
        if a.t == b.t then
            return a._order < b._order
        end
        return a.t < b.t
    end)

    local initColor = normalizeColor(def.color) or { 1, 1, 1 }
    local initScaleX = (def.scaleX ~= nil) and def.scaleX or (def.scale or 1)
    local initScaleY = (def.scaleY ~= nil) and def.scaleY or (def.scale or 1)

    return {
        id = def.id or ("actor_" .. tostring(index)),
        type = def.type or "sprite",
        zIndex = def.zIndex or 0,
        width = def.width or 128,
        height = def.height or 128,
        originMode = def.originMode or ((def.type == "rect" or def.type == "text") and "topleft" or "center"),
        spriteOpts = def.spriteOpts,
        align = def.align or "center",
        fontSize = def.fontSize or 26,
        font = nil,
        defaultCrossfade = math.max(0, tonumber(def.textureCrossfade) or 0),
        defaults = {
            x = def.x or 0,
            y = def.y or 0,
            rotation = (def.rotation ~= nil) and def.rotation or (def.angle or 0),
            scaleX = initScaleX,
            scaleY = initScaleY,
            ox = def.ox,
            oy = def.oy,
            alpha = (def.alpha ~= nil) and def.alpha or 1,
            color = initColor,
            texture = def.texture,
            quad = def.quad,
            flipX = (def.flipX == true),
            flipY = (def.flipY == true),
            visible = (def.visible ~= false),
            text = def.text or ""
        },
        keyframes = keyframes,
        state = {
            x = def.x or 0,
            y = def.y or 0,
            rotation = 0,
            scaleX = initScaleX,
            scaleY = initScaleY,
            ox = def.ox,
            oy = def.oy,
            alpha = (def.alpha ~= nil) and def.alpha or 1,
            color = { initColor[1], initColor[2], initColor[3] },
            texture = def.texture,
            quad = def.quad,
            prevTexture = nil,
            prevQuad = nil,
            crossfadeProgress = 1,
            flipX = (def.flipX == true),
            flipY = (def.flipY == true),
            visible = (def.visible ~= false),
            text = def.text or ""
        },
        _order = index
    }
end

local function sampleNumericProperty(actor, prop, time)
    local kfs = actor.keyframes
    local prevKf = nil
    local nextKf = nil
    for i = 1, #kfs do
        local kf = kfs[i]
        if kf[prop] ~= nil then
            if kf.t <= time then
                prevKf = kf
            else
                nextKf = kf
                break
            end
        end
    end

    if prevKf and nextKf then
        local span = nextKf.t - prevKf.t
        if span <= 1e-6 then
            return nextKf[prop]
        end
        local u = clamp((time - prevKf.t) / span, 0, 1)
        local easeFn = resolveEasing(nextKf.easing)
        return lerp(prevKf[prop], nextKf[prop], easeFn(u))
    elseif prevKf then
        return prevKf[prop]
    elseif nextKf then
        return nextKf[prop]
    end
    return actor.defaults[prop]
end

local function sampleColorProperty(actor, time)
    local kfs = actor.keyframes
    local prevKf = nil
    local nextKf = nil
    for i = 1, #kfs do
        local kf = kfs[i]
        if kf.color ~= nil then
            if kf.t <= time then
                prevKf = kf
            else
                nextKf = kf
                break
            end
        end
    end

    if prevKf and nextKf then
        local span = nextKf.t - prevKf.t
        if span <= 1e-6 then
            return nextKf.color[1], nextKf.color[2], nextKf.color[3]
        end
        local u = clamp((time - prevKf.t) / span, 0, 1)
        local e = resolveEasing(nextKf.easing)(u)
        return lerp(prevKf.color[1], nextKf.color[1], e),
            lerp(prevKf.color[2], nextKf.color[2], e),
            lerp(prevKf.color[3], nextKf.color[3], e)
    elseif prevKf then
        return prevKf.color[1], prevKf.color[2], prevKf.color[3]
    elseif nextKf then
        return nextKf.color[1], nextKf.color[2], nextKf.color[3]
    end
    local d = actor.defaults.color
    return d[1], d[2], d[3]
end

local function sampleDiscreteProperty(actor, prop, time)
    local kfs = actor.keyframes
    local found = nil
    local prior = nil
    for i = 1, #kfs do
        local kf = kfs[i]
        if kf[prop] ~= nil then
            if kf.t <= time then
                prior = found
                found = kf
            else
                break
            end
        end
    end
    if found then
        return found[prop], found, prior
    end
    return actor.defaults[prop], nil, nil
end

local function sampleQuadProperty(actor, time)
    local kfs = actor.keyframes
    local found = nil
    local prior = nil
    for i = 1, #kfs do
        local kf = kfs[i]
        if kf.hasQuad then
            if kf.t <= time then
                prior = found
                found = kf
            else
                break
            end
        end
    end
    if found then
        return found.clearQuad and nil or found.quad, found, prior
    end
    return actor.defaults.quad, nil, nil
end

local function evaluateActorAt(actor, time)
    local st = actor.state
    for _, prop in ipairs(NUMERIC_PROPS) do
        st[prop] = sampleNumericProperty(actor, prop, time)
    end
    local r, g, b = sampleColorProperty(actor, time)
    st.color[1], st.color[2], st.color[3] = r, g, b

    local tex, texKf, prevTexKf = sampleDiscreteProperty(actor, "texture", time)
    local quad, quadKf, prevQuadKf = sampleQuadProperty(actor, time)
    local flipX = sampleDiscreteProperty(actor, "flipX", time)
    local flipY = sampleDiscreteProperty(actor, "flipY", time)
    local visible = sampleDiscreteProperty(actor, "visible", time)
    local text = sampleDiscreteProperty(actor, "text", time)

    st.texture = tex
    st.quad = quad
    st.flipX = (flipX == true)
    st.flipY = (flipY == true)
    st.visible = (visible ~= false)
    st.text = text or ""

    local activeKf = texKf
    if quadKf and ((not activeKf) or quadKf.t >= activeKf.t) then
        activeKf = quadKf
    end
    local cfDur = (activeKf and activeKf.crossfade) or actor.defaultCrossfade or 0
    if cfDur > 0 and activeKf then
        local elapsedSince = time - activeKf.t
        if elapsedSince >= 0 and elapsedSince < cfDur then
            local prevTex = (prevTexKf and prevTexKf.texture) or actor.defaults.texture
            local prevQuad = (prevQuadKf and (prevQuadKf.clearQuad and nil or prevQuadKf.quad)) or actor.defaults.quad
            if prevTex ~= nil and (prevTex ~= tex or prevQuad ~= quad) then
                st.prevTexture = prevTex
                st.prevQuad = prevQuad
                st.crossfadeProgress = clamp(elapsedSince / cfDur, 0, 1)
            else
                st.prevTexture = nil
                st.prevQuad = nil
                st.crossfadeProgress = 1
            end
        else
            st.prevTexture = nil
            st.prevQuad = nil
            st.crossfadeProgress = 1
        end
    else
        st.prevTexture = nil
        st.prevQuad = nil
        st.crossfadeProgress = 1
    end
end

-- ============================================================================
-- Global Runner Registry (callable from any scene)
-- ============================================================================
local globalRunner = nil
local globalQuery = nil

function Cinematic.registerGlobalRunner(playFn, queryFn)
    globalRunner = playFn
    globalQuery = queryFn
end

function Cinematic.hasGlobalRunner()
    return type(globalRunner) == "function"
end

function Cinematic.isGlobalActive()
    if type(globalQuery) == "function" then
        return globalQuery() == true
    end
    return false
end

function Cinematic.playGlobal(nameOrDef, opts)
    if type(globalRunner) == "function" then
        return globalRunner(nameOrDef, opts)
    end
    local cin = (type(nameOrDef) == "string") and Cinematic.load(nameOrDef, opts) or Cinematic.new(nameOrDef, opts)
    if cin then
        cin:play()
    end
    return cin
end

function Cinematic.resolvePath(nameOrPath)
    local s = tostring(nameOrPath or "")
    if s == "" then
        return nil
    end
    if s:find("/", 1, true) then
        return s:find("%.lua$") and s or (s .. ".lua")
    end
    local base = s:gsub("%.lua$", "")
    return "assets/cinematics/" .. base .. ".lua"
end

function Cinematic.listAvailable(dir)
    local targetDir = (dir or "assets/cinematics"):gsub("/+$", "")
    local out = {}
    if love and love.filesystem and love.filesystem.getDirectoryItems then
        local items = love.filesystem.getDirectoryItems(targetDir)
        table.sort(items)
        for _, filename in ipairs(items) do
            local fullPath = targetDir .. "/" .. filename
            if love.filesystem.getInfo(fullPath, "file") ~= nil then
                local id = filename:match("^(.+)%.lua$")
                if id and id ~= "" then
                    out[#out + 1] = {
                        id = id,
                        filename = filename,
                        path = fullPath
                    }
                end
            end
        end
    end
    return out
end

function Cinematic.load(nameOrPath, opts)
    local path = Cinematic.resolvePath(nameOrPath)
    if not path then
        return nil, "Ruta de cinemática vacía"
    end
    if not (love and love.filesystem and love.filesystem.load) then
        return nil, "love.filesystem no disponible"
    end
    if love.filesystem.getInfo(path, "file") == nil then
        return nil, "No existe el archivo de cinemática: " .. path
    end
    local chunk, loadErr = love.filesystem.load(path)
    if not chunk then
        return nil, "Error cargando cinemática: " .. tostring(loadErr)
    end
    local okRun, defOrFn = pcall(chunk)
    if not okRun then
        return nil, "Error ejecutando cinemática: " .. tostring(defOrFn)
    end
    local def = defOrFn
    if type(defOrFn) == "function" then
        local okCall, built = pcall(defOrFn, opts or {})
        if not okCall then
            return nil, "Error construyendo cinemática: " .. tostring(built)
        end
        def = built
    end
    if type(def) ~= "table" then
        return nil, "La cinemática debe devolver una tabla de definición"
    end
    def._sourcePath = path
    return Cinematic.new(def, opts), nil
end

-- ============================================================================
-- Cinematic Constructor & Playback API
-- ============================================================================
function Cinematic.new(def, opts)
    def = def or {}
    opts = opts or {}

    local actors = {}
    local actorMap = {}
    local maxTime = 0

    for idx, rawActor in ipairs(def.actors or {}) do
        local actor = buildActor(rawActor, idx)
        actors[#actors + 1] = actor
        actorMap[actor.id] = actor
        for _, kf in ipairs(actor.keyframes) do
            if kf.t > maxTime then
                maxTime = kf.t
            end
        end
    end

    table.sort(actors, function(a, b)
        if a.zIndex == b.zIndex then
            return a._order < b._order
        end
        return a.zIndex < b.zIndex
    end)

    local events = {}
    for idx, rawEv in ipairs(def.events or {}) do
        local ev = {}
        for k, v in pairs(rawEv) do
            ev[k] = v
        end
        ev.t = math.max(0, tonumber(ev.t) or 0)
        ev._order = idx
        ev._fired = false
        events[#events + 1] = ev
        if ev.t > maxTime then
            maxTime = ev.t
        end
    end

    table.sort(events, function(a, b)
        if a.t == b.t then
            return a._order < b._order
        end
        return a.t < b.t
    end)

    local duration = tonumber(opts.duration or def.duration) or maxTime
    if duration < 0.05 then
        duration = math.max(0.05, maxTime)
    end

    local skipKeys = {}
    for _, k in ipairs(opts.skipKeys or def.skipKeys or { "return", "escape", "tab" }) do
        skipKeys[k] = true
    end

    local initialFadeAlpha = tonumber(def.initialFadeAlpha) or 0
    local self = setmetatable({
        id = opts.id or def.id or "cinematic",
        title = opts.title or def.title or def.id or "Cinemática",
        sourcePath = def._sourcePath,
        virtualW = opts.virtualW or def.virtualW or 1280,
        virtualH = opts.virtualH or def.virtualH or 720,
        duration = duration,
        time = 0,
        playing = false,
        paused = false,
        finished = false,
        skippable = (opts.skippable ~= nil) and (opts.skippable == true) or (def.skippable ~= false),
        skipKeys = skipKeys,
        blockGameplay = (opts.blockGameplay ~= nil) and (opts.blockGameplay == true) or (def.blockGameplay ~= false),
        hideHand = (opts.hideHand ~= nil) and (opts.hideHand == true) or (def.hideHand ~= false),
        freezeScene = (opts.freezeScene ~= nil) and (opts.freezeScene == true) or (def.freezeScene == true),
        drawUnderlayScene = (opts.drawUnderlayScene ~= nil) and (opts.drawUnderlayScene == true) or (def.drawUnderlayScene ~= false),
        actors = actors,
        actorMap = actorMap,
        events = events,
        ctx = opts.ctx or {},
        onComplete = opts.onComplete or def.onComplete,
        onEvent = opts.onEvent or def.onEvent,
        activeSources = {},
        firedLog = {},
        soundLog = {},
        activeSubtitle = nil,
        initialFadeAlpha = initialFadeAlpha,
        fadeState = {
            alpha = initialFadeAlpha,
            startAlpha = initialFadeAlpha,
            targetAlpha = initialFadeAlpha,
            elapsed = 0,
            duration = 0,
            easing = Easings.inOutQuad,
            color = normalizeColor(def.initialFadeColor) or { 0, 0, 0 }
        },
        fontDebug = love.graphics and love.graphics.newFont and love.graphics.newFont(12) or nil,
        fontDebugSmall = love.graphics and love.graphics.newFont and love.graphics.newFont(11) or nil,
        fontSubSpeaker = love.graphics and love.graphics.newFont and love.graphics.newFont(15) or nil,
        fontSubText = love.graphics and love.graphics.newFont and love.graphics.newFont(17) or nil
    }, Cinematic)

    for _, actor in ipairs(self.actors) do
        if actor.type == "text" and love.graphics and love.graphics.newFont then
            actor.font = love.graphics.newFont(actor.fontSize or 26)
        end
        evaluateActorAt(actor, 0)
    end

    return self
end

function Cinematic:setContext(ctx)
    self.ctx = ctx or {}
    return self
end

function Cinematic:getActor(id)
    return self.actorMap[id]
end

function Cinematic:getActorState(id)
    local actor = self.actorMap[id]
    return actor and actor.state or nil
end

function Cinematic:isPlaying()
    return self.playing == true and (not self.paused) and (not self.finished)
end

function Cinematic:isPaused()
    return self.paused == true
end

function Cinematic:isFinished()
    return self.finished == true
end

function Cinematic:isActive()
    return (self.playing or self.paused) and (not self.finished)
end

function Cinematic:getTime()
    return self.time
end

function Cinematic:getDuration()
    return self.duration
end

function Cinematic:getProgress()
    if self.duration <= 1e-5 then
        return self.finished and 1 or 0
    end
    return clamp(self.time / self.duration, 0, 1)
end

function Cinematic:_stopAllSounds()
    for i = #self.activeSources, 1, -1 do
        local src = self.activeSources[i]
        if src and src.stop then
            pcall(src.stop, src)
        end
        self.activeSources[i] = nil
    end
end

function Cinematic:_dispatchEvent(ev)
    if ev._fired then
        return
    end
    ev._fired = true

    local evType = ev.type or (type(ev.fn) == "function" and "callback") or "event"
    local summary = string.format("%.2fs [%s]", ev.t, tostring(evType))

    if evType == "subtitle" or evType == "dialogue" then
        local speaker = ev.speaker or "Sistema"
        local text = ev.text or ""
        local dur = math.max(0.6, tonumber(ev.duration) or 2.8)
        local accent = normalizeColor(ev.accentColor) or { 0.42, 0.80, 1.0 }
        self.activeSubtitle = {
            speaker = speaker,
            text = text,
            duration = dur,
            elapsed = 0,
            accentColor = accent
        }
        if ev.syncToSubtitles == true and self.ctx and self.ctx.subtitles then
            if ev.immediate == true and self.ctx.subtitles.sayNow then
                self.ctx.subtitles:sayNow(speaker, text, dur, { accentColor = accent })
            elseif self.ctx.subtitles.push then
                self.ctx.subtitles:push(speaker, text, dur, { accentColor = accent })
            end
        end
        summary = summary .. " " .. speaker .. ": " .. text
    elseif evType == "sound" or evType == "sfx" then
        local played, label = playSoundEvent(ev, self.activeSources)
        self.soundLog[#self.soundLog + 1] = {
            t = ev.t,
            label = tostring(label),
            played = played == true
        }
        summary = summary .. " " .. tostring(label)
    elseif evType == "fade" then
        local fs = self.fadeState
        fs.startAlpha = (ev.fromAlpha ~= nil) and clamp(ev.fromAlpha, 0, 1) or fs.alpha
        fs.alpha = fs.startAlpha
        fs.targetAlpha = clamp((ev.toAlpha ~= nil) and ev.toAlpha or 1, 0, 1)
        fs.elapsed = 0
        fs.duration = math.max(0, tonumber(ev.duration) or 0.6)
        fs.easing = resolveEasing(ev.easing or "inOutQuad")
        if ev.color then
            fs.color = normalizeColor(ev.color) or fs.color
        end
        if fs.duration <= 0 then
            fs.alpha = fs.targetAlpha
        end
        summary = summary .. string.format(" -> %.2f (%.2fs)", fs.targetAlpha, fs.duration)
    elseif evType == "entity_state" then
        if self.ctx and self.ctx.entity and self.ctx.entity.setState and ev.state then
            self.ctx.entity:setState(ev.state)
        end
        summary = summary .. " " .. tostring(ev.state)
    elseif evType == "entity_face" then
        if self.ctx and self.ctx.entity and self.ctx.entity.setFace and ev.face then
            self.ctx.entity:setFace(ev.face, ev.duration, ev.priority)
        end
        summary = summary .. " " .. tostring(ev.face)
    elseif evType == "entity_impulse" then
        if self.ctx and self.ctx.entity and self.ctx.entity.impulse then
            self.ctx.entity:impulse(ev.ix or 0, ev.iy or 0)
        end
    end

    if type(ev.fn) == "function" then
        ev.fn(self, self.ctx, ev)
    end
    if type(self.onEvent) == "function" then
        self.onEvent(ev, self)
    end

    self.firedLog[#self.firedLog + 1] = summary
    if #self.firedLog > 8 then
        table.remove(self.firedLog, 1)
    end
end

function Cinematic:play()
    if self.finished then
        return self:restart()
    end
    local wasIdle = (not self.playing) and (not self.paused) and (self.time <= 0)
    self.playing = true
    self.paused = false
    if wasIdle then
        for _, ev in ipairs(self.events) do
            if ev.t <= 0 and not ev._fired then
                self:_dispatchEvent(ev)
            end
        end
    end
    return self
end

function Cinematic:pause()
    if self.playing and not self.finished then
        self.paused = true
        self.playing = false
    end
    return self
end

function Cinematic:resume()
    if self.paused and not self.finished then
        self.paused = false
        self.playing = true
    end
    return self
end

function Cinematic:stop()
    self.playing = false
    self.paused = false
    self.finished = false
    self.time = 0
    self.activeSubtitle = nil
    self:_stopAllSounds()
    self.fadeState.alpha = self.initialFadeAlpha
    self.fadeState.startAlpha = self.initialFadeAlpha
    self.fadeState.targetAlpha = self.initialFadeAlpha
    self.fadeState.elapsed = 0
    self.fadeState.duration = 0
    for _, ev in ipairs(self.events) do
        ev._fired = false
    end
    for _, actor in ipairs(self.actors) do
        evaluateActorAt(actor, 0)
    end
    return self
end

function Cinematic:restart()
    self:stop()
    self.firedLog = {}
    self.soundLog = {}
    return self:play()
end

function Cinematic:seek(targetT)
    local t = clamp(tonumber(targetT) or 0, 0, self.duration)
    self.time = t
    for _, actor in ipairs(self.actors) do
        evaluateActorAt(actor, t)
    end
    return self
end

function Cinematic:_complete(reason)
    if self.finished then
        return
    end
    self.playing = false
    self.paused = false
    self.finished = true
    self.time = self.duration
    for _, actor in ipairs(self.actors) do
        evaluateActorAt(actor, self.duration)
    end
    local cb = self.onComplete
    if type(cb) == "function" then
        cb(reason or "completed", self)
    end
end

function Cinematic:skip()
    if (not self.skippable) or self.finished then
        return false
    end
    self:_stopAllSounds()
    for _, ev in ipairs(self.events) do
        if ev.fireOnSkip == true and not ev._fired then
            self:_dispatchEvent(ev)
        else
            ev._fired = true
        end
    end
    self.fadeState.alpha = 0
    self.activeSubtitle = nil
    self:_complete("skipped")
    return true
end

function Cinematic:keypressed(key)
    if not self:isActive() then
        return false
    end
    if self.skippable and self.skipKeys[key] then
        return self:skip()
    end
    if key == "p" then
        if self.paused then
            self:resume()
        else
            self:pause()
        end
        return true
    end
    return true
end

function Cinematic:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 or (not self.playing) or self.paused or self.finished then
        return
    end

    local nextT = math.min(self.duration, self.time + clamped)
    self.time = nextT

    for _, ev in ipairs(self.events) do
        if (not ev._fired) and ev.t <= nextT then
            self:_dispatchEvent(ev)
        end
    end

    local fs = self.fadeState
    if fs.duration > 0 and fs.elapsed < fs.duration then
        fs.elapsed = math.min(fs.duration, fs.elapsed + clamped)
        local u = clamp(fs.elapsed / fs.duration, 0, 1)
        fs.alpha = lerp(fs.startAlpha, fs.targetAlpha, fs.easing(u))
    end

    if self.activeSubtitle then
        self.activeSubtitle.elapsed = self.activeSubtitle.elapsed + clamped
        if self.activeSubtitle.elapsed >= self.activeSubtitle.duration then
            self.activeSubtitle = nil
        end
    end

    for _, actor in ipairs(self.actors) do
        evaluateActorAt(actor, nextT)
    end

    if nextT >= self.duration then
        self:_complete("completed")
    end
end

-- ============================================================================
-- Rendering & Debug Timeline Overlay
-- ============================================================================
local function drawSpriteDrawable(actor, texSpec, quadSpec, alphaMul)
    local st = actor.state
    local drawable = resolveDrawable(texSpec, actor.width, actor.height, actor.spriteOpts)
    if not drawable then
        return
    end

    local dw, dh = drawable:getDimensions()
    local quad = resolveQuad(quadSpec, drawable)
    local srcW, srcH = dw, dh
    if quad then
        local _, _, qw, qh = quad:getViewport()
        srcW, srcH = qw, qh
    end

    local ox = st.ox
    local oy = st.oy
    if ox == nil then
        ox = (actor.originMode == "center") and (srcW * 0.5) or 0
    end
    if oy == nil then
        oy = (actor.originMode == "center") and (srcH * 0.5) or 0
    end

    local baseScaleX = (actor.width and srcW > 0) and (actor.width / srcW) or 1
    local baseScaleY = (actor.height and srcH > 0) and (actor.height / srcH) or 1
    local sx = baseScaleX * st.scaleX * (st.flipX and -1 or 1)
    local sy = baseScaleY * st.scaleY * (st.flipY and -1 or 1)

    local finalAlpha = clamp(st.alpha * (alphaMul or 1), 0, 1)
    if finalAlpha <= 0.002 then
        return
    end

    love.graphics.setColor(st.color[1], st.color[2], st.color[3], finalAlpha)
    if quad then
        love.graphics.draw(drawable, quad, st.x, st.y, st.rotation, sx, sy, ox, oy)
    else
        love.graphics.draw(drawable, st.x, st.y, st.rotation, sx, sy, ox, oy)
    end
end

function Cinematic:_drawActor(actor)
    local st = actor.state
    if (not st.visible) or (st.alpha <= 0.002) then
        return
    end

    if actor.type == "rect" then
        local w = actor.width
        local h = actor.height
        local ox = (st.ox ~= nil) and st.ox or ((actor.originMode == "center") and (w * 0.5) or 0)
        local oy = (st.oy ~= nil) and st.oy or ((actor.originMode == "center") and (h * 0.5) or 0)
        love.graphics.push()
        love.graphics.translate(st.x, st.y)
        love.graphics.rotate(st.rotation)
        love.graphics.scale(st.scaleX * (st.flipX and -1 or 1), st.scaleY * (st.flipY and -1 or 1))
        love.graphics.setColor(st.color[1], st.color[2], st.color[3], clamp(st.alpha, 0, 1))
        love.graphics.rectangle("fill", -ox, -oy, w, h)
        love.graphics.pop()
    elseif actor.type == "text" then
        local w = actor.width or 760
        local ox = (st.ox ~= nil) and st.ox or ((actor.originMode == "center") and (w * 0.5) or 0)
        local oy = (st.oy ~= nil) and st.oy or 0
        love.graphics.push()
        love.graphics.translate(st.x, st.y)
        love.graphics.rotate(st.rotation)
        love.graphics.scale(st.scaleX, st.scaleY)
        if actor.font then
            love.graphics.setFont(actor.font)
        end
        love.graphics.setColor(0.03, 0.05, 0.08, 0.65 * clamp(st.alpha, 0, 1))
        love.graphics.printf(st.text, -ox + 2, -oy + 2, w, actor.align)
        love.graphics.setColor(st.color[1], st.color[2], st.color[3], clamp(st.alpha, 0, 1))
        love.graphics.printf(st.text, -ox, -oy, w, actor.align)
        love.graphics.pop()
    else
        if st.prevTexture and st.crossfadeProgress < 1 then
            drawSpriteDrawable(actor, st.prevTexture, st.prevQuad, 1.0 - st.crossfadeProgress)
            drawSpriteDrawable(actor, st.texture, st.quad, st.crossfadeProgress)
        else
            drawSpriteDrawable(actor, st.texture, st.quad, 1.0)
        end
    end
end

function Cinematic:_drawActiveSubtitle(vw, vh)
    local sub = self.activeSubtitle
    if not sub then
        return
    end
    local fade = 0.24
    local alpha = 1.0
    if sub.elapsed < fade then
        alpha = clamp(sub.elapsed / fade, 0, 1)
    elseif sub.duration - sub.elapsed < fade then
        alpha = clamp((sub.duration - sub.elapsed) / fade, 0, 1)
    end
    if alpha <= 0.01 then
        return
    end

    local boxW = 780
    local boxH = 74
    local bx = (vw - boxW) * 0.5
    local by = vh - boxH - 82
    local accent = sub.accentColor

    love.graphics.setColor(0.05, 0.07, 0.11, 0.88 * alpha)
    love.graphics.rectangle("fill", bx, by, boxW, boxH, 12, 12)
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.78 * alpha)
    love.graphics.setLineWidth(1.8)
    love.graphics.rectangle("line", bx, by, boxW, boxH, 12, 12)
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.92 * alpha)
    love.graphics.rectangle("fill", bx + 10, by + 12, 4, boxH - 24, 2, 2)

    if self.fontSubSpeaker then
        love.graphics.setFont(self.fontSubSpeaker)
    end
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.98 * alpha)
    love.graphics.print(sub.speaker, bx + 24, by + 11)

    if self.fontSubText then
        love.graphics.setFont(self.fontSubText)
    end
    love.graphics.setColor(0.95, 0.97, 1.0, 0.96 * alpha)
    love.graphics.printf(sub.text, bx + 24, by + 35, boxW - 44, "left")
end

function Cinematic:drawDebug(vw, vh)
    local w = vw or self.virtualW
    local panelX = 20
    local panelY = 16
    local panelW = w - 40
    local maxActorRows = math.min(#self.actors, 6)
    local panelH = 88 + maxActorRows * 20

    love.graphics.setColor(0.04, 0.06, 0.10, 0.88)
    love.graphics.rectangle("fill", panelX, panelY, panelW, panelH, 10, 10)
    love.graphics.setColor(0.38, 0.84, 1.0, 0.78)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", panelX, panelY, panelW, panelH, 10, 10)

    local stateLabel = self.finished and "FINISHED" or (self.paused and "PAUSED" or (self.playing and "PLAYING" or "STOPPED"))
    local progPct = math.floor(self:getProgress() * 100 + 0.5)
    local lastEv = self.firedLog[#self.firedLog] or "ninguno"

    if self.fontDebug then
        love.graphics.setFont(self.fontDebug)
    end
    love.graphics.setColor(0.45, 0.88, 1.0, 0.98)
    love.graphics.print(string.format("CINEMATIC DEBUG | %s [%s] | t=%.2fs / %.2fs (%d%%) | Actores=%d Eventos=%d | [P] Pausa [Enter/Esc] Saltar",
        tostring(self.id), stateLabel, self.time, self.duration, progPct, #self.actors, #self.events),
        panelX + 12, panelY + 8)

    if self.fontDebugSmall then
        love.graphics.setFont(self.fontDebugSmall)
    end
    love.graphics.setColor(0.96, 0.84, 0.44, 0.94)
    love.graphics.print("Último evento: " .. lastEv, panelX + 12, panelY + 26)

    local barX = panelX + 178
    local barY = panelY + 48
    local barW = panelW - 196
    local barH = 14

    love.graphics.setColor(0.12, 0.16, 0.24, 0.95)
    love.graphics.rectangle("fill", barX, barY, barW, barH, 4, 4)
    love.graphics.setColor(0.36, 0.92, 0.78, 0.82)
    love.graphics.rectangle("fill", barX, barY, barW * self:getProgress(), barH, 4, 4)
    love.graphics.setColor(0.45, 0.72, 0.96, 0.65)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", barX, barY, barW, barH, 4, 4)

    love.graphics.setColor(0.84, 0.92, 1.0, 0.92)
    love.graphics.print("Línea de tiempo", panelX + 12, barY + 1)

    for _, ev in ipairs(self.events) do
        local ex = barX + clamp(ev.t / math.max(0.05, self.duration), 0, 1) * barW
        love.graphics.setColor(ev._fired and { 0.36, 0.96, 0.76, 0.95 } or { 1.0, 0.80, 0.34, 0.95 })
        love.graphics.polygon("fill", ex, barY - 3, ex + 4, barY + barH * 0.5, ex, barY + barH + 3, ex - 4, barY + barH * 0.5)
    end

    for i = 1, maxActorRows do
        local actor = self.actors[i]
        local ry = panelY + 72 + (i - 1) * 20
        local st = actor.state
        love.graphics.setColor(0.86, 0.92, 0.98, 0.92)
        love.graphics.print(string.format("%s (a=%.2f)", actor.id, st.alpha), panelX + 12, ry)

        love.graphics.setColor(0.24, 0.34, 0.48, 0.75)
        love.graphics.setLineWidth(1.5)
        love.graphics.line(barX, ry + 7, barX + barW, ry + 7)

        for _, kf in ipairs(actor.keyframes) do
            local kx = barX + clamp(kf.t / math.max(0.05, self.duration), 0, 1) * barW
            love.graphics.setColor((kf.t <= self.time) and { 0.42, 0.86, 1.0, 0.98 } or { 0.72, 0.80, 0.90, 0.85 })
            love.graphics.circle("fill", kx, ry + 7, 3.8)
        end
    end

    local playheadX = barX + self:getProgress() * barW
    love.graphics.setColor(1.0, 0.42, 0.46, 0.95)
    love.graphics.setLineWidth(1.8)
    love.graphics.line(playheadX, barY - 4, playheadX, panelY + panelH - 8)

    for _, actor in ipairs(self.actors) do
        local st = actor.state
        if st.visible and st.alpha > 0.05 and actor.type == "sprite" then
            love.graphics.setColor(1.0, 0.82, 0.34, 0.85)
            love.graphics.setLineWidth(1.2)
            love.graphics.line(st.x - 8, st.y, st.x + 8, st.y)
            love.graphics.line(st.x, st.y - 8, st.x, st.y + 8)
            love.graphics.print(string.format("%s (%d,%d r=%.2f)", actor.id, math.floor(st.x), math.floor(st.y), st.rotation),
                st.x + 10, st.y - 12)
        end
    end
end

function Cinematic:draw(virtualW, virtualH, debugMode)
    local vw = virtualW or self.virtualW or 1280
    local vh = virtualH or self.virtualH or 720

    love.graphics.push("all")
    for _, actor in ipairs(self.actors) do
        self:_drawActor(actor)
    end

    if self.fadeState.alpha > 0.002 then
        local c = self.fadeState.color
        love.graphics.setColor(c[1], c[2], c[3], clamp(self.fadeState.alpha, 0, 1))
        love.graphics.rectangle("fill", 0, 0, vw, vh)
    end

    self:_drawActiveSubtitle(vw, vh)

    if self.skippable and self:isActive() and self.fontDebugSmall then
        love.graphics.setFont(self.fontDebugSmall)
        love.graphics.setColor(0.84, 0.90, 0.98, 0.72)
        love.graphics.printf("[Enter / Esc] Saltar cinemática  |  [F1] Debug", 0, vh - 26, vw - 22, "right")
    end

    if debugMode then
        self:drawDebug(vw, vh)
    end
    love.graphics.pop()
end

return Cinematic
