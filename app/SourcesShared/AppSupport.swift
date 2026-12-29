import Foundation

/// User-visible app identity and the on-disk support folder. Existing installs keep
/// their data: the first launch after the rename moves `StremioX` to `iStremio`.
enum AppSupport {
    static let folderName = "iStremio"
    static let legacyFolderName = "StremioX"

    static var displayName: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? folderName
    }

    static func folder(in directory: FileManager.SearchPathDirectory = .applicationSupportDirectory) -> URL {
        let root = FileManager.default.urls(for: directory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let current = root.appendingPathComponent(folderName, isDirectory: true)
        let legacy = root.appendingPathComponent(legacyFolderName, isDirectory: true)
        let files = FileManager.default
        if !files.fileExists(atPath: current.path), files.fileExists(atPath: legacy.path) {
            try? files.moveItem(at: legacy, to: current)
        }
        return current
    }
}
