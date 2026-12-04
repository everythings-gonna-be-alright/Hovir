#if DEBUG
import Foundation

/// Sample content for the App Store screenshots, in each language the store page is in (written for them: no
/// real person's or publication's text). en and uk are the originals; the others are the same scenes.
/// The conversation is between the language and English (uk: Ukrainian and English), one phrase each in turn.
struct DemoContent {
    /// the article in the player: title, then paragraphs
    let article: [String]
    /// the conversation: (what was said, its language, the translation)
    let talk: [(String, String, String)]
    /// the chat around the keyboard: name, status, "Today 9:38", three bubbles (theirs, mine, theirs), the message being written
    let chat: (name: String, status: String, today: String, bubbles: [String], typing: String)
    /// History: a reminder (dictated, with its translation), a keyboard message, a voice message, and short notes
    let reminder: (String, String)
    let keyboardNote: String
    let voiceMessage: String
    let notes: [String]

    /// the language, else English
    static func of(_ lang: String) -> DemoContent { all[lang] ?? all["en"]! }

    static let all: [String: DemoContent] = [
        "en": DemoContent(
            article: DemoArticle.enParts,
            talk: [("Привіт! Де вокзал?", "uk", "Hi! Where is the station?"),
                   ("Go straight, then turn left.", "en", "Ідіть прямо, потім ліворуч."),
                   ("Дякую, це далеко?", "uk", "Thank you, is it far?"),
                   ("About ten minutes on foot.", "en", "Приблизно десять хвилин пішки.")],
            chat: ("Anna", "online", "Today 9:38",
                   ["Are you still coming to the meeting?", "Yes! Leaving the office now 🏃", "Great, everyone's already here ☕️"],
                   "Running 5 minutes late, see you at the café"),
            reminder: ("Remind me to send the contract to Mark before Friday, and book a table for four at seven.",
                       "Нагадай надіслати договір Маркові до пʼятниці й забронювати столик на чотирьох на сьому."),
            keyboardNote: "On my way, see you in ten minutes!",
            voiceMessage: "Hi! I'll be a little late, I'll bring everything you asked for, and a cake.",
            notes: ["Call the dentist about Tuesday.", "Pick up the parcel at the post office."]),
        "uk": DemoContent(
            article: DemoArticle.ukParts,
            talk: [("Привіт! Де вокзал?", "uk", "Hi! Where is the station?"),
                   ("Go straight, then turn left.", "en", "Ідіть прямо, потім ліворуч."),
                   ("Дякую, це далеко?", "uk", "Thank you, is it far?"),
                   ("About ten minutes on foot.", "en", "Приблизно десять хвилин пішки.")],
            chat: ("Ганна", "у мережі", "Сьогодні 9:38",
                   ["Ти ще будеш на зустрічі?", "Так! Уже виходжу з офісу 🏃", "Чудово, всі вже тут ☕️"],
                   "Запізнююся на 5 хвилин, побачимося в кавʼярні"),
            reminder: ("Нагадай надіслати договір Маркові до пʼятниці й забронювати столик на чотирьох на сьому.",
                       "Remind me to send the contract to Mark before Friday and book a table for four at seven."),
            keyboardNote: "Уже їду, буду за десять хвилин!",
            voiceMessage: "Привіт! Буду трохи пізніше, візьму все, що ти просила, і ще торт.",
            notes: ["Подзвонити стоматологу щодо вівторка.", "Забрати посилку на пошті."]),
        "es": DemoContent(
            article: ["Por qué las canciones se recuerdan mejor que las listas",
                      "Intenta recordar la lista de la compra de la semana pasada: casi todo se ha ido. Pero el estribillo de una canción que oíste hace años vuelve en un segundo, palabra por palabra.",
                      "La melodía da forma a las palabras. El ritmo le dice a la memoria dónde empieza y acaba cada verso, y la rima anticipa la palabra siguiente.",
                      "Los maestros lo usan desde hace siglos: la canción del abecedario, las tablas de multiplicar con rima, los planetas con música.",
                      "Así que la próxima vez que algo tenga que quedarse, dilo en voz alta y con ritmo. Tus oídos pueden recordar lo que tus ojos olvidan."],
            talk: [("¡Hola! ¿Dónde está la estación?", "es", "Hi! Where is the station?"),
                   ("Go straight, then turn left.", "en", "Siga recto y luego gire a la izquierda."),
                   ("Gracias, ¿está lejos?", "es", "Thank you, is it far?"),
                   ("About ten minutes on foot.", "en", "Unos diez minutos a pie.")],
            chat: ("Ana", "en línea", "Hoy 9:38",
                   ["¿Sigues viniendo a la reunión?", "¡Sí! Salgo ya de la oficina 🏃", "Genial, ya están todos aquí ☕️"],
                   "Llego 5 minutos tarde, nos vemos en el café"),
            reminder: ("Recuérdame enviar el contrato a Marcos antes del viernes y reservar mesa para cuatro a las siete.",
                       "Remind me to send the contract to Marcos before Friday and book a table for four at seven."),
            keyboardNote: "¡Voy de camino, llego en diez minutos!",
            voiceMessage: "¡Hola! Llegaré un poco tarde, llevo todo lo que me pediste y una tarta.",
            notes: ["Llamar al dentista por lo del martes.", "Recoger el paquete en correos."]),
        "it": DemoContent(
            article: ["Perché le canzoni si ricordano meglio delle liste",
                      "Prova a ricordare la lista della spesa della settimana scorsa: quasi tutto è sparito. Eppure il ritornello di una canzone sentita anni fa torna in un attimo, parola per parola.",
                      "La melodia dà forma alle parole. Il ritmo dice alla memoria dove inizia e finisce ogni verso, e la rima suggerisce la parola successiva.",
                      "Gli insegnanti lo sanno da secoli: la canzone dell'alfabeto, le tabelline in rima, i pianeti in musica.",
                      "Quindi la prossima volta che qualcosa deve restare, dillo ad alta voce e a ritmo. Le orecchie ricordano ciò che gli occhi dimenticano."],
            talk: [("Ciao! Dov'è la stazione?", "it", "Hi! Where is the station?"),
                   ("Go straight, then turn left.", "en", "Vada dritto, poi giri a sinistra."),
                   ("Grazie, è lontano?", "it", "Thank you, is it far?"),
                   ("About ten minutes on foot.", "en", "Circa dieci minuti a piedi.")],
            chat: ("Anna", "online", "Oggi 9:38",
                   ["Vieni ancora alla riunione?", "Sì! Esco ora dall'ufficio 🏃", "Perfetto, ci sono già tutti ☕️"],
                   "Arrivo con 5 minuti di ritardo, ci vediamo al bar"),
            reminder: ("Ricordami di mandare il contratto a Marco entro venerdì e di prenotare un tavolo per quattro alle sette.",
                       "Remind me to send the contract to Marco by Friday and book a table for four at seven."),
            keyboardNote: "Sto arrivando, ci vediamo tra dieci minuti!",
            voiceMessage: "Ciao! Arrivo un po' tardi, porto tutto quello che mi hai chiesto e una torta.",
            notes: ["Chiamare il dentista per martedì.", "Ritirare il pacco in posta."]),
        "pt": DemoContent(
            article: ["Por que as músicas ficam na memória mais que as listas",
                      "Tente lembrar a lista de compras da semana passada: quase tudo sumiu. Mas o refrão de uma música que você ouviu anos atrás volta num segundo, palavra por palavra.",
                      "A melodia dá forma às palavras. O ritmo diz à memória onde cada verso começa e termina, e a rima sugere a próxima palavra.",
                      "Professores usam isso há séculos: a música do alfabeto, a tabuada rimada, os planetas com melodia.",
                      "Então, da próxima vez que algo precisar ficar, diga em voz alta e com ritmo. Seus ouvidos podem lembrar o que seus olhos esquecem."],
            talk: [("Olá! Onde fica a estação?", "pt", "Hi! Where is the station?"),
                   ("Go straight, then turn left.", "en", "Siga em frente e depois vire à esquerda."),
                   ("Obrigado, é longe?", "pt", "Thank you, is it far?"),
                   ("About ten minutes on foot.", "en", "Cerca de dez minutos a pé.")],
            chat: ("Ana", "online", "Hoje 9:38",
                   ["Você ainda vem para a reunião?", "Sim! Saindo do escritório agora 🏃", "Ótimo, já está todo mundo aqui ☕️"],
                   "Vou atrasar 5 minutos, te vejo no café"),
            reminder: ("Me lembre de enviar o contrato ao Marcos antes de sexta e reservar uma mesa para quatro às sete.",
                       "Remind me to send the contract to Marcos before Friday and book a table for four at seven."),
            keyboardNote: "Estou a caminho, chego em dez minutos!",
            voiceMessage: "Oi! Vou chegar um pouco atrasado, levo tudo o que você pediu e um bolo.",
            notes: ["Ligar para o dentista sobre terça.", "Buscar a encomenda no correio."]),
        "fr": DemoContent(
            article: ["Pourquoi les chansons restent plus que les listes",
                      "Essayez de vous souvenir de la liste de courses de la semaine dernière : presque tout a disparu. Pourtant, le refrain d'une chanson entendue il y a des années revient en une seconde, mot pour mot.",
                      "La mélodie donne une forme aux mots. Le rythme indique à la mémoire où chaque vers commence et finit, et la rime annonce le mot suivant.",
                      "Les enseignants l'utilisent depuis des siècles : la chanson de l'alphabet, les tables de multiplication en rimes, les planètes en musique.",
                      "Alors la prochaine fois que quelque chose doit rester, dites-le à voix haute, en rythme. Vos oreilles retiennent ce que vos yeux oublient."],
            talk: [("Bonjour ! Où est la gare ?", "fr", "Hi! Where is the station?"),
                   ("Go straight, then turn left.", "en", "Allez tout droit, puis tournez à gauche."),
                   ("Merci, c'est loin ?", "fr", "Thank you, is it far?"),
                   ("About ten minutes on foot.", "en", "Environ dix minutes à pied.")],
            chat: ("Anne", "en ligne", "Aujourd'hui 9:38",
                   ["Tu viens toujours à la réunion ?", "Oui ! Je quitte le bureau 🏃", "Super, tout le monde est déjà là ☕️"],
                   "J'ai 5 minutes de retard, on se voit au café"),
            reminder: ("Rappelle-moi d'envoyer le contrat à Marc avant vendredi et de réserver une table pour quatre à sept heures.",
                       "Remind me to send the contract to Marc before Friday and book a table for four at seven."),
            keyboardNote: "J'arrive, je suis là dans dix minutes !",
            voiceMessage: "Salut ! J'aurai un peu de retard, j'apporte tout ce que tu m'as demandé et un gâteau.",
            notes: ["Appeler le dentiste pour mardi.", "Récupérer le colis à la poste."]),
        "de": DemoContent(
            article: ["Warum wir Lieder länger behalten als Listen",
                      "Versuch, dich an die Einkaufsliste der letzten Woche zu erinnern: Fast alles ist weg. Doch der Refrain eines Liedes, das du vor Jahren gehört hast, ist sofort wieder da, Wort für Wort.",
                      "Die Melodie gibt Wörtern eine Form. Der Rhythmus zeigt dem Gedächtnis, wo jede Zeile beginnt und endet, und der Reim kündigt das nächste Wort an.",
                      "Lehrer nutzen das seit Jahrhunderten: das ABC-Lied, gereimte Einmaleins-Reihen, die Planeten als Melodie.",
                      "Wenn also das nächste Mal etwas hängen bleiben soll, sprich es laut und im Takt. Deine Ohren behalten, was deine Augen vergessen."],
            talk: [("Hallo! Wo ist der Bahnhof?", "de", "Hi! Where is the station?"),
                   ("Go straight, then turn left.", "en", "Gehen Sie geradeaus und dann links."),
                   ("Danke, ist es weit?", "de", "Thank you, is it far?"),
                   ("About ten minutes on foot.", "en", "Etwa zehn Minuten zu Fuß.")],
            chat: ("Anna", "online", "Heute 9:38",
                   ["Kommst du noch zum Meeting?", "Ja! Ich verlasse gerade das Büro 🏃", "Super, alle sind schon da ☕️"],
                   "Bin 5 Minuten zu spät, wir sehen uns im Café"),
            reminder: ("Erinnere mich, Markus den Vertrag vor Freitag zu schicken und einen Tisch für vier um sieben zu reservieren.",
                       "Remind me to send Markus the contract before Friday and book a table for four at seven."),
            keyboardNote: "Bin unterwegs, in zehn Minuten da!",
            voiceMessage: "Hallo! Ich komme etwas später, ich bringe alles mit, worum du gebeten hast, und einen Kuchen.",
            notes: ["Zahnarzt wegen Dienstag anrufen.", "Paket bei der Post abholen."]),
    ]
}
#endif
