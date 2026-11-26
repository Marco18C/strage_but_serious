local Assets = require("src.assets")

local Cloth = {}
Cloth.__index = Cloth

local VERTEX_FORMAT = {
    { "VertexPosition", "float", 2 },
    { "VertexTexCoord", "float", 2 },
    { "VertexColor",    "float", 4 }
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function closestPointOnSegment(px, py, x1, y1, x2, y2)
    local vx = x2 - x1
    local vy = y2 - y1
    local lenSq = vx * vx + vy * vy
    if lenSq <= 1e-6 then
        return x1, y1, 0
    end
    local t = clamp(((px - x1) * vx + (py - y1) * vy) / lenSq, 0, 1)
    return x1 + vx * t, y1 + vy * t, t
end

function Cloth.new(opts)
    opts = opts or {}
    local cols = math.max(2, opts.cols or 7)
    local rows = math.max(2, opts.rows or 6)
    local width = math.max(24, opts.width or 170)
    local height = math.max(24, opts.height or 120)
    local startX = opts.x or 640
    local startY = opts.y or 300

    local breakable = (opts.breakable == true) or (opts.allowTear == true)

    local self = setmetatable({
        id = opts.id or ("cloth_" .. tostring(math.random(1000, 9999))),
        label = opts.label or opts.id or "Prenda",
        zIndex = opts.zIndex or 13,
        visible = (opts.visible ~= false),

        cols = cols,
        rows = rows,
        width = width,
        height = height,
        spawnX = startX,
        spawnY = startY,

        damping = clamp(opts.damping or 0.95, 0.80, 0.999),
        stiffness = clamp(opts.stiffness or 0.88, 0.10, 1.0),
        elasticity = clamp(opts.elasticity or 0.35, 0.0, 1.0),
        iterations = math.max(1, opts.iterations or 6),
        nodeRadius = math.max(2, opts.nodeRadius or 5),
        segmentRadius = math.max(1, opts.segmentRadius or opts.nodeRadius or 4),
        enableShear = (opts.enableShear ~= false),

        defaultNodeCollision = (opts.defaultNodeCollision ~= false),
        nodeCollisionMap = opts.nodeCollisionMap or nil,
        defaultSegmentCollision = (opts.defaultSegmentCollision == true),
        segmentCollisionMap = opts.segmentCollisionMap or nil,

        breakable = breakable,
        allowTear = breakable,
        tearThreshold = math.max(1.25, opts.tearThreshold or 1.85),
        maxStretchRatio = math.max(1.20, opts.maxStretchRatio or 1.75),

        snagEnabled = (opts.snagEnabled ~= false),
        snagFrictionThreshold = clamp(opts.snagFrictionThreshold or 0.55, 0.05, 1.0),
        snagReleaseEffort = math.max(0.25, opts.snagReleaseEffort or 1.25),
        snagSnapForce = math.max(30, opts.snagSnapForce or 125),
        snagSlipDistance = math.max(8, opts.snagSlipDistance or 26),
        snagCooldown = opts.snagCooldown or 0.45,
        drapeAnchors = opts.drapeAnchors or nil,
        needsDrapeSync = (opts.drapeAnchors ~= nil),

        grabRadius = opts.grabRadius or 40,
        grabMinFingers = opts.grabMinFingers or 1,
        grabStrength = clamp(opts.grabStrength or 0.78, 0.1, 1.0),
        reactionForce = opts.reactionForce or 0.42,

        stretchThreshold = opts.stretchThreshold or 1.14,
        slideSpeedThreshold = opts.slideSpeedThreshold or 45,

        spriteKey = opts.spriteKey or nil,
        spriteOpts = opts.spriteOpts or nil,
        useTexture = (opts.useTexture ~= false),
        color = opts.color or { 0.24, 0.44, 0.68, 0.92 },
        borderColor = opts.borderColor or { 0.56, 0.84, 1.0, 0.95 },
        accentColor = opts.accentColor or { 0.45, 0.92, 0.84, 0.92 },

        callbacks = {
            onStretch = opts.onStretch,
            onSlide = opts.onSlide,
            onSnag = opts.onSnag,
            onUnsnag = opts.onUnsnag,
            onTear = opts.onTear,
            onClearBody = opts.onClearBody
        },

        nodes = {},
        links = {},
        quadLinks = {},
        snagCooldowns = {},
        grabbedNode = nil,
        grabCluster = {},
        mesh = nil,
        maxStrain = 1.0,
        brokenCount = 0,
        tearCount = 0,
        snagCount = 0,
        contactCount = 0,
        hasTouchedBody = false,
        clearedBody = false,
        elapsedTime = 0,
        lastStretchTime = -10,
        lastSlideTime = -10,
        globalSnagCooldown = 0,
        drapeSettleTime = 0,
        lastSnagInfo = nil
    }, Cloth)

    self:buildGrid()
    return self
end

function Cloth:setCallback(name, fn)
    if self.callbacks[name] ~= nil or type(fn) == "function" then
        self.callbacks[name] = fn
    end
    return self
end

function Cloth:nodeIndex(col, row)
    return (row - 1) * self.cols + col
end

function Cloth:getNode(col, row)
    if col < 1 or col > self.cols or row < 1 or row > self.rows then
        return nil
    end
    return self.nodes[self:nodeIndex(col, row)]
end

function Cloth:resolveNodeCollision(col, row, idx)
    local map = self.nodeCollisionMap
    if type(map) == "function" then
        return map(col, row, idx, self.cols, self.rows) == true
    elseif type(map) == "table" then
        if map[idx] ~= nil then
            return map[idx] == true
        end
        local key = tostring(col) .. "," .. tostring(row)
        if map[key] ~= nil then
            return map[key] == true
        end
        if type(map[row]) == "table" and map[row][col] ~= nil then
            return map[row][col] == true
        end
        if type(map.rows) == "table" and map.rows[row] ~= nil then
            return map.rows[row] == true
        end
        if type(map.cols) == "table" and map.cols[col] ~= nil then
            return map.cols[col] == true
        end
    end
    return self.defaultNodeCollision == true
end

function Cloth:resolveSegmentCollision(a, b, kind, orientation, linkIdx)
    local map = self.segmentCollisionMap
    if type(map) == "function" then
        return map(a, b, kind, orientation, linkIdx, self.cols, self.rows) == true
    elseif type(map) == "table" then
        if map[linkIdx] ~= nil then
            return map[linkIdx] == true
        end
        local key1 = string.format("%d,%d-%d,%d", a.col, a.row, b.col, b.row)
        local key2 = string.format("%d,%d-%d,%d", b.col, b.row, a.col, a.row)
        if map[key1] ~= nil then return map[key1] == true end
        if map[key2] ~= nil then return map[key2] == true end
        if type(map.kind) == "table" and map.kind[kind] ~= nil then
            return map.kind[kind] == true
        end
        if type(map.orientation) == "table" and map.orientation[orientation] ~= nil then
            return map.orientation[orientation] == true
        end
        if type(map.rows) == "table" and a.row == b.row and map.rows[a.row] ~= nil then
            return map.rows[a.row] == true
        end
        if type(map.cols) == "table" and a.col == b.col and map.cols[a.col] ~= nil then
            return map.cols[a.col] == true
        end
    end
    return self.defaultSegmentCollision == true
end

function Cloth:setNodeCollision(col, row, enabled)
    if enabled == nil then
        -- Overload: setNodeCollision(nodeIdx, enabled)
        local node = self.nodes[col]
        if node then
            node.collidable = (row == true)
        end
        return self
    end
    local node = self:getNode(col, row)
    if node then
        node.collidable = (enabled == true)
    end
    return self
end

function Cloth:isNodeCollidable(col, row)
    local node = (row == nil) and self.nodes[col] or self:getNode(col, row)
    return node ~= nil and node.collidable == true
end

function Cloth:setSegmentCollision(linkIdx, enabled)
    local link = self.links[linkIdx]
    if link then
        link.collidable = (enabled == true)
    end
    return self
end

function Cloth:isSegmentCollidable(linkIdx)
    local link = self.links[linkIdx]
    return link ~= nil and link.collidable == true
end

function Cloth:getNodeCollisionCount()
    local total, active = #self.nodes, 0
    for _, n in ipairs(self.nodes) do
        if n.collidable then
            active = active + 1
        end
    end
    return active, total
end

function Cloth:getSegmentCollisionCount()
    local total, active = #self.links, 0
    for _, l in ipairs(self.links) do
        if l.collidable then
            active = active + 1
        end
    end
    return active, total
end

function Cloth:buildGrid()
    self.nodes = {}
    self.links = {}
    self.quadLinks = {}
    self.snagCooldowns = {}
    self.grabbedNode = nil
    self.grabCluster = {}
    self.brokenCount = 0
    self.tearCount = 0
    self.snagCount = 0
    self.contactCount = 0
    self.maxStrain = 1.0
    self.hasTouchedBody = (self.drapeAnchors ~= nil and #self.drapeAnchors > 0)
    self.clearedBody = false
    self.globalSnagCooldown = 0
    self.needsDrapeSync = (self.drapeAnchors ~= nil and #self.drapeAnchors > 0)

    local left = self.spawnX - self.width * 0.5
    local top = self.spawnY - self.height * 0.5
    local dx = self.width / (self.cols - 1)
    local dy = self.height / (self.rows - 1)

    for r = 1, self.rows do
        for c = 1, self.cols do
            local x = left + (c - 1) * dx
            local y = top + (r - 1) * dy
            local idx = #self.nodes + 1
            self.nodes[idx] = {
                id = idx,
                col = c,
                row = r,
                x = x,
                y = y,
                oldX = x,
                oldY = y,
                u = (c - 1) / (self.cols - 1),
                v = (r - 1) / (self.rows - 1),
                invMass = 1.0,
                pinned = false,
                collidable = self:resolveNodeCollision(c, r, idx),
                snag = nil,
                neighbors = {}
            }
        end
    end

    local function addLink(a, b, kind, orientation)
        local d = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
        local linkIdx = #self.links + 1
        local link = {
            id = linkIdx,
            a = a,
            b = b,
            restLength = math.max(1, d),
            kind = kind,
            orientation = orientation,
            collidable = self:resolveSegmentCollision(a, b, kind, orientation, linkIdx),
            lastContact = false,
            broken = false,
            strain = 1.0
        }
        self.links[linkIdx] = link
        if kind == "struct" then
            a.neighbors[#a.neighbors + 1] = b
            b.neighbors[#b.neighbors + 1] = a
        end
        return link
    end

    local hLinks = {}
    local vLinks = {}

    for r = 1, self.rows do
        for c = 1, self.cols do
            local n = self:getNode(c, r)
            if c < self.cols then
                hLinks[self:nodeIndex(c, r)] = addLink(n, self:getNode(c + 1, r), "struct", "h")
            end
            if r < self.rows then
                vLinks[self:nodeIndex(c, r)] = addLink(n, self:getNode(c, r + 1), "struct", "v")
            end
            if self.enableShear then
                if c < self.cols and r < self.rows then
                    addLink(n, self:getNode(c + 1, r + 1), "shear", "d")
                end
                if c > 1 and r < self.rows then
                    addLink(n, self:getNode(c - 1, r + 1), "shear", "d")
                end
            end
        end
    end

    for r = 1, self.rows - 1 do
        for c = 1, self.cols - 1 do
            self.quadLinks[#self.quadLinks + 1] = {
                tl = self:getNode(c, r),
                tr = self:getNode(c + 1, r),
                bl = self:getNode(c, r + 1),
                br = self:getNode(c + 1, r + 1),
                topLink = hLinks[self:nodeIndex(c, r)],
                botLink = hLinks[self:nodeIndex(c, r + 1)],
                leftLink = vLinks[self:nodeIndex(c, r)],
                rightLink = vLinks[self:nodeIndex(c + 1, r)]
            }
        end
    end
end

function Cloth:applyDrapeAnchors(bodyMesh)
    self.needsDrapeSync = false
    if not self.drapeAnchors or #self.drapeAnchors == 0 then
        return
    end

    local resolved = {}
    for _, anc in ipairs(self.drapeAnchors) do
        local node = self:getNode(anc.col, anc.row)
        if node then
            local ax, ay = node.x, node.y
            local cid = anc.bodyNodeId or ("anchor_" .. tostring(anc.col) .. "_" .. tostring(anc.row))
            if bodyMesh and anc.bodyNodeId and bodyMesh.getNodeWorldPosition then
                ax, ay = bodyMesh:getNodeWorldPosition(anc.bodyNodeId)
            end
            ax = ax + (anc.offsetX or 0)
            ay = ay + (anc.offsetY or 0)
            resolved[#resolved + 1] = {
                anc = anc,
                node = node,
                cid = cid,
                ax = ax,
                ay = ay
            }
        end
    end

    -- Refit grid smoothly between two top anchors so initial strain stays relaxed (~1.0)
    if #resolved >= 2 then
        table.sort(resolved, function(p, q)
            return p.anc.col < q.anc.col
        end)
        local leftA = resolved[1]
        local rightA = resolved[#resolved]
        local spanX = rightA.ax - leftA.ax
        local spanY = rightA.ay - leftA.ay
        local actualSpan = math.sqrt(spanX * spanX + spanY * spanY)
        local rowStep = self.height / (self.rows - 1)
        if actualSpan > 12 then
            local colSpan = math.max(1, rightA.anc.col - leftA.anc.col)
            for r = 1, self.rows do
                for c = 1, self.cols do
                    local n = self:getNode(c, r)
                    local t = (c - leftA.anc.col) / colSpan
                    local gx = leftA.ax + spanX * t
                    local gy = leftA.ay + spanY * t + (r - 1) * rowStep
                    n.x = gx
                    n.y = gy
                    n.oldX = gx
                    n.oldY = gy
                end
            end
            for _, link in ipairs(self.links) do
                local dx = link.b.x - link.a.x
                local dy = link.b.y - link.a.y
                link.restLength = math.max(4, math.sqrt(dx * dx + dy * dy))
            end
        end
    end

    self.drapeSettleTime = 0.20

    for _, item in ipairs(resolved) do
        local node = item.node
        local anc = item.anc
        node.x = item.ax
        node.y = item.ay
        node.oldX = item.ax
        node.oldY = item.ay
        local effort = self.snagReleaseEffort * (anc.effortMultiplier or 1.0)
        if self:addSnag(node, item.cid, "body", item.ax, item.ay, effort, anc.nx or 0, anc.ny or -1, true) then
            node.snag.offsetX = anc.offsetX or 0
            node.snag.offsetY = anc.offsetY or 0
        end
    end
end

function Cloth:reset(bodyMesh)
    self:buildGrid()
    if bodyMesh then
        self:applyDrapeAnchors(bodyMesh)
    end
    return self
end

function Cloth:fireCallback(name, payload)
    local fn = self.callbacks[name]
    if fn then
        payload.cloth = self
        payload.clothId = self.id
        fn(payload)
    end
end

function Cloth:addSnag(node, colliderId, colliderType, ax, ay, releaseEffort, nx, ny, silent)
    if not node or node.snag then
        return false
    end
    if (not silent) and (not node.collidable) then
        return false
    end
    local cd = self.snagCooldowns[colliderId]
    if cd and cd > 0 then
        return false
    end
    if (not silent) and self.globalSnagCooldown > 0 then
        return false
    end

    node.snag = {
        colliderId = colliderId,
        colliderType = colliderType,
        anchorX = ax or node.x,
        anchorY = ay or node.y,
        offsetX = 0,
        offsetY = 0,
        surfNx = nx or 0,
        surfNy = ny or -1,
        effort = 0,
        releaseEffort = releaseEffort or self.snagReleaseEffort,
        slideDist = 0,
        time = 0
    }
    self.snagCount = self.snagCount + 1
    self.lastSnagInfo = {
        nodeId = node.id,
        colliderId = colliderId,
        colliderType = colliderType
    }

    if not silent then
        self:fireCallback("onSnag", {
            node = node,
            colliderId = colliderId,
            colliderType = colliderType,
            x = node.x,
            y = node.y
        })
    end
    return true
end

function Cloth:unsnagNode(node, reason, popX, popY)
    if not node or not node.snag then
        return false
    end
    local s = node.snag
    self.snagCooldowns[s.colliderId] = self.snagCooldown
    self.globalSnagCooldown = 0.42
    node.snag = nil
    self.snagCount = math.max(0, self.snagCount - 1)

    if popX or popY then
        node.oldX = node.x - (popX or 0)
        node.oldY = node.y - (popY or 0)
    end

    self:fireCallback("onUnsnag", {
        node = node,
        colliderId = s.colliderId,
        colliderType = s.colliderType,
        reason = reason or "effort",
        effort = s.effort,
        slideDist = s.slideDist,
        x = node.x,
        y = node.y
    })
    return true
end

function Cloth:releaseAllSnags(reason)
    for _, node in ipairs(self.nodes) do
        if node.snag then
            self:unsnagNode(node, reason or "manual", 0, 0)
        end
    end
    return self
end

function Cloth:pullNode(nodeOrIdx, tx, ty, strength)
    local node = (type(nodeOrIdx) == "table") and nodeOrIdx or self.nodes[nodeOrIdx]
    if not node then
        return self
    end
    local s = clamp(strength or 0.85, 0.05, 1.0)
    if node.snag then
        -- Tug directly on snagged node's effort/slide
        local dx = tx - node.x
        local dy = ty - node.y
        local dist = math.sqrt(dx * dx + dy * dy)
        if dist > 1 then
            node.snag.effort = node.snag.effort + (dist / math.max(1, self.snagSnapForce)) * 0.45
            local txAxis = -node.snag.surfNy
            local tyAxis = node.snag.surfNx
            local tang = math.abs(dx * txAxis + dy * tyAxis)
            if tang > dist * 0.45 then
                node.snag.slideDist = node.snag.slideDist + tang * 0.35
            end
        end
        return self
    end
    node.x = node.x + (tx - node.x) * s
    node.y = node.y + (ty - node.y) * s
    return self
end

function Cloth:getCentroid()
    local sx, sy, count = 0, 0, #self.nodes
    if count == 0 then
        return self.spawnX, self.spawnY
    end
    for _, n in ipairs(self.nodes) do
        sx = sx + n.x
        sy = sy + n.y
    end
    return sx / count, sy / count
end

function Cloth:containsPoint(px, py, pad)
    local p = pad or 24
    local minX, maxX = math.huge, -math.huge
    local minY, maxY = math.huge, -math.huge
    for _, n in ipairs(self.nodes) do
        if n.x < minX then minX = n.x end
        if n.x > maxX then maxX = n.x end
        if n.y < minY then minY = n.y end
        if n.y > maxY then maxY = n.y end
    end
    return px >= (minX - p) and px <= (maxX + p) and py >= (minY - p) and py <= (maxY + p)
end

function Cloth:isGrabbed()
    return self.grabbedNode ~= nil
end

function Cloth:isBroken()
    return self.brokenCount > 0
end

function Cloth:getStats()
    return {
        snagCount = self.snagCount,
        brokenCount = self.brokenCount,
        tearCount = self.tearCount,
        maxStrain = self.maxStrain,
        contactCount = self.contactCount,
        clearedBody = self.clearedBody,
        grabbed = (self.grabbedNode ~= nil)
    }
end

local function updateColliderAnchorForSnag(snag, bodyMesh, parts, limbs)
    if snag.colliderType == "body" and bodyMesh and bodyMesh.getNodeWorldPosition then
        local bNode = bodyMesh:getNode(snag.colliderId)
        if bNode then
            snag.anchorX = bNode.x + snag.offsetX
            snag.anchorY = bNode.y + snag.offsetY
            return true
        end
    elseif snag.colliderType == "part" and parts then
        for _, p in ipairs(parts) do
            if p.id == snag.colliderId and p.visible then
                local px, py = p:getWorldPosition()
                snag.anchorX = px + snag.offsetX
                snag.anchorY = py + snag.offsetY
                return true
            end
        end
    elseif snag.colliderType == "limb" and limbs then
        for _, limb in ipairs(limbs) do
            if limb and limb.getCollisionNodes then
                for _, ln in ipairs(limb:getCollisionNodes()) do
                    if ln.id == snag.colliderId then
                        snag.anchorX = ln.x + snag.offsetX
                        snag.anchorY = ln.y + snag.offsetY
                        return true
                    end
                end
            end
        end
    end
    return true
end

function Cloth:updateSnags(dt, hand, bodyMesh, parts, limbs)
    local activeSnags = 0
    local cx, cy = nil, nil
    if hand and hand:isInContact() then
        cx, cy = hand:getContactPoint()
    end

    for _, node in ipairs(self.nodes) do
        local s = node.snag
        if s then
            s.time = s.time + dt
            updateColliderAnchorForSnag(s, bodyMesh, parts, limbs)
            node.x = s.anchorX
            node.y = s.anchorY
            node.oldX = s.anchorX
            node.oldY = s.anchorY

            -- Compute pull from neighboring unbroken links + direct hand pull if grabbed
            local sumDx, sumDy, nCount = 0, 0, 0
            for _, nb in ipairs(node.neighbors) do
                sumDx = sumDx + (nb.x - node.x)
                sumDy = sumDy + (nb.y - node.y)
                nCount = nCount + 1
            end

            local pullDx, pullDy = 0, 0
            if nCount > 0 then
                pullDx = sumDx / nCount
                pullDy = sumDy / nCount
            end

            if self.grabbedNode == node and cx and cy then
                pullDx = pullDx + (cx - node.x) * 0.85
                pullDy = pullDy + (cy - node.y) * 0.85
            elseif self.grabbedNode and cx and cy then
                -- Propagate extra hand tension toward snags when another node of the same cloth is grabbed
                local hdx = cx - node.x
                local hdy = cy - node.y
                local hdist = math.sqrt(hdx * hdx + hdy * hdy)
                if hdist > 1e-4 then
                    local weight = clamp((hdist - 25) / 95, 0, 1.5)
                    pullDx = pullDx + (hdx / hdist) * weight * 105
                    pullDy = pullDy + (hdy / hdist) * weight * 105
                end
            end

            local pullLen = math.sqrt(pullDx * pullDx + pullDy * pullDy)
            if pullLen > 4 then
                local txAxis = -s.surfNy
                local tyAxis = s.surfNx
                local tangComp = math.abs(pullDx * txAxis + pullDy * tyAxis)
                local normRatio = tangComp / pullLen

                -- Guided slide release along tangent of obstacle
                if normRatio >= 0.45 and pullLen >= 10 then
                    s.slideDist = s.slideDist + tangComp * dt * 2.2
                else
                    s.slideDist = math.max(0, s.slideDist - 10 * dt)
                end

                -- Effort buildup from sustained tension or hard pulls
                if pullLen >= 16 then
                    local factor = (pullLen / self.snagSnapForce) * (2.6 + self.elasticity)
                    s.effort = s.effort + factor * dt * 2.2
                else
                    s.effort = math.max(0, s.effort - 0.18 * dt)
                end

                if s.slideDist >= self.snagSlipDistance then
                    self:unsnagNode(node, "guided_slide", (pullDx / pullLen) * 3.5, (pullDy / pullLen) * 3.5)
                elseif s.effort >= s.releaseEffort then
                    self:unsnagNode(node, "effort", (pullDx / pullLen) * 5.5, (pullDy / pullLen) * 5.5)
                else
                    activeSnags = activeSnags + 1
                end
            else
                s.effort = math.max(0, s.effort - 0.12 * dt)
                activeSnags = activeSnags + 1
            end
        end
    end

    self.snagCount = activeSnags
end

function Cloth:updateHandGrab(hand, canGrab)
    if (not canGrab) or (not hand) or (not hand:isInContact()) then
        self.grabbedNode = nil
        self.grabCluster = {}
        return false
    end

    local isConstrained = hand:isPositionConstrained()
    if isConstrained then
        self.grabbedNode = nil
        self.grabCluster = {}
        return false
    end

    local fingerCount = hand:getExtendedCount()
    if fingerCount < self.grabMinFingers then
        self.grabbedNode = nil
        self.grabCluster = {}
        return false
    end

    local cx, cy = hand:getContactPoint()

    if not self.grabbedNode then
        local bestNode = nil
        local bestDistSq = self.grabRadius * self.grabRadius
        for _, node in ipairs(self.nodes) do
            local dSq = (node.x - cx) ^ 2 + (node.y - cy) ^ 2
            if dSq <= bestDistSq then
                bestDistSq = dSq
                bestNode = node
            end
        end
        if bestNode then
            self.grabbedNode = bestNode
            self.grabCluster = {}
            for _, nb in ipairs(bestNode.neighbors) do
                self.grabCluster[#self.grabCluster + 1] = nb
            end
        end
    end

    if self.grabbedNode then
        local grip = clamp(self.grabStrength * (0.65 + fingerCount * 0.08), 0.25, 0.98)
        local n = self.grabbedNode
        if not n.snag then
            n.x = n.x + (cx - n.x) * grip
            n.y = n.y + (cy - n.y) * grip
            n.oldX = n.x - (cx - n.oldX) * 0.12
            n.oldY = n.y - (cy - n.oldY) * 0.12
        end
        for _, nb in ipairs(self.grabCluster) do
            if not nb.snag then
                nb.x = nb.x + (cx - nb.x) * (grip * 0.28)
                nb.y = nb.y + (cy - nb.y) * (grip * 0.28)
            end
        end
        return true
    end

    return false
end

function Cloth:solveConstraints(dt)
    local maxStrain = 1.0
    local stiff = self.stiffness

    for iter = 1, self.iterations do
        local isFinal = (iter == self.iterations)
        for _, link in ipairs(self.links) do
            if not link.broken then
                local a = link.a
                local b = link.b
                local dx = b.x - a.x
                local dy = b.y - a.y
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist > 1e-5 then
                    local strain = dist / link.restLength
                    link.strain = strain
                    if isFinal and strain > maxStrain then
                        maxStrain = strain
                    end

                    -- Tearing is ONLY allowed when explicitly enabled (self.breakable == true)
                    if self.breakable and (self.drapeSettleTime <= 0) and iter == 1 and strain >= self.tearThreshold then
                        link.broken = true
                        self.brokenCount = self.brokenCount + 1
                        self.tearCount = self.tearCount + 1
                        if a.snag then
                            self:unsnagNode(a, "tear", 0, 0)
                        end
                        if b.snag then
                            self:unsnagNode(b, "tear", 0, 0)
                        end
                        self:fireCallback("onTear", {
                            link = link,
                            strain = strain,
                            x = (a.x + b.x) * 0.5,
                            y = (a.y + b.y) * 0.5
                        })
                    else
                        local targetDist = link.restLength
                        local diff = (dist - targetDist) / dist
                        local corrScale = stiff

                        -- Non-breakable cloth enforces an elastic ceiling so extreme pulls cannot break or explode it
                        if (not self.breakable) and strain > self.maxStretchRatio then
                            local excessDist = dist - link.restLength * self.maxStretchRatio
                            local hardDiff = excessDist / dist
                            corrScale = 1.0
                            diff = math.max(diff * stiff, hardDiff)
                        else
                            diff = diff * corrScale
                        end

                        local aFixed = a.pinned or (a.snag ~= nil)
                        local bFixed = b.pinned or (b.snag ~= nil)
                        local wA = aFixed and 0 or a.invMass
                        local wB = bFixed and 0 or b.invMass
                        local wSum = wA + wB
                        if wSum > 0 then
                            local cx = dx * diff
                            local cy = dy * diff
                            a.x = a.x + cx * (wA / wSum)
                            a.y = a.y + cy * (wA / wSum)
                            b.x = b.x - cx * (wB / wSum)
                            b.y = b.y - cy * (wB / wSum)
                        end
                    end
                end
            end
        end
    end

    self.maxStrain = maxStrain
    if maxStrain >= self.stretchThreshold and (self.elapsedTime - self.lastStretchTime) >= 0.25 then
        self.lastStretchTime = self.elapsedTime
        local cx, cy = self:getCentroid()
        self:fireCallback("onStretch", {
            strain = maxStrain,
            x = cx,
            y = cy
        })
    end
end

local function pushSegmentEndpoints(a, b, t, nx, ny, pen)
    local wA = (a.pinned or a.snag) and 0 or (1 - t)
    local wB = (b.pinned or b.snag) and 0 or t
    local wSum = wA + wB
    if wSum > 1e-5 then
        local sA = (wA / wSum) * pen
        local sB = (wB / wSum) * pen
        a.x = a.x + nx * sA
        a.y = a.y + ny * sA
        b.x = b.x + nx * sB
        b.y = b.y + ny * sB
    end
end

function Cloth:collideSegmentsWithColliders(dt, bodyMesh, parts, limbs)
    local contacts = 0
    local maxSlideSpeed = 0
    local slideX, slideY = 0, 0
    local sr = self.segmentRadius
    local react = self.reactionForce

    for _, link in ipairs(self.links) do
        link.lastContact = false
        if (not link.broken) and link.collidable then
            local a = link.a
            local b = link.b
            local segVx = ((a.x - a.oldX) + (b.x - b.oldX)) * 0.5 / dt
            local segVy = ((a.y - a.oldY) + (b.y - b.oldY)) * 0.5 / dt

            -- 1. Segment vs BodyMesh nodes
            if bodyMesh and bodyMesh.getNodes then
                for _, bNode in ipairs(bodyMesh:getNodes()) do
                    local cx, cy, t = closestPointOnSegment(bNode.x, bNode.y, a.x, a.y, b.x, b.y)
                    local minDist = bNode.radius + sr
                    local dx = cx - bNode.x
                    local dy = cy - bNode.y
                    local dSq = dx * dx + dy * dy
                    if dSq < minDist * minDist then
                        local dist = math.sqrt(dSq)
                        local nx = (dist > 1e-5) and (dx / dist) or 0
                        local ny = (dist > 1e-5) and (dy / dist) or -1
                        local pen = minDist - dist
                        pushSegmentEndpoints(a, b, t, nx, ny, pen)
                        contacts = contacts + 1
                        link.lastContact = true

                        local relVx = segVx - (bNode.vx or 0)
                        local relVy = segVy - (bNode.vy or 0)
                        local tangSpeed = math.abs(relVx * (-ny) + relVy * nx)
                        if tangSpeed > maxSlideSpeed then
                            maxSlideSpeed = tangSpeed
                            slideX, slideY = cx, cy
                        end
                        if bNode.spring then
                            bNode.spring:impulse(-nx * pen * react * 6, -ny * pen * react * 6)
                        end
                    end
                end
            end

            -- 2. Segment vs PartObjects
            if parts then
                for _, part in ipairs(parts) do
                    if part.visible and part.id ~= "capsula_cavidad" then
                        local hit = false
                        local pushNx, pushNy, pen, hitT = 0, 0, 0, 0.5
                        if part.shape == "circle" then
                            local px, py = part:getWorldPosition()
                            local cx, cy, t = closestPointOnSegment(px, py, a.x, a.y, b.x, b.y)
                            local minDist = part.radius * math.max(part.scaleX, part.scaleY) + sr
                            local dx = cx - px
                            local dy = cy - py
                            local dSq = dx * dx + dy * dy
                            if dSq < minDist * minDist then
                                local dist = math.sqrt(dSq)
                                pushNx = (dist > 1e-5) and (dx / dist) or 0
                                pushNy = (dist > 1e-5) and (dy / dist) or -1
                                pen = minDist - dist
                                hitT = t
                                hit = true
                            end
                        else
                            local mx = (a.x + b.x) * 0.5
                            local my = (a.y + b.y) * 0.5
                            local lx, ly = part:worldToLocal(mx, my)
                            local hw = part.width * 0.5 + sr / math.max(0.1, part.scaleX)
                            local hh = part.height * 0.5 + sr / math.max(0.1, part.scaleY)
                            if math.abs(lx) < hw and math.abs(ly) < hh then
                                local ox = hw - math.abs(lx)
                                local oy = hh - math.abs(ly)
                                if ox < oy then
                                    pushNx = (lx >= 0) and 1 or -1
                                    pushNy = 0
                                    pen = ox
                                else
                                    pushNx = 0
                                    pushNy = (ly >= 0) and 1 or -1
                                    pen = oy
                                end
                                hit = true
                            end
                        end

                        if hit then
                            pushSegmentEndpoints(a, b, hitT, pushNx, pushNy, pen)
                            contacts = contacts + 1
                            link.lastContact = true
                            local spd = math.sqrt(segVx * segVx + segVy * segVy)
                            if spd > maxSlideSpeed then
                                maxSlideSpeed = spd
                                slideX, slideY = (a.x + b.x) * 0.5, (a.y + b.y) * 0.5
                            end
                            part:impulse(-pushNx * pen * react * 8, -pushNy * pen * react * 8)
                            if part.applySoftPressure then
                                part:applySoftPressure(-pushNx, -pushNy, clamp(pen / 14, 0.2, 1.0))
                            end
                        end
                    end
                end
            end

            -- 3. Segment vs Limb collision nodes
            if limbs then
                for _, limb in ipairs(limbs) do
                    if limb and limb.visible and limb.getCollisionNodes then
                        for _, ln in ipairs(limb:getCollisionNodes()) do
                            local cx, cy, t = closestPointOnSegment(ln.x, ln.y, a.x, a.y, b.x, b.y)
                            local minDist = ln.radius + sr
                            local dx = cx - ln.x
                            local dy = cy - ln.y
                            local dSq = dx * dx + dy * dy
                            if dSq < minDist * minDist then
                                local dist = math.sqrt(dSq)
                                local nx = (dist > 1e-5) and (dx / dist) or 0
                                local ny = (dist > 1e-5) and (dy / dist) or -1
                                local pen = minDist - dist
                                pushSegmentEndpoints(a, b, t, nx, ny, pen)
                                contacts = contacts + 1
                                link.lastContact = true

                                local spd = math.sqrt((segVx - (ln.vx or 0)) ^ 2 + (segVy - (ln.vy or 0)) ^ 2)
                                if spd > maxSlideSpeed then
                                    maxSlideSpeed = spd
                                    slideX, slideY = cx, cy
                                end
                                limb:impulse(1, (-nx * pen * react) * 0.05, -nx * pen * react * 4, -ny * pen * react * 4)
                            end
                        end
                    end
                end
            end
        end
    end

    return contacts, maxSlideSpeed, slideX, slideY
end

function Cloth:collideWithColliders(dt, bodyMesh, parts, limbs)
    local contacts = 0
    local maxSlideSpeed = 0
    local slideX, slideY = 0, 0
    local nr = self.nodeRadius
    local react = self.reactionForce

    for _, node in ipairs(self.nodes) do
        if node.collidable and (not node.pinned) and (not node.snag) then
            local vx = (node.x - node.oldX) / dt
            local vy = (node.y - node.oldY) / dt

            -- 1. BodyMesh guide nodes
            if bodyMesh and bodyMesh.getNodes then
                for _, bNode in ipairs(bodyMesh:getNodes()) do
                    local minDist = bNode.radius + nr
                    local dx = node.x - bNode.x
                    local dy = node.y - bNode.y
                    local dSq = dx * dx + dy * dy
                    if dSq < minDist * minDist then
                        local dist = math.sqrt(dSq)
                        local nx, ny = 0, -1
                        if dist > 1e-5 then
                            nx, ny = dx / dist, dy / dist
                        end
                        local pen = minDist - dist
                        node.x = node.x + nx * pen
                        node.y = node.y + ny * pen
                        contacts = contacts + 1

                        -- Tangential friction & bilateral push onto soft body node
                        local relVx = vx - (bNode.vx or 0)
                        local relVy = vy - (bNode.vy or 0)
                        local tx, ty = -ny, nx
                        local tangSpeed = math.abs(relVx * tx + relVy * ty)
                        if tangSpeed > maxSlideSpeed then
                            maxSlideSpeed = tangSpeed
                            slideX, slideY = node.x, node.y
                        end

                        local fric = clamp(1 - (bNode.snagFriction or 0.3) * 0.28, 0.4, 0.98)
                        node.oldX = node.x - (node.x - node.oldX) * fric
                        node.oldY = node.y - (node.y - node.oldY) * fric

                        if bNode.spring then
                            bNode.spring:impulse(-nx * pen * react * 8, -ny * pen * react * 8)
                        end

                        if self.snagEnabled and (not self.grabbedNode) and (bNode.pinCloth or (bNode.snagFriction or 0) >= self.snagFrictionThreshold) then
                            if self.grabbedNode ~= node and tangSpeed >= 38 and math.random() < 0.08 then
                                if self:addSnag(node, bNode.id, "body", bNode.x + nx * minDist, bNode.y + ny * minDist,
                                        self.snagReleaseEffort, nx, ny) then
                                    node.snag.offsetX = nx * minDist
                                    node.snag.offsetY = ny * minDist
                                end
                            end
                        end
                    end
                end
            end

            -- 2. PartObjects (oriented box or circle)
            if parts then
                for _, part in ipairs(parts) do
                    if part.visible and part.id ~= "capsula_cavidad" then
                        local hit = false
                        local pushNx, pushNy, pen = 0, 0, 0
                        if part.shape == "circle" then
                            local px, py = part:getWorldPosition()
                            local minDist = part.radius * math.max(part.scaleX, part.scaleY) + nr
                            local dx = node.x - px
                            local dy = node.y - py
                            local dSq = dx * dx + dy * dy
                            if dSq < minDist * minDist then
                                local dist = math.sqrt(dSq)
                                pushNx = (dist > 1e-5) and (dx / dist) or 0
                                pushNy = (dist > 1e-5) and (dy / dist) or -1
                                pen = minDist - dist
                                node.x = node.x + pushNx * pen
                                node.y = node.y + pushNy * pen
                                hit = true
                            end
                        else
                            local lx, ly = part:worldToLocal(node.x, node.y)
                            local hw = part.width * 0.5 + nr / math.max(0.1, part.scaleX)
                            local hh = part.height * 0.5 + nr / math.max(0.1, part.scaleY)
                            if math.abs(lx) < hw and math.abs(ly) < hh then
                                local ox = hw - math.abs(lx)
                                local oy = hh - math.abs(ly)
                                local nlx, nly = lx, ly
                                if ox < oy then
                                    nlx = (lx >= 0) and hw or -hw
                                    pushNx = (lx >= 0) and 1 or -1
                                    pushNy = 0
                                    pen = ox
                                else
                                    nly = (ly >= 0) and hh or -hh
                                    pushNx = 0
                                    pushNy = (ly >= 0) and 1 or -1
                                    pen = oy
                                end
                                node.x, node.y = part:localToWorld(nlx, nly)
                                hit = true
                            end
                        end

                        if hit then
                            contacts = contacts + 1
                            local spd = math.sqrt(vx * vx + vy * vy)
                            if spd > maxSlideSpeed then
                                maxSlideSpeed = spd
                                slideX, slideY = node.x, node.y
                            end
                            part:impulse(-pushNx * pen * react * 12, -pushNy * pen * react * 12)
                            if part.applySoftPressure then
                                part:applySoftPressure(-pushNx, -pushNy, clamp(pen / 14, 0.2, 1.0))
                            end

                            if self.snagEnabled and (not self.grabbedNode) and spd >= 45 and math.random() < 0.06 then
                                local px, py = part:getWorldPosition()
                                if self:addSnag(node, part.id, "part", node.x, node.y, self.snagReleaseEffort * 0.9, pushNx, pushNy) then
                                    node.snag.offsetX = node.x - px
                                    node.snag.offsetY = node.y - py
                                end
                            end
                        end
                    end
                end
            end

            -- 3. Articulated Limbs (capsules)
            if limbs then
                for _, limb in ipairs(limbs) do
                    if limb and limb.visible and limb.getCollisionCapsules then
                        for segIdx, cap in ipairs(limb:getCollisionCapsules()) do
                            local cx, cy = closestPointOnSegment(node.x, node.y, cap.x1, cap.y1, cap.x2, cap.y2)
                            local minDist = cap.radius + nr
                            local dx = node.x - cx
                            local dy = node.y - cy
                            local dSq = dx * dx + dy * dy
                            if dSq < minDist * minDist then
                                local dist = math.sqrt(dSq)
                                local nx = (dist > 1e-5) and (dx / dist) or 0
                                local ny = (dist > 1e-5) and (dy / dist) or -1
                                local pen = minDist - dist
                                node.x = node.x + nx * pen
                                node.y = node.y + ny * pen
                                contacts = contacts + 1

                                local relVx = vx - (cap.vx or 0)
                                local relVy = vy - (cap.vy or 0)
                                local spd = math.sqrt(relVx * relVx + relVy * relVy)
                                if spd > maxSlideSpeed then
                                    maxSlideSpeed = spd
                                    slideX, slideY = node.x, node.y
                                end

                                limb:impulse(segIdx, (-nx * pen * react) * 0.08, -nx * pen * react * 6, -ny * pen * react * 6)

                                if self.snagEnabled and (not self.grabbedNode) and spd >= 42 and math.random() < 0.07 then
                                    local pivotId = limb.id .. "_pivot_" .. tostring(segIdx)
                                    local px, py = cap.x1, cap.y1
                                    if self:addSnag(node, pivotId, "limb", node.x, node.y, self.snagReleaseEffort * 0.85, nx, ny) then
                                        node.snag.offsetX = node.x - px
                                        node.snag.offsetY = node.y - py
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local segContacts, segMaxSlide, segSlideX, segSlideY = self:collideSegmentsWithColliders(dt, bodyMesh, parts, limbs)
    contacts = contacts + segContacts
    if segMaxSlide > maxSlideSpeed then
        maxSlideSpeed = segMaxSlide
        slideX, slideY = segSlideX, segSlideY
    end

    self.contactCount = contacts
    if contacts > 0 or self.snagCount > 0 then
        self.hasTouchedBody = true
        self.clearedBody = false
    elseif self.hasTouchedBody and (not self.clearedBody) then
        local cx, cy = self:getCentroid()
        local stillNearBody = false
        if bodyMesh and bodyMesh.baseX and bodyMesh.baseY then
            local bdx = math.abs(cx - bodyMesh.baseX)
            local bdy = math.abs(cy - bodyMesh.baseY)
            if bdx < (bodyMesh.width * 0.50) and bdy < (bodyMesh.height * 0.50) then
                stillNearBody = true
            end
        end
        if not stillNearBody then
            self.clearedBody = true
            self:fireCallback("onClearBody", { x = cx, y = cy })
        end
    end

    if contacts > 0 and maxSlideSpeed >= self.slideSpeedThreshold and (self.elapsedTime - self.lastSlideTime) >= 0.22 then
        self.lastSlideTime = self.elapsedTime
        self:fireCallback("onSlide", {
            speed = maxSlideSpeed,
            x = slideX,
            y = slideY,
            contacts = contacts
        })
    end
end

function Cloth:update(dt, ctx)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end
    ctx = ctx or {}
    self.elapsedTime = self.elapsedTime + clamped

    if self.needsDrapeSync then
        self:applyDrapeAnchors(ctx.bodyMesh)
    end

    if self.globalSnagCooldown > 0 then
        self.globalSnagCooldown = math.max(0, self.globalSnagCooldown - clamped)
    end
    if self.drapeSettleTime > 0 then
        self.drapeSettleTime = math.max(0, self.drapeSettleTime - clamped)
    end

    for k, cd in pairs(self.snagCooldowns) do
        local rem = cd - clamped
        if rem <= 0 then
            self.snagCooldowns[k] = nil
        else
            self.snagCooldowns[k] = rem
        end
    end

    local hand = ctx.hand
    local canGrab = (ctx.canGrab ~= false)
    self:updateHandGrab(hand, canGrab)

    -- Verlet integration (sin gravedad: la tela conserva su posición al soltarse)
    local damp = self.damping
    local maxStep = 28

    for _, node in ipairs(self.nodes) do
        if (not node.pinned) and (not node.snag) then
            local vx = clamp((node.x - node.oldX) * damp, -maxStep, maxStep)
            local vy = clamp((node.y - node.oldY) * damp, -maxStep, maxStep)
            node.oldX = node.x
            node.oldY = node.y
            node.x = node.x + vx
            node.y = node.y + vy
        end
    end

    self:updateSnags(clamped, hand, ctx.bodyMesh, ctx.parts, ctx.limbs)
    self:solveConstraints(clamped)
    self:collideWithColliders(clamped, ctx.bodyMesh, ctx.parts, ctx.limbs)
end

function Cloth.updateAll(cloths, dt, ctx)
    if not cloths or #cloths == 0 then
        return
    end
    ctx = ctx or {}
    local hand = ctx.hand
    local grabbedIdx = nil

    -- Topmost visible cloth already grabbed or closest under active hand keeps grab exclusivity
    local sorted = {}
    for i, c in ipairs(cloths) do
        sorted[i] = c
        if c:isGrabbed() then
            grabbedIdx = c
        end
    end
    table.sort(sorted, function(a, b)
        return (a.zIndex or 0) > (b.zIndex or 0)
    end)

    local claimAssigned = (grabbedIdx ~= nil)
    for _, c in ipairs(sorted) do
        local allowGrab = false
        if c == grabbedIdx then
            allowGrab = true
        elseif (not claimAssigned) and hand and hand:isInContact() and hand:getExtendedCount() >= c.grabMinFingers then
            local cx, cy = hand:getContactPoint()
            if c:containsPoint(cx, cy, c.grabRadius) then
                allowGrab = true
                claimAssigned = true
            end
        end
        c:update(dt, {
            hand = hand,
            entity = ctx.entity,
            bodyMesh = ctx.bodyMesh,
            parts = ctx.parts,
            limbs = ctx.limbs,
            canGrab = allowGrab
        })
    end
end

function Cloth:ensureMesh(drawable)
    local verts = {}
    local col = self.color
    local r, g, b, a = col[1], col[2], col[3], col[4] or 0.92

    for _, q in ipairs(self.quadLinks) do
        local intact = (not q.topLink.broken)
            and (not q.botLink.broken)
            and (not q.leftLink.broken)
            and (not q.rightLink.broken)
        if intact then
            local tl, tr, bl, br = q.tl, q.tr, q.bl, q.br
            -- Triangle 1: tl, tr, br
            verts[#verts + 1] = { tl.x, tl.y, tl.u, tl.v, 1, 1, 1, a }
            verts[#verts + 1] = { tr.x, tr.y, tr.u, tr.v, 1, 1, 1, a }
            verts[#verts + 1] = { br.x, br.y, br.u, br.v, 1, 1, 1, a }
            -- Triangle 2: tl, br, bl
            verts[#verts + 1] = { tl.x, tl.y, tl.u, tl.v, 1, 1, 1, a }
            verts[#verts + 1] = { br.x, br.y, br.u, br.v, 1, 1, 1, a }
            verts[#verts + 1] = { bl.x, bl.y, bl.u, bl.v, 1, 1, 1, a }
        end
    end

    if #verts < 3 then
        return nil, 0
    end

    if (not self.mesh) or (self.mesh:getVertexCount() ~= #verts) then
        self.mesh = love.graphics.newMesh(VERTEX_FORMAT, verts, "triangles", "stream")
    else
        self.mesh:setVertices(verts)
    end
    self.mesh:setTexture(drawable)
    return self.mesh, #verts
end

function Cloth:draw(debugMode)
    if not self.visible then
        return
    end

    if self.useTexture and self.spriteKey then
        local drawable = Assets.get(self.spriteKey, self.width, self.height, self.spriteOpts or {
            shape = "cloth_fabric",
            bgColor = self.color,
            borderColor = self.borderColor,
            accentColor = self.accentColor
        })
        local mesh, count = self:ensureMesh(drawable)
        if mesh and count >= 3 then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(mesh)
        end
    else
        local col = self.color
        for _, q in ipairs(self.quadLinks) do
            if (not q.topLink.broken) and (not q.botLink.broken) and (not q.leftLink.broken) and (not q.rightLink.broken) then
                love.graphics.setColor(col[1], col[2], col[3], col[4] or 0.90)
                love.graphics.polygon("fill", q.tl.x, q.tl.y, q.tr.x, q.tr.y, q.br.x, q.br.y, q.bl.x, q.bl.y)
            end
        end
    end

    -- Subtle structural seam lines (visualizing stretch, tears, and collidable edges in debug)
    love.graphics.setLineWidth(1.3)
    for _, link in ipairs(self.links) do
        if (not link.broken) and link.kind == "struct" then
            local tension = clamp((link.strain - 1.0) / 0.65, 0, 1)
            local bc = self.borderColor
            if debugMode and link.collidable then
                if link.lastContact then
                    love.graphics.setColor(1.0, 0.72, 0.28, 0.96)
                else
                    love.graphics.setColor(0.36, 0.95, 0.80, 0.85)
                end
            else
                love.graphics.setColor(
                    bc[1] + (1 - bc[1]) * tension,
                    bc[2] * (1 - tension * 0.45),
                    bc[3] * (1 - tension * 0.55),
                    (debugMode and not link.collidable) and 0.22 or (0.35 + tension * 0.50)
                )
            end
            love.graphics.line(link.a.x, link.a.y, link.b.x, link.b.y)
        end
    end

    -- Snag pin indicators (always visible subtly when snagged)
    for _, node in ipairs(self.nodes) do
        if node.snag then
            love.graphics.setColor(1.0, 0.72, 0.28, 0.92)
            love.graphics.circle("fill", node.x, node.y, 4.5)
            love.graphics.setColor(0.08, 0.10, 0.14, 0.95)
            love.graphics.setLineWidth(1.4)
            love.graphics.circle("line", node.x, node.y, 4.5)
        end
    end

    if debugMode then
        for _, node in ipairs(self.nodes) do
            if node.snag then
                love.graphics.setColor(1.0, 0.68, 0.24, 0.95)
                love.graphics.circle("line", node.x, node.y, 8)
                love.graphics.print(string.format("snag %.0f%%", clamp(node.snag.effort / node.snag.releaseEffort, 0, 1) * 100),
                    node.x + 8, node.y - 8)
            elseif node == self.grabbedNode then
                love.graphics.setColor(0.36, 0.96, 0.80, 0.95)
                love.graphics.circle("fill", node.x, node.y, 5.5)
            elseif node.collidable then
                love.graphics.setColor(0.46, 0.92, 1.0, 0.88)
                love.graphics.circle("fill", node.x, node.y, 3.2)
            else
                love.graphics.setColor(0.65, 0.72, 0.84, 0.30)
                love.graphics.circle("fill", node.x, node.y, 1.8)
            end
        end

        local cx, cy = self:getCentroid()
        local tag = string.format("%s [brk=%s snag=%d rot=%d]", self.id,
            self.breakable and "SI" or "NO", self.snagCount, self.brokenCount)
        love.graphics.setColor(0.05, 0.08, 0.12, 0.82)
        love.graphics.rectangle("fill", cx - 86, cy - 10, 172, 16, 4, 4)
        love.graphics.setColor(0.92, 0.96, 1.0, 0.95)
        love.graphics.printf(tag, cx - 86, cy - 9, 172, "center")
    end
end

return Cloth
