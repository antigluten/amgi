#if os(watchOS)
import Darwin
import Foundation
@preconcurrency import WatchConnectivity

private final class WatchProxyReplyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var reply: [String: Any]?
    private var errorMessage: String?

    func setReply(_ reply: [String: Any]) {
        lock.lock()
        self.reply = reply
        lock.unlock()
    }

    func setError(_ error: any Error) {
        let ns = error as NSError
        lock.lock()
        errorMessage = "WatchConnectivity error (\(ns.domain) \(ns.code)): \(ns.localizedDescription)"
        lock.unlock()
    }

    func snapshot() -> ([String: Any]?, String?) {
        lock.lock()
        defer { lock.unlock() }
        return (reply, errorMessage)
    }
}

private final class WatchProxySessionBox: @unchecked Sendable {
    let session: WCSession
    init(_ session: WCSession) {
        self.session = session
    }
}

private final class WatchProxyMessageBox: @unchecked Sendable {
    let message: [String: Any]
    init(_ message: [String: Any]) {
        self.message = message
    }
}

final class WatchProxyClient: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchProxyClient()

    private let lock = NSLock()
    private var activationState: WCSessionActivationState = .notActivated
    private var activationError: String?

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
    ) {
        lock.lock()
        self.activationState = activationState
        activationError = error.map { error in
            let ns = error as NSError
            return "WatchConnectivity activation error (\(ns.domain) \(ns.code)): \(ns.localizedDescription)"
        }
        lock.unlock()
    }

    func post(
        url: String,
        headers: [String: String],
        body: Data,
        timeout: TimeInterval
    ) throws -> (status: Int, headers: [String: String], body: Data) {
        guard WCSession.isSupported() else {
            throw WatchProxyError.failure("WatchConnectivity is not supported on this device")
        }
        let session = WCSession.default
        try waitForReachability(session: session, timeout: timeout)

        let requestID = UUID().uuidString
        let timeoutMs = Int(max(1, min(timeout * 1000, Double(Int32.max))))
        let startMessage: [String: Any] = [
            "amgi": WatchProxyConstants.magic,
            "kind": "start",
            "id": requestID,
            "url": url,
            "method": "POST",
            "headers": headers,
            "bodyLength": body.count,
            "timeoutMs": timeoutMs,
        ]
        _ = try checkReply(try sendAndWait(session: session, message: startMessage, timeout: timeout))

        let chunkSize = WatchProxyConstants.chunkSize
        if !body.isEmpty {
            var seq = 0
            var offset = 0
            while offset < body.count {
                let end = min(offset + chunkSize, body.count)
                let chunk = body.subdata(in: offset ..< end)
                let chunkMessage: [String: Any] = [
                    "amgi": WatchProxyConstants.magic,
                    "kind": "chunk",
                    "id": requestID,
                    "seq": seq,
                    "data": chunk,
                ]
                _ = try checkReply(try sendAndWait(session: session, message: chunkMessage, timeout: timeout))
                offset = end
                seq += 1
            }
        }

        let finishMessage: [String: Any] = [
            "amgi": WatchProxyConstants.magic,
            "kind": "finish",
            "id": requestID,
        ]
        _ = try checkReply(try sendAndWait(session: session, message: finishMessage, timeout: timeout))

        let pollDeadline = Date().addingTimeInterval(max(timeout * 10, 120))
        var responseStatus = 0
        var responseHeaders: [String: String] = [:]
        var responseLength = 0
        while true {
            let remaining = pollDeadline.timeIntervalSinceNow
            guard remaining > 0 else {
                throw WatchProxyError.timeout("Timed out waiting for iPhone HTTP response")
            }
            let pollMessage: [String: Any] = [
                "amgi": WatchProxyConstants.magic,
                "kind": "poll",
                "id": requestID,
            ]
            let reply = try sendAndWait(
                session: session,
                message: pollMessage,
                timeout: min(max(remaining, 0.5), timeout)
            )
            let kind = reply["kind"] as? String ?? ""
            switch kind {
            case "pending":
                Thread.sleep(forTimeInterval: 0.05)
            case "error":
                throw WatchProxyError.failure(reply["message"] as? String ?? "iPhone HTTP request failed")
            case "response":
                responseStatus = reply["status"] as? Int ?? 0
                responseHeaders = watchProxyStringDictionary(reply["headers"]) ?? [:]
                responseLength = reply["bodyLength"] as? Int ?? 0
            default:
                throw WatchProxyError.failure("Unexpected WatchConnectivity reply: \(kind)")
            }
            if kind == "response" { break }
        }

        var responseBody = Data()
        responseBody.reserveCapacity(responseLength)
        var offset = 0
        while offset < responseLength {
            let length = min(chunkSize, responseLength - offset)
            let getMessage: [String: Any] = [
                "amgi": WatchProxyConstants.magic,
                "kind": "get_chunk",
                "id": requestID,
                "offset": offset,
                "length": length,
            ]
            let reply = try sendAndWait(session: session, message: getMessage, timeout: timeout)
            if let kind = reply["kind"] as? String, kind == "error" {
                throw WatchProxyError.failure(reply["message"] as? String ?? "Failed to fetch response chunk")
            }
            guard let data = reply["data"] as? Data else {
                throw WatchProxyError.failure("Response chunk missing data")
            }
            if data.isEmpty {
                throw WatchProxyError.failure("Response chunk unexpectedly empty")
            }
            responseBody.append(data)
            offset += data.count
        }

        let doneMessage: [String: Any] = [
            "amgi": WatchProxyConstants.magic,
            "kind": "done",
            "id": requestID,
        ]
        _ = try? sendAndWait(session: session, message: doneMessage, timeout: 2)
        return (responseStatus, responseHeaders, responseBody)
    }

    private func waitForReachability(session: WCSession, timeout: TimeInterval) throws {
        let deadline = Date().addingTimeInterval(min(max(timeout, 0.5), 5))
        while Date() < deadline {
            lock.lock()
            let state = activationState
            let error = activationError
            lock.unlock()
            if state == .activated && session.isReachable {
                return
            }
            if let error {
                throw WatchProxyError.failure(error)
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        lock.lock()
        let state = activationState
        let error = activationError
        lock.unlock()
        if let error {
            throw WatchProxyError.failure(error)
        }
        if state != .activated {
            throw WatchProxyError.failure("WatchConnectivity session is not activated (state \(state.rawValue))")
        }
        throw WatchProxyError.failure("iPhone is not reachable via WatchConnectivity")
    }

    private func checkReply(_ reply: [String: Any]) throws -> [String: Any] {
        if let kind = reply["kind"] as? String, kind == "error" {
            throw WatchProxyError.failure(reply["message"] as? String ?? "iPhone reported an error")
        }
        return reply
    }

    private func sendAndWait(
        session: WCSession,
        message: [String: Any],
        timeout: TimeInterval
    ) throws -> [String: Any] {
        let semaphore = DispatchSemaphore(value: 0)
        let box = WatchProxyReplyBox()
        let sessionBox = WatchProxySessionBox(session)
        let messageBox = WatchProxyMessageBox(message)
        DispatchQueue.main.async {
            sessionBox.session.sendMessage(
                messageBox.message,
                replyHandler: { reply in
                    box.setReply(reply)
                    semaphore.signal()
                },
                errorHandler: { error in
                    box.setError(error)
                    semaphore.signal()
                }
            )
        }
        let waitResult = semaphore.wait(timeout: .now() + max(timeout, 0.1))
        if waitResult == .timedOut {
            let kind = message["kind"] as? String ?? "message"
            throw WatchProxyError.timeout("WatchConnectivity \(kind) timed out")
        }
        let (reply, errorMessage) = box.snapshot()
        if let errorMessage {
            throw WatchProxyError.failure(errorMessage)
        }
        guard let reply else {
            throw WatchProxyError.failure("WatchConnectivity returned no reply")
        }
        return reply
    }
}

// MARK: - C ABI exported to Rust

private func makeCString(_ string: String) -> UnsafeMutablePointer<CChar>? {
    string.withCString { strdup($0) }
}

private func writeOutError(
    _ message: String,
    _ outError: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
) {
    outError?.pointee = makeCString(message)
}

/// Executes a POST through the paired iPhone over WatchConnectivity.
///
/// Returns 0 on success (HTTP status/headers/body in out parameters), 1 on a
/// WatchConnectivity or phone-side error, and 2 on timeout.
@_cdecl("amgi_wcs_http_post")
public func amgiWcsHttpPost(
    _ urlPtr: UnsafePointer<CChar>?,
    _ headersJsonPtr: UnsafePointer<CChar>?,
    _ bodyPtr: UnsafePointer<UInt8>?,
    _ bodyLen: Int,
    _ timeoutMs: UInt64,
    _ outStatus: UnsafeMutablePointer<Int32>?,
    _ outHeadersJson: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,
    _ outBody: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
    _ outBodyLen: UnsafeMutablePointer<Int>?,
    _ outError: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
) -> Int32 {
    guard let urlPtr, let headersJsonPtr else {
        writeOutError("amgi_wcs_http_post: nil url or headers", outError)
        return 1
    }
    if bodyLen > 0, bodyPtr == nil {
        writeOutError("amgi_wcs_http_post: nil body", outError)
        return 1
    }
    let url = String(cString: urlPtr)
    let headersJSON = String(cString: headersJsonPtr)
    guard let headersData = headersJSON.data(using: .utf8),
          let headers = try? JSONDecoder().decode([String: String].self, from: headersData)
    else {
        writeOutError("amgi_wcs_http_post: invalid headers JSON", outError)
        return 1
    }
    let bodyData: Data
    if bodyLen > 0, let bodyPtr {
        bodyData = Data(bytes: bodyPtr, count: bodyLen)
    } else {
        bodyData = Data()
    }
    let timeout = max(Double(timeoutMs) / 1000.0, 1.0)
    do {
        let result = try WatchProxyClient.shared.post(
            url: url,
            headers: headers,
            body: bodyData,
            timeout: timeout
        )
        outStatus?.pointee = Int32(result.status)
        outHeadersJson?.pointee = makeCString(encodeHeaders(result.headers))
        outBodyLen?.pointee = result.body.count
        if !result.body.isEmpty, let outBody {
            let raw = malloc(result.body.count)
            if let raw {
                result.body.copyBytes(
                    to: raw.assumingMemoryBound(to: UInt8.self),
                    count: result.body.count
                )
                outBody.pointee = raw.assumingMemoryBound(to: UInt8.self)
            } else {
                writeOutError("amgi_wcs_http_post: out of memory", outError)
                return 1
            }
        }
        return 0
    } catch {
        let message = (error as? WatchProxyError)?.errorDescription ?? error.localizedDescription
        writeOutError(message, outError)
        if let proxyError = error as? WatchProxyError, proxyError.isTimeout {
            return 2
        }
        return 1
    }
}

private func encodeHeaders(_ headers: [String: String]) -> String {
    guard let data = try? JSONEncoder().encode(headers),
          let string = String(data: data, encoding: .utf8)
    else { return "{}" }
    return string
}

@_cdecl("amgi_wcs_free")
public func amgiWcsFree(_ ptr: UnsafeMutableRawPointer?) {
    free(ptr)
}
#endif
