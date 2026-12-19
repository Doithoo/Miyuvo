import Foundation

// Positions distinguish repeated occurrences of the same recording in a queue.
struct PlaybackOrder: Codable {
  private(set) var priority: [Int] = []
  private var visited: Set<Int> = []
  private var history: [Int] = []
  private var forward: [Int] = []

  mutating func resetShuffle() {
    visited.removeAll()
    history.removeAll()
    forward.removeAll()
  }

  mutating func insertNext(after current: Int) -> Int {
    let position = (priority.last ?? current) + 1
    insert(at: position)
    priority.append(position)
    return position
  }
  mutating func insert(at position: Int) {
    remap { $0 >= position ? $0 + 1 : $0 }
  }

  mutating func remove(_ position: Int) {
    remap { $0 == position ? nil : ($0 > position ? $0 - 1 : $0) }
  }
  mutating func consume(_ position: Int) {
    priority.removeAll { $0 == position }
  }

  private mutating func remap(_ transform: (Int) -> Int?) {
    priority = priority.compactMap(transform)
    visited = Set(visited.compactMap(transform))
    history = history.compactMap(transform)
    forward = forward.compactMap(transform)
  }

  func valid(for count: Int) -> Bool {
    let range = 0..<count
    return priority.allSatisfy(range.contains) && visited.allSatisfy(range.contains)
      && history.allSatisfy(range.contains) && forward.allSatisfy(range.contains)
  }

  mutating func previous(from current: Int, count: Int, shuffle: Bool) -> Int {
    guard shuffle else { return (current + count - 1) % count }
    guard let last = history.popLast() else { return current }
    forward.append(current)
    return last
  }

  mutating func next(from current: Int, count: Int, shuffle: Bool, wrap: Bool) -> Int? {
    guard count > 0 else { return nil }
    if !shuffle {
      if !priority.isEmpty { return priority.removeFirst() }
      if current + 1 < count { return current + 1 }
      return wrap ? 0 : nil
    }
    visited.insert(current)
    let result: Int
    if !priority.isEmpty {
      result = priority.removeFirst()
    } else if let revisit = forward.popLast() {
      result = revisit
    } else {
      if visited.count == count {
        guard wrap else { return nil }
        visited.removeAll()
      }
      result =
        (0..<count).filter { $0 != current && !visited.contains($0) }.randomElement() ?? current
    }
    history.append(current)
    if history.count > count { history.removeFirst() }
    visited.insert(result)
    return result
  }
}

struct PlaybackSession: Codable {
  let songs: [Song]
  let index: Int
  let elapsed: Double
  let order: PlaybackOrder
  let shuffle: Bool
  var countedPlay: Bool? = nil

  var valid: Bool {
    (songs.isEmpty ? index == 0 : songs.indices.contains(index)) && order.valid(for: songs.count)
  }

  static func position(_ seconds: Double, for song: Song) -> Double {
    guard !song.live, seconds.isFinite, seconds > 0,
      song.duration <= 0 || seconds < song.duration
    else { return 0 }
    return seconds
  }
}
