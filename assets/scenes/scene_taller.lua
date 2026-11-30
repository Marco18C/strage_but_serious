local Hand = require("src.motor.hand")
local Entity = require("src.motor.entity")
local PartObject = require("src.motor.part_object")
local Interactions = require("src.motor.interactions")
local Stains = require("src.motor.stains")
local Subtitles = require("src.motor.subtitles")
local Assets = require("src.assets")

local SceneTaller = {}
SceneTaller.__index = SceneTaller

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function SceneTaller.new(opts)
    opts = opts or {}
    local vw = opts.virtualW or 1280
    local vh = opts.virtualH or 720

    local self = setmetatable({
        virtualW = vw,
        virtualH = vh,
        debugMode = false,
        fontTitle = love.graphics.newFont(16),
        fontHud = love.graphics.newFont(13),
        fontSmall = love.graphics.newFont(11),
        hand = Hand.new({ x = vw * 0.5, y = vh * 0.72 }),
        stains = Stains.new(vw, vh),
        subtitles = Subtitles.new({ virtualW = vw, virtualH = vh }),
        interactions = Interactions.new({
            rubSpeedThreshold = 36,
            rubEnergyThreshold = 18,
            rubDecay = 30
        }),
        entity = nil,
        parts = {},
        lastEventText = "Sin actividad reciente"
    }, SceneTaller)

    self:setupEntityAndParts()
    self:setupInteractions()
    self.subtitles:push(
        "Taller",
        "Escena de calibración cargada. Frota el dial lateral, pulsa el sensor o abre elección múltiple con [M].",
        4.6,
        { accentColor = { 0.44, 0.84, 1.0 } }
    )
    return self
end

function SceneTaller:setupEntityAndParts()
    local e = Entity.new({
        name = "Banco de Calibración T-02",
        x = 640,
        y = 330,
        width = 240,
        height = 240,
        k = 160,
        damping = 13.0,
        mass = 1.3,
        maxOffset = 72,
        zIndex = 0
    })

    e:defineMeter("estabilidad", 40, 0, 100, 1.5)
    e:defineMeter("pulso", 0, 0, 100, 3.0)

    e:configureFace({
        offsetX = 0,
        offsetY = -96,
        width = 164,
        height = 164,
        zIndex = 12,
        k = 220,
        damping = 14
    })

    e:registerExpression("calma", { frames = { "face_calma_1" }, frameDuration = 0.6, loop = false, mood = "calma" })
    e:registerExpression("sorpresa", { frames = { "face_sorpresa" }, frameDuration = 0.4, loop = false, mood = "sorpresa" })
    e:registerExpression("alivio", { frames = { "face_alivio_1", "face_alivio_2" }, frameDuration = 0.45, loop = true, mood = "alivio" })

    Assets.preload({
        { key = "face_calma_1", width = 164, height = 164, opts = { shape = "face", mood = "calma" } },
        { key = "face_sorpresa", width = 164, height = 164, opts = { shape = "face", mood = "sorpresa" } },
        { key = "face_alivio_1", width = 164, height = 164, opts = { shape = "face", mood = "alivio" } },
        { key = "face_alivio_2", width = 164, height = 164, opts = { shape = "face", mood = "alivio" } }
    })

    e:addState("reposo", {
        initial = true,
        face = "calma",
        onEnter = function(ent)
            ent.borderColor = { 0.42, 0.80, 1.0, 0.92 }
        end
    })

    local dial = PartObject.new({
        id = "dial_izquierdo",
        label = "Dial de Carga",
        baseX = 430,
        baseY = 340,
        width = 108,
        height = 108,
        shape = "circle",
        zIndex = 8,
        color = { 0.14, 0.22, 0.34, 0.95 },
        borderColor = { 0.42, 0.80, 1.0, 0.94 },
        dragResponse = 0.34,
        spring = { k = 150, damping = 11, mass = 1.1, maxOffset = 80 }
    })
    dial:attachToEntity(0.85, e)

    local sensor = PartObject.new({
        id = "sensor_derecho",
        label = "Sensor Térmico",
        baseX = 850,
        baseY = 340,
        width = 116,
        height = 116,
        shape = "rounded",
        zIndex = 8,
        color = { 0.16, 0.28, 0.32, 0.95 },
        borderColor = { 0.36, 0.94, 0.78, 0.94 },
        dragResponse = 0.25,
        spring = { k = 210, damping = 14, mass = 0.9, maxOffset = 65 }
    })
    sensor:attachToEntity(0.75, e)

    e:addPart(dial)
    e:addPart(sensor)

    self.entity = e
    self.parts = { dial = dial, sensor = sensor }
end

function SceneTaller:setupInteractions()
    local scene = self
    self.interactions:register({
        id = "dial_rub",
        partId = "dial_izquierdo",
        action = "rub",
        minFingers = 1,
        cooldown = 0.08,
        priority = 5,
        callback = function(ev)
            scene.entity:addMeter("pulso", 22 * ev.dt + 1.5)
            ev.part:impulse(ev.dirX * 80, ev.dirY * 80)
            scene.entity:setFace("sorpresa", 0.5, 2)
            scene.lastEventText = string.format("Dial frotado (%s)", ev.cardinalDirection)
        end
    })

    self.interactions:register({
        id = "sensor_press",
        partId = "sensor_derecho",
        action = "press",
        minFingers = 0,
        cooldown = 0.16,
        priority = 6,
        callback = function(ev)
            ev.part:impulse(0, -180)
            scene.entity:addMeter("estabilidad", 12)
            scene.entity:setFace("alivio", 0.9, 3)
            scene.stains:emitBurst({
                x = ev.x,
                y = ev.y,
                count = 8,
                speedMin = 90,
                speedMax = 210,
                color = { 0.36, 0.94, 0.78, 0.75 },
                landingOffsetMin = 40,
                landingOffsetMax = 140
            })
            scene.lastEventText = "Sensor activado (+12 estabilidad)"
        end
    })
end

function SceneTaller:openChoiceDemo()
    local scene = self
    self.subtitles:showChoices({
        speaker = "Taller",
        prompt = "Selecciona una calibración arrancando su etiqueta:",
        accentColor = { 0.42, 0.84, 1.0 },
        timeout = 10.0,
        triggerTimeoutOnEmptyClick = true,
        choices = {
            { id = "impulso", label = "Impulso Vertical" },
            { id = "equilibrio", label = "Equilibrar Medidores" }
        },
        onSelect = function(choice, index)
            scene.lastEventText = string.format("Elección #%d: %s", index, tostring(choice.id))
            if choice.id == "impulso" then
                scene.entity:impulse(0, -210)
            else
                scene.entity:setMeter("estabilidad", 80)
                scene.entity:setMeter("pulso", 25)
            end
            scene.subtitles:sayNow("Taller", "Aplicado: " .. tostring(choice.label), 2.8)
        end,
        onTimeout = function(reason)
            scene.lastEventText = "Elección cancelada (" .. tostring(reason) .. ")"
        end
    })
end

function SceneTaller:applyKeybindings(bindings)
    self.hand:setFingerBindings(bindings)
    self.hand.spaceHeld = false
    self.hand.zSpring:setTarget(0)
    self.subtitles:setFingerHintLabel(table.concat(self.hand:getFingerDisplayLabels(), " "))
    return self
end

function SceneTaller:keypressed(key)
    if self.hand:keypressed(key) then
        if key == "space" then
            self.subtitles:notifyControlUsed("space")
        else
            self.subtitles:notifyControlUsed("fingers")
        end
        return
    end
    if key == "m" then
        self:openChoiceDemo()
    elseif key == "f1" then
        self.debugMode = not self.debugMode
    elseif key == "c" then
        self.stains:clear()
    end
end

function SceneTaller:keyreleased(key)
    self.hand:keyreleased(key)
end

function SceneTaller:mousemoved(vx, vy, dx, dy)
    self.hand:setPosition(vx, vy)
    local dist = math.sqrt((dx or 0) * (dx or 0) + (dy or 0) * (dy or 0))
    if dist > 0 then
        self.subtitles:notifyMouseMoved(dist)
    end
end

function SceneTaller:mousepressed(vx, vy, button)
    if self.hand:mousepressed(vx, vy, button) then
        self.subtitles:notifyControlUsed("fingers")
        return
    end
    self.subtitles:mousepressed(vx, vy, button)
end

function SceneTaller:mousereleased(vx, vy, button)
    self.hand:mousereleased(vx, vy, button)
end

function SceneTaller:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    self.hand:updateControls(clamped)
    if not self.subtitles:isChoiceGrabbed() then
        self.interactions:applyConstraints(clamped, self.hand, self.entity)
    end
    self.hand:updateKinematics(clamped)
    self.subtitles:update(clamped, self.hand, self.virtualW, self.virtualH)

    self.entity:update(clamped)
    if not self.subtitles:isChoiceGrabbed() then
        self.interactions:update(clamped, self.hand, self.entity)
    end
    self.stains:update(clamped)
end

function SceneTaller:draw()
    love.graphics.setColor(0.07, 0.10, 0.15, 1)
    love.graphics.rectangle("fill", 0, 0, self.virtualW, self.virtualH)
    love.graphics.setColor(0.14, 0.20, 0.28, 0.5)
    love.graphics.setLineWidth(1)
    for x = 0, self.virtualW, 64 do
        love.graphics.line(x, 0, x, self.virtualH)
    end
    for y = 0, self.virtualH, 64 do
        love.graphics.line(0, y, self.virtualW, y)
    end

    self.stains:drawMarks()
    self.entity:draw(self.debugMode)
    self.stains:drawParticles()

    -- HUD
    local px = self.virtualW - 356
    local py = 20
    love.graphics.setColor(0.06, 0.08, 0.12, 0.84)
    love.graphics.rectangle("fill", px, py, 334, 132, 10, 10)
    love.graphics.setColor(0.42, 0.80, 1.0, 0.68)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", px, py, 334, 132, 10, 10)
    love.graphics.setFont(self.fontTitle)
    love.graphics.setColor(0.55, 0.86, 1.0, 0.98)
    love.graphics.print(self.entity.name, px + 14, py + 10)
    love.graphics.setFont(self.fontHud)
    love.graphics.setColor(0.90, 0.95, 1.0, 0.95)
    love.graphics.print(string.format("Estabilidad: %d%% | Pulso: %d%%",
        math.floor(clamp(self.entity:getMeter("estabilidad"), 0, 100) + 0.5),
        math.floor(clamp(self.entity:getMeter("pulso"), 0, 100) + 0.5)), px + 14, py + 40)
    love.graphics.setColor(0.62, 0.94, 0.80, 0.95)
    love.graphics.print("Evento: " .. self.lastEventText, px + 14, py + 66)
    love.graphics.setFont(self.fontSmall)
    love.graphics.setColor(0.78, 0.86, 0.96, 0.86)
    love.graphics.print("[M] Elección | [C] Limpiar | [F1] Debug | [F3] Selector", px + 14, py + 98)

    if self.subtitles:isChoiceVisible() then
        self.entity:drawForeground(self.debugMode)
        self.subtitles:draw(self.virtualW, self.virtualH, self.debugMode)
        self.hand:draw(self.debugMode)
    else
        self.hand:draw(self.debugMode)
        self.entity:drawForeground(self.debugMode)
        self.subtitles:draw(self.virtualW, self.virtualH, self.debugMode)
    end
end

return SceneTaller
