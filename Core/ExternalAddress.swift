import Foundation
import Network

/// The address the internet sees, and the country it is registered in.
nonisolated struct ExternalAddress: Equatable, Sendable {
    let address: String
    /// Two capital letters, such as JP.
    let country: String?

    /// country.is keeps no request logs and allows commercial use. The request carries nothing about the Mac or the app.
    static let host = "api.country.is"

    init?(response: Data) {
        struct Reply: Decodable { let ip: String, country: String? }
        // Headers can hold braces too, so only the body is looked at. Chunked replies have a size before it.
        let body = response.range(of: Data("\r\n\r\n".utf8)).map { response[$0.upperBound...] } ?? response[...]
        guard let open = body.firstIndex(of: UInt8(ascii: "{")), let close = body.lastIndex(of: UInt8(ascii: "}")), open < close,
              let reply = try? JSONDecoder().decode(Reply.self, from: body[open...close]), IPv4Address(reply.ip) != nil else { return nil }
        address = reply.ip
        country = reply.country.flatMap { $0.count == 2 && $0.allSatisfy { ("A"..."Z").contains($0) } ? $0 : nil }
    }

    static func fetch(timeout: TimeInterval = 8) async -> ExternalAddress? {
        await withCheckedContinuation { done in Request(timeout: timeout) { done.resume(returning: $0) }.start() }
    }

    /// URLSession would often pick IPv6, so this asks over IPv4 by itself. Everything runs on `queue`.
    private final class Request: @unchecked Sendable {
        private let queue = DispatchQueue(label: "external-address"), timeout: TimeInterval
        private let connection: NWConnection
        private var received = Data(), finish: ((ExternalAddress?) -> Void)?

        init(timeout: TimeInterval, finish: @escaping @Sendable (ExternalAddress?) -> Void) {
            let parameters = NWParameters.tls
            (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
            connection = NWConnection(host: .init(ExternalAddress.host), port: .https, using: parameters)
            self.timeout = timeout; self.finish = finish
        }

        func start() {
            connection.stateUpdateHandler = { [self] state in
                switch state {
                case .ready:
                    let text = "GET / HTTP/1.1\r\nHost: \(ExternalAddress.host)\r\nAccept: application/json\r\nConnection: close\r\n\r\n"
                    connection.send(content: Data(text.utf8), completion: .contentProcessed { [self] in if $0 != nil { end(nil) } })
                    receive()
                case .failed, .waiting: end(nil)
                default: break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) { [self] in end(nil) }
            connection.start(queue: queue)
        }

        private func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [self] data, _, isComplete, error in
                if let data { received.append(data) }
                if isComplete || error != nil || received.count > 16_384 {
                    let ok = received.starts(with: Data("HTTP/1.1 200".utf8))
                    end(ok ? ExternalAddress(response: received) : nil)
                } else { receive() }
            }
        }

        private func end(_ value: ExternalAddress?) {
            guard let finish else { return }
            self.finish = nil
            connection.stateUpdateHandler = nil
            connection.cancel()
            finish(value)
        }
    }
}

/// Remembers the answer, and asks again only when the network changed or the answer is old.
@MainActor final class ExternalAddressCache {
    private(set) var value: ExternalAddress?
    private let fetch: () async -> ExternalAddress?
    private var network: String?, askedAt: Date?, isAsking = false

    init(fetch: @escaping () async -> ExternalAddress? = { await ExternalAddress.fetch() }) { self.fetch = fetch }

    func refresh(network now: String, at time: Date = .now, then done: @escaping () -> Void = {}) {
        if now != network { network = now; value = nil; askedAt = nil }
        guard !isAsking, askedAt.map({ time.timeIntervalSince($0) >= (value == nil ? 30 : 300) }) ?? true else { return }
        isAsking = true; askedAt = time
        Task {
            let answer = await fetch()
            isAsking = false
            // An answer for a network that is gone would be wrong.
            if network == now { value = answer }
            done()
        }
    }
}
