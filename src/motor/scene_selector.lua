local utf8 = require("utf8")
local PaperTag = require("src.motor.paper_tag")
local Assets = require("src.assets")
local MenuSetup = require("src.menu_setup")

local SceneSelector = {}
SceneSelector.__index = SceneSelector

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function splitUtf8Chars(str)
    local chars = {}
    local s = tostring(str or "")
    local i = 1
    local len = #s
    while i <= len do
        local ok, nextPos = pcall(utf8.offset, s, 2, i)
        if ok and nextPos then
            chars[#chars + 1] = s:sub(i, nextPos - 1)
            i = nextPos
        else
            chars[#chars + 1] = s:sub(i, i)
            i = i + 1
        end
    end
    return chars
end

local function formatDisplayName(rawName)
    local clean = tostring(rawName or "escena"):gsub("_+", " ")
    clean = clean:gsub("^%s+", ""):gsub("%s+$", "")
    if clean == "" then
        clean = "ESCENA"
    end
    return string.upper(clean)
end

local function tryLoadImageFromPaths(paths, fallbackKey)
    if type(paths) == "table" then
        for _, path in ipairs(paths) do
            if type(path) == "string" and love.filesystem.getInfo(path, "file") ~= nil then
                local ok, img = pcall(love.graphics.newImage, path)
                if ok and img then
                    return img, path
                end
            end
        end
    end
    if fallbackKey and Assets.hasTexture(fallbackKey) then
        local img = Assets.get(fallbackKey)
        if img then
            return img, fallbackKey
        end
    end
    return nil, nil
end

local function createChalkboardPlaceholder(cfg)
    local tw = math.max(128, math.floor((cfg.tileWidth or 512) + 0.5))
    local th = math.max(128, math.floor((cfg.tileHeight or 512) + 0.5))
    local canvas = love.graphics.newCanvas(tw, th)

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

    local cols = cfg.colors or {}
    local base = cols.base or { 0.06, 0.11, 0.09, 1.0 }
    local smudge = cols.smudge or { 0.13, 0.21, 0.18, 0.22 }
    local grid = cols.grid or { 0.65, 0.78, 0.70, 0.08 }
    local chalk = cols.chalkMark or { 0.82, 0.90, 0.84, 0.10 }

    love.graphics.setColor(base[1], base[2], base[3], base[4] or 1.0)
    love.graphics.rectangle("fill", 0, 0, tw, th)

    -- Tileable subtle chalk dust smudges (wrapping edges so tiling stays seamless)
    local smudges = {
        { 90, 110, 88 },
        { 310, 210, 104 },
        { 180, 390, 96 },
        { 420, 430, 82 }
    }
    love.graphics.setColor(smudge[1], smudge[2], smudge[3], smudge[4])
    for _, sm in ipairs(smudges) do
        for ox = -tw, tw, tw do
            for oy = -th, th, th do
                love.graphics.circle("fill", sm[1] + ox, sm[2] + oy, sm[3])
            end
        end
    end

    -- Faint reference grid lines on board
    love.graphics.setColor(grid[1], grid[2], grid[3], grid[4])
    love.graphics.setLineWidth(1)
    local step = tw / 4
    for x = 0, tw - 1, step do
        love.graphics.line(x, 0, x, th)
    end
    for y = 0, th - 1, step do
        love.graphics.line(0, y, tw, y)
    end

    -- Faint chalk ticks
    love.graphics.setColor(chalk[1], chalk[2], chalk[3], chalk[4])
    love.graphics.line(48, 64, 92, 64)
    love.graphics.line(268, 320, 308, 320)
    love.graphics.circle("line", 384, 128, 18)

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

local function boxesOverlap(ax1, ay1, ax2, ay2, bx1, by1, bx2, by2)
    return not (ax2 < bx1 or ax1 > bx2 or ay2 < by1 or ay1 > by2)
end

function SceneSelector.new(opts)
    opts = opts or {}
    local setup = opts.setup or MenuSetup
    local cfg = setup.sceneSelector or MenuSetup.sceneSelector
    local vw = opts.virtualW or setup.virtualW or 1280
    local vh = opts.virtualH or setup.virtualH or 720

    local tagFontSize = (cfg.sceneTag and cfg.sceneTag.fontSize) or 23
    local self = setmetatable({
        setup = setup,
        cfg = cfg,
        virtualW = vw,
        virtualH = vh,
        onSelectScene = opts.onSelectScene,
        onBackToMenu = opts.onBackToMenu,
        fontTitle = love.graphics.newFont(16),
        fontHud = love.graphics.newFont(13),
        fontSmall = love.graphics.newFont(12),
        fontTagGold = love.graphics.newFont(tagFontSize),
        chalkboardDrawable = nil,
        chalkboardIsPlaceholder = false,
        sceneEntries = {},
        tags = {},
        grabbedTag = nil,
        selectionTriggered = false,
        camX = 0,
        camY = 0,
        panVelX = 0,
        panVelY = 0,
        isPanning = false,
        prevMouseX = nil,
        prevMouseY = nil,
        looseClickTimer = 0
    }, SceneSelector)

    self:loadChalkboard()
    self:rebuild()
    return self
end

function SceneSelector:loadChalkboard()
    local cbCfg = self.cfg.chalkboard or {}
    local img = tryLoadImageFromPaths(cbCfg.paths, cbCfg.textureKey)
    if img then
        self.chalkboardDrawable = img
        self.chalkboardIsPlaceholder = false
    else
        self.chalkboardDrawable = createChalkboardPlaceholder(cbCfg)
        self.chalkboardIsPlaceholder = true
    end
end

function SceneSelector:_resolveTagTexture(rawName)
    local dir = (self.cfg.scenesDir or "assets/scenes"):gsub("/+$", "")
    local specific = {
        dir .. "/tag_" .. rawName .. ".png",
        dir .. "/scene_" .. rawName .. ".png"
    }
    local img, path = tryLoadImageFromPaths(specific)
    if img then
        return img, path
    end

    local candidates = {}
    for _, name in ipairs(self.cfg.tagTextureCandidates or {}) do
        candidates[#candidates + 1] = dir .. "/" .. name
    end
    return tryLoadImageFromPaths(candidates)
end

function SceneSelector:scanScenes()
    local dir = (self.cfg.scenesDir or "assets/scenes"):gsub("/+$", "")
    local pattern = self.cfg.filePattern or "^scene_(.+)%.lua$"
    local entries = {}

    if love.filesystem and love.filesystem.getDirectoryItems then
        local items = love.filesystem.getDirectoryItems(dir)
        table.sort(items)
        for _, filename in ipairs(items) do
            local fullPath = dir .. "/" .. filename
            local info = love.filesystem.getInfo(fullPath, "file")
            if info ~= nil then
                local rawName = filename:match(pattern)
                if rawName and rawName ~= "" then
                    entries[#entries + 1] = {
                        name = rawName,
                        displayName = formatDisplayName(rawName),
                        filename = filename,
                        path = fullPath
                    }
                end
            end
        end
    end

    self.sceneEntries = entries
    return entries
end

function SceneSelector:_computeTagLength(displayName)
    local tCfg = self.cfg.sceneTag or {}
    local chars = splitUtf8Chars(displayName)
    local count = #chars
    local topPad = tCfg.topPadding or 56
    local botPad = tCfg.bottomPadding or 28
    local charStep = tCfg.charStep or 28
    local minLen = tCfg.minLength or 176
    local maxLen = tCfg.maxLength or 540
    local rawLen = topPad + count * charStep + botPad
    local length = clamp(rawLen, minLen, maxLen)
    return length, chars
end

function SceneSelector:_buildQuadForTag(texture, tagWidth, tagLength)
    if not texture then
        return nil
    end
    local iw, ih = texture:getDimensions()
    if iw <= 0 or ih <= 0 then
        return nil
    end
    local targetRatio = tagLength / math.max(1, tagWidth)
    local texRatio = ih / iw
    local qw, qh
    if texRatio >= targetRatio then
        qw = iw
        qh = math.max(1, math.min(ih, math.floor(iw * targetRatio + 0.5)))
    else
        qh = ih
        qw = math.max(1, math.min(iw, math.floor(ih / math.max(0.05, targetRatio) + 0.5)))
    end
    local qx = math.floor((iw - qw) * 0.5)
    local qy = 0
    return love.graphics.newQuad(qx, qy, qw, qh, iw, ih)
end

function SceneSelector:rebuild()
    for _, tag in ipairs(self.tags) do
        tag:releaseResources()
    end
    self.tags = {}
    self.grabbedTag = nil
    self.selectionTriggered = false
    self.camX = 0
    self.camY = 0
    self.panVelX = 0
    self.panVelY = 0
    self.isPanning = false
    self.prevMouseX = nil
    self.prevMouseY = nil
    self.looseClickTimer = 0

    local entries = self:scanScenes()
    if #entries == 0 then
        return self
    end

    local tCfg = self.cfg.sceneTag or {}
    local phys = tCfg.physics or {}
    local cols = tCfg.colors or {}
    local gold = tCfg.goldColors or {}
    local layout = self.cfg.layout or {}
    local padX = layout.paddingX or 58
    local padY = layout.paddingY or 54
    local tagWidth = tCfg.width or 88
    local holeInset = tCfg.holeInset or 22
    local tipInset = tCfg.tipInset or 12
    local goldFont = self.fontTagGold

    local placedBoxes = {}

    for idx, entry in ipairs(entries) do
        local tagLength, chars = self:_computeTagLength(entry.displayName)
        local tex = self:_resolveTagTexture(entry.name)
        local quad = self:_buildQuadForTag(tex, tagWidth, tagLength)

        -- Random free-form non-grid placement guaranteed to avoid bounding-box overlaps
        local anchorX, anchorY = 0, 0
        local placed = false

        if idx == 1 then
            local jx = layout.firstTagJitterX or 150
            local jy = layout.firstTagJitterY or 85
            anchorX = (love.math.random() * 2 - 1) * jx
            anchorY = -tagLength * 0.42 + (love.math.random() * 2 - 1) * jy
            placed = true
        else
            local radius = layout.spreadRadiusStart or 320
            local radiusStep = layout.spreadRadiusStep or 140
            local maxAttempts = layout.maxAttemptsPerTag or 160
            local aspectX = layout.aspectX or 1.35
            local aspectY = layout.aspectY or 0.92
            local hw = tagWidth * 0.5

            for ring = 0, 8 do
                local rMax = radius + ring * radiusStep
                local rMin = math.max(120, rMax * 0.35)
                for _ = 1, maxAttempts do
                    local ang = love.math.random() * math.pi * 2
                    local r = rMin + love.math.random() * (rMax - rMin)
                    local candX = math.cos(ang) * r * aspectX
                    local candY = math.sin(ang) * r * aspectY - tagLength * 0.35

                    local bx1 = candX - hw - padX
                    local by1 = candY - holeInset - padY
                    local bx2 = candX + hw + padX
                    local by2 = candY + (tagLength - holeInset) + padY

                    local overlaps = false
                    for _, other in ipairs(placedBoxes) do
                        if boxesOverlap(bx1, by1, bx2, by2, other[1], other[2], other[3], other[4]) then
                            overlaps = true
                            break
                        end
                    end

                    if not overlaps then
                        anchorX = candX
                        anchorY = candY
                        placed = true
                        break
                    end
                end
                if placed then
                    break
                end
            end

            if not placed then
                anchorX = (idx - 1) * (tagWidth + padX * 2 + 30)
                anchorY = -tagLength * 0.4
            end
        end

        local hw = tagWidth * 0.5
        placedBoxes[#placedBoxes + 1] = {
            anchorX - hw - padX,
            anchorY - holeInset - padY,
            anchorX + hw + padX,
            anchorY + (tagLength - holeInset) + padY
        }

        local fillCol = gold.fill or { 0.98, 0.84, 0.36, 1.0 }
        local hiCol = gold.highlight or { 1.0, 0.96, 0.72, 0.95 }
        local shCol = gold.shadow or { 0.34, 0.21, 0.04, 0.90 }
        local topPad = tCfg.topPadding or 56
        local botPad = tCfg.bottomPadding or 28

        local tag = PaperTag.new({
            id = "scene_" .. entry.name,
            label = entry.displayName,
            data = entry,
            orientation = "vertical",
            dirSign = 1,
            anchorX = anchorX,
            anchorY = anchorY,
            width = tagWidth,
            length = tagLength,
            holeInset = holeInset,
            tipInset = tipInset,
            holeRadius = tCfg.holeRadius or 7.5,
            nodes = phys.nodes or 10,
            gravity = phys.gravity or 640,
            damping = phys.damping or 2.6,
            returnStiffness = phys.returnStiffness or 0,
            cantileverStiffness = phys.cantileverStiffness or 38,
            bendStiffness = phys.bendStiffness or 0.42,
            tearDistance = phys.tearDistance or 95,
            minClosedFingers = phys.minClosedFingers or 5,
            disintegrateDuration = phys.disintegrateDuration or 0.85,
            fillColor = cols.fill or { 0.08, 0.10, 0.14, 0.92 },
            borderColor = cols.border or { 0.94, 0.78, 0.34, 0.86 },
            accentColor = cols.accent or { 0.96, 0.80, 0.36 },
            pinFillColor = cols.pinFill or { 0.11, 0.13, 0.17, 0.96 },
            pinBorderColor = cols.pinBorder or { 0.98, 0.84, 0.38, 0.94 },
            texture = tex,
            textureQuad = quad,
            renderSurfaceFn = function(w, h)
                love.graphics.setFont(goldFont)
                local nChars = math.max(1, #chars)
                local usableH = math.max(24, h - topPad - botPad)
                local step = usableH / nChars
                local fontH = goldFont:getHeight()

                -- Golden decorative border line near bottom tip
                love.graphics.setColor(fillCol[1], fillCol[2], fillCol[3], 0.45)
                love.graphics.setLineWidth(1.4)
                love.graphics.line(16, h - 16, w - 16, h - 16)

                for cIdx, ch in ipairs(chars) do
                    local cy = topPad + (cIdx - 0.5) * step - fontH * 0.5
                    love.graphics.setColor(shCol[1], shCol[2], shCol[3], shCol[4] or 0.9)
                    love.graphics.printf(ch, 1.5, cy + 2.0, w, "center")

                    love.graphics.setColor(fillCol[1], fillCol[2], fillCol[3], fillCol[4] or 1.0)
                    love.graphics.printf(ch, 0, cy, w, "center")

                    love.graphics.setColor(hiCol[1], hiCol[2], hiCol[3], 0.50)
                    love.graphics.printf(ch, -0.5, cy - 0.8, w, "center")
                end
            end
        })

        self.tags[#self.tags + 1] = tag
    end

    return self
end

function SceneSelector:getScenes()
    return self.sceneEntries
end

function SceneSelector:getTags()
    return self.tags
end

function SceneSelector:getCameraPosition()
    return self.camX, self.camY
end

function SceneSelector:isThreeFingerPanActive(hand)
    if not hand then
        return false
    end
    local nav = self.cfg.navigation or {}
    local targetCount = nav.panFingerCount or 3
    if nav.panRequireContact and (not hand:isInContact()) then
        return false
    end
    return hand:getClosedCount() == targetCount
end

function SceneSelector:mousepressed(vx, vy, button)
    if button ~= 1 or self.selectionTriggered then
        return false
    end
    local worldOffsetX = self.camX - self.virtualW * 0.5
    local worldOffsetY = self.camY - self.virtualH * 0.5
    local wx = vx + worldOffsetX
    local wy = vy + worldOffsetY

    for _, tag in ipairs(self.tags) do
        if tag:nudge(wx, wy) then
            self.looseClickTimer = 1.6
            return true
        end
    end
    return false
end

function SceneSelector:keypressed(key)
    if key == "escape" and (not self.selectionTriggered) then
        if type(self.onBackToMenu) == "function" then
            self.onBackToMenu(self)
            return true
        end
    end
    return false
end

function SceneSelector:update(dt, hand, inputLocked)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    if self.looseClickTimer > 0 then
        self.looseClickTimer = math.max(0, self.looseClickTimer - clamped)
    end

    local nav = self.cfg.navigation or {}
    local mx, my = self.virtualW * 0.5, self.virtualH * 0.5
    if hand and hand.getRawPosition then
        mx, my = hand:getRawPosition()
    elseif hand and hand.getPosition then
        mx, my = hand:getPosition()
    end

    local wantPan = (not inputLocked)
        and (not self.selectionTriggered)
        and (self.grabbedTag == nil)
        and self:isThreeFingerPanActive(hand)

    if wantPan then
        if not self.isPanning then
            self.isPanning = true
            self.prevMouseX = mx
            self.prevMouseY = my
            self.panVelX = 0
            self.panVelY = 0
        else
            local dx = mx - (self.prevMouseX or mx)
            local dy = my - (self.prevMouseY or my)
            self.prevMouseX = mx
            self.prevMouseY = my

            local speedMul = nav.panSpeed or 1.15
            local moveX = -dx * speedMul
            local moveY = -dy * speedMul
            self.camX = self.camX + moveX
            self.camY = self.camY + moveY

            local instVx = moveX / clamped
            local instVy = moveY / clamped
            local blend = clamp(clamped * 16, 0, 1)
            self.panVelX = self.panVelX + (instVx - self.panVelX) * blend
            self.panVelY = self.panVelY + (instVy - self.panVelY) * blend
        end
    else
        self.isPanning = false
        self.prevMouseX = mx
        self.prevMouseY = my

        local damp = math.exp(-(nav.panInertiaDamping or 7.5) * clamped)
        self.panVelX = self.panVelX * damp
        self.panVelY = self.panVelY * damp
        if math.abs(self.panVelX) > 1 or math.abs(self.panVelY) > 1 then
            self.camX = self.camX + self.panVelX * clamped
            self.camY = self.camY + self.panVelY * clamped
        end
    end

    local worldOffsetX = self.camX - self.virtualW * 0.5
    local worldOffsetY = self.camY - self.virtualH * 0.5

    if self.grabbedTag and (self.grabbedTag.torn or self.grabbedTag.disintegrating or inputLocked or self.isPanning) then
        if not self.grabbedTag:isGrabbed() then
            self.grabbedTag = nil
        end
    end

    for _, tag in ipairs(self.tags) do
        local canGrabThis = (not inputLocked)
            and (not self.selectionTriggered)
            and (not self.isPanning)
            and (self.grabbedTag == nil or self.grabbedTag == tag)

        tag:update(clamped, hand, {
            worldOffsetX = worldOffsetX,
            worldOffsetY = worldOffsetY,
            canGrab = canGrabThis,
            allowPush = (not inputLocked) and (not self.isPanning) and (not self.selectionTriggered),
            onTear = function(tornTag)
                self.selectionTriggered = true
                self.grabbedTag = nil
                if type(self.onSelectScene) == "function" then
                    self.onSelectScene(tornTag.data, tornTag)
                end
            end
        })

        if tag:isGrabbed() then
            self.grabbedTag = tag
        elseif self.grabbedTag == tag then
            self.grabbedTag = nil
        end
    end
end

function SceneSelector:_drawInfiniteChalkboard(worldOffsetX, worldOffsetY)
    local tex = self.chalkboardDrawable
    if not tex then
        love.graphics.setColor(0.06, 0.11, 0.09, 1)
        love.graphics.rectangle("fill", 0, 0, self.virtualW, self.virtualH)
        return
    end

    local tw, th = tex:getDimensions()
    if tw <= 0 or th <= 0 then
        return
    end

    local ox = -(worldOffsetX % tw)
    local oy = -(worldOffsetY % th)
    if ox > 0 then ox = ox - tw end
    if oy > 0 then oy = oy - th end

    love.graphics.setColor(1, 1, 1, 1)
    for x = ox, self.virtualW + tw, tw do
        for y = oy, self.virtualH + th, th do
            love.graphics.draw(tex, x, y)
        end
    end
end

function SceneSelector:draw(hand, debugMode)
    local worldOffsetX = self.camX - self.virtualW * 0.5
    local worldOffsetY = self.camY - self.virtualH * 0.5

    -- 1. Infinite chalkboard background
    self:_drawInfiniteChalkboard(worldOffsetX, worldOffsetY)

    -- 2. Hanging vertical scene tags in world space
    love.graphics.push()
    love.graphics.translate(-worldOffsetX, -worldOffsetY)

    for _, tag in ipairs(self.tags) do
        if tag ~= self.grabbedTag then
            tag:draw(debugMode)
        end
    end
    if self.grabbedTag then
        self.grabbedTag:draw(debugMode)
    end

    if #self.tags == 0 then
        love.graphics.setFont(self.fontHud)
        love.graphics.setColor(0.95, 0.85, 0.48, 0.92)
        love.graphics.printf((self.cfg.hud and self.cfg.hud.emptyText) or "", worldOffsetX, worldOffsetY + self.virtualH * 0.5 - 12, self.virtualW, "center")
    end

    love.graphics.pop()

    -- 3. Selector HUD overlay
    local hud = self.cfg.hud or {}
    local bg = hud.panelBg or { 0.04, 0.08, 0.07, 0.80 }
    local border = hud.panelBorder or { 0.76, 0.70, 0.40, 0.56 }
    local titleCol = hud.titleColor or { 0.98, 0.86, 0.42, 0.98 }
    local textCol = hud.textColor or { 0.88, 0.94, 0.90, 0.92 }
    local panCol = hud.panActiveColor or { 0.42, 0.94, 0.78, 0.96 }
    local warnCol = hud.warnColor or { 1.0, 0.84, 0.44, 0.96 }

    local boxW = 460
    local boxH = 74
    love.graphics.setColor(bg[1], bg[2], bg[3], bg[4])
    love.graphics.rectangle("fill", 22, 20, boxW, boxH, 10, 10)
    love.graphics.setColor(border[1], border[2], border[3], border[4])
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", 22, 20, boxW, boxH, 10, 10)

    love.graphics.setFont(self.fontTitle)
    love.graphics.setColor(titleCol[1], titleCol[2], titleCol[3], titleCol[4])
    love.graphics.print(hud.title or "SELECTOR DE ESCENAS", 36, 30)

    love.graphics.setFont(self.fontHud)
    local closedCount = hand and hand:getClosedCount() or 0
    local statusColor = self.isPanning and panCol or textCol
    local modeLabel = self.isPanning and "NAVEGANDO (3 dedos)" or string.format("Escenas: %d | Dedos cerrados: %d/5", #self.tags, closedCount)
    love.graphics.setColor(statusColor[1], statusColor[2], statusColor[3], statusColor[4])
    love.graphics.print(string.format("%s | Cam: (%d, %d)", modeLabel, math.floor(self.camX + 0.5), math.floor(self.camY + 0.5)), 36, 56)

    -- Bottom navigation hint
    love.graphics.setFont(self.fontSmall)
    if self.looseClickTimer > 0 then
        love.graphics.setColor(warnCol[1], warnCol[2], warnCol[3], warnCol[4])
        love.graphics.printf(hud.looseClickHint or "", 0, self.virtualH - 40, self.virtualW, "center")
    else
        love.graphics.setColor(textCol[1], textCol[2], textCol[3], 0.88)
        love.graphics.printf(hud.navHint or "", 0, self.virtualH - 40, self.virtualW, "center")
    end

    -- 4. Hand drawn above selector
    if hand then
        hand:draw(debugMode)
    end
end

return SceneSelector
