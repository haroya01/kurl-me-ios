import Foundation
import os

@propertyWrapper
struct LossyArray<Element: Decodable>: Decodable {
    var wrappedValue: [Element]

    init(wrappedValue: [Element]) {
        self.wrappedValue = wrappedValue
    }

    private struct Slot: Decodable {
        let value: Element?

        init(from decoder: Decoder) throws {
            do {
                value = try Element(from: decoder)
            } catch {
                value = nil
                LossyArrayLog.skipped(Element.self, error)
            }
        }
    }

    init(from decoder: Decoder) throws {
        wrappedValue = try decoder.singleValueContainer().decode([Slot].self).compactMap(\.value)
    }
}

extension LossyArray: Equatable where Element: Equatable {}
extension LossyArray: Hashable where Element: Hashable {}
extension LossyArray: Sendable where Element: Sendable {}

private enum LossyArrayLog {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "kurl", category: "decoding")

    static func skipped(_ type: Any.Type, _ error: Error) {
        logger.error("skipped \(String(describing: type), privacy: .public): \(String(describing: error), privacy: .public)")
    }
}
