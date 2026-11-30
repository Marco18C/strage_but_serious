local Subtitles = {}
Subtitles.__index = Subtitles

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function distPointToSegmentSq(px, py, ax, ay, bx, by)
    local abx = bx - ax
    local aby = by - ay
    local apx = px - ax
    local apy = py - ay
    local abLenSq = abx * abx + aby * aby
    if abLenSq <= 1e-6 then
        return apx * apx + apy * apy, 0
    end
    local t = clamp((apx * abx + apy * aby) / abLenSq, 0, 1)
    local cx = ax + abx * t
    local cy = ay + aby * t
    local dx = px - cx
    local dy = py - cy
    return dx * dx + dy * dy, t
end

local function normalizeChoiceEntry(raw, index)
    if type(raw) == "table" then
        local id = raw.id
        if id == nil then
            id = tostring(index)
        end
        local label = raw.label or raw.text or tostring(id)
        return {
            id = id,
            label = tostring(label),
            data = raw.data
        }
    end
    local text = tostring(raw or ("Opción " .. tostring(index)))
    return {
        id = tostring(index),
        label = text,
        data = nil
    }
end

local function bakeTagLabelCanvas(label, tagW, tagH, holeInset, dirSign, font)
    local w = math.max(32, math.floor(tagW + 0.5))
    local h = math.max(20, math.floor(tagH + 0.5))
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
    love.graphics.setFont(font)

    local textPadHole = holeInset + 22
    local textPadTip = 14
    local availW = math.max(24, w - textPadHole - textPadTip)
    local textX = (dirSign >= 0) and textPadHole or textPadTip
    local align = (dirSign >= 0) and "left" or "right"
    local textH = font:getHeight()
    local textY = math.floor((h - textH) * 0.5)

    local lineW = font:getWidth(label)
    local scaleX = 1.0
    if lineW > availW and lineW > 1 then
        scaleX = availW / lineW
    end

    love.graphics.setColor(0.95, 0.97, 1.0, 0.96)
    if scaleX < 0.999 then
        local drawX = textX
        if align == "right" then
            drawX = textX + availW - lineW * scaleX
        end
        love.graphics.print(label, drawX, textY, 0, scaleX, 1.0)
    else
        love.graphics.printf(label, textX, textY, availW, align)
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

local function releaseTagResources(tag)
    if not tag then
        return
    end
    if tag.labelCanvas and tag.labelCanvas.release then
        tag.labelCanvas:release()
    end
    if tag.labelMesh and tag.labelMesh.release then
        tag.labelMesh:release()
    end
    tag.labelCanvas = nil
    tag.labelMesh = nil
end

local function releaseSessionResources(session)
    if not session or not session.tags then
        return
    end
    for _, tag in ipairs(session.tags) do
        releaseTagResources(tag)
    end
end

local function computeSpineFrames(tag)
    local nodes = tag.nodes
    local n = #nodes
    local dirSign = tag.dirSign
    local frames = tag._frames
    if not frames then
        frames = {}
        tag._frames = frames
    end

    for i = 1, n do
        local tx, ty
        if i == 1 then
            tx = nodes[2].x - nodes[1].x
            ty = nodes[2].y - nodes[1].y
        elseif i == n then
            tx = nodes[n].x - nodes[n - 1].x
            ty = nodes[n].y - nodes[n - 1].y
        else
            tx = nodes[i + 1].x - nodes[i - 1].x
            ty = nodes[i + 1].y - nodes[i - 1].y
        end
        local len = math.sqrt(tx * tx + ty * ty)
        if len > 1e-5 then
            tx = tx / len
            ty = ty / len
        else
            tx = dirSign
            ty = 0
        end

        local upX = ty * dirSign
        local upY = -tx * dirSign

        local f = frames[i]
        if not f then
            f = {}
            frames[i] = f
        end
        f.x = nodes[i].x
        f.y = nodes[i].y
        f.tx = tx
        f.ty = ty
        f.upX = upX
        f.upY = upY
    end

    return frames
end

local function buildTagRibbonGeometry(tag)
    local frames = computeSpineFrames(tag)
    local n = #tag.nodes
    local hh = tag.height * 0.5
    local holeInset = tag.holeInset
    local tipInset = tag.tipInset
    local totalLen = tag.width
    local dirSign = tag.dirSign

    local stations = tag._stations
    if not stations then
        stations = {}
        tag._stations = stations
    end

    local count = 0
    local function pushStation(x, y, upX, upY, halfH, sPos)
        count = count + 1
        local st = stations[count]
        if not st then
            st = {}
            stations[count] = st
        end
        st.topX = x + upX * halfH
        st.topY = y + upY * halfH
        st.botX = x - upX * halfH
        st.botY = y - upY * halfH
        st.u = clamp(sPos / totalLen, 0, 1)
        if dirSign < 0 then
            st.u = 1.0 - st.u
        end
    end

    local f1 = frames[1]
    local fn = frames[n]

    -- Rounded left/anchored cap behind the hole node
    local cap1 = holeInset
    local cap2 = math.max(2, holeInset - 3.5)
    local cap3 = math.max(0, holeInset - 8.0)
    pushStation(f1.x - f1.tx * cap1, f1.y - f1.ty * cap1, f1.upX, f1.upY, math.max(4, hh - 6.5), 0)
    pushStation(f1.x - f1.tx * cap2, f1.y - f1.ty * cap2, f1.upX, f1.upY, math.max(5, hh - 2.0), holeInset - cap2)
    pushStation(f1.x - f1.tx * cap3, f1.y - f1.ty * cap3, f1.upX, f1.upY, hh, holeInset - cap3)

    for i = 1, n do
        local fi = frames[i]
        pushStation(fi.x, fi.y, fi.upX, fi.upY, hh, holeInset + tag.nodes[i].restDist)
    end

    -- Rounded tip cap beyond last node
    local tipBaseS = holeInset + tag.nodes[n].restDist
    local tip1 = math.max(0, tipInset - 6.5)
    local tip2 = math.max(1, tipInset - 2.5)
    local tip3 = tipInset
    pushStation(fn.x + fn.tx * tip1, fn.y + fn.ty * tip1, fn.upX, fn.upY, hh, tipBaseS + tip1)
    pushStation(fn.x + fn.tx * tip2, fn.y + fn.ty * tip2, fn.upX, fn.upY, math.max(5, hh - 2.0), tipBaseS + tip2)
    pushStation(fn.x + fn.tx * tip3, fn.y + fn.ty * tip3, fn.upX, fn.upY, math.max(4, hh - 6.5), totalLen)

    for k = count + 1, #stations do
        stations[k] = nil
    end

    return stations, count, frames
end

function Subtitles.new(opts)
    opts = opts or {}
    local self = setmetatable({
        queue = {},
        current = nil,
        fadeDuration = opts.fadeDuration or 0.28,
        virtualW = opts.virtualW or 1280,
        virtualH = opts.virtualH or 720,
        fontSpeaker = love.graphics.newFont(15),
        fontText = love.graphics.newFont(17),
        fontHintTitle = love.graphics.newFont(13),
        fontHintItem = love.graphics.newFont(13),
        fontChoiceMeta = love.graphics.newFont(12),
        mouseTravel = 0,
        choiceSession = nil,
        disintegrateParticles = {},
        hints = {
            {
                id = "mouse",
                keyLabel = "Ratón",
                desc = "Mover el puntero de la mano",
                used = false,
                alpha = 1.0,
                holdTimer = 0.75
            },
            {
                id = "space",
                keyLabel = "Espacio",
                desc = "Bajar al plano de contacto (Eje Z)",
                used = false,
                alpha = 1.0,
                holdTimer = 0.75
            },
            {
                id = "fingers",
                keyLabel = "Q W E R T",
                desc = "Mantener para contraer cada dedo",
                used = false,
                alpha = 1.0,
                holdTimer = 0.75
            }
        }
    }, Subtitles)
    return self
end

function Subtitles:push(speaker, text, duration, opts)
    if not text or text == "" then
        return self
    end
    opts = opts or {}
    local item = {
        speaker = speaker or "Sistema",
        text = text,
        duration = math.max(0.8, duration or 3.5),
        elapsed = 0,
        accentColor = opts.accentColor or { 0.42, 0.80, 1.0 }
    }
    if not self.current then
        self.current = item
    else
        self.queue[#self.queue + 1] = item
    end
    return self
end

function Subtitles:sayNow(speaker, text, duration, opts)
    if not text or text == "" then
        return self
    end
    opts = opts or {}
    self.queue = {}
    self.current = {
        speaker = speaker or "Sistema",
        text = text,
        duration = math.max(0.8, duration or 3.5),
        elapsed = 0,
        accentColor = opts.accentColor or { 0.42, 0.80, 1.0 }
    }
    return self
end

function Subtitles:clear()
    self.queue = {}
    self.current = nil
    self:clearChoices(true)
    self.disintegrateParticles = {}
    return self
end

function Subtitles:setFingerHintLabel(label)
    for _, hint in ipairs(self.hints) do
        if hint.id == "fingers" then
            hint.keyLabel = label or "Q W E R T"
            break
        end
    end
    return self
end

function Subtitles:notifyControlUsed(id)
    for _, hint in ipairs(self.hints) do
        if hint.id == id and not hint.used then
            hint.used = true
            break
        end
    end
    return self
end

function Subtitles:notifyMouseMoved(distance)
    self.mouseTravel = self.mouseTravel + (distance or 0)
    if self.mouseTravel >= 45 then
        self:notifyControlUsed("mouse")
    end
    return self
end

function Subtitles:getCurrent()
    return self.current
end

function Subtitles:getQueueLength()
    return #self.queue + (self.current and 1 or 0)
end

function Subtitles:hasActiveChoices()
    return self.choiceSession ~= nil and self.choiceSession.state == "active"
end

function Subtitles:isChoiceVisible()
    return self.choiceSession ~= nil or #self.disintegrateParticles > 0
end

function Subtitles:isChoiceGrabbed()
    return self.choiceSession ~= nil
        and self.choiceSession.state == "active"
        and self.choiceSession.grabbedTag ~= nil
end

function Subtitles:releaseChoiceGrab()
    if self.choiceSession and self.choiceSession.grabbedTag then
        self.choiceSession.grabbedTag.grabNodeIndex = nil
        self.choiceSession.grabbedTag.tearRatio = 0
        self.choiceSession.grabbedTag.tensionStretch = 0
        self.choiceSession.grabbedTag = nil
    end
    return self
end

function Subtitles:getChoiceState()
    local s = self.choiceSession
    if not s then
        return {
            active = false,
            state = "idle",
            remainingTime = 0,
            timeout = 0,
            grabbedId = nil,
            hoveredId = nil,
            tearRatio = 0,
            choiceCount = 0
        }
    end
    local grabbed = s.grabbedTag
    return {
        active = (s.state == "active"),
        state = s.state,
        outcome = s.outcome,
        remainingTime = s.remainingTime or 0,
        timeout = s.timeout or 0,
        grabbedId = grabbed and grabbed.choice.id or nil,
        hoveredId = s.hoveredTag and s.hoveredTag.choice.id or nil,
        tearRatio = grabbed and (grabbed.tearRatio or 0) or 0,
        choiceCount = #s.tags,
        triggerTimeoutOnEmptyClick = s.triggerTimeoutOnEmptyClick
    }
end

function Subtitles:_spawnPaperParticle(x, y, vx, vy, w, h, accent, life)
    local pList = self.disintegrateParticles
    pList[#pList + 1] = {
        x = x,
        y = y,
        vx = vx,
        vy = vy,
        w = w,
        h = h,
        rot = love.math.random() * math.pi * 2,
        vrot = (love.math.random() * 2 - 1) * 5.2,
        life = life or (0.45 + love.math.random() * 0.45),
        maxLife = life or (0.45 + love.math.random() * 0.45),
        flutterPhase = love.math.random() * math.pi * 2,
        flutterFreq = 6.0 + love.math.random() * 6.0,
        flutterAmp = 14.0 + love.math.random() * 22.0,
        drag = 2.1 + love.math.random() * 1.4,
        accent = accent,
        hasAccentEdge = (love.math.random() < 0.65)
    }
end

function Subtitles:_emitTearBurst(tag, dirX, dirY)
    local hole = tag.nodes[1]
    local accent = tag.accentColor
    local len = math.sqrt(dirX * dirX + dirY * dirY)
    local nx = (len > 1e-4) and (dirX / len) or tag.dirSign
    local ny = (len > 1e-4) and (dirY / len) or 0

    for _ = 1, 16 do
        local spread = (love.math.random() * 2 - 1) * 1.45
        local cs = math.cos(spread)
        local sn = math.sin(spread)
        local vxDir = nx * cs - ny * sn
        local vyDir = nx * sn + ny * cs
        local spd = 55 + love.math.random() * 155
        self:_spawnPaperParticle(
            hole.x + (love.math.random() * 2 - 1) * 8,
            hole.y + (love.math.random() * 2 - 1) * 8,
            vxDir * spd,
            vyDir * spd,
            5 + love.math.random() * 7,
            3 + love.math.random() * 5,
            accent,
            0.48 + love.math.random() * 0.42
        )
    end
end

function Subtitles:_emitTagDisintegrateShards(tag, count, extraVx, extraVy)
    local nodes = tag.nodes
    local n = #nodes
    local hh = tag.height * 0.45
    local accent = tag.accentColor
    local evx = extraVx or 0
    local evy = extraVy or 0
    for _ = 1, count do
        local idx = love.math.random(1, n)
        local node = nodes[idx]
        local px = node.x + (love.math.random() * 2 - 1) * 12
        local py = node.y + (love.math.random() * 2 - 1) * hh
        local ang = love.math.random() * math.pi * 2
        local spd = 22 + love.math.random() * 88
        self:_spawnPaperParticle(
            px,
            py,
            math.cos(ang) * spd + evx,
            math.sin(ang) * spd + evy,
            6 + love.math.random() * 10,
            4 + love.math.random() * 7,
            accent,
            0.42 + love.math.random() * 0.50
        )
    end
end

function Subtitles:_emitBoxDisintegrateShards(session, count)
    local bx = session.boxX
    local by = session.boxY
    local bw = session.boxW
    local bh = session.boxH
    local accent = session.accentColor
    local cx = bx + bw * 0.5
    local cy = by + bh * 0.5

    for _ = 1, count do
        local px = bx + love.math.random() * bw
        local py = by + love.math.random() * bh
        local dx = px - cx
        local dy = py - cy
        local d = math.sqrt(dx * dx + dy * dy)
        local nx = (d > 1e-4) and (dx / d) or (love.math.random() * 2 - 1)
        local ny = (d > 1e-4) and (dy / d) or (love.math.random() * 2 - 1)
        local spd = 18 + love.math.random() * 75
        self:_spawnPaperParticle(
            px,
            py,
            nx * spd + (love.math.random() * 2 - 1) * 28,
            ny * spd + (love.math.random() * 2 - 1) * 28,
            7 + love.math.random() * 12,
            4 + love.math.random() * 8,
            accent,
            0.45 + love.math.random() * 0.52
        )
    end
end

function Subtitles:_beginDisintegration(session, outcome)
    if (not session) or session.state == "disintegrating" then
        return
    end
    session.state = "disintegrating"
    session.outcome = outcome or "cancelled"
    session.disintegrateElapsed = 0
    session.shardAccum = 0
    self:releaseChoiceGrab()

    self:_emitBoxDisintegrateShards(session, 26)
    for _, tag in ipairs(session.tags) do
        tag.detached = true
        if not tag.torn then
            self:_emitTagDisintegrateShards(tag, 12, tag.dirSign * 26, (love.math.random() * 2 - 1) * 18)
            for _, node in ipairs(tag.nodes) do
                node.oldX = node.x - tag.dirSign * (0.35 + love.math.random() * 0.5)
                node.oldY = node.y - (love.math.random() * 2 - 1) * 0.45
            end
        end
    end
end

function Subtitles:_tearChoiceTag(tag, tagIndex, gx, gy, pullDx, pullDy)
    local session = self.choiceSession
    if (not session) or session.state ~= "active" or tag.torn then
        return
    end

    tag.torn = true
    tag.detached = true
    tag.tearRatio = 1.0
    session.selectedIndex = tagIndex
    session.grabbedTag = nil
    tag.grabNodeIndex = nil

    local len = math.sqrt(pullDx * pullDx + pullDy * pullDy)
    local dirX = (len > 1e-4) and (pullDx / len) or tag.dirSign
    local dirY = (len > 1e-4) and (pullDy / len) or 0

    -- Give the torn strip a crisp zero-gravity release impulse
    for i, node in ipairs(tag.nodes) do
        local weight = 0.65 + 0.35 * (i / #tag.nodes)
        node.oldX = node.x - dirX * (2.6 * weight)
        node.oldY = node.y - dirY * (2.6 * weight)
    end

    self:_emitTearBurst(tag, dirX, dirY)
    self:_emitTagDisintegrateShards(tag, 16, dirX * 95, dirY * 95)
    self:_beginDisintegration(session, "selected")

    local cb = session.onSelect
    local choicePayload = tag.choice
    if type(cb) == "function" then
        cb(choicePayload, tagIndex)
    end
end

function Subtitles:_triggerChoiceTimeout(reason)
    local session = self.choiceSession
    if (not session) or session.state ~= "active" then
        return
    end

    local resolvedReason = reason or "timeout"
    self:_beginDisintegration(session, resolvedReason)

    local cb = session.onTimeout
    if type(cb) == "function" then
        cb(resolvedReason)
    end
end

function Subtitles:showChoices(options)
    options = options or {}
    local rawChoices = options.choices or {}
    if #rawChoices == 0 then
        return self
    end

    if self.choiceSession then
        releaseSessionResources(self.choiceSession)
        self.choiceSession = nil
    end

    local vw = options.virtualW or self.virtualW or 1280
    local vh = options.virtualH or self.virtualH or 720
    self.virtualW = vw
    self.virtualH = vh

    local normalized = {}
    local maxLabelW = 0
    for i, raw in ipairs(rawChoices) do
        local entry = normalizeChoiceEntry(raw, i)
        normalized[i] = entry
        local lw = self.fontText:getWidth(entry.label)
        if lw > maxLabelW then
            maxLabelW = lw
        end
    end

    local anchorSide = (options.anchorSide == "left") and "left" or "right"
    local dirSign = (anchorSide == "left") and -1 or 1
    local holeInset = options.holeInset or 18
    local tipInset = options.tipInset or 10
    local tagHeight = math.max(30, options.tagHeight or 38)
    local tagSpacing = math.max(6, options.tagSpacing or 12)
    local tagWidth = options.tagWidth or clamp(math.ceil(maxLabelW + holeInset + 46), 228, 340)
    local numNodes = math.max(5, math.floor(options.nodesPerTag or 10))

    local count = #normalized
    local rowsHeight = count * tagHeight + math.max(0, count - 1) * tagSpacing
    local boxW = options.boxWidth or 510
    local boxH = math.max(options.minBoxHeight or 116, rowsHeight + 28)
    local attachGap = 8
    local totalGroupW = boxW + attachGap + tagWidth

    local groupLeft = clamp((vw - totalGroupW) * 0.5, 24, math.max(24, vw - totalGroupW - 24))
    local boxX
    local anchorX
    if dirSign > 0 then
        boxX = groupLeft
        anchorX = boxX + boxW + attachGap
    else
        boxX = groupLeft + tagWidth + attachGap
        anchorX = boxX - attachGap
    end

    local bottomMargin = options.bottomMargin or 54
    local boxY = vh - boxH - bottomMargin

    local accentColor = options.accentColor or (self.current and self.current.accentColor) or { 0.42, 0.80, 1.0 }
    local speaker = options.speaker or (self.current and self.current.speaker) or "Decisión"
    local prompt = options.prompt or options.text or (self.current and self.current.text)
        or "Agarra una etiqueta con la mano completa y tira para arrancarla."

    local timeoutVal = tonumber(options.timeout) or 0
    if timeoutVal < 0 then
        timeoutVal = 0
    end

    local tags = {}
    local rowsTop = boxY + (boxH - rowsHeight) * 0.5
    local spineLen = math.max(40, tagWidth - holeInset - tipInset)
    local segLen = spineLen / (numNodes - 1)

    for i, entry in ipairs(normalized) do
        local anchorY = rowsTop + (i - 1) * (tagHeight + tagSpacing) + tagHeight * 0.5
        local nodes = {}
        for nIdx = 1, numNodes do
            local restDist = (nIdx - 1) * segLen
            local nx = anchorX + dirSign * restDist
            local ny = anchorY
            nodes[nIdx] = {
                x = nx,
                y = ny,
                oldX = nx,
                oldY = ny,
                restDist = restDist
            }
        end

        local labelCanvas = bakeTagLabelCanvas(entry.label, tagWidth, tagHeight, holeInset, dirSign, self.fontText)
        local stationCount = numNodes + 6
        local meshVerts = {}
        for k = 1, stationCount * 2 do
            meshVerts[k] = { 0, 0, 0, 0, 1, 1, 1, 1 }
        end
        local labelMesh = love.graphics.newMesh(meshVerts, "strip", "stream")
        labelMesh:setTexture(labelCanvas)

        tags[i] = {
            index = i,
            choice = entry,
            anchorX = anchorX,
            anchorY = anchorY,
            pinX = anchorX,
            pinY = anchorY,
            dirSign = dirSign,
            width = tagWidth,
            height = tagHeight,
            holeInset = holeInset,
            tipInset = tipInset,
            holeRadius = options.holeRadius or 6.5,
            segLen = segLen,
            nodes = nodes,
            damping = options.damping or 11.5,
            returnStiffness = options.returnStiffness or 115,
            cantileverStiffness = options.cantileverStiffness or 165,
            bendStiffness = clamp(options.bendStiffness or 0.36, 0.05, 0.85),
            accentColor = (entry.data and entry.data.accentColor) or accentColor,
            labelCanvas = labelCanvas,
            labelMesh = labelMesh,
            meshVerts = meshVerts,
            grabNodeIndex = nil,
            tearRatio = 0,
            tensionStretch = 0,
            torn = false,
            detached = false,
            hoverGlow = 0,
            looseClickFlash = 0
        }
    end

    self.choiceSession = {
        state = "active",
        outcome = nil,
        speaker = speaker,
        prompt = prompt,
        accentColor = accentColor,
        anchorSide = anchorSide,
        dirSign = dirSign,
        boxX = boxX,
        boxY = boxY,
        boxW = boxW,
        boxH = boxH,
        attachGap = attachGap,
        tags = tags,
        onSelect = options.onSelect,
        onTimeout = options.onTimeout,
        timeout = timeoutVal,
        remainingTime = timeoutVal,
        triggerTimeoutOnEmptyClick = (options.triggerTimeoutOnEmptyClick == true),
        tearDistance = math.max(24, options.tearDistance or 90),
        minClosedFingers = math.max(1, options.minClosedFingers or 5),
        disintegrateDuration = math.max(0.25, options.disintegrateDuration or 0.85),
        disintegrateElapsed = 0,
        openElapsed = 0,
        shardAccum = 0,
        grabbedTag = nil,
        hoveredTag = nil,
        selectedIndex = nil,
        hintMessage = options.hintMessage or "Mano completa (Espacio + dedos) para agarrar y arrancar"
    }

    return self
end

function Subtitles:cancelChoices(disintegrate)
    local session = self.choiceSession
    if not session then
        return self
    end
    if disintegrate then
        self:_beginDisintegration(session, "cancelled")
    else
        releaseSessionResources(session)
        self.choiceSession = nil
    end
    return self
end

function Subtitles:clearChoices(immediate)
    return self:cancelChoices(not immediate)
end

function Subtitles:_hitTestTag(tag, px, py, extraRadius)
    local nodes = tag.nodes
    local n = #nodes
    local pad = tag.height * 0.5 + (extraRadius or 0)
    local padSq = pad * pad
    local bestDistSq = math.huge
    local bestNodeIdx = 2

    for i = 1, n - 1 do
        local dSq, t = distPointToSegmentSq(px, py, nodes[i].x, nodes[i].y, nodes[i + 1].x, nodes[i + 1].y)
        if dSq < bestDistSq then
            bestDistSq = dSq
            bestNodeIdx = (t < 0.5) and i or (i + 1)
        end
    end

    if bestDistSq <= padSq then
        return true, clamp(bestNodeIdx, 2, n), math.sqrt(bestDistSq)
    end
    return false, nil, math.huge
end

function Subtitles:_findHitTag(px, py, extraRadius)
    local session = self.choiceSession
    if not session then
        return nil, nil
    end
    local bestTag = nil
    local bestNodeIdx = nil
    local bestDist = math.huge

    for _, tag in ipairs(session.tags) do
        if not tag.torn then
            local hit, nodeIdx, dist = self:_hitTestTag(tag, px, py, extraRadius)
            if hit and dist < bestDist then
                bestTag = tag
                bestNodeIdx = nodeIdx
                bestDist = dist
            end
        end
    end

    return bestTag, bestNodeIdx, bestDist
end

function Subtitles:_isPointInChoiceBox(px, py, pad)
    local session = self.choiceSession
    if not session then
        return false
    end
    local p = pad or 0
    return px >= (session.boxX - p)
        and px <= (session.boxX + session.boxW + p)
        and py >= (session.boxY - p)
        and py <= (session.boxY + session.boxH + p)
end

function Subtitles:mousepressed(vx, vy, button)
    local session = self.choiceSession
    if (not session) or session.state ~= "active" then
        return false
    end
    if button ~= 1 then
        return false
    end

    -- Loose click on a tag never selects it: nudge it physically and flash hint
    local hitTag, hitNodeIdx = self:_findHitTag(vx, vy, 10)
    if hitTag then
        local node = hitTag.nodes[hitNodeIdx]
        if node then
            local pushY = ((vy >= node.y) and -1 or 1) * 1.4
            node.oldY = node.y - pushY
            node.oldX = node.x - hitTag.dirSign * 0.45
        end
        hitTag.looseClickFlash = 0.65
        return true
    end

    -- Clicking inside the subtitle question box is not considered empty space
    if self:_isPointInChoiceBox(vx, vy, 6) then
        return true
    end

    -- Empty space click while waiting
    if session.triggerTimeoutOnEmptyClick and session.grabbedTag == nil then
        self:_triggerChoiceTimeout("empty_click")
        return true
    end

    return false
end

function Subtitles:handleEmptyClick(vx, vy, button)
    return self:mousepressed(vx, vy, button or 1)
end

function Subtitles:_applyHandPushToTag(tag, hand, subDt)
    if (not hand) or (not hand:isInContact()) or tag.torn then
        return
    end
    local cx, cy = hand:getContactPoint()
    local hvx, hvy = hand:getVelocity()
    local pushRadius = tag.height * 0.5 + 18
    local pushRadiusSq = pushRadius * pushRadius

    local points = { { x = cx, y = cy } }
    if hand.fingerOrder and hand.getFingerTip and hand.isFingerActive then
        for _, key in ipairs(hand.fingerOrder) do
            if hand:isFingerActive(key) then
                local tx, ty = hand:getFingerTip(key)
                points[#points + 1] = { x = tx, y = ty }
            end
        end
    end

    local nodes = tag.nodes
    for i = 2, #nodes do
        local node = nodes[i]
        for _, pt in ipairs(points) do
            local dx = node.x - pt.x
            local dy = node.y - pt.y
            local distSq = dx * dx + dy * dy
            if distSq < pushRadiusSq then
                local dist = math.sqrt(distSq)
                local falloff = 1.0 - (dist / pushRadius)
                local nx, ny
                if dist > 1e-4 then
                    nx = dx / dist
                    ny = dy / dist
                else
                    nx = 0
                    ny = -1
                end
                local repel = falloff * 240 * subDt * subDt
                local dragX = clamp(hvx * subDt * 0.22 * falloff, -5, 5)
                local dragY = clamp(hvy * subDt * 0.22 * falloff, -5, 5)
                node.x = node.x + nx * repel + dragX
                node.y = node.y + ny * repel + dragY
            end
        end
    end
end

function Subtitles:_stepTagPhysics(tag, session, hand, dt)
    local nodes = tag.nodes
    local n = #nodes
    local substeps = 2
    local subDt = dt / substeps
    local isGrabbed = (session.state == "active" and session.grabbedTag == tag and not tag.torn)

    local gx, gy = nil, nil
    if isGrabbed and hand then
        if hand.getGrabPoint then
            gx, gy = hand:getGrabPoint()
        else
            gx, gy = hand:getPosition()
        end
    end

    for _ = 1, substeps do
        -- 1. Zero-gravity Verlet velocity integration + cardstock restoring forces
        local dampRate = tag.detached and 2.8 or tag.damping
        local damp = math.exp(-dampRate * subDt)
        local grabScale = isGrabbed and 0.14 or 1.0
        local globalK = tag.detached and 0 or (tag.returnStiffness * grabScale)
        local cantileverK = tag.detached and 26 or (tag.cantileverStiffness * grabScale)
        local dtSq = subDt * subDt

        for i = 1, n do
            local node = nodes[i]
            local vx = (node.x - node.oldX) * damp
            local vy = (node.y - node.oldY) * damp

            local spdSq = vx * vx + vy * vy
            if spdSq > 784 then
                local sc = 28 / math.sqrt(spdSq)
                vx = vx * sc
                vy = vy * sc
            end

            local ax = 0
            local ay = 0 -- Zero gravity

            if i >= 2 then
                local prev = nodes[i - 1]
                local rootWeight = 1.0 - 0.35 * ((i - 2) / math.max(1, n - 2))
                local localTargetX = prev.x + tag.dirSign * tag.segLen
                local localTargetY = prev.y
                ax = ax + (localTargetX - node.x) * (cantileverK * rootWeight)
                ay = ay + (localTargetY - node.y) * (cantileverK * rootWeight)

                if globalK > 0 then
                    local restX = tag.anchorX + tag.dirSign * node.restDist
                    local restY = tag.anchorY
                    ax = ax + (restX - node.x) * globalK
                    ay = ay + (restY - node.y) * globalK
                end
            end

            node.oldX = node.x
            node.oldY = node.y
            node.x = node.x + vx + ax * dtSq
            node.y = node.y + vy + ay * dtSq
        end

        -- 2. Passive brush/push interaction when hand is in contact without grabbing this tag
        if session.state == "active" and (not isGrabbed) and session.grabbedTag == nil then
            self:_applyHandPushToTag(tag, hand, subDt)
        end

        -- 3. Active full-hand grab & tear tension evaluation
        local pinX = tag.anchorX
        local pinY = tag.anchorY
        local grabNodeIdx = nil

        if isGrabbed and gx and gy then
            grabNodeIdx = clamp(tag.grabNodeIndex or n, 2, n)
            local grabNode = nodes[grabNodeIdx]
            local dx = gx - tag.anchorX
            local dy = gy - tag.anchorY
            local dAnchor = math.sqrt(dx * dx + dy * dy)
            local tensionStretch = math.max(0, dAnchor - grabNode.restDist)
            local tearRatio = clamp(tensionStretch / session.tearDistance, 0, 1)

            tag.tensionStretch = tensionStretch
            tag.tearRatio = tearRatio

            if tensionStretch >= session.tearDistance then
                self:_tearChoiceTag(tag, tag.index, gx, gy, dx, dy)
                return
            end

            local yieldDist = math.min(14, tensionStretch * 0.16)
            if dAnchor > 1e-4 then
                local ux = dx / dAnchor
                local uy = dy / dAnchor
                pinX = tag.anchorX + ux * yieldDist
                pinY = tag.anchorY + uy * yieldDist

                local targetX = gx
                local targetY = gy
                if dAnchor > grabNode.restDist then
                    local visualStretch = math.min(tensionStretch * 0.45, session.tearDistance * 0.48)
                    local visualR = grabNode.restDist + visualStretch
                    targetX = tag.anchorX + ux * visualR
                    targetY = tag.anchorY + uy * visualR
                end

                if tearRatio > 0.65 then
                    local jitter = (tearRatio - 0.65) * 4.2
                    targetX = targetX + (love.math.random() * 2 - 1) * jitter
                    targetY = targetY + (love.math.random() * 2 - 1) * jitter
                end

                grabNode.x = lerp(grabNode.x, targetX, 0.72)
                grabNode.y = lerp(grabNode.y, targetY, 0.72)
                if grabNodeIdx > 2 then
                    local prevN = nodes[grabNodeIdx - 1]
                    prevN.x = lerp(prevN.x, targetX - ux * tag.segLen, 0.16)
                    prevN.y = lerp(prevN.y, targetY - uy * tag.segLen, 0.16)
                end
                if grabNodeIdx < n then
                    local nextN = nodes[grabNodeIdx + 1]
                    nextN.x = lerp(nextN.x, targetX + ux * tag.segLen, 0.16)
                    nextN.y = lerp(nextN.y, targetY + uy * tag.segLen, 0.16)
                end
            else
                grabNode.x = lerp(grabNode.x, gx, 0.72)
                grabNode.y = lerp(grabNode.y, gy, 0.72)
            end
        else
            tag.tensionStretch = 0
            tag.tearRatio = lerp(tag.tearRatio or 0, 0, clamp(subDt * 14, 0, 1))
        end

        tag.pinX = pinX
        tag.pinY = pinY

        -- 4. Structural distance + cardstock bending constraint relaxation
        local effectiveSegLen = tag.segLen * (1.0 + 0.12 * (tag.tearRatio or 0))
        local bendLen = effectiveSegLen * 2.0
        local bendK = tag.bendStiffness

        for _ = 1, 6 do
            if not tag.detached then
                nodes[1].x = pinX
                nodes[1].y = pinY
            end

            for i = 1, n - 1 do
                local a = nodes[i]
                local b = nodes[i + 1]
                local dx = b.x - a.x
                local dy = b.y - a.y
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist > 1e-5 then
                    local diff = (dist - effectiveSegLen) / dist
                    local wA = (i == 1 and not tag.detached) and 0.0 or 0.5
                    local wB = (i == 1 and not tag.detached) and 1.0 or 0.5
                    if grabNodeIdx == i and wA > 0 then
                        wA = 0.2
                        wB = 0.8
                    elseif grabNodeIdx == (i + 1) and wA > 0 then
                        wA = 0.8
                        wB = 0.2
                    end
                    a.x = a.x + dx * diff * wA
                    a.y = a.y + dy * diff * wA
                    b.x = b.x - dx * diff * wB
                    b.y = b.y - dy * diff * wB
                end
            end

            -- 2-hop bending constraint for smooth cardstock curvature
            for i = 1, n - 2 do
                local a = nodes[i]
                local b = nodes[i + 2]
                local dx = b.x - a.x
                local dy = b.y - a.y
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist > 1e-5 then
                    local diff = (dist - bendLen) / dist
                    local corr = diff * bendK
                    local wA = (i == 1 and not tag.detached) and 0.0 or 0.5
                    local wB = (i == 1 and not tag.detached) and 1.0 or 0.5
                    a.x = a.x + dx * corr * wA
                    a.y = a.y + dy * corr * wA
                    b.x = b.x - dx * corr * wB
                    b.y = b.y - dy * corr * wB
                end
            end
        end

        if not tag.detached then
            nodes[1].x = pinX
            nodes[1].y = pinY
        end
    end
end

function Subtitles:_updateDisintegrateParticles(dt)
    local pList = self.disintegrateParticles
    for i = #pList, 1, -1 do
        local p = pList[i]
        p.life = p.life - dt
        if p.life <= 0 then
            table.remove(pList, i)
        else
            local damp = math.exp(-p.drag * dt)
            p.vx = p.vx * damp
            p.vy = p.vy * damp
            p.flutterPhase = p.flutterPhase + p.flutterFreq * dt
            local flutterX = math.cos(p.flutterPhase) * p.flutterAmp * dt
            local flutterY = math.sin(p.flutterPhase * 0.8) * p.flutterAmp * 0.65 * dt
            p.x = p.x + p.vx * dt + flutterX
            p.y = p.y + p.vy * dt + flutterY
            p.rot = p.rot + p.vrot * dt
        end
    end
end

function Subtitles:_updateChoiceSession(dt, hand)
    local session = self.choiceSession
    if not session then
        return
    end

    session.openElapsed = session.openElapsed + dt

    if session.state == "active" then
        -- Countdown timer
        if session.timeout > 0 then
            session.remainingTime = math.max(0, session.remainingTime - dt)
            if session.remainingTime <= 0 then
                self:_triggerChoiceTimeout("timeout")
                if self.choiceSession ~= session then
                    return
                end
            end
        end
    end

    if session.state == "active" then
        -- Hover & full-hand grab detection
        local canFullGrab = false
        local grabX, grabY = nil, nil
        if hand then
            if hand.isFullHandGrabbing then
                canFullGrab = hand:isFullHandGrabbing(session.minClosedFingers)
            else
                canFullGrab = hand:isInContact()
                    and (not hand:isPositionConstrained())
                    and (hand:getClosedCount() >= session.minClosedFingers)
            end
            if hand.getGrabPoint then
                grabX, grabY = hand:getGrabPoint()
            else
                grabX, grabY = hand:getPosition()
            end
        end

        if grabX and grabY then
            local hoverTag = self:_findHitTag(grabX, grabY, 16)
            session.hoveredTag = hoverTag
        else
            session.hoveredTag = nil
        end

        if not canFullGrab then
            if session.grabbedTag then
                session.grabbedTag.grabNodeIndex = nil
                session.grabbedTag = nil
            end
        else
            if not session.grabbedTag and grabX and grabY then
                local hitTag, hitNodeIdx = self:_findHitTag(grabX, grabY, 18)
                if hitTag then
                    session.grabbedTag = hitTag
                    hitTag.grabNodeIndex = hitNodeIdx
                end
            end
        end

        for _, tag in ipairs(session.tags) do
            local targetHover = ((session.hoveredTag == tag) or (session.grabbedTag == tag)) and 1 or 0
            tag.hoverGlow = lerp(tag.hoverGlow, targetHover, clamp(dt * 12, 0, 1))
            if tag.looseClickFlash > 0 then
                tag.looseClickFlash = math.max(0, tag.looseClickFlash - dt)
            end
            self:_stepTagPhysics(tag, session, hand, dt)
            if self.choiceSession ~= session then
                return
            end
            if session.state ~= "active" then
                break
            end
        end
    elseif session.state == "disintegrating" then
        session.disintegrateElapsed = session.disintegrateElapsed + dt
        local progress = clamp(session.disintegrateElapsed / session.disintegrateDuration, 0, 1)

        -- Continue drifting physics for all detached tags while dissolving
        for _, tag in ipairs(session.tags) do
            self:_stepTagPhysics(tag, session, nil, dt)
        end

        -- Emit continuous paper erosion shards during first 65% of disintegration
        if progress < 0.65 then
            session.shardAccum = session.shardAccum + dt
            while session.shardAccum >= 0.055 do
                session.shardAccum = session.shardAccum - 0.055
                self:_emitBoxDisintegrateShards(session, 4)
                for _, tag in ipairs(session.tags) do
                    self:_emitTagDisintegrateShards(tag, 2, 0, 0)
                end
            end
        end

        if session.disintegrateElapsed >= session.disintegrateDuration then
            releaseSessionResources(session)
            self.choiceSession = nil
        end
    end
end

function Subtitles:update(dt, hand, virtualW, virtualH)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    if virtualW then
        self.virtualW = virtualW
    end
    if virtualH then
        self.virtualH = virtualH
    end

    self:_updateDisintegrateParticles(clamped)
    self:_updateChoiceSession(clamped, hand)

    local pauseNormalSubs = (self.choiceSession ~= nil and self.choiceSession.state == "active")
    if self.current and not pauseNormalSubs then
        self.current.elapsed = self.current.elapsed + clamped
        if self.current.elapsed >= self.current.duration then
            if #self.queue > 0 then
                self.current = table.remove(self.queue, 1)
            else
                self.current = nil
            end
        end
    end

    for _, hint in ipairs(self.hints) do
        if hint.used and hint.alpha > 0 then
            if hint.holdTimer > 0 then
                hint.holdTimer = hint.holdTimer - clamped
            else
                hint.alpha = math.max(0, hint.alpha - clamped * 1.45)
            end
        end
    end
end

function Subtitles:drawHints(x, y)
    local visibleCount = 0
    local maxAlpha = 0
    for _, hint in ipairs(self.hints) do
        if hint.alpha > 0.01 then
            visibleCount = visibleCount + 1
            if hint.alpha > maxAlpha then
                maxAlpha = hint.alpha
            end
        end
    end
    if visibleCount == 0 then
        return
    end

    local bx = x or 24
    local by = y or 22
    local boxW = 344
    local rowH = 26
    local headerH = 28
    local boxH = headerH + visibleCount * rowH + 10

    love.graphics.setColor(0.06, 0.08, 0.12, 0.78 * maxAlpha)
    love.graphics.rectangle("fill", bx, by, boxW, boxH, 10, 10)
    love.graphics.setColor(0.36, 0.56, 0.78, 0.55 * maxAlpha)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", bx, by, boxW, boxH, 10, 10)

    love.graphics.setFont(self.fontHintTitle)
    love.graphics.setColor(0.75, 0.88, 1.0, 0.92 * maxAlpha)
    love.graphics.print("Controles iniciales (se ocultan al usar)", bx + 12, by + 8)

    local cy = by + headerH + 2
    love.graphics.setFont(self.fontHintItem)
    for _, hint in ipairs(self.hints) do
        if hint.alpha > 0.01 then
            local a = hint.alpha
            local badgeColor = hint.used and { 0.25, 0.78, 0.52 } or { 0.30, 0.56, 0.88 }
            love.graphics.setColor(badgeColor[1], badgeColor[2], badgeColor[3], 0.28 * a)
            love.graphics.rectangle("fill", bx + 12, cy, 86, 20, 5, 5)
            love.graphics.setColor(badgeColor[1], badgeColor[2], badgeColor[3], 0.85 * a)
            love.graphics.rectangle("line", bx + 12, cy, 86, 20, 5, 5)

            love.graphics.setColor(0.95, 0.98, 1.0, a)
            love.graphics.printf(hint.keyLabel, bx + 12, cy + 3, 86, "center")

            local textColor = hint.used and { 0.55, 0.95, 0.72 } or { 0.86, 0.90, 0.96 }
            love.graphics.setColor(textColor[1], textColor[2], textColor[3], a)
            love.graphics.print(hint.used and (hint.desc .. " [OK]") or hint.desc, bx + 108, cy + 3)

            cy = cy + rowH
        end
    end
end

function Subtitles:drawSubtitleBox(virtualW, virtualH)
    if not self.current then
        return
    end
    if self.choiceSession ~= nil then
        return
    end

    local vw = virtualW or self.virtualW or 1280
    local vh = virtualH or self.virtualH or 720
    local sub = self.current
    local fade = self.fadeDuration
    local alpha = 1.0

    if sub.elapsed < fade then
        alpha = clamp(sub.elapsed / fade, 0, 1)
    elseif sub.duration - sub.elapsed < fade then
        alpha = clamp((sub.duration - sub.elapsed) / fade, 0, 1)
    end

    local boxW = 780
    local boxH = 74
    local bx = (vw - boxW) * 0.5
    local by = vh - boxH - 54
    local accent = sub.accentColor

    love.graphics.setColor(0.05, 0.07, 0.11, 0.86 * alpha)
    love.graphics.rectangle("fill", bx, by, boxW, boxH, 12, 12)

    love.graphics.setColor(accent[1], accent[2], accent[3], 0.72 * alpha)
    love.graphics.setLineWidth(1.8)
    love.graphics.rectangle("line", bx, by, boxW, boxH, 12, 12)

    -- Left accent bar
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.9 * alpha)
    love.graphics.rectangle("fill", bx + 10, by + 12, 4, boxH - 24, 2, 2)

    love.graphics.setFont(self.fontSpeaker)
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.98 * alpha)
    love.graphics.print(sub.speaker, bx + 24, by + 11)

    love.graphics.setFont(self.fontText)
    love.graphics.setColor(0.95, 0.97, 1.0, 0.96 * alpha)
    love.graphics.printf(sub.text, bx + 24, by + 35, boxW - 44, "left")
end

function Subtitles:_drawPaperTag(tag, session, alpha, debugMode)
    if alpha <= 0.01 then
        return
    end

    local stations, stCount, frames = buildTagRibbonGeometry(tag)
    local holeNode = tag.nodes[1]
    local holeR = tag.holeRadius
    local accent = tag.accentColor
    local tearRatio = tag.tearRatio or 0
    local hover = tag.hoverGlow or 0

    -- Compute border color matching subtitle aesthetic, brightening on hover/tension
    local borderR = lerp(accent[1], 1.0, tearRatio * 0.55 + hover * 0.18)
    local borderG = lerp(accent[2], 0.88, tearRatio * 0.45 + hover * 0.12)
    local borderB = lerp(accent[3], 0.52, tearRatio * 0.55)
    local borderA = clamp((0.72 + hover * 0.22 + tearRatio * 0.24), 0, 1) * alpha

    -- Punch transparent circular hole via stencil while drawing the paper fill & curved text
    love.graphics.stencil(function()
        love.graphics.circle("fill", holeNode.x, holeNode.y, holeR)
    end, "replace", 1, false)
    love.graphics.setStencilTest("equal", 0)

    -- Paper body fill (exact same fill tone as drawSubtitleBox)
    local fillBoost = hover * 0.03 + tearRatio * 0.04 + (tag.looseClickFlash or 0) * 0.06
    love.graphics.setColor(0.05 + fillBoost, 0.07 + fillBoost, 0.11 + fillBoost * 1.4, 0.86 * alpha)
    for k = 1, stCount - 1 do
        local a = stations[k]
        local b = stations[k + 1]
        love.graphics.polygon("fill", a.topX, a.topY, b.topX, b.topY, b.botX, b.botY, a.botX, a.botY)
    end

    -- Subtle inner accent bar near the hole (mirroring subtitle box left accent bar)
    local f1 = frames[1]
    local barDist = holeR + 6.5
    local barX = f1.x + f1.tx * barDist
    local barY = f1.y + f1.ty * barDist
    local barHalfH = tag.height * 0.5 - 8
    love.graphics.setColor(borderR, borderG, borderB, 0.90 * alpha)
    love.graphics.setLineWidth(3.2)
    love.graphics.line(
        barX + f1.upX * barHalfH,
        barY + f1.upY * barHalfH,
        barX - f1.upX * barHalfH,
        barY - f1.upY * barHalfH
    )

    -- Curved label mesh mapped from baked fontText Canvas
    if tag.labelMesh and tag.meshVerts then
        local verts = tag.meshVerts
        local vIdx = 0
        for k = 1, stCount do
            local st = stations[k]
            vIdx = vIdx + 1
            local vt = verts[vIdx]
            vt[1] = st.topX
            vt[2] = st.topY
            vt[3] = st.u
            vt[4] = 0
            vIdx = vIdx + 1
            local vb = verts[vIdx]
            vb[1] = st.botX
            vb[2] = st.botY
            vb[3] = st.u
            vb[4] = 1
        end
        tag.labelMesh:setVertices(verts, 1, vIdx)
        tag.labelMesh:setDrawRange(1, vIdx)
        love.graphics.setColor(1, 1, 1, alpha)
        love.graphics.draw(tag.labelMesh)
    end

    love.graphics.setStencilTest()

    -- Continuous crisp perimeter outline (matching drawSubtitleBox lineWidth = 1.8)
    local outline = tag._outlinePts
    if not outline then
        outline = {}
        tag._outlinePts = outline
    end
    local oi = 0
    for k = 1, stCount do
        local st = stations[k]
        oi = oi + 1
        outline[oi] = st.topX
        oi = oi + 1
        outline[oi] = st.topY
    end
    for k = stCount, 1, -1 do
        local st = stations[k]
        oi = oi + 1
        outline[oi] = st.botX
        oi = oi + 1
        outline[oi] = st.botY
    end
    oi = oi + 1
    outline[oi] = stations[1].topX
    oi = oi + 1
    outline[oi] = stations[1].topY
    for k = oi + 1, #outline do
        outline[k] = nil
    end

    love.graphics.setColor(borderR, borderG, borderB, borderA)
    love.graphics.setLineWidth(1.8)
    love.graphics.line(outline)

    -- Circular hole rim (broken open arc once torn)
    love.graphics.setLineWidth(1.8)
    if tag.torn then
        local ripAngle = math.atan2(-f1.ty, -f1.tx)
        love.graphics.setColor(borderR, borderG, borderB, 0.85 * alpha)
        love.graphics.arc("line", "open", holeNode.x, holeNode.y, holeR, ripAngle + 0.55, ripAngle + math.pi * 2 - 0.55)
    else
        love.graphics.setColor(borderR, borderG, borderB, 0.90 * alpha)
        love.graphics.circle("line", holeNode.x, holeNode.y, holeR)

        -- Strain lines & tear slit feedback near hole as player pulls toward tearDistance
        if tearRatio > 0.15 then
            local strainA = clamp((tearRatio - 0.15) / 0.85, 0, 1) * alpha
            local dx = tag.anchorX - holeNode.x
            local dy = tag.anchorY - holeNode.y
            local ang = math.atan2(dy, dx)
            love.graphics.setColor(1.0, 0.86, 0.48, 0.85 * strainA)
            love.graphics.setLineWidth(1.6)
            love.graphics.line(tag.anchorX, tag.anchorY, holeNode.x, holeNode.y)

            if tearRatio > 0.35 then
                for sIdx = -1, 1 do
                    local aRay = ang + sIdx * 0.42
                    local r1 = holeR + 1
                    local r2 = holeR + 4 + tearRatio * 6
                    love.graphics.line(
                        holeNode.x + math.cos(aRay) * r1,
                        holeNode.y + math.sin(aRay) * r1,
                        holeNode.x + math.cos(aRay) * r2,
                        holeNode.y + math.sin(aRay) * r2
                    )
                end
            end
        end
    end

    -- Debug spine & tear threshold visualization
    if debugMode then
        love.graphics.setColor(0.35, 0.95, 0.78, 0.75 * alpha)
        love.graphics.setLineWidth(1.2)
        for i = 1, #tag.nodes - 1 do
            love.graphics.line(tag.nodes[i].x, tag.nodes[i].y, tag.nodes[i + 1].x, tag.nodes[i + 1].y)
        end
        for i, node in ipairs(tag.nodes) do
            if tag.grabNodeIndex == i then
                love.graphics.setColor(1.0, 0.82, 0.32, 0.95 * alpha)
                love.graphics.circle("fill", node.x, node.y, 4.5)
            else
                love.graphics.setColor(0.42, 0.84, 1.0, 0.8 * alpha)
                love.graphics.circle("fill", node.x, node.y, 2.5)
            end
        end
    end
end

function Subtitles:_drawChoiceSession(debugMode)
    local session = self.choiceSession
    if not session then
        return
    end

    local alpha = 1.0
    if session.state == "active" then
        alpha = clamp(session.openElapsed / math.max(0.08, self.fadeDuration * 0.85), 0, 1)
    elseif session.state == "disintegrating" then
        local t = clamp(session.disintegrateElapsed / session.disintegrateDuration, 0, 1)
        alpha = clamp(1.0 - t * 1.25, 0, 1)
    end

    local bx = session.boxX
    local by = session.boxY
    local bw = session.boxW
    local bh = session.boxH
    local accent = session.accentColor
    local dirSign = session.dirSign

    if alpha > 0.01 then
        -- Main integrated subtitle frame (identical aesthetic to drawSubtitleBox)
        love.graphics.setColor(0.05, 0.07, 0.11, 0.86 * alpha)
        love.graphics.rectangle("fill", bx, by, bw, bh, 12, 12)

        love.graphics.setColor(accent[1], accent[2], accent[3], 0.72 * alpha)
        love.graphics.setLineWidth(1.8)
        love.graphics.rectangle("line", bx, by, bw, bh, 12, 12)

        -- Left accent bar
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.9 * alpha)
        love.graphics.rectangle("fill", bx + 10, by + 12, 4, bh - 24, 2, 2)

        -- Speaker title
        love.graphics.setFont(self.fontSpeaker)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.98 * alpha)
        love.graphics.print(session.speaker, bx + 24, by + 11)

        -- Optional timeout readout & progress bar
        if session.timeout > 0 then
            local ratio = clamp(session.remainingTime / session.timeout, 0, 1)
            local urgent = (ratio < 0.28)
            local barR = urgent and 1.0 or accent[1]
            local barG = urgent and 0.62 or accent[2]
            local barB = urgent and 0.34 or accent[3]

            love.graphics.setFont(self.fontChoiceMeta)
            love.graphics.setColor(barR, barG, barB, 0.95 * alpha)
            love.graphics.printf(string.format("%.1fs", session.remainingTime), bx + bw - 82, by + 12, 66, "right")

            local barX = bx + 24
            local barY = by + bh - 12
            local barW = bw - 40
            love.graphics.setColor(0.14, 0.19, 0.27, 0.85 * alpha)
            love.graphics.rectangle("fill", barX, barY, barW, 4, 2, 2)
            love.graphics.setColor(barR, barG, barB, 0.92 * alpha)
            love.graphics.rectangle("fill", barX, barY, barW * ratio, 4, 2, 2)
        end

        -- Prompt text
        love.graphics.setFont(self.fontText)
        love.graphics.setColor(0.95, 0.97, 1.0, 0.96 * alpha)
        love.graphics.printf(session.prompt, bx + 24, by + 35, bw - 42, "left")

        -- Subtle instruction footer
        love.graphics.setFont(self.fontChoiceMeta)
        local anyLooseClick = false
        for _, tag in ipairs(session.tags) do
            if (tag.looseClickFlash or 0) > 0 then
                anyLooseClick = true
                break
            end
        end
        if anyLooseClick then
            love.graphics.setColor(1.0, 0.84, 0.44, 0.95 * alpha)
            love.graphics.printf("Requiere mano completa cerrada (Espacio + dedos) para agarrar y arrancar.", bx + 24, by + bh - 31, bw - 42, "left")
        else
            love.graphics.setColor(0.68, 0.78, 0.90, 0.78 * alpha)
            love.graphics.printf(session.hintMessage, bx + 24, by + bh - 31, bw - 42, "left")
        end

        -- Anchor brackets connecting the subtitle frame edge to each tag's hole pin
        local edgeX = (dirSign > 0) and (bx + bw) or bx
        for _, tag in ipairs(session.tags) do
            love.graphics.setColor(accent[1], accent[2], accent[3], 0.78 * alpha)
            love.graphics.setLineWidth(2.4)
            love.graphics.line(edgeX, tag.anchorY, tag.anchorX, tag.anchorY)
        end
    end

    -- Draw horizontal paper tags (draw grabbed tag last so it layers cleanly on top)
    local grabbed = session.grabbedTag
    for _, tag in ipairs(session.tags) do
        if tag ~= grabbed then
            local tagAlpha = alpha
            if session.state == "disintegrating" and tag.torn then
                local t = clamp(session.disintegrateElapsed / session.disintegrateDuration, 0, 1)
                tagAlpha = clamp(1.0 - t * 1.05, 0, 1)
            end
            self:_drawPaperTag(tag, session, tagAlpha, debugMode)
        end
    end
    if grabbed then
        self:_drawPaperTag(grabbed, session, alpha, debugMode)
    end

    -- Draw mounting pins on top of holes so tags visibly hook onto the subtitle frame
    if alpha > 0.01 then
        for _, tag in ipairs(session.tags) do
            love.graphics.setColor(0.08, 0.11, 0.16, 0.95 * alpha)
            love.graphics.circle("fill", tag.anchorX, tag.anchorY, 4.4)
            love.graphics.setColor(accent[1], accent[2], accent[3], 0.92 * alpha)
            love.graphics.setLineWidth(1.6)
            love.graphics.circle("line", tag.anchorX, tag.anchorY, 4.4)
            if not tag.torn then
                love.graphics.setColor(0.92, 0.96, 1.0, 0.85 * alpha)
                love.graphics.circle("fill", tag.anchorX, tag.anchorY, 1.8)
            end
        end
    end
end

function Subtitles:_drawDisintegrateParticles()
    local pList = self.disintegrateParticles
    if #pList == 0 then
        return
    end
    for _, p in ipairs(pList) do
        local a = clamp(p.life / p.maxLife, 0, 1)
        local scale = 0.55 + 0.45 * a
        local acc = p.accent or { 0.42, 0.80, 1.0 }

        love.graphics.push()
        love.graphics.translate(p.x, p.y)
        love.graphics.rotate(p.rot)
        love.graphics.scale(scale, scale)

        local hw = p.w * 0.5
        local hh = p.h * 0.5
        love.graphics.setColor(0.06, 0.09, 0.14, 0.88 * a)
        love.graphics.rectangle("fill", -hw, -hh, p.w, p.h, 1.5, 1.5)

        if p.hasAccentEdge then
            love.graphics.setColor(acc[1], acc[2], acc[3], 0.80 * a)
            love.graphics.setLineWidth(1.2)
            love.graphics.rectangle("line", -hw, -hh, p.w, p.h, 1.5, 1.5)
        end

        love.graphics.pop()
    end
end

function Subtitles:draw(virtualW, virtualH, debugMode)
    self:drawHints(24, 22)
    self:drawSubtitleBox(virtualW, virtualH)
    self:_drawChoiceSession(debugMode)
    self:_drawDisintegrateParticles()
end

return Subtitles
