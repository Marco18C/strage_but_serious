local MenuSetup = {
    virtualW = 1280,
    virtualH = 720,

    mainMenu = {
        -- Color atmosférico ceniza base compartido por partículas, filtros y tinte
        ashColor = { 0.22, 0.156, 0.172 },

        -- 3 capas de paralax (orden de dibujo: de la más lejana a la más cercana).
        -- Las capas más lejanas del fondo ("far" y "mid", 3.ª y 2.ª desde cámara)
        -- reciben difuminado separable suave y tinte sutil hacia el tono ceniza.
        parallaxLayers = {
            {
                id = "far",
                key = "menu_parallax_1",
                paths = {
                    "assets/menu/parallax_1.png",
                    "assets/sprites/menu_parallax_1.png"
                },
                strengthX = 16,
                strengthY = 10,
                scale = 1.08,
                smoothing = 6.5,
                blurEnabled = true,
                blurRadius = 3.2,
                blurPasses = 2,
                tintColor = { 0.22, 0.156, 0.172 },
                tintStrength = 0.20,
                driftAmpX = 3.0,
                driftAmpY = 2.0,
                driftSpeed = 0.28,
                placeholder = {
                    baseTop = { 0.09, 0.07, 0.08, 1.0 },
                    baseBottom = { 0.16, 0.12, 0.13, 1.0 },
                    spiralColor = { 0.24, 0.17, 0.19, 0.42 },
                    crimsonColor = { 0.34, 0.13, 0.17, 0.34 },
                    inkColor = { 0.05, 0.04, 0.045, 0.60 }
                }
            },
            {
                id = "mid",
                key = "menu_parallax_2",
                paths = {
                    "assets/menu/parallax_2.png",
                    "assets/sprites/menu_parallax_2.png"
                },
                strengthX = 34,
                strengthY = 20,
                scale = 1.12,
                smoothing = 6.5,
                blurEnabled = true,
                blurRadius = 1.8,
                blurPasses = 1,
                tintColor = { 0.22, 0.156, 0.172 },
                tintStrength = 0.13,
                driftAmpX = 2.2,
                driftAmpY = 1.5,
                driftSpeed = 0.42,
                placeholder = {
                    tendrilColor = { 0.20, 0.14, 0.16, 0.56 },
                    crimsonAccent = { 0.36, 0.14, 0.19, 0.42 },
                    inkStroke = { 0.06, 0.04, 0.05, 0.72 }
                }
            },
            {
                id = "near",
                key = "menu_parallax_3",
                paths = {
                    "assets/menu/parallax_3.png",
                    "assets/sprites/menu_parallax_3.png"
                },
                strengthX = 58,
                strengthY = 32,
                scale = 1.16,
                smoothing = 6.5,
                blurEnabled = false,
                blurRadius = 0.0,
                blurPasses = 0,
                tintColor = { 0.22, 0.156, 0.172 },
                tintStrength = 0.0,
                driftAmpX = 1.0,
                driftAmpY = 0.8,
                driftSpeed = 0.56,
                placeholder = {
                    ridgeFill = { 0.12, 0.09, 0.095, 0.96 },
                    ridgeStroke = { 0.04, 0.03, 0.035, 0.92 },
                    stemColor = { 0.11, 0.19, 0.12, 0.92 },
                    roseColor = { 0.34, 0.11, 0.16, 0.94 }
                }
            }
        },

        title = {
            text = "VALERIA",
            subtitle = "",
            textureKey = "menu_title",
            paths = {
                "assets/menu/title.png",
                "assets/sprites/menu_title.png"
            },
            x = 640,
            y = 148,
            width = 620,
            height = 132,
            scale = 1.0,
            floatAmp = 4.2,
            floatSpeed = 1.15,
            driftAmpX = 2.2,
            driftSpeed = 0.68,
            scaleBreathAmp = 0.007,
            scaleBreathSpeed = 0.92,
            rotAmp = 0.004,
            rotSpeed = 0.55,
            parallaxFactor = 0.14,
            colors = {
                bg = { 0.06, 0.045, 0.052, 0.86 },
                border = { 0.26, 0.19, 0.21, 0.82 },
                accent = { 0.38, 0.16, 0.20, 0.84 },
                titleText = { 0.10, 0.075, 0.085, 0.98 },
                titleOutline = { 0.36, 0.27, 0.29, 0.82 },
                subtitleText = { 0.62, 0.54, 0.57, 0.85 }
            }
        },

        playTag = {
            anchorX = 640,
            anchorY = 308,
            anchorBreathAmpY = 1.8,
            anchorBreathSpeed = 1.10,
            width = 96,
            height = 236,
            holeInset = 24,
            tipInset = 14,
            holeRadius = 8.0,
            textureKey = "menu_play_tag",
            paths = {
                "assets/menu/play_tag.png",
                "assets/sprites/menu_play_tag.png"
            },
            playTriangle = {
                size = 28,
                offsetY = 16,
                fillColor = { 0.12, 0.44, 0.78, 0.94 },
                borderColor = { 0.52, 0.82, 0.98, 0.92 }
            },
            physics = {
                gravity = 0,
                nodes = 10,
                damping = 11.0,
                returnStiffness = 115,
                cantileverStiffness = 160,
                bendStiffness = 0.38,
                tearDistance = 95,
                minClosedFingers = 5,
                disintegrateDuration = 0.80
            },
            colors = {
                fill = { 0.11, 0.085, 0.095, 0.94 },
                border = { 0.28, 0.20, 0.22, 0.88 },
                accent = { 0.18, 0.52, 0.84 },
                pinFill = { 0.09, 0.07, 0.078, 0.96 },
                pinBorder = { 0.32, 0.25, 0.28, 0.92 },
                bracketFill = { 0.08, 0.062, 0.07, 0.94 },
                bracketBorder = { 0.30, 0.22, 0.25, 0.86 },
                labelText = { 0.82, 0.86, 0.92, 0.92 }
            }
        },

        -- Partículas de ceniza cayendo con viento ondulado e influencia del ratón
        ashParticles = {
            enabled = true,
            baseColor = { 0.22, 0.156, 0.172 },
            toneVariance = 0.045,
            backCount = 46,
            frontCount = 20,
            fallSpeedMin = 24,
            fallSpeedMax = 68,
            windBaseX = 16,
            windMouseInfluence = 54,
            windMouseInfluenceY = 14,
            windSmoothing = 3.2,
            windGustAmp = 22,
            windGustSpeed = 0.65,
            swayAmpMin = 10,
            swayAmpMax = 30,
            swayFreqMin = 0.75,
            swayFreqMax = 1.95,
            sizeMin = 2.4,
            sizeMax = 6.8,
            frontSizeScale = 1.18,
            backAlphaMin = 0.30,
            backAlphaMax = 0.66,
            frontAlphaMin = 0.22,
            frontAlphaMax = 0.46,
            rotSpeedMin = -1.35,
            rotSpeedMax = 1.35,
            tumbleSpeedMin = 0.8,
            tumbleSpeedMax = 2.2
        },

        -- Motas ambientales secundarias muy tenues en suspensión
        dustParticles = {
            enabled = true,
            count = 34,
            color = { 0.48, 0.40, 0.43 },
            alphaMin = 0.05,
            alphaMax = 0.16,
            sizeMin = 1.0,
            sizeMax = 2.5,
            driftSpeedMin = 6,
            driftSpeedMax = 18,
            swayAmp = 14,
            mouseInfluence = 16
        },

        -- Oclusión ambiental, viñeta y sombras de contacto/profundidad
        ambientOcclusion = {
            enabled = true,
            vignette = {
                color = { 0.035, 0.024, 0.030 },
                strength = 0.64,
                innerRadius = 0.40,
                outerRadius = 1.10
            },
            bottomRidgeShadow = {
                enabled = true,
                color = { 0.03, 0.02, 0.026 },
                height = 180,
                alpha = 0.56
            },
            titleContact = {
                enabled = true,
                shadowColor = { 0.02, 0.015, 0.018 },
                shadowAlpha = 0.52,
                shadowOffsetX = 6,
                shadowOffsetY = 12,
                contrastLiftColor = { 0.34, 0.25, 0.28 },
                contrastLiftAlpha = 0.18
            },
            tagContact = {
                enabled = true,
                shadowColor = { 0.02, 0.014, 0.018 },
                shadowAlpha = 0.56,
                offsetX = 7,
                offsetY = 12,
                blueHaloColor = { 0.14, 0.46, 0.78 },
                blueHaloAlpha = 0.12
            }
        },

        -- Grano de película y micro-trama orgánica de papel/tinta
        filmGrain = {
            enabled = true,
            intensity = 0.042,
            speed = 14.0,
            paperFiberStrength = 0.024
        },

        openSelectorDelay = 0.55,
        hintText = "Agarra la etiqueta con mano completa (Espacio + 5 dedos) y tira para entrar",
        looseClickHint = "Requiere mano completa cerrada (Espacio + 5 dedos) para arrancar",
        hintColor = { 0.76, 0.70, 0.73, 0.86 },
        hintWarnColor = { 0.94, 0.76, 0.52, 0.94 }
    },

    sceneSelector = {
        scenesDir = "assets/scenes",
        filePattern = "^scene_(.+)%.lua$",
        tagTextureCandidates = {
            "tag_texture.png",
            "scene_tag.png",
            "etiqueta.png",
            "tag.png"
        },

        chalkboard = {
            textureKey = "selector_chalkboard",
            paths = {
                "assets/menu/chalkboard.png",
                "assets/menu/pizarra.png",
                "assets/menu/selector_chalkboard.png"
            },
            tileWidth = 512,
            tileHeight = 512,
            colors = {
                base = { 0.06, 0.11, 0.09, 1.0 },
                smudge = { 0.13, 0.21, 0.18, 0.22 },
                grid = { 0.65, 0.78, 0.70, 0.08 },
                chalkMark = { 0.82, 0.90, 0.84, 0.10 }
            }
        },

        sceneTag = {
            width = 88,
            minLength = 176,
            maxLength = 540,
            topPadding = 56,
            bottomPadding = 28,
            charStep = 28,
            fontSize = 23,
            holeInset = 22,
            tipInset = 12,
            holeRadius = 7.5,
            goldColors = {
                fill = { 0.98, 0.84, 0.36, 1.0 },
                highlight = { 1.0, 0.96, 0.72, 0.95 },
                shadow = { 0.34, 0.21, 0.04, 0.90 }
            },
            physics = {
                gravity = 640,
                nodes = 10,
                damping = 2.6,
                returnStiffness = 0,
                cantileverStiffness = 38,
                bendStiffness = 0.42,
                tearDistance = 95,
                minClosedFingers = 5,
                disintegrateDuration = 0.85
            },
            colors = {
                fill = { 0.08, 0.10, 0.14, 0.92 },
                border = { 0.94, 0.78, 0.34, 0.86 },
                accent = { 0.96, 0.80, 0.36 },
                pinFill = { 0.11, 0.13, 0.17, 0.96 },
                pinBorder = { 0.98, 0.84, 0.38, 0.94 }
            }
        },

        layout = {
            paddingX = 58,
            paddingY = 54,
            spreadRadiusStart = 320,
            spreadRadiusStep = 140,
            maxAttemptsPerTag = 160,
            aspectX = 1.35,
            aspectY = 0.92,
            firstTagJitterX = 150,
            firstTagJitterY = 85
        },

        navigation = {
            panFingerCount = 3,
            panRequireContact = false,
            panSpeed = 1.15,
            panInertiaDamping = 7.5
        },

        hud = {
            panelBg = { 0.04, 0.08, 0.07, 0.80 },
            panelBorder = { 0.76, 0.70, 0.40, 0.56 },
            titleColor = { 0.98, 0.86, 0.42, 0.98 },
            textColor = { 0.88, 0.94, 0.90, 0.92 },
            panActiveColor = { 0.42, 0.94, 0.78, 0.96 },
            warnColor = { 1.0, 0.84, 0.44, 0.96 },
            title = "SELECTOR DE ESCENAS",
            navHint = "Mantén 3 dedos para mover la pizarra | Espacio + 5 dedos para arrancar una etiqueta | [ESC] Menú",
            emptyText = "No se encontraron archivos scene_<nombre>.lua en assets/scenes/",
            looseClickHint = "Usa mano completa cerrada (Espacio + 5 dedos) para agarrar y arrancar la etiqueta"
        }
    },

    transition = {
        fadeOutDuration = 3.0,
        fadeInDuration = 1.5,
        menuToSelectorFadeOut = 0.75,
        menuToSelectorFadeIn = 0.75,
        returnToSelectorFadeOut = 1.4,
        returnToSelectorFadeIn = 0.9,
        holdBlackDuration = 0.06,
        color = { 0, 0, 0 },
        loadingImagePaths = {
            "assets/menu/loading_fade.png",
            "assets/sprites/loading_fade.png"
        },
        showSceneLabel = false
    }
}

return MenuSetup
