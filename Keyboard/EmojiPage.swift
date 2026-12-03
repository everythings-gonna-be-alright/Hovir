import SwiftUI
import UIKit

/// Emoji (hold 123), laid out like Apple's emoji keyboard: one sideways-scrolling strip of
/// every category, frequently used first, the category in view named at the top; ABC, category icons and
/// delete along the bottom. (An extension can't bring up the system emoji keyboard.)
struct EmojiPage: View {
    @ObservedObject var model: KeyboardModel
    let onABC: () -> Void
    let onSearch: () -> Void
    @AppStorage("recentEmoji") private var recentRaw = ""

    /// Apple's categories and order (Smileys & People together), with SF Symbols for its bottom-bar icons.
    static let categories: [(icon: String, name: String, emoji: String)] = [
        ("face.smiling.inverse", "Smileys & People", "😀😃😄😁😆😅😂🤣🥲😊😇🙂🙃😉😌😍🥰😘😗😙😚😋😛😝😜🤪🤨🧐🤓😎🥸🤩🥳😏😒😞😔😟😕🙁😣😖😫😩🥺😢😭😤😠😡🤬🤯😳🥵🥶😱😨😰😥😓🫣🤗🫡🤔🫢🤭🤫🤥😶😐😑😬🫠🙄😯😦😧😮😲🥱😴🤤😪😵🫥🤐🥴🤢🤮🤧😷🤒🤕🤑🤠😈👿👹👺🤡💩👻💀👽🤖🎃😺😸😹😻😼😽🙀😿😾👋🤚🖐✋🖖👌🤌🤏✌🤞🫰🤟🤘🤙👈👉👆🖕👇☝🫵👍👎✊👊🤛🤜👏🙌🫶👐🤲🤝🙏✍💅🤳💪🦾🦵🦶👂🦻👃🧠🫀🫁🦷🦴👀👁👅👄🫦👶🧒👦👧🧑👱👨🧔👩🧓👴👵🙍🙎🙅🙆💁🙋🧏🙇🤦🤷👮💂🥷👷🤴👸👳👲🧕🤵👰🤰🤱👼🎅🤶🦸🦹🧙🧚🧛🧜🧝🧞🧟💆💇🚶🧍🧎🏃💃🕺👯🧖🧗🤺🏇🏂🏄🚣🏊🚴🚵🤸🤼🤽🤾🤹🧘🛀🛌👭👫👬💏💑👪"),
        ("dog", "Animals & Nature", "🐶🐱🐭🐹🐰🦊🐻🐼🐨🐯🦁🐮🐷🐸🐵🙈🙉🙊🐒🐔🐧🐦🐤🐣🐥🦆🦅🦉🦇🐺🐗🐴🦄🐝🪱🐛🦋🐌🐞🐜🪰🪲🪳🦟🦗🦂🐢🐍🦎🦖🦕🐙🦑🦐🦞🦀🐡🐠🐟🐬🐳🐋🦈🐊🐅🐆🦓🦍🦧🐘🦛🦏🐪🐫🦒🦘🦬🐃🐂🐄🐎🐖🐏🐑🦙🐐🦌🐕🐩🦮🐈🐓🦃🦤🦚🦜🦢🦩🐇🦝🦨🦡🦫🦦🦥🐁🐀🦔🌵🎄🌲🌳🌴🪵🌱🌿🍀🎍🪴🎋🍃🍂🍁🍄🐚🪨🌾💐🌷🌹🥀🌺🌸🌼🌻🌞🌝🌛🌜🌚🌕🌖🌗🌘🌑🌒🌓🌔🌙🌎🌍🌏🪐💫🌟✨💥🔥🌈🌤🌥🌦🌧🌩🌨🌬💨💧💦🫧🌊🌫"),
        ("carrot", "Food & Drink", "🍏🍎🍐🍊🍋🍌🍉🍇🍓🫐🍈🍒🍑🥭🍍🥥🥝🍅🍆🥑🥦🥬🥒🫑🌽🥕🫒🧄🧅🥔🍠🥐🥯🍞🥖🥨🧀🥚🍳🧈🥞🧇🥓🥩🍗🍖🌭🍔🍟🍕🫓🥪🥙🧆🌮🌯🫔🥗🥘🫕🥫🍝🍜🍲🍛🍣🍱🥟🦪🍤🍙🍚🍘🍥🥠🥮🍢🍡🍧🍨🍦🥧🧁🍰🎂🍮🍭🍬🍫🍿🍩🍪🌰🥜🍯🥛🍼🫖🍵🧃🥤🧋🍶🍺🍻🥂🍷🥃🍸🍹🧉🍾🧊🥄🍴🍽🥣🥡🥢🧂"),
        ("soccerball", "Activity", "🏀🏈🥎🎾🏐🏉🥏🎱🪀🏓🏸🏒🏑🥍🏏🪃🥅🪁🏹🎣🤿🥊🥋🎽🛹🛼🛷🥌🎿🪂🏆🥇🥈🥉🏅🎖🏵🎗🎫🎟🎪🎭🩰🎨🎬🎤🎧🎼🎹🥁🪘🎷🎺🪗🎸🪕🎻🎲🎯🎳🎮🎰🧩"),
        ("car", "Travel & Places", "🚗🚕🚙🚌🚎🏎🚓🚑🚒🚐🛻🚚🚛🚜🛴🚲🛵🏍🛺🚨🚔🚍🚘🚖🚡🚠🚟🚃🚋🚞🚝🚄🚅🚈🚂🚆🚇🚊🚉🛫🛬🛩💺🛰🚀🛸🚁🛶🚤🛥🛳🚢🪝🚧🚦🚥🚏🗺🗿🗽🗼🏰🏯🏟🎡🎢🎠🏖🏝🏜🌋🏔🗻🏕🛖🏠🏡🏘🏚🏗🏭🏢🏬🏣🏤🏥🏦🏨🏪🏫🏩💒🏛🕌🕍🛕🕋🛤🛣🗾🎑🏞🌅🌄🌠🎇🎆🌇🌆🏙🌃🌌🌉🌁"),
        ("lightbulb", "Objects", "📱📲💻🖥🖨🖱🖲🕹🗜💽💾💿📀📼📷📸📹🎥📽🎞📞📟📠📺📻🎙🎚🎛🧭⏱⏲⏰🕰⏳📡🔋🔌💡🔦🕯🪔🧯🛢💸💵💴💶💷🪙💰💳💎🪜🧰🪛🔧🔨🛠🪚🔩🪤🧱🧲🔫💣🧨🪓🔪🗡🛡🚬🪦🏺🔮📿🧿💈🔭🔬🕳🩹🩺💊💉🩸🧬🦠🧫🧪🌡🧹🪠🧺🧻🚽🚰🚿🛁🧼🪥🪒🧽🪣🧴🛎🔑🗝🚪🪑🛋🛏🧸🪆🖼🪞🪟🛍🛒🎁🎈🎏🎀🪄🪅🎊🎉🎎🏮🎐🧧📩📨📧💌📥📤📦🏷🪧📪📫📬📭📮📯📜📃📄📑🧾📊📈📉🗒🗓📆📅🗑📇🗃🗳🗄📋📁📂🗂🗞📰📓📔📒📕📗📘📙📚📖🔖🧷🔗📎🖇📐📏🧮📌📍🖊🖋🖌🖍📝🔍🔎🔏🔐🔒🔓"),
        ("heart", "Symbols", "❤️🧡💛💚💙💜🖤🤍🤎💔💕💞💓💗💖💘💝💟🕉🔯🕎🛐⛎🆔🉑📴📳🈶🈸🈺🆚💮🉐🈴🈵🈹🈲🆎🆑🆘❌⭕🛑⛔📛🚫💯💢🚷🚯🚳🚱🔞📵🚭❗❕❓❔🔅🔆🚸🔱🔰✅💹❎🌐💠🌀💤🏧🚾🛗🈳🛂🛃🛄🛅🚹🚺🚼🚻🚮🎦📶🈁🔣🔤🔡🔠🆖🆗🆙🆒🆕🆓🔟🔢⏸⏯⏹⏺⏭⏮⏩⏪⏫⏬🔼🔽🔀🔁🔂🔄🔃🎵🎶➕➖➗🟰💲💱➰➿🔚🔙🔛🔝🔜🔘🔴🟠🟡🟢🔵🟣🟤🔺🔻🔸🔹🔶🔷🔳🔲🟥🟧🟨🟩🟦🟪🟫🔈🔇🔉🔊🔔🔕📣📢💬💭🗯🃏🎴🕐🕑🕒🕓🕔🕕🕖🕗🕘🕙🕚🕛"),
        ("flag", "Flags", "🏳️🏴🏁🚩🏳️‍🌈🇺🇦🇺🇸🇬🇧🇨🇦🇦🇺🇩🇪🇫🇷🇮🇹🇪🇸🇵🇹🇵🇱🇳🇱🇧🇪🇨🇭🇦🇹🇨🇿🇸🇰🇭🇺🇷🇴🇧🇬🇬🇷🇹🇷🇲🇩🇬🇪🇱🇹🇱🇻🇪🇪🇫🇮🇸🇪🇳🇴🇩🇰🇮🇸🇮🇪🇯🇵🇰🇷🇨🇳🇮🇳🇮🇱🇧🇷🇲🇽🇦🇷🇨🇱🇿🇦🇪🇬🇳🇬🇰🇪🇦🇪🇸🇦🇸🇬🇹🇭🇻🇳🇮🇩🇵🇭🇳🇿🇪🇺🇺🇳"),
    ]

    private var recents: [String] { recentRaw.isEmpty ? [] : recentRaw.components(separatedBy: " ") }

    /// the section in view (scrolling updates it; a tab scrolls to it)
    @State private var visible: Int?
    private var current: Int { visible ?? -1 }

    private var tabs: [(id: Int, icon: String, name: String)] {
        [(-1, "clock", "Frequently Used")] + Self.categories.enumerated().map { ($0.offset, $0.element.icon, $0.element.name) }
    }

    private func items(_ id: Int) -> [String] {
        // Character, not unicodeScalars: flags and ZWJ sequences stay whole
        // Frequently Used starts with a few favourites until there are recents
        id == -1 ? Self.frequent(recents) : Self.categories[id].emoji.map(String.init)
    }

    /// Like Apple's: four rows (three in landscape), about seven and a half columns on screen (the next one
    /// peeks in), scrolling sideways through every category in one strip.
    private static var rows: Int { KeyboardView.landscape ? 3 : 4 }
    private static let columns: CGFloat = 7.4

    /// Recently used first, topped up with popular ones, so the section is always full (like Apple's).
    static func frequent(_ recents: [String]) -> [String] {
        Array((recents + starters.filter { !recents.contains($0) }).prefix(32))
    }

    static let starters = ["😀", "👍", "❤️", "😂", "🙏", "🎉", "😊", "🔥", "😍", "👌", "😎", "🥰", "😢", "😘", "🤔", "👋",
                           "🙂", "😉", "👏", "💪", "✅", "🎁", "🇺🇦", "☕️", "😴", "🤗", "😁", "🥳"]

    var body: some View {
        GeometryReader { geo in
            let barH: CGFloat = 34
            let searchH: CGFloat = 40
            // the bar sits 10 pt up from the bottom: iOS clips the keyboard's lowest few points (at 5 pt the current
            // category's circle came out flat at the bottom)
            let lift: CGFloat = 10
            // even gaps: search field to grid, grid to the bar's icons (they sit inside a 34 pt bar)
            let gapTop: CGFloat = 8
            let gapBottom: CGFloat = 6  // a little room between the last row and the category bar
            let rowH = (geo.size.height - 2 - FullKeyboard.searchTopRoom(model) - searchH - gapTop - gapBottom - barH - lift) / CGFloat(Self.rows)
            // portrait: seven and a half across; landscape: square cells, as many as fit (like Apple's)
            let cellW = KeyboardView.landscape ? rowH * 1.05 : (geo.size.width - 12) / Self.columns
            VStack(spacing: 0) {
                // Apple's search field: tapping it types into a search instead of the text
                Button(action: { UIDevice.current.playInputClick(); onSearch() }) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium))
                        Text("Search Emoji").font(.system(size: 18))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .frame(height: searchH)
                    .background(Color.searchField, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
                .padding(.top, 2 + FullKeyboard.searchTopRoom(model))
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(tabs, id: \.id) { tab in
                                LazyHGrid(rows: Array(repeating: GridItem(.fixed(rowH), spacing: 0), count: Self.rows), spacing: 0) {
                                    ForEach(Array(items(tab.id).enumerated()), id: \.offset) { _, e in
                                        Button { tapped(e) } label: {
                                            Text(e)
                                                // big, with room around each
                                                .font(.system(size: min(38, min(rowH, cellW) * 0.7)))
                                                .frame(width: cellW, height: rowH)
                                                .contentShape(.rect)
                                        }
                                        .buttonStyle(EmojiPress())
                                    }
                                }
                                .id(tab.id)
                            }
                        }
                        .padding(.horizontal, 6)
                        .scrollTargetLayout()
                    }
                    .scrollPosition(id: $visible, anchor: .leading)
                    .noScrollEdgeBlur()
                    .frame(height: rowH * CGFloat(Self.rows))
                    .padding(.top, gapTop)
                    .padding(.bottom, gapBottom)
                    bottomBar(barH) { id in
                        UIDevice.current.playInputClick()
                        visible = id
                        proxy.scrollTo(id, anchor: .leading)
                    }
                    .padding(.bottom, lift)
                }
            }
        }
    }

    /// ABC · category icons (the one in view highlighted) · delete, as on Apple's emoji keyboard.
    private func bottomBar(_ h: CGFloat, jump: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            Button(action: { UIDevice.current.playInputClick(); onABC() }) {
                Text(model.typingLang == "uk" ? "АБВ" : "ABC")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: h)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if KeyboardView.landscape { Spacer(minLength: 8) }
            ForEach(tabs, id: \.id) { tab in
                Button { jump(tab.id) } label: {
                    Group {
                        if tab.icon == "face.smiling.inverse" { SolidSmiley(size: 19) }
                        else { Image(systemName: tab.icon).font(.system(size: 17, weight: .regular)) }
                    }
                        .foregroundStyle(Color.primary)  // bright, like Apple's; the circle marks the current one
                        .frame(width: 29, height: 29)
                        .background(tab.id == current ? Color.keyGlass : .clear, in: .circle)
                        // portrait: spread across; landscape: a compact group in the middle (like Apple's)
                        .frame(width: KeyboardView.landscape ? 38 : nil)
                        .frame(maxWidth: KeyboardView.landscape ? nil : .infinity, minHeight: h)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.name.localized)
                .accessibilityAddTraits(tab.id == current ? .isSelected : [])
            }
            if KeyboardView.landscape { Spacer(minLength: 8) }
            DeleteKey(width: 40, height: h, plain: true, action: model.backspace)
        }
        .padding(.horizontal, 4)
    }

    // MARK: search

    /// Emoji whose Unicode name or keywords contain every word of the query (English names, plus common
    /// English and Ukrainian words), recents first.
    static func search(_ query: String, recents raw: String) -> [String] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return frequent(raw.split(separator: " ").map(String.init)) }
        var out: [String] = []
        // a word matches a name word that starts with it, or with it less its last letter ("smile" -> "smiling")
        func matches(_ w: String, _ name: String) -> Bool {
            name.hasPrefix(w) || (w.count >= 4 && name.hasPrefix(String(w.dropLast())))
        }
        for (e, names) in index where words.allSatisfy({ w in names.contains { matches(w, $0) } }) {
            if !out.contains(e) { out.append(e) }
        }
        let recent = raw.split(separator: " ").map(String.init)
        return out.sorted { (recent.firstIndex(of: $0) ?? .max) < (recent.firstIndex(of: $1) ?? .max) }
    }

    /// emoji -> the words it's found by, in the categories' order
    private static let index: [(String, [String])] = {
        var extra: [String: [String]] = [:]
        for (word, emoji) in keywords { for e in emoji.map(String.init) { extra[e, default: []].append(word) } }
        return categories.flatMap { $0.emoji.map(String.init) }.map { e in
            let name = e.unicodeScalars.compactMap { $0.properties.name?.lowercased() }.joined(separator: " ")
            let words = name.split(separator: " ").map(String.init).filter { $0 != "variation" && $0 != "selector-16" }
            return (e, words + (extra[e] ?? []))
        }
    }()

    private static let keywords: [String: String] = [
        "smile": "😀😃😄😁😊🙂☺️😆", "love": "❤️😍🥰😘💕💖💘", "lol": "😂🤣😆", "laugh": "😂🤣😆😄", "happy": "😀😃😄😊🙂", "sad": "😢😭😞😔",
        "angry": "😠😡🤬", "cool": "😎🆒", "yes": "👍✅👌", "no": "👎❌🙅", "ok": "👌👍🆗", "party": "🎉🥳🎊",
        "thanks": "🙏", "please": "🙏", "hi": "👋", "hello": "👋", "bye": "👋", "wow": "😮🤯😲", "think": "🤔",
        "sleep": "😴💤", "coffee": "☕️", "birthday": "🎂🎁🥳", "money": "💰💸💵", "ukraine": "🇺🇦💙💛",
        "сміх": "😂🤣😆😄", "смішно": "😂🤣😆", "серце": "❤️💕💖💙💛", "любов": "❤️😍🥰😘💕", "кохаю": "❤️😍🥰😘",
        "радість": "😀😃😄😊🥳", "сум": "😢😭😞😔", "плач": "😢😭", "злий": "😠😡🤬", "так": "👍✅👌", "ні": "👎❌🙅",
        "ок": "👌👍", "дякую": "🙏", "привіт": "👋", "бувай": "👋", "вогонь": "🔥", "клас": "👍👌😎🔥",
        "свято": "🎉🥳🎊🎂", "вечірка": "🎉🥳🎊", "день": "🎂🎁☀️", "народження": "🎂🎁🥳", "подарунок": "🎁",
        "торт": "🎂🍰", "кава": "☕️", "чай": "🍵", "сон": "😴💤", "спати": "😴💤🛌", "думаю": "🤔", "гроші": "💰💸💵",
        "україна": "🇺🇦💙💛", "прапор": "🇺🇦🏳️🏁🚩", "квіти": "💐🌷🌹🌸", "сонце": "☀️🌞", "дощ": "🌧☔️", "сніг": "❄️☃️",
        "собака": "🐶🐕", "пес": "🐶🐕", "кіт": "🐱🐈", "кішка": "🐱🐈", "поцілунок": "😘😗😚💋", "обійми": "🤗🫂",
        "сила": "💪", "оплески": "👏", "вау": "😮🤯😲", "круто": "😎🔥🤩", "машина": "🚗", "дім": "🏠", "їжа": "🍕🍔🍝",
        "піца": "🍕", "пиво": "🍺🍻", "вино": "🍷", "музика": "🎵🎶🎧", "робота": "💼💻", "телефон": "📱", "час": "⏰⌚️",
    ]

    private func tapped(_ e: String) {
        model.type(e)
        var r = recents.filter { $0 != e }
        r.insert(e, at: 0)
        recentRaw = r.prefix(32).joined(separator: " ")
    }
}

/// Apple's emoji-key face: a solid circle in the text colour with the face's features cut out (the SF Symbol
/// `face.smiling.inverse` draws as an outline on iOS 26/27).
struct SolidSmiley: View {
    let size: CGFloat
    /// the face: white in dark mode, black in light; the features: the key's colour
    private static let face = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white : .black })
    private static let features = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 0.3, alpha: 1) : UIColor(white: 0.92, alpha: 1) })

    var body: some View {
        let u = size / 20  // drawn on a 20-unit face
        ZStack {
            Circle().fill(Self.face)
            // eyes
            HStack(spacing: 5 * u) {
                Capsule().frame(width: 2.2 * u, height: 3.6 * u)
                Capsule().frame(width: 2.2 * u, height: 3.6 * u)
            }
            .foregroundStyle(Self.features)
            .offset(y: -2.6 * u)
            // smile
            Path { p in
                p.addArc(center: CGPoint(x: 10 * u, y: 9.5 * u), radius: 5.2 * u,
                         startAngle: .degrees(25), endAngle: .degrees(155), clockwise: false)
            }
            .stroke(Self.features, style: StrokeStyle(lineWidth: 1.9 * u, lineCap: .round))
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// An emoji grows a little under the finger, like on Apple's keyboard.
struct EmojiPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 1.25 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
