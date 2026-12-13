// TapModels.swift
//
// Taproom v1.0.0 — authoring models for a BrewStore source project.
// Foundation only, no SwiftUI / UIKit / Combine: this file must
// compile under plain swiftc on Linux so host tests can run it.
//
// Taproom is the creator side of BrewStore: BrewStore consumes
// sources, Taproom builds / previews / validates / publishes them.
// The fields here mirror what BrewStore's parser reads (see
// BrewStore's SOURCE-FORMAT.md and BrewSourceParser.swift). URL-ish
// fields are Strings, not URL: an author mid-typing has invalid
// text, and the editor must keep it — TapValidation reports it
// plainly instead of the model silently dropping it.
//
// Decoding is tolerant field-by-field (the BrewStore v1.0.11
// lesson): one wrong-typed field must never fail a whole project,
// and TapStore preserves records it cannot decode at all.

import Foundation

enum Taproom {
    static let appName = "TapRoom"
    static let bundleID = "com.speakthepeak.taproom"
    static let version = "1.0.6"
    static let build = "7"
}

// MARK: - Preserved unknown JSON

/// A JSON value Taproom does not model but refuses to lose. When a
/// source is imported, keys Taproom does not edit (AltStore `news`,
/// `featuredApps`, per-app extras, older `versions` entries) are
/// kept as TapJSONValues and written back on export, so an
/// import → edit → republish round-trip does not strip fields
/// other readers rely on. Numbers are Double (exact to 2^53, far
/// beyond any file size in a source).
enum TapJSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([TapJSONValue])
    case object([String: TapJSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([TapJSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: TapJSONValue].self) { self = .object(v); return }
        throw DecodingError.dataCorruptedError(
            in: c, debugDescription: "Unsupported JSON value")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v):
            // Whole numbers encode as integers so a preserved
            // `"size": 12345` does not come back as 12345.0.
            if v == v.rounded(), abs(v) < 9_007_199_254_740_992 {
                try c.encode(Int64(v))
            } else {
                try c.encode(v)
            }
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// From a JSONSerialization value (NSNumber / NSString / NSArray /
    /// NSDictionary / NSNull). Bool must be checked before NSNumber:
    /// JSONSerialization bridges true/false as NSNumber too.
    init(any value: Any) {
        switch value {
        case is NSNull:
            self = .null
        case let n as NSNumber:
            // CFBoolean type id check without CoreFoundation import
            // tricks: objCType "c" is how JSONSerialization tags bools.
            if String(cString: n.objCType) == "c" {
                self = .bool(n.boolValue)
            } else {
                self = .number(n.doubleValue)
            }
        case let s as String:
            self = .string(s)
        case let a as [Any]:
            self = .array(a.map { TapJSONValue(any: $0) })
        case let d as [String: Any]:
            self = .object(d.mapValues { TapJSONValue(any: $0) })
        default:
            self = .null
        }
    }

    /// Back to a JSONSerialization value.
    var anyValue: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let v): return v
        case .number(let v):
            if v == v.rounded(), abs(v) < 9_007_199_254_740_992 {
                return NSNumber(value: Int64(v))
            }
            return NSNumber(value: v)
        case .string(let v): return v
        case .array(let v): return v.map { $0.anyValue }
        case .object(let v): return v.mapValues { $0.anyValue }
        }
    }
}

// MARK: - Tolerant field decoding

/// Field-by-field tolerant reads for Taproom's own store file.
/// Every helper returns a sane default instead of throwing, the
/// same rule BrewStore's BruTolerantDecode follows.
enum TapDecode {
    // v1.0.6: each field is decoded ONCE as a TapJSONValue and
    // then read tolerantly from it. The old helpers tried String,
    // then Int64, then Double, then Bool — up to four throwing
    // decode attempts per field, ~25 fields per app, which made
    // loading a 300-app project visibly slow. Semantics are
    // unchanged (host-tested against the old rules).
    private static func value<Key: CodingKey>(
        _ c: KeyedDecodingContainer<Key>, _ key: Key) -> TapJSONValue? {
        (try? c.decodeIfPresent(TapJSONValue.self, forKey: key)) ?? nil
    }

    static func string<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) -> String? {
        switch value(c, key) {
        case .string(let v): return v
        case .number(let v):
            // Whole numbers read as integers ("5", not "5.0"),
            // matching the old Int64-first attempt order.
            if v == v.rounded(), abs(v) < 9.0e18 { return String(Int64(v)) }
            return String(v)
        case .bool(let v): return v ? "true" : "false"
        default: return nil
        }
    }

    static func int64<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) -> Int64? {
        switch value(c, key) {
        case .number(let v):
            guard v.isFinite, abs(v) < 9.0e18 else { return nil }
            return Int64(v)
        case .string(let s):
            if let v = Int64(s) { return v }
            if let d = Double(s), d.isFinite, abs(d) < 9.0e18 { return Int64(d) }
            return nil
        default: return nil
        }
    }

    static func double<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) -> Double? {
        switch value(c, key) {
        case .number(let v): return v
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    static func strings<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) -> [String] {
        switch value(c, key) {
        case .array(let items):
            return items.compactMap {
                if case .string(let s) = $0 { return s }; return nil
            }
        case .string(let v): return [v]
        case .number, .bool:
            // The old helper fell back to string(), so a lone
            // number/bool became a one-element list. Keep that.
            return string(c, key).map { [$0] } ?? []
        default: return []
        }
    }

    static func date<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) -> Date? {
        switch value(c, key) {
        case .string(let s): return TapDates.parse(s)
        case .number(let n): return Date(timeIntervalSince1970: n)
        default: return nil
        }
    }

    static func extra<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key)
        -> [String: TapJSONValue] {
        if case .object(let dict) = value(c, key) { return dict }
        return [:]
    }
}

/// ISO8601 dates, the form source.json `versionDate` uses.
enum TapDates {
    // v1.0.6: formatters are created once and reused. Creating an
    // ISO8601DateFormatter/DateFormatter per app per save/load
    // (300+ times for a huge source) was a measurable slice of
    // both. A lock keeps reuse safe from any thread.
    private static let lock = NSLock()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(secondsFromGMT: 0)
        return f
    }()
    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = TimeZone(secondsFromGMT: 0)
        return f
    }()
    private static let fallbacks: [DateFormatter] = [
        "yyyy-MM-dd", "yyyy-MM-dd HH:mm:ss", "yyyy/MM/dd",
    ].map { format in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = format
        return f
    }

    static func string(from date: Date) -> String {
        lock.lock(); defer { lock.unlock() }
        return iso.string(from: date)
    }

    static func parse(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let d = isoFractional.date(from: trimmed) { return d }
        if let d = iso.date(from: trimmed) { return d }
        for f in fallbacks {
            if let d = f.date(from: trimmed) { return d }
        }
        return nil
    }
}

// MARK: - Payment

/// How an authored app takes payment. Raw values for the paid
/// kinds are exactly BrewStore's `paymentType` strings.
enum TapPaymentKind: String, Codable, CaseIterable, Sendable {
    case free = "free"
    case url = "url"
    case inApp = "in-app"
    case patreon = "patreon"

    init?(rawValue: String) {
        switch rawValue.lowercased() {
        case "free", "": self = .free
        case "url": self = .url
        case "in-app": self = .inApp
        case "patreon": self = .patreon
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .free: return "Free"
        case .url: return "Paid — external checkout link"
        case .inApp: return "Paid — checkout inside BrewStore"
        case .patreon: return "Paid — Patreon pledge"
        }
    }
}

// MARK: - App

/// One app being authored. Mirrors the fields BrewStore's parser
/// reads from a source app entry.
struct TapApp: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var bundleID: String
    var developerName: String
    var subtitle: String
    var version: String
    var versionDate: Date?
    /// Per-version release notes (`versionDescription`).
    var versionDescription: String
    /// Long-form description (`description` + `localizedDescription`).
    var appDescription: String
    var downloadURL: String
    var iconURL: String
    /// Locally picked / extracted icon file under Documents/Taproom/Icons/.
    /// Takes precedence over iconURL in preview; on GitHub publish it
    /// is uploaded and iconURL is rewritten to the hosted copy.
    var iconFileName: String?
    var screenshots: [String]
    var category: String
    var sizeBytes: Int64?
    var minimumOSVersion: String
    // Payment
    var paymentKind: TapPaymentKind
    var price: Double?
    var currency: String
    var paymentURL: String
    var paymentVerificationURL: String
    var patreonURL: String
    var patreonTiers: [String]
    /// Older `versions` entries preserved from an imported source,
    /// written back after the generated latest entry on export.
    var olderVersions: [TapJSONValue]
    /// Unknown per-app keys preserved from an imported source.
    var extraFields: [String: TapJSONValue]

    init(id: String = UUID().uuidString, name: String = "", bundleID: String = "",
         developerName: String = "", subtitle: String = "", version: String = "",
         versionDate: Date? = nil, versionDescription: String = "",
         appDescription: String = "", downloadURL: String = "", iconURL: String = "",
         iconFileName: String? = nil, screenshots: [String] = [], category: String = "",
         sizeBytes: Int64? = nil, minimumOSVersion: String = "",
         paymentKind: TapPaymentKind = .free, price: Double? = nil,
         currency: String = "USD", paymentURL: String = "",
         paymentVerificationURL: String = "", patreonURL: String = "",
         patreonTiers: [String] = [], olderVersions: [TapJSONValue] = [],
         extraFields: [String: TapJSONValue] = [:]) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.developerName = developerName
        self.subtitle = subtitle
        self.version = version
        self.versionDate = versionDate
        self.versionDescription = versionDescription
        self.appDescription = appDescription
        self.downloadURL = downloadURL
        self.iconURL = iconURL
        self.iconFileName = iconFileName
        self.screenshots = screenshots
        self.category = category
        self.sizeBytes = sizeBytes
        self.minimumOSVersion = minimumOSVersion
        self.paymentKind = paymentKind
        self.price = price
        self.currency = currency
        self.paymentURL = paymentURL
        self.paymentVerificationURL = paymentVerificationURL
        self.patreonURL = patreonURL
        self.patreonTiers = patreonTiers
        self.olderVersions = olderVersions
        self.extraFields = extraFields
    }

    /// BrewStore's row identity for this app. Two apps in one source
    /// with the same identity make rows vanish in BrewStore — the
    /// exact bug validation exists to catch before publish.
    var rowIdentity: String { "\(bundleID)@\(version)" }

    var isPaid: Bool { paymentKind != .free || (price ?? 0) > 0 }

    /// The button BrewStore shows: "Get", the price, or "Pay".
    /// Mirrors BruApp.priceText (en_US_POSIX, no space, "/mo" for
    /// Patreon pledges).
    var priceText: String? {
        guard let price, price > 0 else { return nil }
        // v1.0.6: NumberFormatter creation per row per render was
        // ~30 ms across 300 rows on host. Formatters are cached
        // per currency (lock-guarded; NumberFormatter is not
        // documented thread-safe).
        let formatter = Self.currencyFormatter(
            code: currency.isEmpty ? "USD" : currency)
        TapApp.formatterLock.lock()
        let formatted = formatter.string(from: NSNumber(value: price))
        TapApp.formatterLock.unlock()
        guard var text = formatted else { return nil }
        text = text.replacingOccurrences(of: "\u{00A0}", with: "")
        text = text.replacingOccurrences(of: " ", with: "")
        if paymentKind == .patreon { text += "/mo" }
        return text
    }

    private static let formatterLock = NSLock()
    private static var formatterCache: [String: NumberFormatter] = [:]

    private static func currencyFormatter(code: String) -> NumberFormatter {
        formatterLock.lock(); defer { formatterLock.unlock() }
        if let cached = formatterCache[code] { return cached }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatterCache[code] = formatter
        return formatter
    }

    var buttonText: String {
        if !isPaid { return "Get" }
        return priceText ?? "Pay"
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, bundleID, developerName, subtitle, version, versionDate
        case versionDescription, appDescription, downloadURL, iconURL, iconFileName
        case screenshots, category, sizeBytes, minimumOSVersion
        case paymentKind, price, currency, paymentURL, paymentVerificationURL
        case patreonURL, patreonTiers, olderVersions, extraFields
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = TapDecode.string(c, .id) ?? UUID().uuidString
        name = TapDecode.string(c, .name) ?? ""
        bundleID = TapDecode.string(c, .bundleID) ?? ""
        developerName = TapDecode.string(c, .developerName) ?? ""
        subtitle = TapDecode.string(c, .subtitle) ?? ""
        version = TapDecode.string(c, .version) ?? ""
        versionDate = TapDecode.date(c, .versionDate)
        versionDescription = TapDecode.string(c, .versionDescription) ?? ""
        appDescription = TapDecode.string(c, .appDescription) ?? ""
        downloadURL = TapDecode.string(c, .downloadURL) ?? ""
        iconURL = TapDecode.string(c, .iconURL) ?? ""
        iconFileName = TapDecode.string(c, .iconFileName)
        screenshots = TapDecode.strings(c, .screenshots)
        category = TapDecode.string(c, .category) ?? ""
        sizeBytes = TapDecode.int64(c, .sizeBytes)
        minimumOSVersion = TapDecode.string(c, .minimumOSVersion) ?? ""
        paymentKind = TapDecode.string(c, .paymentKind)
            .flatMap { TapPaymentKind(rawValue: $0) } ?? .free
        price = TapDecode.double(c, .price)
        currency = TapDecode.string(c, .currency) ?? "USD"
        paymentURL = TapDecode.string(c, .paymentURL) ?? ""
        paymentVerificationURL = TapDecode.string(c, .paymentVerificationURL) ?? ""
        patreonURL = TapDecode.string(c, .patreonURL) ?? ""
        patreonTiers = TapDecode.strings(c, .patreonTiers)
        olderVersions = (try? c.decodeIfPresent([TapJSONValue].self,
                                                 forKey: .olderVersions)) ?? []
        extraFields = TapDecode.extra(c, .extraFields)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(bundleID, forKey: .bundleID)
        try c.encode(developerName, forKey: .developerName)
        try c.encode(subtitle, forKey: .subtitle)
        try c.encode(version, forKey: .version)
        try c.encodeIfPresent(versionDate.map { TapDates.string(from: $0) },
                              forKey: .versionDate)
        try c.encode(versionDescription, forKey: .versionDescription)
        try c.encode(appDescription, forKey: .appDescription)
        try c.encode(downloadURL, forKey: .downloadURL)
        try c.encode(iconURL, forKey: .iconURL)
        try c.encodeIfPresent(iconFileName, forKey: .iconFileName)
        try c.encode(screenshots, forKey: .screenshots)
        try c.encode(category, forKey: .category)
        try c.encodeIfPresent(sizeBytes, forKey: .sizeBytes)
        try c.encode(minimumOSVersion, forKey: .minimumOSVersion)
        try c.encode(paymentKind.rawValue, forKey: .paymentKind)
        try c.encodeIfPresent(price, forKey: .price)
        try c.encode(currency, forKey: .currency)
        try c.encode(paymentURL, forKey: .paymentURL)
        try c.encode(paymentVerificationURL, forKey: .paymentVerificationURL)
        try c.encode(patreonURL, forKey: .patreonURL)
        try c.encode(patreonTiers, forKey: .patreonTiers)
        try c.encode(olderVersions, forKey: .olderVersions)
        try c.encode(extraFields, forKey: .extraFields)
    }
}

// MARK: - Tweak

/// One tweak being authored. BrewStore native sources carry tweaks;
/// AltStore-family readers ignore them.
struct TapTweak: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var bundleID: String
    var version: String
    var downloadURL: String
    var tweakDescription: String
    /// dylib / deb / appex / framework / bundle / zip (BrewStore's set).
    var type: String
    var category: String
    var sizeBytes: Int64?
    var iconURL: String
    var iconFileName: String?
    var extraFields: [String: TapJSONValue]

    static let knownTypes = ["dylib", "deb", "appex", "framework", "bundle", "zip"]

    init(id: String = UUID().uuidString, name: String = "", bundleID: String = "",
         version: String = "", downloadURL: String = "", tweakDescription: String = "",
         type: String = "", category: String = "", sizeBytes: Int64? = nil,
         iconURL: String = "", iconFileName: String? = nil,
         extraFields: [String: TapJSONValue] = [:]) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.version = version
        self.downloadURL = downloadURL
        self.tweakDescription = tweakDescription
        self.type = type
        self.category = category
        self.sizeBytes = sizeBytes
        self.iconURL = iconURL
        self.iconFileName = iconFileName
        self.extraFields = extraFields
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, bundleID, version, downloadURL, tweakDescription
        case type, category, sizeBytes, iconURL, iconFileName, extraFields
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = TapDecode.string(c, .id) ?? UUID().uuidString
        name = TapDecode.string(c, .name) ?? ""
        bundleID = TapDecode.string(c, .bundleID) ?? ""
        version = TapDecode.string(c, .version) ?? ""
        downloadURL = TapDecode.string(c, .downloadURL) ?? ""
        tweakDescription = TapDecode.string(c, .tweakDescription) ?? ""
        type = TapDecode.string(c, .type) ?? ""
        category = TapDecode.string(c, .category) ?? ""
        sizeBytes = TapDecode.int64(c, .sizeBytes)
        iconURL = TapDecode.string(c, .iconURL) ?? ""
        iconFileName = TapDecode.string(c, .iconFileName)
        extraFields = TapDecode.extra(c, .extraFields)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(bundleID, forKey: .bundleID)
        try c.encode(version, forKey: .version)
        try c.encode(downloadURL, forKey: .downloadURL)
        try c.encode(tweakDescription, forKey: .tweakDescription)
        try c.encode(type, forKey: .type)
        try c.encode(category, forKey: .category)
        try c.encodeIfPresent(sizeBytes, forKey: .sizeBytes)
        try c.encode(iconURL, forKey: .iconURL)
        try c.encodeIfPresent(iconFileName, forKey: .iconFileName)
        try c.encode(extraFields, forKey: .extraFields)
    }
}

// MARK: - Project

/// One source being authored.
struct TapProject: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var subtitle: String
    var projectDescription: String
    var iconURL: String
    var iconFileName: String?
    var identifier: String
    var websiteURL: String
    /// Hex like "#FF9500" (AltStore `tintColor`); empty = default.
    var tintColorHex: String
    var apps: [TapApp]
    var tweaks: [TapTweak]
    /// Where this source is live, once published or imported.
    var publishedURL: String
    var gitHubOwner: String
    var gitHubRepo: String
    /// Unknown root keys preserved from an imported source.
    var extraRootFields: [String: TapJSONValue]
    var createdAt: Date
    var modifiedAt: Date

    init(id: String = UUID().uuidString, title: String = "", subtitle: String = "",
         projectDescription: String = "", iconURL: String = "",
         iconFileName: String? = nil, identifier: String = "",
         websiteURL: String = "", tintColorHex: String = "",
         apps: [TapApp] = [], tweaks: [TapTweak] = [],
         publishedURL: String = "", gitHubOwner: String = "", gitHubRepo: String = "",
         extraRootFields: [String: TapJSONValue] = [:],
         createdAt: Date = Date(), modifiedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.projectDescription = projectDescription
        self.iconURL = iconURL
        self.iconFileName = iconFileName
        self.identifier = identifier
        self.websiteURL = websiteURL
        self.tintColorHex = tintColorHex
        self.apps = apps
        self.tweaks = tweaks
        self.publishedURL = publishedURL
        self.gitHubOwner = gitHubOwner
        self.gitHubRepo = gitHubRepo
        self.extraRootFields = extraRootFields
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }

    /// A reverse-domain identifier suggested from the title, e.g.
    /// "My Cool Repo" -> "com.taproom.my-cool-repo". The author can
    /// edit it; Taproom never silently rewrites a typed identifier.
    static func suggestedIdentifier(forTitle title: String) -> String {
        let slug = title.lowercased()
            .map { ch -> Character in
                (ch.isLetter || ch.isNumber) ? ch : "-"
            }
            .reduce(into: "") { acc, ch in
                if ch == "-", acc.last == "-" || acc.isEmpty { return }
                acc.append(ch)
            }
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "com.taproom.\(slug.isEmpty ? "source" : slug)"
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, projectDescription, iconURL, iconFileName
        case identifier, websiteURL, tintColorHex, apps, tweaks
        case publishedURL, gitHubOwner, gitHubRepo, extraRootFields
        case createdAt, modifiedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = TapDecode.string(c, .id) ?? UUID().uuidString
        title = TapDecode.string(c, .title) ?? ""
        subtitle = TapDecode.string(c, .subtitle) ?? ""
        projectDescription = TapDecode.string(c, .projectDescription) ?? ""
        iconURL = TapDecode.string(c, .iconURL) ?? ""
        iconFileName = TapDecode.string(c, .iconFileName)
        identifier = TapDecode.string(c, .identifier) ?? ""
        websiteURL = TapDecode.string(c, .websiteURL) ?? ""
        tintColorHex = TapDecode.string(c, .tintColorHex) ?? ""
        // Per-element tolerance: one damaged app must not fail the
        // whole project. Elements that are not objects at all are
        // skipped here — TapStore's record-level preservation is
        // the backstop for records damaged beyond this.
        apps = Self.decodeApps(c)
        tweaks = Self.decodeTweaks(c)
        publishedURL = TapDecode.string(c, .publishedURL) ?? ""
        gitHubOwner = TapDecode.string(c, .gitHubOwner) ?? ""
        gitHubRepo = TapDecode.string(c, .gitHubRepo) ?? ""
        extraRootFields = TapDecode.extra(c, .extraRootFields)
        createdAt = TapDecode.date(c, .createdAt) ?? Date()
        modifiedAt = TapDecode.date(c, .modifiedAt) ?? createdAt
    }

    private static func decodeApps(_ c: KeyedDecodingContainer<CodingKeys>) -> [TapApp] {
        guard var nested = try? c.nestedUnkeyedContainer(forKey: .apps) else { return [] }
        var out: [TapApp] = []
        while !nested.isAtEnd {
            if let app = try? nested.decode(TapApp.self) {
                out.append(app)
            } else {
                // Skip the bad element so decoding can continue.
                _ = try? nested.decode(TapJSONValue.self)
            }
        }
        return out
    }

    private static func decodeTweaks(_ c: KeyedDecodingContainer<CodingKeys>) -> [TapTweak] {
        guard var nested = try? c.nestedUnkeyedContainer(forKey: .tweaks) else { return [] }
        var out: [TapTweak] = []
        while !nested.isAtEnd {
            if let tweak = try? nested.decode(TapTweak.self) {
                out.append(tweak)
            } else {
                _ = try? nested.decode(TapJSONValue.self)
            }
        }
        return out
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(subtitle, forKey: .subtitle)
        try c.encode(projectDescription, forKey: .projectDescription)
        try c.encode(iconURL, forKey: .iconURL)
        try c.encodeIfPresent(iconFileName, forKey: .iconFileName)
        try c.encode(identifier, forKey: .identifier)
        try c.encode(websiteURL, forKey: .websiteURL)
        try c.encode(tintColorHex, forKey: .tintColorHex)
        try c.encode(apps, forKey: .apps)
        try c.encode(tweaks, forKey: .tweaks)
        try c.encode(publishedURL, forKey: .publishedURL)
        try c.encode(gitHubOwner, forKey: .gitHubOwner)
        try c.encode(gitHubRepo, forKey: .gitHubRepo)
        try c.encode(extraRootFields, forKey: .extraRootFields)
        try c.encode(TapDates.string(from: createdAt), forKey: .createdAt)
        try c.encode(TapDates.string(from: modifiedAt), forKey: .modifiedAt)
    }
}
