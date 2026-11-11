import Foundation

/// The bundled device database plus vendor-name lookups. Loaded once, then read-only.
public final class DeviceDatabase: Sendable {
    /// User files first (they win when matching), then bundled files.
    public let entries: [DeviceEntry]
    /// Setup templates (device files without `match`), in order from fewest to most buttons.
    public let templates: [DeviceEntry]
    /// IDs of entries that came from the user's own folder (made by setup).
    public let userEntryIDs: Set<String>
    private let usbVendors: [String: String]
    private let bluetoothCompanies: [String: String]

    public init(entries: [DeviceEntry], templates: [DeviceEntry] = [], userEntryIDs: Set<String> = [],
                usbVendors: [String: String] = [:], bluetoothCompanies: [String: String] = [:]) {
        self.entries = entries
        self.templates = templates
        self.userEntryIDs = userEntryIDs
        self.usbVendors = usbVendors
        self.bluetoothCompanies = bluetoothCompanies
    }

    /// Loads everything bundled with Glide. Hand-written files win over generated (libratbag) files
    /// with the same id.
    ///
    /// - Parameter userDirectory: the user's own device files (made by setup). They come first, so a
    ///   learned mouse wins over a bundled file for the same product. Invalid user files are skipped.
    public static func bundled(userDirectory: URL? = nil) throws -> DeviceDatabase {
        let decoder = JSONDecoder()
        var byID: [String: DeviceEntry] = [:]
        for (url, curated) in try bundledDeviceFiles() {
            let entry = try decoder.decode(DeviceEntry.self, from: Data(contentsOf: url))
            if curated || byID[entry.id] == nil { byID[entry.id] = entry }
        }
        let user = userDirectory.map(loadUserFiles) ?? []
        let userIDs = Set(user.map(\.id))
        let bundled = byID.values.filter { !userIDs.contains($0.id) }.sorted { $0.id < $1.id }
        let usb = try loadVendorTable("usb-vendors", key: "vendors")
        let bt = try loadVendorTable("bluetooth-companies", key: "companies")
        return DeviceDatabase(entries: user + bundled, templates: try bundledTemplates(), userEntryIDs: userIDs,
                              usbVendors: usb, bluetoothCompanies: bt)
    }

    /// The order templates are offered in, fewest buttons first.
    public static let templateOrder = ["basic", "travel", "everyday", "gaming", "productivity", "vertical", "trackball", "ambidextrous", "mmo"]

    public static func bundledTemplates() throws -> [DeviceEntry] {
        guard let root = Bundle.module.url(forResource: "templates", withExtension: nil) else { return [] }
        let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        let entries = try urls.map { try JSONDecoder().decode(DeviceEntry.self, from: Data(contentsOf: $0)) }
        return entries.sorted { (templateOrder.firstIndex(of: $0.id) ?? 99) < (templateOrder.firstIndex(of: $1.id) ?? 99) }
    }

    public static func templateFiles() -> [URL] {
        guard let root = Bundle.module.url(forResource: "templates", withExtension: nil) else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
    }

    /// Valid files from the user's folder, sorted by id.
    public static func loadUserFiles(_ directory: URL) -> [DeviceEntry] {
        let urls = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
        return urls.compactMap { url -> DeviceEntry? in
            guard let data = try? Data(contentsOf: url),
                  DeviceValidation.problems(inJSON: data, fileName: url.lastPathComponent).isEmpty else { return nil }
            return try? JSONDecoder().decode(DeviceEntry.self, from: data)
        }
        .sorted { $0.id < $1.id }
    }

    /// Writes a learned device file into the user's folder (pretty, stable key order, so it's easy to share).
    public static func saveUserFile(_ entry: DeviceEntry, to directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(entry.id).json")
        try encode(entry).write(to: url, options: .atomic)
        return url
    }

    public static func encode(_ entry: DeviceEntry) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(entry)
    }

    /// All bundled device files, flagged as hand-written (top level) or generated (subfolders).
    public static func bundledDeviceFiles() throws -> [(url: URL, curated: Bool)] {
        guard let root = Bundle.module.url(forResource: "devices", withExtension: nil) else { return [] }
        var result: [(URL, Bool)] = []
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "json" else { continue }
            let curated = url.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL
            result.append((url, curated))
        }
        return result.sorted { $0.0.path < $1.0.path }
    }

    private static func loadVendorTable(_ name: String, key: String) throws -> [String: String] {
        guard let url = Bundle.module.url(forResource: "vendors/\(name)", withExtension: "json")
            ?? Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "vendors")
        else { return [:] }
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return object?[key] as? [String: String] ?? [:]
    }

    // MARK: Vendor names (PRD F1)

    /// Raw name from the USB ID Repository, e.g. "Logitech, Inc.".
    public func usbVendorName(_ vendorID: UInt16) -> String? {
        usbVendors[String(format: "%04x", vendorID)]
    }

    /// Raw name from the Bluetooth SIG company list.
    public func bluetoothCompanyName(_ companyID: UInt16) -> String? {
        bluetoothCompanies[String(format: "%04x", companyID)]
    }

    /// Display brand for a vendor ID. `fromBluetoothSIG` is true when the device's vendor ID source
    /// is the Bluetooth SIG list rather than USB-IF.
    public func brand(vendorID: UInt16, fromBluetoothSIG: Bool) -> String? {
        let raw = fromBluetoothSIG ? bluetoothCompanyName(vendorID) : usbVendorName(vendorID)
        return raw.map(BrandName.clean)
    }
}

/// Turns registry names into short display brands: "Logitech, Inc." becomes "Logitech",
/// and "Pixart Imaging, Inc." becomes "Pixart Imaging".
public enum BrandName {
    private static let suffixes = [
        "co., ltd.", "co.,ltd.", "co. ltd.", "co ltd", "co., ltd", "corporation", "corp.", "corp", "inc.", "inc",
        "ltd.", "ltd", "llc", "gmbh", "s.a.", "ag", "b.v.", "a/s", "ab", "oy", "srl", "s.r.l.", "limited", "pte", "plc",
        "technologies", "technology", "electronics", "international", "(publ)",
    ]

    public static func clean(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Drop bracketed notes like "[hex]" or "(Taiwan)".
        name = name.replacingOccurrences(of: #"\s*[\[\(][^\]\)]*[\]\)]\s*$"#, with: "", options: .regularExpression)
        var changed = true
        while changed {
            changed = false
            let trimmed = name.trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
            for suffix in suffixes {
                let lower = trimmed.lowercased()
                if lower.hasSuffix(" " + suffix) || lower.hasSuffix("," + suffix) {
                    let cut = trimmed.dropLast(suffix.count).trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
                    if !cut.isEmpty { name = cut; changed = true; break }
                }
            }
        }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
        return name.isEmpty ? raw : name
    }
}
