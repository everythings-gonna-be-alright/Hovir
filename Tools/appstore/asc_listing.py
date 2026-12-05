#!/usr/bin/env python3
"""Hovir's App Store listing for a version in every language the app speaks: name, subtitle, description,
keywords, What's New, promotional text. Creates the store localizations that are missing (screenshots fall back
to the English ones) and updates the rest.

  python3 -I Tools/appstore/asc_listing.py 1.4.0            # dry run
  python3 -I Tools/appstore/asc_listing.py 1.4.0 --apply

Same API key as asc_tips.py.
"""
import importlib.util, os, sys

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("asc", os.path.join(here, "asc_tips.py"))
asc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asc)
call = asc.call
APPLY = "--apply" in sys.argv
VERSION = next((a for a in sys.argv[1:] if not a.startswith("--")), "1.4.1")
APP = "6840847847"
SUPPORT = "https://github.com/everythings-gonna-be-alright/hovir"
PRIVACY = "https://github.com/everythings-gonna-be-alright/hovir/blob/main/PRIVACY.md"

L = {}

L["en-US"] = dict(
    name=None, subtitle=None,  # kept as they are
    keywords="speech to text,dictation,transcribe,translator,text to speech,read aloud,offline,keyboard,ukrainian",
    promo="Speak, translate and listen in 7 languages, in any app. Dictation, live translation and natural voices - all on your iPhone, nothing sent anywhere.",
    description="""Hovir turns your voice into text and text into voice - in Ukrainian, English, Spanish, Italian, Portuguese, French and German, entirely on your iPhone. No account, no ads, no tracking: what you say never leaves your phone.

DICTATE IN ANY APP
• The Hovir keyboard works everywhere: tap the mic and speak, or type on a full keyboard with autocorrect, suggestions and emoji.
• Recognition runs on your iPhone. Ukrainian and English come with the app; Spanish, Italian, Portuguese, French and German are a free download.
• Hold the mic to say it again, or let Apple Intelligence clean it up on supported iPhones.

TRANSLATE CONVERSATIONS
• Live translation between your language and theirs, phrase by phrase: Hovir hears who is speaking and translates for the other. Read aloud if you like.

LISTEN TO ANYTHING
• Share a web page or selected text from Safari, Notes, Telegram or any app, and Hovir reads it aloud - as written or translated.
• A listening queue, a mini player, speeds up to 2×, and a slider that takes you to any sentence.
• Natural voices that run on your iPhone, including an enhanced Ukrainian voice (beta), and voices of your own.

TRANSCRIBE
• Share a voice message, a recording or a video, and get its text.

HISTORY
• What you dictate, translate and save is kept only on your device. Edit it, copy it, share it or listen to it again.

PRIVATE BY DESIGN
Speech recognition, translation and voices all work on your iPhone. Hovir has no servers, no analytics and no trackers. Languages and voices you choose to download come straight from their public sources.""",
)

L["uk"] = dict(
    name=None, subtitle=None,
    keywords="голос в текст,диктування,розшифровка,перекладач,озвучення,читати вголос,офлайн,клавіатура,українська",
    promo="Говоріть, перекладайте й слухайте сімома мовами в будь-якому застосунку. Диктування, живий переклад і природні голоси - усе на iPhone, нічого не надсилається.",
    description="""Hovir перетворює голос на текст, а текст на голос - українською, англійською, іспанською, італійською, португальською, французькою й німецькою, повністю на вашому iPhone. Без акаунта, реклами й стеження: сказане не залишає телефон.

ДИКТУЙТЕ В БУДЬ-ЯКОМУ ЗАСТОСУНКУ
• Клавіатура Hovir працює всюди: торкніться мікрофона й говоріть або друкуйте на повній клавіатурі з автовиправленням, підказками й емодзі.
• Розпізнавання працює на iPhone. Українська й англійська вже в застосунку; іспанська, італійська, португальська, французька й німецька - безплатне завантаження.
• Утримайте мікрофон, щоб сказати ще раз, або дайте Apple Intelligence виправити текст на сумісних iPhone.

ПЕРЕКЛАДАЙТЕ РОЗМОВИ
• Живий переклад між вашою мовою й мовою співрозмовника, фраза за фразою: Hovir чує, хто говорить, і перекладає для іншого. За бажанням - уголос.

СЛУХАЙТЕ БУДЬ-ЩО
• Поширте вебсторінку чи виділений текст із Safari, Нотаток, Telegram або будь-якого застосунку - і Hovir прочитає його вголос, як є чи в перекладі.
• Черга прослуховування, мініплеєр, швидкість до 2× і повзунок, що переносить до будь-якого речення.
• Природні голоси на iPhone, зокрема покращений український голос (бета), і ваші власні голоси.

РОЗШИФРОВУЙТЕ
• Поширте голосове повідомлення, запис або відео - і отримайте текст.

ІСТОРІЯ
• Те, що ви диктуєте, перекладаєте й зберігаєте, лишається тільки на пристрої. Редагуйте, копіюйте, поширюйте чи слухайте знову.

ПРИВАТНІСТЬ ЗА ЗАДУМОМ
Розпізнавання мовлення, переклад і голоси працюють на iPhone. У Hovir немає серверів, аналітики й трекерів. Мови й голоси, які ви вирішите завантажити, надходять прямо з їхніх публічних джерел.""",
)

L["es-ES"] = dict(
    name="hovir", subtitle="Dictado y traducción privados",
    keywords="voz a texto,dictado,transcribir,traductor,texto a voz,leer en voz alta,sin conexión,teclado",
    promo="Habla, traduce y escucha en 7 idiomas, en cualquier app. Dictado, traducción en directo y voces naturales: todo en tu iPhone, sin enviar nada.",
    whatsnew="""Hovir ya habla siete idiomas y traduce entre ellos.

MÁS IDIOMAS
• Español, italiano, portugués, francés y alemán: descarga un grupo de idiomas una vez y dicta sin conexión en la app y en el teclado.
• La app en ucraniano, inglés, español, italiano, portugués, francés y alemán.

TRADUCIR
• Nuevos pares, como ucraniano ⇄ portugués: Hovir oye quién habla y traduce para el otro.
• Mantén pulsado Traducir para elegir los dos idiomas y descargar lo que falte ahí mismo.

TECLADO
• Hovir Primary y Hovir Secondary: un idioma para cada uno, o Multilingüe.
• Mantén el micrófono tras dictar para repetirlo o reescribirlo con Apple Intelligence.
• Autocorrección como la del sistema, acentos al mantener una letra, la distribución de cada idioma, teclado numérico en campos de números y emoji en la página 123.

ADEMÁS
• Tus propias voces para la voz natural, un tour de bienvenida más claro, propinas opcionales y muchas correcciones.""",
    description="""Hovir convierte tu voz en texto y el texto en voz - en español, inglés, ucraniano, italiano, portugués, francés y alemán, por completo en tu iPhone. Sin cuenta, sin anuncios, sin rastreo: lo que dices nunca sale de tu teléfono.

DICTA EN CUALQUIER APP
• El teclado Hovir funciona en todas partes: toca el micrófono y habla, o escribe con autocorrección, sugerencias y emoji.
• El reconocimiento funciona en tu iPhone. El ucraniano y el inglés vienen con la app; el español, el italiano, el portugués, el francés y el alemán son una descarga gratuita.
• Mantén el micrófono para repetirlo, o deja que Apple Intelligence lo pula en los iPhone compatibles.

TRADUCE CONVERSACIONES
• Traducción en directo entre tu idioma y el suyo, frase a frase: Hovir oye quién habla y traduce para el otro. En voz alta si quieres.

ESCUCHA LO QUE QUIERAS
• Comparte una página web o un texto desde cualquier app y Hovir lo lee en voz alta, tal cual o traducido.
• Cola de escucha, minirreproductor y velocidad hasta 2×.
• Voces naturales que funcionan en tu iPhone, y voces propias.

TRANSCRIBE
• Comparte un mensaje de voz, una grabación o un vídeo y obtén su texto.

PRIVADO POR DISEÑO
Reconocimiento, traducción y voces funcionan en tu iPhone. Hovir no tiene servidores, ni analítica, ni rastreadores.""",
)

L["it"] = dict(
    name="hovir", subtitle="Dettatura e traduzione private",
    keywords="voce in testo,dettatura,trascrivere,traduttore,sintesi vocale,leggere ad alta voce,offline,tastiera",
    promo="Parla, traduci e ascolta in 7 lingue, in ogni app. Dettatura, traduzione dal vivo e voci naturali: tutto sul tuo iPhone, senza inviare nulla.",
    whatsnew="""Hovir ora parla sette lingue e traduce tra di esse.

PIÙ LINGUE
• Spagnolo, italiano, portoghese, francese e tedesco: scarica un gruppo di lingue una volta e detta offline nell'app e nella tastiera.
• L'app in ucraino, inglese, spagnolo, italiano, portoghese, francese e tedesco.

TRADURRE
• Nuove coppie, come ucraino ⇄ portoghese: Hovir sente chi parla e traduce per l'altro.
• Tieni premuto Traduci per scegliere le due lingue e scaricare subito ciò che manca.

TASTIERA
• Hovir Primary e Hovir Secondary: una lingua per ciascuna, o Multilingue.
• Tieni premuto il microfono dopo aver dettato per ripetere o riscrivere con Apple Intelligence.
• Correzione automatica come quella di sistema, accenti tenendo premuta una lettera, il layout di ogni lingua, tastierino nei campi numerici ed emoji nella pagina 123.

INOLTRE
• Voci tue per la voce naturale, un tour di benvenuto più chiaro, mance facoltative e molte correzioni.""",
    description="""Hovir trasforma la voce in testo e il testo in voce - in italiano, inglese, ucraino, spagnolo, portoghese, francese e tedesco, interamente sul tuo iPhone. Nessun account, nessuna pubblicità, nessun tracciamento: ciò che dici non lascia mai il telefono.

DETTA IN OGNI APP
• La tastiera Hovir funziona ovunque: tocca il microfono e parla, o scrivi con correzione automatica, suggerimenti ed emoji.
• Il riconoscimento avviene sul tuo iPhone. Ucraino e inglese sono inclusi; spagnolo, italiano, portoghese, francese e tedesco sono un download gratuito.
• Tieni premuto il microfono per ripetere, o lascia che Apple Intelligence sistemi il testo sugli iPhone compatibili.

TRADUCI LE CONVERSAZIONI
• Traduzione dal vivo tra la tua lingua e la sua, frase per frase: Hovir sente chi parla e traduce per l'altro. Anche ad alta voce.

ASCOLTA QUALSIASI COSA
• Condividi una pagina web o un testo da qualsiasi app e Hovir lo legge ad alta voce, così com'è o tradotto.
• Coda di ascolto, mini player e velocità fino a 2×.
• Voci naturali sul tuo iPhone, e voci tue.

TRASCRIVI
• Condividi un messaggio vocale, una registrazione o un video e ottieni il testo.

PRIVATO PER SCELTA
Riconoscimento, traduzione e voci funzionano sul tuo iPhone. Hovir non ha server, analisi né tracker.""",
)

PT_BR_DESC = """Hovir transforma sua voz em texto e texto em voz - em português, inglês, ucraniano, espanhol, italiano, francês e alemão, inteiramente no seu iPhone. Sem conta, sem anúncios, sem rastreamento: o que você diz nunca sai do seu telefone.

DITE EM QUALQUER APP
• O teclado Hovir funciona em todo lugar: toque no microfone e fale, ou digite com correção automática, sugestões e emoji.
• O reconhecimento roda no seu iPhone. Ucraniano e inglês vêm com o app; espanhol, italiano, português, francês e alemão são um download gratuito.
• Segure o microfone para repetir, ou deixe a Apple Intelligence ajustar o texto nos iPhone compatíveis.

TRADUZA CONVERSAS
• Tradução ao vivo entre o seu idioma e o da outra pessoa, frase a frase: o Hovir ouve quem fala e traduz para o outro. Em voz alta, se quiser.

OUÇA O QUE QUISER
• Compartilhe uma página da web ou um texto de qualquer app e o Hovir lê em voz alta, como está ou traduzido.
• Fila de reprodução, minirreprodutor e velocidade até 2×.
• Vozes naturais no seu iPhone, e vozes suas.

TRANSCREVA
• Compartilhe uma mensagem de voz, uma gravação ou um vídeo e receba o texto.

PRIVADO POR PRINCÍPIO
Reconhecimento, tradução e vozes funcionam no seu iPhone. O Hovir não tem servidores, análises nem rastreadores."""

PT_WHATSNEW = """O Hovir agora fala sete idiomas e traduz entre eles.

MAIS IDIOMAS
• Espanhol, italiano, português, francês e alemão: baixe um grupo de idiomas uma vez e dite offline no app e no teclado.
• O app em ucraniano, inglês, espanhol, italiano, português, francês e alemão.

TRADUZIR
• Novos pares, como ucraniano ⇄ português: o Hovir ouve quem fala e traduz para o outro.
• Toque e segure Traduzir para escolher os dois idiomas e baixar o que faltar ali mesmo.

TECLADO
• Hovir Primary e Hovir Secondary: um idioma para cada, ou Multilíngue.
• Segure o microfone depois de ditar para repetir ou reescrever com a Apple Intelligence.
• Correção automática como a do sistema, acentos ao segurar uma letra, o layout de cada idioma, teclado numérico em campos de números e emoji na página 123.

E MAIS
• Vozes suas para a voz natural, um tour de boas-vindas mais claro, gorjetas opcionais e muitas correções."""

L["pt-BR"] = dict(
    name="hovir", subtitle="Ditado e tradução privados",
    keywords="voz para texto,ditado,transcrever,tradutor,texto para voz,ler em voz alta,offline,teclado",
    promo="Fale, traduza e ouça em 7 idiomas, em qualquer app. Ditado, tradução ao vivo e vozes naturais: tudo no seu iPhone, nada é enviado.",
    whatsnew=PT_WHATSNEW, description=PT_BR_DESC,
)

L["pt-PT"] = dict(
    name="hovir", subtitle="Ditado e tradução privados",
    keywords="voz para texto,ditado,transcrever,tradutor,texto para voz,ler em voz alta,offline,teclado",
    promo="Fale, traduza e ouça em 7 idiomas, em qualquer app. Ditado, tradução ao vivo e vozes naturais: tudo no seu iPhone, nada é enviado.",
    whatsnew=PT_WHATSNEW.replace("baixe", "transfira").replace("baixar", "transferir").replace("Toque e segure", "Mantenha premido")
        .replace("Segure", "Mantenha premido"),
    description=PT_BR_DESC.replace("Compartilhe", "Partilhe").replace("download gratuito", "transferência gratuita")
        .replace("Segure", "Mantenha premido").replace("receba", "obtenha").replace("digite", "escreva").replace("toque no", "toque no"),
)

L["fr-FR"] = dict(
    name="hovir", subtitle="Dictée et traduction privées",
    keywords="voix en texte,dictée,transcrire,traducteur,synthèse vocale,lire à voix haute,hors ligne,clavier",
    promo="Parlez, traduisez et écoutez en 7 langues, dans toutes les apps. Dictée, traduction en direct et voix naturelles : tout sur votre iPhone, rien n'est envoyé.",
    whatsnew="""Hovir parle désormais sept langues et traduit entre elles.

PLUS DE LANGUES
• Espagnol, italien, portugais, français et allemand : téléchargez un groupe de langues une fois, puis dictez hors ligne dans l'app et le clavier.
• L'app en ukrainien, anglais, espagnol, italien, portugais, français et allemand.

TRADUIRE
• De nouvelles paires, comme ukrainien ⇄ portugais : Hovir entend qui parle et traduit pour l'autre.
• Maintenez Traduire pour choisir les deux langues et télécharger ce qui manque sur place.

CLAVIER
• Hovir Primary et Hovir Secondary : une langue pour chacun, ou Multilingue.
• Maintenez le micro après une dictée pour la refaire ou la réécrire avec Apple Intelligence.
• Correction automatique comme celle du système, accents en maintenant une lettre, la disposition de chaque langue, pavé numérique dans les champs de nombres et emoji sur la page 123.

AUSSI
• Vos propres voix pour la voix naturelle, une visite d'accueil plus claire, des pourboires facultatifs et de nombreuses corrections.""",
    description="""Hovir transforme votre voix en texte et le texte en voix - en français, anglais, ukrainien, espagnol, italien, portugais et allemand, entièrement sur votre iPhone. Sans compte, sans publicité, sans pistage : ce que vous dites ne quitte jamais votre téléphone.

DICTEZ DANS TOUTES LES APPS
• Le clavier Hovir fonctionne partout : touchez le micro et parlez, ou tapez avec correction automatique, suggestions et emoji.
• La reconnaissance se fait sur votre iPhone. L'ukrainien et l'anglais sont inclus ; l'espagnol, l'italien, le portugais, le français et l'allemand se téléchargent gratuitement.
• Maintenez le micro pour recommencer, ou laissez Apple Intelligence corriger le texte sur les iPhone compatibles.

TRADUISEZ LES CONVERSATIONS
• Traduction en direct entre votre langue et la sienne, phrase par phrase : Hovir entend qui parle et traduit pour l'autre. À voix haute si vous le souhaitez.

ÉCOUTEZ CE QUE VOUS VOULEZ
• Partagez une page web ou un texte depuis n'importe quelle app et Hovir le lit à voix haute, tel quel ou traduit.
• File d'écoute, mini-lecteur et vitesse jusqu'à 2×.
• Des voix naturelles sur votre iPhone, et vos propres voix.

TRANSCRIVEZ
• Partagez un message vocal, un enregistrement ou une vidéo et obtenez son texte.

PRIVÉ PAR CONCEPTION
Reconnaissance, traduction et voix fonctionnent sur votre iPhone. Hovir n'a ni serveurs, ni analyses, ni traceurs.""",
)

L["de-DE"] = dict(
    name="hovir", subtitle="Private Diktate & Übersetzer",
    keywords="sprache zu text,diktieren,transkribieren,übersetzer,vorlesen,text zu sprache,offline,tastatur",
    promo="Sprechen, übersetzen und zuhören in 7 Sprachen, in jeder App. Diktat, Live-Übersetzung und natürliche Stimmen - alles auf deinem iPhone, nichts wird gesendet.",
    whatsnew="""Hovir spricht jetzt sieben Sprachen und übersetzt zwischen ihnen.

MEHR SPRACHEN
• Spanisch, Italienisch, Portugiesisch, Französisch und Deutsch: Lade eine Sprachgruppe einmal und diktiere offline in der App und auf der Tastatur.
• Die App auf Ukrainisch, Englisch, Spanisch, Italienisch, Portugiesisch, Französisch und Deutsch.

ÜBERSETZEN
• Neue Paare wie Ukrainisch ⇄ Portugiesisch: Hovir hört, wer spricht, und übersetzt für den anderen.
• Halte Übersetzen gedrückt, um beide Sprachen zu wählen und Fehlendes direkt zu laden.

TASTATUR
• Hovir Primary und Hovir Secondary: je eine Sprache oder Mehrsprachig.
• Halte nach dem Diktieren das Mikrofon, um es neu zu sprechen oder mit Apple Intelligence umzuschreiben.
• Autokorrektur wie beim System, Akzente durch Halten eines Buchstabens, das Layout jeder Sprache, Ziffernblock in Zahlenfeldern und Emoji auf der 123-Seite.

AUSSERDEM
• Eigene Stimmen für die natürliche Stimme, eine klarere Einführung, freiwilliges Trinkgeld und viele Korrekturen.""",
    description="""Hovir macht aus deiner Stimme Text und aus Text Stimme - auf Deutsch, Englisch, Ukrainisch, Spanisch, Italienisch, Portugiesisch und Französisch, komplett auf deinem iPhone. Kein Konto, keine Werbung, kein Tracking: Was du sagst, verlässt nie dein Telefon.

DIKTIERE IN JEDER APP
• Die Hovir-Tastatur funktioniert überall: Tippe aufs Mikrofon und sprich, oder schreibe mit Autokorrektur, Vorschlägen und Emoji.
• Die Erkennung läuft auf deinem iPhone. Ukrainisch und Englisch sind dabei; Spanisch, Italienisch, Portugiesisch, Französisch und Deutsch sind ein kostenloser Download.
• Halte das Mikrofon, um neu zu sprechen, oder lass Apple Intelligence den Text auf unterstützten iPhones glätten.

ÜBERSETZE GESPRÄCHE
• Live-Übersetzung zwischen deiner Sprache und der deines Gegenübers, Satz für Satz: Hovir hört, wer spricht, und übersetzt für den anderen. Auf Wunsch laut.

HÖRE, WAS DU WILLST
• Teile eine Webseite oder einen Text aus jeder App, und Hovir liest ihn vor - wie geschrieben oder übersetzt.
• Wiedergabeliste, Mini-Player und Tempo bis 2×.
• Natürliche Stimmen auf deinem iPhone, und eigene Stimmen.

TRANSKRIBIERE
• Teile eine Sprachnachricht, Aufnahme oder ein Video und erhalte den Text.

PRIVAT AUS PRINZIP
Erkennung, Übersetzung und Stimmen arbeiten auf deinem iPhone. Hovir hat keine Server, keine Analyse und keine Tracker.""",
)



# Store-search and conversion copy (App Store best practice): the name carries the main keyword, the subtitle the
# second; keywords never repeat a word of the name or subtitle (Apple combines all three), no spaces after commas;
# the description's first lines (all that shows before "more") make the pitch: local AI, offline, private.
MARKETING = {
    "en-US": dict(
        name="Hovir: AI Dictation Keyboard", subtitle="Private voice typing, offline",
        keywords="speech to text,transcribe,translator,dictate,voice memo,notes,read aloud,ukrainian,on device,talk",
        promo="New: 7 languages and live two-way translation. AI dictation that runs entirely on your iPhone - no cloud, no account, no tracking.",
        description="""Speak instead of typing, in any app. Hovir is an AI dictation keyboard that runs entirely on your iPhone: your voice is never uploaded. No account, no ads, no tracking.

WHY HOVIR
• Local AI: speech recognition runs on the device, even offline and in airplane mode.
• Private by design: no servers, no analytics, open source.
• Works everywhere: the Hovir keyboard dictates in Messages, Mail, Notes, Telegram, WhatsApp and any other app.

DICTATE AND TYPE
• Tap the mic and talk: words appear as you speak, with punctuation.
• A full keyboard too: autocorrect, suggestions, emoji, accents and each language's own layout.
• Say it again, or let Apple Intelligence clean it up (on supported iPhones).
• Ukrainian and English built in; Spanish, Italian, Portuguese, French and German as a free download.

TRANSLATE CONVERSATIONS
• Each person speaks their own language: Hovir hears who is speaking and translates phrase by phrase, on the device.

LISTEN AND TRANSCRIBE
• Share a web page or text and Hovir reads it aloud with natural voices.
• Share a voice message, recording or video and get its text.

SIRI AND SHORTCUTS
• "Dictate with Hovir", "Translate into Spanish with Hovir", "Read the clipboard with Hovir".

Free. Optional tips support development."""),
    "uk": dict(
        name="Hovir: голосова клавіатура", subtitle="AI-диктування без інтернету",
        keywords="голосовий набір,мова в текст,диктофон,перекладач,розшифровка,нотатки,українська,озвучення,офлайн",
        promo="Нове: 7 мов і живий переклад розмови. AI-диктування, що працює повністю на iPhone: без хмари, без акаунта, без стеження.",
        description="""Говоріть, а не друкуйте, у будь-якому застосунку. Голосова клавіатура Hovir з AI працює повністю на вашому iPhone, тож ваш голос нікуди не надсилається. Без акаунта, реклами й стеження.

ЧОМУ HOVIR
• Локальний AI: розпізнавання мовлення працює на пристрої, навіть без інтернету й у режимі польоту.
• Приватність за задумом: без серверів і аналітики, відкритий код.
• Працює всюди: клавіатура Hovir диктує в Повідомленнях, Пошті, Нотатках, Telegram, WhatsApp і будь-якому застосунку.

ДИКТУЙТЕ Й ДРУКУЙТЕ
• Торкніться мікрофона й говоріть: слова зʼявляються одразу, з розділовими знаками.
• Повна клавіатура: автовиправлення, підказки, емодзі, власна розкладка для кожної мови.
• Скажіть ще раз або дайте Apple Intelligence виправити текст (на сумісних iPhone).
• Українська й англійська вже вбудовані; іспанську, італійську, португальську, французьку й німецьку можна безплатно завантажити.

ПЕРЕКЛАДАЙТЕ РОЗМОВИ
• Кожен говорить своєю мовою: Hovir чує, хто говорить, і перекладає фразу за фразою прямо на пристрої.

СЛУХАЙТЕ Й РОЗШИФРОВУЙТЕ
• Поширте вебсторінку чи текст - Hovir прочитає його природним голосом.
• Поширте голосове повідомлення, запис чи відео, і отримайте текст.

SIRI Й КОМАНДИ
• «Диктувати з Hovir», «Прочитати буфер обміну з Hovir».

Безплатно. Добровільні донати підтримують розвиток."""),
    "es-ES": dict(
        name="Hovir: Teclado de Dictado IA", subtitle="Escribe con la voz, sin nube",
        keywords="voz a texto,dictar,transcribir,traductor,notas,leer en voz alta,ucraniano,offline,privado",
        promo="Nuevo: 7 idiomas y traducción de conversaciones en directo. Dictado con IA que funciona solo en tu iPhone: sin nube, sin cuenta.",
        description="""Habla en lugar de escribir, en cualquier app. Hovir es un teclado de dictado con IA que funciona por completo en tu iPhone: tu voz nunca se sube a ningún sitio. Sin cuenta, sin anuncios, sin rastreo.

POR QUÉ HOVIR
• IA local: el reconocimiento de voz funciona en el dispositivo, incluso sin conexión y en modo avión.
• Privado por diseño: sin servidores, sin analíticas, código abierto.
• Funciona en todas partes: el teclado Hovir dicta en Mensajes, Mail, Notas, Telegram, WhatsApp y cualquier app.

DICTA Y ESCRIBE
• Toca el micrófono y habla: las palabras aparecen al instante, con puntuación.
• También un teclado completo: autocorrección, sugerencias, emoji, acentos y la distribución de cada idioma.
• Repítelo o deja que Apple Intelligence lo pula (en iPhone compatibles).
• Español, italiano, portugués, francés y alemán como descarga gratuita; ucraniano e inglés incluidos.

TRADUCE CONVERSACIONES
• Cada persona habla su idioma: Hovir oye quién habla y traduce frase a frase, en el dispositivo.

ESCUCHA Y TRANSCRIBE
• Comparte una página o un texto y Hovir te lo lee con voces naturales.
• Comparte un mensaje de voz, una grabación o un vídeo y obtén su texto.

Gratis. Las propinas opcionales apoyan el desarrollo."""),
    "it": dict(
        name="Hovir: Tastiera Dettatura IA", subtitle="Scrivi con la voce, offline",
        keywords="voce in testo,dettare,trascrivere,traduttore,note,leggere ad alta voce,ucraino,privato",
        promo="Novità: 7 lingue e traduzione delle conversazioni dal vivo. Dettatura con IA solo sul tuo iPhone: niente cloud, niente account.",
        description="""Parla invece di scrivere, in ogni app. Hovir è una tastiera di dettatura con IA che funziona interamente sul tuo iPhone: la tua voce non viene mai caricata. Nessun account, nessuna pubblicità, nessun tracciamento.

PERCHÉ HOVIR
• IA locale: il riconoscimento vocale avviene sul dispositivo, anche offline e in modalità aereo.
• Privato per scelta: niente server, niente analisi, codice aperto.
• Funziona ovunque: la tastiera Hovir detta in Messaggi, Mail, Note, Telegram, WhatsApp e in ogni app.

DETTA E SCRIVI
• Tocca il microfono e parla: le parole appaiono mentre parli, con la punteggiatura.
• Anche una tastiera completa: correzione automatica, suggerimenti, emoji, accenti e il layout di ogni lingua.
• Ripeti, o lascia che Apple Intelligence sistemi il testo (sugli iPhone compatibili).
• Italiano, spagnolo, portoghese, francese e tedesco come download gratuito; ucraino e inglese inclusi.

TRADUCI LE CONVERSAZIONI
• Ognuno parla la propria lingua: Hovir sente chi parla e traduce frase per frase, sul dispositivo.

ASCOLTA E TRASCRIVI
• Condividi una pagina o un testo e Hovir lo legge con voci naturali.
• Condividi un messaggio vocale, una registrazione o un video e ottieni il testo.

Gratis. Le mance facoltative sostengono lo sviluppo."""),
    "pt-BR": dict(
        name="Hovir: Teclado de Ditado IA", subtitle="Digite com a voz, sem nuvem",
        keywords="voz para texto,ditar,transcrever,tradutor,notas,ler em voz alta,ucraniano,offline,privado",
        promo="Novo: 7 idiomas e tradução de conversas ao vivo. Ditado com IA que roda só no seu iPhone: sem nuvem, sem conta.",
        description="""Fale em vez de digitar, em qualquer app. O Hovir é um teclado de ditado com IA que roda inteiramente no seu iPhone: sua voz nunca é enviada. Sem conta, sem anúncios, sem rastreamento.

POR QUE O HOVIR
• IA local: o reconhecimento de fala roda no aparelho, até offline e no modo avião.
• Privado por princípio: sem servidores, sem análises, código aberto.
• Funciona em todo lugar: o teclado Hovir dita no Mensagens, Mail, Notas, Telegram, WhatsApp e qualquer app.

DITE E DIGITE
• Toque no microfone e fale: as palavras aparecem enquanto você fala, com pontuação.
• Um teclado completo também: correção automática, sugestões, emoji, acentos e o layout de cada idioma.
• Repita, ou deixe a Apple Intelligence ajustar o texto (nos iPhone compatíveis).
• Português, espanhol, italiano, francês e alemão como download gratuito; ucraniano e inglês incluídos.

TRADUZA CONVERSAS
• Cada pessoa fala seu idioma: o Hovir ouve quem fala e traduz frase a frase, no aparelho.

OUÇA E TRANSCREVA
• Compartilhe uma página ou texto e o Hovir lê em voz alta com vozes naturais.
• Compartilhe uma mensagem de voz, gravação ou vídeo e receba o texto.

Grátis. Gorjetas opcionais apoiam o desenvolvimento."""),
    "fr-FR": dict(
        name="Hovir : Clavier Dictée IA", subtitle="Écrivez à la voix, hors ligne",
        keywords="voix en texte,dicter,transcrire,traducteur,notes,lire à voix haute,ukrainien,privé",
        promo="Nouveau : 7 langues et traduction des conversations en direct. Une dictée IA qui fonctionne uniquement sur votre iPhone : sans cloud ni compte.",
        description="""Parlez au lieu de taper, dans toutes les apps. Hovir est un clavier de dictée avec IA qui fonctionne entièrement sur votre iPhone : votre voix n'est jamais envoyée. Sans compte, sans publicité, sans pistage.

POURQUOI HOVIR
• IA locale : la reconnaissance vocale se fait sur l'appareil, même hors ligne et en mode avion.
• Privé par conception : pas de serveurs, pas d'analyses, code ouvert.
• Fonctionne partout : le clavier Hovir dicte dans Messages, Mail, Notes, Telegram, WhatsApp et toutes les apps.

DICTEZ ET TAPEZ
• Touchez le micro et parlez : les mots apparaissent au fil de la voix, avec la ponctuation.
• Un clavier complet aussi : correction automatique, suggestions, emoji, accents et la disposition de chaque langue.
• Recommencez, ou laissez Apple Intelligence corriger le texte (sur les iPhone compatibles).
• Français, espagnol, italien, portugais et allemand en téléchargement gratuit ; ukrainien et anglais inclus.

TRADUISEZ LES CONVERSATIONS
• Chacun parle sa langue : Hovir entend qui parle et traduit phrase par phrase, sur l'appareil.

ÉCOUTEZ ET TRANSCRIVEZ
• Partagez une page ou un texte et Hovir le lit avec des voix naturelles.
• Partagez un message vocal, un enregistrement ou une vidéo et obtenez son texte.

Gratuit. Des pourboires facultatifs soutiennent le développement."""),
    "de-DE": dict(
        name="Hovir: KI-Diktier-Tastatur", subtitle="Mit der Stimme tippen, offline",
        keywords="sprache zu text,diktieren,transkribieren,übersetzer,notizen,vorlesen,ukrainisch,privat",
        promo="Neu: 7 Sprachen und Live-Übersetzung von Gesprächen. KI-Diktat, das nur auf deinem iPhone läuft: keine Cloud, kein Konto.",
        description="""Sprich statt zu tippen, in jeder App. Hovir ist eine KI-Diktiertastatur, die komplett auf deinem iPhone läuft: Deine Stimme wird nie hochgeladen. Kein Konto, keine Werbung, kein Tracking.

WARUM HOVIR
• Lokale KI: Die Spracherkennung läuft auf dem Gerät, auch offline und im Flugmodus.
• Privat aus Prinzip: keine Server, keine Analyse, Open Source.
• Funktioniert überall: Die Hovir-Tastatur diktiert in Nachrichten, Mail, Notizen, Telegram, WhatsApp und jeder App.

DIKTIEREN UND TIPPEN
• Tippe aufs Mikrofon und sprich: Die Wörter erscheinen beim Sprechen, mit Satzzeichen.
• Auch eine volle Tastatur: Autokorrektur, Vorschläge, Emoji, Umlaute und das Layout jeder Sprache.
• Sprich es neu, oder lass Apple Intelligence den Text glätten (auf unterstützten iPhones).
• Deutsch, Französisch, Spanisch, Italienisch und Portugiesisch als kostenloser Download; Ukrainisch und Englisch dabei.

ÜBERSETZE GESPRÄCHE
• Jeder spricht seine Sprache: Hovir hört, wer spricht, und übersetzt Satz für Satz, auf dem Gerät.

HÖREN UND TRANSKRIBIEREN
• Teile eine Webseite oder einen Text, und Hovir liest ihn mit natürlichen Stimmen vor.
• Teile eine Sprachnachricht, Aufnahme oder ein Video und erhalte den Text.

Kostenlos. Freiwilliges Trinkgeld unterstützt die Entwicklung."""),
}
MARKETING["pt-PT"] = dict(MARKETING["pt-BR"], subtitle="Escreva com a voz, sem nuvem",
    description=MARKETING["pt-BR"]["description"].replace("Compartilhe", "Partilhe").replace("download gratuito", "transferência gratuita")
        .replace("receba", "obtenha").replace("digitar", "escrever").replace("DITE E DIGITE", "DITE E ESCREVA"))
for _loc, _d in MARKETING.items():
    L[_loc].update(_d)

# 1.4's copy, written the way a person writes: plain sentences and facts, short paragraphs under plain headings, no
# dashes, no "Label: text" bullets, no slogans. The first lines (all that shows before "more") say what it is and
# that it stays on the phone; What's New is a few short paragraphs, newest first, with a thank-you; the promotional
# text (changeable without review) leads with what's new. Each language written in its own words.
UPDATE_14 = {
"en-US": dict(
promo="Voice memos are here. Hold the record button and Hovir keeps your voice along with the text. Dictation still runs offline, on your iPhone.",
description="""Hovir is a keyboard you talk to. Tap the mic in any app, speak, and the text appears. Speech recognition runs on your iPhone, so your voice isn't sent anywhere and you don't need an internet connection.

Dictation
Hovir works in Messages, Mail, Notes, Telegram, WhatsApp and any other app with a text field. It adds punctuation as you speak. If you'd rather type, there's a full keyboard with autocorrect, suggestions and emoji.

Ukrainian and English are built in. Spanish, Italian, Portuguese, French and German are a free download.

You can add your own replacements for names it keeps getting wrong, have it stop by itself after a few seconds of silence, and copy the text automatically when you finish. On iPhones with Apple Intelligence it can also tidy up the text for you.

Voice memos
Hold the record button and Hovir saves the recording together with its text. Drag the waveform to move through it, the way you'd wind a tape, or search your memos by what was said.

Translation
Two people, two languages. Each speaks their own, and Hovir works out who is talking and translates for the other person.

Reading and transcribing
Share an article or some text to Hovir and it reads it aloud. Share a voice message or a video and you get the text.

Shortcuts
Ask Siri to "Dictate with Hovir" or "Read the clipboard with Hovir", or touch and hold the app icon to jump straight in.

Hovir is free and open source. There's no account, no ads and no tracking. If you find it useful, you can leave a tip in Settings.""",
whatsnew="""This is a big one.

Hovir now speaks seven languages. Spanish, Italian, Portuguese, French and German join Ukrainian and English, and you can translate between any two of them.

New voice memos: hold the record button to keep the recording with its text. You can scrub through it like a tape.

Dictation settings got a few additions: your own word replacements, auto-stop after silence, and copying the text when you're done.

The keyboard now comes in two versions, Hovir Primary and Hovir Secondary, so each can have its own language. Autocorrect, accents and a number pad are in too.

Siri, Shortcuts and the Home Screen icon menu all work with Hovir.

Nothing leaves your phone, same as before. Thanks for using Hovir. If it's useful to you, a rating really helps."""),

"uk": dict(
promo="Нове: голосові нотатки. Утримуйте кнопку запису, і Hovir збереже голос разом із текстом. Диктування, як і раніше, працює на iPhone без інтернету.",
description="""З Hovir текст можна надиктувати в будь-якому застосунку. Торкніться мікрофона, говоріть, і слова зʼявляються на екрані. Мовлення розпізнається на самому iPhone, тому голос нікуди не надсилається, а інтернет не потрібен.

Диктування
Hovir працює в Повідомленнях, Пошті, Нотатках, Telegram, WhatsApp і будь-якому застосунку, де можна писати. Розділові знаки він ставить сам. Якщо хочеться надрукувати, є звичайна клавіатура з автовиправленням, підказками й емодзі.

Українська й англійська вже вбудовані. Іспанську, італійську, португальську, французьку й німецьку можна безплатно завантажити.

Можна додати власні заміни для імен і слів, які він пише неправильно, увімкнути автозупинку після кількох секунд тиші й автоматичне копіювання тексту. На iPhone з Apple Intelligence він ще й підчистить текст.

Голосові нотатки
Утримуйте кнопку запису, і Hovir збереже запис разом із текстом. Хвилю звуку можна тягнути пальцем, як перемотують касету, а нотатки шукати за словами.

Переклад
Двоє людей, дві мови. Кожен говорить своєю, а Hovir розуміє, хто говорить, і перекладає для співрозмовника.

Читання й розшифровка
Поширте в Hovir статтю чи текст, і він прочитає їх уголос. Поширте голосове повідомлення чи відео, і отримаєте текст.

Швидкий доступ
Скажіть Siri «Диктувати з Hovir» або «Прочитати буфер обміну з Hovir», чи утримуйте іконку застосунку, щоб одразу почати.

Hovir безплатний і має відкритий код. Без акаунта, реклами й стеження. Якщо він вам знадобився, можна залишити чайові в Параметрах.""",
whatsnew="""Велике оновлення.

Hovir тепер знає сім мов. До української й англійської додалися іспанська, італійська, португальська, французька й німецька, і перекладати можна між будь-якими двома.

Зʼявилися голосові нотатки. Утримуйте кнопку запису, і запис збережеться разом із текстом. Його можна перемотувати пальцем, як касету.

У налаштуваннях диктування теж нове: власні заміни слів, автозупинка після тиші й копіювання тексту після запису.

Клавіатур тепер дві, Hovir Primary і Hovir Secondary, і на кожній можна вибрати свою мову. Додалися автовиправлення, літери з діакритикою й цифрова клавіатура.

Hovir працює із Siri, Командами й меню іконки на початковому екрані.

Як і раніше, нічого не залишає ваш телефон. Дякуємо, що користуєтеся Hovir! Якщо він вам знадобився, поставте оцінку, це дуже допомагає."""),

"es-ES": dict(
promo="Novedad: notas de voz. Mantén pulsado el botón de grabar y Hovir guarda tu voz junto con el texto. El dictado sigue funcionando en tu iPhone, sin conexión.",
description="""Hovir es un teclado al que le hablas. Toca el micrófono en cualquier app, habla y aparece el texto. El reconocimiento de voz se hace en tu iPhone, así que tu voz no se envía a ningún sitio y no necesitas conexión.

Dictado
Hovir funciona en Mensajes, Mail, Notas, Telegram, WhatsApp y cualquier app donde se pueda escribir. Pone la puntuación mientras hablas. Si prefieres teclear, tienes un teclado completo con autocorrección, sugerencias y emoji.

El ucraniano y el inglés vienen incluidos. El español, el italiano, el portugués, el francés y el alemán se descargan gratis.

Puedes añadir tus propias sustituciones para los nombres que escribe mal, hacer que pare solo tras unos segundos de silencio y copiar el texto automáticamente al terminar. En los iPhone con Apple Intelligence también puede pulir el texto.

Notas de voz
Mantén pulsado el botón de grabar y Hovir guarda la grabación con su texto. Arrastra la forma de onda para moverte por ella, como al rebobinar una cinta, o busca tus notas por lo que se dijo.

Traducción
Dos personas, dos idiomas. Cada una habla en el suyo, y Hovir detecta quién habla y traduce para la otra.

Lectura y transcripción
Comparte un artículo o un texto con Hovir y te lo lee en voz alta. Comparte un mensaje de voz o un vídeo y obtienes el texto.

Accesos rápidos
Pídele a Siri «Dicta con Hovir» o «Lee el portapapeles con Hovir», o mantén pulsado el icono de la app para empezar directamente.

Hovir es gratis y de código abierto. Sin cuenta, sin anuncios y sin rastreo. Si te resulta útil, puedes dejar una propina en Ajustes.""",
whatsnew="""Esta actualización es grande.

Hovir ahora habla siete idiomas. El español, el italiano, el portugués, el francés y el alemán se suman al ucraniano y al inglés, y puedes traducir entre dos cualesquiera.

Llegan las notas de voz. Mantén pulsado el botón de grabar para guardar la grabación con su texto, y muévete por ella como si rebobinaras una cinta.

Los ajustes de dictado traen novedades: tus propias sustituciones de palabras, parada automática tras un silencio y copia del texto al terminar.

Ahora hay dos teclados, Hovir Primary y Hovir Secondary, y cada uno puede tener su idioma. También hay autocorrección, acentos y teclado numérico.

Hovir funciona con Siri, Atajos y el menú del icono en la pantalla de inicio.

Igual que antes, nada sale de tu teléfono. Gracias por usar Hovir. Si te resulta útil, una valoración nos ayuda mucho."""),

"it": dict(
promo="Novità: i memo vocali. Tieni premuto il pulsante di registrazione e Hovir salva la tua voce insieme al testo. La dettatura funziona sempre sul tuo iPhone, offline.",
description="""Hovir è una tastiera a cui parli. Tocca il microfono in qualsiasi app, parla e il testo compare. Il riconoscimento vocale avviene sul tuo iPhone, quindi la tua voce non viene inviata da nessuna parte e non serve la connessione.

Dettatura
Hovir funziona in Messaggi, Mail, Note, Telegram, WhatsApp e in qualsiasi app in cui si scrive. Mette la punteggiatura mentre parli. Se preferisci digitare, c'è una tastiera completa con correzione automatica, suggerimenti ed emoji.

Ucraino e inglese sono inclusi. Spagnolo, italiano, portoghese, francese e tedesco si scaricano gratis.

Puoi aggiungere le tue sostituzioni per i nomi che scrive male, farlo fermare da solo dopo qualche secondo di silenzio e copiare il testo in automatico quando hai finito. Sugli iPhone con Apple Intelligence può anche sistemare il testo.

Memo vocali
Tieni premuto il pulsante di registrazione e Hovir salva la registrazione con il suo testo. Trascina la forma d'onda per spostarti, come quando si riavvolge un nastro, oppure cerca i memo in base a quello che è stato detto.

Traduzione
Due persone, due lingue. Ognuno parla la propria, e Hovir capisce chi sta parlando e traduce per l'altro.

Lettura e trascrizione
Condividi un articolo o un testo con Hovir e te lo legge ad alta voce. Condividi un messaggio vocale o un video e ottieni il testo.

Scorciatoie
Chiedi a Siri «Detta con Hovir» o «Leggi gli appunti con Hovir», oppure tieni premuta l'icona dell'app per iniziare subito.

Hovir è gratuito e open source. Niente account, niente pubblicità e nessun tracciamento. Se ti è utile, puoi lasciare una mancia nelle Impostazioni.""",
whatsnew="""È un aggiornamento importante.

Hovir ora parla sette lingue. Spagnolo, italiano, portoghese, francese e tedesco si aggiungono a ucraino e inglese, e puoi tradurre tra due lingue qualsiasi.

Arrivano i memo vocali. Tieni premuto il pulsante di registrazione per salvare la registrazione con il suo testo, e scorrila come si riavvolge un nastro.

Nelle impostazioni di dettatura ci sono novità: sostituzioni di parole tue, stop automatico dopo il silenzio e copia del testo alla fine.

Ora le tastiere sono due, Hovir Primary e Hovir Secondary, e ognuna può avere la sua lingua. Ci sono anche correzione automatica, accenti e tastierino numerico.

Hovir funziona con Siri, Comandi Rapidi e il menu dell'icona nella schermata Home.

Come prima, niente lascia il tuo telefono. Grazie per usare Hovir. Se ti è utile, una valutazione ci aiuta molto."""),

"pt-BR": dict(
promo="Novidade: memos de voz. Toque e segure o botão de gravar e o Hovir guarda sua voz junto com o texto. O ditado continua funcionando no iPhone, sem internet.",
description="""O Hovir é um teclado com o qual você fala. Toque no microfone em qualquer app, fale e o texto aparece. O reconhecimento de voz acontece no seu iPhone, então sua voz não é enviada para lugar nenhum e você não precisa de internet.

Ditado
O Hovir funciona no Mensagens, no Mail, no Notas, no Telegram, no WhatsApp e em qualquer app onde dá para escrever. Ele coloca a pontuação enquanto você fala. Se preferir digitar, tem um teclado completo com correção automática, sugestões e emoji.

Ucraniano e inglês já vêm incluídos. Espanhol, italiano, português, francês e alemão podem ser baixados de graça.

Você pode criar suas próprias substituições para nomes que ele escreve errado, fazer ele parar sozinho depois de alguns segundos de silêncio e copiar o texto automaticamente quando terminar. Nos iPhones com Apple Intelligence, ele também pode dar um jeito no texto.

Memos de voz
Toque e segure o botão de gravar e o Hovir salva a gravação com o texto. Arraste a forma de onda para avançar ou voltar, como quem rebobina uma fita, ou procure os memos pelo que foi dito.

Tradução
Duas pessoas, dois idiomas. Cada uma fala o seu, e o Hovir percebe quem está falando e traduz para a outra.

Leitura e transcrição
Compartilhe um artigo ou um texto com o Hovir e ele lê em voz alta. Compartilhe uma mensagem de voz ou um vídeo e receba o texto.

Atalhos
Peça à Siri "Ditar com o Hovir" ou "Ler a área de transferência com o Hovir", ou toque e segure o ícone do app para começar direto.

O Hovir é gratuito e de código aberto. Sem conta, sem anúncios e sem rastreamento. Se ele for útil para você, dá para deixar uma gorjeta nos Ajustes.""",
whatsnew="""Essa atualização é grande.

O Hovir agora fala sete idiomas. Espanhol, italiano, português, francês e alemão se juntam ao ucraniano e ao inglês, e dá para traduzir entre quaisquer dois.

Chegaram os memos de voz. Toque e segure o botão de gravar para salvar a gravação com o texto, e avance ou volte nela como numa fita.

Os ajustes de ditado ganharam novidades: suas próprias substituições de palavras, parada automática depois de um silêncio e cópia do texto ao terminar.

Agora são dois teclados, Hovir Primary e Hovir Secondary, e cada um pode ter seu idioma. Também chegaram correção automática, acentos e teclado numérico.

O Hovir funciona com a Siri, os Atalhos e o menu do ícone na Tela de Início.

Como antes, nada sai do seu telefone. Obrigado por usar o Hovir. Se ele for útil, uma avaliação ajuda muito."""),

"pt-PT": dict(
promo="Novidade: memos de voz. Mantenha premido o botão de gravar e o Hovir guarda a sua voz com o texto. O ditado continua a funcionar no iPhone, sem internet.",
description="""O Hovir é um teclado com que fala. Toque no microfone em qualquer app, fale e o texto aparece. O reconhecimento de voz é feito no seu iPhone, por isso a sua voz não é enviada para lado nenhum e não precisa de internet.

Ditado
O Hovir funciona nas Mensagens, no Mail, nas Notas, no Telegram, no WhatsApp e em qualquer app onde se possa escrever. Põe a pontuação enquanto fala. Se preferir escrever no teclado, tem um teclado completo com correção automática, sugestões e emoji.

O ucraniano e o inglês vêm incluídos. O espanhol, o italiano, o português, o francês e o alemão podem ser transferidos gratuitamente.

Pode criar as suas próprias substituições para nomes que ele escreve mal, fazer com que pare sozinho após alguns segundos de silêncio e copiar o texto automaticamente quando terminar. Nos iPhone com Apple Intelligence, também pode melhorar o texto.

Memos de voz
Mantenha premido o botão de gravar e o Hovir guarda a gravação com o texto. Arraste a forma de onda para avançar ou recuar, como se rebobinasse uma cassete, ou procure os memos pelo que foi dito.

Tradução
Duas pessoas, duas línguas. Cada uma fala a sua, e o Hovir percebe quem está a falar e traduz para a outra.

Leitura e transcrição
Partilhe um artigo ou um texto com o Hovir e ele lê-o em voz alta. Partilhe uma mensagem de voz ou um vídeo e obtém o texto.

Atalhos
Peça à Siri "Ditar com o Hovir" ou "Ler a área de transferência com o Hovir", ou mantenha premido o ícone da app para começar logo.

O Hovir é gratuito e de código aberto. Sem conta, sem anúncios e sem rastreio. Se lhe for útil, pode deixar uma gorjeta nas Definições.""",
whatsnew="""Esta atualização é grande.

O Hovir passa a falar sete línguas. O espanhol, o italiano, o português, o francês e o alemão juntam-se ao ucraniano e ao inglês, e pode traduzir entre quaisquer duas.

Chegaram os memos de voz. Mantenha premido o botão de gravar para guardar a gravação com o texto, e avance ou recue nela como numa cassete.

As definições de ditado têm novidades: as suas próprias substituições de palavras, paragem automática após um silêncio e cópia do texto no fim.

Agora há dois teclados, Hovir Primary e Hovir Secondary, e cada um pode ter a sua língua. Há também correção automática, acentos e teclado numérico.

O Hovir funciona com a Siri, os Atalhos e o menu do ícone no ecrã principal.

Tal como antes, nada sai do seu telefone. Obrigado por usar o Hovir. Se lhe for útil, uma avaliação ajuda muito."""),

"fr-FR": dict(
promo="Nouveau : les mémos vocaux. Maintenez le bouton d'enregistrement et Hovir garde votre voix avec le texte. La dictée fonctionne toujours sur votre iPhone, hors ligne.",
description="""Hovir est un clavier auquel on parle. Touchez le micro dans n'importe quelle app, parlez, et le texte s'affiche. La reconnaissance vocale se fait sur votre iPhone, donc votre voix n'est envoyée nulle part et vous n'avez pas besoin de connexion.

Dictée
Hovir fonctionne dans Messages, Mail, Notes, Telegram, WhatsApp et toutes les apps où l'on peut écrire. Il met la ponctuation pendant que vous parlez. Si vous préférez taper, il y a un clavier complet avec correction automatique, suggestions et emoji.

L'ukrainien et l'anglais sont inclus. L'espagnol, l'italien, le portugais, le français et l'allemand se téléchargent gratuitement.

Vous pouvez ajouter vos propres remplacements pour les noms qu'il écrit mal, le faire s'arrêter tout seul après quelques secondes de silence et copier le texte automatiquement à la fin. Sur les iPhone avec Apple Intelligence, il peut aussi retoucher le texte.

Mémos vocaux
Maintenez le bouton d'enregistrement et Hovir garde l'enregistrement avec son texte. Faites glisser la forme d'onde pour avancer ou reculer, comme on rembobine une cassette, ou cherchez vos mémos d'après ce qui a été dit.

Traduction
Deux personnes, deux langues. Chacun parle la sienne, et Hovir repère qui parle et traduit pour l'autre.

Lecture et transcription
Partagez un article ou un texte avec Hovir et il vous le lit à voix haute. Partagez un message vocal ou une vidéo et vous obtenez le texte.

Raccourcis
Demandez à Siri « Dicter avec Hovir » ou « Lire le presse-papiers avec Hovir », ou maintenez l'icône de l'app pour commencer tout de suite.

Hovir est gratuit et open source. Pas de compte, pas de publicité, pas de pistage. S'il vous est utile, vous pouvez laisser un pourboire dans Réglages.""",
whatsnew="""C'est une grosse mise à jour.

Hovir parle maintenant sept langues. L'espagnol, l'italien, le portugais, le français et l'allemand rejoignent l'ukrainien et l'anglais, et vous pouvez traduire entre deux d'entre elles.

Les mémos vocaux arrivent. Maintenez le bouton d'enregistrement pour garder l'enregistrement avec son texte, puis parcourez-le comme on rembobine une cassette.

Du nouveau dans les réglages de dictée : vos propres remplacements de mots, l'arrêt automatique après un silence et la copie du texte à la fin.

Il y a maintenant deux claviers, Hovir Primary et Hovir Secondary, chacun avec sa langue. La correction automatique, les accents et un pavé numérique sont aussi de la partie.

Hovir fonctionne avec Siri, Raccourcis et le menu de l'icône sur l'écran d'accueil.

Comme avant, rien ne quitte votre téléphone. Merci d'utiliser Hovir. S'il vous est utile, une note nous aide beaucoup."""),

"de-DE": dict(
promo="Neu: Sprachmemos. Halte die Aufnahmetaste gedrückt und Hovir speichert deine Stimme zusammen mit dem Text. Das Diktieren läuft weiter offline auf deinem iPhone.",
description="""Hovir ist eine Tastatur, mit der du sprichst. Tippe in irgendeiner App auf das Mikrofon, sprich, und der Text erscheint. Die Spracherkennung läuft auf deinem iPhone, deine Stimme wird also nirgendwohin geschickt und du brauchst kein Internet.

Diktieren
Hovir funktioniert in Nachrichten, Mail, Notizen, Telegram, WhatsApp und jeder App, in der man schreiben kann. Satzzeichen setzt es beim Sprechen gleich mit. Wenn du lieber tippst, gibt es eine vollständige Tastatur mit Autokorrektur, Vorschlägen und Emoji.

Ukrainisch und Englisch sind dabei. Spanisch, Italienisch, Portugiesisch, Französisch und Deutsch kannst du kostenlos laden.

Du kannst eigene Ersetzungen für Namen anlegen, die es falsch schreibt, es nach ein paar Sekunden Stille selbst stoppen lassen und den Text am Ende automatisch kopieren. Auf iPhones mit Apple Intelligence kann es den Text auch glätten.

Sprachmemos
Halte die Aufnahmetaste gedrückt und Hovir speichert die Aufnahme mit ihrem Text. Zieh an der Wellenform, um vor- und zurückzuspulen wie bei einer Kassette, oder such deine Memos nach dem, was gesagt wurde.

Übersetzen
Zwei Menschen, zwei Sprachen. Jeder spricht seine eigene, und Hovir erkennt, wer gerade spricht, und übersetzt für den anderen.

Vorlesen und Transkribieren
Teile einen Artikel oder Text mit Hovir und er wird dir vorgelesen. Teile eine Sprachnachricht oder ein Video und du bekommst den Text.

Kurzbefehle
Sag zu Siri „Mit Hovir diktieren“ oder „Zwischenablage mit Hovir vorlesen“, oder halte das App-Symbol gedrückt, um direkt loszulegen.

Hovir ist kostenlos und Open Source. Kein Konto, keine Werbung, kein Tracking. Wenn es dir hilft, kannst du in den Einstellungen ein Trinkgeld geben.""",
whatsnew="""Das ist ein großes Update.

Hovir spricht jetzt sieben Sprachen. Spanisch, Italienisch, Portugiesisch, Französisch und Deutsch kommen zu Ukrainisch und Englisch dazu, und du kannst zwischen zwei beliebigen übersetzen.

Neu sind Sprachmemos. Halte die Aufnahmetaste gedrückt, um die Aufnahme mit ihrem Text zu speichern, und spule darin wie auf einer Kassette.

Beim Diktieren gibt es neue Einstellungen: eigene Wortersetzungen, automatischer Stopp nach Stille und Kopieren des Texts am Ende.

Es gibt jetzt zwei Tastaturen, Hovir Primary und Hovir Secondary, jede mit ihrer eigenen Sprache. Autokorrektur, Akzente und ein Ziffernblock sind auch dabei.

Hovir funktioniert mit Siri, Kurzbefehlen und dem Menü am App-Symbol auf dem Home-Bildschirm.

Wie bisher verlässt nichts dein Telefon. Danke, dass du Hovir nutzt. Wenn es dir hilft, freuen wir uns sehr über eine Bewertung."""),
}

for _loc, _d in UPDATE_14.items():
    L[_loc].update(_d)

# 1.4.1: the 1.4 store pages as they are, with its own What's New (the fixes and History changes)
WHATSNEW_141 = {
"en-US": """Dictation is more accurate in this update.

With Automatic on, Hovir now listens for which language each sentence is in. Ukrainian sentences with names or brand names no longer come out as English, in the app, on the keyboard and when you transcribe a voice message. A pause in the middle of a sentence no longer ends it with a full stop or a question mark.

The Ukrainian voice reads commas without lifting them into a question.

In History, a keyboard dictation that kept its recording is now called a Keyboard Recording, and entries with a recording show a small waveform. Select mode keeps the categories and each entry's icon.

Hovir also uses less memory in the background, picks itself up when iOS restarts its audio, and no longer loses keyboard entries on their way to History.

Thanks for using Hovir.""",
"uk": """У цьому оновленні диктування стало точнішим.

В автоматичному режимі Hovir тепер визначає мову кожного речення. Українські речення з іменами чи назвами брендів більше не перетворюються на англійські ні в застосунку, ні на клавіатурі, ні під час розшифрування голосових повідомлень. Пауза посеред речення більше не ставить крапку чи знак питання.

Український голос читає коми рівно, без питальної інтонації.

В історії диктування з клавіатури, до якого збережено звук, тепер називається «Запис із клавіатури». Біля таких записів і голосових нотаток з'явилася маленька звукова хвиля. У режимі вибору видно категорії та значок кожного запису.

Hovir також займає менше пам'яті у фоні, сам відновлюється, коли iOS перезапускає звук, і більше не губить диктування з клавіатури дорогою до історії.

Дякуємо, що користуєтеся Hovir.""",
"es-ES": """Esta actualización mejora el dictado.

En modo automático, Hovir detecta ahora el idioma de cada frase. Las frases en ucraniano con nombres o marcas ya no salen en inglés, ni en la app, ni en el teclado, ni al transcribir un mensaje de voz. Una pausa en mitad de una frase ya no la cierra con un punto o un signo de interrogación.

La voz ucraniana lee las comas sin convertirlas en una pregunta.

En el historial, un dictado del teclado que conserva su grabación se llama ahora «Grabación del teclado», y las entradas con grabación muestran una pequeña onda. El modo de selección mantiene las categorías y el icono de cada entrada.

Además, Hovir usa menos memoria en segundo plano, se recupera cuando iOS reinicia el audio y ya no pierde entradas del teclado camino del historial.

Gracias por usar Hovir.""",
"it": """Con questo aggiornamento la dettatura è più precisa.

In modalità automatica Hovir riconosce ora la lingua di ogni frase. Le frasi in ucraino con nomi o marchi non vengono più trascritte in inglese, né nell'app, né sulla tastiera, né quando trascrivi un messaggio vocale. Una pausa a metà frase non la chiude più con un punto o un punto interrogativo.

La voce ucraina legge le virgole senza trasformarle in una domanda.

Nella cronologia, una dettatura dalla tastiera che conserva la registrazione si chiama ora «Registrazione dalla tastiera», e le voci con una registrazione mostrano una piccola forma d'onda. La modalità di selezione mantiene le categorie e l'icona di ogni voce.

Hovir usa anche meno memoria in background, si riprende quando iOS riavvia l'audio e non perde più le dettature della tastiera prima che arrivino nella cronologia.

Grazie per usare Hovir.""",
"pt-BR": """Esta atualização deixa o ditado mais preciso.

No modo automático, o Hovir agora identifica o idioma de cada frase. Frases em ucraniano com nomes ou marcas não são mais transcritas em inglês, nem no app, nem no teclado, nem ao transcrever uma mensagem de voz. Uma pausa no meio da frase não a encerra mais com ponto final ou ponto de interrogação.

A voz em ucraniano lê as vírgulas sem transformá-las em pergunta.

No histórico, um ditado do teclado que guardou a gravação agora se chama "Gravação do teclado", e os itens com gravação mostram uma pequena onda sonora. O modo de seleção mantém as categorias e o ícone de cada item.

O Hovir também usa menos memória em segundo plano, se recupera quando o iOS reinicia o áudio e não perde mais ditados do teclado no caminho até o histórico.

Obrigado por usar o Hovir.""",
"pt-PT": """Esta atualização torna o ditado mais preciso.

No modo automático, o Hovir passa a identificar o idioma de cada frase. As frases em ucraniano com nomes ou marcas já não aparecem em inglês, nem na app, nem no teclado, nem ao transcrever uma mensagem de voz. Uma pausa a meio da frase já não a termina com um ponto final ou um ponto de interrogação.

A voz em ucraniano lê as vírgulas sem as transformar numa pergunta.

No histórico, um ditado feito no teclado que guardou a gravação passa a chamar-se «Gravação do teclado», e os itens com gravação mostram uma pequena onda sonora. O modo de seleção mantém as categorias e o ícone de cada item.

O Hovir também gasta menos memória em segundo plano, recupera sozinho quando o iOS reinicia o áudio e já não perde ditados do teclado a caminho do histórico.

Obrigado por usar o Hovir.""",
"fr-FR": """Cette mise à jour rend la dictée plus précise.

En mode automatique, Hovir reconnaît désormais la langue de chaque phrase. Les phrases en ukrainien qui contiennent des noms ou des marques ne sont plus transcrites en anglais, ni dans l'app, ni sur le clavier, ni quand vous transcrivez un message vocal. Une pause au milieu d'une phrase ne la termine plus par un point ou un point d'interrogation.

La voix ukrainienne lit les virgules sans les transformer en question.

Dans l'historique, une dictée au clavier qui a gardé son enregistrement s'appelle désormais « Enregistrement du clavier », et les éléments avec un enregistrement affichent une petite onde. Le mode de sélection garde les catégories et l'icône de chaque élément.

Hovir consomme aussi moins de mémoire en arrière-plan, se remet en route quand iOS redémarre l'audio et ne perd plus de dictées du clavier en route vers l'historique.

Merci d'utiliser Hovir.""",
"de-DE": """Mit diesem Update wird das Diktieren genauer.

Im automatischen Modus erkennt Hovir jetzt die Sprache jedes Satzes. Ukrainische Sätze mit Namen oder Marken werden nicht mehr als Englisch erkannt, weder in der App noch auf der Tastatur noch beim Transkribieren einer Sprachnachricht. Eine Pause mitten im Satz beendet ihn nicht mehr mit einem Punkt oder Fragezeichen.

Die ukrainische Stimme liest Kommas, ohne sie wie eine Frage klingen zu lassen.

Im Verlauf heißt ein Tastaturdiktat, dessen Aufnahme behalten wurde, jetzt „Tastaturaufnahme“, und Einträge mit Aufnahme zeigen eine kleine Wellenform. Im Auswahlmodus bleiben die Kategorien und das Symbol jedes Eintrags sichtbar.

Außerdem braucht Hovir im Hintergrund weniger Speicher, fängt sich wieder, wenn iOS den Ton neu startet, und verliert keine Tastaturdiktate mehr auf dem Weg in den Verlauf.

Danke, dass du Hovir nutzt.""",
}
if VERSION == "1.4.1":
    for _loc, _w in WHATSNEW_141.items():
        L[_loc]["whatsnew"] = _w

def check():
    for loc, d in L.items():
        if d.get("name"): assert len(d["name"]) <= 30, (loc, "name")
        if d.get("subtitle"): assert len(d["subtitle"]) <= 30, (loc, "subtitle", len(d["subtitle"]))
        assert len(d["keywords"]) <= 100, (loc, "keywords", len(d["keywords"]))
        assert len(d["promo"]) <= 170, (loc, "promo", len(d["promo"]))
        assert len(d["description"]) <= 4000, (loc, "description")
        assert len(d.get("whatsnew", "")) <= 4000, (loc, "whatsNew")


def act(method, path, body, what):
    print(("  + " if APPLY else "  would ") + what)
    return call(method, path, body) if APPLY else None


def main():
    check()
    print(("Applying" if APPLY else "Dry run (nothing changes; --apply to do it)") + f" for {VERSION}\n")
    # (the versionString filter misses a version pulled from review: matched here instead)
    versions = [v for v in call("GET", f"/v1/apps/{APP}/appStoreVersions?limit=50")["data"]
                if v["attributes"]["versionString"] == VERSION]
    if not versions:
        sys.exit(f"no version {VERSION}")
    vid = versions[0]["id"]
    vlocs = {l["attributes"]["locale"]: l for l in
             call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations?limit=50")["data"]}
    info = next(i for i in call("GET", f"/v1/apps/{APP}/appInfos")["data"]
                if (i["attributes"].get("appStoreState") or i["attributes"].get("state")) != "READY_FOR_SALE")
    ilocs = {l["attributes"]["locale"]: l for l in
             call("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations?limit=50")["data"]}

    for loc, d in L.items():
        print(loc)
        # name, subtitle, privacy policy (the app's, all versions)
        if loc in ilocs and d.get("name") and (ilocs[loc]["attributes"].get("name") != d["name"]
                                               or ilocs[loc]["attributes"].get("subtitle") != d["subtitle"]):
            iid = ilocs[loc]["id"]
            act("PATCH", f"/v1/appInfoLocalizations/{iid}", {"data": {"type": "appInfoLocalizations", "id": iid,
                "attributes": {"name": d["name"], "subtitle": d["subtitle"]}}},
                f"store name '{d['name']}', subtitle '{d['subtitle']}'")
        if loc not in ilocs:
            act("POST", "/v1/appInfoLocalizations", {"data": {"type": "appInfoLocalizations",
                "attributes": {"locale": loc, "name": d["name"], "subtitle": d["subtitle"], "privacyPolicyUrl": PRIVACY},
                "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info["id"]}}}}},
                f"store name '{d['name']}', subtitle '{d['subtitle']}'")
            # Apple creates the version's page for that language along with it: look again
            if APPLY:
                vlocs = {l["attributes"]["locale"]: l for l in
                         call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations?limit=50")["data"]}
        attrs = {"description": d["description"], "keywords": d["keywords"], "promotionalText": d["promo"],
                 "supportUrl": SUPPORT}
        if d.get("whatsnew"):
            attrs["whatsNew"] = d["whatsnew"]
        if loc in vlocs:
            lid = vlocs[loc]["id"]
            act("PATCH", f"/v1/appStoreVersionLocalizations/{lid}", {"data": {"type": "appStoreVersionLocalizations",
                "id": lid, "attributes": attrs}}, "update description, keywords, promotional text"
                + (", What's New" if "whatsNew" in attrs else ""))
        else:
            attrs["locale"] = loc
            act("POST", "/v1/appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations",
                "attributes": attrs, "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}},
                "create the store page: description, keywords, What's New, promotional text (English screenshots)")


if __name__ == "__main__":
    main()
