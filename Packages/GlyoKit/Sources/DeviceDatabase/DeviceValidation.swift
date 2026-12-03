import Foundation

/// Checks device files against the rules in `device.schema.json`, plus rules a schema can't express
/// (unique IDs, no duplicate match rules across files). Runs in `make test` over every bundled file,
/// and later (M5) on community-submitted files.
public enum DeviceValidation {
    public static let allowedTopLevelKeys: Set<String> = ["id", "name", "brand", "match", "template", "illustration", "controls", "hidpp", "source"]
    public static let allowedMatchKeys: Set<String> = ["transport", "vendorId", "productId", "wirelessPid", "hidppName"]
    public static let allowedControlKeys: Set<String> = ["id", "kind", "cgButton", "hidppControlId", "hardwareOnly", "axis", "freeSpin", "touch", "keyCode", "label"]
    public static let allowedHIDPPKeys: Set<String> = ["protocol", "expectFeatures"]

    /// Problems in one file's raw JSON. An empty result means the file is valid.
    public static func problems(inJSON data: Data, fileName: String) -> [String] {
        var problems: [String] = []
        func fail(_ message: String) { problems.append("\(fileName): \(message)") }

        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ["\(fileName): not a JSON object"]
        }
        for key in object.keys where !allowedTopLevelKeys.contains(key) { fail("unknown key \"\(key)\"") }

        let entry: DeviceEntry
        do {
            entry = try JSONDecoder().decode(DeviceEntry.self, from: data)
        } catch {
            return problems + ["\(fileName): \(error)"]
        }

        if entry.id.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) == nil { fail("id must be lowercase-kebab-case") }
        if entry.name.trimmingCharacters(in: .whitespaces).isEmpty { fail("name is empty") }
        if entry.brand.trimmingCharacters(in: .whitespaces).isEmpty { fail("brand is empty") }
        if entry.source.trimmingCharacters(in: .whitespaces).isEmpty { fail("source is empty") }
        if let template = entry.template, !DeviceEntry.validTemplates.contains(template) { fail("unknown template \"\(template)\"") }

        if let rawMatches = object["match"] as? [[String: Any]] {
            if rawMatches.isEmpty { fail("match must not be empty (omit it for templates)") }
            for raw in rawMatches { for key in raw.keys where !allowedMatchKeys.contains(key) { fail("unknown match key \"\(key)\"") } }
        }
        for rule in entry.match ?? [] {
            for (label, value) in [("vendorId", rule.vendorId), ("productId", rule.productId), ("wirelessPid", rule.wirelessPid)] {
                if let value, DeviceEntry.parseHex16(value) == nil { fail("\(label) \"\(value)\" must look like 0x046d") }
            }
            switch rule.transport {
            case .usb, .bluetooth:
                if rule.vendorID == nil || rule.productID == nil { fail("\(rule.transport.rawValue) match needs vendorId and productId") }
            case .hidppReceiver:
                if rule.wirelessPID == nil && rule.hidppName == nil { fail("hidpp-receiver match needs wirelessPid or hidppName") }
            }
        }

        if let rawControls = object["controls"] as? [[String: Any]] {
            for raw in rawControls { for key in raw.keys where !allowedControlKeys.contains(key) { fail("unknown control key \"\(key)\"") } }
        }
        var controlIDs = Set<String>()
        for control in entry.controls ?? [] {
            if !controlIDs.insert(control.id).inserted { fail("duplicate control id \"\(control.id)\"") }
            if let cid = control.hidppControlId, DeviceEntry.parseHex16(cid) == nil { fail("hidppControlId \"\(cid)\" must look like 0x00c3") }
            if control.kind == .wheel, control.axis == nil { fail("wheel \"\(control.id)\" needs an axis") }
            if let key = control.keyCode {
                if !(0...127).contains(key) { fail("keyCode \(key) of \"\(control.id)\" is out of range") }
                if let cg = control.cgButton, !(27...31).contains(cg) { fail("key button \"\(control.id)\" needs a virtual cgButton 27...31") }
            }
        }

        if let rawHIDPP = object["hidpp"] as? [String: Any] {
            for key in rawHIDPP.keys where !allowedHIDPPKeys.contains(key) { fail("unknown hidpp key \"\(key)\"") }
        }
        if let proto = entry.hidpp?.protocol, proto != "1.0", proto != "2.0" { fail("hidpp.protocol must be 1.0 or 2.0") }
        for feature in entry.hidpp?.expectFeatures ?? [] where DeviceEntry.parseHex16(feature) == nil {
            fail("expectFeatures entry \"\(feature)\" must look like 0x1b04")
        }
        return problems
    }

    /// Cross-file rules: unique ids among files of the same kind, and no two files claiming the same
    /// USB or Bluetooth product.
    public static func crossFileProblems(_ entries: [(entry: DeviceEntry, curated: Bool)]) -> [String] {
        var problems: [String] = []
        var seen: [String: Bool] = [:]
        var productOwners: [String: String] = [:]
        for (entry, curated) in entries {
            if let previous = seen[entry.id], previous == curated { problems.append("duplicate id \"\(entry.id)\"") }
            seen[entry.id] = curated
        }
        // Only the entries that actually win (curated over generated) can claim products.
        let winners = Dictionary(entries.map { ($0.entry.id, $0) }, uniquingKeysWith: { a, b in a.curated ? a : b }).values
        for (entry, _) in winners {
            for rule in entry.match ?? [] where rule.transport != .hidppReceiver {
                guard let v = rule.vendorID, let p = rule.productID else { continue }
                let key = "\(rule.transport.rawValue):\(String(format: "%04x:%04x", v, p))"
                if let owner = productOwners[key], owner != entry.id {
                    problems.append("\(key) is claimed by both \(owner) and \(entry.id)")
                }
                productOwners[key] = entry.id
            }
        }
        return problems
    }
}
