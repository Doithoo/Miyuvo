import Foundation

// Positions distinguish repeated occurrences of the same recording in a queue.
struct PlaybackOrder: Codable {
  private(set) var priority: [Int] = []
  private var randomState: UInt64? = UInt64.random(in: 1...UInt64.max)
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
  mutating func schedule(_ new: [Int], before target: Int, in slots: [Int], at index: Int) {
    if let i = priority.firstIndex(of: target) {
      priority.insert(contentsOf: new, at: i)
    } else {
      let prefix = Array(slots.prefix(index))
      priority = prefix + new + slots.dropFirst(index) + priority.filter { !slots.contains($0) }
      forward.removeAll { slots.contains($0) }
    }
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
    guard count > 1 else { return current }
    let last = history.popLast() ?? (current + count - 1) % count
    forward.append(current)
    if forward.count > count { forward.removeFirst() }
    return last
  }

  private mutating func draw(excluding current: Int, count: Int) -> Int {
    // Preview and playback use the same deterministic draws. Avoid allocating a
    // full candidate array for every row of a large shuffled queue.
    func pick(_ limit: Int) -> Int {
      let seed = (randomState ?? 42) &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      randomState = seed
      return Int((seed >> 16) % UInt64(limit))
    }
    let remaining = count - visited.count - (visited.contains(current) ? 0 : 1)
    guard remaining > 0 else { return current }
    for _ in 0..<12 {
      let candidate = pick(count)
      if candidate != current && !visited.contains(candidate) { return candidate }
    }
    // Near the end of a cycle, select by rank instead of retrying indefinitely.
    var rank = pick(remaining)
    for i in 0..<count where i != current && !visited.contains(i) {
      if rank == 0 { return i }
      rank -= 1
    }
    return current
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
      result = draw(excluding: current, count: count)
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
  var downloadsOnly: Set<String>? = nil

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
