import Foundation

/// The short label the keyboard widget shows for a layout, like the menu
/// bar's "CH" or "US": yours from `bar.keyboard.labels`, a known one for
/// Apple's layouts, or one made from the name.
public enum KeyboardLabel {
    /// Apple's layouts, by the end of their ID (com.apple.keylayout.SwissGerman).
    static let known: [String: String] = [
        "US": "US", "ABC": "ABC", "USInternational-PC": "US", "USExtended": "US", "ABC-QWERTZ": "ABC", "ABC-AZERTY": "ABC",
        "ABC-India": "IN", "British": "GB", "British-PC": "GB", "Australian": "AU", "Canadian": "CA", "Canadian-CSA": "CA",
        "Irish": "IE", "Irish-Extended": "IE", "Dvorak": "DV", "Dvorak-Left": "DV", "Dvorak-Right": "DV",
        "DVORAK-QWERTYCMD": "DV", "Colemak": "CO",
        "German": "DE", "Austrian": "AT", "SwissGerman": "CH", "SwissFrench": "CH", "Swiss French": "CH",
        "French": "FR", "French-PC": "FR", "French-numerical": "FR", "Belgian": "BE",
        "Italian": "IT", "Italian-Pro": "IT", "Spanish": "ES", "Spanish-ISO": "ES", "LatinAmerican": "LA",
        "Portuguese": "PT", "Brazilian": "BR", "Brazilian-ABNT2": "BR", "Brazilian-Pro": "BR",
        "Dutch": "NL", "Danish": "DK", "Norwegian": "NO", "NorwegianExtended": "NO", "Swedish": "SE", "Swedish-Pro": "SE",
        "Finnish": "FI", "FinnishExtended": "FI", "Icelandic": "IS", "Polish": "PL", "PolishPro": "PL",
        "Czech": "CZ", "Czech-QWERTY": "CZ", "Slovak": "SK", "Slovak-QWERTY": "SK", "Hungarian": "HU", "Hungarian-QWERTY": "HU",
        "Romanian": "RO", "Romanian-Standard": "RO", "Croatian": "HR", "Croatian-PC": "HR", "Slovenian": "SI",
        "Turkish": "TR", "Turkish-QWERTY": "TR", "Turkish-QWERTY-PC": "TR", "Greek": "GR", "GreekPolytonic": "GR",
        "Russian": "RU", "RussianWin": "RU", "Russian-Phonetic": "RU", "Ukrainian": "UA", "Ukrainian-PC": "UA",
        "Hebrew": "HE", "Hebrew-QWERTY": "HE", "Arabic": "AR", "Arabic-QWERTY": "AR", "Persian": "FA",
        "Estonian": "EE", "Latvian": "LV", "Lithuanian": "LT", "Maltese": "MT", "Serbian": "SR", "Serbian-Latin": "SR",
        "Bulgarian": "BG", "Macedonian": "MK", "Georgian-QWERTY": "GE", "Armenian-HMQWERTY": "HY", "Kazakh": "KK",
        "Thai": "TH", "Vietnamese": "VI", "Korean": "KO", "Japanese": "JP", "Kana": "JP",
    ]

    /// - id: the input source ID, e.g. "com.apple.keylayout.SwissGerman".
    /// - name: its name as macOS shows it, e.g. "Swiss German".
    public static func short(id: String, name: String, labels: [String: String] = [:]) -> String {
        if let mine = labels[name] ?? labels[id] ?? labels[String(id.split(separator: ".").last ?? "")] { return mine }
        let last = String(id.split(separator: ".").last ?? "")
        if id.hasPrefix("com.apple.keylayout."), let k = known[last] { return k }
        // Made from the name: the first letters of its words, or its start.
        let words = name.split { !$0.isLetter }.map(String.init).filter { !$0.isEmpty }
        // A two-letter word is most likely a country: "custom-us-altgr-intl" → US.
        if let cc = words.first(where: { $0.count == 2 }) { return cc.uppercased() }
        if words.count >= 2 { return String(words.prefix(3).compactMap(\.first)).uppercased() }
        return String((words.first ?? name).prefix(3)).uppercased()
    }

    /// The label for one of your layouts, told apart from the others: two that
    /// would both read "US" (Apple's U.S. and a custom US one) become US and
    /// US+. Apple's own layout keeps the plain label; yours always win.
    /// - all: every enabled layout, `layout` among them, as (id, name).
    public static func short(id: String, name: String, among all: [(id: String, name: String)],
                             labels: [String: String] = [:]) -> String {
        let base = short(id: id, name: name, labels: labels)
        if isMine(id: id, name: name, labels) { return base }
        let same = all.filter { !isMine(id: $0.id, name: $0.name, labels) && short(id: $0.id, name: $0.name, labels: labels) == base }
        guard same.count > 1, let me = same.firstIndex(where: { $0.id == id }) else { return base }
        // Apple's first, then the others in your order.
        let order = same.indices.sorted { a, b in
            let aa = same[a].id.hasPrefix("com.apple."), bb = same[b].id.hasPrefix("com.apple.")
            return aa != bb ? aa : a < b
        }
        let rank = order.firstIndex(of: me) ?? 0
        if rank == 0 { return base }
        return same.count == 2 ? base + "+" : base + "\(rank + 1)"
    }

    private static func isMine(id: String, name: String, _ labels: [String: String]) -> Bool {
        labels[name] != nil || labels[id] != nil || labels[String(id.split(separator: ".").last ?? "")] != nil
    }
}
