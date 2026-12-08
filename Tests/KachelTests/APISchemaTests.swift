import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// schemas/kachel-api-v1.json is the promise: everything `kachel query`,
/// `kachel subscribe` and `kachel --json` print must match it, and every
/// key they print must be in it.
final class APISchemaTests: WindowManagerTestCase {
    static let schema: [String: Any] = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try! Data(contentsOf: root.appendingPathComponent("schemas/kachel-api-v1.json"))
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }()

    /// The bits of JSON Schema the file uses: type, properties, required,
    /// items, enum, const, $ref, oneOf. Strict: no keys the schema doesn't name.
    func problems(_ value: Any, _ s: [String: Any], at path: String = "$") -> [String] {
        if let ref = s["$ref"] as? String {
            let name = String(ref.dropFirst("#/$defs/".count))
            guard let def = (Self.schema["$defs"] as? [String: Any])?[name] as? [String: Any] else { return ["\(path): no \(ref)"] }
            return problems(value, def, at: path)
        }
        if let one = s["oneOf"] as? [[String: Any]] {
            let fits = one.filter { problems(value, $0, at: path).isEmpty }.count
            return fits == 1 ? [] : ["\(path): fits \(fits) of oneOf"]
        }
        if let c = s["const"] {
            return (c as AnyObject).isEqual(value) ? [] : ["\(path): not \(c)"]
        }
        if let e = s["enum"] as? [Any], !e.contains(where: { ($0 as AnyObject).isEqual(value) }) {
            return ["\(path): \(value) not in enum"]
        }
        var out: [String] = []
        if let t = s["type"] {
            let types = (t as? [String]) ?? [t as! String]
            if !types.contains(where: { Self.isType(value, $0) }) { return ["\(path): \(value) isn't \(types)"] }
        }
        if let d = value as? [String: Any], let props = s["properties"] as? [String: Any] {
            for r in s["required"] as? [String] ?? [] where d[r] == nil { out.append("\(path).\(r): missing") }
            for (k, v) in d {
                guard let sub = props[k] as? [String: Any] else { out.append("\(path).\(k): not in the schema"); continue }
                out += problems(v, sub, at: "\(path).\(k)")
            }
        }
        if let a = value as? [Any], let items = s["items"] as? [String: Any] {
            for (i, v) in a.enumerated() { out += problems(v, items, at: "\(path)[\(i)]") }
        }
        return out
    }

    static func isType(_ v: Any, _ t: String) -> Bool {
        let isBool = (v as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false
        switch t {
        case "null": return v is NSNull
        case "boolean": return isBool
        case "integer": return !isBool && (v as? NSNumber).map { $0.doubleValue.rounded() == $0.doubleValue } ?? false
        case "number": return !isBool && v is NSNumber
        case "string": return v is String
        case "array": return v is [Any]
        case "object": return v is [String: Any]
        default: return false
        }
    }

    func check(_ text: String, _ def: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let value = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed) else {
            return XCTFail("not JSON: \(text)", file: file, line: line)
        }
        let p = problems(value, ["$ref": "#/$defs/\(def)"])
        XCTAssertEqual(p, [], text, file: file, line: line)
    }

    func array(_ text: String, _ def: String, file: StaticString = #filePath, line: UInt = #line) {
        let items = try! JSONSerialization.jsonObject(with: Data(text.utf8)) as! [Any]
        XCTAssertFalse(items.isEmpty, file: file, line: line)
        for i in items {
            let d = try! JSONSerialization.data(withJSONObject: i)
            check(String(decoding: d, as: UTF8.self), def, file: file, line: line)
        }
    }

    func testQueries() throws {
        try start(screens: [Self.screen1, Self.screen2])
        sys.open("com.apple.Safari", title: "A")
        let b = sys.open("com.apple.Terminal", title: "B")
        refresh()
        XCTAssertTrue(wm.ctl("toggle-float --window \(b.id)").ok)
        array(wm.ctl("query windows").output, "window")
        array(wm.ctl("query workspaces").output, "workspace")
        array(wm.ctl("query screens").output, "screen")
        check(wm.ctl("query focused").output, "focused")
        try run("workspace 5")
        check(wm.ctl("query focused").output, "focused")
        check(wm.ctl("query setup").output, "setup")
        check(wm.ctl("version --json").output, "version")
        for code in [API.ErrorCode.noWindow, .notRunning] { check(Ctl.errorJSON(code, "why"), "error") }
    }

    func testEveryEvent() throws {
        try start(displays: [Self.laptop], config: """
        scratchpads:
          - name: notes
            app: com.apple.Notes
            run: open -a Notes
        setups:
          - name: MacBook
            displays: [builtin]
        keys: {}

        """)
        refresh()
        var got: [String: [String]] = [:]
        _ = wm.currentEvents().map { got[$0.kind, default: []].append($0.line) }
        wm.onEvent = { kind, line in got[kind, default: []].append(line) }
        let a = sys.open("com.apple.Safari", title: "A")
        refresh()
        try run("workspace 2")
        try run("next-layout")
        try run("toggle-fullscreen")
        try run("workspace 1")
        try run("toggle-float")
        try run("toggle-tiling")
        try run("toggle-tiling")
        try run("scratchpad notes")
        sys.open("com.apple.Notes", title: "Notes", pid: 2000)
        refresh()
        try run("scratchpad notes")
        connect([Self.laptop, Self.dell])
        a.close()
        refresh()
        wm.announce("config", ["reloaded": true, "error": NSNull()])
        wm.announce("config", ["reloaded": true, "error": "line 3: no such key"])
        XCTAssertEqual(Set(got.keys), Set(API.events), "every event happened at least once")
        for (kind, lines) in got { for l in lines { check(l, "event-\(kind)") } }
    }

    func testTheSchemaNamesEveryEvent() {
        let defs = Self.schema["$defs"] as! [String: Any]
        XCTAssertEqual(Set(defs.keys.filter { $0.hasPrefix("event-") }.map { String($0.dropFirst(6)) }), Set(API.events))
        XCTAssertEqual(((defs["error"] as! [String: Any])["properties"] as! [String: Any]).count, 2)
        let codes = (((defs["error"] as! [String: Any])["properties"] as! [String: Any])["error"] as! [String: Any])["enum"] as! [String]
        XCTAssertEqual(Set(codes), Set(API.ErrorCode.allCases.map(\.rawValue)))
    }
}
