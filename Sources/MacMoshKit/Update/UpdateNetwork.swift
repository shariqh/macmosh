import Foundation
import os

// Design 4.1 step 2 and 4.2 step 2: every request the updater makes is one GET with no cookies, no
// credentials and no cache, and a redirect is never followed by the network itself. `UpdateFetch.follow`
// follows it by hand, at most five times, over HTTPS only and only to GitHub's two asset hosts, so a
// redirect cannot take the download anywhere else. The network is a protocol so tests use a stand-in;
// no test runs `URLSessionUpdateNetwork`.

public struct UpdateHTTPResponse: Sendable {
    public var status: Int
    /// The Location header, as sent.
    public var location: String?
    /// Empty for a redirect.
    public var body: AsyncThrowingStream<Data, Error>

    public init(status: Int, location: String?, body: AsyncThrowingStream<Data, Error>) {
        self.status = status
        self.location = location
        self.body = body
    }
}

public protocol UpdateNetwork: Sendable {
    /// One GET, never following a redirect, with no cookies, no credentials and no cache. `timeout` is the longest
    /// silence allowed. Throws on a transport error; the body stream throws if the transfer breaks.
    func get(_ url: URL, headers: [String: String], timeout: Duration) async throws -> UpdateHTTPResponse
}

public enum FetchProblem: Error, Sendable, Equatable { case transport, status(Int), badRedirect, tooManyRedirects }

public enum UpdateFetch {
    public static let redirectHosts: Set<String> = ["release-assets.githubusercontent.com", "objects.githubusercontent.com"]
    public static let maxRedirects = 5

    /// The URL to go to next, or nil when design 4.2 step 2 refuses it: https only, host in `redirectHosts`, no user or
    /// password, no port other than none or 443. A relative Location resolves against `from` (so it stays on github.com
    /// and is refused).
    public static func allowedRedirect(_ location: String, from: URL) -> URL? {
        guard let next = URL(string: location, relativeTo: from)?.absoluteURL,
              let parts = URLComponents(url: next, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https",
              let host = parts.percentEncodedHost?.lowercased(), redirectHosts.contains(host),
              parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443 else { return nil }
        return next
    }

    /// GETs `start` (the exact asset address) and follows at most 5 redirects by these rules; the 200 response's body.
    /// Throws `FetchProblem`: `.transport` when a request fails, `.status` for any status but 200 and a redirect,
    /// `.badRedirect` for a redirect without an allowed Location, `.tooManyRedirects` for a sixth.
    public static func follow(_ start: URL, network: UpdateNetwork, headers: [String: String],
                              timeout: Duration) async throws -> AsyncThrowingStream<Data, Error> {
        var url = start
        var redirects = 0
        while true {
            let response: UpdateHTTPResponse
            do {
                response = try await network.get(url, headers: headers, timeout: timeout)
            } catch {
                throw FetchProblem.transport
            }
            switch response.status {
            case 200:
                return response.body
            case 301, 302, 303, 307, 308:
                guard redirects < maxRedirects else { throw FetchProblem.tooManyRedirects }
                guard let location = response.location, let next = allowedRedirect(location, from: url) else {
                    throw FetchProblem.badRedirect
                }
                redirects += 1
                url = next
            default:
                throw FetchProblem.status(response.status)
            }
        }
    }
}

/// The real one: an ephemeral URLSession (`httpCookieAcceptPolicy = .never`, `httpShouldSetCookies = false`,
/// `urlCredentialStorage = nil`, `urlCache = nil`, `requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData`), a
/// delegate that answers `willPerformHTTPRedirection` with nil (so the 3xx is the response) and refuses every
/// authentication challenge but server trust (`.performDefaultHandling`), and a data task whose `didReceive data`
/// feeds the stream. Not run by any test.
public final class URLSessionUpdateNetwork: UpdateNetwork, @unchecked Sendable {
    // `URLSessionConfiguration` is not Sendable. It is set once here and afterwards only handed to
    // `URLSession(configuration:)`, which takes a copy, so sharing it between requests is safe.
    private let configuration: URLSessionConfiguration

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.configuration = configuration
    }

    public func get(_ url: URL, headers: [String: String], timeout: Duration) async throws -> UpdateHTTPResponse {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
                                 timeoutInterval: Self.seconds(timeout))
        request.httpMethod = "GET"
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }

        // One session per request: the session holds its delegate until `finishTasksAndInvalidate` lets the
        // task end, so nothing outlives the request.
        let delegate = RequestDelegate()
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let task = session.dataTask(with: request)
        delegate.endTransferWhenBodyEnds(task)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { answer in
                delegate.awaitAnswer(answer)
                task.resume()
                session.finishTasksAndInvalidate()
            }
        } onCancel: {
            task.cancel()
        }
    }

    /// `timeoutInterval` is the longest time without data, the meaning of `timeout`.
    private static func seconds(_ duration: Duration) -> TimeInterval {
        let (seconds, attoseconds) = duration.components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}

/// One request's delegate: hands back the response once, then feeds its body to the stream.
private final class RequestDelegate: NSObject, URLSessionDataDelegate, Sendable {
    /// The response, or a failure before it, goes back exactly once, whichever comes first: the caller
    /// waiting for it, or the task ending (a task cancelled before it started can end before the caller waits).
    private enum Answer {
        case notYet
        case awaited(CheckedContinuation<UpdateHTTPResponse, Error>)
        case ready(Result<UpdateHTTPResponse, Error>)
        case given
    }

    private let answer = OSAllocatedUnfairLock<Answer>(initialState: .notYet)
    private let body: AsyncThrowingStream<Data, Error>
    private let feed: AsyncThrowingStream<Data, Error>.Continuation

    override init() {
        (body, feed) = AsyncThrowingStream<Data, Error>.makeStream()
    }

    /// When the reader stops reading (it drops the stream or is cancelled), the transfer stops too.
    func endTransferWhenBodyEnds(_ task: URLSessionDataTask) {
        feed.onTermination = { _ in task.cancel() }
    }

    func awaitAnswer(_ continuation: CheckedContinuation<UpdateHTTPResponse, Error>) {
        let ready: Result<UpdateHTTPResponse, Error>? = answer.withLock { state in
            guard case .ready(let result) = state else {
                state = .awaited(continuation)
                return nil
            }
            state = .given
            return result
        }
        if let ready { continuation.resume(with: ready) }
    }

    private func give(_ result: Result<UpdateHTTPResponse, Error>) {
        let waiting: CheckedContinuation<UpdateHTTPResponse, Error>? = answer.withLock { state in
            switch state {
            case .notYet:
                state = .ready(result)
                return nil
            case .awaited(let continuation):
                state = .given
                return continuation
            case .ready, .given:
                return nil
            }
        }
        waiting?.resume(with: result)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        Self.answer(challenge, completionHandler)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        Self.answer(challenge, completionHandler)
    }

    /// Server trust gets the system's own evaluation; every other challenge (a password, a client certificate)
    /// is refused, so no credential is ever sent.
    private static func answer(_ challenge: URLAuthenticationChallenge,
                               _ completionHandler: (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            completionHandler(.performDefaultHandling, nil)
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            give(.failure(URLError(.badServerResponse)))
            feed.finish()
            completionHandler(.cancel)
            return
        }
        // A redirect's own body is of no use: the stream is ended before it is handed back, and the transfer stops.
        let isRedirect = (300...399).contains(http.statusCode)
        if isRedirect { feed.finish() }
        give(.success(UpdateHTTPResponse(
            status: http.statusCode, location: http.value(forHTTPHeaderField: "Location"), body: body)))
        completionHandler(isRedirect ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        feed.yield(data)
    }

    /// Ends the body, or, when no response came first, fails the request (`give` ignores it after a response).
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        give(.failure(error ?? URLError(.badServerResponse)))
        feed.finish(throwing: error)
    }
}
