local Hand = require("src.motor.hand")
local Entity = require("src.motor.entity")
local PartObject = require("src.motor.part_object")
local Interactions = require("src.motor.interactions")
local Stains = require("src.motor.stains")
local Subtitles = require("src.motor.subtitles")
local Assets = require("src.assets")
local BodyMesh = require("src.motor.body_mesh")
local Limb = require("src.motor.limbs")
local Cloth = require("src.motor.cloth")
local Wetness = require("src.motor.wetness")
local Dialogues = require("src.valeria_dialogues")

local SceneValeria = {}
SceneValeria.__index = SceneValeria

-- Paleta cálida de habitación en primera cita (tarde de lluvia y lectura)
local THEME = {
    bgTop       = { 0.10, 0.08, 0.13, 1.0 },
    bgBottom    = { 0.16, 0.11, 0.16, 1.0 },
    warmGlow    = { 0.96, 0.72, 0.56, 0.08 },
    panelBg     = { 0.08, 0.06, 0.10, 0.84 },
    panelBorder = { 0.86, 0.64, 0.68, 0.58 },
    valAccent   = { 0.96, 0.72, 0.78 },
    valHot      = { 1.00, 0.48, 0.62 },
    valSoft     = { 0.86, 0.78, 0.96 },
    player      = { 0.66, 0.86, 0.98 },
    narrator    = { 0.86, 0.80, 0.70 },
    sweetColor  = { 0.44, 0.92, 0.76 },
    warnColor   = { 0.98, 0.54, 0.44 },
    goldColor   = { 0.98, 0.82, 0.48 }
}

-- Configuración física y narrativa de cada acto de la cita
local PHASE_CONFIG = {
    curiosidad = {
        chapter = "Cap. I · Curiosidad",
        idealMinSpeed = 35,
        idealMaxSpeed = 140,
        hardMaxSpeed = 240,
        pleasureCap = 34,
        pose = "front",
        breathAmpY = 2.6,
        breathSpeed = 1.6,
        cavity = { maxLockFingers = 0, maxDepth = 0.28, wallHalfWidth = 16, softness = 0.20, closed = true }
    },
    confianza = {
        chapter = "Cap. II · Confianza",
        idealMinSpeed = 55,
        idealMaxSpeed = 195,
        hardMaxSpeed = 310,
        pleasureCap = 68,
        pose = "side",
        breathAmpY = 3.8,
        breathSpeed = 2.1,
        cavity = { maxLockFingers = 1, maxDepth = 0.48, wallHalfWidth = 24, softness = 0.48, closed = false }
    },
    ritmo = {
        chapter = "Cap. III · Sin guion",
        idealMinSpeed = 90,
        idealMaxSpeed = 265,
        hardMaxSpeed = 400,
        pleasureCap = 91,
        pose = "angled",
        breathAmpY = 5.2,
        breathSpeed = 2.8,
        cavity = { maxLockFingers = 2, maxDepth = 0.76, wallHalfWidth = 38, softness = 0.82, closed = false }
    },
    umbral = {
        chapter = "Cap. IV · Al borde",
        idealMinSpeed = 125,
        idealMaxSpeed = 345,
        hardMaxSpeed = 520,
        pleasureCap = 100,
        pose = "angled",
        breathAmpY = 6.8,
        breathSpeed = 3.7,
        cavity = { maxLockFingers = 2, maxDepth = 0.92, wallHalfWidth = 48, softness = 1.10, closed = false }
    },
    pico = {
        chapter = "Clímax · Sin palabras",
        idealMinSpeed = 80,
        idealMaxSpeed = 360,
        hardMaxSpeed = 600,
        pleasureCap = 100,
        pose = "angled",
        breathAmpY = 8.4,
        breathSpeed = 4.9,
        cavity = { maxLockFingers = 2, maxDepth = 0.94, wallHalfWidth = 52, softness = 1.18, closed = false }
    },
    epilogo = {
        chapter = "Epílogo · Después de la lluvia",
        idealMinSpeed = 25,
        idealMaxSpeed = 155,
        hardMaxSpeed = 280,
        pleasureCap = 100,
        pose = "side",
        breathAmpY = 3.2,
        breathSpeed = 1.75,
        cavity = { maxLockFingers = 2, maxDepth = 0.86, wallHalfWidth = 46, softness = 1.05, closed = false }
    }
}

-- Calibración anatómica heredada de scene_demo.lua para encajar con los sprites PNG del proyecto
local LIMB_OFFSET_BASE = {
    localOffset = true,
    s1 = { ox = 0, oy = -8, pox = -12, poy = -10 },
    s2 = { ox = 10, oy = -15 }
}

local ARM_HITBOX_BASE = {
    s1Start = { localOffsetX = 4, localOffsetY = 6, worldOffsetX = 0, worldOffsetY = -4, radiusOffset = 4 },
    s1End   = { localOffsetX = -4, localOffsetY = -2, worldOffsetX = 2, worldOffsetY = 2, radiusOffset = -4 },
    s2Start = { localOffsetX = 0, localOffsetY = 0, worldOffsetX = 0, worldOffsetY = 0, radiusOffset = 0 },
    s2End   = { localOffsetX = 0, localOffsetY = 4, worldOffsetX = 0, worldOffsetY = 0, radiusOffset = 6 }
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function mirrorHitboxCfg(cfg)
    return {
        localOffsetX = -(cfg.localOffsetX or 0),
        localOffsetY = cfg.localOffsetY or 0,
        worldOffsetX = -(cfg.worldOffsetX or 0),
        worldOffsetY = cfg.worldOffsetY or 0,
        radiusOffset = cfg.radiusOffset or 0
    }
end

local function pickRandom(list)
    if not list or #list == 0 then
        return ""
    end
    return list[math.random(1, #list)]
end

function SceneValeria.new(opts)
    opts = opts or {}
    local vw = opts.virtualW or 1280
    local vh = opts.virtualH or 720
    local startClothed = (opts.startClothed ~= false)

    local self = setmetatable({
        virtualW = vw,
        virtualH = vh,
        startClothed = startClothed,
        debugMode = false,
        fontTitle = love.graphics.newFont(16),
        fontChapter = love.graphics.newFont(14),
        fontHud = love.graphics.newFont(13),
        fontSmall = love.graphics.newFont(11),

        hand = Hand.new({ x = vw * 0.5, y = vh * 0.76 }),
        stains = Stains.new(vw, vh),
        wetness = Wetness.new(),
        subtitles = Subtitles.new(),
        interactions = Interactions.new({
            rubSpeedThreshold = 34,
            rubEnergyThreshold = 16,
            rubDecay = 32
        }),

        entity = nil,
        bodyMesh = nil,
        limb = nil,
        otherLimb = nil,
        arm_izq = nil,
        arm_der = nil,
        parts = {},
        cloths = {},
        clothMap = {},

        -- Estado de gameplay táctil
        elapsedTime = 0,
        dialogueCooldown = 0,
        tensionWarnCooldown = 0,
        clothHintCooldown = 0,
        currentSpeed = 0,
        smoothedSpeed = 0,
        speedQuality = "idle", -- "idle" | "slow" | "sweet" | "fast" | "rough"
        peakHoldTime = 0,
        peakHoldTarget = 2.4,
        afterglowCalmTime = 0,
        picoWavesRemaining = 0,
        picoWaveTimer = 0,

        -- Habituación por zona (evita que frotar un único sitio baste para el pico)
        zoneFatigue = {
            chest_l = 0,
            chest_r = 0,
            exterior = 0,
            interior = 0
        },
        zoneRecentTouch = {
            chest_l = -100,
            chest_r = -100,
            exterior = -100,
            interior = -100
        },
        lastZoneId = nil,

        -- Petición / deseo táctil actual de Valeria
        activeDesire = nil,
        desireProgress = 0,
        desireCompletedCount = 0,
        desireSwapCooldown = 0,
        chestAltLast = nil,

        -- Seguimiento narrativo, charla en frío y rejugabilidad
        flags = {},
        tornCount = 0,
        removedUpperCount = 0,
        underwearCleared = false,
        roughMoments = 0,
        gentleMoments = 0,
        deepPrecisionTime = 0,
        endingUnlocked = nil,
        lifeChatIdx = 0,
        bookTriviaIdx = 0,
        coldGuardIdx = 0,
        storyBeatsHeard = 0,
        deckIndices = {},
        chestChatTimer = 0,
        exteriorBookTimer = 0,
        idleTime = 0,
        idleWarnCooldown = 0,
        slowHotTimer = 0,
        sameChestSideTime = 0,
        sameChestSideId = nil,
        rainDrops = {},
        lastInteractionText = "Esperando el primer gesto"
    }, SceneValeria)

    for i = 1, 42 do
        self.rainDrops[i] = {
            x = math.random(0, vw),
            y = math.random(0, vh),
            len = math.random(12, 24),
            speed = math.random(190, 310),
            alpha = 0.04 + math.random() * 0.06
        }
    end

    self.stains:setWetness(self.wetness)

    self:setupEntity()
    self:setupBodyAndLimbs()
    self:setupParts()
    self:setupCloths()
    self:setupInteractions()
    self:applyPhasePhysics("curiosidad", true)
    self:selectNextDesire("curiosidad")
    self:setupOpeningNarrative()

    return self
end

-- ============================================================================
-- 1. ENTIDAD, ROSTRO Y MÁQUINA DE ESTADOS NARRATIVA (5 ACTOS + EPÍLOGO)
-- ============================================================================

function SceneValeria:setupEntity()
    local e = Entity.new({
        name = "Valeria",
        x = 640,
        y = 330,
        width = 270,
        height = 280,
        k = 145,
        damping = 12.5,
        mass = 1.4,
        maxOffset = 75,
        breathAmpX = 0.0,
        breathAmpY = 2.6,
        breathSpeed = 1.6,
        zIndex = 0
    })
    self.entity = e

    -- Medidores principales del gameplay
    e:defineMeter("confianza", 10, 0, 100, 0.25) -- Crece con tacto suave y cuidado
    e:defineMeter("placer", 0, 0, 100, 1.9)      -- Progreso hacia el pico (con techos dinámicos)
    e:defineMeter("tension", 0, 0, 100, 6.2)     -- Brusquedad / sobrestimulación
    e:defineMeter("sincronia", 20, 0, 100, 4.0)  -- Precisión de ritmo dentro del punto dulce

    -- Medidores espejo usados internamente por Entity:drawBody para el pulso visual
    e:defineMeter("energia", 10, 0, 100, 0)
    e:defineMeter("resonancia", 0, 0, 100, 0)

    e:setVar("ciclosPico", 0)
    e:setVar("ruta", "pendiente")

    e:configureFace({
        offsetX = 0,
        offsetY = -136,
        width = 204,
        height = 204,
        zIndex = 22,
        k = 230,
        damping = 14
    })

    e:registerExpression("calma", {
        frames = { "face_calma_1" },
        frameDuration = 0.65,
        loop = false,
        mood = "calma"
    })
    e:registerExpression("sorpresa", {
        frames = { "face_sorpresa" },
        frameDuration = 0.4,
        loop = false,
        mood = "sorpresa"
    })
    e:registerExpression("esfuerzo", {
        frames = { "face_esfuerzo_1", "face_esfuerzo_2" },
        frameDuration = 0.24,
        loop = true,
        shake = 1.8,
        mood = "esfuerzo"
    })
    e:registerExpression("extasis", {
        frames = { "face_esfuerzo_1", "face_esfuerzo_2" },
        frameDuration = 0.14,
        loop = true,
        shake = 3.2,
        mood = "esfuerzo"
    })
    e:registerExpression("alivio", {
        frames = { "face_alivio_1", "face_alivio_2" },
        frameDuration = 0.48,
        loop = true,
        mood = "alivio"
    })

    Assets.preload({
        { key = "face_calma_1",    width = 204, height = 204, opts = { shape = "face", mood = "calma" } },
        { key = "face_sorpresa",   width = 204, height = 204, opts = { shape = "face", mood = "sorpresa" } },
        { key = "face_esfuerzo_1", width = 204, height = 204, opts = { shape = "face", mood = "esfuerzo" } },
        { key = "face_esfuerzo_2", width = 204, height = 204, opts = { shape = "face", mood = "esfuerzo" } },
        { key = "face_alivio_1",   width = 204, height = 204, opts = { shape = "face", mood = "alivio" } },
        { key = "face_alivio_2",   width = 204, height = 204, opts = { shape = "face", mood = "alivio" } }
    })

    local scene = self

    -- ACTO 1: Curiosidad (fría al principio: charla de primera cita, libros y preliminares lentos)
    e:addState("curiosidad", {
        initial = true,
        face = "calma",
        onEnter = function(ent)
            ent.borderColor = { 0.80, 0.66, 0.88, 0.85 }
            scene:applyPhasePhysics("curiosidad", false)
            scene:selectNextDesire("curiosidad")
        end,
        transitions = {
            {
                target = "confianza",
                priority = 2,
                condition = function(ent)
                    local enoughChat = (scene.storyBeatsHeard >= 3)
                        or (scene.desireCompletedCount >= 1 and scene.storyBeatsHeard >= 2)
                    return ent:getMeter("confianza") >= 42
                        and ent:getMeter("placer") >= 24
                        and enoughChat
                end
            }
        }
    })

    -- ACTO 2: Confianza (templada -> cálida, lenguaje sensual y cómplice; se desbloquea 1 dedo)
    e:addState("confianza", {
        face = "calma",
        onEnter = function(ent, prevState)
            ent.borderColor = { 0.96, 0.72, 0.76, 0.90 }
            scene:applyPhasePhysics("confianza", false)
            scene:selectNextDesire("confianza")
            if prevState == "curiosidad" then
                scene:playThread({
                    { speaker = "Val", text = "Mmm... vale, oficialmente ya no tengo frío. Me encanta lo cómodo que se siente hablar contigo así de cerca.", duration = 4.6, tone = "valAccent" },
                    { speaker = "Val", text = "Y esto no se parece en nada a leerlo en una novela... si quieres, puedes probar despacio con un dedo.", duration = 4.6, tone = "valSoft" }
                }, true)
            end
        end,
        transitions = {
            {
                target = "ritmo",
                priority = 2,
                condition = function(ent)
                    return ent:getMeter("confianza") >= 60
                        and ent:getMeter("placer") >= 52
                        and ent:getMeter("tension") < 60
                        and scene.desireCompletedCount >= 1
                end
            }
        }
    })

    -- ACTO 3: Sin guion / Ritmo (lenguaje cálido y abiertamente erótico; se desbloquean 2 dedos)
    e:addState("ritmo", {
        face = "esfuerzo",
        onEnter = function(ent, prevState)
            ent.borderColor = { 0.98, 0.56, 0.68, 0.95 }
            scene:applyPhasePhysics("ritmo", false)
            scene:selectNextDesire("ritmo")
            if prevState == "confianza" or prevState == "epilogo" then
                local secondRound = ent:getVar("ciclosPico", 0) >= 1
                if secondRound then
                    scene:speak("Val", "Otra vez... joder, me tienes completamente perdida. Esta vez no me guardes nada, ¿vale?", 4.4, THEME.valHot, true)
                else
                    scene:speak("Val", "Uf... a la mierda los libros. Qué bien se siente cuando me tocas así...", 4.2, THEME.valHot, true)
                    scene.subtitles:push("Val", "Ya estoy muy relajada... prueba con dos dedos, despacio al principio y luego llévame a tu ritmo.", 4.6, {
                        accentColor = THEME.valAccent
                    })
                end
            end
        end,
        transitions = {
            {
                target = "umbral",
                priority = 2,
                condition = function(ent)
                    return ent:getMeter("placer") >= 80
                        and ent:getMeter("confianza") >= 70
                        and ent:getMeter("sincronia") >= 55
                        and ent:getMeter("tension") < 55
                        and (scene.desireCompletedCount >= 2 or scene:getRecentZoneVariety() >= 2)
                end
            },
            {
                target = "confianza",
                priority = 1,
                condition = function(ent, stTime)
                    return stTime > 3.0 and ent:getMeter("placer") < 32
                end
            }
        }
    })

    -- ACTO 4: Al borde (lenguaje explícito; exige sostener ritmo, variedad y control para culminar)
    e:addState("umbral", {
        face = "extasis",
        onEnter = function(ent)
            ent.borderColor = { 1.00, 0.42, 0.58, 0.98 }
            scene.peakHoldTime = 0
            scene:applyPhasePhysics("umbral", false)
            scene:selectNextDesire("umbral")
            local secondRound = ent:getVar("ciclosPico", 0) >= 1
            if secondRound then
                scene:speak("Val", "¡Ah...! Sí, otra vez ahí dentro... no cambies el ritmo, que me voy a correr muchísimo más fuerte...", 4.4, THEME.valHot, true)
            else
                scene:speak("Val", "¡Ah, joder...! Estoy empapada... no pares ahora, mantén ese ritmo profundo y constante...", 4.4, THEME.valHot, true)
            end
        end,
        transitions = {
            {
                target = "pico",
                priority = 3,
                condition = function(ent)
                    return ent:getMeter("placer") >= 96
                        and ent:getMeter("confianza") >= 70
                        and ent:getMeter("tension") < 55
                        and ent:getMeter("sincronia") >= 60
                        and scene.peakHoldTime >= scene.peakHoldTarget
                end
            },
            {
                target = "ritmo",
                priority = 1,
                condition = function(ent, stTime)
                    return stTime > 2.5 and (ent:getMeter("placer") < 68 or ent:getMeter("tension") >= 78)
                end
            }
        }
    })

    -- ACTO 5: Clímax (pico físico + ondas de humedad + espasmos sincronizados)
    e:addState("pico", {
        face = "alivio",
        onEnter = function(ent)
            local cycles = ent:getVar("ciclosPico", 0) + 1
            ent:setVar("ciclosPico", cycles)
            ent.borderColor = { 0.44, 0.96, 0.80, 0.98 }
            ent:setFace("alivio", 3.6, 8)
            ent:impulse(0, -240)
            ent:impulseFace(0, -155)
            scene:applyPhasePhysics("pico", false)
            scene.picoWavesRemaining = (cycles >= 2) and 14 or 11
            scene.picoWaveTimer = 0
            scene.peakHoldTime = 0
            scene.activeDesire = nil

            if cycles >= 2 then
                scene:speak("Val", "¡¡Ah...!! ¡Sí, sí, joder, no puedo más...! Qué barbaridad...", 4.4, THEME.sweetColor, true)
            else
                scene:speak("Val", "¡¡Ah...!! Sí... ¡así! Oh, Dios... me estoy corriendo... no me sueltes...", 4.4, THEME.sweetColor, true)
            end
        end,
        onUpdate = function(ent, dt)
            ent:addMeter("placer", -19 * dt)
            ent:addMeter("tension", -26 * dt)
        end,
        transitions = {
            {
                target = "epilogo",
                priority = 2,
                condition = function(ent, stTime)
                    return stTime >= 4.6 and scene.picoWavesRemaining <= 0
                end
            }
        }
    })

    -- EPÍLOGO: Afterglow tierno con 3 rutas de final y opción de segundo capítulo
    e:addState("epilogo", {
        face = "alivio",
        onEnter = function(ent)
            ent.borderColor = { 0.88, 0.76, 0.96, 0.92 }
            scene.afterglowCalmTime = 0
            scene:applyPhasePhysics("epilogo", false)
            scene:resolveEndingNarrative()
        end,
        onUpdate = function(ent, dt)
            scene.afterglowCalmTime = scene.afterglowCalmTime + dt
            if ent:getMeter("placer") > 24 and scene.afterglowCalmTime < 6.0 then
                ent:addMeter("placer", -8 * dt)
            end
        end,
        transitions = {
            {
                target = "ritmo",
                priority = 2,
                condition = function(ent, stTime)
                    -- Permite un segundo capítulo ("Capítulo extra") si sigues acariciándola tras el afterglow
                    return stTime >= 7.5 and ent:getMeter("placer") >= 58 and ent:getMeter("tension") < 45
                end
            }
        }
    })

    self.entity = e
end

-- ============================================================================
-- 2. CUERPO, EXTREMIDADES, PIEZAS Y PRENDAS (ALINEADAS CON LOS SPRITES)
-- ============================================================================

function SceneValeria:setupBodyAndLimbs()
    local bm = BodyMesh.new({
        id = "torso_mesh",
        entity = self.entity,
        width = 244,
        height = 268,
        zIndex = 3,
        spriteKey = "body_mesh_base",
        drawSprite = Assets.hasTexture("body_mesh_base"),
        useCircleColliders = false,
        usePolygonNodeColliders = true,
        softPhysicsEnabled = true,
        springK = 185,
        springDamping = 12.5,
        maxBounceOffset = 22,
        deformEnabled = true,
        deformAmplitude = 1.0,
        bulgeAmplitude = 1.0
    })
    self.entity:setBodyMesh(bm)
    Assets.preload({
        { key = "body_mesh_base", width = 244, height = 268, opts = bm.spriteOpts }
    })

    local offPreset = LIMB_OFFSET_BASE
    local hbPreset = ARM_HITBOX_BASE

    local limb = Limb.new({
        id = "ext_izq",
        label = "Pierna Izquierda",
        zIndex = 12,
        anchorNodeId = "hip_l",
        anchorOffsetX = 75,
        anchorOffsetY = 40,
        followFactor = 1.0,
        multiTextureEnabled = true,
        shader = BodyMesh.getSoftDeformShader(),
        smearAngularThreshold = 2.6,
        smearLinearThreshold = 290,
        smearDuration = 0.16,
        segments = {
            {
                id = "superior",
                length = 180,
                restAngle = math.pi * 1.1,
                minAngle = -1.25,
                maxAngle = 1.25,
                offsetX = offPreset.s1.ox - 25,
                offsetY = offPreset.s1.oy,
                pivotOffsetX = offPreset.s1.pox,
                pivotOffsetY = offPreset.s1.poy,
                localOffset = offPreset.localOffset,
                k = 128,
                damping = 9.5,
                baseWidth = 42,
                sideAScale = 3.1,
                sideBScale = 1.5,
                massK = 1040,
                massDamping = 7.0,
                maxMassOffset = 2200,
                endHitboxes = {
                    start = { localOffsetX = 0, localOffsetY = 0, worldOffsetX = -30, worldOffsetY = 0, radiusOffset = 0 },
                    ["end"] = { localOffsetX = 0, localOffsetY = 4, worldOffsetX = 20, worldOffsetY = 30, radiusOffset = -10 }
                },
                textures = {
                    single = { texture = "l_leg_single", rotation = math.pi * 1.10, pivotOffsetX = -25, pivotOffsetY = -8,  pivotOffX = 0,   pivotOffY = 0,   endHitboxes = { start = { radiusOffset = 0 }, ["end"] = { radiusOffset = 0 } } },
                    front  = { texture = "l_leg_front",  rotation = math.pi * 0.55, pivotOffsetX = 0,   pivotOffsetY = -29, pivotOffX = -21, pivotOffY = -25, endHitboxes = { start = { localOffsetX = 25, localOffsetY = 25, radiusOffset = -10 }, ["end"] = { worldOffsetY = -4, radiusOffset = 0 } } },
                    angled = { texture = "l_leg_angled", rotation = math.pi * 1.10, pivotOffsetX = -28, pivotOffsetY = -6,  pivotOffX = -8,  pivotOffY = 4,   endHitboxes = { start = { localOffsetY = 18, radiusOffset = 4 }, ["end"] = { localOffsetX = -4, radiusOffset = 3 } } },
                    side   = { texture = "l_leg_side",   rotation = math.pi * 0.76, pivotOffsetX = -14, pivotOffsetY = -16, pivotOffX = -14, pivotOffY = -10, endHitboxes = { start = { localOffsetX = 8, worldOffsetY = -4, radiusOffset = 6 }, ["end"] = { localOffsetX = 6, radiusOffset = 5 } } },
                    smear  = { texture = "l_leg_smear" }
                }
            },
            {
                id = "inferior",
                length = 200,
                restAngle = math.pi * -0.34,
                minAngle = -1.45,
                maxAngle = 1.45,
                offsetX = offPreset.s2.ox + 10,
                offsetY = offPreset.s2.oy,
                localOffset = offPreset.localOffset,
                k = 152,
                damping = 10.2,
                baseWidth = 30,
                sideAScale = 1.75,
                sideBScale = 0,
                massK = 165,
                massDamping = 7.8,
                maxMassOffset = 18,
                textures = {
                    single = { texture = "l_foreleg_single", rotation = math.pi * -0.34, pivotOffsetX = 15, pivotOffsetY = -15, pivotOffX = 9,   pivotOffY = 15 },
                    front  = { texture = "l_foreleg_front",  rotation = math.pi * -0.01, pivotOffsetX = 18, pivotOffsetY = -22, pivotOffX = -1,  pivotOffY = -4, endHitboxes = { start = { radiusOffset = 0 }, ["end"] = { localOffsetY = 2, radiusOffset = 2 } } },
                    angled = { texture = "l_foreleg_angled", rotation = math.pi * -0.5,  pivotOffsetX = 26, pivotOffsetY = -9,  pivotOffX = -26, pivotOffY = 24, endHitboxes = { start = { localOffsetX = 4, radiusOffset = 3 }, ["end"] = { worldOffsetY = 4, radiusOffset = 4 } } },
                    side   = { texture = "l_foreleg_side",   rotation = math.pi * 0.08,  pivotOffsetX = 28, pivotOffsetY = -20, pivotOffX = -10, pivotOffY = -6, endHitboxes = { start = { localOffsetX = 6, radiusOffset = 4 }, ["end"] = { localOffsetX = 6, radiusOffset = 6 } } },
                    smear  = { texture = "l_foreleg_smear" }
                }
            }
        }
    })

    local otherLimb = Limb.new({
        id = "ext_der",
        label = "Pierna Derecha",
        zIndex = 12,
        anchorNodeId = "hip_r",
        anchorOffsetX = -75,
        anchorOffsetY = 40,
        followFactor = 1.0,
        multiTextureEnabled = true,
        shader = BodyMesh.getSoftDeformShader(),
        smearAngularThreshold = 2.6,
        smearLinearThreshold = 290,
        smearDuration = 0.16,
        segments = {
            {
                id = "superior",
                length = 180,
                restAngle = math.pi * -0.1,
                minAngle = -1.25,
                maxAngle = 1.25,
                offsetX = -offPreset.s1.ox + 25,
                offsetY = offPreset.s1.oy,
                pivotOffsetX = -offPreset.s1.pox,
                pivotOffsetY = offPreset.s1.poy,
                localOffset = offPreset.localOffset,
                k = 128,
                damping = 9.5,
                baseWidth = 42,
                sideAScale = 1.5,
                sideBScale = 3.1,
                massK = 140,
                massDamping = 7.0,
                maxMassOffset = 22,
                endHitboxes = {
                    start = { localOffsetX = 0, localOffsetY = 0, worldOffsetX = 30, worldOffsetY = 0, radiusOffset = 0 },
                    ["end"] = { localOffsetX = 0, localOffsetY = 4, worldOffsetX = -20, worldOffsetY = 30, radiusOffset = -10 }
                },
                textures = {
                    single = { texture = "r_leg_single", rotation = math.pi * -0.10, pivotOffsetX = 25, pivotOffsetY = -8,  pivotOffX = 0,  pivotOffY = 0,   endHitboxes = { start = { radiusOffset = 0 }, ["end"] = { radiusOffset = 0 } } },
                    front  = { texture = "r_leg_front",  rotation = math.pi * 0.45,  pivotOffsetX = 0,  pivotOffsetY = -29, pivotOffX = 21, pivotOffY = -25, endHitboxes = { start = { localOffsetX = -25, localOffsetY = 25, radiusOffset = -10 }, ["end"] = { worldOffsetY = -4, radiusOffset = 0 } } },
                    angled = { texture = "r_leg_angled", rotation = math.pi * -0.10, pivotOffsetX = 28, pivotOffsetY = -6,  pivotOffX = 8,  pivotOffY = 4,   endHitboxes = { start = { localOffsetY = 18, radiusOffset = 4 }, ["end"] = { localOffsetX = 4, radiusOffset = 3 } } },
                    side   = { texture = "r_leg_side",   rotation = math.pi * 0.24,  pivotOffsetX = 14, pivotOffsetY = -16, pivotOffX = 14, pivotOffY = -10, endHitboxes = { start = { localOffsetX = -8, worldOffsetY = -4, radiusOffset = 6 }, ["end"] = { localOffsetX = -6, radiusOffset = 5 } } },
                    smear  = { texture = "r_leg_smear" }
                }
            },
            {
                id = "inferior",
                length = 200,
                restAngle = math.pi * 1.34,
                minAngle = -1.45,
                maxAngle = 1.45,
                offsetX = -offPreset.s2.ox - 10,
                offsetY = offPreset.s2.oy,
                localOffset = offPreset.localOffset,
                k = 152,
                damping = 10.2,
                baseWidth = 30,
                sideAScale = 0,
                sideBScale = 1.75,
                massK = 165,
                massDamping = 7.8,
                maxMassOffset = 18,
                textures = {
                    single = { texture = "r_foreleg_single", rotation = math.pi * -1.34, pivotOffsetX = -20, pivotOffsetY = -15, pivotOffX = 0,  pivotOffY = 0 },
                    front  = { texture = "r_foreleg_front",  rotation = math.pi * 0.01,  pivotOffsetX = -18, pivotOffsetY = -22, pivotOffX = 1,  pivotOffY = -4, endHitboxes = { start = { radiusOffset = 0 }, ["end"] = { localOffsetY = 2, radiusOffset = 2 } } },
                    angled = { texture = "r_foreleg_angled", rotation = math.pi * 0.5,   pivotOffsetX = -26, pivotOffsetY = -9,  pivotOffX = 26, pivotOffY = 24, endHitboxes = { start = { localOffsetX = -4, radiusOffset = 3 }, ["end"] = { worldOffsetY = 4, radiusOffset = 4 } } },
                    side   = { texture = "r_foreleg_side",   rotation = math.pi * 0,     pivotOffsetX = -28, pivotOffsetY = -20, pivotOffX = 10, pivotOffY = -6, endHitboxes = { start = { localOffsetX = -6, radiusOffset = 4 }, ["end"] = { localOffsetX = -6, radiusOffset = 6 } } },
                    smear  = { texture = "r_foreleg_smear" }
                }
            }
        }
    })

    local leftArm = Limb.new({
        id = "arm_izq",
        label = "Brazo Izquierdo",
        zIndex = 12,
        anchorNodeId = "shoulder_r",
        anchorOffsetX = -32,
        anchorOffsetY = 15,
        followFactor = 1.0,
        multiTextureEnabled = true,
        shader = BodyMesh.getSoftDeformShader(),
        smearAngularThreshold = 2.6,
        smearLinearThreshold = 290,
        smearDuration = 0.16,
        segments = {
            {
                id = "superior",
                length = 110,
                restAngle = math.pi * 1.8,
                pivotOffsetX = -10,
                pivotOffsetY = -10,
                minAngle = -6.25,
                maxAngle = 6.25,
                k = 128,
                damping = 9.5,
                baseWidth = 42,
                sideAScale = 1.0,
                sideBScale = 1.0,
                massK = 140,
                massDamping = 7.0,
                maxMassOffset = 22,
                endHitboxes = { start = hbPreset.s1Start, ["end"] = hbPreset.s1End },
                textures = {
                    single = { texture = "l_arm_single" },
                    front  = { texture = "l_arm_front" },
                    angled = { texture = "l_arm_angled" },
                    side   = { texture = "l_arm_side" },
                    smear  = { texture = "l_arm_smear" }
                }
            },
            {
                id = "inferior",
                length = 120,
                restAngle = math.pi * 1.5,
                minAngle = -6.45,
                maxAngle = 6.45,
                k = 152,
                damping = 10.2,
                baseWidth = 30,
                sideAScale = 0.9,
                sideBScale = 0.9,
                massK = 165,
                massDamping = 7.8,
                maxMassOffset = 18,
                endHitboxes = { start = hbPreset.s2Start, ["end"] = hbPreset.s2End },
                textures = {
                    single = { texture = "l_forearm_single" },
                    front  = { texture = "l_forearm_front" },
                    angled = { texture = "l_forearm_angled" },
                    side   = { texture = "l_forearm_side" },
                    smear  = { texture = "l_forearm_smear" }
                }
            }
        }
    })

    local rightArm = Limb.new({
        id = "arm_der",
        label = "Brazo Derecho",
        zIndex = 12,
        anchorNodeId = "shoulder_l",
        anchorOffsetX = 32,
        anchorOffsetY = 15,
        followFactor = 1.0,
        multiTextureEnabled = true,
        shader = BodyMesh.getSoftDeformShader(),
        smearAngularThreshold = 2.6,
        smearLinearThreshold = 290,
        smearDuration = 0.16,
        segments = {
            {
                id = "superior",
                length = 110,
                restAngle = math.pi * -0.8,
                pivotOffsetX = 10,
                pivotOffsetY = -10,
                minAngle = -6.25,
                maxAngle = 6.25,
                k = 128,
                damping = 9.5,
                baseWidth = 42,
                sideAScale = 1.0,
                sideBScale = 1.0,
                massK = 140,
                massDamping = 7.0,
                maxMassOffset = 22,
                endHitboxes = {
                    start = mirrorHitboxCfg(hbPreset.s1Start),
                    ["end"] = mirrorHitboxCfg(hbPreset.s1End)
                },
                textures = {
                    single = { texture = "r_arm_single" },
                    front  = { texture = "r_arm_front" },
                    angled = { texture = "r_arm_angled" },
                    side   = { texture = "r_arm_side" },
                    smear  = { texture = "r_arm_smear" }
                }
            },
            {
                id = "inferior",
                length = 120,
                restAngle = math.pi * -1.5,
                minAngle = -6.45,
                maxAngle = 6.45,
                k = 152,
                damping = 10.2,
                baseWidth = 30,
                sideAScale = 0.9,
                sideBScale = 0.9,
                massK = 165,
                massDamping = 7.8,
                maxMassOffset = 18,
                endHitboxes = {
                    start = mirrorHitboxCfg(hbPreset.s2Start),
                    ["end"] = mirrorHitboxCfg(hbPreset.s2End)
                },
                textures = {
                    single = { texture = "r_forearm_single" },
                    front  = { texture = "r_forearm_front" },
                    angled = { texture = "r_forearm_angled" },
                    side   = { texture = "r_forearm_side" },
                    smear  = { texture = "r_forearm_smear" }
                }
            }
        }
    })

    self.bodyMesh = bm
    self.limb = limb
    self.otherLimb = otherLimb
    self.arm_izq = leftArm
    self.arm_der = rightArm
end

function SceneValeria:setupParts()
    local e = self.entity
    local ex, ey = e:getRestPosition()

    local penduloDer = PartObject.new({
        id = "pendulo_der",
        label = "Pecho Derecho",
        baseX = ex + 45,
        baseY = ey - 30,
        width = 90,
        height = 90,
        shape = "circle",
        spriteKey = "part_pendulo_der",
        zIndex = 13,
        color = { 0.24, 0.26, 0.42, 0.95 },
        borderColor = { 0.92, 0.70, 0.78, 0.90 },
        dragResponse = 0.42,
        softness = 0.45,
        spring = { k = 68, damping = 5.2, mass = 1.4, maxOffset = 110 }
    })
    penduloDer:attachToEntity(0.85, e)

    local penduloIzq = PartObject.new({
        id = "pendulo_izq",
        label = "Pecho Izquierdo",
        baseX = ex - 45,
        baseY = ey - 30,
        width = 90,
        height = 90,
        shape = "circle",
        spriteKey = "part_pendulo_izq",
        zIndex = 13,
        color = { 0.24, 0.26, 0.42, 0.95 },
        borderColor = { 0.92, 0.70, 0.78, 0.90 },
        dragResponse = 0.42,
        softness = 0.45,
        spring = { k = 68, damping = 5.2, mass = 1.4, maxOffset = 110 }
    })
    penduloIzq:attachToEntity(0.85, e)

    local capsulaBackOpts = {
        shape = "cavity_back",
        bgColor = { 0.22, 0.16, 0.24, 0.96 },
        borderColor = { 0.90, 0.62, 0.72, 0.92 },
        accentColor = { 0.96, 0.74, 0.80, 0.92 }
    }
    local capsulaFrontOpts = {
        shape = "cavity_front",
        bgColor = { 0.26, 0.18, 0.26, 0.90 },
        borderColor = { 0.96, 0.66, 0.76, 0.95 },
        accentColor = { 1.0, 0.78, 0.84, 0.95 }
    }
    local capsulaClosedOpts = {
        shape = "cavity_closed",
        bgColor = capsulaBackOpts.bgColor,
        borderColor = capsulaBackOpts.borderColor,
        accentColor = capsulaBackOpts.accentColor
    }

    Assets.preload({
        { key = "capsula_base",    width = 250, height = 174, opts = capsulaBackOpts },
        { key = "capsula_tapa",    width = 250, height = 174, opts = capsulaFrontOpts },
        { key = "capsula_cerrada", width = 100, height = 150, opts = capsulaClosedOpts }
    })

    local capsula = PartObject.new({
        id = "capsula_cavidad",
        label = "Zona Íntima",
        baseX = 640,
        baseY = 435,
        width = 100,
        height = 150,
        shape = "rounded",
        backSpriteKey = "capsula_base",
        backSpriteOpts = capsulaBackOpts,
        frontSpriteKey = "capsula_tapa",
        frontSpriteOpts = capsulaFrontOpts,
        closedSpriteKey = "capsula_cerrada",
        closedSpriteOpts = capsulaClosedOpts,
        zIndex = 13,
        color = { 0.22, 0.16, 0.24, 0.96 },
        borderColor = { 0.92, 0.64, 0.74, 0.95 },
        accentColor = { 0.98, 0.74, 0.82, 0.90 },
        dragResponse = 0.06,
        softness = 0.25,
        spring = { k = 320, damping = 28, mass = 1.6, maxOffset = 14 }
    })
    capsula:attachToEntity(0.0, e)

    capsula:addSubRegion({
        id = "exterior",
        label = "Borde Exterior",
        role = "border",
        shape = "ring",
        offsetX = 0,
        offsetY = 0,
        innerRx = 62,
        innerRy = 44,
        outerRx = 114,
        outerRy = 78,
        closedTextureEnabled = true,
        color = { 0.30, 0.20, 0.28, 0.60 },
        borderColor = { 0.94, 0.70, 0.80, 0.90 }
    })

    capsula:addSubRegion({
        id = "interior",
        label = "Interior",
        role = "cavity",
        shape = "ellipse",
        offsetX = 0,
        offsetY = 2,
        rx = 62,
        ry = 44,
        entryAxis = { x = 0, y = -1 },
        maxDepth = 0.28,
        wallHalfWidth = 16,
        exitMargin = 6,
        enterMargin = 26,
        minLockFingers = 1,
        maxLockFingers = 0, -- Bloqueado hasta ganar Confianza
        fingerEntryModes = {
            q = "alone",
            w = "within",
            e = "within",
            r = "within",
            t = "none"
        },
        blockLateralExit = true,
        constrainEntry = true,
        color = { 0.12, 0.08, 0.12, 0.96 },
        borderColor = { 0.96, 0.66, 0.78, 0.95 }
    })

    e:addPart(penduloDer)
    e:addPart(penduloIzq)
    e:addPart(capsula)

    self.parts = {
        penduloDer = penduloDer,
        penduloIzq = penduloIzq,
        capsula = capsula
    }
end

function SceneValeria:setupCloths()
    local scene = self

    local blusaOpts = {
        shape = "cloth_fabric",
        bgColor = { 0.56, 0.42, 0.48, 0.92 },
        borderColor = { 0.96, 0.80, 0.84, 0.95 },
        accentColor = { 1.0, 0.92, 0.94, 0.92 }
    }
    local camOpts = {
        shape = "cloth_fabric",
        bgColor = { 0.34, 0.42, 0.60, 0.92 },
        borderColor = { 0.76, 0.84, 0.98, 0.95 },
        accentColor = { 0.92, 0.95, 1.0, 0.92 }
    }
    local underwearOpts = {
        shape = "cloth_fabric",
        bgColor = { 0.58, 0.36, 0.54, 0.92 },
        borderColor = { 0.96, 0.76, 0.86, 0.96 },
        accentColor = { 1.0, 0.90, 0.94, 0.94 }
    }

    Assets.preload({
        { key = "cloth_blusa",     width = 166, height = 138, opts = blusaOpts },
        { key = "cloth_camiseta",  width = 320, height = 88,  opts = camOpts },
        { key = "cloth_underwear", width = 166, height = 138, opts = underwearOpts }
    })

    local function onClothTear(ev, garmentName)
        -- Solo penalizar/reaccionar si el jugador estaba agarrando la prenda (evita falsos rasgados por espasmos o poses)
        local targetCloth = scene.clothMap[ev.clothId]
        local playerPulling = (targetCloth and targetCloth:isGrabbed())
            or (scene.interactions.activeGrabClothId == ev.clothId)
        if not playerPulling then
            return
        end

        scene.tornCount = scene.tornCount + 1
        scene.roughMoments = scene.roughMoments + 2
        scene.entity:addMeter("tension", 16)
        scene.entity:setFace("sorpresa", 1.2, 5)
        scene.entity:impulse(35, -35)
        scene.stains:emitBurst({
            x = ev.x,
            y = ev.y,
            count = 5,
            speedMin = 70,
            speedMax = 150,
            color = { 0.96, 0.82, 0.86, 0.65 },
            landingOffsetMin = 35,
            landingOffsetMax = 100
        })
        if scene.tornCount == 1 then
            scene:speak("Val", "¡Eh, que me has roto " .. garmentName .. "! Madre mía qué prisas... aunque confieso que me ha dado un vuelco el corazón.", 4.4, THEME.warnColor, true)
        else
            scene:speak("Val", "Madre mía, eres un impaciente... me voy a quedar sin ropa sana hoy.", 3.6, THEME.warnColor, true)
        end
        scene.lastInteractionText = "Prenda rasgada: " .. ev.clothId
    end

    local function onUpperCleared(ev, garmentLabel)
        if not scene.flags["cleared_" .. ev.clothId] then
            scene.flags["cleared_" .. ev.clothId] = true
            scene.removedUpperCount = scene.removedUpperCount + 1
            scene.gentleMoments = scene.gentleMoments + 2
            scene.entity:addMeter("confianza", 14)
            scene.entity:addMeter("placer", 6)
            scene.entity:setFace("sorpresa", 1.0, 3)
            if scene.removedUpperCount == 1 then
                scene:speak("Val", "Qué cuidado tienes... hace un poquito de fresco sin " .. garmentLabel .. ", así que no quites las manos.", 4.2, THEME.valAccent, true)
            else
                scene:speak("Val", "Vale... ahora sí que me da un poco de vergüenza, pero me gusta cómo me miras.", 4.0, THEME.valAccent, true)
            end
        end
        scene.lastInteractionText = "Retirada con cuidado: " .. ev.clothId
    end

    local function onClothStretchGentle(ev)
        if not scene.flags.clothStretchComment then
            local targetCloth = scene.clothMap[ev.clothId]
            local playerPulling = (targetCloth and targetCloth:isGrabbed())
                or (scene.interactions.activeGrabClothId == ev.clothId)
            if playerPulling and (ev.strain or 1.0) >= 1.15 and scene.subtitles:getQueueLength() == 0 then
                scene.flags.clothStretchComment = true
                scene:speak("Val", Dialogues.micro.clothStretchGentle, 3.8, THEME.valSoft, false)
            end
        end
    end

    local blusa = Cloth.new({
        id = "blusa",
        shape = "blusa",
        x = 640,
        y = 300,
        zIndex = 15,
        airDrag = 2.0,
        surfaceFriction = 2.4,
        stopThreshold = 8.0,
        wetDarkenFactor = 0.46,
        wetnessGain = 0.55,
        dryRate = 0.02,
        grabRequireContracted = true,
        grabMinExtendedFingers = 1,
        grabMinContractedFingers = 5,
        spriteKey = "cloth_blusa",
        spriteOpts = blusaOpts,
        onStretch = onClothStretchGentle,
        onUnsnag = function(ev)
            scene.entity:setFace("sorpresa", 0.5, 2)
            scene.entity:addMeter("confianza", 4)
            scene.lastInteractionText = "Blusa deslizada (" .. ev.reason .. ")"
        end,
        onClearBody = function(ev)
            onUpperCleared(ev, "la blusa")
        end,
        onTear = function(ev)
            onClothTear(ev, "la blusa")
        end
    })

    local camiseta = Cloth.new({
        id = "camiseta",
        shape = "camiseta",
        x = 640,
        y = 310,
        zIndex = 14,
        airDrag = 5.5,
        surfaceFriction = 12.0,
        stopThreshold = 10.0,
        wetDarkenFactor = 0.54,
        wetnessGain = 0.68,
        dryRate = 0.014,
        grabRequireContracted = true,
        grabMinExtendedFingers = 1,
        grabMinContractedFingers = 5,
        spriteKey = "cloth_camiseta",
        spriteOpts = camOpts,
        onStretch = onClothStretchGentle,
        onUnsnag = function(ev)
            scene.entity:setFace("sorpresa", 0.5, 2)
            scene.entity:addMeter("confianza", 4)
            scene.lastInteractionText = "Camiseta deslizada (" .. ev.reason .. ")"
        end,
        onClearBody = function(ev)
            onUpperCleared(ev, "la camiseta")
        end,
        onTear = function(ev)
            onClothTear(ev, "la camiseta")
        end
    })

    local underwear = Cloth.new({
        id = "underwear",
        shape = "underwear",
        x = 640,
        y = 420,
        zIndex = 13,
        airDrag = 3.8,
        surfaceFriction = 9.5,
        stopThreshold = 9.0,
        wetDarkenFactor = 0.56,
        wetnessGain = 0.72,
        dryRate = 0.015,
        grabRequireContracted = true,
        grabMinExtendedFingers = 1,
        grabMinContractedFingers = 5,
        spriteKey = "cloth_underwear",
        spriteOpts = underwearOpts,
        onStretch = onClothStretchGentle,
        onUnsnag = function(ev)
            scene.entity:setFace("sorpresa", 0.6, 2)
            scene.entity:addMeter("confianza", 5)
            scene.lastInteractionText = "Ropa interior apartada (" .. ev.reason .. ")"
        end,
        onTear = function(ev)
            onClothTear(ev, "las bragas")
        end
    })

    self.cloths = { camiseta, underwear, blusa }
    self.clothMap = {
        blusa = blusa,
        camiseta = camiseta,
        underwear = underwear
    }

    if not self.startClothed then
        for _, c in ipairs(self.cloths) do
            c.visible = false
        end
        self.removedUpperCount = 2
        self.underwearCleared = true
        self.entity:setMeter("confianza", 24)
    end
end

-- ============================================================================
-- 3. FÍSICA DINÁMICA POR FASE, DESEOS TÁCTILES Y EVALUACIÓN DE RITMO
-- ============================================================================

function SceneValeria:applyPhasePhysics(phaseName, instant)
    local cfg = PHASE_CONFIG[phaseName]
    if not cfg then
        return
    end

    self.entity.breathAmpY = cfg.breathAmpY
    self.entity.breathSpeed = cfg.breathSpeed

    local trCfg = instant
        and { duration = 0, easing = "smoothstep", useSmear = false }
        or  { duration = 0.36, easing = "smoothstep", useSmear = true }

    if self.limb and self.otherLimb then
        Limb.setSegmentPoseVariant(self.limb, 1, cfg.pose, trCfg)
        Limb.setSegmentPoseVariant(self.limb, 2, cfg.pose, trCfg)
        Limb.setSegmentPoseVariant(self.otherLimb, 1, cfg.pose, trCfg)
        Limb.setSegmentPoseVariant(self.otherLimb, 2, cfg.pose, trCfg)
    end

    if self.parts and self.parts.capsula then
        local cav = cfg.cavity
        self.parts.capsula:setCavityLimits("interior", {
            maxLockFingers = cav.maxLockFingers,
            maxDepth = cav.maxDepth,
            wallHalfWidth = cav.wallHalfWidth
        })
        self.parts.capsula:setSoftness(cav.softness)
        self.parts.capsula:setSoftness(cav.softness, "exterior")
        self.parts.capsula:setSoftness(cav.softness, "interior")
        self.parts.capsula:setBorderClosedTextureEnabled(cav.closed, "exterior")
    end
end

function SceneValeria:isChestCovered()
    if not self.startClothed then
        return false
    end
    local px, py = self.parts.penduloIzq:getWorldPosition()
    local qx, qy = self.parts.penduloDer:getWorldPosition()
    for _, id in ipairs({ "blusa", "camiseta" }) do
        local c = self.clothMap[id]
        if c and c.visible and (c:hitTest(px, py, 8) or c:hitTest(qx, qy, 8)) then
            return true
        end
    end
    return false
end

function SceneValeria:isCavityCovered()
    local u = self.clothMap.underwear
    if not u or not u.visible then
        return false
    end
    local cx, cy = self.parts.capsula:getWorldPosition()
    return u:hitTest(cx, cy, 10) == true
end

function SceneValeria:getPhaseConfig()
    local st = self.entity:getState()
    return PHASE_CONFIG[st] or PHASE_CONFIG.curiosidad
end

function SceneValeria:resolveToneColor(tone)
    if tone == "narrator" then return THEME.narrator end
    if tone == "player" then return THEME.player end
    if tone == "valSoft" then return THEME.valSoft end
    if tone == "valHot" then return THEME.valHot end
    if tone == "sweet" then return THEME.sweetColor end
    if tone == "warn" then return THEME.warnColor end
    return THEME.valAccent
end

function SceneValeria:speak(speaker, text, duration, accentColor, forceNow)
    if forceNow then
        self.subtitles:sayNow(speaker, text, duration or 3.8, { accentColor = accentColor or THEME.valAccent })
        self.dialogueCooldown = 2.4
        return true
    end
    if self.dialogueCooldown > 0 or self.subtitles:getQueueLength() > 0 then
        return false
    end
    self.subtitles:push(speaker, text, duration or 3.6, { accentColor = accentColor or THEME.valAccent })
    self.dialogueCooldown = (duration or 3.6) + 0.6
    return true
end

function SceneValeria:playThread(lines, forceNow)
    if not lines or #lines == 0 then
        return false
    end
    if (not forceNow) and (self.dialogueCooldown > 0 or self.subtitles:getQueueLength() > 0) then
        return false
    end

    local totalDur = 0
    for i, item in ipairs(lines) do
        local dur = item.duration or 4.2
        local col = self:resolveToneColor(item.tone)
        if i == 1 and forceNow then
            self.subtitles:sayNow(item.speaker or "Val", item.text, dur, { accentColor = col })
        else
            self.subtitles:push(item.speaker or "Val", item.text, dur, { accentColor = col })
        end
        totalDur = totalDur + dur
    end
    self.dialogueCooldown = totalDur + 1.0
    return true
end

function SceneValeria:nextFromDeck(deckKey, list)
    if not list or #list == 0 then
        return ""
    end
    local idx = (self.deckIndices[deckKey] or 0) + 1
    if idx > #list then
        idx = 1
    end
    self.deckIndices[deckKey] = idx
    return list[idx]
end

function SceneValeria:advanceLifeChat()
    if self.lifeChatIdx >= #Dialogues.lifeChats then
        return false
    end
    local nextIdx = self.lifeChatIdx + 1
    if self:playThread(Dialogues.lifeChats[nextIdx], false) then
        self.lifeChatIdx = nextIdx
        self.storyBeatsHeard = self.storyBeatsHeard + 1
        self.entity:addMeter("confianza", 4.0)
        self.lastInteractionText = string.format("Charla primera cita (%d/%d)", self.lifeChatIdx, #Dialogues.lifeChats)
        return true
    end
    return false
end

function SceneValeria:advanceBookTrivia()
    if self.bookTriviaIdx >= #Dialogues.bookTriviaCold then
        return false
    end
    local nextIdx = self.bookTriviaIdx + 1
    if self:playThread(Dialogues.bookTriviaCold[nextIdx], false) then
        self.bookTriviaIdx = nextIdx
        self.storyBeatsHeard = self.storyBeatsHeard + 1
        self.entity:addMeter("confianza", 3.5)
        self.lastInteractionText = string.format("Curiosidad literaria (%d/%d)", self.bookTriviaIdx, #Dialogues.bookTriviaCold)
        return true
    end
    return false
end

function SceneValeria:getWarmthLabel()
    local st = self.entity:getState()
    local conf = self.entity:getMeter("confianza")
    if st == "curiosidad" then
        if conf < 26 then
            return "Fría · Charlando", THEME.valSoft
        end
        return "Templada · Curiosa", THEME.valAccent
    elseif st == "confianza" then
        return "Cálida · Receptiva", THEME.valAccent
    elseif st == "ritmo" then
        return "Encendida · Sin filtro", THEME.valHot
    elseif st == "umbral" then
        return "Al límite", THEME.goldColor
    elseif st == "pico" then
        return "Clímax", THEME.sweetColor
    else
        return "Acalorada · En calma", THEME.valSoft
    end
end

function SceneValeria:evaluateRhythm(speed, dt)
    local cfg = self:getPhaseConfig()
    self.currentSpeed = speed or 0

    if speed < 18 then
        self.speedQuality = "idle"
        return 0.45
    elseif speed < cfg.idealMinSpeed then
        self.speedQuality = "slow"
        self.entity:addMeter("sincronia", 4 * dt)
        self.entity:addMeter("tension", -4 * dt)
        return 0.72
    elseif speed <= cfg.idealMaxSpeed then
        self.speedQuality = "sweet"
        self.entity:addMeter("sincronia", 24 * dt)
        self.entity:addMeter("tension", -6 * dt)
        self.gentleMoments = self.gentleMoments + dt
        return 1.28
    elseif speed <= cfg.hardMaxSpeed then
        self.speedQuality = "fast"
        self.entity:addMeter("sincronia", -8 * dt)
        self.entity:addMeter("tension", 12 * dt)
        return 0.75
    else
        self.speedQuality = "rough"
        self.entity:addMeter("sincronia", -26 * dt)
        self.entity:addMeter("tension", 34 * dt)
        self.roughMoments = self.roughMoments + dt * 2.0
        if self.tensionWarnCooldown <= 0 then
            self.tensionWarnCooldown = 4.2
            self.entity:setFace("sorpresa", 0.9, 4)
            local st = self.entity:getState()
            if st == "curiosidad" or st == "confianza" then
                self:speak("Val", "Eh, despacio... no corras tanto, que quiero sentirlo bien.", 3.2, THEME.warnColor, true)
            else
                self:speak("Val", "¡Para un segundo, demasiado brusco! Baja un poco el ritmo...", 3.0, THEME.warnColor, true)
            end
        end
        return 0.25
    end
end

-- Calcula eficiencia según fatiga de la zona actual (premia combinar pecho + exterior + interior)
function SceneValeria:registerZoneTouch(zoneId, dt)
    local f = self.zoneFatigue[zoneId] or 0
    local varietyBonus = 1.0

    if self.lastZoneId and self.lastZoneId ~= zoneId then
        varietyBonus = 1.18
    end

    self.zoneFatigue[zoneId] = clamp(f + 13.5 * dt, 0, 100)
    self.zoneRecentTouch[zoneId] = self.elapsedTime
    self.lastZoneId = zoneId

    -- Si abusas de la misma zona (>65% fatiga), la eficiencia cae hasta 0.42
    local freshness = 1.0 - clamp((f - 25) / 75, 0, 1) * 0.58
    return freshness * varietyBonus
end

function SceneValeria:getRecentZoneVariety()
    local count = 0
    for _, t in pairs(self.zoneRecentTouch) do
        if (self.elapsedTime - t) <= 14.0 then
            count = count + 1
        end
    end
    return count
end

function SceneValeria:addPleasureCapped(amount)
    local cfg = self:getPhaseConfig()
    local tension = self.entity:getMeter("tension")
    local sync = self.entity:getMeter("sincronia")

    -- La tensión alta bloquea parcialmente el placer; la sincronía alta lo amplifica
    local tensionMult = (tension >= 65) and 0.30 or (1.0 - (tension / 160))
    local syncMult = 0.72 + (sync / 100) * 0.56
    local delta = amount * tensionMult * syncMult

    local current = self.entity:getMeter("placer")
    local cap = cfg.pleasureCap or 100

    if current + delta > cap then
        -- Permitir que roce el techo de fase sin pasarlo hasta cumplir el hito de transición
        if current < cap then
            self.entity:setMeter("placer", cap)
        end
    else
        self.entity:addMeter("placer", delta)
    end
end

-- ============================================================================
-- 4. SISTEMA DE DESEOS TÁCTILES (OBLIGA A VERSATILIDAD Y PRECISIÓN)
-- ============================================================================

function SceneValeria:selectNextDesire(phaseName)
    self.desireProgress = 0
    if phaseName == "curiosidad" then
        self.activeDesire = {
            id = "pecho_suave",
            title = "Alterna caricias suaves en ambos pechos",
            hint = "Mano abierta (3+ dedos) y ritmo lento",
            rewardConfianza = 14,
            rewardPlacer = 10,
            doneLine = "Mmm... eso me calma un montón los nervios. Tienes buen tacto."
        }
    elseif phaseName == "confianza" then
        if self.desireCompletedCount % 2 == 0 then
            self.activeDesire = {
                id = "borde_calido",
                title = "Roza el borde exterior en su punto dulce",
                hint = "Aparta la ropa interior (puño) y frota el borde despacio",
                rewardConfianza = 12,
                rewardPlacer = 11,
                doneLine = "Ah... sí, justo por fuera así da un cosquilleo increíble..."
            }
        else
            self.activeDesire = {
                id = "un_dedo_suave",
                title = "Desliza 1 dedo despacio en el interior",
                hint = "Deja solo 1 dedo extendido y entra desde abajo sin brusquedad",
                rewardConfianza = 15,
                rewardPlacer = 12,
                doneLine = "Uf... sí... qué caliente se nota cuando entras tan despacio..."
            }
        end
    elseif phaseName == "ritmo" then
        if self.desireCompletedCount % 2 == 0 then
            self.activeDesire = {
                id = "dos_dedos_ritmo",
                title = "Ritmo vertical constante con 2 dedos (W+E)",
                hint = "Deja 2 dedos extendidos, profundidad media-alta, sin chocar",
                rewardConfianza = 12,
                rewardPlacer = 13,
                doneLine = "¡Mmm...! Joder, con dos dedos a ese ritmo me dejas sin aire..."
            }
        else
            self.activeDesire = {
                id = "alternar_zonas",
                title = "Combina pecho, borde e interior sin perder sincronía",
                hint = "Alterna al menos 3 zonas para evitar habituación",
                rewardConfianza = 10,
                rewardPlacer = 14,
                doneLine = "No sé ni dónde mirarte... cuando me tocas arriba y abajo a la vez me vuelvo loca..."
            }
        end
    elseif phaseName == "umbral" then
        self.activeDesire = {
            id = "sostener_umbral",
            title = "Mantén el ritmo profundo y limpio hasta el pico",
            hint = "Sincronía >= 60%, Tensión < 55%, sin brusquedad",
            rewardConfianza = 8,
            rewardPlacer = 8,
            doneLine = "¡Ya casi... no cambies nada!"
        }
    else
        self.activeDesire = nil
    end
end

function SceneValeria:advanceDesire(desireId, amount)
    if not self.activeDesire or self.activeDesire.id ~= desireId then
        return
    end
    self.desireProgress = clamp(self.desireProgress + amount, 0, 100)
    if self.desireProgress >= 100 then
        local finished = self.activeDesire
        self.desireCompletedCount = self.desireCompletedCount + 1
        self.entity:addMeter("confianza", finished.rewardConfianza or 10)
        self:addPleasureCapped(finished.rewardPlacer or 10)
        self.entity:setFace("alivio", 1.1, 4)
        self:speak("Val", finished.doneLine, 3.8, THEME.valAccent, true)
        self.desireSwapCooldown = 1.6
        self.activeDesire = nil
        self.desireProgress = 0
    end
end

-- ============================================================================
-- 5. REGLAS DE INTERACCIÓN TÁCTIL (PECHO, EXTERIOR E INTERIOR)
-- ============================================================================

function SceneValeria:setupInteractions()
    local inter = self.interactions
    local scene = self

    local function handleChestTouch(ev, sideId)
        local st = scene.entity:getState()
        local speedMult = scene:evaluateRhythm(ev.speed, ev.dt)
        local zoneMult = scene:registerZoneTouch(sideId, ev.dt)
        local covered = scene:isChestCovered()
        local coverMult = covered and 0.62 or 1.0
        local openHandBonus = (ev.fingerCount >= 3) and 1.25 or 0.90

        ev.part:impulse(ev.vx * 0.045, ev.vy * 0.045)

        if not scene.flags.firstTouch then
            scene.flags.firstTouch = true
            scene:speak("Val", Dialogues.micro.firstTouch, 4.0, THEME.valAccent, false)
        end

        -- Detectar si lleva un buen rato en un pecho y cambia al otro
        if scene.sameChestSideId == sideId then
            scene.sameChestSideTime = scene.sameChestSideTime + ev.dt
        else
            if scene.sameChestSideId and scene.sameChestSideTime >= 4.0 and not scene.flags.chestSwitchComment then
                scene.flags.chestSwitchComment = true
                scene:speak("Val", Dialogues.micro.chestSwitchSide, 3.6, THEME.valAccent, false)
            end
            scene.sameChestSideId = sideId
            scene.sameChestSideTime = 0
        end

        if st == "epilogo" then
            scene.entity:addMeter("confianza", 4 * ev.dt)
            scene.entity:addMeter("tension", -12 * ev.dt)
            if scene.afterglowCalmTime > 5.0 and speedMult >= 0.72 then
                scene.entity:addMeter("placer", 12 * ev.dt)
            end
            scene.lastInteractionText = "Caricia suave en el pecho (afterglow)"
            return
        end

        -- En Acto I (aún fría), el ritmo es más pausado para disfrutar la charla de primera cita
        local confRate = (st == "curiosidad") and 8.5 or 11.5
        local pleasureRate = (st == "curiosidad") and 6.5 or 10.5
        scene.entity:addMeter("confianza", confRate * ev.dt * speedMult * openHandBonus * coverMult)
        scene:addPleasureCapped(pleasureRate * ev.dt * speedMult * zoneMult * openHandBonus * coverMult)

        if scene.activeDesire and scene.activeDesire.id == "pecho_suave" then
            if ev.fingerCount >= 3 and (scene.speedQuality == "sweet" or scene.speedQuality == "slow") then
                local altBoost = (scene.chestAltLast and scene.chestAltLast ~= sideId) and 1.65 or 1.0
                scene.chestAltLast = sideId
                scene:advanceDesire("pecho_suave", 20 * ev.dt * altBoost)
            end
        elseif scene.activeDesire and scene.activeDesire.id == "alternar_zonas" then
            if scene:getRecentZoneVariety() >= 3 and scene.speedQuality == "sweet" then
                scene:advanceDesire("alternar_zonas", 30 * ev.dt)
            end
        end

        -- Hilo de conversación de vida mientras está fría o entrando en calor
        if (st == "curiosidad" or (st == "confianza" and scene.lifeChatIdx < 4))
            and (scene.speedQuality == "sweet" or scene.speedQuality == "slow") then
            scene.chestChatTimer = scene.chestChatTimer + ev.dt
            if scene.chestChatTimer >= 3.0 then
                if scene:advanceLifeChat() then
                    scene.chestChatTimer = 0
                end
            end
        end

        if covered and not scene.flags.commentedOverCloth and scene.storyBeatsHeard >= 1 then
            scene.flags.commentedOverCloth = true
            scene:speak("Val", Dialogues.micro.chestOverCloth, 4.4, THEME.valSoft, false)
        end

        scene.lastInteractionText = string.format("Caricia pecho (%s) | ritmo=%s", sideId, scene.speedQuality)
    end

    -- 1 y 2. Caricias en pecho izquierdo y derecho
    inter:register({
        id = "pecho_izq_move",
        partId = "pendulo_izq",
        action = "move",
        minFingers = 1,
        cooldown = 0.05,
        priority = 4,
        callback = function(ev) handleChestTouch(ev, "chest_l") end
    })
    inter:register({
        id = "pecho_der_move",
        partId = "pendulo_der",
        action = "move",
        minFingers = 1,
        cooldown = 0.05,
        priority = 4,
        callback = function(ev) handleChestTouch(ev, "chest_r") end
    })

    -- 3. Frotar borde exterior de la zona íntima
    inter:register({
        id = "exterior_rub",
        partId = "capsula_cavidad",
        subRegionId = "exterior",
        action = "rub_outside",
        minFingers = 1,
        requiredFingers = "any",
        direction = "any",
        cooldown = 0.07,
        priority = 6,
        callback = function(ev)
            local st = scene.entity:getState()
            local conf = scene.entity:getMeter("confianza")
            local isStillCold = (st == "curiosidad") or (st == "confianza" and conf < 52)

            if not scene.flags.firstTouch then
                scene.flags.firstTouch = true
                scene:speak("Val", Dialogues.micro.firstTouch, 4.0, THEME.valAccent, false)
            end

            if scene:isCavityCovered() then
                if isStillCold and (ev.speed <= 190) then
                    -- Incluso con la ropa interior puesta en frío, comenta curiosidades de libros si la sobas despacio
                    scene.exteriorBookTimer = scene.exteriorBookTimer + ev.dt
                    if scene.exteriorBookTimer >= 2.6 then
                        if scene:advanceBookTrivia() then
                            scene.exteriorBookTimer = 0
                        end
                    end
                elseif scene.clothHintCooldown <= 0 then
                    scene.clothHintCooldown = 4.6
                    scene:speak("Val", "Mmm... con la tela de por medio apenas me dejas sentirte bien. Cierra los 5 dedos para apartarla un poco.", 4.2, THEME.valSoft, false)
                end
                scene.entity:addMeter("confianza", 4.5 * ev.dt)
                scene:addPleasureCapped(3.5 * ev.dt)
                return
            end

            local speedMult = scene:evaluateRhythm(ev.speed, ev.dt)
            local zoneMult = scene:registerZoneTouch("exterior", ev.dt)

            ev.part:impulse(ev.dirX * 28 * ev.resistance, ev.dirY * 28 * ev.resistance)
            scene.entity:addMeter("confianza", (isStillCold and 7.5 or 9.5) * ev.dt * speedMult)
            scene:addPleasureCapped((isStillCold and 9.5 or 15.5) * ev.dt * speedMult * zoneMult)

            if scene.speedQuality == "sweet" then
                scene.entity:setFace(isStillCold and "calma" or "esfuerzo", 0.5, 2)
                local dirSign = (ev.dirY <= 0) and -1 or 1
                scene.limb:swingBurst(dirSign * (isStillCold and 0.5 or 0.9), -dirSign * (isStillCold and 0.6 or 1.1))
                scene.otherLimb:swingBurst(-dirSign * (isStillCold and 0.5 or 0.9), dirSign * (isStillCold and 0.6 or 1.1))
            end

            if scene.activeDesire and scene.activeDesire.id == "borde_calido" then
                if scene.speedQuality == "sweet" then
                    scene:advanceDesire("borde_calido", 32 * ev.dt)
                end
            elseif scene.activeDesire and scene.activeDesire.id == "alternar_zonas" then
                if scene:getRecentZoneVariety() >= 3 and scene.speedQuality == "sweet" then
                    scene:advanceDesire("alternar_zonas", 32 * ev.dt)
                end
            end

            -- Mientras está fría o templada: cuenta curiosidades de libros que ha leído
            if isStillCold and (scene.speedQuality == "sweet" or scene.speedQuality == "slow") then
                scene.exteriorBookTimer = scene.exteriorBookTimer + ev.dt
                if scene.exteriorBookTimer >= 2.6 then
                    if scene:advanceBookTrivia() then
                        scene.exteriorBookTimer = 0
                    end
                end
            elseif (not isStillCold) and math.random() < 0.05 then
                local line = scene:nextFromDeck("exteriorWarm", Dialogues.exteriorWarm)
                scene:speak("Val", line, 3.6, THEME.valAccent, false)
            end

            scene.lastInteractionText = string.format("Exterior (%s) | ritmo=%s | var=%d",
                isStillCold and "en frío" or "cálida", scene.speedQuality, scene:getRecentZoneVariety())
        end
    })

    -- 4. Intento de entrar cuando aún está fría/cerrada (en Acto 1: Curiosidad)
    inter:register({
        id = "interior_bloqueado_hint",
        partId = "capsula_cavidad",
        subRegionId = "interior",
        action = "press",
        minFingers = 1,
        cooldown = 2.0,
        priority = 3,
        callback = function(ev)
            local st = scene.entity:getState()
            if st == "curiosidad" and not scene:isCavityCovered() then
                scene.entity:addMeter("tension", 7)
                scene.entity:setFace("sorpresa", 0.9, 3)
                scene.coldGuardIdx = (scene.coldGuardIdx % #Dialogues.coldBelowGuard) + 1
                scene:speak("Val", Dialogues.coldBelowGuard[scene.coldGuardIdx], 4.2, THEME.valSoft, true)
                scene.lastInteractionText = "Aún está fría: charla y caricias lentas primero"
            elseif st == "confianza" and ev.fingerCount >= 2 and not scene:isCavityCovered() then
                scene.entity:addMeter("tension", 6)
                scene:speak("Val", "Oye, despacio... empieza con un solo dedo primero, ¿sí? Contrae los demás.", 3.8, THEME.valSoft, true)
                scene.lastInteractionText = "En Confianza prefiere empezar con 1 dedo"
            end
        end
    })

    -- 5. Inserción real en el interior (1 dedo en Confianza; 1-2 dedos en Ritmo/Umbral)
    inter:register({
        id = "interior_insert",
        partId = "capsula_cavidad",
        subRegionId = "interior",
        action = "insert",
        minFingers = 1,
        maxFingers = 2,
        requiredFingers = "any",
        cooldown = 0.35,
        priority = 10,
        callback = function(ev)
            local st = scene.entity:getState()
            scene.entity:impulse(0, 68 * ev.resistance)
            scene.entity:impulseFace(0, 52 * ev.resistance)
            scene.entity:setFace("sorpresa", 0.95, 3)
            scene.limb:impulse(1, -1.8 * ev.resistance, 0, 85)
            scene.otherLimb:impulse(1, 1.8 * ev.resistance, 0, 85)

            scene.stains:emitBurst({
                x = ev.x,
                y = ev.y,
                count = 6,
                speedMin = 75,
                speedMax = 175,
                spread = math.pi * 0.6,
                color = { 0.98, 0.96, 0.98, 0.55 },
                landingOffsetMin = 35,
                landingOffsetMax = 115
            })

            if not scene.flags.firstInsert then
                scene.flags.firstInsert = true
                scene.entity:addMeter("confianza", 8)
                scene:speak("Val", "Ah... joder, qué sensación tan distinta a todo lo que había imaginado... muévete despacito ahí dentro.", 4.4, THEME.valAccent, true)
            elseif ev.fingerCount == 2 and not scene.flags.firstTwoFingers and (st == "ritmo" or st == "umbral") then
                scene.flags.firstTwoFingers = true
                scene.entity:addMeter("confianza", 6)
                scene:speak("Val", "Mmm... sí, con dos dedos te noto muchísimo más... llévame con ritmo constante.", 4.0, THEME.valHot, true)
            end

            scene.lastInteractionText = string.format("Inserción (%d dedo/s) prof=%.2f", ev.fingerCount, ev.depth)
        end
    })

    -- 6. Frotamiento preciso interior con 2 dedos (W+E) en eje vertical (máxima ganancia en Ritmo y Umbral)
    inter:register({
        id = "interior_rub_dos_dedos",
        partId = "capsula_cavidad",
        subRegionId = "interior",
        action = "rub_inside",
        requiredFingers = { "w", "e" },
        strictFingers = true,
        direction = { "up", "down" },
        cooldown = 0.06,
        priority = 14,
        callback = function(ev)
            local st = scene.entity:getState()
            local speedMult = scene:evaluateRhythm(ev.speed, ev.dt)
            local zoneMult = scene:registerZoneTouch("interior", ev.dt)
            local depthBonus = (ev.depth >= 0.45) and 1.25 or 0.90

            scene.entity:addMeter("confianza", 6 * ev.dt * speedMult)
            scene:addPleasureCapped(24 * ev.dt * speedMult * zoneMult * depthBonus)
            scene.entity:impulse(ev.dirX * 110 * ev.resistance, ev.dirY * 145 * ev.resistance)
            scene.entity:impulseFace(ev.dirX * 65 * ev.resistance, ev.dirY * 90 * ev.resistance)
            scene.entity:setFace((st == "umbral") and "extasis" or "esfuerzo", 0.75, 4)

            if scene.speedQuality == "sweet" and ev.depth >= 0.45 then
                scene.deepPrecisionTime = scene.deepPrecisionTime + ev.dt
                if scene.activeDesire and scene.activeDesire.id == "dos_dedos_ritmo" then
                    scene:advanceDesire("dos_dedos_ritmo", 34 * ev.dt)
                elseif scene.activeDesire and scene.activeDesire.id == "alternar_zonas" then
                    if scene:getRecentZoneVariety() >= 3 then
                        scene:advanceDesire("alternar_zonas", 34 * ev.dt)
                    end
                end
            end

            if math.random() < 0.38 then
                scene.stains:emitBurst({
                    x = ev.x,
                    y = ev.y,
                    count = 4,
                    speedMin = 95,
                    speedMax = 215,
                    color = { 0.98, 0.96, 0.99, 0.56 },
                    landingOffsetMin = 35,
                    landingOffsetMax = 125
                })
                local dirSign = (ev.dirY <= 0) and -1 or 1
                scene.limb:swingBurst(dirSign * 3.8, -dirSign * 4.2)
                scene.otherLimb:swingBurst(-dirSign * 3.8, dirSign * 4.2)
                scene.arm_izq:swingBurst(-dirSign * 2.4, dirSign * 2.6)
                scene.arm_der:swingBurst(dirSign * 2.4, -dirSign * 2.6)
            end

            if st == "umbral" and scene.speedQuality == "sweet" and math.random() < 0.06 then
                scene:speak("Val", scene:nextFromDeck("interiorUmbral", Dialogues.interiorUmbral), 3.2, THEME.valHot, false)
            elseif st == "ritmo" and scene.speedQuality == "sweet" and math.random() < 0.05 then
                scene:speak("Val", scene:nextFromDeck("interiorRitmo", Dialogues.interiorRitmo), 3.5, THEME.valHot, false)
            end

            scene.lastInteractionText = string.format("Interior preciso [W+E] prof=%.2f ritmo=%s", ev.depth, scene.speedQuality)
        end
    })

    -- 7. Frotamiento interior general (1 dedo en Confianza o cualquier combinación válida)
    inter:register({
        id = "interior_rub_general",
        partId = "capsula_cavidad",
        subRegionId = "interior",
        action = "rub_inside",
        minFingers = 1,
        maxFingers = 2,
        requiredFingers = "any",
        direction = "any",
        cooldown = 0.07,
        priority = 6,
        callback = function(ev)
            local st = scene.entity:getState()
            local speedMult = scene:evaluateRhythm(ev.speed, ev.dt)
            local zoneMult = scene:registerZoneTouch("interior", ev.dt)

            scene.entity:addMeter("confianza", 8 * ev.dt * speedMult)
            scene:addPleasureCapped(16 * ev.dt * speedMult * zoneMult)
            scene.entity:impulse(ev.dirX * 52 * ev.resistance, ev.dirY * 62 * ev.resistance)
            scene.entity:setFace("esfuerzo", 0.55, 2)

            if scene.activeDesire and scene.activeDesire.id == "un_dedo_suave" then
                if ev.fingerCount == 1 and scene.speedQuality == "sweet" and ev.depth >= 0.25 then
                    scene:advanceDesire("un_dedo_suave", 34 * ev.dt)
                end
            elseif scene.activeDesire and scene.activeDesire.id == "alternar_zonas" then
                if scene:getRecentZoneVariety() >= 3 and scene.speedQuality == "sweet" then
                    scene:advanceDesire("alternar_zonas", 26 * ev.dt)
                end
            end

            if st == "confianza" and math.random() < 0.05 then
                scene:speak("Val", scene:nextFromDeck("interiorConfianza", Dialogues.interiorConfianza), 3.6, THEME.valAccent, false)
            elseif st == "ritmo" and math.random() < 0.04 then
                scene:speak("Val", scene:nextFromDeck("interiorRitmo", Dialogues.interiorRitmo), 3.5, THEME.valHot, false)
            end

            scene.lastInteractionText = string.format("Interior (%d dedo/s) prof=%.2f ritmo=%s", ev.fingerCount, ev.depth, scene.speedQuality)
        end
    })
end

-- ============================================================================
-- 6. NARRATIVA INICIAL Y FINALES REJUGABLES (ESPAÑOL DE ESPAÑA)
-- ============================================================================

function SceneValeria:setupOpeningNarrative()
    if self.startClothed then
        self:playThread(Dialogues.openingClothed, true)
    else
        self:playThread(Dialogues.openingUnclothed, true)
    end
end

function SceneValeria:resolveEndingNarrative()
    local cycles = self.entity:getVar("ciclosPico", 1)
    local route = "romantica"

    if cycles >= 2 then
        route = "capitulo_extra"
    elseif self.tornCount > 0 or self.roughMoments > self.gentleMoments * 0.45 then
        route = "apasionada"
    else
        route = "romantica"
    end

    self.entity:setVar("ruta", route)
    self.endingUnlocked = route

    if route == "romantica" then
        self.subtitles:sayNow("Val", "Uff... dame un segundo para recuperar el aire. Ha sido mil veces mejor que cualquier novela que haya leído.", 5.2, {
            accentColor = THEME.valAccent
        })
        self.subtitles:push("Val", "Me has cuidado un montón... quédate aquí acariciándome un rato. Y si te apetece un segundo capítulo, no te voy a decir que no.", 5.4, {
            accentColor = THEME.valSoft
        })
    elseif route == "apasionada" then
        self.subtitles:sayNow("Val", "Madre mía... me has hecho saltarme tres capítulos de golpe, pero joder, cómo me ha gustado.", 5.0, {
            accentColor = THEME.valHot
        })
        self.subtitles:push("Val", "No sabía que me iba tanto ese punto tuyo tan impaciente... ven, respira conmigo un momento antes de la revancha.", 5.2, {
            accentColor = THEME.valAccent
        })
    else
        self.subtitles:sayNow("Val", "Dos veces en nuestra primera cita... oficialmente acabas de arruinar todos mis estándares literarios.", 5.2, {
            accentColor = THEME.sweetColor
        })
        self.subtitles:push("Val", "Ya no me quedan fuerzas ni para hacerme la interesante. Quédate a dormir hoy, ¿vale?", 5.2, {
            accentColor = THEME.valAccent
        })
    end
end

-- ============================================================================
-- 7. CONTROLES, REINICIO Y BUCLE DE ACTUALIZACIÓN
-- ============================================================================

function SceneValeria:resetScene(withClothes)
    if withClothes ~= nil then
        self.startClothed = withClothes
    end

    self.stains:clear()
    self.wetness:clearAll(self:getWetnessTargets())
    self.subtitles:clear()

    self.elapsedTime = 0
    self.dialogueCooldown = 0
    self.tensionWarnCooldown = 0
    self.clothHintCooldown = 0
    self.peakHoldTime = 0
    self.afterglowCalmTime = 0
    self.picoWavesRemaining = 0
    self.picoWaveTimer = 0
    self.desireProgress = 0
    self.desireCompletedCount = 0
    self.desireSwapCooldown = 0
    self.chestAltLast = nil
    self.flags = {}
    self.tornCount = 0
    self.removedUpperCount = 0
    self.underwearCleared = not self.startClothed
    self.roughMoments = 0
    self.gentleMoments = 0
    self.deepPrecisionTime = 0
    self.endingUnlocked = nil
    self.lastZoneId = nil
    self.lifeChatIdx = 0
    self.bookTriviaIdx = 0
    self.coldGuardIdx = 0
    self.storyBeatsHeard = 0
    self.deckIndices = {}
    self.chestChatTimer = 0
    self.exteriorBookTimer = 0
    self.idleTime = 0
    self.idleWarnCooldown = 0
    self.slowHotTimer = 0
    self.sameChestSideTime = 0
    self.sameChestSideId = nil

    for k in pairs(self.zoneFatigue) do
        self.zoneFatigue[k] = 0
        self.zoneRecentTouch[k] = -100
    end

    self.entity:setMeter("confianza", self.startClothed and 10 or 24)
    self.entity:setMeter("placer", 0)
    self.entity:setMeter("tension", 0)
    self.entity:setMeter("sincronia", 20)
    self.entity:setVar("ciclosPico", 0)
    self.entity:setVar("ruta", "pendiente")
    self.entity:setState("curiosidad")
    self:applyPhasePhysics("curiosidad", true)

    for _, c in ipairs(self.cloths) do
        c:reset(self.bodyMesh)
        c.visible = self.startClothed
    end
    if not self.startClothed then
        self.removedUpperCount = 2
    end

    self:selectNextDesire("curiosidad")
    self:setupOpeningNarrative()
    self.lastInteractionText = self.startClothed and "Cita reiniciada (con prendas)" or "Cita reiniciada (sin prendas)"
end

function SceneValeria:applyKeybindings(bindings)
    self.hand:setFingerBindings(bindings)
    self.hand.spaceHeld = false
    self.hand.zSpring:setTarget(0)
    self.subtitles:setFingerHintLabel(table.concat(self.hand:getFingerDisplayLabels(), " "))
    return self
end

function SceneValeria:keypressed(key)
    if key == "f1" then
        self.debugMode = not self.debugMode
        return
    elseif key == "r" then
        -- Solo reiniciar si 'r' no está asignada a un dedo activo
        if not self.hand:keypressed(key) then
            self:resetScene(self.startClothed)
        else
            self.subtitles:notifyControlUsed("fingers")
        end
        return
    elseif key == "f5" then
        self:resetScene(self.startClothed)
        return
    elseif key == "f6" then
        self:resetScene(not self.startClothed)
        return
    end

    if self.hand:keypressed(key) then
        if key == "space" then
            self.subtitles:notifyControlUsed("space")
        else
            self.subtitles:notifyControlUsed("fingers")
        end
    end
end

function SceneValeria:keyreleased(key)
    self.hand:keyreleased(key)
end

function SceneValeria:mousemoved(vx, vy, dx, dy)
    self.hand:setPosition(vx, vy)
    local dist = math.sqrt((dx or 0) * (dx or 0) + (dy or 0) * (dy or 0))
    if dist > 0 then
        self.subtitles:notifyMouseMoved(dist)
    end
end

function SceneValeria:mousepressed(vx, vy, button)
    if self.hand:mousepressed(vx, vy, button) then
        self.subtitles:notifyControlUsed("fingers")
    end
end

function SceneValeria:mousereleased(vx, vy, button)
    self.hand:mousereleased(vx, vy, button)
end

function SceneValeria:getWetnessTargets()
    return {
        cloths = self.cloths,
        parts = self.entity:getAllParts(),
        limbs = { self.limb, self.otherLimb, self.arm_izq, self.arm_der }
    }
end

function SceneValeria:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    self.elapsedTime = self.elapsedTime + clamped
    self.dialogueCooldown = math.max(0, self.dialogueCooldown - clamped)
    self.tensionWarnCooldown = math.max(0, self.tensionWarnCooldown - clamped)
    self.clothHintCooldown = math.max(0, self.clothHintCooldown - clamped)
    self.idleWarnCooldown = math.max(0, self.idleWarnCooldown - clamped)

    -- Actualizar lluvia ambiental de fondo
    for _, drop in ipairs(self.rainDrops) do
        drop.x = drop.x - drop.speed * 0.16 * clamped
        drop.y = drop.y + drop.speed * clamped
        if drop.y > self.virtualH + drop.len then
            drop.y = -drop.len
            drop.x = math.random(0, self.virtualW + 120)
        end
    end

    -- 1-3. Mano + restricciones de cavidad (orden obligatorio del motor)
    self.hand:updateControls(clamped)
    self.interactions:applyConstraints(clamped, self.hand, self.entity, nil, self.cloths)
    self.hand:updateKinematics(clamped)

    -- Detectar impacto brusco contra tope de profundidad o paredes en la cavidad
    local isConstrained, cInfo = self.hand:isPositionConstrained()
    local _, _, rawSpeed = self.hand:getVelocity()
    self.smoothedSpeed = self.smoothedSpeed + (rawSpeed - self.smoothedSpeed) * math.min(1, clamped * 8)

    if isConstrained and cInfo then
        if (cInfo.hitDepthStop or cInfo.hitSideWall ~= 0) and rawSpeed > 220 then
            self.entity:addMeter("tension", 18 * clamped)
            self.entity:addMeter("sincronia", -12 * clamped)
        end
    end

    -- Detectar pausas prolongadas sin tocar (reacción contextual según el momento de la cita)
    local stNow = self.entity:getState()
    if self.hand:isInContact() then
        self.idleTime = 0
        if (stNow == "ritmo" or stNow == "umbral") and self.speedQuality == "slow" and rawSpeed >= 12 then
            self.slowHotTimer = self.slowHotTimer + clamped
            if self.slowHotTimer >= 3.4 and self.subtitles:getQueueLength() == 0 then
                self.slowHotTimer = 0
                self:speak("Val", Dialogues.micro.tooSlowHot, 3.6, THEME.valAccent, false)
            end
        else
            self.slowHotTimer = math.max(0, self.slowHotTimer - clamped * 2)
        end
    else
        self.slowHotTimer = 0
        if self.flags.firstTouch and stNow ~= "pico" then
            self.idleTime = self.idleTime + clamped
            if self.idleTime >= 7.5 and self.idleWarnCooldown <= 0 and self.subtitles:getQueueLength() == 0 then
                self.idleWarnCooldown = 14.0
                self.idleTime = 0
                local idleMap = {
                    curiosidad = Dialogues.micro.idleCuriosidad,
                    confianza  = Dialogues.micro.idleConfianza,
                    ritmo      = Dialogues.micro.idleRitmo,
                    umbral     = Dialogues.micro.idleUmbral,
                    epilogo    = Dialogues.micro.idleEpilogo
                }
                local idleMsg = idleMap[stNow]
                if idleMsg then
                    self:speak("Val", idleMsg, 4.0, THEME.valSoft, false)
                end
            end
        end
    end

    -- Detectar cuándo apartan la ropa interior por primera vez (reacción distinta si aún lleva la ropa de arriba)
    if self.startClothed and (not self.underwearCleared) and (not self:isCavityCovered()) then
        self.underwearCleared = true
        self.entity:addMeter("confianza", 10)
        self.entity:setFace("sorpresa", 0.9, 3)
        if self.removedUpperCount == 0 then
            self:speak("Val", Dialogues.micro.underwearBeforeTop, 4.4, THEME.valAccent, true)
        else
            self:speak("Val", Dialogues.micro.underwearCleared, 4.0, THEME.valAccent, true)
        end
    end

    -- Detectar humedad en las prendas para comentario descubrible
    if self.startClothed and not self.flags.wetClothComment then
        local wetStats = self.wetness:getStats(self:getWetnessTargets())
        if (wetStats.maxClothWetness or 0) >= 0.28 then
            self.flags.wetClothComment = true
            self:speak("Val", Dialogues.micro.wetCloth, 3.6, THEME.valSoft, false)
        end
    end

    -- Recuperar fatiga de zonas en reposo
    for k, f in pairs(self.zoneFatigue) do
        local decay = (k == self.lastZoneId and self.hand:isInContact()) and 1.5 or 11.0
        self.zoneFatigue[k] = math.max(0, f - decay * clamped)
    end

    -- Reasignar siguiente deseo tras una breve pausa
    if self.desireSwapCooldown > 0 then
        self.desireSwapCooldown = self.desireSwapCooldown - clamped
        if self.desireSwapCooldown <= 0 then
            self:selectNextDesire(self.entity:getState())
        end
    end

    -- Lógica de mantenimiento del umbral para disparar el Pico
    local st = self.entity:getState()
    if st == "umbral" then
        local placer = self.entity:getMeter("placer")
        local tension = self.entity:getMeter("tension")
        local sync = self.entity:getMeter("sincronia")
        local validStim = self.hand:isInContact() and rawSpeed >= 55 and (self.speedQuality == "sweet" or self.speedQuality == "fast")

        if placer >= 92 and tension < 55 and sync >= 60 and validStim then
            self.peakHoldTime = clamp(self.peakHoldTime + clamped, 0, self.peakHoldTarget + 0.5)
            if self.activeDesire and self.activeDesire.id == "sostener_umbral" then
                self.desireProgress = clamp((self.peakHoldTime / self.peakHoldTarget) * 100, 0, 100)
            end
        else
            self.peakHoldTime = math.max(0, self.peakHoldTime - clamped * 0.75)
            if self.activeDesire and self.activeDesire.id == "sostener_umbral" then
                self.desireProgress = clamp((self.peakHoldTime / self.peakHoldTarget) * 100, 0, 100)
            end
        end
    end

    -- Sincronizar medidores espejo para el pulso de Entity:drawBody
    self.entity:setMeter("energia", self.entity:getMeter("confianza"))
    self.entity:setMeter("resonancia", self.entity:getMeter("placer"))

    -- 4-8. Entidad, malla, extremidades, telas e interacciones (orden exacto del motor)
    self.entity:update(clamped)
    self.bodyMesh:update(clamped, self.entity)
    self.limb:update(clamped, self.entity, self.bodyMesh)
    self.otherLimb:update(clamped, self.entity, self.bodyMesh)
    self.arm_izq:update(clamped, self.entity, self.bodyMesh)
    self.arm_der:update(clamped, self.entity, self.bodyMesh)

    Cloth.updateAll(self.cloths, clamped, {
        hand = self.hand,
        entity = self.entity,
        bodyMesh = self.bodyMesh,
        parts = self.entity:getAllParts(),
        limbs = { self.limb, self.otherLimb, self.arm_der, self.arm_izq },
        interactions = self.interactions
    })

    self.interactions:update(clamped, self.hand, self.entity, nil, self.cloths)

    -- Ondas parabólicas y espasmos durante el clímax (pico)
    if self.picoWavesRemaining > 0 then
        self.picoWaveTimer = self.picoWaveTimer - clamped
        if self.picoWaveTimer <= 0 then
            local cx, cy = self.parts.capsula:getWorldPosition()
            self.stains:emitBurst({
                x = cx,
                y = cy - 10,
                count = 15,
                speedMin = 150,
                speedMax = 390,
                spread = math.pi * 0.9,
                color = { 0.95, 0.96, 1.0, 0.34 },
                landingOffsetMin = 30,
                landingOffsetMax = 185
            })
            self.stains:emitBurst({
                x = cx,
                y = cy + 20,
                count = 10,
                speedMin = 140,
                speedMax = 340,
                spread = math.pi * 1.05,
                color = { 1.0, 0.98, 1.0, 0.42 },
                landingOffsetMin = 80,
                landingOffsetMax = 260
            })
            self.entity:impulse(math.random(-28, 28), -65)
            self.limb:swingBurst(-4.4, 3.6)
            self.otherLimb:swingBurst(4.4, -3.6)
            self.arm_izq:swingBurst(-2.6, 2.2)
            self.arm_der:swingBurst(2.6, -2.2)
            self.picoWavesRemaining = self.picoWavesRemaining - 1
            self.picoWaveTimer = 0.38
        end
    end

    -- 9. Partículas, humedad y subtítulos
    local wetTargets = self:getWetnessTargets()
    self.stains:update(clamped, wetTargets)
    self.wetness:update(clamped, wetTargets)
    self.subtitles:update(clamped)
end

-- ============================================================================
-- 8. RENDERIZADO ATMOSFÉRICO Y HUD ROMÁNTICO / MINIMALISTA
-- ============================================================================

function SceneValeria:drawBackdrop()
    love.graphics.setColor(THEME.bgTop)
    love.graphics.rectangle("fill", 0, 0, self.virtualW, self.virtualH)

    -- Lluvia suave en la ventana de fondo
    love.graphics.setLineWidth(1)
    for _, drop in ipairs(self.rainDrops) do
        love.graphics.setColor(0.76, 0.80, 0.96, drop.alpha)
        love.graphics.line(drop.x, drop.y, drop.x - drop.len * 0.16, drop.y + drop.len)
    end

    -- Luz cálida de lámpara de lectura centrada detrás de Valeria
    local pulse = 0.5 + 0.5 * math.sin(self.elapsedTime * 1.2)
    local placerNorm = self.entity:getMeterNormalized("placer")
    love.graphics.setColor(0.92, 0.54 + placerNorm * 0.12, 0.62, 0.08 + placerNorm * 0.08 + pulse * 0.02)
    love.graphics.circle("fill", 640, 340, 340 + pulse * 18)
    love.graphics.setColor(0.98, 0.78, 0.64, 0.05 + placerNorm * 0.05)
    love.graphics.circle("fill", 640, 310, 210)
end

local function drawCleanBar(x, y, w, h, label, value, color, capValue)
    local norm = clamp((value or 0) / 100, 0, 1)
    love.graphics.setColor(0.06, 0.05, 0.09, 0.90)
    love.graphics.rectangle("fill", x, y, w, h, 5, 5)
    love.graphics.setColor(color[1], color[2], color[3], 0.90)
    love.graphics.rectangle("fill", x + 2, y + 2, (w - 4) * norm, h - 4, 4, 4)

    if capValue and capValue < 100 then
        local capX = x + 2 + (w - 4) * clamp(capValue / 100, 0, 1)
        love.graphics.setColor(1, 1, 1, 0.55)
        love.graphics.setLineWidth(1.5)
        love.graphics.line(capX, y + 2, capX, y + h - 2)
    end

    love.graphics.setColor(0.86, 0.70, 0.76, 0.45)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", x, y, w, h, 5, 5)

    love.graphics.setColor(0.98, 0.95, 0.97, 0.95)
    love.graphics.print(string.format("%s  %d%%", label, math.floor((value or 0) + 0.5)), x + 8, y + 2)
end

function SceneValeria:drawRhythmGauge(x, y, w, h)
    local cfg = self:getPhaseConfig()
    local maxScale = 460
    local minNorm = clamp(cfg.idealMinSpeed / maxScale, 0, 1)
    local maxNorm = clamp(cfg.idealMaxSpeed / maxScale, 0, 1)
    local curNorm = clamp(self.smoothedSpeed / maxScale, 0, 1)

    love.graphics.setColor(0.06, 0.05, 0.09, 0.90)
    love.graphics.rectangle("fill", x, y, w, h, 5, 5)

    -- Franja verde-rosada del punto dulce actual
    love.graphics.setColor(0.42, 0.90, 0.74, 0.36)
    love.graphics.rectangle("fill", x + w * minNorm, y + 2, w * (maxNorm - minNorm), h - 4, 3, 3)
    love.graphics.setColor(0.44, 0.94, 0.78, 0.85)
    love.graphics.rectangle("line", x + w * minNorm, y + 2, w * (maxNorm - minNorm), h - 4, 3, 3)

    -- Aguja de velocidad actual de la mano
    local markerX = x + 2 + (w - 4) * curNorm
    local col = (self.speedQuality == "sweet") and THEME.sweetColor
        or ((self.speedQuality == "rough" or self.speedQuality == "fast") and THEME.warnColor or THEME.valSoft)
    love.graphics.setColor(col[1], col[2], col[3], 0.98)
    love.graphics.rectangle("fill", markerX - 3, y - 1, 6, h + 2, 2, 2)

    love.graphics.setColor(0.86, 0.70, 0.76, 0.45)
    love.graphics.rectangle("line", x, y, w, h, 5, 5)
end

function SceneValeria:drawRomanticHUD()
    local cfg = self:getPhaseConfig()
    local st = self.entity:getState()

    -- Panel derecho minimalista: estado emocional, temperatura y ritmo
    local panelW = 316
    local panelH = 236
    local px = self.virtualW - panelW - 22
    local py = 20

    love.graphics.setColor(THEME.panelBg)
    love.graphics.rectangle("fill", px, py, panelW, panelH, 12, 12)
    love.graphics.setColor(THEME.panelBorder)
    love.graphics.setLineWidth(1.4)
    love.graphics.rectangle("line", px, py, panelW, panelH, 12, 12)

    love.graphics.setFont(self.fontTitle)
    love.graphics.setColor(THEME.valAccent[1], THEME.valAccent[2], THEME.valAccent[3], 0.98)
    love.graphics.print("Valeria", px + 14, py + 10)

    love.graphics.setFont(self.fontSmall)
    love.graphics.setColor(0.88, 0.82, 0.90, 0.92)
    love.graphics.printf(cfg.chapter, px + 14, py + 13, panelW - 28, "right")

    -- Indicador de temperatura emocional / charla descubierta
    local warmthText, warmthCol = self:getWarmthLabel()
    love.graphics.setColor(warmthCol[1], warmthCol[2], warmthCol[3], 0.95)
    love.graphics.print(warmthText, px + 14, py + 31)
    love.graphics.setColor(0.82, 0.78, 0.88, 0.86)
    love.graphics.printf(string.format("Charla/Libros: %d/%d", self.storyBeatsHeard, #Dialogues.lifeChats + #Dialogues.bookTriviaCold),
        px + 14, py + 31, panelW - 28, "right")

    love.graphics.setFont(self.fontHud)
    drawCleanBar(px + 14, py + 52, panelW - 28, 19, "Confianza", self.entity:getMeter("confianza"), { 0.78, 0.62, 0.94 })
    drawCleanBar(px + 14, py + 77, panelW - 28, 19, "Placer", self.entity:getMeter("placer"), { 0.96, 0.48, 0.64 }, cfg.pleasureCap)
    drawCleanBar(px + 14, py + 102, panelW - 28, 19, "Sincronía", self.entity:getMeter("sincronia"), { 0.42, 0.90, 0.76 })
    drawCleanBar(px + 14, py + 127, panelW - 28, 19, "Tensión", self.entity:getMeter("tension"), { 0.96, 0.52, 0.42 })

    love.graphics.setFont(self.fontSmall)
    love.graphics.setColor(0.90, 0.85, 0.92, 0.90)
    love.graphics.print("Ritmo ideal (punto dulce):", px + 14, py + 154)
    self:drawRhythmGauge(px + 14, py + 170, panelW - 28, 14)

    -- Barra de mantenimiento de umbral si estamos a punto del pico
    if st == "umbral" then
        local holdPct = clamp((self.peakHoldTime / self.peakHoldTarget) * 100, 0, 100)
        love.graphics.setColor(THEME.goldColor[1], THEME.goldColor[2], THEME.goldColor[3], 0.98)
        love.graphics.print(string.format("Sosteniendo umbral: %d%%", math.floor(holdPct + 0.5)), px + 14, py + 194)
    else
        local variety = self:getRecentZoneVariety()
        local limit = self.parts.capsula:getCavityLimits("interior")
        local maxF = limit and limit.maxLockFingers or 0
        love.graphics.setColor(0.84, 0.80, 0.88, 0.86)
        love.graphics.print(string.format("Variedad zonas: %d/4  |  Interior: %s",
            variety,
            maxF == 0 and "cerrado" or (maxF == 1 and "1 dedo" or "hasta 2 dedos")), px + 14, py + 194)
    end

    if st == "curiosidad" then
        love.graphics.setColor(0.82, 0.76, 0.90, 0.80)
        love.graphics.print("Consejo: acaricia arriba o por fuera para charlar", px + 14, py + 214)
    end

    -- Nota tipo marcapáginas (deseo actual de Val o final desbloqueado)
    if self.activeDesire then
        local bx, by = px, py + panelH + 12
        local bw, bh = panelW, 84
        love.graphics.setColor(THEME.panelBg)
        love.graphics.rectangle("fill", bx, by, bw, bh, 12, 12)
        love.graphics.setColor(THEME.goldColor[1], THEME.goldColor[2], THEME.goldColor[3], 0.65)
        love.graphics.rectangle("line", bx, by, bw, bh, 12, 12)

        love.graphics.setFont(self.fontSmall)
        love.graphics.setColor(THEME.goldColor[1], THEME.goldColor[2], THEME.goldColor[3], 0.96)
        love.graphics.print("DESEO DE VALERIA", bx + 14, by + 9)

        love.graphics.setFont(self.fontHud)
        love.graphics.setColor(0.98, 0.95, 0.97, 0.98)
        love.graphics.printf(self.activeDesire.title, bx + 14, by + 26, bw - 28, "left")

        love.graphics.setFont(self.fontSmall)
        love.graphics.setColor(0.82, 0.78, 0.86, 0.88)
        love.graphics.printf(self.activeDesire.hint, bx + 14, by + 46, bw - 28, "left")

        -- Progreso del deseo
        local barY = by + bh - 11
        love.graphics.setColor(0.14, 0.11, 0.18, 0.95)
        love.graphics.rectangle("fill", bx + 14, barY, bw - 28, 5, 3, 3)
        love.graphics.setColor(THEME.goldColor[1], THEME.goldColor[2], THEME.goldColor[3], 0.92)
        love.graphics.rectangle("fill", bx + 14, barY, (bw - 28) * clamp(self.desireProgress / 100, 0, 1), 5, 3, 3)
    elseif self.endingUnlocked and st == "epilogo" then
        local bx, by = px, py + panelH + 12
        local bw, bh = panelW, 86
        local titles = {
            romantica = "Final I · Mejor que cualquier novela",
            apasionada = "Final II · Saltarse capítulos",
            capitulo_extra = "Final III · Capítulo extra"
        }
        love.graphics.setColor(THEME.panelBg)
        love.graphics.rectangle("fill", bx, by, bw, bh, 12, 12)
        love.graphics.setColor(THEME.sweetColor[1], THEME.sweetColor[2], THEME.sweetColor[3], 0.75)
        love.graphics.rectangle("line", bx, by, bw, bh, 12, 12)

        love.graphics.setFont(self.fontHud)
        love.graphics.setColor(THEME.sweetColor[1], THEME.sweetColor[2], THEME.sweetColor[3], 0.98)
        love.graphics.print(titles[self.endingUnlocked] or "Final completado", bx + 14, by + 12)

        love.graphics.setFont(self.fontSmall)
        love.graphics.setColor(0.92, 0.88, 0.94, 0.92)
        love.graphics.printf("Acaríciala tras el reposo para un 2.º capítulo, o pulsa [F5] reiniciar / [F6] alternar prendas.", bx + 14, by + 36, bw - 28, "left")
    end

    -- Pie discreto de atajos
    love.graphics.setFont(self.fontSmall)
    love.graphics.setColor(0.84, 0.78, 0.86, 0.62)
    love.graphics.printf("[Espacio] Tocar  ·  [5 dedos cerrados] Agarrar ropa  ·  [F5] Reiniciar  ·  [F6] Con/Sin ropa  ·  [F2] Controles  ·  [F1] Debug",
        20, self.virtualH - 22, self.virtualW - 40, "center")
end

function SceneValeria:drawDebugOverlay()
    local bx, by = 22, self.virtualH - 154
    local bw, bh = 370, 118
    love.graphics.setColor(0.04, 0.06, 0.10, 0.86)
    love.graphics.rectangle("fill", bx, by, bw, bh, 8, 8)
    love.graphics.setColor(0.45, 0.82, 1.0, 0.70)
    love.graphics.rectangle("line", bx, by, bw, bh, 8, 8)

    local st, stTime = self.entity:getState()
    local hovPart, hovSub, hovDepth = self.interactions:getHoveredInfo()
    local activeF = table.concat(self.hand:getActiveBoundInputs(), ",")
    if activeF == "" then activeF = "-" end

    love.graphics.setFont(self.fontSmall)
    love.graphics.setColor(0.86, 0.94, 1.0, 0.96)
    love.graphics.print(string.format("[DEBUG] Estado: %s (%.1fs) | Vel=%.0f (%s)", tostring(st), stTime, self.smoothedSpeed, self.speedQuality), bx + 10, by + 8)
    love.graphics.print(string.format("Dedos(%d): [%s] | Objetivo: %s / %s (prof=%.2f)", self.hand:getExtendedCount(), activeF, hovPart or "-", hovSub or "-", hovDepth), bx + 10, by + 26)
    love.graphics.print(string.format("Fatiga -> P.Izq:%d P.Der:%d Ext:%d Int:%d",
        math.floor(self.zoneFatigue.chest_l), math.floor(self.zoneFatigue.chest_r),
        math.floor(self.zoneFatigue.exterior), math.floor(self.zoneFatigue.interior)), bx + 10, by + 44)
    love.graphics.print(string.format("Ropa cubriendo -> Pecho:%s | Int:%s | Rasg:%d",
        self:isChestCovered() and "SI" or "NO", self:isCavityCovered() and "SI" or "NO", self.tornCount), bx + 10, by + 62)
    love.graphics.print(string.format("Deseos: %d | CiclosPico: %d | Ruta: %s",
        self.desireCompletedCount, self.entity:getVar("ciclosPico", 0), tostring(self.entity:getVar("ruta", "-"))), bx + 10, by + 80)
    love.graphics.setColor(0.55, 0.95, 0.78, 0.96)
    love.graphics.print("Evento: " .. self.lastInteractionText, bx + 10, by + 98)
end

function SceneValeria:draw()
    self:drawBackdrop()
    self.stains:drawMarks()

    local extraLayers = {
        {
            zIndex = self.bodyMesh.zIndex,
            drawFn = function()
                self.bodyMesh:draw(self.debugMode, self.entity)
            end
        },
        {
            zIndex = self.limb.zIndex,
            drawFn = function()
                self.limb:draw(self.debugMode)
                self.otherLimb:draw(self.debugMode)
                self.arm_izq:draw(self.debugMode)
                self.arm_der:draw(self.debugMode)
            end
        }
    }

    for _, c in ipairs(self.cloths) do
        if c.visible then
            extraLayers[#extraLayers + 1] = {
                zIndex = c.zIndex,
                drawFn = function()
                    c:draw(self.debugMode)
                end
            }
        end
    end

    self.entity:draw(self.debugMode, extraLayers)
    self.stains:drawParticles()
    self.hand:draw(self.debugMode)
    self.entity:drawForeground(self.debugMode)
    self:drawRomanticHUD()
    if self.debugMode then
        self:drawDebugOverlay()
    end
    self.subtitles:draw(self.virtualW, self.virtualH)
end

return SceneValeria
