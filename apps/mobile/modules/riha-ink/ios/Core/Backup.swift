import CryptoKit
import Foundation
import ZIPFoundation

/// A backup file is one zip with the library as JSON plus every page, asset and element file, the
/// same on Android. Android can also save to Google Drive, as a list of files (a `Snapshot`) stored
/// next to it. This reads both. A port of Backup.kt; keep them alike.
enum Backup {
  /// Folder that a snapshot's files are in, each named after its hash.
  private static let files = "files"

  private struct Snapshot {
    struct Entry {
      /// Where it goes, such as `pages/<id>.ink`.
      let path: String
      let hash: String
    }

    let at: Double
    let library: String
    let entries: [Entry]

    /// Nil if this JSON is something else.
    init?(_ data: Data) {
      guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let at = json["at"] as? Double,
        let library = json["library"] as? [String: Any], let files = json["files"] as? [[String: Any]],
        let text = try? JSONSerialization.data(withJSONObject: library)
      else { return nil }
      let entries = files.compactMap { file -> Entry? in
        guard let path = file["path"] as? String, let hash = file["sha256"] as? String else { return nil }
        return Entry(path: path, hash: hash)
      }
      if entries.count != files.count { return nil }
      self.at = at
      self.library = String(decoding: text, as: UTF8.self)
      self.entries = entries
    }
  }

  private static var folders: [String: URL] {
    let store = PageStore.shared
    return ["pages": store.pagesDir, "assets": store.assetsDir, "elements": store.elementsDir]
  }

  /// Where a file from a backup goes, or nil if this app has no such place.
  private static func target(_ path: String) throws -> URL? {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 2, let folder = folders[parts[0]] else { return nil }
    return folder.appendingPathComponent(try PageStore.shared.safe(parts[1]))
  }

  static func write(to target: URL, library: String) throws {
    PageStore.shared.flush()
    try? FileManager.default.removeItem(at: target)
    let zip = try Archive(url: target, accessMode: .create, pathEncoding: nil)
    let json = Data(library.utf8)
    try zip.addEntry(with: "library.json", type: .file, uncompressedSize: Int64(json.count), compressionMethod: .deflate) { position, size in
      json.subdata(in: Int(position)..<Int(position) + size)
    }
    for (name, folder) in folders {
      for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension != "tmp" {
        try zip.addEntry(with: "\(name)/\(file.lastPathComponent)", fileURL: file, compressionMethod: .deflate)
      }
    }
  }

  /// Unpacks a backup next to what is already here and returns its library JSON, or nil if it is no
  /// backup. Also takes the zip that Google Drive makes when someone downloads the whole folder. It
  /// then uses the newest snapshot. `temp` is deleted after.
  static func read(_ source: URL, temp: URL) throws -> String? {
    let disk = FileManager.default
    try? disk.removeItem(at: temp)
    try disk.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? disk.removeItem(at: temp) }
    guard let zip = try? Archive(url: source, accessMode: .read, pathEncoding: nil) else { return nil }
    PageStore.shared.flush()
    var library: String?, newest: Snapshot?
    for entry in zip where entry.type == .file {
      let parts = entry.path.split(separator: "/").map(String.init)
      func content() throws -> Data {
        var data = Data()
        _ = try zip.extract(entry) { data.append($0) }
        return data
      }
      func extract(to target: URL) throws {
        // Next to the real files first, so a damaged backup cannot leave half a page.
        let unpacked = temp.appendingPathComponent(UUID().uuidString)
        _ = try zip.extract(entry, to: unpacked)
        try replace(target, with: unpacked)
      }
      if entry.path == "library.json" {
        library = String(decoding: try content(), as: UTF8.self)
      } else if parts.count > 1 && parts[parts.count - 2] == files {
        // Drive may add an extension to the name.
        let hash = try PageStore.shared.safe(parts[parts.count - 1]).prefix { $0 != "." }
        try extract(to: temp.appendingPathComponent(String(hash)))
      } else if entry.path.hasSuffix(".json") {
        if let snapshot = Snapshot(try content()), snapshot.at > newest?.at ?? 0 { newest = snapshot }
      } else if let target = try target(entry.path) { try extract(to: target) }
    }
    PageStore.shared.forgetAll()
    if let library { return library }
    guard let newest else { return nil }
    try place(newest, from: temp)
    return newest.library
  }

  /// Puts a snapshot's files where they belong, once all that are missing are there. Changes nothing if not.
  private static func place(_ snapshot: Snapshot, from folder: URL) throws {
    var moves: [(from: URL, to: URL)] = []
    for entry in snapshot.entries {
      guard let target = try target(entry.path), hash(target) != entry.hash else { continue }
      let source = folder.appendingPathComponent(try PageStore.shared.safe(entry.hash))
      guard hash(source) == entry.hash else { throw AssetError(message: "This backup is incomplete") }
      moves.append((source, target))
    }
    // Copied, as two entries may share one file.
    for move in moves { try Data(contentsOf: move.from, options: .mappedIfSafe).write(to: move.to, options: .atomic) }
    PageStore.shared.forgetAll()
  }

  private static func replace(_ target: URL, with file: URL) throws {
    if FileManager.default.fileExists(atPath: target.path) {
      _ = try FileManager.default.replaceItemAt(target, withItemAt: file)
    } else { try FileManager.default.moveItem(at: file, to: target) }
  }

  /// Nil if there is no such file.
  private static func hash(_ file: URL) -> String? {
    guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
