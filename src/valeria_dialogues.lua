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
    idleEpilogo = "Qué paz da oír la lluvia contigo aquí... si te apetece seguir luego, aquí sigo."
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
