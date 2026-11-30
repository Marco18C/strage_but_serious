local PaperTag = {}
PaperTag.__index = PaperTag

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

local function bakeTagSurfaceCanvas(tag)
    local w = math.max(24, math.floor(tag.width + 0.5))
    local h = math.max(24, math.floor(tag.length + 0.5))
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

    if tag.texture and tag.textureQuad then
        local _, _, qw, qh = tag.textureQuad:getViewport()
        local scaleX = w / math.max(1, qw)
        local scaleY = h / math.max(1, qh)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(tag.texture, tag.textureQuad, 0, 0, 0, scaleX, scaleY)
    elseif tag.texture then
        local iw, ih = tag.texture:getDimensions()
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(tag.texture, 0, 0, 0, w / math.max(1, iw), h / math.max(1, ih))
    else
        local fill = tag.fillColor
        local accent = tag.accentColor
        love.graphics.setColor(fill[1], fill[2], fill[3], fill[4] or 0.92)
        love.graphics.rectangle("fill", 0, 0, w, h)

        -- Subtle paper fiber grain & inner stitch line
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.14)
        love.graphics.setLineWidth(1)
        for y = 12, h - 10, 18 do
            love.graphics.line(8, y, w - 8, y)
        end

        -- Accent bar near the hole end
        local holeY = tag.holeInset + tag.holeRadius + 7
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.88)
        love.graphics.rectangle("fill", 12, holeY, w - 24, 3.5, 2, 2)
    end

    if type(tag.renderSurfaceFn) == "function" then
        tag.renderSurfaceFn(w, h, tag)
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

local function computeSpineFrames(tag)
    local nodes = tag.nodes
    local n = #nodes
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
            tx = tag.dirX
            ty = tag.dirY
        end

        -- Right-hand normal (-ty, tx) and left-hand normal (ty, -tx)
        local rightX = -ty
        local rightY = tx

        local f = frames[i]
        if not f then
            f = {}
            frames[i] = f
        end
        f.x = nodes[i].x
        f.y = nodes[i].y
        f.tx = tx
        f.ty = ty
        f.rightX = rightX
        f.rightY = rightY
    end

    return frames
end

local function buildTagRibbonGeometry(tag)
    local frames = computeSpineFrames(tag)
    local n = #tag.nodes
    local hw = tag.width * 0.5
    local holeInset = tag.holeInset
    local tipInset = tag.tipInset
    local totalLen = tag.length

    local stations = tag._stations
    if not stations then
        stations = {}
        tag._stations = stations
    end

    local count = 0
    local function pushStation(x, y, rx, ry, halfW, sPos)
        count = count + 1
        local st = stations[count]
        if not st then
            st = {}
            stations[count] = st
        end
        local vCoord = clamp(sPos / totalLen, 0, 1)
        if tag.orientation == "horizontal" then
            st.leftX = x + rx * halfW
            st.leftY = y + ry * halfW
            st.rightX = x - rx * halfW
            st.rightY = y - ry * halfW
            st.u1, st.v1 = vCoord, 0
            st.u2, st.v2 = vCoord, 1
        else
            st.leftX = x - rx * halfW
            st.leftY = y - ry * halfW
            st.rightX = x + rx * halfW
            st.rightY = y + ry * halfW
            st.u1, st.v1 = 0, vCoord
            st.u2, st.v2 = 1, vCoord
        end
    end

    local f1 = frames[1]
    local fn = frames[n]

    -- Rounded top/hole cap behind node 1
    local cap1 = holeInset
    local cap2 = math.max(2, holeInset - 4.0)
    local cap3 = math.max(0, holeInset - 9.0)
    pushStation(f1.x - f1.tx * cap1, f1.y - f1.ty * cap1, f1.rightX, f1.rightY, math.max(6, hw - 8.5), 0)
    pushStation(f1.x - f1.tx * cap2, f1.y - f1.ty * cap2, f1.rightX, f1.rightY, math.max(7, hw - 2.5), holeInset - cap2)
    pushStation(f1.x - f1.tx * cap3, f1.y - f1.ty * cap3, f1.rightX, f1.rightY, hw, holeInset - cap3)

    for i = 1, n do
        local fi = frames[i]
        pushStation(fi.x, fi.y, fi.rightX, fi.rightY, hw, holeInset + tag.nodes[i].restDist)
    end

    -- Rounded tip cap beyond last node
    local tipBaseS = holeInset + tag.nodes[n].restDist
    local tip1 = math.max(0, tipInset - 7.5)
    local tip2 = math.max(1, tipInset - 3.0)
    local tip3 = tipInset
    pushStation(fn.x + fn.tx * tip1, fn.y + fn.ty * tip1, fn.rightX, fn.rightY, hw, tipBaseS + tip1)
    pushStation(fn.x + fn.tx * tip2, fn.y + fn.ty * tip2, fn.rightX, fn.rightY, math.max(7, hw - 2.5), tipBaseS + tip2)
    pushStation(fn.x + fn.tx * tip3, fn.y + fn.ty * tip3, fn.rightX, fn.rightY, math.max(6, hw - 8.5), totalLen)

    for k = count + 1, #stations do
        stations[k] = nil
    end

    return stations, count, frames
end

function PaperTag.new(opts)
    opts = opts or {}
    local orientation = (opts.orientation == "horizontal") and "horizontal" or "vertical"
    local dirX = (orientation == "horizontal") and (opts.dirSign or 1) or 0
    local dirY = (orientation == "vertical") and (opts.dirSign or 1) or 0

    local width = math.max(32, opts.width or 88)
    local length = math.max(64, opts.length or opts.height or 220)
    local holeInset = opts.holeInset or 22
    local tipInset = opts.tipInset or 12
    local numNodes = math.max(5, math.floor(opts.nodes or 10))
    local anchorX = opts.anchorX or 0
    local anchorY = opts.anchorY or 0

    local spineLen = math.max(32, length - holeInset - tipInset)
    local segLen = spineLen / (numNodes - 1)
    local nodes = {}
    for i = 1, numNodes do
        local restDist = (i - 1) * segLen
        local nx = anchorX + dirX * restDist
        local ny = anchorY + dirY * restDist
        nodes[i] = {
            x = nx,
            y = ny,
            oldX = nx,
            oldY = ny,
            restDist = restDist
        }
    end

    local stationCount = numNodes + 6
    local meshVerts = {}
    for k = 1, stationCount * 2 do
        meshVerts[k] = { 0, 0, 0, 0, 1, 1, 1, 1 }
    end

    local self = setmetatable({
        id = opts.id or "tag",
        label = opts.label or "",
        data = opts.data,
        orientation = orientation,
        dirX = dirX,
        dirY = dirY,
        anchorX = anchorX,
        anchorY = anchorY,
        pinX = anchorX,
        pinY = anchorY,
        width = width,
        length = length,
        holeInset = holeInset,
        tipInset = tipInset,
        holeRadius = opts.holeRadius or 7.5,
        segLen = segLen,
        nodes = nodes,
        gravity = opts.gravity or 0,
        damping = opts.damping or 10.0,
        returnStiffness = opts.returnStiffness or 0,
        cantileverStiffness = opts.cantileverStiffness or 40,
        bendStiffness = clamp(opts.bendStiffness or 0.38, 0.05, 0.85),
        tearDistance = math.max(24, opts.tearDistance or 95),
        minClosedFingers = math.max(1, opts.minClosedFingers or 5),
        disintegrateDuration = math.max(0.25, opts.disintegrateDuration or 0.85),
        fillColor = opts.fillColor or { 0.06, 0.08, 0.12, 0.90 },
        borderColor = opts.borderColor or { 0.42, 0.80, 1.0, 0.84 },
        accentColor = opts.accentColor or { 0.42, 0.80, 1.0 },
        pinFillColor = opts.pinFillColor or { 0.08, 0.11, 0.16, 0.96 },
        pinBorderColor = opts.pinBorderColor or { 0.42, 0.80, 1.0, 0.94 },
        texture = opts.texture,
        textureQuad = opts.textureQuad,
        renderSurfaceFn = opts.renderSurfaceFn,
        surfaceCanvas = nil,
        surfaceMesh = nil,
        meshVerts = meshVerts,
        grabNodeIndex = nil,
        grabbed = false,
        tearRatio = 0,
        tensionStretch = 0,
        torn = false,
        detached = false,
        disintegrating = false,
        disintegrateElapsed = 0,
        shardAccum = 0,
        alpha = 1.0,
        hoverGlow = 0,
        looseClickFlash = 0,
        particles = {}
    }, PaperTag)

    self:rebuildSurface()
    return self
end

function PaperTag:rebuildSurface()
    if self.surfaceCanvas and self.surfaceCanvas.release then
        self.surfaceCanvas:release()
    end
    if self.surfaceMesh and self.surfaceMesh.release then
        self.surfaceMesh:release()
    end
    self.surfaceCanvas = bakeTagSurfaceCanvas(self)
    self.surfaceMesh = love.graphics.newMesh(self.meshVerts, "strip", "stream")
    self.surfaceMesh:setTexture(self.surfaceCanvas)
    return self
end

function PaperTag:releaseResources()
    if self.surfaceCanvas and self.surfaceCanvas.release then
        self.surfaceCanvas:release()
    end
    if self.surfaceMesh and self.surfaceMesh.release then
        self.surfaceMesh:release()
    end
    self.surfaceCanvas = nil
    self.surfaceMesh = nil
end

function PaperTag:getBoundingBox(padX, padY)
    local px = padX or 0
    local py = padY or 0
    local hw = self.width * 0.5
    local minX, minY, maxX, maxY
    if self.orientation == "horizontal" then
        local x0 = self.anchorX - self.dirX * self.holeInset
        local x1 = self.anchorX + self.dirX * (self.length - self.holeInset)
        minX = math.min(x0, x1) - px
        maxX = math.max(x0, x1) + px
        minY = self.anchorY - hw - py
        maxY = self.anchorY + hw + py
    else
        minX = self.anchorX - hw - px
        maxX = self.anchorX + hw + px
        minY = self.anchorY - self.holeInset - py
        maxY = self.anchorY + (self.length - self.holeInset) + py
    end
    return minX, minY, maxX, maxY
end

function PaperTag:hitTest(wx, wy, extraRadius)
    if self.torn or self.disintegrating then
        return false, nil, math.huge
    end
    local nodes = self.nodes
    local n = #nodes
    local pad = self.width * 0.5 + (extraRadius or 0)
    local padSq = pad * pad
    local bestDistSq = math.huge
    local bestNodeIdx = 2

    for i = 1, n - 1 do
        local dSq, t = distPointToSegmentSq(wx, wy, nodes[i].x, nodes[i].y, nodes[i + 1].x, nodes[i + 1].y)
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

function PaperTag:isGrabbed()
    return self.grabbed == true
end

function PaperTag:isTorn()
    return self.torn == true
end

function PaperTag:isFinished()
    return self.disintegrating and (self.disintegrateElapsed >= self.disintegrateDuration) and (#self.particles == 0)
end

function PaperTag:releaseGrab()
    self.grabbed = false
    self.grabNodeIndex = nil
    self.tensionStretch = 0
    self.tearRatio = 0
    return self
end

function PaperTag:nudge(wx, wy, impulseX, impulseY)
    if self.torn or self.disintegrating then
        return false
    end
    local hit, nodeIdx = self:hitTest(wx, wy, 12)
    if not hit then
        return false
    end
    local node = self.nodes[nodeIdx]
    if node then
        local ix = impulseX or (((wx >= node.x) and -1 or 1) * 1.5)
        local iy = impulseY or 0.45
        node.oldX = node.x - ix
        node.oldY = node.y - iy
    end
    self.looseClickFlash = 0.70
    return true
end

function PaperTag:_spawnParticle(x, y, vx, vy, w, h, life)
    local pList = self.particles
    local maxLife = life or (0.45 + love.math.random() * 0.45)
    pList[#pList + 1] = {
        x = x,
        y = y,
        vx = vx,
        vy = vy,
        w = w,
        h = h,
        rot = love.math.random() * math.pi * 2,
        vrot = (love.math.random() * 2 - 1) * 5.2,
        life = maxLife,
        maxLife = maxLife,
        flutterPhase = love.math.random() * math.pi * 2,
        flutterFreq = 6.0 + love.math.random() * 6.0,
        flutterAmp = 14.0 + love.math.random() * 22.0,
        drag = 2.1 + love.math.random() * 1.3,
        hasAccentEdge = (love.math.random() < 0.7)
    }
end

function PaperTag:_emitTearBurst(dirX, dirY)
    local hole = self.nodes[1]
    local len = math.sqrt(dirX * dirX + dirY * dirY)
    local nx = (len > 1e-4) and (dirX / len) or self.dirX
    local ny = (len > 1e-4) and (dirY / len) or self.dirY

    for _ = 1, 18 do
        local spread = (love.math.random() * 2 - 1) * 1.45
        local cs = math.cos(spread)
        local sn = math.sin(spread)
        local vxDir = nx * cs - ny * sn
        local vyDir = nx * sn + ny * cs
        local spd = 60 + love.math.random() * 165
        self:_spawnParticle(
            hole.x + (love.math.random() * 2 - 1) * 9,
            hole.y + (love.math.random() * 2 - 1) * 9,
            vxDir * spd,
            vyDir * spd,
            5 + love.math.random() * 8,
            4 + love.math.random() * 6,
            0.48 + love.math.random() * 0.45
        )
    end
end

function PaperTag:_emitShards(count, extraVx, extraVy)
    local nodes = self.nodes
    local n = #nodes
    local hw = self.width * 0.42
    local evx = extraVx or 0
    local evy = extraVy or 0
    for _ = 1, count do
        local idx = love.math.random(1, n)
        local node = nodes[idx]
        local px = node.x + (love.math.random() * 2 - 1) * hw
        local py = node.y + (love.math.random() * 2 - 1) * 12
        local ang = love.math.random() * math.pi * 2
        local spd = 20 + love.math.random() * 85
        self:_spawnParticle(
            px,
            py,
            math.cos(ang) * spd + evx,
            math.sin(ang) * spd + evy,
            6 + love.math.random() * 10,
            4 + love.math.random() * 8,
            0.42 + love.math.random() * 0.48
        )
    end
end

function PaperTag:startDisintegration(extraVx, extraVy)
    if self.disintegrating then
        return self
    end
    self.disintegrating = true
    self.detached = true
    self.disintegrateElapsed = 0
    self.shardAccum = 0
    self:releaseGrab()
    self:_emitShards(18, extraVx, extraVy)
    return self
end

function PaperTag:applyHandPush(hand, subDt, worldOffsetX, worldOffsetY)
    if (not hand) or (not hand:isInContact()) or self.torn or self.disintegrating then
        return
    end
    local ox = worldOffsetX or 0
    local oy = worldOffsetY or 0
    local cx, cy = hand:getContactPoint()
    local hvx, hvy = hand:getVelocity()
    local pushRadius = self.width * 0.5 + 16
    local pushRadiusSq = pushRadius * pushRadius

    local points = { { x = cx + ox, y = cy + oy } }
    if hand.fingerOrder and hand.getFingerTip and hand.isFingerActive then
        for _, key in ipairs(hand.fingerOrder) do
            if hand:isFingerActive(key) then
                local tx, ty = hand:getFingerTip(key)
                points[#points + 1] = { x = tx + ox, y = ty + oy }
            end
        end
    end

    local nodes = self.nodes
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
                    nx = 1
                    ny = 0
                end
                local repel = falloff * 240 * subDt * subDt
                local dragX = clamp(hvx * subDt * 0.24 * falloff, -5.5, 5.5)
                local dragY = clamp(hvy * subDt * 0.24 * falloff, -5.5, 5.5)
                node.x = node.x + nx * repel + dragX
                node.y = node.y + ny * repel + dragY
            end
        end
    end
end

function PaperTag:_updateParticles(dt)
    local pList = self.particles
    for i = #pList, 1, -1 do
        local p = pList[i]
        p.life = p.life - dt
        if p.life <= 0 then
            table.remove(pList, i)
        else
            local damp = math.exp(-p.drag * dt)
            p.vx = p.vx * damp
            p.vy = (p.vy + self.gravity * 0.32 * dt) * damp
            p.flutterPhase = p.flutterPhase + p.flutterFreq * dt
            local flutterX = math.cos(p.flutterPhase) * p.flutterAmp * dt
            local flutterY = math.sin(p.flutterPhase * 0.85) * p.flutterAmp * 0.65 * dt
            p.x = p.x + p.vx * dt + flutterX
            p.y = p.y + p.vy * dt + flutterY
            p.rot = p.rot + p.vrot * dt
        end
    end
end

function PaperTag:update(dt, hand, opts)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    opts = opts or {}
    local ox = opts.worldOffsetX or 0
    local oy = opts.worldOffsetY or 0
    local canGrab = (opts.canGrab ~= false)
    local allowPush = (opts.allowPush ~= false)

    self:_updateParticles(clamped)

    if self.looseClickFlash > 0 then
        self.looseClickFlash = math.max(0, self.looseClickFlash - clamped)
    end

    -- Hand hover & full-hand grab logic
    local gx, gy = nil, nil
    local fullGrabActive = false
    if hand then
        local rawGx, rawGy
        if hand.getGrabPoint then
            rawGx, rawGy = hand:getGrabPoint()
        else
            rawGx, rawGy = hand:getPosition()
        end
        gx = rawGx + ox
        gy = rawGy + oy

        if hand.isFullHandGrabbing then
            fullGrabActive = hand:isFullHandGrabbing(self.minClosedFingers)
        else
            fullGrabActive = hand:isInContact()
                and (not hand:isPositionConstrained())
                and (hand:getClosedCount() >= self.minClosedFingers)
        end
    end

    if (not self.torn) and (not self.disintegrating) and canGrab and gx and gy then
        local hovered = self:hitTest(gx, gy, 16)
        local targetHover = (hovered or self.grabbed) and 1 or 0
        self.hoverGlow = lerp(self.hoverGlow, targetHover, clamp(clamped * 12, 0, 1))

        if fullGrabActive then
            if not self.grabbed then
                local hit, hitNodeIdx = self:hitTest(gx, gy, 18)
                if hit then
                    self.grabbed = true
                    self.grabNodeIndex = hitNodeIdx
                end
            end
        else
            self.grabbed = false
            self.grabNodeIndex = nil
        end
    else
        self.hoverGlow = lerp(self.hoverGlow, 0, clamp(clamped * 12, 0, 1))
        if not fullGrabActive then
            self.grabbed = false
            self.grabNodeIndex = nil
        end
    end

    if self.disintegrating then
        self.disintegrateElapsed = self.disintegrateElapsed + clamped
        local progress = clamp(self.disintegrateElapsed / self.disintegrateDuration, 0, 1)
        self.alpha = clamp(1.0 - progress * 1.18, 0, 1)
        if progress < 0.65 then
            self.shardAccum = self.shardAccum + clamped
            while self.shardAccum >= 0.055 do
                self.shardAccum = self.shardAccum - 0.055
                self:_emitShards(3, 0, 0)
            end
        end
    end

    if self.alpha <= 0.01 then
        return
    end

    local nodes = self.nodes
    local n = #nodes
    local substeps = 2
    local subDt = clamped / substeps
    local constraintIters = (self.gravity > 0) and 8 or 6

    for _ = 1, substeps do
        local dampRate = self.detached and 2.5 or self.damping
        local damp = math.exp(-dampRate * subDt)
        local grabScale = self.grabbed and 0.14 or 1.0
        local globalK = self.detached and 0 or (self.returnStiffness * grabScale)
        local cantileverK = self.detached and 18 or (self.cantileverStiffness * grabScale)
        local dtSq = subDt * subDt

        for i = 1, n do
            local node = nodes[i]
            local vx = (node.x - node.oldX) * damp
            local vy = (node.y - node.oldY) * damp

            local spdSq = vx * vx + vy * vy
            if spdSq > 900 then
                local sc = 30 / math.sqrt(spdSq)
                vx = vx * sc
                vy = vy * sc
            end

            local ax = 0
            local ay = self.gravity

            if i >= 2 then
                local prev = nodes[i - 1]
                local rootWeight = 1.0 - 0.35 * ((i - 2) / math.max(1, n - 2))
                local localTargetX = prev.x + self.dirX * self.segLen
                local localTargetY = prev.y + self.dirY * self.segLen
                ax = ax + (localTargetX - node.x) * (cantileverK * rootWeight)
                ay = ay + (localTargetY - node.y) * (cantileverK * rootWeight)

                if globalK > 0 then
                    local restX = self.anchorX + self.dirX * node.restDist
                    local restY = self.anchorY + self.dirY * node.restDist
                    ax = ax + (restX - node.x) * globalK
                    ay = ay + (restY - node.y) * globalK
                end
            end

            node.oldX = node.x
            node.oldY = node.y
            node.x = node.x + vx + ax * dtSq
            node.y = node.y + vy + ay * dtSq
        end

        if allowPush and (not self.grabbed) and (not self.torn) and (not self.disintegrating) then
            self:applyHandPush(hand, subDt, ox, oy)
        end

        local pinX = self.anchorX
        local pinY = self.anchorY
        local grabNodeIdx = nil

        if self.grabbed and gx and gy and (not self.torn) and (not self.disintegrating) then
            grabNodeIdx = clamp(self.grabNodeIndex or n, 2, n)
            local grabNode = nodes[grabNodeIdx]
            local dx = gx - self.anchorX
            local dy = gy - self.anchorY
            local dAnchor = math.sqrt(dx * dx + dy * dy)
            local tensionStretch = math.max(0, dAnchor - grabNode.restDist)
            local tearRatio = clamp(tensionStretch / self.tearDistance, 0, 1)

            self.tensionStretch = tensionStretch
            self.tearRatio = tearRatio

            if tensionStretch >= self.tearDistance then
                self.torn = true
                self.detached = true
                self.grabbed = false
                self.grabNodeIndex = nil
                self.tearRatio = 1.0

                local dLen = math.sqrt(dx * dx + dy * dy)
                local ux = (dLen > 1e-4) and (dx / dLen) or self.dirX
                local uy = (dLen > 1e-4) and (dy / dLen) or self.dirY
                for i, node in ipairs(nodes) do
                    local weight = 0.65 + 0.35 * (i / n)
                    node.oldX = node.x - ux * (2.8 * weight)
                    node.oldY = node.y - uy * (2.8 * weight)
                end

                self:_emitTearBurst(ux, uy)
                self:startDisintegration(ux * 85, uy * 85)
                if type(opts.onTear) == "function" then
                    opts.onTear(self, ux, uy)
                end
                return
            end

            local yieldDist = math.min(14, tensionStretch * 0.16)
            if dAnchor > 1e-4 then
                local ux = dx / dAnchor
                local uy = dy / dAnchor
                pinX = self.anchorX + ux * yieldDist
                pinY = self.anchorY + uy * yieldDist

                local targetX = gx
                local targetY = gy
                if dAnchor > grabNode.restDist then
                    local visualStretch = math.min(tensionStretch * 0.45, self.tearDistance * 0.48)
                    local visualR = grabNode.restDist + visualStretch
                    targetX = self.anchorX + ux * visualR
                    targetY = self.anchorY + uy * visualR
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
                    prevN.x = lerp(prevN.x, targetX - ux * self.segLen, 0.16)
                    prevN.y = lerp(prevN.y, targetY - uy * self.segLen, 0.16)
                end
                if grabNodeIdx < n then
                    local nextN = nodes[grabNodeIdx + 1]
                    nextN.x = lerp(nextN.x, targetX + ux * self.segLen, 0.16)
                    nextN.y = lerp(nextN.y, targetY + uy * self.segLen, 0.16)
                end
            else
                grabNode.x = lerp(grabNode.x, gx, 0.72)
                grabNode.y = lerp(grabNode.y, gy, 0.72)
            end
        else
            self.tensionStretch = 0
            self.tearRatio = lerp(self.tearRatio or 0, 0, clamp(subDt * 14, 0, 1))
        end

        self.pinX = pinX
        self.pinY = pinY

        local effectiveSegLen = self.segLen * (1.0 + 0.10 * (self.tearRatio or 0))
        local bendLen = effectiveSegLen * 2.0
        local bendK = self.bendStiffness

        for _ = 1, constraintIters do
            if not self.detached then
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
                    local wA = (i == 1 and not self.detached) and 0.0 or 0.5
                    local wB = (i == 1 and not self.detached) and 1.0 or 0.5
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

            for i = 1, n - 2 do
                local a = nodes[i]
                local b = nodes[i + 2]
                local dx = b.x - a.x
                local dy = b.y - a.y
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist > 1e-5 then
                    local diff = (dist - bendLen) / dist
                    local corr = diff * bendK
                    local wA = (i == 1 and not self.detached) and 0.0 or 0.5
                    local wB = (i == 1 and not self.detached) and 1.0 or 0.5
                    a.x = a.x + dx * corr * wA
                    a.y = a.y + dy * corr * wA
                    b.x = b.x - dx * corr * wB
                    b.y = b.y - dy * corr * wB
                end
            end
        end

        if not self.detached then
            nodes[1].x = pinX
            nodes[1].y = pinY
        end
    end
end

function PaperTag:_drawParticles()
    if #self.particles == 0 then
        return
    end
    local fill = self.fillColor
    local acc = self.accentColor
    for _, p in ipairs(self.particles) do
        local a = clamp(p.life / p.maxLife, 0, 1)
        local scale = 0.55 + 0.45 * a
        love.graphics.push()
        love.graphics.translate(p.x, p.y)
        love.graphics.rotate(p.rot)
        love.graphics.scale(scale, scale)

        local hw = p.w * 0.5
        local hh = p.h * 0.5
        love.graphics.setColor(fill[1], fill[2], fill[3], 0.90 * a)
        love.graphics.rectangle("fill", -hw, -hh, p.w, p.h, 1.5, 1.5)
        if p.hasAccentEdge then
            love.graphics.setColor(acc[1], acc[2], acc[3], 0.85 * a)
            love.graphics.setLineWidth(1.2)
            love.graphics.rectangle("line", -hw, -hh, p.w, p.h, 1.5, 1.5)
        end
        love.graphics.pop()
    end
end

function PaperTag:draw(debugMode)
    local alpha = self.alpha
    if alpha > 0.01 then
        local stations, stCount, frames = buildTagRibbonGeometry(self)
        local holeNode = self.nodes[1]
        local holeR = self.holeRadius
        local accent = self.accentColor
        local tearRatio = self.tearRatio or 0
        local hover = self.hoverGlow or 0

        local borderR = lerp(self.borderColor[1], 1.0, tearRatio * 0.52 + hover * 0.18)
        local borderG = lerp(self.borderColor[2], 0.88, tearRatio * 0.42 + hover * 0.12)
        local borderB = lerp(self.borderColor[3], 0.52, tearRatio * 0.52)
        local borderA = clamp((self.borderColor[4] or 0.84) + hover * 0.16 + tearRatio * 0.18, 0, 1) * alpha

        -- Anchor pin base behind/around hole
        love.graphics.setColor(self.pinFillColor[1], self.pinFillColor[2], self.pinFillColor[3], 0.95 * alpha)
        love.graphics.circle("fill", self.anchorX, self.anchorY, 4.6)
        love.graphics.setColor(self.pinBorderColor[1], self.pinBorderColor[2], self.pinBorderColor[3], 0.92 * alpha)
        love.graphics.setLineWidth(1.6)
        love.graphics.circle("line", self.anchorX, self.anchorY, 4.6)

        -- Punch circular hole via stencil while rendering curved surface mesh
        love.graphics.stencil(function()
            love.graphics.circle("fill", holeNode.x, holeNode.y, holeR)
        end, "replace", 1, false)
        love.graphics.setStencilTest("equal", 0)

        if self.surfaceMesh and self.meshVerts then
            local verts = self.meshVerts
            local vIdx = 0
            local tint = 1.0 + hover * 0.10 + (self.looseClickFlash or 0) * 0.12
            local cr = math.min(1, tint)
            local cg = math.min(1, tint)
            local cb = math.min(1, tint)
            for k = 1, stCount do
                local st = stations[k]
                vIdx = vIdx + 1
                local vl = verts[vIdx]
                vl[1] = st.leftX
                vl[2] = st.leftY
                vl[3] = st.u1
                vl[4] = st.v1
                vl[5] = cr
                vl[6] = cg
                vl[7] = cb
                vl[8] = 1
                vIdx = vIdx + 1
                local vr = verts[vIdx]
                vr[1] = st.rightX
                vr[2] = st.rightY
                vr[3] = st.u2
                vr[4] = st.v2
                vr[5] = cr
                vr[6] = cg
                vr[7] = cb
                vr[8] = 1
            end
            self.surfaceMesh:setVertices(verts, 1, vIdx)
            self.surfaceMesh:setDrawRange(1, vIdx)
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(self.surfaceMesh)
        end

        love.graphics.setStencilTest()

        -- Crisp perimeter outline
        local outline = self._outlinePts
        if not outline then
            outline = {}
            self._outlinePts = outline
        end
        local oi = 0
        for k = 1, stCount do
            local st = stations[k]
            oi = oi + 1
            outline[oi] = st.leftX
            oi = oi + 1
            outline[oi] = st.leftY
        end
        for k = stCount, 1, -1 do
            local st = stations[k]
            oi = oi + 1
            outline[oi] = st.rightX
            oi = oi + 1
            outline[oi] = st.rightY
        end
        oi = oi + 1
        outline[oi] = stations[1].leftX
        oi = oi + 1
        outline[oi] = stations[1].leftY
        for k = oi + 1, #outline do
            outline[k] = nil
        end

        love.graphics.setColor(borderR, borderG, borderB, borderA)
        love.graphics.setLineWidth(1.8)
        love.graphics.line(outline)

        -- Hole rim & tear feedback
        local f1 = frames[1]
        love.graphics.setLineWidth(1.8)
        if self.torn then
            local ripAngle = math.atan2(-f1.ty, -f1.tx)
            love.graphics.setColor(borderR, borderG, borderB, 0.85 * alpha)
            love.graphics.arc("line", "open", holeNode.x, holeNode.y, holeR, ripAngle + 0.55, ripAngle + math.pi * 2 - 0.55)
        else
            love.graphics.setColor(borderR, borderG, borderB, 0.90 * alpha)
            love.graphics.circle("line", holeNode.x, holeNode.y, holeR)

            if tearRatio > 0.15 then
                local strainA = clamp((tearRatio - 0.15) / 0.85, 0, 1) * alpha
                local dx = self.anchorX - holeNode.x
                local dy = self.anchorY - holeNode.y
                local ang = math.atan2(dy, dx)
                love.graphics.setColor(1.0, 0.86, 0.48, 0.85 * strainA)
                love.graphics.setLineWidth(1.6)
                love.graphics.line(self.anchorX, self.anchorY, holeNode.x, holeNode.y)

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

        -- Center rivet on top of anchor pin
        if not self.torn then
            love.graphics.setColor(0.95, 0.98, 1.0, 0.86 * alpha)
            love.graphics.circle("fill", self.anchorX, self.anchorY, 1.8)
        end

        if debugMode then
            love.graphics.setColor(0.35, 0.95, 0.78, 0.75 * alpha)
            love.graphics.setLineWidth(1.2)
            for i = 1, #self.nodes - 1 do
                love.graphics.line(self.nodes[i].x, self.nodes[i].y, self.nodes[i + 1].x, self.nodes[i + 1].y)
            end
            for i, node in ipairs(self.nodes) do
                if self.grabNodeIndex == i then
                    love.graphics.setColor(1.0, 0.82, 0.32, 0.95 * alpha)
                    love.graphics.circle("fill", node.x, node.y, 4.5)
                else
                    love.graphics.setColor(accent[1], accent[2], accent[3], 0.80 * alpha)
                    love.graphics.circle("fill", node.x, node.y, 2.5)
                end
            end
        end
    end

    self:_drawParticles()
end

return PaperTag
