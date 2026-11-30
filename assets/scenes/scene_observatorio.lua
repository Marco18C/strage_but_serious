local Hand = require("src.motor.hand")
local Entity = require("src.motor.entity")
local PartObject = require("src.motor.part_object")
local Interactions = require("src.motor.interactions")
local Stains = require("src.motor.stains")
local Subtitles = require("src.motor.subtitles")
local Assets = require("src.assets")

local SceneObservatorio = {}
SceneObservatorio.__index = SceneObservatorio

function SceneObservatorio.new(opts)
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
        hand = Hand.new({ x = vw * 0.5, y = vh * 0.74 }),
        stains = Stains.new(vw, vh),
        subtitles = Subtitles.new({ virtualW = vw, virtualH = vh }),
        interactions = Interactions.new({
            rubSpeedThreshold = 34,
            rubEnergyThreshold = 16,
            rubDecay = 28
        }),
        entity = nil,
        parts = {},
        elapsed = 0,
        lastEventText = "Observatorio en línea"
    }, SceneObservatorio)

    self:setupEntityAndParts()
    self:setupInteractions()
    self.subtitles:push(
        "Observatorio",
        "Módulo orbital activo. Interactúa con el giroscopio central o los estabilizadores laterales.",
        4.6,
        { accentColor = { 0.98, 0.84, 0.38 } }
    )
    return self
end

function SceneObservatorio:setupEntityAndParts()
    local e = Entity.new({
        name = "Observatorio Cinético O-03",
        x = 640,
        y = 335,
        width = 250,
        height = 250,
        k = 135,
        damping = 11.5,
        mass = 1.5,
        maxOffset = 80,
        zIndex = 0
    })

    e:defineMeter("orbita", 55, 0, 100, 1.2)
    e:configureFace({
        offsetX = 0,
        offsetY = -98,
        width = 164,
        height = 164,
        zIndex = 12,
        k = 210,
        damping = 13
    })

    e:registerExpression("calma", { frames = { "face_calma_1" }, frameDuration = 0.6, loop = false, mood = "calma" })
    e:registerExpression("esfuerzo", { frames = { "face_esfuerzo_1", "face_esfuerzo_2" }, frameDuration = 0.24, loop = true, mood = "esfuerzo" })
    Assets.preload({
        { key = "face_calma_1", width = 164, height = 164, opts = { shape = "face", mood = "calma" } },
        { key = "face_esfuerzo_1", width = 164, height = 164, opts = { shape = "face", mood = "esfuerzo" } },
        { key = "face_esfuerzo_2", width = 164, height = 164, opts = { shape = "face", mood = "esfuerzo" } }
    })

    e:addState("activo", {
        initial = true,
        face = "calma",
        onEnter = function(ent)
            ent.borderColor = { 0.98, 0.84, 0.38, 0.92 }
        end
    })

    local giroscopio = PartObject.new({
        id = "giroscopio",
        label = "Giroscopio",
        baseX = 640,
        baseY = 395,
        width = 124,
        height = 124,
        shape = "circle",
        zIndex = 9,
        color = { 0.16, 0.18, 0.26, 0.95 },
        borderColor = { 0.98, 0.84, 0.38, 0.95 },
        dragResponse = 0.38,
        spring = { k = 115, damping = 8.5, mass = 1.4, maxOffset = 95 }
    })
    giroscopio:attachToEntity(0.9, e)

    e:addPart(giroscopio)
    self.entity = e
    self.parts = { giroscopio = giroscopio }
end

function SceneObservatorio:setupInteractions()
    local scene = self
    self.interactions:register({
        id = "giroscopio_move",
        partId = "giroscopio",
        action = "move",
        minFingers = 0,
        cooldown = 0.05,
        priority = 4,
        callback = function(ev)
            ev.part:impulse(ev.vx * 0.06, ev.vy * 0.06)
            scene.entity:addMeter("orbita", 10 * ev.dt)
            scene.lastEventText = string.format("Giroscopio vel=%.0f", ev.speed)
        end
    })

    self.interactions:register({
        id = "giroscopio_rub",
        partId = "giroscopio",
        action = "rub",
        minFingers = 1,
        cooldown = 0.09,
        priority = 7,
        callback = function(ev)
            scene.entity:setFace("esfuerzo", 0.55, 2)
            scene.entity:impulse(ev.dirX * 90, ev.dirY * 90)
            scene.lastEventText = string.format("Impulso orbital (%s)", ev.cardinalDirection)
        end
    })
end

function SceneObservatorio:applyKeybindings(bindings)
    self.hand:setFingerBindings(bindings)
    self.hand.spaceHeld = false
    self.hand.zSpring:setTarget(0)
    self.subtitles:setFingerHintLabel(table.concat(self.hand:getFingerDisplayLabels(), " "))
    return self
end

function SceneObservatorio:keypressed(key)
    if self.hand:keypressed(key) then
        if key == "space" then
            self.subtitles:notifyControlUsed("space")
        else
            self.subtitles:notifyControlUsed("fingers")
        end
        return
    end
    if key == "f1" then
        self.debugMode = not self.debugMode
    elseif key == "5" then
        self.entity:impulse(190, -140)
        self.lastEventText = "Pulso orbital aplicado"
    end
end

function SceneObservatorio:keyreleased(key)
    self.hand:keyreleased(key)
end

function SceneObservatorio:mousemoved(vx, vy, dx, dy)
    self.hand:setPosition(vx, vy)
    local dist = math.sqrt((dx or 0) * (dx or 0) + (dy or 0) * (dy or 0))
    if dist > 0 then
        self.subtitles:notifyMouseMoved(dist)
    end
end

function SceneObservatorio:mousepressed(vx, vy, button)
    if self.hand:mousepressed(vx, vy, button) then
        self.subtitles:notifyControlUsed("fingers")
        return
    end
    self.subtitles:mousepressed(vx, vy, button)
end

function SceneObservatorio:mousereleased(vx, vy, button)
    self.hand:mousereleased(vx, vy, button)
end

function SceneObservatorio:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end
    self.elapsed = self.elapsed + clamped
    self.hand:updateControls(clamped)
    self.interactions:applyConstraints(clamped, self.hand, self.entity)
    self.hand:updateKinematics(clamped)
    self.subtitles:update(clamped, self.hand, self.virtualW, self.virtualH)
    self.entity:update(clamped)
    self.interactions:update(clamped, self.hand, self.entity)
    self.stains:update(clamped)
end

function SceneObservatorio:draw()
    love.graphics.setColor(0.05, 0.07, 0.12, 1)
    love.graphics.rectangle("fill", 0, 0, self.virtualW, self.virtualH)

    love.graphics.setColor(0.98, 0.84, 0.38, 0.14)
    love.graphics.setLineWidth(1.2)
    love.graphics.circle("line", 640, 360, 220 + math.sin(self.elapsed * 1.2) * 8)
    love.graphics.circle("line", 640, 360, 310)

    self.stains:drawMarks()
    self.entity:draw(self.debugMode)
    self.stains:drawParticles()

    local px = self.virtualW - 356
    local py = 20
    love.graphics.setColor(0.06, 0.08, 0.12, 0.84)
    love.graphics.rectangle("fill", px, py, 334, 118, 10, 10)
    love.graphics.setColor(0.98, 0.84, 0.38, 0.68)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", px, py, 334, 118, 10, 10)
    love.graphics.setFont(self.fontTitle)
    love.graphics.setColor(0.98, 0.86, 0.44, 0.98)
    love.graphics.print(self.entity.name, px + 14, py + 10)
    love.graphics.setFont(self.fontHud)
    love.graphics.setColor(0.92, 0.96, 1.0, 0.95)
    love.graphics.print(string.format("Órbita: %d%% | Estado: %s",
        math.floor(self.entity:getMeter("orbita") + 0.5),
        self.lastEventText), px + 14, py + 42)
    love.graphics.setFont(self.fontSmall)
    love.graphics.setColor(0.80, 0.86, 0.94, 0.86)
    love.graphics.print("[5] Impulso | [F1] Debug | [F3] Selector", px + 14, py + 82)

    self.hand:draw(self.debugMode)
    self.entity:drawForeground(self.debugMode)
    self.subtitles:draw(self.virtualW, self.virtualH, self.debugMode)
end

return SceneObservatorio
