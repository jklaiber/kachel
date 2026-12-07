import Foundation

/// The bar menu's calculator: "12*7.5" → "90". Numbers, + - * / % ^ and
/// brackets; × ÷ and x between numbers work too, and so does a comma for
/// the decimal point. Anything else isn't a sum, and the menu matches it as usual.
public enum Calculator {
    /// The result of `text`, or nil when it isn't a sum (a plain number isn't one).
    public static func evaluate(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("=") { t.removeFirst() }
        t = t.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
             .replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "X", with: "*")
        if !t.contains("."), t.contains(",") { t = t.replacingOccurrences(of: ",", with: ".") }
        let allowed = Set("0123456789.+-*/%^() ")
        guard !t.isEmpty, t.allSatisfy({ allowed.contains($0) }), t.contains(where: \.isNumber),
              t.contains(where: { "+-*/%^(".contains($0) }) else { return nil }
        var p = Parser(Array(t.filter { $0 != " " }))
        guard let v = p.sum(), p.atEnd, v.isFinite else { return nil }
        // "-5" alone is a number, not a sum.
        if t.first == "-", Double(t) != nil { return nil }
        return v
    }

    /// "90", "0.3333333333", "1e+21".
    public static func format(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }
        var s = String(format: "%.10g", v)
        if s.contains("."), !s.contains("e") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s
    }

    private struct Parser {
        let c: [Character]
        var i = 0
        init(_ c: [Character]) { self.c = c }
        var atEnd: Bool { i == c.count }

        private mutating func eat(_ ch: Character) -> Bool {
            if i < c.count, c[i] == ch { i += 1; return true }
            return false
        }

        mutating func sum() -> Double? {
            guard var v = product() else { return nil }
            while true {
                if eat("+") { guard let r = product() else { return nil }; v += r }
                else if eat("-") { guard let r = product() else { return nil }; v -= r }
                else { return v }
            }
        }

        mutating func product() -> Double? {
            guard var v = unary() else { return nil }
            while true {
                if eat("*") { guard let r = unary() else { return nil }; v *= r }
                else if eat("/") { guard let r = unary(), r != 0 else { return nil }; v /= r }
                else if eat("%") { guard let r = unary(), r != 0 else { return nil }; v = v.truncatingRemainder(dividingBy: r) }
                else { return v }
            }
        }

        // -2^2 is -4: the power before the sign.
        mutating func unary() -> Double? {
            if eat("-") { return unary().map { -$0 } }
            if eat("+") { return unary() }
            return power()
        }

        mutating func power() -> Double? {
            guard let b = atom() else { return nil }
            if eat("^") { guard let e = unary() else { return nil }; return pow(b, e) }    // right to left, 2^-1 too
            return b
        }

        mutating func atom() -> Double? {
            if eat("(") {
                guard let v = sum(), eat(")") else { return nil }
                return v
            }
            let start = i
            while i < c.count, c[i].isNumber || c[i] == "." { i += 1 }
            return i > start ? Double(String(c[start..<i])) : nil
        }
    }
}
