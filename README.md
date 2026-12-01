<div align="center">

# Motor Interactivo 2D Modular (LÖVE 11.x)

[![LÖVE](https://img.shields.io/badge/L%C3%96VE-11.5-ea316e?style=for-the-badge&logo=lua&logoColor=white)](https://love2d.org/)
[![Lua](https://img.shields.io/badge/Lua-LuaJIT-2c2d72?style=for-the-badge&logo=lua&logoColor=white)](https://www.lua.org/)
[![Resolución](https://img.shields.io/badge/Viewport-1280x720%20(16%3A9)-38bdf8?style=for-the-badge)]()
[![Experimento](https://img.shields.io/badge/Origen-Probando%20Google%20Antigravity%202.0-10b981?style=for-the-badge)]()

**Un motor 2D modular en Löve2D con mano articulada de 5 dedos, física de resortes, telas Verlet con desgaste progresivo, etiquetas físicas arrancables, selector en pizarra infinita y motor de cinemáticas por *keyframes*.**

</div>

---

## ¿Cómo nació esto?

> Empezó literalmente como una prueba rápida para ver qué tal funcionaba **Google Antigravity 2.0** con un proyecto en **LÖVE2D (Lua)**... una cosa llevó a la otra, seguimos añadiendo módulos físicos, *shaders*, telas, etiquetas de papel y cinemáticas, y al final terminó saliendo este motor modular completo.

El objetivo de este repositorio es documentar y explorar la arquitectura del motor: un entorno 2D desacoplado donde cada subsistema (control táctil, deformación blanda, telas, fluidos, interfaz física y secuencias cinemáticas) funciona de manera independiente y puede reutilizarse en cualquier escena.

---

## Arquitectura general

Todo el motor renderiza sobre un **espacio virtual fijo de `1280x720` (16:9)** con escalado proporcional y *letterboxing* automático gestionado desde `main.lua`, además de generación procedural de *placeholders* en `src/assets.lua` cuando no existen sprites PNG en disco.

```mermaid
flowchart LR
    Boot["Arranque (main.lua)"] --> KB["KeybindSetup\n(Anti-ghosting)"]
    KB --> MM["MainMenu\n(Paralax 3 capas + Etiqueta Jugar)"]
    MM -- "Fade suave" --> SS["SceneSelector\n(Pizarra infinita + Escaneo assets/scenes/)"]
    SS -- "Fade con imagen (3.0s / 1.5s)" --> SC["Escena Activa"]
    SC --> CINE["Cinematic\n(assets/cinematics/)"]
    SC --> CORE["Núcleo de Simulación\nHand · Entity · BodyMesh · Limbs · Cloth · Wetness · Subtitles"]
    SC -- "SceneNavigator / F3" --> SS
```

---

## Módulos del motor (`src/motor/`)

| Módulo | Responsabilidad principal |
| --- | --- |
| **`hand.lua`** | Mano articulada con posición XY por ratón, eje Z de contacto con resorte (`Espacio`) y 5 dedos independientes (extendidos en reposo, contraídos al mantener su entrada) con detección de mano completa cerrada. |
| **`keybind_setup.lua`** | Asistente inicial anti-*ghosting* en dos fases (asignación + verificación simultánea de los 5 dedos junto con `Espacio`) con persistencia en `keybinds.cfg`. |
| **`spring.lua`** | Resortes amortiguados 1D y 2D reutilizados por la mano, entidades, piezas, rostro y masas secundarias. |
| **`entity.lua`** | Entidad principal con física de resorte, respiración procedural, medidores con decaimiento, máquina de estados finita (FSM) y rostro animado por expresiones. |
| **`part_object.lua`** | Piezas acoplables jerárquicamente a la entidad o a otras piezas, con soporte de doble textura (base/tapa frontal), compresión blanda (*softness*) y cavidades con límites y paredes elásticas. |
| **`body_mesh.lua`** | Malla corporal deformable mediante *shader* GLSL con nodos guía y colisionadores poligonales. |
| **`limbs.lua`** | Extremidades articuladas multi-segmento con masa lateral, hitboxes circulares por extremo, poses multitextura y transiciones suaves con *smear*. |
| **`cloth.lua`** | Simulación de telas Verlet sin gravedad cargadas desde plantillas ASCII (`assets/cloths/*.lua`), colisión contra cuerpo/extremidades, sistema de atoros (*snags*), mojado por *shader* y **rotura progresiva por nodo mediante `resistance`** (desgaste al superar el umbral y rotura solo al llegar a `0`). |
| **`stains.lua` & `wetness.lua`** | Emisor de partículas parabólicas, marcas persistentes recortadas con *stencil* sobre piezas/extremidades y oscurecimiento por humedad en telas. |
| **`interactions.lua`** | Motor declarativo de reglas por zona, dedos activos, dirección, velocidad y profundidad, con resolución por prioridad y `zIndex`. |
| **`subtitles.lua`** | Cola de subtítulos, pistas iniciales autodesvanecibles y **sistema de elección múltiple físico** con etiquetas horizontales Verlet en gravedad `0`, agujero perforado vía *stencil*, agarre con mano completa y desintegración en fragmentos de papel. |
| **`paper_tag.lua`** | Motor ligero de etiquetas físicas de papel/tela (sin usar `cloth.lua`) con soporte vertical/horizontal, gravedad opcional, recorte de texturas por `Quad` y desintegración al arrancar. |
| **`main_menu.lua`** | Pantalla de inicio con fondo *parallax* de 3 capas, título flotante y etiqueta vertical arrancable de Jugar. |
| **`scene_selector.lua`** | Escáner dinámico de `assets/scenes/scene_<nombre>.lua` sobre una **pizarra infinita**, etiquetas verticales con gravedad y largo dinámico en letras doradas, reparto libre sin cuadrícula ni solapamiento y navegación de cámara con 3 dedos. |
| **`scene_navigator.lua`** | Puente desacoplado que permite regresar al selector de escenas desde cualquier archivo de escena tras un fundido a negro. |
| **`pause_menu.lua`** | Menú de pausa con reanudación sincronizada de entradas y física. |
| **`cinematic.lua`** | Sistema de cinemáticas reutilizable con archivos independientes en `assets/cinematics/`, actores multicapa, *keyframes* por propiedad, 6 curvas de *easing* (`linear`, `inQuad`, `outQuad`, `inOutQuad`, `outBack`, `outBounce`), cambios de textura/`quad`/`flip`/`crossfade`, eventos programados (diálogos, sonidos *placeholder* procedurales, *fades*, entidad), bloqueo de *gameplay* y depurador visual de línea de tiempo. |

---

## Estructura del proyecto

```text
.
├── main.lua                      # Orquestador de estados, viewport 16:9, transiciones y corredor de cinemáticas
├── conf.lua                      # Configuración de ventana y stencil de LÖVE 11.5
├── GUIA_CONSTRUCCION_ESCENA.md   # Manual técnico detallado para crear escenas y configurar cada módulo
├── src/
│   ├── assets.lua                # Cargador de sprites PNG con placeholders procedurales automáticos
│   ├── menu_setup.lua            # Configuración centralizada del menú principal, selector y transiciones
│   ├── scene_demo.lua            # Escena de demostración con todos los módulos integrados
│   └── motor/                    # Módulos del motor descritos arriba
└── assets/
    ├── cinematics/               # Cinemáticas independientes llamables desde cualquier escena
    ├── cloths/                   # Plantillas ASCII y parámetros físicos/resistance de telas
    ├── menu/                     # Texturas de paralax, título, etiqueta de jugar, pizarra y fundido de carga
    ├── scenes/                   # Escenas detectadas automáticamente (patrón scene_<nombre>.lua)
    └── sprites/                  # Sprites PNG del motor (opcionales; si faltan se generan placeholders)
```

---

## Ejecución y controles básicos

### Requisitos
- **[LÖVE 11.5](https://love2d.org/)** (o cualquier versión LÖVE 11.x).

### Cómo ejecutar
Ejecuta el directorio raíz del repositorio con LÖVE:

```bash
love .
```

Para abrir directamente la escena de demostración técnica:

```bash
love . --demo
```

### Controles generales
- **Ratón:** mueve la mano en el espacio virtual (puntero del sistema oculto para mostrar solo el guante).
- **`Espacio`:** baja la mano al plano de contacto (eje Z).
- **`Q W E R T` (o teclas/botones configurados en `F2`):** contrae cada uno de los 5 dedos; mantener **`Espacio` + los 5 dedos** realiza un agarre con mano completa (necesario para telas y etiquetas arrancables).
- **3 dedos presionados en el Selector de Escenas:** desplaza libremente la cámara sobre la pizarra infinita.
- **`F1`:** activa/desactiva el modo de depuración visual (colisionadores, hitboxes, resistencia de telas y línea de tiempo de cinemáticas).
- **`F2`:** abre el asistente de reasignación de controles.
- **`F3`:** regresa desde una escena activa al selector de escenas con fundido a negro.
- **`F11`:** alterna pantalla completa.
- **`Esc`:** abre/cierra la pausa en escena, vuelve al menú desde el selector o salta una cinemática.

---

## Documentación técnica

Para consultar la referencia completa de parámetros, *callbacks*, orden de bucle `update(dt)` / `draw()` y ejemplos de integración por módulo, revisa **[GUIA_CONSTRUCCION_ESCENA.md](GUIA_CONSTRUCCION_ESCENA.md)**.
