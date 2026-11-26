local Spring = require("src.motor.spring")
local Assets = require("src.assets")

local BodyMesh = {}
BodyMesh.__index = BodyMesh

local SOFT_DEFORM_SHADER_CODE = [[
extern vec2 uSideAOffset;
extern vec2 uSideBOffset;
extern float uBulge;
extern float uAsymmetry;
extern float uTime;
extern float uSmear;

vec4 effect(vec4 color, Image tex, vec2 texCoords, vec2 screenCoords) {
    float env = sin(clamp(texCoords.y, 0.0, 1.0) * 3.14159265);
    float wA = smoothstep(0.35, 0.95, texCoords.x);
    float wB = smoothstep(0.65, 0.05, texCoords.x);

    vec2 offset = (uSideAOffset * wA + uSideBOffset * wB) * env;
    vec2 centered = texCoords - vec2(0.5, 0.5);
    vec2 bulgeWarp = centered * (uBulge * env * 0.22);
    float asymShift = uAsymmetry * env * 0.05;
    float smearWave = sin(texCoords.y * 16.0 + uTime * 28.0) * 0.03 * uSmear * env;

    vec2 uv = texCoords - offset - bulgeWarp;
    uv.x = uv.x - asymShift + smearWave;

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
        spriteKey = opts.spriteKey or "body_mesh_base",
        spriteOpts = opts.spriteOpts or {
            shape = "body_mesh",
            bgColor = opts.bgColor or { 0.16, 0.24, 0.35, 0.90 },
            borderColor = opts.borderColor or { 0.45, 0.76, 0.98, 0.92 },
            accentColor = opts.accentColor or { 0.50, 0.88, 1.0, 0.90 }
        },
        shader = opts.shader or BodyMesh.getSoftDeformShader(),
        shaderEnabled = (opts.shaderEnabled ~= false),
        time = 0,
        nodes = {},
        nodesById = {},
        contourOrder = {}
    }, BodyMesh)

    local defs = opts.nodes or DEFAULT_NODES
    for _, def in ipairs(defs) do
        self:addNode(def)
    end

    if opts.contourOrder then
        self.contourOrder = opts.contourOrder
    end

    return self
end

function BodyMesh:addNode(def)
    local ox = def.offsetX or 0
    local oy = def.offsetY or 0
    local wx = self.baseX + ox
    local wy = self.baseY + oy

    local node = {
        id = def.id or ("node_" .. tostring(#self.nodes + 1)),
        offsetX = ox,
        offsetY = oy,
        radius = def.radius or 26,
        snagFriction = clamp(def.snagFriction or 0.4, 0, 1),
        pinCloth = (def.pinCloth == true),
        side = def.side or (ox > 4 and "a" or (ox < -4 and "b" or "center")),
        soft = (def.soft ~= false),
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
            k = def.k or 190,
            damping = def.damping or 13,
            mass = def.mass or 0.9,
            maxOffset = def.maxOffset or 22
        })
    end

    self.nodes[#self.nodes + 1] = node
    self.nodesById[node.id] = node
    self.contourOrder[#self.contourOrder + 1] = node.id
    return node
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
    for _, node in ipairs(self.nodes) do
        if node.spring and (not sideFilter or node.side == sideFilter) then
            node.spring:impulse(ix, iy)
        end
    end
    return self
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

function BodyMesh:getCollisionNodes(limbs)
    local out = {}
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
        if node.spring then
            node.spring:setTarget(tx, ty)
            node.spring:addForce(-eax * 0.10, -eay * 0.10)
            local nx, ny = node.spring:update(clamped)
            node.x = nx
            node.y = ny
            node.vx, node.vy = node.spring:getVelocity()
        else
            node.vx = (tx - node.x) / clamped
            node.vy = (ty - node.y) / clamped
            node.x = tx
            node.y = ty
        end
    end
end

function BodyMesh:getSideOffsets()
    local ax, ay, aCount = 0, 0, 0
    local bx, by, bCount = 0, 0, 0

    for _, node in ipairs(self.nodes) do
        if node.spring then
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

    local drawable = Assets.get(self.spriteKey, self.width, self.height, self.spriteOpts)
    local dw, dh = drawable:getDimensions()

    local usedShader = false
    if self.shader and self.shaderEnabled then
        local ax, ay, bx, by = self:getSideOffsets()
        local uxA = clamp(ax / math.max(1, self.width), -0.25, 0.25)
        local uyA = clamp(ay / math.max(1, self.height), -0.25, 0.25)
        local uxB = clamp(bx / math.max(1, self.width), -0.25, 0.25)
        local uyB = clamp(by / math.max(1, self.height), -0.25, 0.25)
        local bulge = clamp((ax - bx) / 140, -0.35, 0.35)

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

    if debugMode then
        local poly = self:getContourPolygon()
        if #poly >= 6 then
            love.graphics.setColor(0.38, 0.88, 1.0, 0.50)
            love.graphics.setLineWidth(1.6)
            love.graphics.polygon("line", poly)
        end

        for _, node in ipairs(self.nodes) do
            if node.pinCloth then
                love.graphics.setColor(0.98, 0.72, 0.30, 0.75)
            else
                love.graphics.setColor(0.36, 0.90, 0.82, 0.60)
            end
            love.graphics.setLineWidth(1.4)
            love.graphics.circle("line", node.x, node.y, node.radius)
            love.graphics.circle("fill", node.x, node.y, 3)
            love.graphics.print(node.id, node.x + 5, node.y - 6)
        end
    end
end

return BodyMesh
