import Foundation

enum WatchProxyConstants {
    static let magic = 1
    static let chunkSize = 32 * 1024
}

func watchProxyStringDictionary(_ value: Any?) -> [String: String]? {
    if let dictionary = value as? [String: String] {
        return dictionary
    }
    guard let dictionary = value as? [String: Any] else { return nil }
    var result: [String: String] = [:]
    for (key, entry) in dictionary {
        guard let key = key as? String, let entry = entry as? String else { return nil }
        result[key] = entry
    }
    return result
}

enum WatchProxyError: Error, LocalizedError {
    case timeout(String)
    case failure(String)

    var errorDescription: String? {
        switch self {
        case .timeout(let message), .failure(let message):
            message
        }
    }

    var isTimeout: Bool {
        if case .timeout = self { return true }
        return false
    }
}

public enum WatchProxy {
    /// Activates the WatchConnectivity session on the watch or the iPhone.
    /// Call once at app launch, before any Rust sync work can run.
    public static func activate() {
        #if os(watchOS)
        WatchProxyClient.shared.activate()
        #elseif os(iOS)
        WatchProxyServer.shared.activate()
        #endif
    }
}
