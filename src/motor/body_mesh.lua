local Spring = require("src.motor.spring")
local Assets = require("src.assets")

local BodyMesh = {}
BodyMesh.__index = BodyMesh

local SURFACE_EPS = 0.08

local SOFT_DEFORM_SHADER_CODE = [[
extern vec2 uSideAOffset;
extern vec2 uSideBOffset;
extern float uBulge;
extern float uAsymmetry;
extern float uTime;
extern float uSmear;

vec4 effect(vec4 color, Image tex, vec2 texCoords, vec2 screenCoords) {
    float tx = clamp(texCoords.x, 0.0, 1.0);
    float ty = clamp(texCoords.y, 0.0, 1.0);
    float env = sin(tx * 3.14159265) * sin(ty * 3.14159265);

    float wA = smoothstep(0.15, 0.85, tx);
    float wB = 1.0 - wA;

    vec2 sA = clamp(uSideAOffset, vec2(-0.10), vec2(0.10));
    vec2 sB = clamp(uSideBOffset, vec2(-0.10), vec2(0.10));
    vec2 midOff = (sA + sB) * 0.5;
    vec2 diffHalf = clamp((sA - sB) * 0.5, vec2(-0.05), vec2(0.05));
    vec2 offset = (midOff + diffHalf * (wA - wB)) * env;

    vec2 centered = texCoords - vec2(0.5, 0.5);
    float bulge = clamp(uBulge, -0.35, 0.35);
    vec2 bulgeWarp = centered * (bulge * env * 0.10);

    float asymShift = clamp(uAsymmetry, -0.4, 0.4) * env * 0.03;
    float smearBend = env * sin(uTime * 14.0) * 0.010 * clamp(uSmear, 0.0, 1.0);

    vec2 uv = texCoords - offset - bulgeWarp;
    uv.x = uv.x - asymShift + smearBend;

    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
        return vec4(0.0);
    }
    return Texel(tex, uv) * color;
}
]]

local cachedSoftShader = nil
local shaderCompileAttempted = false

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

local function isPointInPolygonEdges(px, py, edges)
    local inside = false
    for _, e in ipairs(edges) do
        local y1, y2 = e.y1, e.y2
        if (y1 > py) ~= (y2 > py) then
            local xIntersect = (e.x2 - e.x1) * (py - y1) / (y2 - y1) + e.x1
            if px < xIntersect then
                inside = not inside
            end
        end
    end
    return inside
end

function BodyMesh.getSoftDeformShader()
    if not shaderCompileAttempted then
        shaderCompileAttempted = true
        if love and love.graphics and love.graphics.newShader then
            local ok, shader = pcall(love.graphics.newShader, SOFT_DEFORM_SHADER_CODE)
            if ok and shader then
                cachedSoftShader = shader
            end
        end
    end
    return cachedSoftShader
end

local DEFAULT_NODES = {
    { id = "neck",       offsetX = 0,    offsetY = -108, radius = 22, snagFriction = 0.20, pinCloth = false, side = "center", soft = false },
    { id = "shoulder_r", offsetX = 96,   offsetY = -70,  radius = 28, snagFriction = 0.85, pinCloth = true,  side = "a",      soft = true },
    { id = "chest_r",    offsetX = 78,   offsetY = -12,  radius = 32, snagFriction = 0.45, pinCloth = false, side = "a",      soft = true },
    { id = "waist_r",    offsetX = 64,   offsetY = 38,   radius = 28, snagFriction = 0.35, pinCloth = false, side = "a",      soft = true },
    { id = "hip_r",      offsetX = 98,   offsetY = 82,   radius = 36, snagFriction = 0.78, pinCloth = true,  side = "a",      soft = true },
    { id = "pelvis",     offsetX = 0,    offsetY = 104,  radius = 34, snagFriction = 0.50, pinCloth = false, side = "center", soft = false },
    { id = "hip_l",      offsetX = -98,  offsetY = 82,   radius = 36, snagFriction = 0.78, pinCloth = true,  side = "b",      soft = true },
    { id = "waist_l",    offsetX = -64,  offsetY = 38,   radius = 28, snagFriction = 0.35, pinCloth = false, side = "b",      soft = true },
    { id = "chest_l",    offsetX = -78,  offsetY = -12,  radius = 32, snagFriction = 0.45, pinCloth = false, side = "b",      soft = true },
    { id = "shoulder_l", offsetX = -96,  offsetY = -70,  radius = 28, snagFriction = 0.85, pinCloth = true,  side = "b",      soft = true }
}

function BodyMesh.new(opts)
    opts = opts or {}
    local entity = opts.entity or nil
    local ex, ey = 640, 330
    if entity then
        ex, ey = entity:getWorldPosition()
    elseif opts.x and opts.y then
        ex, ey = opts.x, opts.y
    end

    local deformEnabled = (opts.deformEnabled ~= false) and (opts.shaderEnabled ~= false)

    local self = setmetatable({
        id = opts.id or "body_mesh",
        entity = entity,
        baseX = ex,
        baseY = ey,
        prevEntityX = ex,
        prevEntityY = ey,
        prevEntityVx = 0,
        prevEntityVy = 0,
        width = opts.width or 244,
        height = opts.height or 268,
        zIndex = opts.zIndex or 3,
        visible = (opts.visible ~= false),
        drawSprite = (opts.drawSprite ~= false),

        -- Independent body collider switches
        useCircleColliders = (opts.useCircleColliders ~= false),
        usePolygonNodeColliders = (opts.usePolygonNodeColliders ~= false),

        -- Configurable soft-tissue spring & visual shader deformation
        softPhysicsEnabled = (opts.softPhysicsEnabled ~= false),
        springK = math.max(10, opts.springK or opts.k or 190),
        springDamping = math.max(0.5, opts.springDamping or opts.damping or 13),
        springMass = math.max(0.1, opts.springMass or opts.mass or 0.9),
        maxBounceOffset = math.max(0, opts.maxBounceOffset or opts.maxOffset or 22),
        inertiaScale = math.max(0, opts.inertiaScale or 0.10),
        zonePhysics = opts.zonePhysics or nil,

        spriteKey = opts.spriteKey or "body_mesh_base",
        spriteOpts = opts.spriteOpts or {
            shape = "body_mesh",
            bgColor = opts.bgColor or { 0.16, 0.24, 0.35, 0.90 },
            borderColor = opts.borderColor or { 0.45, 0.76, 0.98, 0.92 },
            accentColor = opts.accentColor or { 0.50, 0.88, 1.0, 0.90 }
        },
        shader = opts.shader or BodyMesh.getSoftDeformShader(),
        shaderEnabled = deformEnabled,
        deformEnabled = deformEnabled,
        deformAmplitude = math.max(0, opts.deformAmplitude or 1.0),
        bulgeAmplitude = math.max(0, opts.bulgeAmplitude or 1.0),
        maxUvDeform = clamp(opts.maxUvDeform or 0.25, 0.02, 0.45),

        time = 0,
        nodes = {},
        nodesById = {},
        contourOrder = {},
        polygonCache = nil
    }, BodyMesh)

    local defs = opts.nodes or DEFAULT_NODES
    for _, def in ipairs(defs) do
        self:addNode(def)
    end

    if opts.contourOrder then
        self.contourOrder = opts.contourOrder
    end

    self:rebuildPolygonCache()
    return self
end

function BodyMesh:resolveNodePhysicsParams(id, side, def)
    local zp = self.zonePhysics
    local zCfg = zp and (zp[id] or zp[side]) or nil
    local soft = (def.soft ~= false)
    if zCfg and zCfg.soft ~= nil then
        soft = (zCfg.soft == true)
    end
    local k = (zCfg and (zCfg.k or zCfg.stiffness)) or def.k or self.springK
    local damping = (zCfg and zCfg.damping) or def.damping or self.springDamping
    local mass = (zCfg and zCfg.mass) or def.mass or self.springMass
    local maxOffset = (zCfg and (zCfg.maxOffset or zCfg.maxBounceOffset)) or def.maxOffset or self.maxBounceOffset
    return soft, math.max(10, k), math.max(0.5, damping), math.max(0.1, mass), math.max(0, maxOffset)
end

function BodyMesh:addNode(def)
    local id = def.id or ("node_" .. tostring(#self.nodes + 1))
    local ox = def.offsetX or 0
    local oy = def.offsetY or 0
    local wx = self.baseX + ox
    local wy = self.baseY + oy
    local side = def.side or (ox > 4 and "a" or (ox < -4 and "b" or "center"))

    local soft, k, damping, mass, maxOffset = self:resolveNodePhysicsParams(id, side, def)

    local node = {
        id = id,
        offsetX = ox,
        offsetY = oy,
        radius = def.radius or 26,
        snagFriction = clamp(def.snagFriction or 0.4, 0, 1),
        pinCloth = (def.pinCloth == true),
        side = side,
        soft = soft,
        x = wx,
        y = wy,
        vx = 0,
        vy = 0,
        spring = nil
    }

    if node.soft then
        node.spring = Spring.new({
            x = wx,
            y = wy,
            targetX = wx,
            targetY = wy,
            k = k,
            damping = damping,
            mass = mass,
            maxOffset = maxOffset
        })
    end

    self.nodes[#self.nodes + 1] = node
    self.nodesById[node.id] = node
    self.contourOrder[#self.contourOrder + 1] = node.id
    self.polygonCache = nil
    return node
end

function BodyMesh:setUseCircleColliders(enabled)
    self.useCircleColliders = (enabled == true)
    return self
end

function BodyMesh:getUseCircleColliders()
    return self.useCircleColliders == true
end

function BodyMesh:setUsePolygonNodeColliders(enabled)
    self.usePolygonNodeColliders = (enabled == true)
    return self
end

function BodyMesh:getUsePolygonNodeColliders()
    return self.usePolygonNodeColliders == true
end

function BodyMesh:setColliderModes(useCircles, usePolygon)
    if useCircles ~= nil then
        self.useCircleColliders = (useCircles == true)
    end
    if usePolygon ~= nil then
        self.usePolygonNodeColliders = (usePolygon == true)
    end
    return self
end

function BodyMesh:setSoftPhysicsConfig(opts, filter)
    if not opts then
        return self
    end

    if not filter then
        if opts.enabled ~= nil then
            self.softPhysicsEnabled = (opts.enabled == true)
        elseif opts.softPhysicsEnabled ~= nil then
            self.softPhysicsEnabled = (opts.softPhysicsEnabled == true)
        elseif opts.soft ~= nil then
            self.softPhysicsEnabled = (opts.soft == true)
        end
        if opts.k ~= nil or opts.stiffness ~= nil then
            self.springK = math.max(10, opts.k or opts.stiffness)
        end
        if opts.damping ~= nil then
            self.springDamping = math.max(0.5, opts.damping)
        end
        if opts.mass ~= nil then
            self.springMass = math.max(0.1, opts.mass)
        end
        if opts.maxOffset ~= nil or opts.maxBounceOffset ~= nil then
            self.maxBounceOffset = math.max(0, opts.maxOffset or opts.maxBounceOffset)
        end
        if opts.inertiaScale ~= nil then
            self.inertiaScale = math.max(0, opts.inertiaScale)
        end
    end

    for _, node in ipairs(self.nodes) do
        local matches = (not filter) or (node.id == filter) or (node.side == filter)
        if matches then
            local nextSoft = opts.soft
            if filter and opts.enabled ~= nil then
                nextSoft = opts.enabled
            end
            if nextSoft ~= nil then
                node.soft = (nextSoft == true)
            end
            if node.soft and (not node.spring) then
                node.spring = Spring.new({
                    x = node.x,
                    y = node.y,
                    targetX = self.baseX + node.offsetX,
                    targetY = self.baseY + node.offsetY,
                    k = opts.k or opts.stiffness or self.springK,
                    damping = opts.damping or self.springDamping,
                    mass = opts.mass or self.springMass,
                    maxOffset = opts.maxOffset or opts.maxBounceOffset or self.maxBounceOffset
                })
            elseif node.spring then
                local k = (opts.k or opts.stiffness)
                local d = opts.damping
                local m = opts.mass
                if k ~= nil or d ~= nil or m ~= nil then
                    node.spring:setParams(k, d, m)
                end
                local maxOff = opts.maxOffset or opts.maxBounceOffset
                if maxOff ~= nil then
                    node.spring:setLimits(math.max(0, maxOff), node.spring.maxSpeed)
                end
            end
        end
    end
    return self
end

function BodyMesh:setTextureDeformation(opts)
    if type(opts) == "boolean" then
        self.deformEnabled = opts
        self.shaderEnabled = opts
        return self
    end
    opts = opts or {}
    if opts.enabled ~= nil then
        self.deformEnabled = (opts.enabled == true)
        self.shaderEnabled = self.deformEnabled
    elseif opts.deformEnabled ~= nil then
        self.deformEnabled = (opts.deformEnabled == true)
        self.shaderEnabled = self.deformEnabled
    elseif opts.shaderEnabled ~= nil then
        self.deformEnabled = (opts.shaderEnabled == true)
        self.shaderEnabled = self.deformEnabled
    end
    if opts.amplitude ~= nil or opts.deformAmplitude ~= nil then
        self.deformAmplitude = math.max(0, opts.amplitude or opts.deformAmplitude)
    end
    if opts.bulgeAmplitude ~= nil then
        self.bulgeAmplitude = math.max(0, opts.bulgeAmplitude)
    end
    if opts.maxUvDeform ~= nil then
        self.maxUvDeform = clamp(opts.maxUvDeform, 0.02, 0.45)
    end
    return self
end

function BodyMesh:isTextureDeformationEnabled()
    return self.deformEnabled == true and self.shaderEnabled == true
end

function BodyMesh:getNode(id)
    return self.nodesById[id]
end

function BodyMesh:getNodes()
    return self.nodes
end

function BodyMesh:getNodeWorldPosition(id)
    local node = self.nodesById[id]
    if not node then
        return self.baseX, self.baseY
    end
    return node.x, node.y
end

function BodyMesh:impulse(ix, iy, sideFilter)
    if not self.softPhysicsEnabled then
        return self
    end
    for _, node in ipairs(self.nodes) do
        if node.soft and node.spring and (not sideFilter or node.side == sideFilter) then
            node.spring:impulse(ix, iy)
        end
    end
    return self
end

function BodyMesh:applyEdgeImpulse(edge, ix, iy)
    if (not self.softPhysicsEnabled) or (not edge) then
        return self
    end
    if edge.a and edge.a.soft and edge.a.spring then
        edge.a.spring:impulse(ix * 0.5, iy * 0.5)
    end
    if edge.b and edge.b.soft and edge.b.spring then
        edge.b.spring:impulse(ix * 0.5, iy * 0.5)
    end
    return self
end

function BodyMesh:rebuildPolygonCache()
    local ordered = {}
    local minX, minY = math.huge, math.huge
    local maxX, maxY = -math.huge, -math.huge
    local sumX, sumY = 0, 0

    for _, id in ipairs(self.contourOrder) do
        local n = self.nodesById[id]
        if n then
            ordered[#ordered + 1] = n
            if n.x < minX then minX = n.x end
            if n.x > maxX then maxX = n.x end
            if n.y < minY then minY = n.y end
            if n.y > maxY then maxY = n.y end
            sumX = sumX + n.x
            sumY = sumY + n.y
        end
    end

    local count = #ordered
    if count < 3 then
        self.polygonCache = {
            vertices = ordered,
            edges = {},
            minX = self.baseX,
            minY = self.baseY,
            maxX = self.baseX,
            maxY = self.baseY,
            centroidX = self.baseX,
            centroidY = self.baseY,
            signedArea = 0
        }
        return self.polygonCache
    end

    local signedArea2 = 0
    for i = 1, count do
        local a = ordered[i]
        local b = ordered[(i % count) + 1]
        signedArea2 = signedArea2 + (a.x * b.y - b.x * a.y)
    end
    -- In screen space (+Y down): signedArea2 >= 0 is CW, outward normal is (ey, -ex).
    local sign = (signedArea2 >= 0) and 1 or -1

    local edges = {}
    for i = 1, count do
        local a = ordered[i]
        local b = ordered[(i % count) + 1]
        local ex = b.x - a.x
        local ey = b.y - a.y
        local len = math.sqrt(ex * ex + ey * ey)
        local nx, ny = 0, -1
        if len > 1e-5 then
            nx = (ey / len) * sign
            ny = (-ex / len) * sign
        end
        edges[i] = {
            index = i,
            a = a,
            b = b,
            x1 = a.x,
            y1 = a.y,
            x2 = b.x,
            y2 = b.y,
            nx = nx,
            ny = ny,
            len = len,
            snagFriction = math.max(a.snagFriction or 0, b.snagFriction or 0),
            pinCloth = (a.pinCloth == true or b.pinCloth == true)
        }
    end

    self.polygonCache = {
        vertices = ordered,
        edges = edges,
        minX = minX,
        minY = minY,
        maxX = maxX,
        maxY = maxY,
        centroidX = sumX / count,
        centroidY = sumY / count,
        signedArea = signedArea2 * 0.5
    }
    return self.polygonCache
end

function BodyMesh:getPolygonCollider()
    if not self.polygonCache then
        self:rebuildPolygonCache()
    end
    return self.polygonCache
end

function BodyMesh:getPolygonEdges()
    return self:getPolygonCollider().edges
end

function BodyMesh:getContourPolygon()
    local poly = {}
    for _, id in ipairs(self.contourOrder) do
        local n = self.nodesById[id]
        if n then
            poly[#poly + 1] = n.x
            poly[#poly + 1] = n.y
        end
    end
    return poly
end

function BodyMesh:isPointInsidePolygon(px, py)
    local poly = self:getPolygonCollider()
    local edges = poly.edges
    if #edges < 3 then
        return false
    end
    if px < poly.minX or px > poly.maxX or py < poly.minY or py > poly.maxY then
        return false
    end
    return isPointInPolygonEdges(px, py, edges)
end

function BodyMesh:resolvePolygonPoint(px, py, pointRadius)
    local poly = self:getPolygonCollider()
    local edges = poly.edges
    if #edges < 3 then
        return false, px, py, 0, 0, 0, nil
    end
    local r = math.max(0, pointRadius or 0)
    if px < (poly.minX - r) or px > (poly.maxX + r) or py < (poly.minY - r) or py > (poly.maxY + r) then
        return false, px, py, 0, 0, 0, nil
    end

    local inside = isPointInPolygonEdges(px, py, edges)
    local bestDistSq = math.huge
    local bestCx, bestCy = px, py
    local bestEdge = nil

    for _, e in ipairs(edges) do
        local cx, cy = closestPointOnSegment(px, py, e.x1, e.y1, e.x2, e.y2)
        local dx = px - cx
        local dy = py - cy
        local dSq = dx * dx + dy * dy
        if dSq < bestDistSq then
            bestDistSq = dSq
            bestCx, bestCy = cx, cy
            bestEdge = e
        end
    end

    if not bestEdge then
        return false, px, py, 0, 0, 0, nil
    end

    if (not inside) and bestDistSq >= r * r then
        return false, px, py, 0, 0, 0, nil
    end

    local dist = math.sqrt(bestDistSq)
    local nx, ny
    if inside then
        if dist > 1e-5 then
            nx = (bestCx - px) / dist
            ny = (bestCy - py) / dist
        else
            nx, ny = bestEdge.nx, bestEdge.ny
        end
    else
        if dist > 1e-5 then
            nx = (px - bestCx) / dist
            ny = (py - bestCy) / dist
        else
            nx, ny = bestEdge.nx, bestEdge.ny
        end
    end

    local outX = bestCx + nx * (r + SURFACE_EPS)
    local outY = bestCy + ny * (r + SURFACE_EPS)
    local pen = inside and (dist + r + SURFACE_EPS) or ((r - dist) + SURFACE_EPS)
    return true, outX, outY, nx, ny, pen, bestEdge
end

function BodyMesh:getCollisionNodes(limbs)
    local out = {}
    if self.useCircleColliders then
        for _, n in ipairs(self.nodes) do
            out[#out + 1] = {
                id = n.id,
                x = n.x,
                y = n.y,
                vx = n.vx,
                vy = n.vy,
                radius = n.radius,
                snagFriction = n.snagFriction,
                pinCloth = n.pinCloth,
                source = "body"
            }
        end
    end

    if limbs then
        if limbs.getCollisionNodes then
            for _, ln in ipairs(limbs:getCollisionNodes()) do
                out[#out + 1] = ln
            end
        elseif type(limbs) == "table" then
            for _, limb in ipairs(limbs) do
                if limb and limb.getCollisionNodes then
                    for _, ln in ipairs(limb:getCollisionNodes()) do
                        out[#out + 1] = ln
                    end
                end
            end
        end
    end
    return out
end

function BodyMesh:resolveClothPoint(px, py, pointRadius, limbs)
    local rx, ry = px, py
    local pr = pointRadius or 4
    local collided = false
    local hitNode = nil
    local maxSnag = 0

    if self.useCircleColliders then
        for _, n in ipairs(self.nodes) do
            local minDist = n.radius + pr
            local dx = rx - n.x
            local dy = ry - n.y
            local distSq = dx * dx + dy * dy
            if distSq < minDist * minDist then
                local dist = math.sqrt(distSq)
                local nx, ny = 0, -1
                if dist > 1e-5 then
                    nx, ny = dx / dist, dy / dist
                end
                rx = n.x + nx * minDist
                ry = n.y + ny * minDist
                collided = true
                hitNode = n
                if n.snagFriction > maxSnag then
                    maxSnag = n.snagFriction
                end
            end
        end
    end

    if self.usePolygonNodeColliders then
        local polyHit, ox, oy, _, _, _, hitEdge = self:resolvePolygonPoint(rx, ry, pr)
        if polyHit then
            rx, ry = ox, oy
            collided = true
            if not hitNode then
                hitNode = {
                    id = hitEdge and ("poly_" .. hitEdge.a.id .. "_" .. hitEdge.b.id) or (self.id .. "_poly"),
                    source = "body_poly"
                }
            end
            if hitEdge and hitEdge.snagFriction > maxSnag then
                maxSnag = hitEdge.snagFriction
            end
        end
    end

    if limbs then
        local function applyLimb(limb)
            if limb and limb.resolveClothPoint then
                local lrx, lry, lHit, lId = limb:resolveClothPoint(rx, ry, pr)
                if lHit then
                    rx, ry = lrx, lry
                    collided = true
                    if not hitNode then
                        hitNode = { id = lId, source = "limb" }
                    end
                end
            end
        end

        if limbs.resolveClothPoint then
            applyLimb(limbs)
        elseif type(limbs) == "table" then
            for _, limb in ipairs(limbs) do
                applyLimb(limb)
            end
        end
    end

    return rx, ry, collided, hitNode, maxSnag
end

function BodyMesh:update(dt, entity)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end
    self.time = self.time + clamped

    local ent = entity or self.entity
    if ent then
        self.baseX, self.baseY = ent:getWorldPosition()
    end

    local evx = (self.baseX - self.prevEntityX) / clamped
    local evy = (self.baseY - self.prevEntityY) / clamped
    local eax = (evx - self.prevEntityVx) / clamped
    local eay = (evy - self.prevEntityVy) / clamped
    self.prevEntityX = self.baseX
    self.prevEntityY = self.baseY
    self.prevEntityVx = evx
    self.prevEntityVy = evy

    for _, node in ipairs(self.nodes) do
        local tx = self.baseX + node.offsetX
        local ty = self.baseY + node.offsetY
        if self.softPhysicsEnabled and node.soft and node.spring then
            node.spring:setTarget(tx, ty)
            node.spring:addForce(-eax * self.inertiaScale, -eay * self.inertiaScale)
            local nx, ny = node.spring:update(clamped)
            node.x = nx
            node.y = ny
            node.vx, node.vy = node.spring:getVelocity()
        else
            node.vx = (tx - node.x) / clamped
            node.vy = (ty - node.y) / clamped
            node.x = tx
            node.y = ty
            if node.spring then
                node.spring:setTarget(tx, ty)
                node.spring:setPosition(tx, ty, true)
            end
        end
    end

    self:rebuildPolygonCache()
end

function BodyMesh:getSideOffsets()
    if not self.softPhysicsEnabled then
        return 0, 0, 0, 0
    end
    local ax, ay, aCount = 0, 0, 0
    local bx, by, bCount = 0, 0, 0

    for _, node in ipairs(self.nodes) do
        if node.soft and node.spring then
            local ox, oy = node.spring:getOffset()
            if node.side == "a" then
                ax = ax + ox
                ay = ay + oy
                aCount = aCount + 1
            elseif node.side == "b" then
                bx = bx + ox
                by = by + oy
                bCount = bCount + 1
            end
        end
    end

    if aCount > 0 then
        ax, ay = ax / aCount, ay / aCount
    end
    if bCount > 0 then
        bx, by = bx / bCount, by / bCount
    end
    return ax, ay, bx, by
end

function BodyMesh:draw(debugMode, entity)
    if not self.visible then
        return
    end

    local ent = entity or self.entity
    local wx, wy = self.baseX, self.baseY
    if ent then
        wx, wy = ent:getWorldPosition()
    end

    if self.drawSprite then
        local drawable = Assets.get(self.spriteKey, self.width, self.height, self.spriteOpts)
        local dw, dh = drawable:getDimensions()

        local usedShader = false
        if self.shader and self.shaderEnabled and self.deformEnabled then
            local ax, ay, bx, by = self:getSideOffsets()
            local amp = self.deformAmplitude
            local maxUv = self.maxUvDeform
            local uxA = clamp((ax * amp) / math.max(1, self.width), -maxUv, maxUv)
            local uyA = clamp((ay * amp) / math.max(1, self.height), -maxUv, maxUv)
            local uxB = clamp((bx * amp) / math.max(1, self.width), -maxUv, maxUv)
            local uyB = clamp((by * amp) / math.max(1, self.height), -maxUv, maxUv)
            local bulge = clamp(((ax - bx) * amp * self.bulgeAmplitude) / 140, -0.42, 0.42)

            self.shader:send("uSideAOffset", { uxA, uyA })
            self.shader:send("uSideBOffset", { uxB, uyB })
            self.shader:send("uBulge", bulge)
            self.shader:send("uAsymmetry", 0.0)
            self.shader:send("uTime", self.time)
            self.shader:send("uSmear", 0.0)
            love.graphics.setShader(self.shader)
            usedShader = true
        end

        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(
            drawable,
            wx,
            wy,
            0,
            self.width / dw,
            self.height / dh,
            dw * 0.5,
            dh * 0.5
        )

        if usedShader then
            love.graphics.setShader()
        end
    end

    if debugMode then
        local poly = self:getContourPolygon()
        if #poly >= 6 then
            if self.usePolygonNodeColliders then
                love.graphics.setColor(0.32, 0.96, 0.72, 0.88)
                love.graphics.setLineWidth(2.2)
            else
                love.graphics.setColor(0.38, 0.65, 0.80, 0.30)
                love.graphics.setLineWidth(1.2)
            end
            love.graphics.polygon("line", poly)

            if self.usePolygonNodeColliders then
                love.graphics.setColor(0.32, 0.96, 0.72, 0.72)
                love.graphics.setLineWidth(1.2)
                for _, e in ipairs(self:getPolygonEdges()) do
                    local mx = (e.x1 + e.x2) * 0.5
                    local my = (e.y1 + e.y2) * 0.5
                    love.graphics.line(mx, my, mx + e.nx * 10, my + e.ny * 10)
                end
            end
        end

        for _, node in ipairs(self.nodes) do
            if self.useCircleColliders then
                if node.pinCloth then
                    love.graphics.setColor(0.98, 0.72, 0.30, 0.78)
                else
                    love.graphics.setColor(0.36, 0.90, 0.82, 0.65)
                end
                love.graphics.setLineWidth(1.4)
                love.graphics.circle("line", node.x, node.y, node.radius)
            end
            love.graphics.setColor(node.soft and { 0.45, 0.90, 1.0, 0.85 } or { 0.75, 0.82, 0.92, 0.70 })
            love.graphics.circle("fill", node.x, node.y, 3)
            love.graphics.print(node.id, node.x + 5, node.y - 6)
        end
    end
end

return BodyMesh
