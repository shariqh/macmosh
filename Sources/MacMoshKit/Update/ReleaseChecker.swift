import Foundation

// Design 4.1 step 2: the check is one request to GitHub's latest-release address. Only a 200 answer whose
// body is a JSON object counts as an answer; when the zip's digest is null, the checksum file is fetched
// (redirects by hand, design 4.2 step 2) before the check counts as answered, so the next hourly look
// tries again when it cannot be read. Both bodies are read only up to their caps.

public enum UpdateCheckOutcome: Sendable, Equatable {
    /// GitHub answered with a JSON object; the offer has its sha256.
    case answered(UpdateOffer?)
    /// No answer: transport, a status other than 200, a body over the limit, not an object, or a checksum file that
    /// could not be fetched or read.
    case failed
}

public protocol UpdateChecking: Sendable {
    func check(running: UpdateVersion, highestVerified: UpdateVersion?) async -> UpdateCheckOutcome
}

public struct ReleaseChecker: UpdateChecking {
    private let network: UpdateNetwork
    private let appVersion: String
    /// Waits out `ReleaseFeed.checkDeadline`; tests pass their own, so no test waits on a real clock.
    private let sleep: @Sendable (Duration) async -> Void

    /// With no `sleep` the real wait is used. It is made here, in the body, and not as a default argument: an async
    /// closure as the default argument of a public initialiser is the shape issue #180 takes out of MacMoshKit.
    public init(network: UpdateNetwork, appVersion: String,
                sleep: (@Sendable (Duration) async -> Void)? = nil) {
        self.network = network
        self.appVersion = appVersion
        self.sleep = sleep ?? { try? await Task.sleep(for: $0) }
    }

    /// `checkTimeout` limits only silence, so an answer that trickles in could keep the check, and with it Download and
    /// Check Now, waiting with no end. The whole check races `checkDeadline`: when the limit comes first, the request's
    /// task is cancelled, which ends the transfer (`UpdateNetwork.get`), and the check has no answer.
    public func check(running: UpdateVersion, highestVerified: UpdateVersion?) async -> UpdateCheckOutcome {
        await withTaskGroup(of: UpdateCheckOutcome?.self) { group in
            group.addTask { await ask(running: running, highestVerified: highestVerified) }
            group.addTask {
                await sleep(ReleaseFeed.checkDeadline)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? .failed
        }
    }

    private func ask(running: UpdateVersion, highestVerified: UpdateVersion?) async -> UpdateCheckOutcome {
        guard let response = try? await network.get(ReleaseFeed.latestAddress,
                                                     headers: ReleaseFeed.headers(appVersion: appVersion),
                                                     timeout: ReleaseFeed.checkTimeout,
                                                     byteLimit: Int64(ReleaseFeed.answerLimit)),
              response.status == 200,
              let body = await Self.read(response.body, limit: ReleaseFeed.answerLimit) else { return .failed }

        switch ReleaseFeed.read(body, running: running, highestVerified: highestVerified) {
        case .unreadable:
            return .failed
        case .noOffer:
            return .answered(nil)
        case .offer(let offer):
            return .answered(offer)
        case .needsChecksum(var offer):
            guard let address = offer.checksumAddress,
                  let stream = try? await UpdateFetch.follow(address, network: network,
                                                             headers: ["User-Agent": "MacMosh/\(appVersion)"],
                                                             timeout: ReleaseFeed.checkTimeout,
                                                             byteLimit: Int64(ReleaseFeed.checksumLimit)),
                  let file = await Self.read(stream, limit: ReleaseFeed.checksumLimit),
                  let sha256 = ReleaseFeed.checksum(fromFile: file) else { return .failed }
            offer.sha256 = sha256
            return .answered(offer)
        }
    }

    /// The whole body, or nil when the transfer breaks or the body grows past `limit` bytes. Reading stops at
    /// the first piece that goes over; the stream is then dropped, which ends the transfer (`UpdateNetwork.get`).
    static func read(_ body: AsyncThrowingStream<Data, Error>, limit: Int) async -> Data? {
        var data = Data()
        do {
            for try await piece in body {
                guard piece.count <= limit - data.count else { return nil }
                data.append(piece)
            }
        } catch {
            return nil
        }
        return data
    }
}
