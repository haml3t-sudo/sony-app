import Foundation

extension Notification.Name {
    static let photosChanged = Notification.Name("photosChanged")
    static let newCameraPhoto = Notification.Name("newCameraPhoto")
    static let cameraCardClosed = Notification.Name("cameraCardClosed")
    static let cameraStatusChanged = Notification.Name("cameraStatusChanged")
}

enum PhotoBox: String { case camera = "Kamera", received = "Gelen" }

struct PhotoItem: Equatable {
    let url: URL
    let box: PhotoBox
    let date: Date
    var name: String { return url.lastPathComponent }
    var id: String { return "\(box.rawValue)/\(name)" }
}

/// Files live in Documents/Kamera (camera, PTP/IP) and Documents/Gelen (other devices).
/// Documents is exposed in the Files app (UIFileSharingEnabled) so originals can be copied out.
final class PhotoStore {
    static let shared = PhotoStore()
    static let imageExt: Set<String> = ["jpg", "jpeg", "heic", "hif", "heif", "png"]

    let docs: URL
    let cameraDir: URL
    let receivedDir: URL
    private let defaults = UserDefaults.standard

    private init() {
        docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        cameraDir = docs.appendingPathComponent("Kamera", isDirectory: true)
        receivedDir = docs.appendingPathComponent("Gelen", isDirectory: true)
        for d in [cameraDir, receivedDir] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }

    func dir(_ box: PhotoBox) -> URL { return box == .camera ? cameraDir : receivedDir }

    func list(_ box: PhotoBox) -> [PhotoItem] {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: dir(box), includingPropertiesForKeys: [.contentModificationDateKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        return urls.filter { PhotoStore.imageExt.contains($0.pathExtension.lowercased()) }
            .map { u -> PhotoItem in
                let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date.distantPast
                return PhotoItem(url: u, box: box, date: d)
            }
            .sorted { $0.date > $1.date }
    }

    func all() -> [PhotoItem] { return (list(.camera) + list(.received)).sorted { $0.date > $1.date } }
    func favorites() -> [PhotoItem] { return all().filter { isFavorite($0) } }

    func uniqueURL(in box: PhotoBox, name: String) -> URL {
        let clean = PhotoStore.safeName(name)
        let base = dir(box)
        var u = base.appendingPathComponent(clean)
        let ext = u.pathExtension, stem = u.deletingPathExtension().lastPathComponent
        var i = 1
        while FileManager.default.fileExists(atPath: u.path) {
            u = base.appendingPathComponent("\(stem)_\(i)" + (ext.isEmpty ? "" : ".\(ext)")); i += 1
        }
        return u
    }

    static func safeName(_ s: String) -> String {
        let base = (s as NSString).lastPathComponent
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let cleaned = String(base.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        return cleaned.isEmpty ? "foto_\(Int(Date().timeIntervalSince1970)).jpg" : String(cleaned.prefix(120))
    }

    func delete(_ item: PhotoItem) {
        try? FileManager.default.removeItem(at: item.url)
        setFavorite(item, false)
        defaults.removeObject(forKey: "edit:" + item.id)
        NotificationCenter.default.post(name: .photosChanged, object: nil)
    }

    // favorites
    private var favSet: Set<String> {
        get { return Set(defaults.stringArray(forKey: "favorites") ?? []) }
        set { defaults.set(Array(newValue), forKey: "favorites") }
    }
    func isFavorite(_ item: PhotoItem) -> Bool { return favSet.contains(item.id) }
    func setFavorite(_ item: PhotoItem, _ on: Bool) {
        var s = favSet
        if on { s.insert(item.id) } else { s.remove(item.id) }
        favSet = s
    }

    // per-photo edits (falls back to last used settings)
    func edits(for item: PhotoItem) -> EditSettings {
        if let d = defaults.data(forKey: "edit:" + item.id), let e = try? JSONDecoder().decode(EditSettings.self, from: d) { return e }
        return item.box == .received ? EditSettings.received : lastEdits
    }
    func saveEdits(_ e: EditSettings, for item: PhotoItem) {
        if let d = try? JSONEncoder().encode(e) {
            defaults.set(d, forKey: "edit:" + item.id)
            defaults.set(d, forKey: "lastEdits")
        }
    }
    var lastEdits: EditSettings {
        if let d = defaults.data(forKey: "lastEdits"), let e = try? JSONDecoder().decode(EditSettings.self, from: d) { return e }
        return EditSettings()
    }
}

/// App-wide settings.
final class AppSettings {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    private init() {
        d.register(defaults: [
            "cameraEnabled": true,
            "watermark": "@kullanici", "exportLong": 3600, "jpegQuality": 0.92,
            "autoOpen": true,
        ])
    }

    var cameraEnabled: Bool { get { return d.bool(forKey: "cameraEnabled") } set { d.set(newValue, forKey: "cameraEnabled") } }
    /// Manual camera IP; empty = automatic (Wi-Fi Direct gateway)
    /// Camera Wi-Fi Direct SSID / password (from PC Remote Function → Wi-Fi Direct Info.)
    var cameraSSID: String { get { return d.string(forKey: "cameraSSID") ?? "" } set { d.set(newValue, forKey: "cameraSSID") } }
    var cameraPass: String { get { return d.string(forKey: "cameraPass") ?? "" } set { d.set(newValue, forKey: "cameraPass") } }
    var cameraHost: String { get { return d.string(forKey: "cameraHost") ?? "" } set { d.set(newValue, forKey: "cameraHost") } }
    var watermark: String { get { return d.string(forKey: "watermark") ?? "" } set { d.set(newValue, forKey: "watermark") } }
    /// 0 = full resolution
    var exportLong: Int { get { return d.integer(forKey: "exportLong") } set { d.set(newValue, forKey: "exportLong") } }
    var jpegQuality: Double { get { return d.double(forKey: "jpegQuality") } set { d.set(newValue, forKey: "jpegQuality") } }
    /// Used when EXIF has no lens (adapted / manual lenses)
    var lensFallback: String { get { return d.string(forKey: "lensFallback") ?? "" } set { d.set(newValue, forKey: "lensFallback") } }
    var autoOpen: Bool { get { return d.bool(forKey: "autoOpen") } set { d.set(newValue, forKey: "autoOpen") } }
}
