#if os(iOS)
import Foundation
@preconcurrency import WatchConnectivity

private final class WatchProxyPendingRequest {
    let id: String
    let url: String
    let headers: [String: String]
    let bodyLength: Int
    let timeout: TimeInterval
    var body = Data()
    var started = false
    var finished = false
    var status: Int?
    var responseHeaders: [String: String] = [:]
    var responseBody = Data()
    var errorMessage: String?

    init(id: String, url: String, headers: [String: String], bodyLength: Int, timeout: TimeInterval) {
        self.id = id
        self.url = url
        self.headers = headers
        self.bodyLength = bodyLength
        self.timeout = timeout
        body.reserveCapacity(bodyLength)
    }
}

final class WatchProxyServer: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchProxyServer()

    private let lock = NSLock()
    private var pending: [String: WatchProxyPendingRequest] = [:]

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {}

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard (message["amgi"] as? Int) == WatchProxyConstants.magic,
              let kind = message["kind"] as? String,
              let id = message["id"] as? String
        else {
            replyHandler(errorReply(message: "Invalid WatchConnectivity message"))
            return
        }

        switch kind {
        case "start":
            guard let url = message["url"] as? String,
                  let headers = watchProxyStringDictionary(message["headers"]),
                  let bodyLength = message["bodyLength"] as? Int,
                  let timeoutMs = message["timeoutMs"] as? Int
            else {
                replyHandler(errorReply(message: "Invalid start message"))
                return
            }
            let request = WatchProxyPendingRequest(
                id: id,
                url: url,
                headers: headers,
                bodyLength: bodyLength,
                timeout: max(Double(timeoutMs) / 1000.0, 1.0)
            )
            lock.lock()
            pending[id] = request
            lock.unlock()
            replyHandler(["amgi": WatchProxyConstants.magic, "kind": "start_ack", "id": id])

        case "chunk":
            guard let seq = message["seq"] as? Int, let data = message["data"] as? Data else {
                replyHandler(errorReply(message: "Invalid chunk message"))
                return
            }
            lock.lock()
            let request = pending[id]
            let accepted = request.map { $0.body.count + data.count <= $0.bodyLength } ?? false
            if accepted, let request {
                request.body.append(data)
            }
            lock.unlock()
            if accepted {
                replyHandler([
                    "amgi": WatchProxyConstants.magic, "kind": "chunk_ack", "id": id, "seq": seq,
                ])
            } else {
                replyHandler(errorReply(message: "Unexpected chunk for request \(id)"))
            }

        case "finish":
            lock.lock()
            let request = pending[id]
            var shouldStart = false
            if let request, !request.started, request.body.count == request.bodyLength {
                request.started = true
                shouldStart = true
            }
            let url = request?.url
            let headers = request?.headers
            let body = request?.body
            let timeout = request?.timeout
            lock.unlock()
            guard shouldStart, let url, let headers, let body, let timeout else {
                replyHandler(errorReply(message: "Invalid finish message"))
                return
            }
            replyHandler(["amgi": WatchProxyConstants.magic, "kind": "finish_ack", "id": id])
            startHTTPRequest(id: id, url: url, headers: headers, body: body, timeout: timeout)

        case "poll":
            lock.lock()
            let request = pending[id]
            var reply: [String: Any]
            var remove = false
            if let request {
                if let errorMessage = request.errorMessage {
                    reply = errorReply(message: errorMessage)
                    remove = true
                } else if request.finished, let status = request.status {
                    reply = [
                        "amgi": WatchProxyConstants.magic,
                        "kind": "response",
                        "id": id,
                        "status": status,
                        "headers": request.responseHeaders,
                        "bodyLength": request.responseBody.count,
                        "chunkSize": WatchProxyConstants.chunkSize,
                    ]
                } else {
                    reply = ["amgi": WatchProxyConstants.magic, "kind": "pending", "id": id]
                }
            } else {
                reply = errorReply(message: "Unknown request \(id)")
                remove = true
            }
            if remove {
                pending.removeValue(forKey: id)
            }
            lock.unlock()
            replyHandler(reply)

        case "get_chunk":
            guard let offset = message["offset"] as? Int, let length = message["length"] as? Int,
                  offset >= 0, length >= 0
            else {
                replyHandler(errorReply(message: "Invalid get_chunk message"))
                return
            }
            lock.lock()
            let request = pending[id]
            let reply: [String: Any]
            if let request, request.finished, request.status != nil {
                if offset <= request.responseBody.count {
                    let end = min(offset + length, request.responseBody.count)
                    let chunk = request.responseBody.subdata(in: offset ..< end)
                    reply = [
                        "amgi": WatchProxyConstants.magic,
                        "kind": "chunk_data",
                        "id": id,
                        "offset": offset,
                        "data": chunk,
                    ]
                } else {
                    reply = errorReply(message: "Chunk offset out of range")
                }
            } else {
                reply = errorReply(message: "Response not ready for request \(id)")
            }
            lock.unlock()
            replyHandler(reply)

        case "done":
            lock.lock()
            pending.removeValue(forKey: id)
            lock.unlock()
            replyHandler(["amgi": WatchProxyConstants.magic, "kind": "done_ack", "id": id])

        default:
            replyHandler(errorReply(message: "Unknown request kind \(kind)"))
        }
    }

    private func startHTTPRequest(
        id: String,
        url urlString: String,
        headers: [String: String],
        body: Data,
        timeout: TimeInterval
    ) {
        guard let url = URL(string: urlString) else {
            setError(id: id, message: "Invalid URL: \(urlString)")
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = max(timeout, 1)
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.httpBody = body
        let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                let ns = error as NSError
                self.setError(
                    id: id,
                    message: "iPhone URLSession error (\(ns.domain) \(ns.code)): \(ns.localizedDescription)"
                )
                return
            }
            guard let http = response as? HTTPURLResponse else {
                self.setError(id: id, message: "iPhone URLSession returned a non-HTTP response")
                return
            }
            var responseHeaders: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                let name = String(describing: key).lowercased()
                responseHeaders[name] = String(describing: value)
            }
            self.setResponse(id: id, status: http.statusCode, headers: responseHeaders, body: data ?? Data())
        }
        task.resume()
    }

    private func setResponse(
        id: String,
        status: Int,
        headers: [String: String],
        body: Data
    ) {
        lock.lock()
        if let request = pending[id] {
            request.status = status
            request.responseHeaders = headers
            request.responseBody = body
            request.finished = true
        }
        lock.unlock()
    }

    private func setError(id: String, message: String) {
        lock.lock()
        if let request = pending[id] {
            request.errorMessage = message
            request.finished = true
        }
        lock.unlock()
    }

    private func errorReply(message: String) -> [String: Any] {
        ["amgi": WatchProxyConstants.magic, "kind": "error", "message": message]
    }
}
#endif
