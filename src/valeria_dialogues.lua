-- Banco narrativo de Valeria ("Val") en español de España.
-- Evoluciona de conversación íntima de primera cita (sutil/literaria) a lenguaje abiertamente explícito.

local Dialogues = {}

Dialogues.openingClothed = {
    { speaker = "Narrador", text = "Llueve contra la ventana. Dos tazas de té se enfrían en la mesilla mientras suena el agua fuera.", duration = 4.6, tone = "narrator" },
    { speaker = "Val", text = "Bueno... qué tarde más rara, ¿no? Te conozco en una librería de segunda mano y acabamos aquí oyendo llover.", duration = 4.8, tone = "valSoft" },
    { speaker = "Tú", text = "La lluvia nos ha hecho un favor. Y además me debías contar qué tenía de especial ese libro que cogiste.", duration = 4.6, tone = "player" },
    { speaker = "Val", text = "Jaja, vale, ya te lo cuento... pero ven, acércate un poco. Ve despacio conmigo, que todavía estoy fría y algo nerviosa.", duration = 5.0, tone = "valAccent" }
}

Dialogues.openingUnclothed = {
    { speaker = "Narrador", text = "Llueve fuera. Ya os habéis quitado las prisas y la ropa; la lámpara de lectura tiñe la habitación de luz cálida.", duration = 4.6, tone = "narrator" },
    { speaker = "Val", text = "Vale, aquí estamos... aunque nos hayamos saltado la ropa, no corras todavía, ¿sí? Háblame un poco mientras me acaricias.", duration = 5.0, tone = "valAccent" }
}

-- Hilo 1: Charla de vida y primera cita mientras aún está fría (acariciando el pecho con calma)
Dialogues.lifeChats = {
    {
        { speaker = "Val", text = "Entre semana trabajo maquetando y corrigiendo textos... así que me paso el día rodeada de palabras ajenas.", duration = 4.6, tone = "valSoft" },
        { speaker = "Val", text = "Por eso me chiflan las librerías de viejo: siempre busco dedicatorias escritas a boli de hace treinta años.", duration = 4.6, tone = "valAccent" },
        { speaker = "Tú", text = "Con razón revisabas la primera página de todos los libros antes de leer la sinopsis.", duration = 4.2, tone = "player" }
    },
    {
        { speaker = "Val", text = "¿Te confieso algo? Normalmente en una primera cita me habría inventado una excusa al acabar el café.", duration = 4.6, tone = "valSoft" },
        { speaker = "Val", text = "Pero cuando se puso a diluviar me alegré muchísimo de tener una excusa para que subieras a casa.", duration = 4.6, tone = "valAccent" },
        { speaker = "Tú", text = "Menos mal que no traje paraguas hoy, entonces.", duration = 3.8, tone = "player" }
    },
    {
        { speaker = "Val", text = "Mmm... qué manos más calientes tienes. ¿Siempre están así o es que también estás un poquito nervioso?", duration = 4.6, tone = "valAccent" },
        { speaker = "Tú", text = "Un poco de las dos cosas, la verdad. Pero contigo se me pasa rápido.", duration = 4.0, tone = "player" },
        { speaker = "Val", text = "Me gusta eso... me hace sentir que no tenemos ninguna prisa.", duration = 4.0, tone = "valSoft" }
    },
    {
        { speaker = "Val", text = "Mis amigas siempre me toman el pelo porque parezco la típica chica formal de té de tila y manta.", duration = 4.6, tone = "valSoft" },
        { speaker = "Val", text = "Si supieran los libros que guardo en el cajón de la mesilla... se caían de espaldas.", duration = 4.4, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Oye, pregunta tonta de primera cita... ¿qué te hizo acercarte a hablarme en la librería?", duration = 4.4, tone = "valSoft" },
        { speaker = "Tú", text = "Que llevabas cinco minutos sonriéndole a un libro de bolsillo como si te acabara de contar un secreto.", duration = 4.6, tone = "player" },
        { speaker = "Val", text = "Ay, qué vergüenza... no sabía que se me notaba tanto. Sigue acariciándome así, anda.", duration = 4.2, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Mira que se nos ha quedado el té helado en la mesilla... y no me importa nada.", duration = 4.2, tone = "valSoft" },
        { speaker = "Val", text = "Hacía muchísimo tiempo que no estaba tan a gusto con alguien tan cerca.", duration = 4.2, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Oye... me estás haciendo perder el hilo de todo lo que te iba a contar, ¿sabes?", duration = 4.2, tone = "valAccent" },
        { speaker = "Val", text = "Cada vez que pasas la mano tan despacio por mi pecho noto que ya no tengo nada de frío...", duration = 4.4, tone = "valAccent" }
    }
}

-- Hilo 2: Curiosidades de libros y comentarios mientras le sobas por fuera todavía "en frío" o templada
Dialogues.bookTriviaCold = {
    {
        { speaker = "Val", text = "Eh, despacito por ahí fuera... ¿sabías que en las novelas victorianas no podían escribir nada de esto?", duration = 4.8, tone = "valSoft" },
        { speaker = "Val", text = "Se tiraban tres páginas hablando de 'una brisa tibia moviendo las cortinas' para decir exactamente lo que estás haciendo.", duration = 5.0, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Hace un mes leí una novela japonesa donde decían que la piel tiene memoria del calor de unas manos.", duration = 4.8, tone = "valSoft" },
        { speaker = "Val", text = "Pensé que era una exageración poética... hasta ahora mismo.", duration = 4.0, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "En los libros que me leo en el metro siempre sueltan frases rarísimas, en plan 'sus dedos trazaban constelaciones'.", duration = 5.0, tone = "valSoft" },
        { speaker = "Val", text = "Si me dices eso en voz alta me da la risa floja... pero oye, no pares de rozarme así de suave.", duration = 4.6, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Confesión absurda: más de una vez he leído escenas bastante subidas de tono en el metro a las ocho de la mañana.", duration = 5.0, tone = "valSoft" },
        { speaker = "Val", text = "Poniendo cara súper seria, como si estuviera leyendo economía... aunque ahora me cuesta bastante más disimular.", duration = 4.8, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "A mí los libros que van al grano en el primer capítulo me aburren un montón.", duration = 4.4, tone = "valSoft" },
        { speaker = "Val", text = "Me encanta el 'slow burn', cuando la tensión tarda páginas en subir... mmm, justo así, sin correr.", duration = 4.8, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Iba a contarte una anécdota buenísima de una escritora francesa del siglo XVIII, pero...", duration = 4.6, tone = "valSoft" },
        { speaker = "Val", text = "Ay... justo ahí. Se me acaba de borrar el nombre de la cabeza.", duration = 4.0, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Vale... oficialmente me rindo con las referencias literarias.", duration = 4.0, tone = "valAccent" },
        { speaker = "Val", text = "Me estás poniendo a cien solo con rozarme por fuera, así no hay quien se haga la interesante...", duration = 4.4, tone = "valHot" }
    }
}

-- Respuestas cariñosas cuando intenta ir directo al interior estando aún fría
Dialogues.coldBelowGuard = {
    "Eh, despacio, aventurero... que todavía estoy fría. Quédate un poquito más arriba y sígueme dando charla.",
    "Jaja, qué directo eres... aguanta un segundo, anda. Acaríciame despacio el pecho primero para que entre en calor.",
    "Oye, que todavía vamos por el primer capítulo... no te saltes los preliminares, que son mi parte favorita.",
    "Todavía me tenso un poco si intentas entrar ya. Dame un par de caricias suaves arriba o por fuera y verás cómo me relajo."
}

-- Reacciones de transición y detalles descubribles
Dialogues.micro = {
    firstTouch = "Mmm... qué gusto. Tenía las manos heladas de la calle y tú estás súper calentito.",
    chestOverCloth = "Incluso a través de la tela me das escalofríos... si cierras la mano entera puedes apartarme la ropa despacio.",
    chestSwitchSide = "Ah, menos mal... ya pensaba que el otro lado se iba a poner celoso.",
    clothStretchGentle = "Oye, qué despacio tiras de la tela... me pone nerviosa para bien.",
    underwearBeforeTop = "¿Directo abajo dejándome la ropa de arriba puesta? Qué atrevido eres, madre mía... bueno, tampoco te voy a parar.",
    underwearCleared = "Ay... vale, ahora ya no queda nada entre tus dedos y yo. Tómate tu tiempo, por favor.",
    wetCloth = "Madre mía... mira cómo me has dejado la tela, está completamente empapada.",
    tooSlowHot = "Mmm... no vayas tan flojito ahora, dale un puntito más de ritmo, por favor...",
    idleCuriosidad = "¿Todo bien? Si te da corte puedes seguir, eh... que no muerdo. Cuéntame algo o acaríciame despacio.",
    idleConfianza = "Oye... no quites la mano justo ahora que estaba empezando a entrar en calor.",
    idleRitmo = "¡Eh! No me dejes así a medias ahora que ya me tienes temblando...",
    idleUmbral = "No pares, por favor... ¡que estaba justo al borde!",
    idleReposo = "Qué a gusto se está así... si quieres seguir masajeándome arriba un poquito mientras charlamos, yo encantada.",
    idleSegundoDespertar = "Oye, no me enciendas otra vez para luego quedarte quieto... ven aquí.",
    idleEpilogo = "Qué paz da oír la lluvia contigo aquí... no me apetece moverme de tu lado en toda la noche.",
    massageRelaxed = "Mmm... qué maravilla de masaje. Ya casi se me ha pasado ese cosquilleo tan fuerte de abajo..."
}

-- ============================================================================
-- FASE II: REPOSO TRAS EL PRIMER PICO (MASAJE TRANQUILO + CHARLA PROFUNDA)
-- ============================================================================

Dialogues.afterglowIntroGentle = {
    { speaker = "Val", text = "Uff... dame un segundo para recuperar el aire... ha sido una auténtica pasada.", duration = 4.6, tone = "valAccent" },
    { speaker = "Val", text = "Ahora mismo tengo la zona de abajo supersensible... quédate aquí arriba masajeándome despacito mientras hablamos un rato, ¿vale?", duration = 5.4, tone = "valSoft" }
}

Dialogues.afterglowIntroPassionate = {
    { speaker = "Val", text = "Madre mía... me has hecho saltarme tres capítulos de golpe, todavía tengo el corazón desbocado.", duration = 4.8, tone = "valHot" },
    { speaker = "Val", text = "Espera un poco antes de volver abajo que me da hasta corriente... dame un masaje tranquilo arriba y cuéntame algo mientras bajo las pulsaciones.", duration = 5.4, tone = "valAccent" }
}

-- 6 conversaciones íntimas de sobremesa mientras la masajeas suavemente tras el primer pico
Dialogues.afterglowChats = {
    {
        { speaker = "Val", text = "Qué gusto da esto... ¿te has fijado en las pilas de libros que tengo hasta en el pasillo?", duration = 4.6, tone = "valSoft" },
        { speaker = "Val", text = "El piso es enano, pero cada vez que intento regalar alguno me da pena y acabo comprando otra estantería.", duration = 4.8, tone = "valAccent" },
        { speaker = "Tú", text = "A mí me parece que tiene mucho encanto. Da la sensación de que aquí dentro no pasa el tiempo.", duration = 4.4, tone = "player" }
    },
    {
        { speaker = "Val", text = "Oye, ahora que ya no tengo vergüenza de casi nada... te cuento un secreto tonto.", duration = 4.4, tone = "valSoft" },
        { speaker = "Val", text = "Llevo dos años escribiendo una novela en una libreta por las noches. No se la he enseñado a nadie todavía.", duration = 5.0, tone = "valAccent" },
        { speaker = "Tú", text = "Pues cuando te atrevas, quiero ser el primer lector. Y prometo no juzgar si hay escenas subidas de tono.", duration = 4.8, tone = "player" },
        { speaker = "Val", text = "Jaja, cállate... ahora después de hoy seguro que me toca reescribir algún capítulo entero.", duration = 4.4, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Pero basta de hablar solo de mí... cuéntame qué haces tú los domingos cuando llueve así.", duration = 4.6, tone = "valSoft" },
        { speaker = "Tú", text = "Música tranquila, café largo y perder la tarde sin mirar el reloj. Aunque hoy el plan ha mejorado bastante.", duration = 4.8, tone = "player" },
        { speaker = "Val", text = "Mmm... qué bien suenas cuando hablas así bajito. Sigue masajeándome así, que me derrito.", duration = 4.4, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "¿Sabes qué es lo más raro de hoy? Normalmente después de algo tan íntimo me entraría vértigo o ganas de poner distancia.", duration = 5.2, tone = "valSoft" },
        { speaker = "Val", text = "Pero contigo siento que podría quedarme horas charlando así, sin hacerme la interesante ni pensar qué toca decir.", duration = 5.0, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Por cierto... todavía me tiemblan un poquito las piernas de antes, ¿eh? Qué bien sabes escuchar lo que te pide el cuerpo.", duration = 5.0, tone = "valAccent" },
        { speaker = "Tú", text = "Tampoco me lo has puesto difícil... cuando te sueltas eres imposible de ignorar.", duration = 4.4, tone = "player" },
        { speaker = "Val", text = "Ay, qué sonrisa más peligrosa tienes... sigue así de despacio.", duration = 4.0, tone = "valSoft" }
    },
    {
        { speaker = "Val", text = "Oye... llevo un rato notando que tu masaje tan tranquilo empieza a tener un efecto secundario...", duration = 4.8, tone = "valAccent" },
        { speaker = "Val", text = "Ya no estoy nada cansada. De hecho, si bajas a rozarme despacio por fuera, creo que ya puedo con otro asalto...", duration = 5.0, tone = "valHot" }
    }
}

-- Comentarios cuando rozas suavemente por fuera durante el reposo (al bajar la hipersensibilidad)
Dialogues.afterglowTease = {
    {
        { speaker = "Val", text = "Mmm... vale, ya no me da tanto calambre ahí abajo. Ahora empieza a dar un cosquilleo bastante peligroso...", duration = 4.8, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Oye, me habías prometido un masaje tranquilo para recuperar el aire... y mírame cómo me estás poniendo otra vez.", duration = 4.8, tone = "valAccent" }
    },
    {
        { speaker = "Val", text = "Jaja, qué malo eres... sabes de sobra que si me rozas así despacito me vuelves a encender en diez segundos.", duration = 4.8, tone = "valHot" }
    },
    {
        { speaker = "Val", text = "Vale, me rindo... ya se me ha pasado la sensibilidad del todo. Ven, vamos a por el segundo capítulo.", duration = 4.6, tone = "valHot" }
    }
}

-- Guardias cuando intenta ir abajo mientras todavía está hipersensible tras el primer pico
Dialogues.hypersensitiveGuard = {
    "¡Ay, quieto, quieto! Que todavía tengo eso supersensible del primer pico... masajéame arriba despacio un ratito, porfa.",
    "¡Uf! Me da hasta escalofrío si me tocas ahí ya... dame un minuto de masaje tranquilo en el pecho mientras charlamos.",
    "Jaja, qué impaciente... déjame recuperar la sensibilidad ahí abajo o voy a saltar de la cama. Quédate arriba un poco más.",
    "Todavía chispea demasiado ahí abajo... un poquito más de masaje suave arriba y en nada vuelvo a estar lista."
}

-- Arranque de Fase II activa (segundo despertar: más cómplice, directa y exigente)
Dialogues.secondAwakeningIntro = {
    { speaker = "Val", text = "¿Ves lo que has hecho? Te pido un masaje tranquilo para charlar de la vida y ya me tienes otra vez empapada.", duration = 4.8, tone = "valHot" },
    { speaker = "Val", text = "Esta vez ya no me da ningún corte... combíname el pecho con dos dedos bien profundo y llévame al límite otra vez.", duration = 5.0, tone = "valAccent" }
}

Dialogues.phase2Exterior = {
    "Mmm... qué distinto se siente la segunda vez, está todo mucho más sensible...",
    "Sí, rózame despacio ahí fuera... me vuelves a subir el pulso en nada.",
    "Qué locura lo rápido que respondo a tus dedos ahora...",
    "Joder, cómo me gusta cuando juegas por fuera antes de volver a hundirlos..."
}

Dialogues.phase2Interior = {
    "¡Ah...! La segunda vez se nota muchísimo más hondo... sigue con ese ritmo firme.",
    "Sí, dos dedos así de profundo... y no te olvides de volver al pecho de vez en cuando.",
    "Joder, qué bien me tienes cogido el punto ya... me estás volviendo loca.",
    "Mmm... así, constante, sin chocar fuerte pero llegando bien al fondo..."
}

Dialogues.phase2Umbral = {
    "¡Ah, joder...! Esta vez viene muchísimo más fuerte... ¡no cambies el ritmo ahora!",
    "¡Sí, sí, justo ahí dentro! Sigue constante que me corro otra vez...",
    "¡No pares, por favor...! Me tiembla todo el cuerpo... ¡un segundo más así!",
    "¡Madre mía, qué barbaridad...! Sigue profundo, ¡que ya estoy!"
}

-- Finales definitivos tras culminar la Fase II (2.º pico)
Dialogues.endings = {
    romantica = {
        { speaker = "Val", text = "Uff... dos veces en nuestra primera cita, y entre medias hablando de libros y de nuestra vida como si nos conociéramos de años.", duration = 5.4, tone = "valAccent" },
        { speaker = "Val", text = "Me has cuidado en cada segundo... oficialmente acabas de superar cualquier novela romántica de mi estantería.", duration = 5.0, tone = "valSoft" },
        { speaker = "Val", text = "Ya ha dejado casi de llover, pero no te vayas... quédate a dormir hoy conmigo, ¿vale?", duration = 4.8, tone = "valAccent" }
    },
    apasionada = {
        { speaker = "Val", text = "Madre mía... entre los tirones de ropa, el masaje que acabó en incendio y este segundo pico me has dejado sin fuerzas.", duration = 5.4, tone = "valHot" },
        { speaker = "Val", text = "Nunca habría imaginado que me iba tanto este punto tuyo tan intenso... pero oye, qué química más bestia tenemos.", duration = 5.0, tone = "valAccent" },
        { speaker = "Val", text = "Ven, túmbate a mi lado y respira conmigo un rato... mañana me invitas tú al desayuno por los daños colaterales.", duration = 5.0, tone = "valSoft" }
    },
    noche_entera = {
        { speaker = "Val", text = "Te he contado casi toda mi vida, mis manías con los libros y hasta lo de mi novela secreta... y encima me has hecho correrme dos veces así.", duration = 5.6, tone = "sweet" },
        { speaker = "Val", text = "Creo que hoy no ha sido solo una primera cita... ha sido el mejor capítulo uno que me podrían haber escrito.", duration = 5.2, tone = "valAccent" },
        { speaker = "Val", text = "Quédate toda la noche. Mañana te hago un té caliente de verdad y te dejo leer la primera página de mi libreta.", duration = 5.2, tone = "valSoft" }
    },
    segunda_oportunidad = {
        { speaker = "Val", text = "Oye... la verdad es que antes me agobié un poco y pensé que la noche se iba a torcer del todo.", duration = 5.0, tone = "valSoft" },
        { speaker = "Val", text = "Pero cómo supiste parar, escucharme y empezar otra vez despacio me ganó por completo... gracias por cuidarme al final.", duration = 5.4, tone = "valAccent" },
        { speaker = "Val", text = "Quédate aquí conmigo oyendo la lluvia. Al final ha merecido muchísimo la pena darte esa segunda oportunidad.", duration = 5.0, tone = "sweet" }
    }
}

-- ============================================================================
-- RUTA DE LÍMITES, MAL TRATO, RECONCILIACIÓN Y FINAL MALO
-- ============================================================================

Dialogues.badRoute = {
    -- Quitarle la ropa de primeras sin haber charlado ni calentado
    earlyStripTop = {
        "¡Oye, espera! ¿Pero qué haces quitándome la ropa ya si acabamos de sentarnos? Me has pillado completamente en frío...",
        "¡Eh, para un poco! Te he dicho que voy despacio y ya me has quitado todo lo de arriba sin ni siquiera hablar conmigo..."
    },
    earlyStripUnderwear = "¡Eh, quieto! ¿Pero tú de qué vas bajándome las bragas nada más empezar? Acabamos de subir a mi cuarto, no me gusta nada eso.",

    -- Tocar su zona íntima / borde exterior de primeras sin que te lo pida
    earlyIntimateTouch = {
        "¡Eh, ahí abajo no todavía! Acabamos de sentarnos, ¿puedes empezar por arriba y charlar un poco conmigo?",
        "Oye, te acabo de decir que ahí abajo todavía no... me pone muy tensa sentir que vas directo a lo tuyo sin escucharme.",
        "En serio, para ya con eso. Si vas a ignorar que te digo que estoy fría, se me van a quitar las ganas de todo."
    },

    -- Ir demasiado rápido o brusco repetidamente
    roughSpeedWarnings = {
        "Eh, despacio... no vayas tan rápido, que no es una carrera.",
        "¡Oye, que me haces daño si vas tan brusco! Baja el ritmo, por favor.",
        "¿Por qué corres tanto? Así no siento nada bonito, solo me pones nerviosa...",
        "Para ya, en serio... estás yendo súper brusco y no me estás haciendo ni caso."
    },

    -- Acciones inesperadas o que no quiere en ese momento
    tornClothCold = "¡Oye, pero qué haces rompiéndome la ropa así de primeras! Qué susto me has dado... así no, ¿eh?",
    hyperInsist = "¡Que te he dicho que me duele y me da corriente ahí abajo ahora mismo! ¿Por qué no escuchas cuando te pido calma?",
    twoFingersTooSoon = "Oye, para... te he pedido que empieces con un solo dedo, me estás agobiando al forzar así.",
    cavityHitHard = "¡Ay, cuidado! No empujes tan fuerte contra el fondo, que me haces daño...",
    highTensionWarn = "Espera... me estoy tensando muchísimo. Baja el ritmo o para un segundo, por favor.",

    -- Entrada al estado 'incomoda' (se cierra físicamente) según causa principal
    incomodaIntro = {
        ropa = {
            { speaker = "Val", text = "Para un momento, por favor... me has quitado o roto la ropa demasiado rápido y me siento súper violenta.", duration = 5.0, tone = "warn" },
            { speaker = "Val", text = "Suelta la mano un segundo o acaríciame muy despacio arriba, necesito bajar los nervios antes de seguir.", duration = 5.0, tone = "valSoft" }
        },
        limites = {
            { speaker = "Val", text = "Eh, basta un segundo... te he pedido varias veces que no fueras ahí abajo todavía y has seguido igual.", duration = 5.0, tone = "warn" },
            { speaker = "Val", text = "Me acabo de enfriar del todo. Dame un respiro sin tocarme o ve muy suave arriba si quieres que sigamos.", duration = 5.0, tone = "valSoft" }
        },
        brusquedad = {
            { speaker = "Val", text = "Para, para... tengo el cuerpo completamente tenso. Vas demasiado rápido y brusco conmigo.", duration = 4.8, tone = "warn" },
            { speaker = "Val", text = "Respira un momento conmigo y suelta la mano, o acaricia arriba súper despacio... si no, mejor lo dejamos.", duration = 5.2, tone = "valSoft" }
        }
    },

    -- Si sigues molestándola estando ya incómoda
    incomodaInsist = {
        "¡Que pares! Te acabo de pedir un respiro, no me toques así ahora.",
        "¿En serio vas a seguir insistiendo cuando ves que estoy cerrada y tensa? Último aviso..."
    },

    -- Reconciliación cuando el jugador para/da espacio o la calma con extrema suavidad
    apologySpace = {
        { speaker = "Tú", text = "Perdona, Val... me he dejado llevar y he ido demasiado rápido. Tómate todo el tiempo que necesites.", duration = 4.6, tone = "player" },
        { speaker = "Val", text = "Gracias por parar... de verdad me había agobiado un poco. Quédate tranquilo un segundo y volvemos a empezar despacio.", duration = 4.8, tone = "valSoft" }
    },
    reconciliationDone = {
        { speaker = "Val", text = "Vale... ya he soltado los hombros. Me importa mucho que hayas sabido frenar cuando te lo he pedido.", duration = 4.8, tone = "valAccent" },
        { speaker = "Val", text = "Hacemos borrón y cuenta nueva, ¿sí? Pero esta vez escúchame y llévame a mi ritmo.", duration = 4.6, tone = "valSoft" }
    },

    -- Final Malo ('cita_rota'): corta la cita según lo que hiciste mal
    citaRota = {
        ropa = {
            { speaker = "Val", text = "Mira, ya basta. Te invito a subir a mi casa para conocernos y te lanzas a quitarme o romperme la ropa sin escucharme.", duration = 5.4, tone = "warn" },
            { speaker = "Val", text = "Me he sentido súper incómoda... creo que es mejor que cojas tu chaqueta y dejemos la cita aquí.", duration = 5.0, tone = "valSoft" }
        },
        limites = {
            { speaker = "Val", text = "Lo siento, pero hasta aquí. Te he pedido varias veces que respetaras mi ritmo y has seguido tocando donde no quería.", duration = 5.4, tone = "warn" },
            { speaker = "Val", text = "Se me han quitado las ganas por completo... prefiero que te vayas, de verdad.", duration = 4.8, tone = "valSoft" }
        },
        brusquedad = {
            { speaker = "Val", text = "Esto no tiene nada que ver con lo que me imaginaba contigo. Parece que tengas prisa por tachar una casilla en vez de estar conmigo.", duration = 5.6, tone = "warn" },
            { speaker = "Val", text = "Estoy completamente fría y tensa... mejor lo dejamos aquí. Buenas noches.", duration = 4.8, tone = "valSoft" }
        }
    },

    citaRotaTouch = "Por favor, ya te he dicho que lo dejamos aquí. Pulsa [F5] si quieres volver a empezar la cita escuchándome."
}

-- Mazos progresivos (sensual -> explícito) para fases calientes sin repetir seguido
Dialogues.exteriorWarm = {
    "Mmm... sí, roza justo el borde así, qué cosquilleo más rico...",
    "Ay, joder... me encanta cuando pasas despacito por fuera antes de volver a entrar.",
    "Estoy empapada ya... ¿notas lo suave que resbala ahí fuera?",
    "Me tiemblan los muslos cada vez que haces eso..."
}

Dialogues.interiorConfianza = {
    "Mmm... qué caliente se nota cuando te mueves tan despacio ahí dentro.",
    "Nunca habría pensado que una primera cita se sentiría así de bien...",
    "Sigue con ese ritmo suave... me estás derritiendo entera.",
    "Qué bien encajas... no tengas prisa, déjame disfrutarlo."
}

Dialogues.interiorRitmo = {
    "Uf... sí, así... con dos dedos te noto muchísimo más profundo...",
    "Joder, qué ritmo llevas... ya no puedo ni pensar en otra cosa.",
    "¡Ah...! Sigue subiendo y bajando así, no pierdas la cadencia.",
    "Me tienes totalmente abierta para ti... qué locura cómo se siente."
}

Dialogues.interiorUmbral = {
    "¡Sí, justo ahí! No cambies el ritmo ahora, por favor...",
    "Joder, qué profundo... sigue así que me voy a correr ya...",
    "¡Ah, ah...! Estoy empapada, no pares, no pares...",
    "¡Me tienes al límite! Un poquito más así, constante..."
}

return Dialogues
