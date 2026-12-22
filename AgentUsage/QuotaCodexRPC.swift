import Foundation

final class QuotaCodexRPC {
    private let session: QuotaProcessSession
    private var nextID = 0

    init(session: QuotaProcessSession) { self.session = session }

    func initialize() throws {
        let version =
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "unknown"
        _ = try self.request(
            "initialize",
            parameters: [
                "clientInfo": ["name": "agent_usage", "version": version],
                "capabilities": ["experimentalApi": true],
            ]
        )
        try self.send(["method": "initialized"])
    }

    func account() throws -> CodexQuotaAccount {
        try CodexQuotaProtocol.account(
            self.request("account/read", parameters: ["refreshToken": false])
        )
    }

    func limits() throws -> Data {
        try self.request("account/rateLimits/read", parameters: ["excludeResetCreditDetails": true])
    }

    func usage() throws -> Data {
        try self.request("account/usage/read", parameters: ["threadId": NSNull()])
    }

    private func request(_ method: String, parameters: [String: Any]) throws -> Data {
        self.nextID += 1
        try self.send(["id": self.nextID, "method": method, "params": parameters])
        while true {
            let data = try self.session.line()
            guard let object = try? JSONSerialization.jsonObject(with: data),
                let message = object as? [String: Any]
            else { throw QuotaFailure.invalidResponse }
            if message["id"] == nil, message["method"] is String { continue }
            guard let value = message["id"], CFGetTypeID(value as CFTypeRef) == CFNumberGetTypeID(),
                let id = value as? Int, id == self.nextID, message["method"] == nil,
                message["error"] == nil, let result = message["result"],
                JSONSerialization.isValidJSONObject(result)
            else { throw QuotaFailure.invalidResponse }
            return try JSONSerialization.data(withJSONObject: result)
        }
    }

    private func send(_ object: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(UInt8(ascii: "\n"))
        try self.session.send(data)
    }
}
