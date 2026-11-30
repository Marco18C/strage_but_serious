local PaperTag = require("src.motor.paper_tag")
local Assets = require("src.assets")
local MenuSetup = require("src.menu_setup")

local MainMenu = {}
MainMenu.__index = MainMenu

-- Cache de shaders compartidos (compilados una sola vez sin fugas al reiniciar)
local cachedBlurTintShader = nil
local cachedBlurTintAttempted = false
local cachedPostOverlayShader = nil
local cachedPostOverlayAttempted = false

-- Blur gaussiano separable (9 taps) ponderado por alfa + tinte atmosferico opcional.
-- Al ponderar RGB por alfa evita halos oscuros alrededor de contornos transparentes.
local BLUR_TINT_SHADER_CODE = [[
extern vec2 uDirection;
extern vec2 uTexelSize;
extern float uRadius;
extern vec3 uTintColor;
extern float uTintStrength;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screenCoords) {
    float weights[5];
    weights[0] = 0.227027;
    weights[1] = 0.1945946;
    weights[2] = 0.1216216;
    weights[3] = 0.054054;
    weights[4] = 0.016216;

    vec4 center = Texel(tex, uv);
    vec3 sumRgb = center.rgb * center.a * weights[0];
    float sumA = center.a * weights[0];

    if (uRadius > 0.001) {
        vec2 stepUv = uDirection * uTexelSize * uRadius;
        for (int i = 1; i < 5; i++) {
            float fi = float(i);
            vec2 off = stepUv * fi;
            vec4 sPos = Texel(tex, clamp(uv + off, vec2(0.0), vec2(1.0)));
            vec4 sNeg = Texel(tex, clamp(uv - off, vec2(0.0), vec2(1.0)));
            float w = weights[i];
            sumRgb += (sPos.rgb * sPos.a + sNeg.rgb * sNeg.a) * w;
            sumA += (sPos.a + sNeg.a) * w;
        }
    }

    vec3 outRgb = (sumA > 0.0001) ? (sumRgb / sumA) : vec3(0.0);
    if (uTintStrength > 0.0001) {
        outRgb = mix(outRgb, uTintColor, clamp(uTintStrength, 0.0, 1.0));
    }
    return vec4(outRgb, clamp(sumA, 0.0, 1.0)) * color;
}
]]

-- Shader ligero de post-capa: oclusion perimetral (vineta), grano de pelicula y fibras sutiles.
local POST_OVERLAY_SHADER_CODE = [[
extern vec2 uResolution;
extern float uTime;
extern vec3 uVignetteColor;
extern float uVignetteStrength;
extern float uInnerRadius;
extern float uOuterRadius;
extern float uGrainIntensity;
extern float uFiberStrength;

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screenCoords) {
    vec2 p = (uv - vec2(0.5)) * vec2(1.08, 1.0);
    float dist = length(p) * 1.41421356;
    float vig = smoothstep(uInnerRadius, uOuterRadius, dist);
    float vigAlpha = clamp(vig * vig * uVignetteStrength, 0.0, 0.92);

    vec2 px = uv * uResolution;
    float tStep = floor(uTime);
    float n = hash12(floor(px * 0.75) + vec2(tStep * 17.3, tStep * 9.7)) - 0.5;

    float fiberH = sin(px.y * 0.55 + sin(px.x * 0.035) * 2.4) * 0.5 + 0.5;
    float fiberV = sin(px.x * 0.42 + cos(px.y * 0.028) * 2.1) * 0.5 + 0.5;
    float fiber = ((fiberH * fiberV) - 0.25) * uFiberStrength;

    float grainVal = n * uGrainIntensity + fiber;
    vec3 grainCol = (grainVal >= 0.0) ? vec3(0.42, 0.34, 0.36) : vec3(0.03, 0.02, 0.025);
    float grainAlpha = abs(grainVal);

    float outAlpha = clamp(vigAlpha + grainAlpha * (1.0 - vigAlpha * 0.5), 0.0, 0.95);
    vec3 outRgb = mix(grainCol, uVignetteColor, clamp(vigAlpha / max(0.001, outAlpha), 0.0, 1.0));
    return vec4(outRgb, outAlpha) * color;
}
]]

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function randRange(lo, hi)
    return lo + math.random() * (hi - lo)
end

local function getBlurTintShader()
    if cachedBlurTintAttempted then
        return cachedBlurTintShader
    end
    cachedBlurTintAttempted = true
    if love and love.graphics and love.graphics.newShader then
        local ok, sh = pcall(love.graphics.newShader, BLUR_TINT_SHADER_CODE)
        if ok and sh then
            cachedBlurTintShader = sh
        end
    end
    return cachedBlurTintShader
end

local function getPostOverlayShader()
    if cachedPostOverlayAttempted then
        return cachedPostOverlayShader
    end
    cachedPostOverlayAttempted = true
    if love and love.graphics and love.graphics.newShader then
        local ok, sh = pcall(love.graphics.newShader, POST_OVERLAY_SHADER_CODE)
        if ok and sh then
            cachedPostOverlayShader = sh
        end
    end
    return cachedPostOverlayShader
end

local function safeRelease(obj)
    if obj and obj.release then
        pcall(obj.release, obj)
    end
end

local function tryLoadImageFromPaths(paths, fallbackKey)
    if type(paths) == "table" then
        for _, path in ipairs(paths) do
            if type(path) == "string" and love.filesystem.getInfo(path, "file") ~= nil then
                local ok, img = pcall(love.graphics.newImage, path)
                if ok and img then
                    return img
                end
            end
        end
    end
    if fallbackKey and Assets.hasTexture(fallbackKey) then
        local img = Assets.get(fallbackKey)
        if img then
            return img
        end
    end
    return nil
end

-- Placeholders limpios coherentes con el estilo organico/espirales en carbon y rojizo apagado
local function createParallaxPlaceholder(layerCfg, vw, vh)
    local canvas = love.graphics.newCanvas(vw, vh)
    local prevCanvas = love.graphics.getCanvas()
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local prevBlendMode, prevAlphaMode = love.graphics.getBlendMode()
    local sx, sy, sw, sh = love.graphics.getScissor()

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setBlendMode("alpha")

    local ph = layerCfg.placeholder or {}
    if layerCfg.id == "far" then
        local top = ph.baseTop or { 0.09, 0.07, 0.08, 1.0 }
        local bot = ph.baseBottom or { 0.16, 0.12, 0.13, 1.0 }
        local steps = 28
        for i = 0, steps - 1 do
            local t = i / (steps - 1)
            love.graphics.setColor(
                top[1] + (bot[1] - top[1]) * t,
                top[2] + (bot[2] - top[2]) * t,
                top[3] + (bot[3] - top[3]) * t,
                1.0
            )
            love.graphics.rectangle("fill", 0, (vh / steps) * i, vw, (vh / steps) + 2)
        end

        local spCol = ph.spiralColor or { 0.24, 0.17, 0.19, 0.42 }
        local crimCol = ph.crimsonColor or { 0.34, 0.13, 0.17, 0.34 }
        local inkCol = ph.inkColor or { 0.05, 0.04, 0.045, 0.60 }

        love.graphics.setLineWidth(3)
        for r = 64, 420, 26 do
            love.graphics.setColor(spCol[1], spCol[2], spCol[3], spCol[4] * (1.0 - r / 520))
            love.graphics.circle("line", vw * 0.27, vh * 0.45, r)
        end
        love.graphics.setColor(crimCol[1], crimCol[2], crimCol[3], crimCol[4])
        love.graphics.circle("fill", vw * 0.27, vh * 0.45, 92)
        love.graphics.setColor(inkCol[1], inkCol[2], inkCol[3], inkCol[4])
        love.graphics.setLineWidth(4)
        love.graphics.ellipse("line", vw * 0.27, vh * 0.45, 76, 44)
        love.graphics.circle("fill", vw * 0.27, vh * 0.45, 22)
    elseif layerCfg.id == "mid" then
        local tCol = ph.tendrilColor or { 0.20, 0.14, 0.16, 0.56 }
        local cCol = ph.crimsonAccent or { 0.36, 0.14, 0.19, 0.42 }
        local iCol = ph.inkStroke or { 0.06, 0.04, 0.05, 0.72 }

        love.graphics.setColor(tCol[1], tCol[2], tCol[3], tCol[4])
        love.graphics.ellipse("fill", vw * 0.78, vh * 0.74, 320, 165)
        love.graphics.setColor(cCol[1], cCol[2], cCol[3], cCol[4])
        love.graphics.setLineWidth(4)
        for r = 24, 110, 22 do
            love.graphics.circle("line", vw * 0.88, vh * 0.56, r)
            love.graphics.circle("line", vw * 0.56, vh * 0.84, r * 0.8)
        end
        love.graphics.setColor(iCol[1], iCol[2], iCol[3], iCol[4])
        love.graphics.setLineWidth(3)
        love.graphics.ellipse("line", vw * 0.78, vh * 0.74, 320, 165)
    else
        local fillCol = ph.ridgeFill or { 0.12, 0.09, 0.095, 0.96 }
        local strokeCol = ph.ridgeStroke or { 0.04, 0.03, 0.035, 0.92 }
        local stemCol = ph.stemColor or { 0.11, 0.19, 0.12, 0.92 }
        local roseCol = ph.roseColor or { 0.34, 0.11, 0.16, 0.94 }

        -- Loma inferior texturizada
        love.graphics.setColor(fillCol[1], fillCol[2], fillCol[3], fillCol[4])
        love.graphics.ellipse("fill", vw * 0.48, vh * 1.06, vw * 0.54, vh * 0.38)
        love.graphics.setColor(strokeCol[1], strokeCol[2], strokeCol[3], strokeCol[4])
        love.graphics.setLineWidth(4)
        love.graphics.ellipse("line", vw * 0.48, vh * 1.06, vw * 0.54, vh * 0.38)

        -- Tallo y flor derecha
        love.graphics.setColor(stemCol[1], stemCol[2], stemCol[3], stemCol[4])
        love.graphics.rectangle("fill", vw * 0.77, vh * 0.36, 14, vh * 0.54)
        love.graphics.setColor(roseCol[1], roseCol[2], roseCol[3], roseCol[4])
        love.graphics.circle("fill", vw * 0.775, vh * 0.28, 74)
        love.graphics.setColor(strokeCol[1], strokeCol[2], strokeCol[3], 0.85)
        love.graphics.setLineWidth(3)
        love.graphics.circle("line", vw * 0.775, vh * 0.28, 74)
    end

    love.graphics.setCanvas(prevCanvas)
    love.graphics.pop()

    if sx ~= nil then
        love.graphics.setScissor(sx, sy, sw, sh)
    else
        love.graphics.setScissor()
    end
    love.graphics.setBlendMode(prevBlendMode, prevAlphaMode)
    love.graphics.setColor(prevR, prevG, prevB, prevA)

    return canvas
end

local function createTitlePlaceholder(titleCfg, fontTitle, fontSub)
    local w = math.max(120, math.floor((titleCfg.width or 620) + 0.5))
    local h = math.max(64, math.floor((titleCfg.height or 132) + 0.5))
    local canvas = love.graphics.newCanvas(w, h)

    local prevCanvas = love.graphics.getCanvas()
    local prevFont = love.graphics.getFont()
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local prevBlendMode, prevAlphaMode = love.graphics.getBlendMode()
    local sx, sy, sw, sh = love.graphics.getScissor()

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setBlendMode("alpha")

    local cols = titleCfg.colors or {}
    local bg = cols.bg or { 0.06, 0.045, 0.052, 0.86 }
    local border = cols.border or { 0.26, 0.19, 0.21, 0.82 }
    local accent = cols.accent or { 0.38, 0.16, 0.20, 0.84 }
    local titleCol = cols.titleText or { 0.10, 0.075, 0.085, 0.98 }
    local outlineCol = cols.titleOutline or { 0.36, 0.27, 0.29, 0.82 }
    local subCol = cols.subtitleText or { 0.62, 0.54, 0.57, 0.85 }

    love.graphics.setColor(bg[1], bg[2], bg[3], bg[4])
    love.graphics.rectangle("fill", 4, 4, w - 8, h - 8, 12, 12)

    love.graphics.setColor(border[1], border[2], border[3], border[4])
    love.graphics.setLineWidth(2.5)
    love.graphics.rectangle("line", 4, 4, w - 8, h - 8, 12, 12)

    love.graphics.setColor(accent[1], accent[2], accent[3], accent[4])
    love.graphics.rectangle("fill", 16, 20, 4, h - 40, 2, 2)
    love.graphics.rectangle("fill", w - 20, 20, 4, h - 40, 2, 2)

    local label = tostring(titleCfg.text or "VALERIA")
    local sub = tostring(titleCfg.subtitle or "")
    local textY = (sub ~= "") and 20 or math.floor((h - fontTitle:getHeight()) * 0.5)

    love.graphics.setFont(fontTitle)
    love.graphics.setColor(outlineCol[1], outlineCol[2], outlineCol[3], outlineCol[4])
    for _, off in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 } }) do
        love.graphics.printf(label, 28 + off[1], textY + off[2], w - 56, "center")
    end
    love.graphics.setColor(titleCol[1], titleCol[2], titleCol[3], titleCol[4])
    love.graphics.printf(label, 28, textY, w - 56, "center")

    if sub ~= "" then
        love.graphics.setFont(fontSub)
        love.graphics.setColor(subCol[1], subCol[2], subCol[3], subCol[4])
        love.graphics.printf(sub, 28, h - 38, w - 56, "center")
    end

    love.graphics.setCanvas(prevCanvas)
    love.graphics.pop()

    if sx ~= nil then
        love.graphics.setScissor(sx, sy, sw, sh)
    else
        love.graphics.setScissor()
    end
    love.graphics.setFont(prevFont)
    love.graphics.setBlendMode(prevBlendMode, prevAlphaMode)
    love.graphics.setColor(prevR, prevG, prevB, prevA)

    return canvas
end

-- Pre-procesa una capa de paralax en un Canvas reutilizable aplicando blur separable (H+V)
-- y filtro/tinte suave hacia el color de ceniza sin coste por fotograma.
local function buildFilteredParallaxCanvas(sourceDrawable, layerCfg)
    if not sourceDrawable then
        return nil
    end

    local blurOn = (layerCfg.blurEnabled == true) and ((layerCfg.blurRadius or 0) > 0.01)
    local tintStrength = clamp(layerCfg.tintStrength or 0, 0, 1)
    if (not blurOn) and tintStrength <= 0.001 then
        return nil
    end

    local shader = getBlurTintShader()
    if not shader then
        return nil
    end

    local sw, sh = sourceDrawable:getDimensions()
    local cw = math.max(16, math.min(1920, math.floor(sw)))
    local ch = math.max(16, math.min(1080, math.floor(sh)))

    local canvasA = love.graphics.newCanvas(cw, ch)
    local canvasB = love.graphics.newCanvas(cw, ch)
    if canvasA.setFilter then canvasA:setFilter("linear", "linear") end
    if canvasB.setFilter then canvasB:setFilter("linear", "linear") end

    local prevCanvas = love.graphics.getCanvas()
    local prevShader = love.graphics.getShader()
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local prevBlendMode, prevAlphaMode = love.graphics.getBlendMode()
    local scx, scy, scw, sch = love.graphics.getScissor()

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setBlendMode("alpha")

    -- Copia inicial al tamano del Canvas A
    love.graphics.setCanvas(canvasA)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(sourceDrawable, 0, 0, 0, cw / math.max(1, sw), ch / math.max(1, sh))

    local tintCol = layerCfg.tintColor or { 0.22, 0.156, 0.172 }
    local radius = blurOn and (layerCfg.blurRadius or 2.0) or 0.0
    local passes = blurOn and math.max(1, math.floor(layerCfg.blurPasses or 1)) or 1

    local texelW = 1.0 / cw
    local texelH = 1.0 / ch
    local src = canvasA
    local dst = canvasB

    for pass = 1, passes do
        local passRadius = radius * (1.0 - (pass - 1) * 0.18)
        local isFinalPass = (pass == passes)

        -- Pasada horizontal
        love.graphics.setCanvas(dst)
        love.graphics.clear(0, 0, 0, 0)
        love.graphics.setShader(shader)
        shader:send("uDirection", { 1, 0 })
        shader:send("uTexelSize", { texelW, texelH })
        shader:send("uRadius", passRadius)
        shader:send("uTintColor", { tintCol[1] or 0.22, tintCol[2] or 0.156, tintCol[3] or 0.172 })
        shader:send("uTintStrength", 0.0)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(src, 0, 0)

        -- Pasada vertical (+ tinte suave solo en la ultima pasada)
        love.graphics.setCanvas(src)
        love.graphics.clear(0, 0, 0, 0)
        shader:send("uDirection", { 0, 1 })
        shader:send("uTexelSize", { texelW, texelH })
        shader:send("uRadius", passRadius)
        shader:send("uTintStrength", isFinalPass and tintStrength or 0.0)
        love.graphics.draw(dst, 0, 0)
    end

    love.graphics.setShader(prevShader)
    love.graphics.setCanvas(prevCanvas)
    love.graphics.pop()

    if scx ~= nil then
        love.graphics.setScissor(scx, scy, scw, sch)
    else
        love.graphics.setScissor()
    end
    love.graphics.setBlendMode(prevBlendMode, prevAlphaMode)
    love.graphics.setColor(prevR, prevG, prevB, prevA)

    -- Liberar el buffer ping-pong temporal para no retener VRAM innecesaria
    safeRelease(canvasB)
    return canvasA
end

local function makeAshPolygon(size)
    local verts = {}
    local sides = (math.random() < 0.5) and 4 or 5
    for i = 1, sides do
        local ang = ((i - 1) / sides) * math.pi * 2 + randRange(-0.26, 0.26)
        local rad = size * randRange(0.55, 1.15)
        verts[#verts + 1] = math.cos(ang) * rad
        verts[#verts + 1] = math.sin(ang) * rad * randRange(0.55, 0.95)
    end
    return verts
end

function MainMenu.new(opts)
    opts = opts or {}
    local setup = opts.setup or MenuSetup
    local cfg = setup.mainMenu or MenuSetup.mainMenu
    local vw = opts.virtualW or setup.virtualW or 1280
    local vh = opts.virtualH or setup.virtualH or 720

    local self = setmetatable({
        setup = setup,
        cfg = cfg,
        virtualW = vw,
        virtualH = vh,
        onPlayTriggered = opts.onPlayTriggered,
        fontTitle = love.graphics.newFont(44),
        fontSubtitle = love.graphics.newFont(16),
        fontHint = love.graphics.newFont(14),
        fontTagLabel = love.graphics.newFont(15),
        elapsed = 0,
        normMouseX = 0,
        normMouseY = 0,
        windX = 0,
        windY = 0,
        parallaxState = {},
        parallaxTextures = {},
        ownedCanvases = {},
        titleDrawable = nil,
        playTexture = nil,
        playTag = nil,
        playTagBaseAnchorX = (cfg.playTag and cfg.playTag.anchorX) or (vw * 0.5),
        playTagBaseAnchorY = (cfg.playTag and cfg.playTag.anchorY) or 308,
        ashBack = {},
        ashFront = {},
        dustMotes = {},
        whitePixel = nil,
        playTriggered = false,
        openTimer = 0,
        completed = false
    }, MainMenu)

    self:initWhitePixel()
    self:loadVisualAssets()
    self:initAtmosphereParticles()
    self:buildPlayTag()
    return self
end

function MainMenu:initWhitePixel()
    local c = love.graphics.newCanvas(2, 2)
    local prevCanvas = love.graphics.getCanvas()
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local sx, sy, sw, sh = love.graphics.getScissor()

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setCanvas(c)
    love.graphics.clear(1, 1, 1, 1)
    love.graphics.setCanvas(prevCanvas)
    love.graphics.pop()

    if sx ~= nil then
        love.graphics.setScissor(sx, sy, sw, sh)
    else
        love.graphics.setScissor()
    end
    love.graphics.setColor(prevR, prevG, prevB, prevA)

    self.whitePixel = c
    self.ownedCanvases[#self.ownedCanvases + 1] = c
end

function MainMenu:releaseOwnedCanvases()
    for i = #self.ownedCanvases, 1, -1 do
        safeRelease(self.ownedCanvases[i])
        self.ownedCanvases[i] = nil
    end
    self.whitePixel = nil
end

function MainMenu:releaseResources()
    if self.playTag then
        self.playTag:releaseResources()
        self.playTag = nil
    end
    self:releaseOwnedCanvases()
    self.parallaxTextures = {}
    self.titleDrawable = nil
    return self
end

function MainMenu:loadVisualAssets()
    local cfg = self.cfg
    self.parallaxTextures = {}
    self.parallaxState = {}

    for i, layer in ipairs(cfg.parallaxLayers or {}) do
        local img = tryLoadImageFromPaths(layer.paths, layer.key)
        local isPlaceholder = false
        if not img then
            img = createParallaxPlaceholder(layer, self.virtualW, self.virtualH)
            isPlaceholder = true
            self.ownedCanvases[#self.ownedCanvases + 1] = img
        end

        local filtered = buildFilteredParallaxCanvas(img, layer)
        local finalDrawable = img
        local hasFilter = false
        if filtered then
            self.ownedCanvases[#self.ownedCanvases + 1] = filtered
            finalDrawable = filtered
            hasFilter = true
        end

        self.parallaxTextures[i] = {
            cfg = layer,
            sourceDrawable = img,
            drawable = finalDrawable,
            isPlaceholder = isPlaceholder,
            hasFilter = hasFilter
        }
        self.parallaxState[i] = { x = 0, y = 0 }
    end

    local tCfg = cfg.title or {}
    local titleImg = tryLoadImageFromPaths(tCfg.paths, tCfg.textureKey)
    if titleImg then
        self.titleDrawable = titleImg
    else
        local titleCanvas = createTitlePlaceholder(tCfg, self.fontTitle, self.fontSubtitle)
        self.ownedCanvases[#self.ownedCanvases + 1] = titleCanvas
        self.titleDrawable = titleCanvas
    end

    local pCfg = cfg.playTag or {}
    self.playTexture = tryLoadImageFromPaths(pCfg.paths, pCfg.textureKey)
end

function MainMenu:_createAshParticle(ashCfg, isFront, randomY)
    local vw, vh = self.virtualW, self.virtualH
    local base = ashCfg.baseColor or self.cfg.ashColor or { 0.22, 0.156, 0.172 }
    local var = ashCfg.toneVariance or 0.045
    local shift = randRange(-var, var)
    local warmShift = randRange(-var * 0.45, var * 0.55)

    local size = randRange(ashCfg.sizeMin or 2.4, ashCfg.sizeMax or 6.8)
    if isFront then
        size = size * (ashCfg.frontSizeScale or 1.18)
    end

    local alphaMin = isFront and (ashCfg.frontAlphaMin or 0.22) or (ashCfg.backAlphaMin or 0.30)
    local alphaMax = isFront and (ashCfg.frontAlphaMax or 0.46) or (ashCfg.backAlphaMax or 0.66)

    return {
        x = randRange(-60, vw + 60),
        y = randomY and randRange(-40, vh + 40) or randRange(-70, -12),
        fallSpeed = randRange(ashCfg.fallSpeedMin or 24, ashCfg.fallSpeedMax or 68) * (isFront and 1.18 or 0.92),
        swayAmp = randRange(ashCfg.swayAmpMin or 10, ashCfg.swayAmpMax or 30),
        swayFreq = randRange(ashCfg.swayFreqMin or 0.75, ashCfg.swayFreqMax or 1.95),
        swayPhase = randRange(0, math.pi * 2),
        angle = randRange(0, math.pi * 2),
        rotSpeed = randRange(ashCfg.rotSpeedMin or -1.35, ashCfg.rotSpeedMax or 1.35),
        tumblePhase = randRange(0, math.pi * 2),
        tumbleSpeed = randRange(ashCfg.tumbleSpeedMin or 0.8, ashCfg.tumbleSpeedMax or 2.2),
        depthWeight = isFront and randRange(1.05, 1.35) or randRange(0.55, 0.95),
        r = clamp(base[1] + shift + warmShift, 0.06, 0.44),
        g = clamp(base[2] + shift, 0.05, 0.34),
        b = clamp(base[3] + shift + warmShift * 0.3, 0.05, 0.36),
        alpha = randRange(alphaMin, alphaMax),
        poly = makeAshPolygon(size),
        size = size
    }
end

function MainMenu:_createDustMote(dustCfg)
    local vw, vh = self.virtualW, self.virtualH
    return {
        x = randRange(0, vw),
        y = randRange(0, vh),
        vx = randRange(-1, 1) * randRange(dustCfg.driftSpeedMin or 6, dustCfg.driftSpeedMax or 18),
        vy = randRange(-0.8, 0.6) * randRange(dustCfg.driftSpeedMin or 6, dustCfg.driftSpeedMax or 18),
        phase = randRange(0, math.pi * 2),
        pulseFreq = randRange(0.45, 1.35),
        size = randRange(dustCfg.sizeMin or 1.0, dustCfg.sizeMax or 2.5),
        alpha = randRange(dustCfg.alphaMin or 0.05, dustCfg.alphaMax or 0.16)
    }
end

function MainMenu:initAtmosphereParticles()
    self.ashBack = {}
    self.ashFront = {}
    self.dustMotes = {}

    local ashCfg = self.cfg.ashParticles or {}
    if ashCfg.enabled ~= false then
        local backCount = math.max(0, math.floor(ashCfg.backCount or 46))
        local frontCount = math.max(0, math.floor(ashCfg.frontCount or 20))
        for i = 1, backCount do
            self.ashBack[i] = self:_createAshParticle(ashCfg, false, true)
        end
        for i = 1, frontCount do
            self.ashFront[i] = self:_createAshParticle(ashCfg, true, true)
        end
    end

    local dustCfg = self.cfg.dustParticles or {}
    if dustCfg.enabled ~= false then
        local dCount = math.max(0, math.floor(dustCfg.count or 34))
        for i = 1, dCount do
            self.dustMotes[i] = self:_createDustMote(dustCfg)
        end
    end
end

function MainMenu:buildPlayTag()
    if self.playTag then
        self.playTag:releaseResources()
        self.playTag = nil
    end

    local pCfg = self.cfg.playTag or {}
    local phys = pCfg.physics or {}
    local cols = pCfg.colors or {}
    local tri = pCfg.playTriangle or {}
    local fontLabel = self.fontTagLabel

    self.playTagBaseAnchorX = pCfg.anchorX or (self.virtualW * 0.5)
    self.playTagBaseAnchorY = pCfg.anchorY or 308

    self.playTag = PaperTag.new({
        id = "menu_play",
        label = "JUGAR",
        orientation = "vertical",
        dirSign = 1,
        anchorX = self.playTagBaseAnchorX,
        anchorY = self.playTagBaseAnchorY,
        width = pCfg.width or 96,
        length = pCfg.height or 236,
        holeInset = pCfg.holeInset or 24,
        tipInset = pCfg.tipInset or 14,
        holeRadius = pCfg.holeRadius or 8.0,
        nodes = phys.nodes or 10,
        gravity = phys.gravity or 0,
        damping = phys.damping or 11.0,
        returnStiffness = phys.returnStiffness or 115,
        cantileverStiffness = phys.cantileverStiffness or 160,
        bendStiffness = phys.bendStiffness or 0.38,
        tearDistance = phys.tearDistance or 95,
        minClosedFingers = phys.minClosedFingers or 5,
        disintegrateDuration = phys.disintegrateDuration or 0.80,
        fillColor = cols.fill or { 0.11, 0.085, 0.095, 0.94 },
        borderColor = cols.border or { 0.28, 0.20, 0.22, 0.88 },
        accentColor = cols.accent or { 0.18, 0.52, 0.84 },
        pinFillColor = cols.pinFill or { 0.09, 0.07, 0.078, 0.96 },
        pinBorderColor = cols.pinBorder or { 0.32, 0.25, 0.28, 0.92 },
        texture = self.playTexture,
        renderSurfaceFn = (not self.playTexture) and function(w, h)
            local cx = w * 0.5
            local cy = h * 0.5 + (tri.offsetY or 16)
            local sz = tri.size or 28
            local x1 = cx - sz * 0.56
            local y1 = cy - sz * 0.72
            local x2 = cx - sz * 0.56
            local y2 = cy + sz * 0.72
            local x3 = cx + sz * 0.82
            local y3 = cy

            local triFill = tri.fillColor or { 0.12, 0.44, 0.78, 0.94 }
            local triBorder = tri.borderColor or { 0.52, 0.82, 0.98, 0.92 }
            local labelCol = cols.labelText or { 0.82, 0.86, 0.92, 0.92 }

            love.graphics.setColor(triFill[1], triFill[2], triFill[3], 0.20)
            love.graphics.circle("fill", cx, cy, sz * 1.18)
            love.graphics.setColor(triFill[1], triFill[2], triFill[3], 0.65)
            love.graphics.setLineWidth(1.6)
            love.graphics.circle("line", cx, cy, sz * 1.18)

            love.graphics.setColor(triFill[1], triFill[2], triFill[3], triFill[4] or 0.94)
            love.graphics.polygon("fill", x1, y1, x2, y2, x3, y3)

            love.graphics.setColor(triBorder[1], triBorder[2], triBorder[3], triBorder[4] or 0.92)
            love.graphics.setLineWidth(2.0)
            love.graphics.polygon("line", x1, y1, x2, y2, x3, y3)

            love.graphics.setFont(fontLabel)
            love.graphics.setColor(labelCol[1], labelCol[2], labelCol[3], labelCol[4] or 0.92)
            love.graphics.printf("JUGAR", 6, cy + sz * 1.32, w - 12, "center")
        end or nil
    })

    self.playTriggered = false
    self.openTimer = 0
    self.completed = false
end

function MainMenu:reset()
    self.elapsed = 0
    self:buildPlayTag()
    return self
end

function MainMenu:getPlayTag()
    return self.playTag
end

function MainMenu:getParallaxOffsets()
    local out = {}
    for i, st in ipairs(self.parallaxState) do
        out[i] = { x = st.x, y = st.y }
    end
    return out
end

function MainMenu:mousepressed(vx, vy, button)
    if button ~= 1 or self.playTriggered or (not self.playTag) then
        return false
    end
    if self.playTag:nudge(vx, vy) then
        return true
    end
    return false
end

function MainMenu:_updateAshList(list, dt, ashCfg, isFront)
    local vw, vh = self.virtualW, self.virtualH
    local gust = math.sin(self.elapsed * (ashCfg.windGustSpeed or 0.65)) * (ashCfg.windGustAmp or 22)
        + math.sin(self.elapsed * ((ashCfg.windGustSpeed or 0.65) * 2.13) + 1.4) * ((ashCfg.windGustAmp or 22) * 0.4)

    for i = 1, #list do
        local p = list[i]
        local sway = math.sin(self.elapsed * p.swayFreq + p.swayPhase) * p.swayAmp
        local vx = (self.windX + gust + sway) * p.depthWeight
        local vy = p.fallSpeed + self.windY * p.depthWeight * 0.35

        p.x = p.x + vx * dt
        p.y = p.y + vy * dt
        p.angle = p.angle + p.rotSpeed * dt
        p.tumblePhase = p.tumblePhase + p.tumbleSpeed * dt

        if p.y > vh + 48 then
            p.y = randRange(-44, -10)
            p.x = randRange(-80, vw + 80)
        elseif p.x > vw + 85 then
            p.x = -75
        elseif p.x < -85 then
            p.x = vw + 75
        end
    end
end

function MainMenu:_updateDustMotes(dt)
    local dustCfg = self.cfg.dustParticles or {}
    if dustCfg.enabled == false then
        return
    end
    local vw, vh = self.virtualW, self.virtualH
    local swayAmp = dustCfg.swayAmp or 14
    local mouseInf = dustCfg.mouseInfluence or 16

    for i = 1, #self.dustMotes do
        local m = self.dustMotes[i]
        local sx = math.sin(self.elapsed * m.pulseFreq + m.phase) * swayAmp * 0.35
        local sy = math.cos(self.elapsed * m.pulseFreq * 0.8 + m.phase) * swayAmp * 0.25
        m.x = m.x + (m.vx + sx + self.normMouseX * mouseInf) * dt
        m.y = m.y + (m.vy + sy + self.normMouseY * mouseInf * 0.4) * dt

        if m.x < -12 then m.x = vw + 12 elseif m.x > vw + 12 then m.x = -12 end
        if m.y < -12 then m.y = vh + 12 elseif m.y > vh + 12 then m.y = -12 end
    end
end

function MainMenu:update(dt, hand)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    self.elapsed = self.elapsed + clamped

    local mx, my = self.virtualW * 0.5, self.virtualH * 0.5
    if hand and hand.getRawPosition then
        mx, my = hand:getRawPosition()
    elseif hand and hand.getPosition then
        mx, my = hand:getPosition()
    end

    local halfW = math.max(1, self.virtualW * 0.5)
    local halfH = math.max(1, self.virtualH * 0.5)
    self.normMouseX = clamp((mx - halfW) / halfW, -1, 1)
    self.normMouseY = clamp((my - halfH) / halfH, -1, 1)

    -- 1. Paralax de 3 capas con micro-deriva organica
    for i, layerInfo in ipairs(self.parallaxTextures) do
        local lc = layerInfo.cfg
        local st = self.parallaxState[i]
        local driftSpeed = lc.driftSpeed or 0.35
        local driftX = math.sin(self.elapsed * driftSpeed + i * 1.7) * (lc.driftAmpX or 0)
        local driftY = math.cos(self.elapsed * driftSpeed * 0.82 + i * 2.1) * (lc.driftAmpY or 0)
        local targetX = -self.normMouseX * (lc.strengthX or 20) + driftX
        local targetY = -self.normMouseY * (lc.strengthY or 12) + driftY
        local blend = clamp(clamped * (lc.smoothing or 6.5), 0, 1)
        st.x = st.x + (targetX - st.x) * blend
        st.y = st.y + (targetY - st.y) * blend
    end

    -- 2. Viento suavizado influenciado por el raton + particulas de ceniza y motas
    local ashCfg = self.cfg.ashParticles or {}
    if ashCfg.enabled ~= false then
        local targetWindX = (ashCfg.windBaseX or 16) + self.normMouseX * (ashCfg.windMouseInfluence or 54)
        local targetWindY = self.normMouseY * (ashCfg.windMouseInfluenceY or 14)
        local wBlend = clamp(clamped * (ashCfg.windSmoothing or 3.2), 0, 1)
        self.windX = self.windX + (targetWindX - self.windX) * wBlend
        self.windY = self.windY + (targetWindY - self.windY) * wBlend

        self:_updateAshList(self.ashBack, clamped, ashCfg, false)
        self:_updateAshList(self.ashFront, clamped, ashCfg, true)
    end
    self:_updateDustMotes(clamped)

    -- 3. Micro-respiracion del anclaje y simulacion de la etiqueta vertical
    if self.playTag then
        if (not self.playTriggered) and (not self.playTag:isGrabbed()) and (not self.playTag:isTorn()) then
            local pCfg = self.cfg.playTag or {}
            local breathY = math.sin(self.elapsed * (pCfg.anchorBreathSpeed or 1.10) + 0.8) * (pCfg.anchorBreathAmpY or 1.8)
            self.playTag.anchorY = self.playTagBaseAnchorY + breathY
            self.playTag.pinY = self.playTag.anchorY
        end

        self.playTag:update(clamped, hand, {
            canGrab = not self.playTriggered,
            allowPush = not self.playTriggered,
            onTear = function()
                self.playTriggered = true
                self.openTimer = self.cfg.openSelectorDelay or 0.55
            end
        })
    end

    if self.playTriggered and (not self.completed) then
        self.openTimer = self.openTimer - clamped
        if self.openTimer <= 0 then
            self.completed = true
            if type(self.onPlayTriggered) == "function" then
                self.onPlayTriggered(self)
            end
        end
    end
end

function MainMenu:_drawAshList(list)
    if not list or #list == 0 then
        return
    end
    for i = 1, #list do
        local p = list[i]
        local tumbleX = 0.35 + 0.65 * math.abs(math.cos(p.tumblePhase))
        love.graphics.push()
        love.graphics.translate(p.x, p.y)
        love.graphics.rotate(p.angle)
        love.graphics.scale(tumbleX, 1.0)
        love.graphics.setColor(p.r, p.g, p.b, p.alpha)
        love.graphics.polygon("fill", p.poly)
        love.graphics.setColor(p.r * 0.55, p.g * 0.52, p.b * 0.54, p.alpha * 0.45)
        love.graphics.setLineWidth(0.9)
        love.graphics.polygon("line", p.poly)
        love.graphics.pop()
    end
end

function MainMenu:_drawDustMotes()
    local dustCfg = self.cfg.dustParticles or {}
    if dustCfg.enabled == false or #self.dustMotes == 0 then
        return
    end
    local col = dustCfg.color or { 0.48, 0.40, 0.43 }
    for i = 1, #self.dustMotes do
        local m = self.dustMotes[i]
        local pulse = 0.62 + 0.38 * math.sin(self.elapsed * m.pulseFreq + m.phase)
        love.graphics.setColor(col[1], col[2], col[3], m.alpha * pulse)
        love.graphics.circle("fill", m.x, m.y, m.size)
    end
end

function MainMenu:_drawParallaxLayer(index)
    local layerInfo = self.parallaxTextures[index]
    if not layerInfo or not layerInfo.drawable then
        return
    end
    local vw, vh = self.virtualW, self.virtualH
    local drawable = layerInfo.drawable
    local lc = layerInfo.cfg
    local st = self.parallaxState[index] or { x = 0, y = 0 }
    local dw, dh = drawable:getDimensions()
    local scaleMul = lc.scale or 1.08
    local sx = (vw / math.max(1, dw)) * scaleMul
    local sy = (vh / math.max(1, dh)) * scaleMul

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(
        drawable,
        vw * 0.5 + st.x,
        vh * 0.5 + st.y,
        0,
        sx,
        sy,
        dw * 0.5,
        dh * 0.5
    )
end

function MainMenu:_drawBottomRidgeAO()
    local ao = self.cfg.ambientOcclusion or {}
    if ao.enabled == false then
        return
    end
    local ridge = ao.bottomRidgeShadow or {}
    if ridge.enabled == false then
        return
    end

    local vw, vh = self.virtualW, self.virtualH
    local col = ridge.color or { 0.03, 0.02, 0.026 }
    local h = ridge.height or 180
    local maxA = ridge.alpha or 0.56
    local steps = 14
    local sliceH = h / steps
    for i = 0, steps - 1 do
        local t = (i + 1) / steps
        local a = maxA * (t * t)
        love.graphics.setColor(col[1], col[2], col[3], a)
        love.graphics.rectangle("fill", 0, vh - h + i * sliceH, vw, sliceH + 1)
    end
end

function MainMenu:_drawTitleWithAO()
    local tCfg = self.cfg.title or {}
    if not self.titleDrawable then
        return
    end

    local vw = self.virtualW
    local dw, dh = self.titleDrawable:getDimensions()
    local floatY = math.sin(self.elapsed * (tCfg.floatSpeed or 1.15)) * (tCfg.floatAmp or 4.2)
    local driftX = math.sin(self.elapsed * (tCfg.driftSpeed or 0.68) + 0.9) * (tCfg.driftAmpX or 2.2)
    local breath = 1.0 + math.sin(self.elapsed * (tCfg.scaleBreathSpeed or 0.92)) * (tCfg.scaleBreathAmp or 0.007)
    local rot = math.sin(self.elapsed * (tCfg.rotSpeed or 0.55) + 0.4) * (tCfg.rotAmp or 0.004)
    local pFactor = tCfg.parallaxFactor or 0.14
    local tx = (tCfg.x or vw * 0.5) + driftX - self.normMouseX * 22 * pFactor
    local ty = (tCfg.y or 148) + floatY - self.normMouseY * 12 * pFactor

    local tScale = (tCfg.scale or 1.0) * breath
    local targetW = (tCfg.width or dw) * tScale
    local targetH = (tCfg.height or dh) * tScale
    local sx = targetW / math.max(1, dw)
    local sy = targetH / math.max(1, dh)

    local ao = self.cfg.ambientOcclusion or {}
    local tAO = ao.titleContact or {}
    if ao.enabled ~= false and tAO.enabled ~= false then
        -- Elevacion atmosferica ceniza-rojiza muy suave tras el titulo oscuro para garantizar contraste
        local liftCol = tAO.contrastLiftColor or { 0.34, 0.25, 0.28 }
        local liftA = tAO.contrastLiftAlpha or 0.18
        for k = 3, 1, -1 do
            local rScale = 0.52 + k * 0.18
            love.graphics.setColor(liftCol[1], liftCol[2], liftCol[3], liftA * (0.48 / k))
            love.graphics.ellipse("fill", tx, ty + 2, targetW * 0.54 * rScale, targetH * 0.68 * rScale)
        end

        -- Sombra de contacto/profundidad desplazada
        local shCol = tAO.shadowColor or { 0.02, 0.015, 0.018 }
        local shA = tAO.shadowAlpha or 0.52
        local shX = (tAO.shadowOffsetX or 6) + self.normMouseX * 4
        local shY = (tAO.shadowOffsetY or 12) + self.normMouseY * 3
        love.graphics.setColor(shCol[1], shCol[2], shCol[3], shA)
        love.graphics.draw(self.titleDrawable, tx + shX, ty + shY, rot, sx * 1.015, sy * 1.015, dw * 0.5, dh * 0.5)
    end

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.titleDrawable, tx, ty, rot, sx, sy, dw * 0.5, dh * 0.5)
end

function MainMenu:_drawPlayTagWithAO(debugMode)
    if not self.playTag then
        return
    end

    local tag = self.playTag
    local ax = tag.anchorX
    local ay = tag.anchorY
    local alpha = tag.alpha or 1.0

    local ao = self.cfg.ambientOcclusion or {}
    local tagAO = ao.tagContact or {}

    if alpha > 0.01 and ao.enabled ~= false and tagAO.enabled ~= false then
        local shCol = tagAO.shadowColor or { 0.02, 0.014, 0.018 }
        local shA = (tagAO.shadowAlpha or 0.56) * alpha
        local ox = (tagAO.offsetX or 7) + self.normMouseX * 5
        local oy = (tagAO.offsetY or 12) + self.normMouseY * 3

        -- Sombra de oclusion detras del soporte superior
        love.graphics.setColor(shCol[1], shCol[2], shCol[3], shA * 0.85)
        love.graphics.ellipse("fill", ax + ox * 0.45, ay + 2, 34, 18)

        -- Sombra de profundidad dinamica que acompaña a los nodos de la etiqueta vertical
        if tag.nodes and #tag.nodes >= 2 then
            local nFirst = tag.nodes[1]
            local nMid = tag.nodes[math.max(1, math.floor(#tag.nodes * 0.55))]
            local nLast = tag.nodes[#tag.nodes]
            local cx = nMid.x + ox
            local cy = nMid.y + oy
            local dx = nLast.x - nFirst.x
            local dy = nLast.y - nFirst.y
            local ang = math.atan2(dy, dx) - math.pi * 0.5
            local halfW = (tag.width or 96) * 0.56
            local halfH = (tag.length or 236) * 0.52

            love.graphics.push()
            love.graphics.translate(cx, cy)
            love.graphics.rotate(ang)
            love.graphics.setColor(shCol[1], shCol[2], shCol[3], shA * 0.50)
            love.graphics.ellipse("fill", 0, 0, halfW * 1.12, halfH * 1.06)
            love.graphics.setColor(shCol[1], shCol[2], shCol[3], shA * 0.72)
            love.graphics.rectangle("fill", -halfW * 0.84, -halfH * 0.90, halfW * 1.68, halfH * 1.80, 18, 18)
            love.graphics.pop()

            -- Halo azulado muy sutil armonizando con el triangulo azul central
            local blueCol = tagAO.blueHaloColor or { 0.14, 0.46, 0.78 }
            local blueA = (tagAO.blueHaloAlpha or 0.12) * alpha * (1.0 + (tag.hoverGlow or 0) * 0.65)
            love.graphics.setColor(blueCol[1], blueCol[2], blueCol[3], blueA)
            love.graphics.circle("fill", nMid.x, nMid.y + 8, (tag.width or 96) * 0.62)
        end
    end

    -- Soporte superior adaptado al estilo carbon/tinta
    if alpha > 0.01 then
        local cols = (self.cfg.playTag and self.cfg.playTag.colors) or {}
        local bFill = cols.bracketFill or { 0.08, 0.062, 0.07, 0.94 }
        local bBorder = cols.bracketBorder or { 0.30, 0.22, 0.25, 0.86 }
        love.graphics.setColor(bFill[1], bFill[2], bFill[3], (bFill[4] or 0.94) * alpha)
        love.graphics.rectangle("fill", ax - 26, ay - 17, 52, 24, 6, 6)
        love.graphics.setColor(bBorder[1], bBorder[2], bBorder[3], (bBorder[4] or 0.86) * alpha)
        love.graphics.setLineWidth(1.6)
        love.graphics.rectangle("line", ax - 26, ay - 17, 52, 24, 6, 6)
    end

    tag:draw(debugMode)
end

function MainMenu:_drawPostOverlay()
    local vw, vh = self.virtualW, self.virtualH
    local ao = self.cfg.ambientOcclusion or {}
    local vig = ao.vignette or {}
    local grain = self.cfg.filmGrain or {}

    local vigStrength = (ao.enabled ~= false) and (vig.strength or 0.64) or 0.0
    local grainInt = (grain.enabled ~= false) and (grain.intensity or 0.042) or 0.0
    local fiberStr = (grain.enabled ~= false) and (grain.paperFiberStrength or 0.024) or 0.0

    if vigStrength <= 0.001 and grainInt <= 0.001 and fiberStr <= 0.001 then
        return
    end

    local shader = getPostOverlayShader()
    if shader and self.whitePixel then
        local prevShader = love.graphics.getShader()
        local vCol = vig.color or { 0.035, 0.024, 0.030 }
        love.graphics.setShader(shader)
        shader:send("uResolution", { vw, vh })
        shader:send("uTime", self.elapsed * (grain.speed or 14.0))
        shader:send("uVignetteColor", { vCol[1] or 0.035, vCol[2] or 0.024, vCol[3] or 0.030 })
        shader:send("uVignetteStrength", vigStrength)
        shader:send("uInnerRadius", vig.innerRadius or 0.40)
        shader:send("uOuterRadius", vig.outerRadius or 1.10)
        shader:send("uGrainIntensity", grainInt)
        shader:send("uFiberStrength", fiberStr)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(self.whitePixel, 0, 0, 0, vw * 0.5, vh * 0.5)
        love.graphics.setShader(prevShader)
    elseif vigStrength > 0.001 then
        -- Respaldo limpio sin shader (viñeta perimetral por bandas)
        local vCol = vig.color or { 0.035, 0.024, 0.030 }
        local band = 86
        local steps = 6
        for i = 0, steps - 1 do
            local t = 1.0 - (i / steps)
            local a = vigStrength * 0.22 * t
            local b = (i + 1) * (band / steps)
            love.graphics.setColor(vCol[1], vCol[2], vCol[3], a)
            love.graphics.rectangle("fill", 0, 0, vw, b)
            love.graphics.rectangle("fill", 0, vh - b, vw, b)
            love.graphics.rectangle("fill", 0, 0, b, vh)
            love.graphics.rectangle("fill", vw - b, 0, b, vh)
        end
    end
end

function MainMenu:draw(hand, debugMode)
    local vw = self.virtualW
    local vh = self.virtualH

    -- 1. Capas lejanas de paralax (far y mid, con difuminado separable y tinte ceniza)
    local layerCount = #self.parallaxTextures
    for i = 1, math.max(0, layerCount - 1) do
        self:_drawParallaxLayer(i)
    end

    -- 2. Motas tenues y plano trasero de cenizas (por detras de la loma, titulo y etiqueta)
    self:_drawDustMotes()
    self:_drawAshList(self.ashBack)

    -- 3. Capa frontal de paralax (loma inferior + brote y rosa) y oclusion inferior
    if layerCount >= 1 then
        self:_drawParallaxLayer(layerCount)
    end
    self:_drawBottomRidgeAO()

    -- 4. Titulo oscuro con contraste atmosferico, sombra de profundidad y micro-respiracion
    self:_drawTitleWithAO()

    -- 5. Soporte y etiqueta vertical arrancable con sombra de contacto dinamica
    self:_drawPlayTagWithAO(debugMode)

    -- 6. Plano delantero de cenizas (sutil, sin saturar la lectura)
    self:_drawAshList(self.ashFront)

    -- 7. Oclusion perimetral (viñeta) + grano de pelicula / textura de papel sutil
    self:_drawPostOverlay()

    -- 8. Pie de instruccion
    love.graphics.setFont(self.fontHint)
    if self.playTag and (self.playTag.looseClickFlash or 0) > 0 then
        local wCol = self.cfg.hintWarnColor or { 0.94, 0.76, 0.52, 0.94 }
        love.graphics.setColor(wCol[1], wCol[2], wCol[3], wCol[4] or 0.94)
        love.graphics.printf(self.cfg.looseClickHint or "", 0, vh - 54, vw, "center")
    elseif not self.playTriggered then
        local hCol = self.cfg.hintColor or { 0.76, 0.70, 0.73, 0.86 }
        love.graphics.setColor(hCol[1], hCol[2], hCol[3], hCol[4] or 0.86)
        love.graphics.printf(self.cfg.hintText or "", 0, vh - 54, vw, "center")
    end

    -- 9. Mano dibujada por encima del menu
    if hand then
        hand:draw(debugMode)
    end
end

return MainMenu
