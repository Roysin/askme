import Foundation

/// Shared message store — survives ContentView lifecycle changes
final class MessageStore: ObservableObject, @unchecked Sendable {
    @Published var messages: [Message] = []
    static let shared = MessageStore()
    nonisolated(unsafe) static var usePlainText = false
}
