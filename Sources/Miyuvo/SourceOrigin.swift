import CryptoKit
import Foundation

// Only Miyuvo assigns provenance. Imported manifests are decoded without this field.
enum SourceOrigin: Codable, Equatable {
  case local(path: String, identity: Identity?)
  case list(path: String)
  case online(host: String, link: String?)

  struct Identity: Codable, Equatable {
    let volume: UInt64
    let number: UInt64
    let created: Date

    init?(_ url: URL) {
      guard url.isFileURL, url.pathExtension.lowercased() == "js",
        let values = try? FileManager.default.attributesOfItem(atPath: url.path),
        values[.type] as? FileAttributeType == .typeRegular,
        let volume = values[.systemNumber] as? NSNumber,
        let number = values[.systemFileNumber] as? NSNumber,
        let created = values[.creationDate] as? Date
      else { return nil }
      self.volume = volume.uint64Value
      self.number = number.uint64Value
      self.created = created
    }
  }

  var file: URL? {
    switch self {
    case .local(let path, _), .list(let path): return URL(fileURLWithPath: path)
    case .online: return nil
    }
  }
}

extension Script {
  static func duplicateIDs(in sources: [Script]) -> Set<String> {
    var seen = [SHA256.Digest: String]()
    var duplicates = Set<String>()
    for source in sources {
      guard let key = source.contentKey else { continue }
      if let previous = seen.updateValue(source.id, forKey: key) {
        duplicates.insert(previous)
        duplicates.insert(source.id)
      }
    }
    return duplicates
  }

  func removalNote(in sources: [Script]) -> String {
    if let url = trashCandidate(in: sources) {
      return "选择「仅移除音源」会保留下方的原文件。\n\n\(url.path)"
    }
    switch origin {
    case .local: return "无法确认原文件独立且未变更，只移除导入的副本。"
    case .list: return "不会修改原始列表或其中的其他音源。"
    default: return isOnline ? "在线导入没有单独的脚本文件，保存的链接也会移除。" : "旧版未记录来源，不会删除外部文件。"
    }
  }

  var isOnline: Bool {
    if case .online = origin { return true }
    return origin == nil && id.hasPrefix("link-")
  }

  var savedLink: String? {
    guard case .online(_, let link?) = origin, (try? SourceDownload.link(link)) != nil else {
      return nil
    }
    return link
  }

  var originLabel: String {
    switch origin {
    case .local: return "本地脚本"
    case .list(let path): return path == LX.sourceFile.path ? "LX 迁移" : "本地音源列表"
    case .online: return "在线链接"
    case nil: return isOnline ? "在线链接" : "未记录来源"
    }
  }

  // Compare script bytes after unpacking and normalizing text transport differences.
  var contentKey: SHA256.Digest? {
    guard var text = try? decoded() else { return nil }
    if text.first == "\u{feff}" { text.removeFirst() }
    text = text.replacingOccurrences(of: "\r\n", with: "\n")
      .trimmingCharacters(in: .newlines)
    return SHA256.hash(data: Data(text.utf8))
  }

  func trashCandidate(in sources: [Script]) -> URL? {
    guard case .local(let path, let identity?) = origin,
      let file = origin?.file, path == file.path, SourceOrigin.Identity(file) == identity,
      !sources.contains(where: { other in
        guard other.id != id else { return false }
        if case .local(_, let otherID?) = other.origin, otherID == identity { return true }
        return other.origin?.file == file
      }),
      let data = try? Data(contentsOf: file), data.elementsEqual(script.utf8)
    else { return nil }
    return file
  }
}

struct SourceMerge {
  var result: [Script]
  var badges = [String: String]()
  var added = 0
  var updated = 0
  var skipped = 0
  var message: String {
    var parts = [String]()
    if added > 0 { parts.append("新增 \(added) 个") }
    if updated > 0 { parts.append("更新 \(updated) 个") }
    if skipped > 0 { parts.append("跳过 \(skipped) 个重复音源") }
    return parts.joined(separator: "，") + "。"
  }

  init(existing: [Script], incoming: [Script]) throws {
    guard !incoming.isEmpty, Set(incoming.map(\.id)).count == incoming.count,
      incoming.allSatisfy({ !$0.id.isEmpty })
    else { throw Problem("音源列表为空或标识重复。") }
    result = existing
    var keys = existing.map(\.contentKey)
    for var item in incoming {
      guard let key = item.contentKey else { throw Problem("音源解压失败。请检查文件后再导入。") }
      // A local JS file gets a fresh ID on read. Reuse its entry on subsequent imports.
      if case .local(let path, _) = item.origin,
        let index = result.indices.first(where: { i in
          if case .local(let oldPath, _) = result[i].origin { return path == oldPath }
          return result[i].origin == nil && UUID(uuidString: result[i].id) != nil
            && result[i].name == item.name && result[i].script.utf8.elementsEqual(item.script.utf8)
        })
      {
        item.id = result[index].id
      }
      let index = result.firstIndex { $0.id == item.id }
      if let index, keys[index] == key {
        badges[item.id] = "内容相同"
        // Keep the enabled script exactly as it was. Reimport can restore missing provenance.
        if let origin = item.origin, result[index].origin != origin {
          result[index].origin = origin
          updated += 1
        } else {
          skipped += 1
        }
      } else if keys.contains(key) {
        badges[item.id] = "重复 · 跳过"
        skipped += 1
      } else if let index {
        badges[item.id] = "将更新"
        result[index] = item
        keys[index] = key
        updated += 1
      } else {
        result.append(item)
        keys.append(key)
        added += 1
      }
    }
  }
}

extension Library {
  func duplicateLabels(for source: Script) -> [String] {
    guard let key = source.contentKey else { return [] }
    return scripts.filter { $0.id != source.id && $0.contentKey == key }.map(sourceLabel)
  }

  func removeAndTrash(
    _ source: Script,
    trash: (URL) throws -> Void = {
      try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }
  ) throws {
    guard let file = source.trashCandidate(in: scripts) else {
      throw Problem("原文件已更改、不可用或被共用。请重新检查，或选择仅移除音源。")
    }
    // Commit the library first. A failed write must never touch the original.
    try removeSource(source)
    do {
      guard source.trashCandidate(in: scripts) == file else { throw Problem("文件已更改。") }
      try trash(file)
    } catch {
      throw Problem("已从 Miyuvo 移除音源，但原文件未能移入废纸篓。请在访达中检查。\n\(file.path)")
    }
  }

  func confirmOrigin(for source: Script, file: URL) throws {
    guard source.origin == nil, !source.isOnline, let key = source.contentKey,
      let match = try LX.sources(at: file).first(where: { entry in
        if case .local = entry.origin { return entry.script.utf8.elementsEqual(source.script.utf8) }
        return source.id == entry.id && key == entry.contentKey
      }), let index = scripts.firstIndex(of: source)
    else { throw Problem("未找到与这个音源一致的原文件，未作更改。") }
    var updated = scripts
    updated[index].origin = match.origin
    try changeScripts(updated)
  }
}
