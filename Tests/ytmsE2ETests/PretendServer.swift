import Foundation
import Network
import os
@testable import TestSupport

/// `FakeYouTube` on a port of 127.0.0.1, for an app in another process: ytms-e2e sends it every request it makes, the
/// address it was for in `X-URL` (Sources/ytms/Dev/E2E.swift).
final class PretendServer: Sendable {
    /// How YouTube Music can fail.
    enum Trouble: String, CaseIterable { case serverError, garbage, signedOut, offline }

    private let listener: NWListener
    private let trouble = OSAllocatedUnfairLock<Trouble?>(initialState: nil)
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            self?.receive(connection, Data())
        }
        let states = AsyncStream { more in listener.stateUpdateHandler = { more.yield($0) } }
        listener.start(queue: .global())
        for await state in states {
            if case .ready = state { return }
            if case .failed(let error) = state { throw error }
        }
    }

    deinit { listener.cancel() }

    /// Every answer from YouTube fails this way until it's nil again.
    func fail(_ how: Trouble?) { trouble.withLock { $0 = how } }

    private func receive(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [self] data, _, done, error in
            let buffer = buffer + (data ?? Data())
            if let request = Request(buffer) {
                answer(request, on: connection)
            } else if done || error != nil {
                connection.cancel()
            } else {
                receive(connection, buffer)
            }
        }
    }

    private func answer(_ request: Request, on connection: NWConnection) {
        var (status, type, body) = FakeYouTube.answer(request.url, body: request.body)
        switch trouble.withLock({ $0 }) {
        case nil: break
        case .offline: return connection.cancel()   // no answer at all
        case .serverError: (status, body) = (500, Data(#"{"error":{"message":"Internal error encountered."}}"#.utf8))
        case .garbage: (type, body) = ("text/html", Data("<html>Sorry about that".utf8))
        case .signedOut:
            body = Data(#"{"responseContext":{"serviceTrackingParams":[{"params":[{"key":"logged_in","value":"0"}]}]}}"#.utf8)
        }
        if status == 200, let range = request.range, range.upperBound <= body.count {
            (status, body) = (206, body.subdata(in: range))
        }
        let head = "HTTP/1.1 \(status) -\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private struct Request {
        let url: URL, range: Range<Int>?, body: Data

        /// Nil until the whole request has arrived.
        init?(_ data: Data) {
            guard let end = data.firstRange(of: Data("\r\n\r\n".utf8)) else { return nil }
            let lines = String(bytes: data[..<end.lowerBound], encoding: .utf8)?.components(separatedBy: "\r\n") ?? []
            func header(_ name: String) -> String? {
                lines.first { $0.lowercased().hasPrefix(name + ":") }?.dropFirst(name.count + 1)
                    .trimmingCharacters(in: .whitespaces)
            }
            body = Data(data[end.upperBound...])
            guard body.count >= header("content-length").flatMap(Int.init) ?? 0,
                  let url = header("x-url").flatMap(URL.init(string:)) else { return nil }
            self.url = url
            // "bytes=0-567"
            let bounds = header("range")?.dropFirst(6).split(separator: "-").compactMap { Int($0) } ?? []
            range = bounds.count == 2 ? bounds[0]..<bounds[1] + 1 : nil
        }
    }
}
