local Interactions = {}
Interactions.__index = Interactions

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function checkFingerMatch(rule, activeFingers, activeSet, count)
    if rule.exactFingers ~= nil and count ~= rule.exactFingers then
        return false
    end
    if rule.minFingers ~= nil and count < rule.minFingers then
        return false
    end
    if rule.maxFingers ~= nil and count > rule.maxFingers then
        return false
    end

    local req = rule.requiredFingers
    if req == nil or req == "any" then
        return true
    end

    if type(req) == "string" then
        if not activeSet[req] then
            return false
        end
        if rule.strictFingers and count ~= 1 then
            return false
        end
        return true
    elseif type(req) == "table" then
        local reqCount = 0
        for _, key in ipairs(req) do
            reqCount = reqCount + 1
            if not activeSet[key] then
                return false
            end
        end
        if rule.strictFingers and count ~= reqCount then
            return false
        end
        return true
    end

    return true
end

function Interactions.new(opts)
    opts = opts or {}
    return setmetatable({
        rules = {},
        nextId = 1,
        partStates = {},
        lastEvent = nil,
        hoveredPartId = nil,
        hoveredSubRegionId = nil,
        hoveredDepth = 0,
        hoveredClothId = nil,
        activeGrabClothId = nil,
        _clothCandidates = {},
        _targetCandidates = {},
        lockedPart = nil,
        lockedSubRegion = nil,
        prevRawContactX = nil,
        prevRawContactY = nil,
        elapsedTime = 0,
        rubSpeedThreshold = opts.rubSpeedThreshold or 42,
        rubEnergyThreshold = opts.rubEnergyThreshold or 24,
        rubDecay = opts.rubDecay or 36
    }, Interactions)
end

function Interactions:register(rule)
    local id = rule.id or ("rule_" .. tostring(self.nextId))
    self.nextId = self.nextId + 1

    local entry = {
        id = id,
        enabled = (rule.enabled ~= false),
        partId = rule.partId or "*",
        subRegionId = rule.subRegionId or nil,
        action = rule.action or "move",
        direction = rule.direction or "any",
        minFingers = rule.minFingers,
        maxFingers = rule.maxFingers,
        exactFingers = rule.exactFingers,
        requiredFingers = rule.requiredFingers or "any",
        strictFingers = (rule.strictFingers == true),
        minSpeed = rule.minSpeed or 0,
        minDepth = rule.minDepth or 0,
        cooldown = rule.cooldown or 0,
        lastTriggered = -100,
        requireContact = (rule.requireContact ~= false),
        priority = rule.priority or 0,
        callback = rule.callback
    }

    self.rules[#self.rules + 1] = entry
    table.sort(self.rules, function(a, b)
        return a.priority > b.priority
    end)

    return id
end

function Interactions:unregister(ruleId)
    for i = #self.rules, 1, -1 do
        if self.rules[i].id == ruleId then
            table.remove(self.rules, i)
            return true
        end
    end
    return false
end

function Interactions:setEnabled(ruleId, enabled)
    for _, r in ipairs(self.rules) do
        if r.id == ruleId then
            r.enabled = (enabled == true)
            return true
        end
    end
    return false
end

function Interactions:clear()
    self.rules = {}
    self.partStates = {}
    self.lastEvent = nil
    self.lockedPart = nil
    self.lockedSubRegion = nil
    self.prevRawContactX = nil
    self.prevRawContactY = nil
end

function Interactions:getLockState()
    return self.lockedPart, self.lockedSubRegion
end

function Interactions:getPartState(partId)
    local st = self.partStates[partId]
    if not st then
        st = {
            inContact = false,
            subRegionId = nil,
            subRegionRole = nil,
            inCavity = false,
            cavityDepth = 0,
            rubEnergy = 0,
            lastDirX = 0,
            lastDirY = 0,
            reversals = 0,
            time = 0
        }
        self.partStates[partId] = st
    end
    return st
end

local function collectCandidateParts(entity, extraParts)
    local list = {}
    if entity and entity.getAllParts then
        for _, p in ipairs(entity:getAllParts()) do
            if p.visible then
                list[#list + 1] = p
            end
        end
    end
    if extraParts then
        for _, p in ipairs(extraParts) do
            if p.visible then
                list[#list + 1] = p
            end
        end
    end
    table.sort(list, function(a, b)
        return (a.zIndex or 0) > (b.zIndex or 0)
    end)
    return list
end

local function compareZDesc(a, b)
    local za = a.zIndex or 0
    local zb = b.zIndex or 0
    if za ~= zb then
        return za > zb
    end
    return (a._order or 0) < (b._order or 0)
end

local function isPointCoveredByCloth(x, y, part, cloths, radius)
    if (not cloths) or #cloths == 0 then
        return false, nil
    end
    local partZ = (part and part.zIndex) or 0
    local r = radius or 0
    for _, c in ipairs(cloths) do
        if c and c.visible and (c.zIndex or 0) >= partZ then
            if c.hitTest and c:hitTest(x, y, r) then
                return true, c
            end
        end
    end
    return false, nil
end

function Interactions:pickClothTarget(hand, cloths, radiusOverride)
    if (not hand) or (not cloths) or #cloths == 0 then
        return nil, false, nil
    end

    -- Preserve active drag on lower/current cloth without letting upper torn pieces steal grab
    for _, c in ipairs(cloths) do
        if c and c.visible and c.isGrabbed and c:isGrabbed() then
            if (not c.canHandGrab) or c:canHandGrab(hand) then
                return c, true, nil
            end
        end
    end

    local candidates = self._clothCandidates
    for i = #candidates, 1, -1 do
        candidates[i] = nil
    end
    for i, c in ipairs(cloths) do
        if c and c.visible then
            candidates[#candidates + 1] = {
                cloth = c,
                zIndex = c.zIndex or 0,
                _order = i
            }
        end
    end
    table.sort(candidates, compareZDesc)

    local cx, cy = hand:getContactPoint()
    for _, entry in ipairs(candidates) do
        local c = entry.cloth
        local canGrab = (not c.canHandGrab) or c:canHandGrab(hand)
        if canGrab then
            local r = (radiusOverride ~= nil) and radiusOverride or c.grabRadius
            local hit, hitInfo = c:hitTest(cx, cy, r)
            if hit then
                return c, false, hitInfo
            end
        end
    end

    return nil, false, nil
end

function Interactions:pickTopTarget(x, y, cloths, parts, opts)
    opts = opts or {}
    local list = self._targetCandidates
    for i = #list, 1, -1 do
        list[i] = nil
    end

    local order = 0
    if cloths then
        for _, c in ipairs(cloths) do
            if c and c.visible then
                order = order + 1
                list[#list + 1] = {
                    kind = "cloth",
                    obj = c,
                    zIndex = c.zIndex or 0,
                    _order = order
                }
            end
        end
    end
    if parts then
        for _, p in ipairs(parts) do
            if p and p.visible then
                order = order + 1
                list[#list + 1] = {
                    kind = "part",
                    obj = p,
                    zIndex = p.zIndex or 0,
                    _order = order
                }
            end
        end
    end

    table.sort(list, compareZDesc)

    local clothRadius = opts.clothRadius
    for _, entry in ipairs(list) do
        if entry.kind == "cloth" then
            local c = entry.obj
            local r = (clothRadius ~= nil) and clothRadius or (c.grabRadius or 0)
            local hit, hitInfo = c:hitTest(x, y, r)
            if hit then
                return "cloth", c, hitInfo, nil
            end
        else
            local p = entry.obj
            local hit, subId, subObj = p:hitTest(x, y)
            if hit then
                return "part", p, subId, subObj
            end
        end
    end

    return nil, nil, nil, nil
end

function Interactions:dispatch(action, part, subRegionId, subRegion, depth, hand, dt, entity)
    local activeFingers = hand:getActiveFingers()
    local activeSet = hand:getActiveFingerSet()
    local fingerCount = #activeFingers
    local dir, cardinalDir, dirX, dirY, angle = hand:getDirection()
    local _, _, speed = hand:getVelocity()
    local cx, cy = hand:getContactPoint()

    local firedCount = 0
    local now = self.elapsedTime

    for _, rule in ipairs(self.rules) do
        if rule.enabled and rule.action == action then
            local partMatch = (rule.partId == "*" or rule.partId == part.id)
            local subMatch = (rule.subRegionId == nil or rule.subRegionId == subRegionId)
            local contactMatch = (not rule.requireContact) or hand:isInContact() or action == "release"

            if partMatch and subMatch and contactMatch then
                local fingerMatch = checkFingerMatch(rule, activeFingers, activeSet, fingerCount)
                local dirMatch = hand:matchesDirection(rule.direction)
                local speedMatch = (speed >= rule.minSpeed)
                local depthMatch = (depth >= rule.minDepth)
                local cooldownMatch = (now - rule.lastTriggered) >= rule.cooldown

                if fingerMatch and dirMatch and speedMatch and depthMatch and cooldownMatch then
                    rule.lastTriggered = now
                    local softness = part.getSoftness and part:getSoftness(subRegionId) or 0
                    local compression = part.getCompression and part:getCompression() or 0
                    local resistance = 1 / (1 + softness * 0.65)
                    local _, cInfo = hand:isPositionConstrained()
                    local cushionYield = (cInfo and cInfo.partId == part.id) and (cInfo.cushionYield or 0) or 0

                    local event = {
                        ruleId = rule.id,
                        action = action,
                        part = part,
                        partId = part.id,
                        subRegionId = subRegionId,
                        subRegion = subRegion,
                        depth = depth,
                        softness = softness,
                        compression = compression,
                        resistance = resistance,
                        cushionYield = cushionYield,
                        hand = hand,
                        entity = entity,
                        x = cx,
                        y = cy,
                        vx = hand.vx,
                        vy = hand.vy,
                        speed = speed,
                        direction = dir,
                        cardinalDirection = cardinalDir,
                        dirX = dirX,
                        dirY = dirY,
                        angle = angle,
                        fingers = activeFingers,
                        fingerCount = fingerCount,
                        dt = dt
                    }
                    self.lastEvent = event
                    firedCount = firedCount + 1
                    if rule.callback then
                        rule.callback(event)
                    end
                end
            end
        end
    end

    return firedCount
end

function Interactions:applyConstraints(dt, hand, entity, extraParts, cloths)
    local clamped = math.min(dt or 0, 0.05)
    if not hand then
        return
    end

    local rawCx, rawCy = hand:getRawContactPoint()
    local offX, offY = hand:getContactOffset()
    local inContact = hand:isInContact()
    local fingerCount = hand:getExtendedCount()
    local parts = collectCandidateParts(entity, extraParts)

    for _, part in ipairs(parts) do
        part:setOverlayActive(false)
    end

    local function unlock()
        self.lockedPart = nil
        self.lockedSubRegion = nil
        hand:clearConstraint()
    end

    local function canFingersEnter(part, sr)
        if part.canFingersEnterCavity then
            return part:canFingersEnterCavity(hand, sr) == true
        end
        if fingerCount < (sr.minLockFingers or 1) then
            return false
        end
        if sr.maxLockFingers ~= nil and fingerCount > sr.maxLockFingers then
            return false
        end
        return true
    end

    if self.lockedPart and self.lockedSubRegion then
        local part = self.lockedPart
        local sr = self.lockedSubRegion
        if (not inContact) or (not part.visible) or (not canFingersEnter(part, sr)) or (not sr.constrainEntry) then
            unlock()
        else
            local stillInside, clx, cly, hitDepth, hitWall, dExc, lExc, cushionYield = part:constrainPointInCavity(rawCx, rawCy, sr)
            if not stillInside then
                unlock()
            else
                local depth = part:getCavityDepth(clx, cly, sr)
                local softness = part:getSoftness(sr.id)
                hand:applyConstraintPosition(clx - offX, cly - offY, {
                    partId = part.id,
                    subRegionId = sr.id,
                    hitDepthStop = hitDepth,
                    hitSideWall = hitWall,
                    depth = depth,
                    softness = softness,
                    cushionYield = cushionYield or 0
                })
                part:setOverlayActive(true)

                if (hitDepth or hitWall ~= 0) and clamped > 0 then
                    local pushX = rawCx - clx
                    local pushY = rawCy - cly
                    local pushLen = math.sqrt(pushX * pushX + pushY * pushY)
                    if pushLen > 1e-4 then
                        local nx, ny = pushX / pushLen, pushY / pushLen
                        local excess = dExc + math.abs(lExc)
                        local pressure = clamp(0.45 + excess / 28, 0.45, 1.35)
                        part:applySoftPressure(nx, ny, pressure, sr.id)
                        local absorb = 1 / (1 + softness * 0.55)
                        local mag = clamp(excess * 1.4, 0, 140) * clamped * 12 * absorb
                        part:impulse(nx * mag, ny * mag)
                    end
                end
            end
        end
    end

    if (not self.lockedPart) and inContact then
        for _, part in ipairs(parts) do
            local matchedSr = nil

            local hit, _, hitSub = part:hitTest(rawCx, rawCy)
            if hit and hitSub and hitSub.role == "cavity" and hitSub.constrainEntry then
                if canFingersEnter(part, hitSub) then
                    if hand.justPressedContact then
                        if part:isWithinCavityEnterMargin(rawCx, rawCy, hitSub) then
                            matchedSr = hitSub
                        end
                    elseif self.prevRawContactX ~= nil then
                        if part:isWithinCavityEnterMargin(self.prevRawContactX, self.prevRawContactY, hitSub) then
                            matchedSr = hitSub
                        end
                    else
                        if part:isWithinCavityEnterMargin(rawCx, rawCy, hitSub) then
                            matchedSr = hitSub
                        end
                    end
                end
            end

            if (not matchedSr) and self.prevRawContactX ~= nil then
                for _, sr in ipairs(part:getSubRegions()) do
                    if sr.role == "cavity" and sr.constrainEntry then
                        if canFingersEnter(part, sr) and part:segmentCrossesCavityEntry(self.prevRawContactX, self.prevRawContactY, rawCx, rawCy, sr) then
                            matchedSr = sr
                            break
                        end
                    end
                end
            end

            if matchedSr then
                local coveredByCloth = isPointCoveredByCloth(rawCx, rawCy, part, cloths, 0)
                if (not coveredByCloth) and self.prevRawContactX ~= nil then
                    local midX = (self.prevRawContactX + rawCx) * 0.5
                    local midY = (self.prevRawContactY + rawCy) * 0.5
                    coveredByCloth = isPointCoveredByCloth(midX, midY, part, cloths, 0)
                end
                if not coveredByCloth then
                    local stillInside, clx, cly, hitDepth, hitWall, _, _, cushionYield = part:constrainPointInCavity(rawCx, rawCy, matchedSr)
                    if stillInside then
                        self.lockedPart = part
                        self.lockedSubRegion = matchedSr
                        local depth = part:getCavityDepth(clx, cly, matchedSr)
                        local softness = part:getSoftness(matchedSr.id)
                        hand:applyConstraintPosition(clx - offX, cly - offY, {
                            partId = part.id,
                            subRegionId = matchedSr.id,
                            hitDepthStop = hitDepth,
                            hitSideWall = hitWall,
                            depth = depth,
                            softness = softness,
                            cushionYield = cushionYield or 0
                        })
                        part:setOverlayActive(true)
                        break
                    end
                end
            end
        end
    end

    self.prevRawContactX = rawCx
    self.prevRawContactY = rawCy
end

function Interactions:update(dt, hand, entity, extraParts, cloths)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 or not hand then
        return
    end
    self.elapsedTime = self.elapsedTime + clamped

    local cx, cy = hand:getContactPoint()
    local parts = collectCandidateParts(entity, extraParts)

    local grabbedCloth = nil
    local hoveredCloth = nil
    if cloths then
        local candidates = self._clothCandidates
        for i = #candidates, 1, -1 do
            candidates[i] = nil
        end
        for i, c in ipairs(cloths) do
            if c and c.visible then
                if c.isGrabbed and c:isGrabbed() then
                    grabbedCloth = c
                end
                candidates[#candidates + 1] = {
                    cloth = c,
                    zIndex = c.zIndex or 0,
                    _order = i
                }
            end
        end
        table.sort(candidates, compareZDesc)
        for _, entry in ipairs(candidates) do
            local c = entry.cloth
            if c:hitTest(cx, cy, c.grabRadius) then
                hoveredCloth = c
                break
            end
        end
    end

    self.activeGrabClothId = grabbedCloth and grabbedCloth.id or nil
    self.hoveredClothId = hoveredCloth and hoveredCloth.id or nil

    local hitPart = nil
    local hitSubId = nil
    local hitSub = nil

    if self.lockedPart and self.lockedSubRegion and hand:isInContact() then
        hitPart = self.lockedPart
        hitSubId = self.lockedSubRegion.id
        hitSub = self.lockedSubRegion
    elseif not grabbedCloth then
        for _, part in ipairs(parts) do
            local occludedBySolidCloth = false
            if cloths then
                for _, c in ipairs(cloths) do
                    if c.visible and c.blocksPartsBelow and (c.zIndex or 0) > (part.zIndex or 0) then
                        if c:hitTest(cx, cy, 0) then
                            occludedBySolidCloth = true
                            break
                        end
                    end
                end
            end
            if not occludedBySolidCloth then
                local hit, subId, subObj = part:hitTest(cx, cy)
                if hit then
                    hitPart = part
                    hitSubId = subId
                    hitSub = subObj
                    break
                end
            end
        end
    end

    self.hoveredPartId = hitPart and hitPart.id or nil
    self.hoveredSubRegionId = hitSubId
    self.hoveredDepth = (hitPart and hitSub and hitSub.role == "cavity")
        and hitPart:getCavityDepth(cx, cy, hitSub) or 0

    local inContact = hand:isInContact()
    local _, _, speed = hand:getVelocity()
    local _, _, dirX, dirY = hand:getDirection()

    for _, part in ipairs(parts) do
        local st = self:getPartState(part.id)
        local isTarget = (part == hitPart)
        local nowContact = isTarget and inContact
        local nowSubId = isTarget and hitSubId or nil
        local nowSub = isTarget and hitSub or nil
        local nowRole = nowSub and nowSub.role or nil
        local nowCavity = false
        if nowContact and nowRole == "cavity" then
            if nowSub.constrainEntry then
                nowCavity = (self.lockedPart == part and self.lockedSubRegion == nowSub)
            else
                local blocked = isPointCoveredByCloth(cx, cy, part, cloths, 0)
                nowCavity = (not blocked) and ((not part.canFingersEnterCavity) or part:canFingersEnterCavity(hand, nowSub))
            end
        end
        local nowDepth = (isTarget and nowRole == "cavity") and part:getCavityDepth(cx, cy, nowSub) or 0

        if nowContact and not st.inContact then
            self:dispatch("press", part, nowSubId, nowSub, nowDepth, hand, clamped, entity)
        elseif (not nowContact) and st.inContact then
            self:dispatch("release", part, st.subRegionId, nil, st.cavityDepth, hand, clamped, entity)
            st.rubEnergy = 0
            st.reversals = 0
        end

        if nowContact then
            local softness = part.getSoftness and part:getSoftness(nowSubId) or 0
            local resistance = 1 / (1 + softness * 0.65)
            if part.applySoftPressure then
                local pressIntensity = clamp(0.45 + speed / 350, 0.45, 1.3)
                part:applySoftPressure(dirX, dirY, pressIntensity, nowSubId)
            end

            -- Subtle physical drag feedback onto the contacted part (cushioned by softness)
            if speed > 10 and part.dragResponse and part.dragResponse > 0 then
                part:impulse(
                    hand.vx * part.dragResponse * clamped * 2.4 * resistance,
                    hand.vy * part.dragResponse * clamped * 2.4 * resistance
                )
            end

            -- Detect cavity insertion when entering cavity from non-cavity or on press inside cavity
            if nowCavity and (not st.inCavity or not st.inContact) then
                self:dispatch("insert", part, nowSubId, nowSub, nowDepth, hand, clamped, entity)
            end

            -- Update rub energy (speed + rhythmic direction reversals)
            if speed >= self.rubSpeedThreshold then
                local dot = st.lastDirX * dirX + st.lastDirY * dirY
                if (st.lastDirX ~= 0 or st.lastDirY ~= 0) and dot < -0.35 then
                    st.reversals = st.reversals + 1
                    st.rubEnergy = clamp(st.rubEnergy + 14, 0, 100)
                end
                st.rubEnergy = clamp(st.rubEnergy + (speed / 280) * 65 * clamped, 0, 100)
                st.lastDirX = dirX
                st.lastDirY = dirY
            else
                st.rubEnergy = math.max(0, st.rubEnergy - self.rubDecay * clamped)
            end

            -- Continuous movement callback
            if speed > 15 then
                self:dispatch("move", part, nowSubId, nowSub, nowDepth, hand, clamped, entity)
            end

            -- Rubbing callbacks (general + inside vs outside)
            local isRubbing = (speed >= self.rubSpeedThreshold) and (st.rubEnergy >= self.rubEnergyThreshold)
            if isRubbing then
                self:dispatch("rub", part, nowSubId, nowSub, nowDepth, hand, clamped, entity)
                if nowCavity then
                    self:dispatch("rub_inside", part, nowSubId, nowSub, nowDepth, hand, clamped, entity)
                else
                    self:dispatch("rub_outside", part, nowSubId, nowSub, nowDepth, hand, clamped, entity)
                end
            end
        else
            st.rubEnergy = math.max(0, st.rubEnergy - self.rubDecay * clamped)
            st.lastDirX = 0
            st.lastDirY = 0
        end

        st.inContact = nowContact
        st.subRegionId = nowSubId
        st.subRegionRole = nowRole
        st.inCavity = nowCavity
        st.cavityDepth = nowDepth
    end
end

function Interactions:getLastEvent()
    return self.lastEvent
end

function Interactions:getHoveredInfo()
    return self.hoveredPartId, self.hoveredSubRegionId, self.hoveredDepth
end

return Interactions
