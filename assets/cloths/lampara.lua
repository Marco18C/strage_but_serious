-- ============================================================================
-- Plantilla de forma de tela: Pantalla de Lampara (assets/cloths/lampara.lua)
-- ============================================================================
-- Formato de rejilla ASCII (cada fila es un string; los espacios son opcionales):
--   .  = celda inactiva (no genera nodo)
--   #  = nodo activo (hereda defaultNodeCollision y defaultNodeSnaggable)
--   C  = nodo activo con colision activada y candidato normal a atoro (snag)
--   N  = nodo activo sin colision (interior ligero de la pantalla)
--   S  = nodo activo con colision + probabilidad duplicada de snag
--   X  = nodo activo con colision sin atoro
--   A  = nodo activo con anclaje inicial automatico al mundo (liberable al jalar)
--   P  = nodo activo fijado permanentemente (pinned)
-- ============================================================================

return {
    name = "lampara",
    label = "Pantalla de Lampara",

    -- Silueta 7x6: boca superior estrecha y vuelo acampanado hacia la base
    layout = {
        " . . S X S . . ", -- Fila 1: aro superior sujeto por dos anclajes 'A'
        " . X C N C X . ", -- Fila 2: transicion del cuello
        " . X N N N X . ", -- Fila 3: cuerpo superior acampanado
        " . X N X N X . ", -- Fila 4: cuerpo medio amplio
        " . X N N N X . ", -- Fila 5: cuerpo inferior amplio
        " . C X X X C . ", -- Fila 6: borde inferior completo con esquinas snaggables
    },

    -- Dimensiones base y factor de ancho por fila para perfil tronco-conico real
    width = 166,
    height = 138,
    rowWidths = { 0.88, 0.90, 1.04, 0.92, 1.02, 1.14 },

    -- Colision concentrada en todo el contorno perimetral (laterales, aro y borde inferior)
    defaultNodeCollision = false,
    defaultNodeSnaggable = true,
    defaultSegmentCollision = false,
    segmentCollisionMap = {
        border = true -- activa colision en todos los segmentos de borde exterior
    },

    -- Enlace estructural adicional reforzando el aro superior entre (3,1) y (5,1)
    customLinks = {
        { col1 = 3, row1 = 1, col2 = 5, row2 = 1, kind = "struct", collidable = true }
    },

    -- Dinamica mas rigida y rompible con resistencia baja (conserva el desgaste acumulado)
    damping = 0.94,
    stiffness = .91,
    elasticity = 20.30,
    iterations = 7,
    enableShear = true,
    breakable = true,
    tearThreshold = 1.55,
    resistance = 45,
    resistanceWearRate = 65,
    resistanceRecoveryRate = 0,
    maxStretchRatio = 1.74,
    snagEnabled = true,
    snagReleaseEffort = 1.25,
    snagSlipDistance = 26,

    -- Paleta calida ambar/dorada para distinguirla claramente de la camiseta
    color = { 0.62, 0.44, 0.22, 0.92 },
    borderColor = { 1.0, 0.84, 0.48, 0.96 },
    accentColor = { 1.0, 0.94, 0.72, 0.94 }
}
