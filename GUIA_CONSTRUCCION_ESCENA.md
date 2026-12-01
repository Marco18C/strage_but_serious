# Guía Técnica para Construir una Escena Completa (Motor LÖVE 11.x)

Este documento describe de forma técnica y paso a paso cómo ensamblar una escena completa en este motor 2D modular en Lua para **LÖVE 11.x**, cubriendo desde el espacio virtual de coordenadas, los recursos gráficos, la entidad con máquina de estados, piezas acopladas y cavidades de doble textura, malla corporal y extremidades articuladas, hasta la configuración granular de nodos/segmentos colisionables en telas, controles invertidos de mano, reglas de interacción y orden exacto de actualización y renderizado.

---

## 1. Arquitectura general y espacio virtual (`1280x720`)

El motor opera sobre un lienzo lógico fijo de **`1280x720`** píxeles (`VIRTUAL_W = 1280`, `VIRTUAL_H = 720`) administrado desde [main.lua](main.lua) y configurado en [conf.lua](conf.lua):

- **Escalado limpio (*letterboxing*):** [main.lua](main.lua) calcula `viewport.scale = math.min(winW / 1280, winH / 720)` y traduce coordenadas reales de ventana a espacio virtual mediante `screenToVirtual(sx, sy)` y desplazamientos relativos `dx / viewport.scale`. Toda escena recibe siempre coordenadas virtuales (`0..1280`, `0..720`).
- **Control de `dt`:** Todos los módulos fijan `math.min(dt or 0, 0.05)` antes de integrar resortes o restricciones.
- **Módulos disponibles en `src/motor/`:**
  - [src/assets.lua](src/assets.lua): carga de texturas PNG o generación/cacheo de *placeholders* procedurales (`Canvas`).
  - [src/motor/spring.lua](src/motor/spring.lua): física 2D (`Spring.new`) y 1D (`Spring.new1D`) sub-integrada (`MAX_STEP = 1/120`).
  - [src/motor/entity.lua](src/motor/entity.lua): núcleo físico, FSM, medidores, variables, rostro animado y gestor de capas `zIndex`.
  - [src/motor/part_object.lua](src/motor/part_object.lua): piezas acoplables, cavidades con tope/paredes, suavidad (*softness*) y doble textura.
  - [src/motor/body_mesh.lua](src/motor/body_mesh.lua): nodos guía del torso con resortes blandos y shader GLSL.
  - [src/motor/limbs.lua](src/motor/limbs.lua): extremidades rígido-blandas (hueso + pivotes + masa lateral asimétrica + *smear frames*).
  - [src/motor/cloth.lua](src/motor/cloth.lua): simulación de malla sin gravedad con colisión por nodo/segmento, anti-tuneleo continuo y límite elástico/rasgado.
  - [src/motor/hand.lua](src/motor/hand.lua): controlador de mano (eje Z + 5 dedos articulados con resorte).
  - [src/motor/keybind_setup.lua](src/motor/keybind_setup.lua): menú inicial de asignación + validación simultánea anti-*ghosting*.
  - [src/motor/interactions.lua](src/motor/interactions.lua): evaluador de reglas (`press`, `release`, `move`, `rub`, `insert`, `rub_inside`, `rub_outside`).
  - [src/motor/stains.lua](src/motor/stains.lua), [src/motor/wetness.lua](src/motor/wetness.lua) y [src/motor/subtitles.lua](src/motor/subtitles.lua): partículas parabólicas, marcas persistentes/mojadas diferenciadas por superficie (oscurecimiento por shader en telas, recorte local en partes/extremidades) y cola de subtítulos/pistas.

### Contrato mínimo de una clase Escena

Para reemplazar o añadir una escena (por ejemplo `src/scene_custom.lua`) en [main.lua](main.lua), la tabla de escena debe exponer:

```lua
Scene.new({ virtualW = 1280, virtualH = 720 })
scene:applyKeybindings(bindings) -- lista de 5 tokens en orden { k1, k2, k3, k4, k5 }
scene:keypressed(key)
scene:keyreleased(key)
scene:mousemoved(vx, vy, dx, dy)
scene:mousepressed(vx, vy, button)
scene:mousereleased(vx, vy, button)
scene:update(dt)
scene:draw()
```

---

## 2. Gestor de recursos y sprites PNG ([src/assets.lua](src/assets.lua))

Cada visual del motor se solicita por **clave** mediante `Assets.get(key, width, height, opts)`:

1. Si existe `assets/sprites/<key>.png` (o la ruta configurada con `Assets.setBasePath(path)`), devuelve `(Image, false)` y la cachea.
2. Si no existe el archivo PNG, genera un `Canvas` procedural de tamaño `width x height` según `opts.shape`, lo cachea y devuelve `(Canvas, true)`.

| `opts.shape` | Uso recomendado | Opciones destacadas en `opts` |
| --- | --- | --- |
| `"rounded"` | Piezas rectangulares redondeadas | `bgColor`, `borderColor`, `accentColor` |
| `"circle"` | Péndulos, satélites, piezas circulares | `bgColor`, `borderColor`, `accentColor` |
| `"face"` | Expresiones del rostro | `mood = "calma" \| "sorpresa" \| "esfuerzo" \| "alivio"` |
| `"cavity_back"` | Capa trasera de objeto con cavidad | `bgColor`, `borderColor`, `accentColor` |
| `"cavity_front"` | Tapa superior con recorte inferior en arco | `bgColor`, `borderColor`, `accentColor` |
| `"cavity_closed"` | Variación cerrada con elipse vertical (solo con dedos fuera) | `bgColor`, `borderColor`, `accentColor` |
| `"body_mesh"` | Contorno de torso | `bgColor`, `borderColor`, `accentColor` |
| `"limb_segment"` | Variante normal de segmento de extremidad | `sideTag`, `sideAScale`, `sideBScale` |
| `"limb_smear"` | Variante *smear* de movimiento rápido | `bgColor`, `borderColor`, `accentColor` |
| `"cloth_fabric"` | Textura base de prenda/malla | `bgColor`, `borderColor`, `accentColor` |
| `"hand_palm"` | Textura base de la palma de la mano | `bgColor`, `borderColor`, `accentColor` |
| `"hand_finger"` | Textura de dedo extendido o contraído | `state = "extended" \| "contracted"`, `bgColor`, `borderColor`, `accentColor` |

> [!TIP]
> Precalienta texturas al construir la escena usando `Assets.preload({ { key = "...", width = ..., height = ..., opts = { ... } }, ... })` para evitar crear *Canvas* en el primer fotograma de interacción. Si añades PNGs en disco en tiempo de ejecución, llama `Assets.clearCache()`.

---

## 3. Entidad principal, FSM, medidores y rostro ([src/motor/entity.lua](src/motor/entity.lua))

La entidad es el núcleo posicional y lógico al que se acoplan partes, malla corporal y estados.

### 3.1 Instanciación, medidores y variables

```lua
local entity = Entity.new({
    name = "Módulo Central",
    x = 640,           -- también acepta baseX / baseY
    y = 330,
    width = 270,
    height = 280,
    k = 145,           -- rigidez del resorte del cuerpo
    damping = 12.5,    -- amortiguamiento
    mass = 1.4,
    maxOffset = 75,    -- desplazamiento máximo respecto a (baseX, baseY)
    breathAmpX = 3.0,  -- oscilación de reposo en X
    breathAmpY = 4.5,  -- oscilación de reposo en Y
    breathSpeed = 1.9,
    bodyMesh = nil,    -- opcional: vincula un BodyMesh para dibujar su polígono hitbox azul en lugar del rectángulo base
    zIndex = 0
})

-- También puede vincularse tras construir el BodyMesh:
entity:setBodyMesh(bodyMesh) -- entity:getBodyMesh() devuelve la malla vinculada

-- defineMeter(nombre, inicial, minVal, maxVal, tasaDecaimientoPorSegundo)
entity:defineMeter("energia", 0, 0, 100, 3.2)
entity:defineMeter("resonancia", 0, 0, 100, 2.8)
entity:setVar("ciclos", 0)
```

- **`bodyMesh` (`entity:setBodyMesh(bodyMesh)`):** cuando está vinculado a una instancia de `BodyMesh`, `Entity:drawBody()` renderiza la sombra, el relleno azul, el panel interior y el borde iluminado siguiendo el **contorno poligonal triangulado exacto** de la hitbox corporal (`bodyMesh:getContourPolygon()`) en lugar del cuadrado/rectángulo redondeado por defecto. Si no hay `bodyMesh` (o tiene menos de 3 vértices), vuelve automáticamente al rectángulo redondeado.

### 3.2 Rostro animado por imágenes

```lua
entity:configureFace({
    offsetX = 0,
    offsetY = -96,
    width = 204,
    height = 124,
    scaleX = 1,
    scaleY = 1,
    zIndex = 22,
    anchorPartId = nil, -- opcional: anclar el rostro a una PartObject por su id
    k = 230,
    damping = 14
})

entity:registerExpression("calma", {
    frames = { "face_calma_1", "face_calma_2" },
    frameDuration = 0.65,
    loop = true,
    shake = 0,
    mood = "calma"
})
entity:registerExpression("esfuerzo", {
    frames = { "face_esfuerzo_1", "face_esfuerzo_2" },
    frameDuration = 0.22,
    loop = true,
    shake = 2.6,
    mood = "esfuerzo"
})
```

- `entity:setFace(exprKey)` (sin duración) cambia la **expresión base**.
- `entity:setFace(exprKey, duration, priority)` dispara una **reacción temporal** con prioridad; si hay varias activas, gana la mayor `priority` (desempata la más reciente).
- `entity:impulseFace(ix, iy)` aplica sacudida independiente al resorte del rostro.

### 3.3 Máquina de estados finita (FSM)

```lua
entity:addState("neutral", {
    initial = true,
    face = "calma",
    onEnter = function(ent, prevState, data)
        ent.borderColor = { 0.44, 0.72, 0.98, 0.92 }
    end,
    onUpdate = function(ent, dt, stateTime) end,
    onExit = function(ent, nextState, data) end,
    transitions = {
        {
            target = "reaccion",
            priority = 1,
            condition = function(ent, stateTime)
                return ent:getMeter("energia") >= 35 or ent:getMeter("resonancia") >= 30
            end
        }
    }
})
```

> [!NOTE]
> En cada `entity:update(dt)`, se evalúan todas las transiciones salientes del estado activo; si varias cumplen `condition(ent, stateTime)`, se ejecuta la de mayor `priority`. También puedes suscribir observadores globales con `entity:onEnterState(fn)`, `entity:onUpdateState(fn)` y `entity:onExitState(fn)`.

---

## 4. Colocación, anclaje, doble textura y cavidades ([src/motor/part_object.lua](src/motor/part_object.lua))

Cada pieza móvil, zona de interacción o cápsula se instancia con `PartObject.new(opts)` y se registra en la entidad con `entity:addPart(part)`.

### 4.1 Propiedades de posicionamiento y física

```lua
local placa = PartObject.new({
    id = "placa_izq",
    label = "Placa Izquierda",
    baseX = 455,            -- centro base si está libre (o referencia inicial)
    baseY = 315,
    offsetX = 0,            -- desplazamiento adicional sobre su ancla
    offsetY = 0,
    width = 118,
    height = 148,
    shape = "rounded",      -- "rounded" | "rect" | "circle" | "ellipse"
    radius = 55,            -- usado si shape == "circle" (por defecto min(w,h)*0.5)
    scaleX = 1,
    scaleY = 1,
    rotation = 0,
    zIndex = 8,
    visible = true,
    spriteKey = "part_placa_izq",
    dragResponse = 0.28,    -- factor de arrastre al recibir interacción continua
    softness = 0.0,         -- acolchado/compresión (también admite alias "cushion")
    spring = { k = 165, damping = 12, mass = 1.0, maxOffset = 70, maxSpeed = 4000 }
})

entity:addPart(placa)
```

### 4.2 Tipos de anclaje jerárquico

El módulo `Entity:updatePartsOrdered(dt)` actualiza automáticamente las piezas en orden topológico (padres antes que hijos, con guardia ante ciclos):

- **Acoplada a la entidad (`attachMode = "entity"`):**
  ```lua
  part:attachToEntity(followFactor, entity, keepWorldPos)
  ```
  - `followFactor = 1.0`: sigue el 100% del desplazamiento de la entidad desde su punto de reposo (`entity:getWorldPosition()` - `entity:getRestPosition()`).
  - `followFactor = 0.05`: movimiento mínimo respecto a la entidad (útil para cavidades estables).
- **Acoplada a otra pieza (`attachMode = "part"`):**
  ```lua
  satelite:attachToPart("placa_izq", 1.0, false, entity)
  ```
  - Si `keepWorldPos == false`, usa `parentPos + offsetX/Y` (reubica relativo al padre).
  - Si `keepWorldPos == true`, conserva la posición actual guardando `anchorRefX/Y` y sigue deltas futuros multiplicados por `followFactor`.
- **Libre (`attachMode = "free"`):**
  ```lua
  satelite:detach()
  ```

### 4.3 Mutación en caliente de piezas

Cualquier propiedad puede modificarse en tiempo de ejecución sin reconstruir la escena:

- Geometría y capa: `setPosition(bx, by)`, `setOffset(ox, oy)`, `setSize(w, h)`, `setScale(sx, sy)`, `setRotation(rad)`, `setVisible(bool)`, `setZIndex(z)`.
- Física y seguimiento: `setPhysics({ k = ..., damping = ..., mass = ..., maxOffset = ..., maxSpeed = ..., dragResponse = ... })`, `setFollowFactor(factor)`, `impulse(ix, iy)`.
- Suavidad (*cushion*): `setSoftness(value)` o `setSoftness(value, subRegionId)` para una subzona concreta.

### 4.4 Objetos de doble textura y cavidades con límites

Para crear un objeto donde la mano puede introducir los dedos quedando **entre** una textura trasera (`backSpriteKey`) y una tapa frontal (`frontSpriteKey`) que pasa por encima al entrar:

1. Configura `backSpriteKey` + `frontSpriteKey` (y opcionalmente `frontSpriteOpts`, `frontOffsetX`, `frontOffsetY`, así como `closedSpriteKey` / `closedSpriteOpts` / `closedOffsetX` / `closedOffsetY` para la variación cerrada cuando los dedos están fuera) en `PartObject.new`.
2. Define una subzona de borde (`role = "border"`) y una subzona de cavidad (`role = "cavity"`) con `part:addSubRegion(def)`:

```lua
capsula:addSubRegion({
    id = "exterior",
    role = "border",
    shape = "ring",
    offsetX = 0, offsetY = 0,
    innerRx = 62, innerRy = 44,
    outerRx = 114, outerRy = 78,
    closedTextureEnabled = true    -- activa la textura cerrada (closedSpriteKey) mientras los dedos están fuera
})

capsula:addSubRegion({
    id = "interior",
    role = "cavity",
    shape = "ellipse",
    offsetX = 0, offsetY = 2,
    rx = 62, ry = 44,
    entryAxis = { x = 0, y = -1 }, -- vector de avance hacia el fondo (arriba = -Y)
    maxDepth = 0.68,               -- tope configurable [0.12 .. 1.0]
    wallHalfWidth = 46,            -- ancho lateral permitido antes de bloquear
    exitMargin = 10,               -- margen inferior por el que la mano puede salir
    enterMargin = 40,              -- margen en 'y' (a lo largo de entryAxis) desde la entrada para poder iniciar el ingreso
    minLockFingers = 1,            -- mínimo de dedos extendidos requeridos para entrar y bloquear dentro
    maxLockFingers = 2,            -- máximo de dedos extendidos permitidos para entrar y bloquear dentro (nil = sin límite)
    fingerEntryModes = {           -- aliases: fingerModes | entryFingers | allowedFingers
        q = "alone",               -- "alone": solo puede entrar este dedo en solitario
        w = "within",              -- "within": puede entrar solo o acompañado por otros "within" (hasta maxLockFingers)
        e = "within",
        r = "within",
        t = "none"                 -- "none": este dedo no puede entrar nunca (ni solo ni acompañado)
    },
    blockLateralExit = true,       -- impide salir por los lados mientras hay bloqueo
    constrainEntry = true,         -- activa contención física y anti-tuneleo por la boca
    softness = 0.55                -- cedencia elástica en el fondo/paredes si es > 0
})
```

#### Variables clave de acceso, textura cerrada y control de cavidad

| Variable | Dónde se define | Por defecto | Qué hace |
| --- | --- | --- | --- |
| `enterMargin` | `addSubRegion` (`cavity`) | `nil` (sin límite extra) | Pertenece a la subregión `"cavity"`. Distancia en píxeles locales desde la boca de entrada (línea verde) a lo largo de `entryAxis` dentro de la cual los dedos pueden **iniciar** el ingreso. Si el contacto comienza más allá de ese margen, el bloqueo no se activa; una vez dentro, los dedos pueden continuar libremente hasta el tope `maxDepth`. En modo debug (`F1`) se dibuja como una **línea horizontal amarilla**. |
| `closedSpriteKey` | `PartObject.new` | `nil` | Variación de textura (alias `outsideSpriteKey`, acompañada de `closedSpriteOpts`, `closedOffsetX`, `closedOffsetY` o `"cavity_closed"`) que reemplaza al aspecto abierto solo cuando los dedos están **fuera** (`overlayActive == false`) y una subregión `"border"` tiene activa su bandera `closedTextureEnabled`. |
| `closedTextureEnabled` | `addSubRegion` (`border`) | `false` | Activa o desactiva desde la subregión `"border"` el uso de `closedSpriteKey` cuando no hay dedos dentro (alias `useClosedTexture`). Al crear la subregión `"border"`, se adjuntan en ella las funciones `setClosedTextureEnabled(bool)`, `toggleClosedTexture()` e `isClosedTextureEnabled()`. |
| `minLockFingers` | `addSubRegion` (`cavity`) | `1` | Cantidad mínima de dedos extendidos requerida para entrar y mantener el bloqueo dentro de la cavidad. |
| `maxLockFingers` | `addSubRegion` (`cavity`) | `nil` (ilimitado) | Cantidad máxima de dedos extendidos permitidos para entrar y mantener el bloqueo. Si la mano extiende más dedos que `maxLockFingers`, no puede entrar (y si ya estaba dentro, se libera el bloqueo). Pasar `false` en `setCavityLimits` elimina el límite. |
| `fingerEntryModes` | `addSubRegion` (`cavity`) | `nil` (todos `"within"`) | Tabla que define la regla por dedo usando su clave canónica (`"q"`, `"w"`, `"e"`, `"r"`, `"t"`) o índice (`1..5`). Valores permitidos: `"alone"` (solo puede entrar ese dedo solo; falla si hay >1 dedo extendido), `"within"` (puede entrar solo o junto con otros `"within"` respetando `maxLockFingers`) y `"none"` (nunca puede entrar). Cualquier dedo omitido asume `"within"`. Acepta aliases `fingerModes`, `entryFingers` y `allowedFingers`. |

- Cuando `Interactions:applyConstraints` bloquea la mano dentro de una subzona `cavity`, llama internamente a `part:setOverlayActive(true)`, desactivando automáticamente la textura cerrada mientras haya dedos dentro.
- Al final del dibujo, `entity:drawForeground(debugMode)` dibuja `part:drawOverlay(...)` por encima de `hand:draw(...)` para las piezas con `overlayActive == true`.
- **API en caliente para cavidades y textura cerrada:**
  - En la subregión `"border"`: `border:setClosedTextureEnabled(bool)`, `border:toggleClosedTexture()`, `border:isClosedTextureEnabled()`.
  - En la pieza (`PartObject`): `capsula:setClosedSprite(key, opts, ox, oy)`, `capsula:setBorderClosedTextureEnabled(bool, subRegionId)`, `capsula:toggleBorderClosedTexture(subRegionId)`, `capsula:isBorderClosedTextureEnabled(subRegionId)` y `capsula:isClosedTextureActive()`.
  - `capsula:setCavityLimits("interior", { maxDepth = 0.42, wallHalfWidth = 34, enterMargin = 32, minLockFingers = 1, maxLockFingers = 2, fingerEntryModes = { ... } })` (usar `false` en `enterMargin`, `maxLockFingers` o `fingerEntryModes` limpia la restricción).
  - `capsula:getCavityLimits("interior")`: devuelve tabla con los límites actuales (`maxDepth`, `wallHalfWidth`, `exitMargin`, `enterMargin`, `entryAxis`, `minLockFingers`, `maxLockFingers`, `fingerEntryModes`, `blockLateralExit`, `constrainEntry`).
  - `capsula:setEnterMargin(margin, subRegionId)` y `capsula:getCavityEnterMargin(subRegion)`.
  - `capsula:canFingersEnterCavity(hand, subRegion)`: devuelve `(allowed, reason)` evaluando `minLockFingers`, `maxLockFingers` y `fingerEntryModes`.
  - `capsula:isWithinCavityEnterMargin(wx, wy, subRegion)`: comprueba si un punto en mundo está dentro de la zona de inicio permitida por `enterMargin`.

---

## 5. Malla corporal y nodos guía ([src/motor/body_mesh.lua](src/motor/body_mesh.lua))

`BodyMesh` proporciona el contorno deformable del torso y los nodos circulares contra los que colisionan o se atoran las telas y sobre los que se anclan extremidades.

```lua
local bodyMesh = BodyMesh.new({
    id = "torso_mesh",
    entity = entity,
    width = 244,
    height = 268,
    zIndex = 3,
    visible = true,
    drawSprite = true,                       -- false oculta el sprite/placeholder del torso (útil si Entity:drawBody dibuja el polígono azul)

    -- Modos independientes de colisión contra telas
    useCircleColliders = true,               -- colisión contra el radio circular de cada nodo guía
    usePolygonNodeColliders = true,          -- colisión contra el polígono cerrado formado por el contorno de nodos
    contourOrder = nil,                      -- opcional: lista ordenada de IDs de nodos para el polígono de contorno

    -- Física blanda de nodos (resortes e inercia)
    softPhysicsEnabled = true,               -- activa/congela los resortes blandos de los nodos guía
    springK = 190,                           -- rigidez global (alias: k)
    springDamping = 13,                      -- amortiguamiento global (alias: damping)
    springMass = 0.9,                        -- masa global (alias: mass)
    maxBounceOffset = 22,                    -- desplazamiento máximo de rebote (alias: maxOffset)
    inertiaScale = 0.10,                     -- cuánta aceleración de la entidad se transfiere como inercia a los nodos blandos
    zonePhysics = {                          -- overrides opcionales por ID de nodo o lado ("a", "b", "center")
        chest_l = { k = 165, damping = 10, maxOffset = 26 },
        chest_r = { k = 165, damping = 10, maxOffset = 26 }
    },

    -- Textura y shader GLSL de deformación visual
    spriteKey = "body_mesh_base",
    shader = BodyMesh.getSoftDeformShader(), -- opcional (se compila y cachea una vez)
    shaderEnabled = true,
    deformEnabled = true,                    -- habilita deformación UV por shader (en conjunto con shaderEnabled)
    deformAmplitude = 1.0,                   -- intensidad de desplazamiento lateral en el shader
    bulgeAmplitude = 1.0,                    -- intensidad de abombamiento en el shader
    maxUvDeform = 0.25                       -- límite de desplazamiento UV [0.02 .. 0.45]
})
```

### Variables y API en caliente de `BodyMesh`

- **Colisionadores independientes:** `useCircleColliders` y `usePolygonNodeColliders` permiten alternar entre círculos individuales por nodo, polígono cerrado de contorno o ambos simultáneamente. En caliente: `setUseCircleColliders(bool)`, `getUseCircleColliders()`, `setUsePolygonNodeColliders(bool)`, `getUsePolygonNodeColliders()` y `setColliderModes(useCircles, usePolygon)`.
- **Dibujo sin doble capa (`drawSprite`):** cuando `entity:setBodyMesh(bodyMesh)` está activo y no existe un PNG `body_mesh_base.png` en disco, configurar `drawSprite = Assets.hasTexture("body_mesh_base")` evita superponer el placeholder de `BodyMesh` encima del polígono azul dibujado por `Entity:drawBody()`.
- **Física blanda y shader en caliente:**
  - `bodyMesh:setSoftPhysicsConfig(opts, filter)`: ajusta `enabled`/`softPhysicsEnabled`, `k`/`stiffness`, `damping`, `mass`, `maxOffset`/`maxBounceOffset`, `inertiaScale` o `soft` globalmente o filtrando por ID de nodo / lado (`"a"`, `"b"`, `"center"`).
  - `bodyMesh:setTextureDeformation(opts)`: acepta un booleano o tabla `{ enabled, amplitude / deformAmplitude, bulgeAmplitude, maxUvDeform }` para ajustar la deformación visual en tiempo real.

### Nodos guía por defecto (`DEFAULT_NODES`)

Si no pasas `opts.nodes`, se crean estos 10 nodos relativos a `(entity.baseX, entity.baseY)`:

| `id`         | `offsetX`, `offsetY` | `radius`      | `snagFriction` | `pinCloth` | `side`     | `soft`  |
| ---          | ---                  | ---           |  ---           |       ---  | ---        | ---     |
| `neck`       | `0, -108`            | `22`          | `0.20`         | `false`    | `"center"` | `false` |
| `shoulder_r` | `96, -70`            | `28`          | `0.85`         | `true`     | `"a"`      | `true`  |
| `chest_r`    | `78, -12`            | `32`          | `0.45`         | `false`    | `"a"`      | `true`  |
| `waist_r`    | `64, 38`             | `28`          | `0.35`         | `false`    | `"a"`      | `true`  |
| `hip_r`      | `98, 82`             | `36`          | `0.78`         | `true`     | `"a"`      | `true`  |
| `pelvis`     | `0, 104`             | `34`          | `0.50`         | `false`    | `"center"` | `false` |
| `hip_l`      | `-98, 82`            | `36`          | `0.78`         | `true`     | `"b"`      | `true`  |
| `waist_l`    | `-64, 38`            | `28`          | `0.35`         | `false`    | `"b"`      | `true`  |
| `chest_l`    | `-78, -12`           | `32`          | `0.45`         | `false`    | `"b"`      | `true`  |
| `shoulder_l` | `-96, -70`           | `28`          | `0.85`         | `true`     | `"b"`      | `true`  |

Puedes agregar nodos extra con `bodyMesh:addNode({ id = "...", offsetX = ..., offsetY = ..., radius = ..., snagFriction = ..., pinCloth = ..., side = "a"|"b"|"center", soft = true, k = 190, damping = 13, mass = 0.9, maxOffset = 22 })`, y aplicar impulsos direccionales por lado con `bodyMesh:impulse(ix, iy, sideFilter)`.

---

## 6. Extremidades articuladas ([src/motor/limbs.lua](src/motor/limbs.lua))

Cada extremidad combina un **esqueleto rígido de longitud fija por segmento**, **pivotes con resortes angulares (`angleSpring`)** y **dos masas blandas laterales independientes (`sideASpring` y `sideBSpring`)** con escala asimétrica.

```lua
local limb = Limb.new({
    id = "ext_izq",
    label = "Extremidad Izquierda",
    zIndex = 12,
    anchorNodeId = "hip_l",   -- se ancla al nodo del BodyMesh (o usa x/baseX si es nil)
    anchorOffsetX = -10,
    anchorOffsetY = 6,
    followFactor = 1.0,
    multiTextureEnabled = true,
    shader = BodyMesh.getSoftDeformShader(),
    shaderEnabled = true,
    transitionDuration = 0.16, -- duración por defecto al cambiar variante con setSegmentPoseVariant
    segments = {
        {
            id = "superior",
            length = 112,
            restAngle = math.pi * 0.64,
            minAngle = -1.25,     -- relativo a restAngle en el segmento 1
            maxAngle = 1.25,
            k = 128, damping = 9.5,
            inertiaCoupling = 0.42,    -- acoplamiento inercial desde el movimiento de la entidad
            offsetX = 0,               -- desplazamiento de la base del segmento respecto a su articulación entrante
            offsetY = 0,
            pivotOffsetX = 0,          -- desplazamiento del pivote de salida hacia el siguiente segmento
            pivotOffsetY = 0,
            localOffset = true,        -- true = offsets rotan con el marco local del hueso; false = píxeles en mundo XY
            baseWidth = 42,
            sideAScale = 1.52,    -- asimetría lado A (ej. volumen mayor)
            sideBScale = 0.80,    -- asimetría lado B
            massK = 140, massDamping = 7.0, maxMassOffset = 22,
            massSensitivity = 0.14,    -- sensibilidad de las masas laterales a la velocidad del segmento
            textures = {          -- tabla unificada por variante: textura + rotación + offsets de pivote/hitbox
                single = { texture = "arm_single", rotation = math.pi * 0.64, pivotOffsetX = 0,  pivotOffsetY = 0,   pivotOffX = 0, pivotOffY = 0 },
                front  = { texture = "arm_front",  rotation = math.pi * 0.64, pivotOffsetX = -4, pivotOffsetY = -8,  pivotOffX = 2, pivotOffY = -4, endHitboxes = { start = { radiusOffset = 2 } } },
                angled = { texture = "arm_angled", rotation = math.pi * 0.82, pivotOffsetX = 6,  pivotOffsetY = -6,  pivotOffX = -6, pivotOffY = 3, endHitboxes = { ["end"] = { localOffsetX = 4, radiusOffset = 3 } } },
                side   = { texture = "arm_side",   rotation = math.pi * 1.05, pivotOffsetX = 12, pivotOffsetY = -12, pivotOffX = -10, pivotOffY = -6 },
                smear  = { texture = "arm_smear" } -- exclusivo para transiciones activas de variante
            }
        },
        {
            id = "inferior",
            length = 96,
            restAngle = -0.34,    -- ángulo relativo al segmento padre
            minAngle = -1.45,
            maxAngle = 1.45,
            k = 152, damping = 10.2,
            offsetX = 4,               -- ejemplo de ajuste fino de encaje en codo/rodilla
            offsetY = -3,
            pivotOffsetX = 0,
            pivotOffsetY = 0,
            localOffset = true,
            baseWidth = 30,
            sideAScale = 1.15,
            sideBScale = 0.88,
            massK = 165, massDamping = 7.8, maxMassOffset = 18,
            endHitboxes = {            -- configuración por extremo circular ("start" / "end")
                start = { localOffsetX = 0, localOffsetY = 0, worldOffsetX = 0, worldOffsetY = 0, radiusOffset = 0 },
                ["end"] = { localOffsetX = 0, localOffsetY = 4, worldOffsetX = 0, worldOffsetY = 0, radiusOffset = 6 }
            }
        }
    }
})
```

### Offsets por segmento, hitboxes por extremo y API en vivo

| Variable de segmento | Por defecto | Qué hace |
| --- | --- | --- |
| `offsetX`, `offsetY` | `0`, `0` | Desplaza el punto inicial del segmento (`x0, y0`) respecto a la articulación entrante (`jointInX, jointInY`) sin alterar el ángulo del pivote. Se propaga automáticamente a la punta (`x1, y1`), los segmentos hijos, las cápsulas de colisión con telas, las masas blandas laterales, el *smear* y el shader. |
| `pivotOffsetX`, `pivotOffsetY` | `0`, `0` | Desplaza el pivote de salida (`endPivotX, endPivotY`) desde la punta del segmento hacia el siguiente segmento de la cadena, ideal para calibrar encajes de hombros, codos, caderas o rodillas. |
| `localOffset` | `true` | Si es `true`, `offsetX/Y` y `pivotOffsetX/Y` se expresan en el marco local rotado con el hueso padre/segmento; si es `false`, se aplican en coordenadas absolutas de mundo XY. |
| `endHitboxes` | `{ start = {...}, ["end"] = {...} }` | Configura por cada extremo circular (`start`/`base` y `end`/`tip`) los offsets locales rotados con el hueso (`localOffsetX`, `localOffsetY`), offsets globales en escena (`worldOffsetX`, `worldOffsetY`), desplazamiento de tamaño (`radiusOffset`, limitado para que el radio efectivo `math.max(0, baseRadius + radiusOffset)` nunca sea negativo) y opcionalmente `baseRadius`. |
| `textures.<var>` | `{ texture=..., rotation=..., ... }` | Tabla unificada por variante (`single`, `front`, `angled`, `side`, `smear`) que agrupa: clave de textura (`texture`), rotación asociada (`rotation`/`angle`), offset del punto de pivote sobre el que rota el segmento (`pivotOffsetX`, `pivotOffsetY`, rotado siempre con el ángulo propio `worldAngle` del segmento alrededor de `rotPivotX/Y`), offset de posición **global** del propio pivote en coordenadas XY de escena (`pivotOffX`, `pivotOffY`) y offsets de posición/tamaño de la hitbox circular en extremos según la animación (`endHitboxes = { start = {...}, ["end"] = {...} }`). |
| `variantAngles` / `variantPivotOffsets` / `variantWorldPivotOffsets` / `variantEndHitboxes` | `{...}` | Alias alternativos opcionales a nivel de segmento (se recomienda compactar todo en `textures.<var>`). |
| `inertiaCoupling` | `0.42` | Factor de par inercial inducido sobre el resorte angular cuando se mueve el ancla de la extremidad. |
| `massSensitivity` | `0.14` | Intensidad con la que la velocidad lineal y angular del segmento excita las masas blandas laterales (`sideASpring` / `sideBSpring`). |

Métodos en tiempo real:
- `limb:setEndHitboxConfig(segIdx, endName, cfg)`: actualiza en caliente `localOffsetX`, `localOffsetY`, `worldOffsetX`, `worldOffsetY`, `radiusOffset` o `baseRadius` en el extremo `"start"`, `"end"` o `"both"` (también acepta tabla `{ start = ..., ["end"] = ... }`).
- `limb:getEndHitboxConfig(segIdx, endName)` / `limb:getEndHitbox(segIdx, endName)` / `limb:getEndHitboxes()`: lee la configuración editable o la hitbox circular ya resuelta en mundo con su radio efectivo.
- `limb:setSegmentOffset(segIdx, ox, oy, localOffset)`: actualiza `offsetX`, `offsetY` (y opcionalmente `localOffset`) en caliente y resincroniza la cinemática sin picos falsos de velocidad.
- `limb:setSegmentPivotOffset(segIdx, pox, poy, localOffset)`: actualiza `pivotOffsetX`, `pivotOffsetY` en caliente propagando el cambio a los segmentos siguientes.
- `limb:setSegmentLocalOffset(segIdx, isLocal)`: alterna entre modo local (`true`) y mundo (`false`) para un segmento.
- `limb:getSegmentOffset(segIdx)`: devuelve `offsetX, offsetY, localOffset, pivotOffsetX, pivotOffsetY` (y `limb:getSegmentState(segIdx)` incluye además `jointInX/Y`, `endPivotX/Y`, `pivotOffX/Y` y `activeVariantEndHitboxes`).
- `limb:setSegmentVariantConfig(segRef, variant, cfgOrAngle)` / `limb:setSegmentVariantPivotOffset(...)` / `limb:setSegmentVariantWorldPivotOffset(...)` / `limb:setSegmentVariantEndHitboxConfig(...)`: configura en caliente textura, rotación, `pivotOffsetX/Y`, `pivotOffX/Y` global o `endHitboxes` de `"single"`, `"front"`, `"angled"` o `"side"`.
- `limb:setSegmentPoseVariant(segRef, variant, transitionConfig)` (o `Limb.setSegmentPoseVariant(limb, segRef, variant, transitionConfig)`): inicia el cambio hacia `"single"`, `"front"`, `"angled"` o `"side"` aplicando e interpolando conjuntamente su rotación, `pivotOffsetX/Y`, `pivotOffX/Y` global y `endHitboxes` de animación. Si `duration > 0`, muestra `smear` **únicamente** durante el trayecto mientras actualiza cadena hija, hitboxes, carne y tela; al terminar (o de inmediato si `duration == 0`) desactiva `smear` y deja aplicada la textura y pose destino.
- `limb:isTransitioning(segRef)` / `limb:isSmearActive(segRef)`: consultan si hay una transición activa o si `smear` está visible exclusivamente por una transición en curso (movimientos rápidos, impulsos o `swingBurst` **nunca** activan `smear`).
- `limb:setMultiTextureEnabled(bool)`: conmuta entre variantes de pose (`front`, `angled`, `side`) y textura única (`single`).
- `limb:setSegmentAsymmetry(segIdx, sideAScale, sideBScale)`: ajusta volumen asimétrico en caliente.
- `limb:setTargetAngle(segIdx, angle)`: cambia el ángulo objetivo del pivote (acotado entre `minAngle` y `maxAngle`).
- `limb:impulse(segIdx, angularImpulse, massImpulseX, massImpulseY)`: aplica impulso angular y de masa lateral.
- `limb:swingBurst(angImp1, angImp2)`: sacudida combinada del hueso y masas laterales (sin activar `smear`).

---

## 7. Sistema de telas y control de nodos/segmentos ([src/motor/cloth.lua](src/motor/cloth.lua))

Las telas utilizan integración Verlet **sin gravedad** (la prenda conserva su posición al soltarse) con restricciones estructurales (`struct`) y opcionales de cizalla (`shear`).

### 7.1 Creación y parámetros de `Cloth.new(opts)`

```lua
local prenda = Cloth.new({
    id = "prenda_superior",
    label = "Prenda Superior",
    x = 640, y = 308,          -- centro inicial antes de applyDrapeAnchors
    cols = 7, rows = 6,        -- cuadrícula de nodos (mínimo 2x2)
    width = 186, height = 100,
    zIndex = 13,

    -- Dinámica de malla (sin gravedad)
    damping = 0.95,            -- [0.80 .. 0.999]
    airDrag = 2.2,             -- frenado en aire (lineal y rotacional) cuando no está apoyada ni agarrada (s⁻¹)
    surfaceFriction = 8.5,     -- fricción en superficies/colisionadores (lineal y rotacional) (s⁻¹)
    angularDrag = nil,         -- opcional: override del frenado rotacional en aire (si es nil hereda airDrag)
    angularSurfaceFriction = nil, -- opcional: override de fricción rotacional en superficie (si es nil hereda surfaceFriction)
    stopThreshold = 8.0,       -- umbral de velocidad por debajo del cual el nodo corta exactamente a 0 (alias: minVelocity)
    angularStopThreshold = nil,-- opcional: umbral angular (rad/s) de corte a 0 (si es nil se deriva de stopThreshold)
    stiffness = 0.88,          -- [0.10 .. 1.0]
    elasticity = 0.40,         -- [0.0 .. 1.0] (influye en acumulación de esfuerzo al soltar atoro)
    iterations = 6,            -- iteraciones acopladas del solver
    nodeRadius = 5,            -- radio físico por nodo colisionable
    segmentRadius = 4,         -- radio físico por segmento colisionable
    enableShear = true,        -- enlaces diagonales anti-colapso

    -- Plantilla / silueta no rectangular opcional (ver sección 7.3)
    shape = nil,               -- nombre de plantilla en assets/cloths/<nombre>.lua (también admite shapeDef o layout inline)
    rowWidths = nil,           -- multiplicadores horizontales por fila (ej. { 0.88, 0.94, 1.08 })
    nodeOffsets = nil,         -- tabla ["col,row"] = { dx, dy } o función para moldear nodos puntuales
    customLinks = nil,         -- enlaces extra entre nodos activos
    disabledLinks = nil,       -- enlaces omitidos por clave ["c1,r1-c2,r2"] = true
    linkFilter = nil,          -- función opcional (a, b, kind, orientation, cols, rows) -> boolean

    -- Colisión y atoro granular al nacer (ver secciones 7.4 y 7.5)
    defaultNodeCollision = false,
    nodeCollisionMap = { ... },
    defaultNodeSnaggable = true, -- habilita/deshabilita si los nodos pueden engancharse por defecto
    nodeSnagMap = nil,           -- mapa o función granular por nodo para permitir/impedir atoros
    defaultSegmentCollision = false,
    segmentCollisionMap = { ... },

    -- Límite elástico vs rasgado
    breakable = false,         -- false = estira hasta maxStretchRatio / maxStretchFactor sin romperse
    maxStretchRatio = 1.70,    -- elongación máxima cuando breakable = false (alias: maxStretchFactor)
    tearThreshold = 1.85,      -- elongación de rotura cuando breakable = true

    -- Sistema de atoros ("snag") liberables
    snagEnabled = true,
    snagFrictionThreshold = 0.55,
    snagReleaseEffort = 1.15,  -- esfuerzo necesario para zafarse ("effort")
    snagSnapForce = 125,
    snagSlipDistance = 24,     -- deslizamiento tangencial para zafarse ("guided_slide")
    snagCooldown = 0.45,

    -- Agarre con la mano y reacción bilateral
    grabRadius = 40,
    grabRequireContracted = false,    -- false = exige dedos extendidos; true = exige dedos contraídos (mutuamente excluyente)
    grabMinExtendedFingers = 1,       -- mínimo de dedos extendidos cuando grabRequireContracted == false (alias: grabMinFingers)
    grabMinContractedFingers = 1,     -- mínimo de dedos contraídos cuando grabRequireContracted == true (alias: grabMinClosedFingers)
    grabStrength = 0.78,
    reactionForce = 0.42,      -- fuerza de empuje de retorno hacia BodyMesh/Part/Limb

    -- Anclajes iniciales sobre nodos del BodyMesh
    drapeAnchors = {
        { col = 1, row = 1, bodyNodeId = "shoulder_l", offsetX = 0, offsetY = -30, effortMultiplier = 1.0, nx = -0.8, ny = -0.6 },
        { col = 7, row = 1, bodyNodeId = "shoulder_r", offsetX = 0, offsetY = -30, effortMultiplier = 1.0, nx = 0.8,  ny = -0.6 }
    },

    -- Textura o color procedural
    spriteKey = "cloth_superior",
    useTexture = true,
    color = { 0.22, 0.42, 0.66, 0.90 },
    borderColor = { 0.56, 0.84, 1.0, 0.95 },

    -- Humedad y oscurecimiento sin manchas opacas encima
    wetDarkenFactor = 0.48,    -- cuánto oscurece al mojarse [0.0 .. 0.85]
    wetnessGain = 0.55,        -- ganancia de humedad por impacto de gota
    dryRate = 0.0,             -- tasa de secado por segundo (0 = permanece mojada)
    wetSpread = 1.35,          -- radio multiplicador de difusión entre nodos cercanos
    wetShaderEnabled = true,   -- usa shader de oscurecimiento por vértice/textura

    -- Callbacks
    onStretch = function(ev) end,
    onSlide = function(ev) end,
    onSnag = function(ev) end,
    onUnsnag = function(ev) end,   -- ev.reason: "effort" | "guided_slide" | "tear" | "manual"
    onTear = function(ev) end,
    onClearBody = function(ev) end
})

-- Obligatorio si definiste drapeAnchors:
prenda:applyDrapeAnchors(bodyMesh)
-- Ajuste en vivo de frenado en aire / fricción / corte a cero:
-- prenda:setMotionConfig({ airDrag = 4.0, surfaceFriction = 10.0, stopThreshold = 8.0 })
-- prenda:getMotionConfig(), prenda:getMaxNodeSpeed(), prenda:isAtRest()
```

> [!IMPORTANT]
> `applyDrapeAnchors(bodyMesh)` alinea linealmente toda la cuadrícula entre los dos anclajes extremos antes de fijar las esquinas (`snag`) y activa `drapeSettleTime = 0.20`s para que el tejido repose sin disparar falsos rasgados al aparecer. Cuando resetees prendas con `cloth:reset(bodyMesh)`, vuelve a ejecutar este ajuste automáticamente.

---

### 7.2 Cómo establecer la posición inicial de la tela

Al construir la malla en [`Cloth:buildGrid`](src/motor/cloth.lua#L1494-L1764), existen **tres formas** de fijar dónde aparece cada nodo de la tela al iniciar la escena (o al reiniciarla con `cloth:reset(bodyMesh)`):

#### Opción A: Posición libre por centro y tamaño (`x`, `y`, `width`, `height`, sin `drapeAnchors`)

Si no defines `drapeAnchors`, la cuadrícula nace centrada exactamente alrededor de `(x, y)` (internamente `spawnX = opts.x or 640`, `spawnY = opts.y or 300`):

```lua
local left = self.spawnX - self.width * 0.5
local top  = self.spawnY - self.height * 0.5
local dx   = self.width / (self.cols - 1)
local dy   = self.height / (self.rows - 1)
-- Cada nodo (col, row) queda en: (left + (col - 1) * dx, top + (row - 1) * dy)
```

- Como el simulador opera **sin gravedad**, una tela sin anclajes permanece exactamente en ese rectángulo inicial desde `(x - width/2, y - height/2)` hasta `(x + width/2, y + height/2)` hasta que la mano, una parte móvil, una extremidad o el `BodyMesh` la empujen.
- Para reubicar su posición de reposo antes de un reinicio:
  ```lua
  prenda.spawnX = 640
  prenda.spawnY = 410
  prenda:reset() -- reconstruye la cuadrícula centrada en (spawnX, spawnY)
  ```

#### Opción B: Posición acoplada al cuerpo con `drapeAnchors` + `applyDrapeAnchors(bodyMesh)`

Cuando la tela debe nacer colocada sobre el `BodyMesh`, añade `drapeAnchors` en `Cloth.new` y ejecuta `prenda:applyDrapeAnchors(bodyMesh)` justo después. [`Cloth:applyDrapeAnchors`](src/motor/cloth.lua#L1766-L1846) evalúa la posición mundial actual de cada `bodyNodeId` mediante `bodyMesh:getNodeWorldPosition(bodyNodeId)` y suma `offsetX`, `offsetY`:

```lua
local prenda = Cloth.new({
    id = "prenda_superior",
    x = 640, y = 308,          -- respaldo si falla o falta bodyMesh
    cols = 7, rows = 6,
    width = 186, height = 100,
    drapeAnchors = {
        { col = 1, row = 1, bodyNodeId = "shoulder_l", offsetX = -14, offsetY = -28, effortMultiplier = 1.0, nx = -0.8, ny = -0.6 },
        { col = 7, row = 1, bodyNodeId = "shoulder_r", offsetX = 14,  offsetY = -28, effortMultiplier = 1.0, nx = 0.8,  ny = -0.6 }
    }
})
prenda:applyDrapeAnchors(bodyMesh)
```

Comportamiento exacto según la cantidad de anclajes:
- **Con 2 o más anclajes:** los ordena de menor a mayor `col`, toma el primer y último anclaje como extremos y **reemplaza la posición inicial de toda la cuadrícula** (sobrescribe `x` y `width` horizontales) interpolando linealmente entre ambos extremos y manteniendo el paso vertical `rowStep = height / (rows - 1)`:
  - `gx = leftA.ax + spanX * t`, `gy = leftA.ay + spanY * t + (row - 1) * rowStep` (con `t = (col - leftA.anc.col) / colSpan`).
  - Recalcula `link.restLength` de todos los enlaces para que la tela arranque sin tensión (`strain = 1.0`).
- **Con 1 solo anclaje:** el resto de los nodos conserva las coordenadas calculadas con `x`, `y`, `width`, `height`, y únicamente el nodo indicado pasa al punto resuelto del anclaje.
- **Sujeción inicial y estabilización:** cada anclaje se fija como un *snag* silencioso (`silent = true`, no requiere `node.collidable == true`) y activa `drapeSettleTime = 0.20` s para estabilizar sin disparar eventos falsos.
- Aunque `needsDrapeSync = true` vuelve a sincronizar en el primer `Cloth.updateAll`, llamar manualmente a `prenda:applyDrapeAnchors(bodyMesh)` tras instanciar garantiza que la tela ya esté en su sitio desde el primer `draw()`. Para reiniciar la prenda manteniendo sus anclajes, usa `prenda:reset(bodyMesh)`.

> [!TIP]
> Para mover una prenda anclada **más arriba, más abajo o hacia los lados** sin editar los nodos del `BodyMesh`, ajusta `offsetX` y `offsetY` dentro de cada entrada de `drapeAnchors`. Si el `BodyMesh` usa polígono cerrado (`usePolygonNodeColliders = true`), asegúrate de que los `offsetX`/`offsetY` de los extremos colisionables queden **fuera** del contorno del torso para evitar empujes iniciales bruscos.

#### Opción C: Posicionamiento manual nodo por nodo (traslación o forma personalizada)

Si necesitas desplazar la malla manualmente después de `Cloth.new(...)` o darle una silueta inicial no rectangular, actualiza también las copias internas de integración Verlet y del barrido anti-tuneleo (`oldX/Y`, `safeX/Y`, `iterX/Y`):

```lua
local function moverTelaCompleta(cloth, deltaX, deltaY)
    for _, n in ipairs(cloth.nodes) do
        n.x = n.x + deltaX
        n.y = n.y + deltaY
        n.oldX, n.oldY = n.x, n.y
        n.safeX, n.safeY = n.x, n.y
        n.iterX, n.iterY = n.x, n.y
    end
end
```

Si modificas la distancia relativa entre nodos individuales (y no solo una traslación rígida), recalcula `link.restLength = math.max(4, math.sqrt((link.b.x - link.a.x)^2 + (link.b.y - link.a.y)^2))` en `cloth.links` para que la tela no se contraiga ni se estire violentamente en el primer sub-paso.

---

### 7.3 Cómo crear y colocar una forma no rectangular a la tela (paso a paso)

Además de cuadrículas rectangulares uniformes, el motor permite definir **siluetas personalizadas** (con recortes, perfiles acampanados, mangas, escotes o refuerzos) mediante archivos Lua en `assets/cloths/` cargados por [`Cloth.loadShape`](src/motor/cloth.lua#L180-L237) (ver ejemplos reales en [assets/cloths/camiseta.lua](assets/cloths/camiseta.lua) y [assets/cloths/lampara.lua](assets/cloths/lampara.lua)).

#### Paso 1: Crear el archivo de plantilla en `assets/cloths/<nombre>.lua`

Crea un archivo Lua en `assets/cloths/` (por ejemplo `assets/cloths/mi_prenda.lua`) que devuelva una tabla con la definición de la silueta y sus parámetros físicos por defecto. Si la ruta no existe o tiene un error de sintaxis, `Cloth.new` **no detiene la ejecución**: registra `cloth.shapeFallbackUsed = true` y crea una cuadrícula rectangular de respaldo.

*(Puedes cambiar la carpeta base con `Cloth.setShapesBasePath("otra/ruta")` y limpiar caché tras editar en disco con `Cloth.clearShapeCache()`.)*

#### Paso 2: Recortar la silueta con la rejilla ASCII `layout`

Cada cadena dentro de `layout` representa una fila (de arriba hacia abajo) y cada símbolo no vacío representa una columna (de izquierda a derecha; los espacios entre caracteres son solo para legibilidad):

| Símbolo   | ¿Crea nodo?    | Colisión                      | Atoro (`snag`)                | Comportamiento especial                                                |
| ---       |        ---     |              ---              |              ---              |                                ---                                     |
| `.` o `_` | **No** (`nil`) |               —               |               —               | Recorta la celda (hueco de escote, axila o contorno exterior).         |
| `#`       | Sí             | Hereda `defaultNodeCollision` | Hereda `defaultNodeSnaggable` | Nodo estándar.                                                         |
| `C`       | Sí             | **Activa** (`true`)           | Normal (`1.0x`)               | Bordes y laterales colisionables.                                      |
| `N`       | Sí             | **Desactivada** (`false`)     | Desactivada                   | Zona interior suave que reposa sobre el torso sin rebotar.             |
| `S`       | Sí             | **Activa** (`true`)           | **Prioritaria (`2.0x`)**      | Esquinas o dobladillos candidatos a atorarse.                          |
| `X`       | Sí             | **Activa** (`true`)           | Desactivada (`false`)         | Colisiona y desliza sin engancharse nunca.                             |
| `A`       | Sí             | **Activa** (`true`)           | Normal                        | Genera un anclaje liberable automático (si no defines `drapeAnchors`). |
| `P`       | Sí             | **Activa** (`true`)           | Desactivada                   | Nodo fijado permanentemente en su posición inicial (`pinned = true`).  |

> [!NOTE]
> Cuando una celda de `2x2` tiene exactamente **3 nodos activos y 1 recorte `.`**, [`Cloth:buildGrid`](src/motor/cloth.lua#L1681-L1739) crea automáticamente un triángulo de borde (`triLinks`) y un enlace diagonal (`kind = "border"`), logrando hombros inclinados, escotes curvos y paredes acampanadas sin escalones.

#### Paso 3: Moldear proporciones con `rowWidths` y `nodeOffsets` (opcional)

- **`rowWidths`:** lista de multiplicadores horizontales por fila (de `1` a `rows`), ideal para siluetas cónicas o acampanadas (estrechas arriba y anchas abajo):
  ```lua
  rowWidths = { 0.88, 0.90, 1.04, 0.92, 1.02, 1.14 },
  ```
- **`nodeOffsets`:** tabla indexada por `"col,row"` con `{ dx, dy }` locales (o función `(col, row, u, v, x, y, w, h) -> dx, dy`) para afinar esquinas, tirantes o curvas. Para mantener simetría horizontal en una malla de `N` columnas, refleja cada columna `c` con `N + 1 - c` invirtiendo el signo de `dx`:
  ```lua
  nodeOffsets = {
      ["1,1"] = { 20, 2 },   ["1,2"] = { 20, 1 },
      ["8,1"] = { -20, 2 },  ["8,2"] = { -20, 1 }
  },
  ```

#### Paso 4: Configurar enlaces personalizados y colisión de bordes (opcional)

- **Colisión automática solo en el contorno exterior:** usa `segmentCollisionMap = { border = true }` (o `borderOnly = true`), o una función que evalúe `kind == "struct" or kind == "border"` y `isBorder`.
- **Refuerzos adicionales (`customLinks`):** une cualquier par de nodos activos con un enlace extra (por ejemplo, un aro superior rígido):
  ```lua
  customLinks = {
      { col1 = 3, row1 = 1, col2 = 5, row2 = 1, kind = "struct", collidable = true }
  },
  ```
- **Aberturas o cortes (`disabledLinks` / `linkFilter`):** omite enlaces concretos con `disabledLinks = { ["4,5-5,5"] = true }` o una función `linkFilter(a, b, kind, orientation, cols, rows) -> boolean`.

#### Paso 5: Plantilla completa de ejemplo (`assets/cloths/mi_prenda.lua`)

```lua
return {
    name = "mi_prenda",
    label = "Prenda Personalizada",
    layout = {
        " . . A C A . . ",
        " . C C N C C . ",
        " . C N N N C . ",
        " C N N N N N C ",
        " S C C C C C S ",
    },
    width = 166,
    height = 132,
    rowWidths = { 0.88, 0.92, 1.04, 0.96, 1.12 },
    defaultNodeCollision = false,
    defaultSegmentCollision = false,
    segmentCollisionMap = { border = true },
    damping = 0.94,
    stiffness = 0.90,
    breakable = true,
    tearThreshold = 1.74,
    color = { 0.62, 0.44, 0.22, 0.92 },
    borderColor = { 1.0, 0.84, 0.48, 0.96 }
}
```

#### Paso 6: Instanciarla en la escena

Pasa `shape = "mi_prenda"` en `Cloth.new(...)`. Cualquier opción que indiques en `Cloth.new` (como `x`, `y`, `zIndex`, `breakable`, `grabRequireContracted`, `drapeAnchors` o *callbacks*) **sobrescribe** el valor por defecto de la plantilla:

```lua
local prenda = Cloth.new({
    id = "mi_prenda",
    shape = "mi_prenda",     -- busca assets/cloths/mi_prenda.lua (o acepta shapeDef / layout inline)
    x = 980,
    y = 415,
    zIndex = 15,
    spriteKey = "cloth_mi_prenda",
    -- drapeAnchors = false, -- opcional: desactiva los anclajes automáticos generados por letras 'A'
    onTear = function(ev) end
})

-- Aplica los anclajes definidos en la plantilla (letras 'A' o drapeAnchors):
prenda:applyDrapeAnchors(self.bodyMesh)
```

> [!TIP]
> También puedes definir una forma *inline* sin crear archivo externo pasando `layout = { ... }` o `shapeDef = { ... }` directamente en `Cloth.new`.

#### Paso 7: Verificar la silueta y evitar deformaciones al iniciar

- Usa `F1` en tiempo de ejecución para inspeccionar nodos activos, bordes colisionables y anclajes, o consulta por código `prenda:getShapeInfo()` (`activeNodes`, `quadCount`, `triCount`, `fallbackUsed`) y `prenda:isCellActive(col, row)`.
- Para modificar estado de nodos en caliente tras crear una silueta, dispones de `setNodeCollision`, `setNodeSnaggable`, `isNodeSnaggable`, `setNodePinned` e `isNodePinned`.
- **Regla anti-deformación inicial:** asegúrate de que ningún nodo con colisión activa (`C`, `S`, `X`) nazca **dentro** del polígono de `BodyMesh`, de un `PartObject` (como `pendulo_izq`/`pendulo_der`) ni de una cápsula de `Limb`. Si un nodo interior queda encima del cuerpo o de una pieza, márcalo con `N` o amplía `width` / `nodeOffsets` para sacar los bordes colisionables del área ocupada.

---

### 7.4 Cómo activar y desactivar nodos de la tela (colisión y estado)

Cada nodo (`node`) nace con una bandera booleana `node.collidable` resuelta en [`Cloth:resolveNodeCollision`](src/motor/cloth.lua#L1285-L1314).

- **Si `node.collidable == true`:** el nodo evalúa barrido continuo (*swept CCD*), colisión dura y atoros contra `BodyMesh`, `PartObject` (excepto `"capsula_cavidad"`) y `Limb`. **Nunca** puede atravesar un obstáculo por fuerte o rápido que se jale.
- **Si `node.collidable == false`:** el nodo participa en la malla elástica (resortes, agarre con mano, dibujo del mesh), pero atraviesa libremente los colisionadores sin provocar rebotes ni saltos sobre el cuerpo.

#### Forma A: Configurar nodos al crear la tela (`defaultNodeCollision` + `nodeCollisionMap`)

`nodeCollisionMap` acepta **5 formatos distintos** (si un nodo no coincide con el mapa, hereda `defaultNodeCollision`, que por defecto es `true` salvo que indiques `false`):

1. **Función evaluadora `(col, row, idx, cols, rows) -> boolean`** (recomendada para patrones regulares):
   ```lua
   defaultNodeCollision = false,
   nodeCollisionMap = function(col, row, idx, cols, rows)
       -- Activa colisión solo en el dobladillo inferior y esquinas bajas
       return (row == rows) or (row >= rows - 1 and (col == 1 or col == cols))
   end
   ```
2. **Tabla por filas (`rows`) y/o columnas (`cols`):**
   ```lua
   defaultNodeCollision = false,
   nodeCollisionMap = {
       rows = { [1] = true, [6] = true }, -- fila 1 y fila 6 colisionan
       cols = { [1] = true, [7] = true }  -- columna 1 y 7 colisionan
   }
   ```
3. **Tabla por clave exacta `"col,row"`:**
   ```lua
   defaultNodeCollision = true,
   nodeCollisionMap = {
       ["3,2"] = false,
       ["4,2"] = false,
       ["5,2"] = false
   }
   ```
4. **Matriz 2D indexada por `[row][col]`:**
   ```lua
   defaultNodeCollision = false,
   nodeCollisionMap = {
       [6] = { [1] = true, [2] = true, [6] = true, [7] = true }
   }
   ```
5. **Tabla por índice lineal `idx = (row - 1) * cols + col`:**
   ```lua
   defaultNodeCollision = true,
   nodeCollisionMap = { [10] = false, [11] = false }
   ```

> [!NOTE]
> El orden de prioridad dentro de `nodeCollisionMap` cuando es tabla es: 1) `map[idx]`, 2) `map["col,row"]`, 3) `map[row][col]`, 4) `map.rows[row]`, 5) `map.cols[col]`, y finalmente `defaultNodeCollision`.

#### Forma B: Activar o desactivar nodos en tiempo de ejecución

```lua
-- Por coordenadas de rejilla (col, row):
prenda:setNodeCollision(4, 3, true)   -- activa colisión del nodo (col=4, row=3)
prenda:setNodeCollision(4, 3, false)  -- desactiva colisión del nodo (col=4, row=3)

-- Por índice lineal único (nodeIdx):
prenda:setNodeCollision(18, true)

-- Consultar estado e inventario:
local activo = prenda:isNodeCollidable(4, 3)     -- o prenda:isNodeCollidable(18)
local activos, total = prenda:getNodeCollisionCount()
```

#### Forma C: Fijar o liberar nodos puntuales (*snag* / desatorar)

Si necesitas clavar un nodo a un colisionador o liberarlo por código:

```lua
local n = prenda:getNode(1, 1)
-- addSnag(node, colliderId, colliderType, ax, ay, releaseEffort, nx, ny, silent)
-- Nota: si silent es false/nil, exige node.collidable == true
prenda:addSnag(n, "shoulder_l", "body", n.x, n.y, 1.5, -0.8, -0.6, false)

-- Liberar un nodo específico o todos:
prenda:unsnagNode(n, "manual", 0, 0)
prenda:releaseAllSnags("manual")
```

---

### 7.5 Cómo activar y desactivar segmentos (enlaces) de la tela

Cada enlace entre dos nodos (`link.a`, `link.b`) tiene `link.collidable` (por defecto `defaultSegmentCollision = false`), evaluado en [`Cloth:resolveSegmentCollision`](src/motor/cloth.lua#L1347-L1382).

#### Al crear la tela (`defaultSegmentCollision` + `segmentCollisionMap`)

`segmentCollisionMap` soporta:

1. **Función `(a, b, kind, orientation, linkIdx, cols, rows) -> boolean`:**
   - `kind`: `"struct"` o `"shear"`
   - `orientation`: `"h"` (horizontal), `"v"` (vertical), `"d"` (diagonal)
   ```lua
   defaultSegmentCollision = false,
   segmentCollisionMap = function(a, b, kind, orientation, linkIdx, cols, rows)
       return (kind == "struct") and (orientation == "h" and a.row == rows)
   end
   ```
2. **Tabla por índice `linkIdx`, clave de extremos `"c1,r1-c2,r2"` (en cualquier orden), `kind`, `orientation`, `rows` o `cols`:**
   ```lua
   defaultSegmentCollision = false,
   segmentCollisionMap = {
       ["1,6-2,6"] = true,
       kind = { struct = true },
       orientation = { h = true },
       rows = { [6] = true }
   }
   ```

#### En tiempo de ejecución

```lua
prenda:setSegmentCollision(linkIdx, true)
prenda:setSegmentCollision(linkIdx, false)
local segActivo = prenda:isSegmentCollidable(linkIdx)
local segActivos, segTotal = prenda:getSegmentCollisionCount()
```

> [!TIP]
> **Regla práctica de diseño para telas estables sobre el torso:**
> - Coloca `drapeAnchors` fuera del radio de los nodos guía (`radius` + `nodeRadius`) para que la tela no nazca incrustada dentro de un colisionador.
> - Deja `defaultNodeCollision = false` y `defaultSegmentCollision = false` en la zona central que reposa sobre el torso, activando `true` en bordes inferiores, dobladillos o zonas diseñadas para envolver, chocar o atorarse. Así evitas vibraciones al descansar sobre los nodos internos y garantizas no-penetración absoluta donde el borde interactúa con partes y extremidades.

### 7.6 Comportamiento físico bajo tirones extremos

El *solver* de [src/motor/cloth.lua](src/motor/cloth.lua) garantiza físicamente que:
1. **Ningún nodo o segmento colisionable atraviesa obstáculos:** cada movimiento (externo, Verlet, agarre de mano sub-escalado y cada iteración de restricciones) pasa por barrido continuo y proyección dura.
2. **Si está atorado (`snag`) o bloqueado contra un obstáculo y se jala de más:** el extremo bloqueado mantiene peso nulo hacia el interior del obstáculo; la tela no atraviesa la superficie sino que **se estira hasta `maxStretchRatio`** (si `breakable = false`) o **se rompe limpiamente** cuando `strain >= tearThreshold` (si `breakable = true`, disparando `onTear`).

---

## 8. Mano articulada y menú anti-*ghosting* ([src/motor/hand.lua](src/motor/hand.lua), [src/motor/keybind_setup.lua](src/motor/keybind_setup.lua))

### 8.1 Convención de controles de la mano

- **Posición XY:** Ratón proyectado a `0..1280`, `0..720` (`hand:setPosition(vx, vy)`).
- **Eje Z (contacto):** `"space"`. Mantener presionado baja la mano al plano de contacto (`zSpring -> 1`, `hand:isInContact() == true`); soltar la eleva (`zSpring -> 0`).
- **5 dedos (`q`, `w`, `e`, `r`, `t` o botones remapeados):** **lógica extendida por defecto / presionar para contraer**:
  - **Sin presionar (reposo):** el dedo está **extendido** (`extension = 1`, `active = true`).
  - **Al mantener su tecla o botón de ratón (`mouse1`, `mouse2`, etc.):** el dedo se **contrae** (`spring -> 0`, `extension -> 0`, `active = false`).
  - **Al soltar:** regresa suavemente a extensión (`spring -> 1`).
- **Punto efectivo de contacto (`hand:getContactPoint()`):** promedio geométrico de las yemas de todos los dedos extendidos (`f.active == true`); si todos están contraídos (`getExtendedCount() == 0`), devuelve el centro de la palma `(hand.x, hand.y)`.

Métodos útiles:
```lua
hand:setFingerBindings({ "a", "s", "mouse1", "mouse2", "d" })
hand:isInContact()
hand:isFingerExtended("q")   -- alias de isFingerActive("q")
hand:isFingerContracted("q") -- true si el dedo está contraído
hand:getExtendedCount()      -- cantidad de dedos extendidos [0..5]
hand:getClosedCount()        -- 5 - getExtendedCount()
hand:isFullHandClosed(min)   -- true si hay al menos min (por defecto 5) dedos contraídos
hand:isFullHandGrabbing(min) -- true si está en contacto (Z), sin restricción y con mano completa cerrada
hand:getGrabPoint()          -- centro de palma con mano cerrada, o punto de contacto si está abierta
hand:getPalmRadius()         -- radio de referencia de la palma para pruebas de agarre
hand:isMouseButtonHeld()     -- true mientras el botón principal del ratón está presionado
hand:getActiveFingers()      -- lista ordenada de dedos extendidos, ej. { "w", "e" }
hand:setPalmTexture(key, opts, w, h)
hand:setFingerTextures(fingerKey, extendedKey, contractedKey, opts)
hand:getFingerTextureKey(fingerKey)
hand:setFingerAngle(fingerKey, rad)
```

- **Rotación y texturas cargables de mano/dedos:** el pulgar (`q`) conserva su rotación lateral (`-0.66` rad) y los otros cuatro dedos (`w`, `e`, `r`, `t`) apuntan todos hacia adelante (`0.00` rad). Cada dedo carga dos texturas desde `assets/sprites/` (`hand_finger_<q|w|e|r|t>_extended.png` y `hand_finger_<q|w|e|r|t>_contracted.png`) y la palma carga `hand_palm.png` (todas configurables mediante `opts.palmSpriteKey` / `opts.fingerTextures` en `Hand.new` y con *placeholders* procedurales automáticos si el PNG no existe).

### 8.2 Menú inicial `KeybindSetup` y guardado persistente

En [main.lua](main.lua), `KeybindSetup.new(opts)` administra la asignación de controles y bloquea temporalmente la escena en dos fases (a menos que ya existan controles guardados válidos y `autoLoad = true`):
1. **Fase `"assign"`:** detecta 5 pulsaciones (teclado o ratón, excluyendo `space`, `escape`, `f1`, `f2`, `f11`, `delete`, y permitiendo deshacer con `backspace`).
2. **Fase `"verify"`:** exige mantener `"space"` y luego activar simultáneamente los 5 botones elegidos en orden `1 -> 2 -> 3 -> 4 -> 5` sin soltar ninguno; al completarse llama `onComplete(bindings)`, guarda los controles (si `autoSave` está activo), los conecta vía `scene:applyKeybindings(bindings)` y muestra el aviso `"configuración realizada"`. Puede reabrirse en cualquier momento con `F2`.

| Variable de `KeybindSetup.new` | Por defecto | Qué hace |
| --- | --- | --- |
| `saveFile` | `"keybinds.cfg"` | Nombre del archivo dentro del directorio de guardado de LÖVE (`love.filesystem`) donde se persisten los 5 controles verificados. |
| `savePath` | `nil` | Ruta absoluta opcional en disco (si se indica, tiene prioridad sobre `saveFile` y lee/escribe vía `io.open`). |
| `autoLoad` | `false` | Si es `true`, al instanciar intenta cargar controles guardados válidos; si los encuentra, omite automáticamente el menú de configuración inicial y marca `loadedFromSave = true`. |
| `autoSave` | `true` *(si hay `saveFile`/`savePath`)* | Guarda automáticamente los controles al completar la fase `"verify"`. |
| `startActive` | `true` | Define si el menú arranca abierto cuando no se cargó configuración previa. |
| `toastDuration` | `2.8` | Duración en segundos del aviso visual `"configuración realizada"`. |

Métodos de persistencia: `saveToFile(filename)`, `loadFromFile(filename)`, `deleteSaveFile(filename)`, `hasSavedBindings()`, `isLoadedFromSave()` y `getSaveFilePath()`.

---

## 9. Interacciones, partículas/marcas y subtítulos

### 9.1 Reglas de interacción ([src/motor/interactions.lua](src/motor/interactions.lua))

```lua
interactions:register({
    id = "cavidad_rub_inside_preciso",
    partId = "capsula_cavidad",      -- "*" para cualquier pieza
    subRegionId = "interior",        -- nil para toda la pieza
    action = "rub_inside",           -- "press" | "release" | "move" | "rub" | "insert" | "rub_inside" | "rub_outside"
    requiredFingers = { "w", "e" },  -- "any", string ("w") o tabla ({ "w", "e" })
    strictFingers = false,           -- true exige exactamente ese conjunto y ninguno más
    minFingers = 1,
    maxFingers = 2,
    exactFingers = nil,
    direction = { "up", "down" },    -- "any", "horizontal", "vertical", octante o tabla { x, y, minDot }
    minSpeed = 0,
    minDepth = 0,
    cooldown = 0.08,
    requireContact = true,
    priority = 12,
    callback = function(ev)
        -- Campos disponibles en ev:
        -- ev.part, ev.partId, ev.subRegionId, ev.depth, ev.softness, ev.compression,
        -- ev.resistance, ev.cushionYield, ev.x, ev.y, ev.vx, ev.vy, ev.speed,
        -- ev.direction, ev.cardinalDirection, ev.dirX, ev.dirY, ev.fingers, ev.fingerCount, ev.dt
    end
})
```

### 9.2 Partículas, marcas persistentes y sistema de mojado ([src/motor/stains.lua](src/motor/stains.lua), [src/motor/wetness.lua](src/motor/wetness.lua))

- `stains:setWetness(wetness)` conecta las partículas con el sistema diferenciado de mojado (`Wetness.new()`): al pasar `targets = { cloths = ..., parts = ..., limbs = ... }` a `stains:update(dt, targets)` (y `wetness:update(dt, targets)`), las gotas que caen sobre una **tela** oscurecen únicamente sus vértices/malla mediante shader (`wetDarkenFactor`, `wetnessGain`, `dryRate`) sin pintar manchas opacas encima; las gotas sobre una **parte** (`PartObject`) o **extremidad** (`Limb`) se registran en coordenadas locales y se recortan con máscara *stencil* a su silueta exacta, acompañando posición, escala y rotación.
- **API de detección real en telas:** `cloth:hitTest(x, y, radius)` y `cloth:findGrabbableNodes(x, y, radius)` evalúan únicamente celdas intactas, enlaces no rotos y nodos activos dentro de `radius` (evitando falsos positivos por el AABB cuando la tela tiene huecos o fragmentos separados). En [interactions.lua](src/motor/interactions.lua), `interactions:pickClothTarget(hand, cloths)` y `interactions:pickTopTarget(x, y, cloths, parts)` ordenan de mayor a menor `zIndex` atravesando automáticamente agujeros y huecos hacia capas inferiores.
- `stains:emitBurst({ x, y, count, angle, spread, speedMin, speedMax, gravity, radiusMin, radiusMax, color, landingOffsetMin, landingOffsetMax, leaveMark, wetAmount })`: emite gotas/partículas parabólicas que impactan contra objetivos o dejan mancha en el lienzo de fondo.
- `stains:addMark(x, y, radius, color)`, `stains:clear()` y `wetness:clearAll(targets)` permiten añadir marcas directas o limpiar toda la escena.

### 9.3 Subtítulos y pistas iniciales ([src/motor/subtitles.lua](src/motor/subtitles.lua))

- `subtitles:push(speaker, text, duration, { accentColor = ... })`: encola mensajes.
- `subtitles:sayNow(...)`: interrumpe cola y muestra inmediatamente.
- `subtitles:setFingerHintLabel(str)` / `notifyControlUsed("space" | "fingers" | "mouse")` / `notifyMouseMoved(dist)`.

### 9.4 Elección múltiple física integrada en subtítulos ([src/motor/subtitles.lua](src/motor/subtitles.lua))

El módulo `Subtitles` integra un sistema de elección múltiple con **etiquetas horizontales de papel físico en gravedad `0`** (implementadas con una cadena Verlet ligera propia, sin depender de `cloth.lua`), enganchadas mediante un **agujero circular perforado con *stencil*** a pasadores en el borde del cuadro de subtítulos y compartiendo exactamente su misma estética visual (fondo, borde, barra de acento y fuente).

#### Apertura y *callbacks* (`subtitles:showChoices(options)`)

```lua
self.subtitles:showChoices({
    speaker = "Núcleo",
    prompt = "Calibración cinética: agarra una etiqueta con mano completa y tira para arrancarla.",
    accentColor = { 0.44, 0.84, 1.0 },
    timeout = 12.0,                    -- segundos; nil o <= 0 desactiva el temporizador automático
    triggerTimeoutOnEmptyClick = true, -- si es true, un clic en el vacío dispara onTimeout("empty_click")
    tearDistance = 90,                 -- tensión/estiramiento extra en px necesario para arrancar el agujero
    minClosedFingers = 5,              -- dedos contraídos exigidos para considerar "mano completa"
    anchorSide = "right",              -- "right" (etiquetas a la derecha) o "left" (a la izquierda)
    choices = {
        { id = "modo_suave",     label = "Perfil Suave (amortiguado)",   data = { presetIdx = 1 } },
        { id = "pulso_cinetico", label = "Pulso Cinético (+35% carga)",  data = { presetIdx = 2 } },
        { id = "estabilizar",    label = "Estabilizar Núcleo (-25%)",    data = { presetIdx = 3 } }
    },
    onSelect = function(choice, index)
        -- Se dispara únicamente cuando el jugador arranca la etiqueta con la mano completa
    end,
    onTimeout = function(reason)
        -- reason: "timeout" (tiempo agotado) o "empty_click" (clic en el vacío)
    end
})
```

| Opción de `showChoices` | Por defecto | Qué controla |
| --- | --- | --- |
| `choices` | `{}` *(obligatorio)* | Lista de opciones `{ id, label, data }` (o strings simples normalizados automáticamente). Cada `data.accentColor` opcional personaliza el acento de esa etiqueta. |
| `speaker`, `prompt` / `text` | `"Decisión"` / texto actual | Encabezado y pregunta mostrados en el marco integrado mientras las etiquetas están activas. |
| `onSelect(choice, index)` | `nil` | *Callback* ejecutado exclusivamente al romper el agujero de una etiqueta tras superar `tearDistance`. |
| `timeout`, `onTimeout(reason)` | `0`, `nil` | Temporizador personalizable en segundos (con barra de progreso y contador) y *callback* al vencerse sin arrancar ninguna etiqueta. |
| `triggerTimeoutOnEmptyClick` | `false` | Si es `true`, hacer clic fuera del recuadro y de las etiquetas mientras se espera dispara `onTimeout("empty_click")`. Un clic suelto sobre una etiqueta nunca la selecciona: solo la empuja levemente y resalta el aviso de mano completa. |
| `tearDistance` | `90` | Umbral en píxeles de tracción más allá de la longitud en reposo del punto agarrado para romper el anclaje del agujero. |
| `minClosedFingers` | `5` | Cantidad mínima de dedos contraídos junto con contacto Z (`Espacio`) requerida por `hand:isFullHandGrabbing(...)`. |
| `anchorSide` | `"right"` | Lado del marco donde se enganchan las etiquetas (`"right"` o `"left"`). |
| `tagWidth`, `tagHeight`, `tagSpacing` | auto `[228..340]`, `38`, `12` | Dimensiones y separación vertical de las etiquetas horizontales. |
| `nodesPerTag`, `bendStiffness`, `returnStiffness`, `cantileverStiffness`, `damping` | `10`, `0.36`, `115`, `165`, `11.5` | Parámetros de la cadena Verlet en gravedad `0` (rigidez de flexión tipo cartulina, recuperación horizontal y amortiguación). |
| `disintegrateDuration` | `0.85` | Duración en segundos de la animación de desvanecimiento y fragmentos de papel al arrancar o expirar el tiempo. |

#### Comportamiento físico y métodos auxiliares

- **Física sin gravedad y retorno horizontal:** al empujar una etiqueta con la mano abierta en contacto o soltarla tras doblarla sin alcanzar `tearDistance`, se curva como cartulina y vuelve suavemente a su postura horizontal sin caer.
- **Arrancado y desintegración:** al tirar con mano completa más allá de `tearDistance`, el agujero se rompe, se invoca `onSelect(choice, index)` y tanto la etiqueta arrancada como el marco de elección y las demás etiquetas se deshacen en partículas de papel sin gravedad hasta desaparecer. Al dispararse `onTimeout()`, todo el conjunto también se desintegra limpiamente.
- **Métodos de control y consulta:**
  - `subtitles:update(dt, hand, virtualW, virtualH)`: actualiza física de etiquetas, temporizador, agarre con mano completa y partículas (si `hand` se omite, mantiene compatibilidad total con escenas que no usen elecciones).
  - `subtitles:mousepressed(vx, vy, button)` / `subtitles:handleEmptyClick(vx, vy, button)`: gestiona clics sueltos sobre etiquetas (empuje sin selección) y clics en vacío para `triggerTimeoutOnEmptyClick`.
  - `subtitles:hasActiveChoices()`, `subtitles:isChoiceVisible()`, `subtitles:isChoiceGrabbed()`, `subtitles:releaseChoiceGrab()`, `subtitles:getChoiceState()`, `subtitles:cancelChoices(disintegrate)` y `subtitles:clearChoices(immediate)`.

#### Integración recomendada en una escena (y prueba en `SceneDemo`)

1. **En `Scene:mousepressed(vx, vy, button)`:** entrega primero el evento a `self.hand:mousepressed(...)`; solo si el botón no está enlazado a un dedo, reenvíalo a `self.subtitles:mousepressed(vx, vy, button)`.
2. **En `Scene:update(dt)`:** tras `hand:updateKinematics(clamped)`, llama a `self.subtitles:update(clamped, self.hand, self.virtualW, self.virtualH)`. Mientras `self.subtitles:isChoiceGrabbed()` sea `true`, omite restricciones/interacciones de fondo (`sceneHand = nil` para `Cloth` e `Interactions`) para que las etiquetas tengan prioridad táctil.
3. **En `Scene:draw()`:** cuando `self.subtitles:isChoiceVisible()` sea `true` y no haya una tapa de cavidad activa encima de la mano, dibuja `self.subtitles:draw(self.virtualW, self.virtualH, self.debugMode)` **antes** de `self.hand:draw(self.debugMode)` para que la mano cerrada aparezca visualmente sobre la etiqueta que está sujetando.
4. **Demo integrada:** en [src/scene_demo.lua](src/scene_demo.lua) (accesible ejecutando LÖVE con `--demo` o desde el selector de escenas), pulsa `[M]` para abrir la pregunta de prueba con 3 etiquetas horizontales arrancables y `[N]` para rotar el temporizador y la opción de clic en vacío; tanto el estado activo como los resultados de `onSelect` y `onTimeout` se muestran en el HUD.

### 9.5 Menú principal, selector de escenas y etiquetas físicas verticales ([src/menu_setup.lua](src/menu_setup.lua), [src/motor/paper_tag.lua](src/motor/paper_tag.lua), [src/motor/main_menu.lua](src/motor/main_menu.lua), [src/motor/scene_selector.lua](src/motor/scene_selector.lua))

- **Flujo de arranque en [main.lua](main.lua):** tras completar (o cargar automáticamente) `KeybindSetup`, la aplicación entra en el **menú principal** (`MainMenu`), ejecuta un fundido suave (`menuToSelectorFadeOut` / `menuToSelectorFadeIn`) hacia el **selector de escenas** (`SceneSelector`) al arrancar la etiqueta vertical de Jugar y ejecuta la transición de carga (`fadeOutDuration = 3.0s`, carga de escena, `fadeInDuration = 1.5s`) al arrancar una etiqueta de escena. Desde cualquier escena, `F3` o la función `SceneNavigator.returnToSceneSelector(opts)` regresan al selector tras un fundido a negro (`returnToSelectorFadeOut` / `returnToSelectorFadeIn`), y `Esc` en el selector vuelve al menú principal.
- **Navegación desde cualquier escena ([src/motor/scene_navigator.lua](src/motor/scene_navigator.lua)):** cualquier archivo de escena puede requerir `SceneNavigator` y llamar a `SceneNavigator.returnToSceneSelector(opts)` (o usar el *callback* inyectado `opts.returnToSceneSelector(opts)` en `Scene.new(opts)`) pasando opcionalmente `{ fadeOutDuration, fadeInDuration, holdDuration }` para volver al selector con fundido a negro.
- **Configuración centralizada (`src/menu_setup.lua`):** define posiciones, márgenes, escalas, suavizado de las 3 capas de paralax, geometría/triángulo de la etiqueta vertical de Jugar (`gravity = 0`), pizarra infinita, letras doradas verticales, física colgante con gravedad (`gravity = 640`), reglas de reparto sin solapamiento, navegación con 3 dedos y tiempos de fundido.
- **Etiquetas físicas (`src/motor/paper_tag.lua`):** cadenas Verlet verticales ligeras (sin usar `cloth.lua`) con agujero recortado vía *stencil*, empuje táctil pasivo, agarre exclusivo con mano completa cerrada (`Espacio` + 5 dedos) y desintegración con partículas al superar `tearDistance`.
- **Escaneo y renderizado de escenas (`assets/scenes/`):** `SceneSelector` carga únicamente archivos que cumplan `^scene_(.+)%.lua$` (ignorando archivos auxiliares como `notas.lua`), ajusta dinámicamente la longitud de cada etiqueta al nombre de la escena en vertical con letras doradas, recorta texturas opcionales mediante `Quad` y permite navegar libremente sobre la pizarra infinita manteniendo **3 dedos** presionados.

### 9.6 Sistema de cinemáticas ([src/motor/cinematic.lua](src/motor/cinematic.lua), `assets/cinematics/`)

- **Definiciones independientes por archivo:** cada cinemática vive en su propio módulo dentro de `assets/cinematics/<nombre>.lua` y puede cargarse desde cualquier escena mediante `Cinematic.load("<nombre>", opts)` o ejecutarse a través del corredor global integrado en [main.lua](main.lua) con `Cinematic.playGlobal("<nombre>", { ctx = ..., onComplete = ... })`.
- **Actores, keyframes y easings:** soporta múltiples actores ordenados por `zIndex` (`"sprite"`, `"rect"`, `"text"`), con animación por pista independiente de `x`, `y`, `rotation`, `scaleX`, `scaleY`, `ox`, `oy`, `alpha`, `color = {r, g, b}` y cambios de `texture`, `quad` (objeto `Quad` o tabla `{x, y, w, h}`), `flipX`, `flipY` (con `crossfade` opcional). Incluye `linear`, `inQuad`, `outQuad`, `inOutQuad`, `outBack` y `outBounce`.
- **Línea de tiempo, eventos y bloqueo de gameplay:** expone `play`, `pause`, `resume`, `stop`, `restart`, `skip`, `seek`, `isPlaying`, `isFinished`, `getTime`, `getDuration` y `getProgress`, junto con eventos programados en `t` (`subtitle`, `sound` con sintetizador de sonidos *placeholder* procedurales, `fade`, `entity_state`, `entity_face`, `entity_impulse` y `callback`). Mientras está activa, bloquea el guante y la pausa, y al terminar/saltar (`Enter`/`Esc`/`Tab`) ejecuta `onComplete` devolviendo el control sincronizado.
- **Ejemplo y modo debug:** [assets/cinematics/apertura_demo.lua](assets/cinematics/apertura_demo.lua) se reproduce al entrar a [src/scene_demo.lua](src/scene_demo.lua) (y puede repetirse con `[V]`); pulsar `F1` durante la cinemática muestra el panel de depuración con `t`, progreso, eventos y pistas de *keyframes*.

---

## 10. Orden obligatorio del bucle `update(dt)` y renderizado `draw()`

El orden de ejecución en cada fotograma es crítico para evitar retrasos de 1 fotograma entre las restricciones de cavidad, la posición de la mano, los esqueletos y la colisión de telas:

### 10.1 Secuencia exacta de `Scene:update(dt)`

```lua
function SceneCustom:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then return end

    -- 1. Actualizar resortes Z y de los 5 dedos de la mano
    self.hand:updateControls(clamped)

    -- 2. Evaluar y aplicar restricciones de cavidades sobre rawContactPoint
    self.interactions:applyConstraints(clamped, self.hand, self.entity)

    -- 3. Integrar posición final (o retorno suave tras soltar restricción) y velocidad XY
    self.hand:updateKinematics(clamped)

    -- 4. Actualizar núcleo de la entidad, FSM, medidores, rostro y piezas acopladas
    self.entity:update(clamped)

    -- 5. Actualizar nodos guía del BodyMesh siguiendo a la entidad
    self.bodyMesh:update(clamped, self.entity)

    -- 6. Actualizar huesos, pivotes y masas laterales de extremidades (después del BodyMesh)
    self.limb:update(clamped, self.entity, self.bodyMesh)

    -- 7. Simular telas con posiciones ya actualizadas de mano, cuerpo, piezas y extremidades
    Cloth.updateAll(self.cloths, clamped, {
        hand = self.hand,
        entity = self.entity,
        bodyMesh = self.bodyMesh,
        parts = self.entity:getAllParts(),
        limbs = { self.limb }
    })

    -- 8. Detectar impactos/frotamientos/inserciones y disparar callbacks
    self.interactions:update(clamped, self.hand, self.entity)

    -- 9. Avanzar partículas parabólicas, marcas y subtítulos
    self.stains:update(clamped)
    self.subtitles:update(clamped)
end
```

### 10.2 Secuencia de capas y `Scene:draw()`

La convención recomendada de `zIndex` en la escena mantiene la profundidad visual consistente:

| `zIndex` sugerido | Elemento |
| --- | --- |
| `0` | Cuerpo base (`Entity:drawBody`) |
| `3` | Malla corporal (`BodyMesh`) |
| `8–9` | Piezas de soporte (`placa`, `pendulo`) |
| `10` | Cápsula de cavidad (capa base `backSpriteKey`, por debajo de las telas) |
| `11` | Piezas satélite acopladas |
| `12` | Extremidades articuladas (`Limb`) |
| `13–15` | Telas (`Cloth`: superior e inferior) |
| `22` | Rostro animado (`Entity:drawFace`) |
| *(post-mano)* | Tapa frontal de cavidad (`entity:drawForeground` cuando `overlayActive == true`) |

```lua
function SceneCustom:draw()
    self:drawGrid()
    self.stains:drawMarks() -- marcas persistentes detrás del sujeto

    local extraLayers = {
        { zIndex = self.bodyMesh.zIndex, drawFn = function() self.bodyMesh:draw(self.debugMode, self.entity) end },
        { zIndex = self.limb.zIndex,     drawFn = function() self.limb:draw(self.debugMode) end }
    }
    for _, c in ipairs(self.cloths) do
        extraLayers[#extraLayers + 1] = {
            zIndex = c.zIndex,
            drawFn = function() c:draw(self.debugMode) end
        }
    end

    self.entity:draw(self.debugMode, extraLayers)
    self.stains:drawParticles()
    self.hand:draw(self.debugMode)
    self.entity:drawForeground(self.debugMode) -- dibuja frontSpriteKey encima de la mano al entrar en cavidades
    self.subtitles:draw(self.virtualW, self.virtualH)
end
```

> [!WARNING]
> Tanto `BodyMesh:draw` como `Limb:draw` restauran `love.graphics.setShader()`, y [main.lua](main.lua) lo vuelve a limpiar tras `scene:draw()`, asegurando que el menú `KeybindSetup` y el HUD nunca hereden el shader de deformación.

---

## 11. Plantilla mínima lista para copiar

Puedes usar este esqueleto en `src/scene_custom.lua` como punto de partida limpio para cualquier escena nueva:

```lua
local Hand = require("src.motor.hand")
local Entity = require("src.motor.entity")
local PartObject = require("src.motor.part_object")
local Interactions = require("src.motor.interactions")
local Stains = require("src.motor.stains")
local Subtitles = require("src.motor.subtitles")
local BodyMesh = require("src.motor.body_mesh")
local Limb = require("src.motor.limbs")
local Cloth = require("src.motor.cloth")

local SceneCustom = {}
SceneCustom.__index = SceneCustom

function SceneCustom.new(opts)
    opts = opts or {}
    local vw, vh = opts.virtualW or 1280, opts.virtualH or 720

    local self = setmetatable({
        virtualW = vw,
        virtualH = vh,
        debugMode = false,
        hand = Hand.new({ x = vw * 0.5, y = vh * 0.72 }),
        stains = Stains.new(vw, vh),
        subtitles = Subtitles.new(),
        interactions = Interactions.new(),
        entity = Entity.new({ name = "Prototipo", x = 640, y = 340 }),
        cloths = {}
    }, SceneCustom)

    self.entity:defineMeter("energia", 0, 0, 100, 3.0)
    self.entity:registerExpression("calma", { frames = { "custom_calma" }, mood = "calma" })
    self.entity:addState("reposo", { initial = true, face = "calma" })

    self.bodyMesh = BodyMesh.new({ entity = self.entity, zIndex = 3 })
    self.limb = Limb.new({ anchorNodeId = "hip_l", zIndex = 12 })

    local panel = PartObject.new({
        id = "panel_central",
        baseX = 460, baseY = 340,
        width = 110, height = 130,
        zIndex = 8
    })
    panel:attachToEntity(1.0, self.entity)
    self.entity:addPart(panel)

    local prenda = Cloth.new({
        id = "capa_superior",
        x = 640, y = 310,
        cols = 6, rows = 5,
        width = 180, height = 100,
        zIndex = 13,
        breakable = false,
        maxStretchRatio = 1.70,
        defaultNodeCollision = false,
        nodeCollisionMap = function(col, row, _, cols, rows)
            return row == rows or col == 1 or col == cols
        end,
        defaultSegmentCollision = false,
        segmentCollisionMap = function(a, _, kind, orientation, _, _, rows)
            return kind == "struct" and orientation == "h" and a.row == rows
        end,
        drapeAnchors = {
            { col = 1, row = 1, bodyNodeId = "shoulder_l", offsetY = -30 },
            { col = 6, row = 1, bodyNodeId = "shoulder_r", offsetY = -30 }
        }
    })
    prenda:applyDrapeAnchors(self.bodyMesh)
    self.cloths = { prenda }

    self.interactions:register({
        id = "panel_frote",
        partId = "panel_central",
        action = "rub",
        minFingers = 1,
        cooldown = 0.08,
        callback = function(ev)
            self.entity:addMeter("energia", 15 * ev.dt)
            self.limb:swingBurst(ev.dirX * 3, -ev.dirY * 2, 0.14)
        end
    })

    return self
end

function SceneCustom:applyKeybindings(bindings)
    self.hand:setFingerBindings(bindings)
    self.hand.spaceHeld = false
    self.hand.zSpring:setTarget(0)
    self.subtitles:setFingerHintLabel(table.concat(self.hand:getFingerDisplayLabels(), " "))
end

function SceneCustom:keypressed(key)
    if key == "f1" then
        self.debugMode = not self.debugMode
        return
    end
    self.hand:keypressed(key)
end

function SceneCustom:keyreleased(key)
    self.hand:keyreleased(key)
end

function SceneCustom:mousemoved(vx, vy, dx, dy)
    self.hand:setPosition(vx, vy)
end

function SceneCustom:mousepressed(vx, vy, button)
    self.hand:mousepressed(vx, vy, button)
end

function SceneCustom:mousereleased(vx, vy, button)
    self.hand:mousereleased(vx, vy, button)
end

function SceneCustom:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then return end
    self.hand:updateControls(clamped)
    self.interactions:applyConstraints(clamped, self.hand, self.entity)
    self.hand:updateKinematics(clamped)
    self.entity:update(clamped)
    self.bodyMesh:update(clamped, self.entity)
    self.limb:update(clamped, self.entity, self.bodyMesh)
    Cloth.updateAll(self.cloths, clamped, {
        hand = self.hand,
        entity = self.entity,
        bodyMesh = self.bodyMesh,
        parts = self.entity:getAllParts(),
        limbs = { self.limb }
    })
    self.interactions:update(clamped, self.hand, self.entity)
    self.stains:update(clamped)
    self.subtitles:update(clamped)
end

function SceneCustom:draw()
    love.graphics.clear(0.08, 0.11, 0.16, 1)
    self.stains:drawMarks()
    local extra = {
        { zIndex = self.bodyMesh.zIndex, drawFn = function() self.bodyMesh:draw(self.debugMode, self.entity) end },
        { zIndex = self.limb.zIndex,     drawFn = function() self.limb:draw(self.debugMode) end },
        { zIndex = self.cloths[1].zIndex, drawFn = function() self.cloths[1]:draw(self.debugMode) end }
    }
    self.entity:draw(self.debugMode, extra)
    self.stains:drawParticles()
    self.hand:draw(self.debugMode)
    self.entity:drawForeground(self.debugMode)
    self.subtitles:draw(self.virtualW, self.virtualH)
end

return SceneCustom
```

---

## 12. Lista de verificación y errores comunes a evitar

- **Olvidar `applyDrapeAnchors(bodyMesh)` tras crear una tela con `drapeAnchors`:** la tela permanecerá en su `spawnX/spawnY` hasta el primer `update`, y sin `applyDrapeAnchors` en la inicialización o en un `reset` personalizado perderá sus anclajes iniciales.
- **Activar colisión en nodos interiores que nacen dentro de un `BodyMesh`:** si un nodo interior con `collidable = true` nace solapado al centro de un nodo de `BodyMesh`, recibirá una proyección fuerte al primer fotograma; usa `nodeCollisionMap` para dejar colisionables solo los bordes/tramos necesarios o ajusta `offsetX`/`offsetY` de los anclajes.
- **Invertir el orden `applyConstraints` / `updateKinematics`:** si actualizas `hand:updateKinematics` antes que `interactions:applyConstraints`, los topes de cavidad se aplicarán con un fotograma de desfase.
- **Asumir que presionar una tecla de dedo lo extiende:** recuerda que en este motor la mano reposa con los 5 dedos **extendidos** y cada tecla/botón asignado **contrae** su dedo mientras se mantiene pulsado.
- **Omitir `entity:drawForeground(debugMode)` después de `hand:draw`:** las piezas con doble textura (`frontSpriteKey`) nunca aparecerán por encima de los dedos al insertarlos en la cavidad.
