local PaperTag = require("src.motor.paper_tag")
local Assets = require("src.assets")
local MenuSetup = require("src.menu_setup")

local MainMenu = {}
MainMenu.__index = MainMenu

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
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
        local top = ph.baseTop or { 0.04, 0.06, 0.10, 1.0 }
        local bot = ph.baseBottom or { 0.08, 0.12, 0.19, 1.0 }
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

        local gridCol = ph.gridColor or { 0.24, 0.42, 0.64, 0.14 }
        local step = ph.gridStep or 96
        love.graphics.setColor(gridCol[1], gridCol[2], gridCol[3], gridCol[4])
        love.graphics.setLineWidth(1)
        for x = 0, vw, step do
            love.graphics.line(x, 0, x, vh)
        end
        for y = 0, vh, step do
            love.graphics.line(0, y, vw, y)
        end

        local accCol = ph.accentColor or { 0.34, 0.62, 0.88, 0.20 }
        love.graphics.setColor(accCol[1], accCol[2], accCol[3], accCol[4])
        love.graphics.circle("line", vw * 0.5, vh * 0.46, 290)
        love.graphics.circle("line", vw * 0.5, vh * 0.46, 410)
    elseif layerCfg.id == "mid" then
        local ringCol = ph.ringColor or { 0.36, 0.72, 0.96, 0.18 }
        local lineCol = ph.lineColor or { 0.42, 0.82, 0.98, 0.16 }
        local panelCol = ph.panelColor or { 0.10, 0.15, 0.24, 0.42 }
        local accCol = ph.accentColor or { 0.36, 0.92, 0.78, 0.22 }

        love.graphics.setColor(panelCol[1], panelCol[2], panelCol[3], panelCol[4])
        love.graphics.rectangle("fill", 68, 92, 230, 148, 12, 12)
        love.graphics.rectangle("fill", vw - 298, vh - 252, 230, 148, 12, 12)

        love.graphics.setColor(lineCol[1], lineCol[2], lineCol[3], lineCol[4])
        love.graphics.setLineWidth(1.5)
        love.graphics.rectangle("line", 68, 92, 230, 148, 12, 12)
        love.graphics.rectangle("line", vw - 298, vh - 252, 230, 148, 12, 12)
        love.graphics.line(180, vh * 0.5, vw - 180, vh * 0.5)

        love.graphics.setColor(ringCol[1], ringCol[2], ringCol[3], ringCol[4])
        love.graphics.circle("line", vw * 0.18, vh * 0.74, 120)
        love.graphics.circle("line", vw * 0.84, vh * 0.24, 145)

        love.graphics.setColor(accCol[1], accCol[2], accCol[3], accCol[4])
        love.graphics.circle("fill", vw * 0.18, vh * 0.74, 6)
        love.graphics.circle("fill", vw * 0.84, vh * 0.24, 6)
    else
        local frameCol = ph.frameColor or { 0.46, 0.78, 1.0, 0.22 }
        local cornerCol = ph.cornerColor or { 0.36, 0.94, 0.78, 0.34 }
        local pCol = ph.particleColor or { 0.62, 0.88, 1.0, 0.24 }

        love.graphics.setColor(frameCol[1], frameCol[2], frameCol[3], frameCol[4])
        love.graphics.setLineWidth(1.6)
        local m = 28
        local bLen = 36
        love.graphics.line(m, m + bLen, m, m, m + bLen, m)
        love.graphics.line(vw - m - bLen, m, vw - m, m, vw - m, m + bLen)
        love.graphics.line(m, vh - m - bLen, m, vh - m, m + bLen, vh - m)
        love.graphics.line(vw - m - bLen, vh - m, vw - m, vh - m, vw - m, vh - m - bLen)

        love.graphics.setColor(cornerCol[1], cornerCol[2], cornerCol[3], cornerCol[4])
        love.graphics.circle("line", vw * 0.5, vh * 0.46, 220)

        love.graphics.setColor(pCol[1], pCol[2], pCol[3], pCol[4])
        local nodes = {
            { 140, 260 }, { 220, 520 }, { 1080, 210 }, { 1140, 490 },
            { 360, 140 }, { 920, 580 }, { 410, 610 }, { 890, 130 }
        }
        for _, pt in ipairs(nodes) do
            love.graphics.circle("fill", pt[1], pt[2], 3)
            love.graphics.circle("line", pt[1], pt[2], 9)
        end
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
    local bg = cols.bg or { 0.05, 0.07, 0.11, 0.84 }
    local border = cols.border or { 0.42, 0.80, 1.0, 0.82 }
    local accent = cols.accent or { 0.36, 0.94, 0.78, 0.90 }
    local titleCol = cols.titleText or { 0.95, 0.97, 1.0, 0.98 }
    local subCol = cols.subtitleText or { 0.68, 0.84, 0.98, 0.90 }

    love.graphics.setColor(bg[1], bg[2], bg[3], bg[4])
    love.graphics.rectangle("fill", 2, 2, w - 4, h - 4, 16, 16)

    love.graphics.setColor(border[1], border[2], border[3], border[4])
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", 2, 2, w - 4, h - 4, 16, 16)

    -- Left & right accent bars matching subtitle aesthetic
    love.graphics.setColor(accent[1], accent[2], accent[3], accent[4])
    love.graphics.rectangle("fill", 14, 18, 5, h - 36, 2.5, 2.5)
    love.graphics.rectangle("fill", w - 19, 18, 5, h - 36, 2.5, 2.5)

    love.graphics.setFont(fontTitle)
    love.graphics.setColor(titleCol[1], titleCol[2], titleCol[3], titleCol[4])
    love.graphics.printf(tostring(titleCfg.text or "ARCHIVO CINÉTICO"), 28, 22, w - 56, "center")

    love.graphics.setFont(fontSub)
    love.graphics.setColor(subCol[1], subCol[2], subCol[3], subCol[4])
    love.graphics.printf(tostring(titleCfg.subtitle or "Motor Interactivo Modular"), 28, h - 40, w - 56, "center")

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
        parallaxState = {},
        parallaxTextures = {},
        titleDrawable = nil,
        playTexture = nil,
        playTag = nil,
        playTriggered = false,
        openTimer = 0,
        completed = false
    }, MainMenu)

    self:loadVisualAssets()
    self:buildPlayTag()
    return self
end

function MainMenu:loadVisualAssets()
    local cfg = self.cfg
    for i, layer in ipairs(cfg.parallaxLayers or {}) do
        local img = tryLoadImageFromPaths(layer.paths, layer.key)
        local isPlaceholder = false
        if not img then
            img = createParallaxPlaceholder(layer, self.virtualW, self.virtualH)
            isPlaceholder = true
        end
        self.parallaxTextures[i] = {
            cfg = layer,
            drawable = img,
            isPlaceholder = isPlaceholder
        }
        self.parallaxState[i] = { x = 0, y = 0 }
    end

    local tCfg = cfg.title or {}
    local titleImg = tryLoadImageFromPaths(tCfg.paths, tCfg.textureKey)
    if titleImg then
        self.titleDrawable = titleImg
    else
        self.titleDrawable = createTitlePlaceholder(tCfg, self.fontTitle, self.fontSubtitle)
    end

    local pCfg = cfg.playTag or {}
    self.playTexture = tryLoadImageFromPaths(pCfg.paths, pCfg.textureKey)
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

    self.playTag = PaperTag.new({
        id = "menu_play",
        label = "JUGAR",
        orientation = "vertical",
        dirSign = 1,
        anchorX = pCfg.anchorX or (self.virtualW * 0.5),
        anchorY = pCfg.anchorY or 308,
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
        fillColor = cols.fill or { 0.05, 0.07, 0.11, 0.90 },
        borderColor = cols.border or { 0.42, 0.80, 1.0, 0.84 },
        accentColor = cols.accent or { 0.42, 0.80, 1.0 },
        pinFillColor = cols.pinFill or { 0.08, 0.11, 0.16, 0.96 },
        pinBorderColor = cols.pinBorder or { 0.42, 0.80, 1.0, 0.94 },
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

            local triFill = tri.fillColor or { 0.42, 0.84, 1.0, 0.94 }
            local triBorder = tri.borderColor or { 0.95, 0.98, 1.0, 0.95 }
            local labelCol = cols.labelText or { 0.86, 0.93, 1.0, 0.92 }

            -- Decorative horizontal dividers & play triangle icon
            love.graphics.setColor(triFill[1], triFill[2], triFill[3], 0.18)
            love.graphics.circle("fill", cx, cy, sz * 1.15)
            love.graphics.setColor(triFill[1], triFill[2], triFill[3], 0.65)
            love.graphics.setLineWidth(1.6)
            love.graphics.circle("line", cx, cy, sz * 1.15)

            love.graphics.setColor(triFill[1], triFill[2], triFill[3], triFill[4] or 0.94)
            love.graphics.polygon("fill", x1, y1, x2, y2, x3, y3)

            love.graphics.setColor(triBorder[1], triBorder[2], triBorder[3], triBorder[4] or 0.95)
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

    for i, layerInfo in ipairs(self.parallaxTextures) do
        local lc = layerInfo.cfg
        local st = self.parallaxState[i]
        local targetX = -self.normMouseX * (lc.strengthX or 20)
        local targetY = -self.normMouseY * (lc.strengthY or 12)
        local blend = clamp(clamped * (lc.smoothing or 6.5), 0, 1)
        st.x = st.x + (targetX - st.x) * blend
        st.y = st.y + (targetY - st.y) * blend
    end

    if self.playTag then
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

function MainMenu:draw(hand, debugMode)
    local vw = self.virtualW
    local vh = self.virtualH

    -- 1. Three parallax layers
    for i, layerInfo in ipairs(self.parallaxTextures) do
        local drawable = layerInfo.drawable
        local lc = layerInfo.cfg
        local st = self.parallaxState[i]
        if drawable then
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
    end

    -- 2. Title with subtle float
    local tCfg = self.cfg.title or {}
    if self.titleDrawable then
        local dw, dh = self.titleDrawable:getDimensions()
        local floatY = math.sin(self.elapsed * (tCfg.floatSpeed or 1.5)) * (tCfg.floatAmp or 5.0)
        local tScale = tCfg.scale or 1.0
        local targetW = (tCfg.width or dw) * tScale
        local targetH = (tCfg.height or dh) * tScale
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(
            self.titleDrawable,
            (tCfg.x or vw * 0.5),
            (tCfg.y or 148) + floatY,
            0,
            targetW / math.max(1, dw),
            targetH / math.max(1, dh),
            dw * 0.5,
            dh * 0.5
        )
    end

    -- 3. Support bracket and vertical tearable Play tag
    if self.playTag then
        local ax = self.playTag.anchorX
        local ay = self.playTag.anchorY
        local alpha = self.playTag.alpha or 1.0
        if alpha > 0.01 then
            local cols = (self.cfg.playTag and self.cfg.playTag.colors) or {}
            local borderCol = cols.border or { 0.42, 0.80, 1.0, 0.84 }
            love.graphics.setColor(0.06, 0.09, 0.14, 0.88 * alpha)
            love.graphics.rectangle("fill", ax - 24, ay - 16, 48, 22, 6, 6)
            love.graphics.setColor(borderCol[1], borderCol[2], borderCol[3], 0.72 * alpha)
            love.graphics.setLineWidth(1.5)
            love.graphics.rectangle("line", ax - 24, ay - 16, 48, 22, 6, 6)
        end
        self.playTag:draw(debugMode)
    end

    -- 4. Instruction footer
    love.graphics.setFont(self.fontHint)
    if self.playTag and (self.playTag.looseClickFlash or 0) > 0 then
        love.graphics.setColor(1.0, 0.84, 0.44, 0.96)
        love.graphics.printf(self.cfg.looseClickHint or "", 0, vh - 54, vw, "center")
    elseif not self.playTriggered then
        love.graphics.setColor(0.80, 0.89, 0.98, 0.88)
        love.graphics.printf(self.cfg.hintText or "", 0, vh - 54, vw, "center")
    end

    -- 5. Hand drawn above the menu elements
    if hand then
        hand:draw(debugMode)
    end
end

return MainMenu
