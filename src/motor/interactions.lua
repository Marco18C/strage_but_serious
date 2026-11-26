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
                    local event = {
                        ruleId = rule.id,
                        action = action,
                        part = part,
                        partId = part.id,
                        subRegionId = subRegionId,
                        subRegion = subRegion,
                        depth = depth,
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

function Interactions:update(dt, hand, entity, extraParts)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 or not hand then
        return
    end
    self.elapsedTime = self.elapsedTime + clamped

    local cx, cy = hand:getContactPoint()
    local parts = collectCandidateParts(entity, extraParts)

    local hitPart = nil
    local hitSubId = nil
    local hitSub = nil

    for _, part in ipairs(parts) do
        local hit, subId, subObj = part:hitTest(cx, cy)
        if hit then
            hitPart = part
            hitSubId = subId
            hitSub = subObj
            break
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
        local nowCavity = nowContact and (nowRole == "cavity")
        local nowDepth = (isTarget and nowRole == "cavity") and part:getCavityDepth(cx, cy, nowSub) or 0

        if nowContact and not st.inContact then
            self:dispatch("press", part, nowSubId, nowSub, nowDepth, hand, clamped, entity)
        elseif (not nowContact) and st.inContact then
            self:dispatch("release", part, st.subRegionId, nil, st.cavityDepth, hand, clamped, entity)
            st.rubEnergy = 0
            st.reversals = 0
        end

        if nowContact then
            -- Subtle physical drag feedback onto the contacted part
            if speed > 10 and part.dragResponse and part.dragResponse > 0 then
                part:impulse(hand.vx * part.dragResponse * clamped * 2.4, hand.vy * part.dragResponse * clamped * 2.4)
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
