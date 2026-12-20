import Foundation
import os

struct QuotaHTTPFixtureResponse {
    let status: Int
    let body: Data
    let headers: [String: String]
    let finishes: Bool
    let redirect: URL?
}

private struct QuotaHTTPFixtureState {
    var responses: [QuotaHTTPFixtureResponse] = []
    var requests: [URLRequest] = []
    var stops = 0
}

final class QuotaHTTPFixture: URLProtocol {
    private static let state = OSAllocatedUnfairLock(initialState: QuotaHTTPFixtureState())

    static var requests: [URLRequest] { self.state.withLock { $0.requests } }
    static var stops: Int { self.state.withLock { $0.stops } }

    static func reset(_ responses: [QuotaHTTPFixtureResponse]) {
        self.state.withLock { $0 = QuotaHTTPFixtureState(responses: responses) }
    }

    override static func canInit(with _: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let sentRequest = self.request
        let next = Self.state.withLock { state -> QuotaHTTPFixtureResponse? in
            state.requests.append(sentRequest)
            return state.responses.isEmpty ? nil : state.responses.removeFirst()
        }
        guard let next, let url = self.request.url,
            let response = HTTPURLResponse(
                url: url,
                statusCode: next.status,
                httpVersion: nil,
                headerFields: next.headers
            )
        else {
            self.client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        if let redirect = next.redirect {
            self.client?.urlProtocol(
                self,
                wasRedirectedTo: URLRequest(url: redirect),
                redirectResponse: response
            )
            return
        }
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !next.body.isEmpty { self.client?.urlProtocol(self, didLoad: next.body) }
        if next.finishes { self.client?.urlProtocolDidFinishLoading(self) }
    }

    override func stopLoading() { Self.state.withLock { $0.stops += 1 } }
}
