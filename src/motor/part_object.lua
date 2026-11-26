local Spring = require("src.motor.spring")
local Assets = require("src.assets")

local PartObject = {}
PartObject.__index = PartObject

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function pointInRect(lx, ly, cx, cy, w, h)
    return math.abs(lx - cx) <= (w * 0.5) and math.abs(ly - cy) <= (h * 0.5)
end

local function pointInEllipse(lx, ly, cx, cy, rx, ry)
    if rx <= 0 or ry <= 0 then
        return false
    end
    local dx = (lx - cx) / rx
    local dy = (ly - cy) / ry
    return (dx * dx + dy * dy) <= 1.0
end

local function pointInRing(lx, ly, cx, cy, innerRx, innerRy, outerRx, outerRy)
    local inOuter = pointInEllipse(lx, ly, cx, cy, outerRx, outerRy)
    if not inOuter then
        return false
    end
    if innerRx <= 0 or innerRy <= 0 then
        return true
    end
    return not pointInEllipse(lx, ly, cx, cy, innerRx, innerRy)
end

function PartObject.new(opts)
    opts = opts or {}
    local bx = opts.baseX or opts.x or 0
    local by = opts.baseY or opts.y or 0
    local ox = opts.offsetX or 0
    local oy = opts.offsetY or 0
    local w = opts.width or 100
    local h = opts.height or 100

    local springOpts = opts.spring or {}
    local startX = bx + ox
    local startY = by + oy

    local self = setmetatable({
        id = opts.id or ("part_" .. tostring(math.random(1000, 9999))),
        label = opts.label or opts.id or "Pieza",
        baseX = bx,
        baseY = by,
        offsetX = ox,
        offsetY = oy,
        width = w,
        height = h,
        radius = opts.radius or (math.min(w, h) * 0.5),
        scaleX = opts.scaleX or 1,
        scaleY = opts.scaleY or 1,
        rotation = opts.rotation or 0,
        visible = (opts.visible ~= false),
        zIndex = opts.zIndex or 10,
        shape = opts.shape or "rounded",
        spriteKey = opts.spriteKey or nil,
        spriteOpts = opts.spriteOpts or nil,
        color = opts.color or { 0.22, 0.30, 0.42, 0.94 },
        borderColor = opts.borderColor or { 0.48, 0.76, 0.98, 0.95 },
        accentColor = opts.accentColor or { 0.62, 0.88, 1.0, 0.90 },
        dragResponse = opts.dragResponse or 0.25,
        attachMode = opts.attachMode or "free",
        parentPartId = opts.parentPartId or nil,
        followFactor = (opts.followFactor ~= nil) and opts.followFactor or 1.0,
        anchorRefX = opts.anchorRefX,
        anchorRefY = opts.anchorRefY,
        subRegions = {},
        spring = Spring.new({
            x = startX,
            y = startY,
            targetX = startX,
            targetY = startY,
            k = springOpts.k or opts.k or 180,
            damping = springOpts.damping or opts.damping or 15,
            mass = springOpts.mass or opts.mass or 1,
            maxOffset = springOpts.maxOffset or opts.maxOffset,
            maxSpeed = springOpts.maxSpeed or opts.maxSpeed or 4000
        })
    }, PartObject)

    if opts.subRegions then
        for _, sr in ipairs(opts.subRegions) do
            self:addSubRegion(sr)
        end
    end

    return self
end

function PartObject:setPosition(bx, by)
    if bx ~= nil then self.baseX = bx end
    if by ~= nil then self.baseY = by end
    return self
end

function PartObject:setOffset(ox, oy)
    if ox ~= nil then self.offsetX = ox end
    if oy ~= nil then self.offsetY = oy end
    return self
end

function PartObject:setSize(w, h)
    if w ~= nil then self.width = math.max(8, w) end
    if h ~= nil then self.height = math.max(8, h) end
    self.radius = math.min(self.width, self.height) * 0.5
    return self
end

function PartObject:setScale(sx, sy)
    if sx ~= nil then self.scaleX = math.max(0.1, sx) end
    if sy ~= nil then
        self.scaleY = math.max(0.1, sy)
    elseif sx ~= nil then
        self.scaleY = self.scaleX
    end
    return self
end

function PartObject:setRotation(rad)
    self.rotation = rad or 0
    return self
end

function PartObject:setVisible(vis)
    self.visible = (vis == true)
    return self
end

function PartObject:setZIndex(z)
    self.zIndex = z or 0
    return self
end

function PartObject:setFollowFactor(factor)
    self.followFactor = clamp(factor or 0, 0, 2)
    return self
end

function PartObject:setPhysics(params)
    if not params then return self end
    self.spring:setParams(params.k, params.damping, params.mass)
    if params.maxOffset ~= nil or params.maxSpeed ~= nil then
        self.spring:setLimits(
            params.maxOffset ~= nil and params.maxOffset or self.spring.maxOffset,
            params.maxSpeed ~= nil and params.maxSpeed or self.spring.maxSpeed
        )
    end
    if params.dragResponse ~= nil then
        self.dragResponse = params.dragResponse
    end
    return self
end

function PartObject:impulse(ix, iy)
    self.spring:impulse(ix, iy)
    return self
end

function PartObject:getWorldPosition()
    return self.spring:getPosition()
end

function PartObject:getRestPosition()
    return self.spring.targetX, self.spring.targetY
end

function PartObject:attachToEntity(followFactor, entity, keepWorldPos)
    self.attachMode = "entity"
    self.parentPartId = nil
    if followFactor ~= nil then
        self.followFactor = followFactor
    end
    if entity then
        local ax, ay = entity:getWorldPosition()
        if keepWorldPos then
            local cx, cy = self:getWorldPosition()
            self.baseX = cx - self.offsetX
            self.baseY = cy - self.offsetY
            self.anchorRefX = ax
            self.anchorRefY = ay
        else
            local rx, ry = entity:getRestPosition()
            self.anchorRefX = rx
            self.anchorRefY = ry
        end
    else
        self.anchorRefX = nil
        self.anchorRefY = nil
    end
    return self
end

function PartObject:attachToPart(partOrId, followFactor, keepWorldPos, entity)
    local targetPart = nil
    local targetId = nil

    if type(partOrId) == "table" then
        targetPart = partOrId
        targetId = partOrId.id
    else
        targetId = partOrId
        if entity then
            targetPart = entity:getPart(targetId)
        end
    end

    if targetId == self.id then
        return self
    end

    self.attachMode = "part"
    self.parentPartId = targetId
    if followFactor ~= nil then
        self.followFactor = followFactor
    end

    if targetPart then
        local px, py = targetPart:getWorldPosition()
        if keepWorldPos then
            local cx, cy = self:getWorldPosition()
            self.baseX = cx - self.offsetX
            self.baseY = cy - self.offsetY
            self.anchorRefX = px
            self.anchorRefY = py
        else
            local prx, pry = targetPart:getRestPosition()
            self.baseX = prx
            self.baseY = pry
            self.anchorRefX = prx
            self.anchorRefY = pry
        end
    else
        self.anchorRefX = nil
        self.anchorRefY = nil
    end

    return self
end

function PartObject:detach()
    local cx, cy = self:getWorldPosition()
    self.baseX = cx - self.offsetX
    self.baseY = cy - self.offsetY
    self.attachMode = "free"
    self.parentPartId = nil
    self.anchorRefX = nil
    self.anchorRefY = nil
    return self
end

function PartObject:addSubRegion(def)
    local sr = {
        id = def.id or ("sub_" .. tostring(#self.subRegions + 1)),
        label = def.label or def.id or "Subzona",
        role = def.role or "surface", -- "surface" | "border" | "cavity"
        shape = def.shape or "ellipse", -- "rect" | "circle" | "ellipse" | "ring"
        offsetX = def.offsetX or 0,
        offsetY = def.offsetY or 0,
        width = def.width or 60,
        height = def.height or 60,
        rx = def.rx or (def.width and def.width * 0.5) or def.radius or 30,
        ry = def.ry or (def.height and def.height * 0.5) or def.radius or 30,
        innerRx = def.innerRx or def.innerRadius or 0,
        innerRy = def.innerRy or def.innerRadius or 0,
        outerRx = def.outerRx or def.outerRadius or def.rx or def.radius or 45,
        outerRy = def.outerRy or def.outerRadius or def.ry or def.radius or 45,
        depthAxis = def.depthAxis or nil,
        color = def.color or nil,
        borderColor = def.borderColor or nil
    }
    self.subRegions[#self.subRegions + 1] = sr
    return self
end

function PartObject:getSubRegion(id)
    for _, sr in ipairs(self.subRegions) do
        if sr.id == id then
            return sr
        end
    end
    return nil
end

function PartObject:getSubRegions()
    return self.subRegions
end

function PartObject:worldToLocal(wx, wy)
    local px, py = self:getWorldPosition()
    local dx = wx - px
    local dy = wy - py
    local c = math.cos(-self.rotation)
    local s = math.sin(-self.rotation)
    local rx = dx * c - dy * s
    local ry = dx * s + dy * c
    return rx / self.scaleX, ry / self.scaleY
end

function PartObject:localToWorld(lx, ly)
    local sx = lx * self.scaleX
    local sy = ly * self.scaleY
    local c = math.cos(self.rotation)
    local s = math.sin(self.rotation)
    local px, py = self:getWorldPosition()
    return px + sx * c - sy * s, py + sx * s + sy * c
end

local function testSubRegionLocal(lx, ly, sr)
    if sr.shape == "rect" then
        return pointInRect(lx, ly, sr.offsetX, sr.offsetY, sr.width, sr.height)
    elseif sr.shape == "circle" then
        local r = sr.rx
        return pointInEllipse(lx, ly, sr.offsetX, sr.offsetY, r, r)
    elseif sr.shape == "ring" then
        return pointInRing(lx, ly, sr.offsetX, sr.offsetY, sr.innerRx, sr.innerRy, sr.outerRx, sr.outerRy)
    else
        return pointInEllipse(lx, ly, sr.offsetX, sr.offsetY, sr.rx, sr.ry)
    end
end

function PartObject:hitTest(wx, wy)
    if not self.visible then
        return false, nil, nil
    end

    local lx, ly = self:worldToLocal(wx, wy)

    -- Prioritize cavity sub-regions first, then border/surface sub-regions
    for _, sr in ipairs(self.subRegions) do
        if sr.role == "cavity" and testSubRegionLocal(lx, ly, sr) then
            return true, sr.id, sr
        end
    end

    for _, sr in ipairs(self.subRegions) do
        if sr.role ~= "cavity" and testSubRegionLocal(lx, ly, sr) then
            return true, sr.id, sr
        end
    end

    -- Fallback to main part shape
    local hitMain = false
    if self.shape == "circle" then
        hitMain = pointInEllipse(lx, ly, 0, 0, self.radius, self.radius)
    elseif self.shape == "ellipse" then
        hitMain = pointInEllipse(lx, ly, 0, 0, self.width * 0.5, self.height * 0.5)
    else
        hitMain = pointInRect(lx, ly, 0, 0, self.width, self.height)
    end

    if hitMain then
        return true, nil, nil
    end
    return false, nil, nil
end

function PartObject:getCavityDepth(wx, wy, subRegion)
    local sr = subRegion
    if type(subRegion) == "string" then
        sr = self:getSubRegion(subRegion)
    end
    if not sr then
        return 0
    end

    local lx, ly = self:worldToLocal(wx, wy)
    if not testSubRegionLocal(lx, ly, sr) then
        return 0
    end

    if sr.depthAxis then
        local ax = sr.depthAxis.x or 0
        local ay = sr.depthAxis.y or 1
        local len = math.sqrt(ax * ax + ay * ay)
        if len > 1e-5 then
            ax, ay = ax / len, ay / len
            local span = (math.abs(ax) * (sr.rx or sr.width * 0.5) + math.abs(ay) * (sr.ry or sr.height * 0.5)) * 2
            local rel = (lx - sr.offsetX) * ax + (ly - sr.offsetY) * ay
            return clamp(rel / math.max(1, span) + 0.5, 0, 1)
        end
    end

    local rx = math.max(1, sr.rx or sr.width * 0.5)
    local ry = math.max(1, sr.ry or sr.height * 0.5)
    local dx = (lx - sr.offsetX) / rx
    local dy = (ly - sr.offsetY) / ry
    return clamp(1.0 - math.sqrt(dx * dx + dy * dy), 0, 1)
end

function PartObject:resolveTarget(entity)
    local tx = self.baseX + self.offsetX
    local ty = self.baseY + self.offsetY

    if self.attachMode == "entity" and entity then
        local ax, ay = entity:getWorldPosition()
        if self.anchorRefX == nil or self.anchorRefY == nil then
            local rx, ry = entity:getRestPosition()
            self.anchorRefX = rx
            self.anchorRefY = ry
        end
        tx = tx + (ax - self.anchorRefX) * self.followFactor
        ty = ty + (ay - self.anchorRefY) * self.followFactor
    elseif self.attachMode == "part" and self.parentPartId and entity then
        local parent = entity:getPart(self.parentPartId)
        if parent then
            local px, py = parent:getWorldPosition()
            if self.anchorRefX == nil or self.anchorRefY == nil then
                local prx, pry = parent:getRestPosition()
                self.anchorRefX = prx
                self.anchorRefY = pry
            end
            tx = tx + (px - self.anchorRefX) * self.followFactor
            ty = ty + (py - self.anchorRefY) * self.followFactor
        end
    end

    return tx, ty
end

function PartObject:update(dt, entity)
    local tx, ty = self:resolveTarget(entity)
    self.spring:setTarget(tx, ty)
    self.spring:update(dt)
end

local function drawSubRegion(sr)
    local col = sr.color
    local bcol = sr.borderColor

    if sr.role == "cavity" then
        col = col or { 0.05, 0.08, 0.13, 0.96 }
        bcol = bcol or { 0.32, 0.78, 0.96, 0.90 }
    elseif sr.role == "border" then
        col = col or { 0.24, 0.34, 0.48, 0.72 }
        bcol = bcol or { 0.56, 0.82, 1.0, 0.85 }
    else
        col = col or { 0.28, 0.38, 0.52, 0.55 }
        bcol = bcol or { 0.58, 0.80, 0.96, 0.75 }
    end

    if sr.shape == "rect" then
        local x = sr.offsetX - sr.width * 0.5
        local y = sr.offsetY - sr.height * 0.5
        love.graphics.setColor(col[1], col[2], col[3], col[4] or 0.9)
        love.graphics.rectangle("fill", x, y, sr.width, sr.height, 8, 8)
        love.graphics.setColor(bcol[1], bcol[2], bcol[3], bcol[4] or 0.9)
        love.graphics.setLineWidth(sr.role == "cavity" and 2.5 or 1.8)
        love.graphics.rectangle("line", x, y, sr.width, sr.height, 8, 8)
    elseif sr.shape == "ring" then
        love.graphics.setColor(col[1], col[2], col[3], col[4] or 0.7)
        love.graphics.ellipse("fill", sr.offsetX, sr.offsetY, sr.outerRx, sr.outerRy)
        love.graphics.setColor(bcol[1], bcol[2], bcol[3], bcol[4] or 0.85)
        love.graphics.setLineWidth(2.2)
        love.graphics.ellipse("line", sr.offsetX, sr.offsetY, sr.outerRx, sr.outerRy)
    else
        local rx = sr.rx
        local ry = (sr.shape == "circle") and sr.rx or sr.ry
        love.graphics.setColor(col[1], col[2], col[3], col[4] or 0.9)
        love.graphics.ellipse("fill", sr.offsetX, sr.offsetY, rx, ry)
        if sr.role == "cavity" then
            love.graphics.setColor(0.02, 0.03, 0.06, 0.65)
            love.graphics.ellipse("fill", sr.offsetX, sr.offsetY + ry * 0.14, rx * 0.72, ry * 0.66)
        end
        love.graphics.setColor(bcol[1], bcol[2], bcol[3], bcol[4] or 0.9)
        love.graphics.setLineWidth(sr.role == "cavity" and 2.5 or 1.8)
        love.graphics.ellipse("line", sr.offsetX, sr.offsetY, rx, ry)
    end
end

function PartObject:draw(debugMode, entity)
    if not self.visible then
        return
    end

    local px, py = self:getWorldPosition()

    if debugMode then
        if self.attachMode == "entity" and entity then
            local ex, ey = entity:getWorldPosition()
            love.graphics.setColor(0.45, 0.75, 1.0, 0.35)
            love.graphics.setLineWidth(1.5)
            love.graphics.line(ex, ey, px, py)
        elseif self.attachMode == "part" and self.parentPartId and entity then
            local parent = entity:getPart(self.parentPartId)
            if parent then
                local ax, ay = parent:getWorldPosition()
                love.graphics.setColor(0.96, 0.74, 0.32, 0.50)
                love.graphics.setLineWidth(1.5)
                love.graphics.line(ax, ay, px, py)
            end
        end
    end

    love.graphics.push()
    love.graphics.translate(px, py)
    love.graphics.rotate(self.rotation)
    love.graphics.scale(self.scaleX, self.scaleY)

    -- Draw sprite or procedural body
    if self.spriteKey then
        local drawable = Assets.get(self.spriteKey, self.width, self.height, self.spriteOpts or {
            shape = self.shape,
            bgColor = self.color,
            borderColor = self.borderColor,
            accentColor = self.accentColor
        })
        local dw, dh = drawable:getDimensions()
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(drawable, -self.width * 0.5, -self.height * 0.5, 0, self.width / dw, self.height / dh)
    else
        local c = self.color
        local bc = self.borderColor
        if self.shape == "circle" then
            love.graphics.setColor(c[1], c[2], c[3], c[4] or 0.95)
            love.graphics.circle("fill", 0, 0, self.radius)
            love.graphics.setColor(self.accentColor[1], self.accentColor[2], self.accentColor[3], 0.16)
            love.graphics.circle("fill", 0, -self.radius * 0.16, self.radius * 0.68)
            love.graphics.setColor(bc[1], bc[2], bc[3], bc[4] or 0.95)
            love.graphics.setLineWidth(2.2)
            love.graphics.circle("line", 0, 0, self.radius)
        elseif self.shape == "ellipse" then
            love.graphics.setColor(c[1], c[2], c[3], c[4] or 0.95)
            love.graphics.ellipse("fill", 0, 0, self.width * 0.5, self.height * 0.5)
            love.graphics.setColor(bc[1], bc[2], bc[3], bc[4] or 0.95)
            love.graphics.setLineWidth(2.2)
            love.graphics.ellipse("line", 0, 0, self.width * 0.5, self.height * 0.5)
        else
            local rad = (self.shape == "rounded") and math.min(16, math.min(self.width, self.height) * 0.2) or 0
            love.graphics.setColor(c[1], c[2], c[3], c[4] or 0.95)
            love.graphics.rectangle("fill", -self.width * 0.5, -self.height * 0.5, self.width, self.height, rad, rad)
            love.graphics.setColor(self.accentColor[1], self.accentColor[2], self.accentColor[3], 0.14)
            love.graphics.rectangle("fill", -self.width * 0.5 + 6, -self.height * 0.5 + 6, self.width - 12, self.height * 0.28, math.max(0, rad - 4), math.max(0, rad - 4))
            love.graphics.setColor(bc[1], bc[2], bc[3], bc[4] or 0.95)
            love.graphics.setLineWidth(2.2)
            love.graphics.rectangle("line", -self.width * 0.5, -self.height * 0.5, self.width, self.height, rad, rad)
        end
    end

    -- Draw sub-regions (borders first, then surfaces, then cavities on top)
    for _, sr in ipairs(self.subRegions) do
        if sr.role == "border" then
            drawSubRegion(sr)
        end
    end
    for _, sr in ipairs(self.subRegions) do
        if sr.role ~= "border" and sr.role ~= "cavity" then
            drawSubRegion(sr)
        end
    end
    for _, sr in ipairs(self.subRegions) do
        if sr.role == "cavity" then
            drawSubRegion(sr)
        end
    end

    love.graphics.pop()

    if debugMode then
        local tx, ty = self:getRestPosition()
        love.graphics.setColor(1, 0.9, 0.35, 0.65)
        love.graphics.circle("line", tx, ty, 4)
        love.graphics.line(tx, ty, px, py)

        local tag = string.format("%s [f=%.2f m=%s]", self.id, self.followFactor, self.attachMode)
        love.graphics.setColor(0.05, 0.08, 0.12, 0.80)
        love.graphics.rectangle("fill", px - 72, py + self.height * 0.5 * self.scaleY + 4, 144, 16, 4, 4)
        love.graphics.setColor(0.88, 0.95, 1.0, 0.95)
        love.graphics.printf(tag, px - 72, py + self.height * 0.5 * self.scaleY + 5, 144, "center")
    end
end

return PartObject
