import Darwin
import Foundation

typealias HelperReply = @Sendable ([String: Any]) -> Void
typealias HelperRequestHandler = @Sendable (HelperRequest, @escaping HelperReply) -> Void

final class HelperConnection: @unchecked Sendable {
    private let descriptor: Int32
    private let writeLock = NSLock()
    private let stateLock = NSLock()
    private var closed = false

    init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    func send(_ fields: [String: Any]) {
        let frame = encodeHelperFrame(fields)
        writeLock.lock()
        defer { writeLock.unlock() }
        stateLock.lock()
        let isClosed = closed
        stateLock.unlock()
        guard !isClosed else { return }
        frame.withUnsafeBytes { rawBuffer in
            guard var cursor = rawBuffer.baseAddress else { return }
            var remaining = rawBuffer.count
            while remaining > 0 {
                let written = Darwin.send(descriptor, cursor, remaining, 0)
                if written <= 0 { return }
                remaining -= written
                cursor = cursor.advanced(by: written)
            }
        }
    }

    func close() {
        stateLock.lock()
        guard !closed else {
            stateLock.unlock()
            return
        }
        closed = true
        stateLock.unlock()
        Darwin.shutdown(descriptor, SHUT_RDWR)
        Darwin.close(descriptor)
    }
}

final class UnixSocketServer: @unchecked Sendable {
    private let socketPath: String
    private let handler: HelperRequestHandler
    private let acceptQueue = DispatchQueue(label: "ai.agentbridges.piwork-helper.accept")
    private let clientQueue = DispatchQueue(
        label: "ai.agentbridges.piwork-helper.clients",
        attributes: .concurrent
    )
    private let stateLock = NSLock()
    private var listener: Int32 = -1
    private var stopped = false

    init(socketPath: String, handler: @escaping HelperRequestHandler) {
        self.socketPath = socketPath
        self.handler = handler
    }

    func start() throws {
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
            throw HelperProtocolError.invalidRequest("Native helper socket path is too long.")
        }
        unlink(socketPath)

        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.EIO) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { destination in
            destination.initializeMemory(as: UInt8.self, repeating: 0)
            _ = pathBytes.withUnsafeBytes { source in
                destination.copyBytes(from: source)
            }
        }
        let addressLength = socklen_t(
            MemoryLayout<sa_family_t>.size + pathBytes.count + 1
        )
        let bindResult = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, addressLength)
            }
        }
        guard bindResult == 0 else {
            Darwin.close(descriptor)
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard chmod(socketPath, 0o600) == 0, Darwin.listen(descriptor, 16) == 0 else {
            Darwin.close(descriptor)
            unlink(socketPath)
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        stateLock.lock()
        listener = descriptor
        stateLock.unlock()
        acceptQueue.async { [weak self] in self?.acceptLoop() }
    }

    func stop() {
        stateLock.lock()
        if stopped {
            stateLock.unlock()
            return
        }
        stopped = true
        let descriptor = listener
        listener = -1
        stateLock.unlock()
        if descriptor >= 0 {
            Darwin.shutdown(descriptor, SHUT_RDWR)
            Darwin.close(descriptor)
        }
        unlink(socketPath)
    }

    private func acceptLoop() {
        while true {
            stateLock.lock()
            let descriptor = listener
            let shouldStop = stopped
            stateLock.unlock()
            if shouldStop || descriptor < 0 { return }
            let client = Darwin.accept(descriptor, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            clientQueue.async { [weak self] in self?.handleClient(client) }
        }
    }

    private func handleClient(_ descriptor: Int32) {
        let connection = HelperConnection(descriptor: descriptor)
        let decoder = StrictLineDecoder()
        defer { connection.close() }
        var bytes = [UInt8](repeating: 0, count: 32 * 1024)
        while true {
            let count = Darwin.recv(descriptor, &bytes, bytes.count, 0)
            if count == 0 {
                try? decoder.finish()
                return
            }
            if count < 0 {
                if errno == EINTR { continue }
                return
            }
            do {
                for frame in try decoder.push(Data(bytes[0 ..< count])) {
                    do {
                        let request = try parseHelperRequest(frame)
                        handler(request) { fields in
                            var response = fields
                            response["id"] = request.id
                            connection.send(response)
                        }
                    } catch {
                        connection.send([
                            "type": "error",
                            "id": "unknown",
                            "code": protocolErrorCode(error),
                            "error": error.localizedDescription,
                        ])
                    }
                }
            } catch {
                connection.send([
                    "type": "error",
                    "id": "unknown",
                    "code": protocolErrorCode(error),
                    "error": error.localizedDescription,
                ])
                return
            }
        }
    }
}

private func protocolErrorCode(_ error: Error) -> String {
    guard let protocolError = error as? HelperProtocolError else { return "internal_error" }
    switch protocolError {
    case .frameTooLarge:
        return "frame_too_large"
    case .invalidJSON, .invalidRequest:
        return "invalid_request"
    case .unsupportedVersion:
        return "unsupported_version"
    case .unsupportedAction:
        return "unsupported_action"
    }
}
