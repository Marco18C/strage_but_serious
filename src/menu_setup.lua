local MenuSetup = {
    virtualW = 1280,
    virtualH = 720,

    mainMenu = {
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
                placeholder = {
                    baseTop = { 0.04, 0.06, 0.10, 1.0 },
                    baseBottom = { 0.08, 0.12, 0.19, 1.0 },
                    gridColor = { 0.24, 0.42, 0.64, 0.14 },
                    accentColor = { 0.34, 0.62, 0.88, 0.20 },
                    nodeColor = { 0.44, 0.78, 1.0, 0.28 },
                    gridStep = 96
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
                placeholder = {
                    ringColor = { 0.36, 0.72, 0.96, 0.18 },
                    lineColor = { 0.42, 0.82, 0.98, 0.16 },
                    panelColor = { 0.10, 0.15, 0.24, 0.42 },
                    accentColor = { 0.36, 0.92, 0.78, 0.22 }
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
                placeholder = {
                    frameColor = { 0.46, 0.78, 1.0, 0.22 },
                    cornerColor = { 0.36, 0.94, 0.78, 0.34 },
                    particleColor = { 0.62, 0.88, 1.0, 0.24 }
                }
            }
        },

        title = {
            text = "ARCHIVO CINÉTICO",
            subtitle = "Motor Interactivo Modular",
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
            floatAmp = 5.0,
            floatSpeed = 1.5,
            colors = {
                bg = { 0.05, 0.07, 0.11, 0.84 },
                border = { 0.42, 0.80, 1.0, 0.82 },
                accent = { 0.36, 0.94, 0.78, 0.90 },
                titleText = { 0.95, 0.97, 1.0, 0.98 },
                subtitleText = { 0.68, 0.84, 0.98, 0.90 }
            }
        },

        playTag = {
            anchorX = 640,
            anchorY = 308,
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
                fillColor = { 0.42, 0.84, 1.0, 0.94 },
                borderColor = { 0.95, 0.98, 1.0, 0.95 }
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
                fill = { 0.05, 0.07, 0.11, 0.90 },
                border = { 0.42, 0.80, 1.0, 0.84 },
                accent = { 0.42, 0.80, 1.0 },
                pinFill = { 0.08, 0.11, 0.16, 0.96 },
                pinBorder = { 0.42, 0.80, 1.0, 0.94 },
                labelText = { 0.86, 0.93, 1.0, 0.92 }
            }
        },

        openSelectorDelay = 0.55,
        hintText = "Agarra la etiqueta con mano completa (Espacio + 5 dedos) y tira para entrar",
        looseClickHint = "Requiere mano completa cerrada (Espacio + 5 dedos) para arrancar"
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
