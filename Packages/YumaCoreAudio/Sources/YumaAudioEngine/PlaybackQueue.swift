import Foundation
import YumaCore

public enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off
    case all
    case one

    public var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// Pure, unit-testable playback queue supporting Play Next, shuffle, repeat, and N+1 peeking.
public struct PlaybackQueue: Equatable, Sendable {
    public private(set) var items: [TrackSummary] = []
    public private(set) var currentIndex: Int = 0
    public private(set) var shuffleEnabled: Bool = false
    public var repeatMode: RepeatMode = .off

    private var originalOrder: [TrackSummary] = []

    public init(items: [TrackSummary] = [], startIndex: Int = 0) {
        self.items = items
        self.originalOrder = items
        self.currentIndex = items.isEmpty ? 0 : max(0, min(items.count - 1, startIndex))
    }

    public var currentTrack: TrackSummary? {
        guard items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    public var isEmpty: Bool { items.isEmpty }

    public mutating func setQueue(_ newItems: [TrackSummary], startIndex: Int = 0) {
        originalOrder = newItems
        items = newItems
        currentIndex = newItems.isEmpty ? 0 : max(0, min(newItems.count - 1, startIndex))
        shuffleEnabled = false
    }

    public mutating func append(_ track: TrackSummary) {
        items.append(track)
        originalOrder.append(track)
    }

    public mutating func playNext(_ track: TrackSummary) {
        guard !items.isEmpty else {
            setQueue([track], startIndex: 0)
            return
        }
        let insertIndex = min(currentIndex + 1, items.count)
        items.insert(track, at: insertIndex)
        originalOrder.append(track)
    }

    public mutating func remove(at index: Int) {
        guard items.indices.contains(index) else { return }
        let removed = items.remove(at: index)
        if let origIdx = originalOrder.firstIndex(where: { $0.id == removed.id }) {
            originalOrder.remove(at: origIdx)
        }
        if items.isEmpty {
            currentIndex = 0
        } else if index < currentIndex {
            currentIndex -= 1
        } else if currentIndex >= items.count {
            currentIndex = items.count - 1
        }
    }

    public mutating func move(from sourceIndex: Int, to destinationIndex: Int) {
        guard items.indices.contains(sourceIndex),
              items.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return
        }
        let moving = items.remove(at: sourceIndex)
        items.insert(moving, at: destinationIndex)
        if currentIndex == sourceIndex {
            currentIndex = destinationIndex
        } else if sourceIndex < currentIndex && destinationIndex >= currentIndex {
            currentIndex -= 1
        } else if sourceIndex > currentIndex && destinationIndex <= currentIndex {
            currentIndex += 1
        }
    }

    public mutating func setShuffle(_ enabled: Bool) {
        guard enabled != shuffleEnabled else { return }
        shuffleEnabled = enabled
        guard let active = currentTrack else { return }

        if enabled {
            var remaining = items.enumerated().filter { $0.offset != currentIndex }.map(\.element)
            remaining.shuffle()
            items = [active] + remaining
            currentIndex = 0
        } else {
            items = originalOrder
            currentIndex = items.firstIndex(where: { $0.id == active.id }) ?? 0
        }
    }

    public func nextIndex() -> Int? {
        guard !items.isEmpty else { return nil }
        if repeatMode == .one { return currentIndex }
        if currentIndex + 1 < items.count { return currentIndex + 1 }
        return repeatMode == .all ? 0 : nil
    }

    public func previousIndex() -> Int? {
        guard !items.isEmpty else { return nil }
        if repeatMode == .one { return currentIndex }
        if currentIndex - 1 >= 0 { return currentIndex - 1 }
        return repeatMode == .all ? items.count - 1 : nil
    }

    public func peekNextTrack() -> TrackSummary? {
        guard repeatMode != .one, let next = nextIndex(), items.indices.contains(next) else {
            return nil
        }
        return items[next]
    }

    @discardableResult
    public mutating func advanceToNext() -> TrackSummary? {
        guard let next = nextIndex() else { return nil }
        currentIndex = next
        return items[next]
    }

    @discardableResult
    public mutating func advanceToPrevious() -> TrackSummary? {
        guard let prev = previousIndex() else { return nil }
        currentIndex = prev
        return items[prev]
    }

    @discardableResult
    public mutating func jump(to index: Int) -> TrackSummary? {
        guard items.indices.contains(index) else { return nil }
        currentIndex = index
        return items[index]
    }

    public mutating func clear() {
        items.removeAll()
        originalOrder.removeAll()
        currentIndex = 0
    }
}
