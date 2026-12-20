import Foundation

private enum QuotaFixtureFailure: Error {
    case invalidRequest
}

private enum QuotaClientFixture {
    static func run() throws {
        let mode = URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent
        if CommandLine.arguments.contains("--version") {
            let version = mode.contains("opencode") ? "2.6.5" : "codex-cli 0.179.0"
            try FileHandle.standardOutput.write(contentsOf: Data((version + "\n").utf8))
            return
        }
        try self.markLaunch()
        if try self.handleMode(mode) {
            return
        }
        if mode.contains("opencode") {
            try self.openCode(mode)
            return
        }
        var accountReads = 0
        while let line = readLine() {
            let object = try JSONSerialization.jsonObject(with: Data(line.utf8))
            guard let request = object as? [String: Any], let method = request["method"] as? String
            else {
                throw QuotaFixtureFailure.invalidRequest
            }
            if method == "initialized" { continue }
            if method == "account/read" { accountReads += 1 }
            let result = try self.codex(request, mode: mode, accountReads: accountReads)
            guard let id = request["id"] else { throw QuotaFixtureFailure.invalidRequest }
            try self.reply(result, id: id, mode: mode)
        }
    }

    private static func markLaunch() throws {
        try Data(String(getpid()).utf8).write(to: self.file("fixture-started"))
        let counter = self.file("fixture-launch-count")
        let count = (try? String(contentsOf: counter, encoding: .utf8)).flatMap(Int.init) ?? 0
        try Data(String(count + 1).utf8).write(to: counter)
    }

    private static func reply(_ result: [String: Any], id: Any, mode: String) throws {
        var reply: [String: Any] = ["id": id, "result": result]
        if mode.contains("boolean-id") { reply["id"] = true }
        if mode.contains("wrong-id") { reply["id"] = -1 }
        if mode.contains("reply-method") { reply["method"] = "unexpected" }
        try self.json(reply)
    }

    private static func handleMode(_ mode: String) throws -> Bool {
        if mode.contains("stall") {
            _ = signal(SIGTERM, SIG_IGN)
            while true { pause() }
        }
        if mode.contains("flood") {
            let output: FileHandle = mode.contains("stderr") ? .standardError : .standardOutput
            while true { try output.write(contentsOf: Data(repeating: 120, count: 65_536)) }
        }
        if mode.contains("malformed") {
            try FileHandle.standardOutput.write(
                contentsOf: Data("synthetic malformed response\n".utf8)
            )
            return true
        }
        if mode.contains("nonzero") { exit(23) }
        return false
    }

    private static func codex(
        _ request: [String: Any],
        mode: String,
        accountReads: Int
    ) throws -> [String: Any] {
        let params = request["params"] as? [String: Any] ?? [:]
        switch request["method"] as? String {
        case "initialize":
            let capabilities = params["capabilities"] as? [String: Any]
            guard capabilities?["experimentalApi"] as? Bool == true else {
                throw QuotaFixtureFailure.invalidRequest
            }
            return ["userAgent": "synthetic-client"]

        case "account/read":
            guard params["refreshToken"] as? Bool == false else {
                throw QuotaFixtureFailure.invalidRequest
            }
            let switched = FileManager.default.fileExists(
                atPath: self.file("fixture-switched-user").path
            )
            let user =
                (mode.contains("changed-user") && accountReads > 1) || switched
                ? "other-user" : "fixture-user"
            return [
                "account": ["type": "chatgpt", "planType": "plus"],
                "userId": user,
                "workspaceRouting": [
                    "chatgptAccountId": "fixture-space", "backendOrigin": "https://chatgpt.com",
                ],
            ]

        case "account/rateLimits/read":
            let counter = self.file("fixture-limit-calls")
            let count = (try? String(contentsOf: counter, encoding: .utf8)).flatMap(Int.init) ?? 0
            try Data(String(count + 1).utf8).write(to: counter)
            guard params["excludeResetCreditDetails"] as? Bool == true, params["threadId"] == nil
            else {
                throw QuotaFixtureFailure.invalidRequest
            }
            let bucket: [String: Any] = [
                "limitId": "codex", "limitName": "Codex", "planType": "plus",
                "primary": [
                    "usedPercent": 20, "windowDurationMins": 300, "resetsAt": 1_800_000_300,
                ],
                "secondary": [
                    "usedPercent": 40, "windowDurationMins": 10_080, "resetsAt": 1_800_001_000,
                ],
            ]
            return [
                "ordinaryUsageAllowed": true, "accountId": "fixture-space",
                "rateLimits": bucket, "rateLimitsByLimitId": ["codex": bucket],
            ]

        default:
            throw QuotaFixtureFailure.invalidRequest
        }
    }

    private static func openCode(_ mode: String) throws {
        guard CommandLine.arguments.count == 4,
            CommandLine.arguments[1] == "api", CommandLine.arguments[2] == "get",
            let components = URLComponents(string: CommandLine.arguments[3])
        else { throw QuotaFixtureFailure.invalidRequest }
        let countURL = self.file("fixture-call-count")
        let count = (try? String(contentsOf: countURL, encoding: .utf8)).flatMap(Int.init) ?? 0
        try Data(String(count + 1).utf8).write(to: countURL)
        if components.path == "/api/info" {
            let pid = mode.contains("changed-service") && count >= 4 ? 900_002 : 900_001
            let version = mode.contains("unsupported-service") ? "2.6.4" : "2.6.5"
            try self.json(["version": version, "pid": pid])
            return
        }
        let directory = components.queryItems?.first { $0.name == "location[directory]" }?.value
        guard let directory, directory == FileManager.default.currentDirectoryPath else {
            throw QuotaFixtureFailure.invalidRequest
        }
        let data: [String: Any]
        switch components.path {
        case "/api/integration/opencode":
            let id =
                (mode.contains("changed-credential") && count >= 3)
                    || (mode.contains("credential-switch") && count >= 6)
                ? "other-credential" : "fixture-credential"
            data = [
                "id": "opencode",
                "connections": [["type": "credential", "id": id, "method": "oauth"]],
            ]

        case "/api/experimental/usage/limits":
            let meter: [String: Any] = [
                "percent": 20, "limited": false, "resetsAt": 1_800_000_300_000,
            ]
            var rolling = meter
            if mode.contains("bad-meter"), count >= 7 { rolling["percent"] = true }
            let space =
                mode.contains("workspace-switch") && count >= 7 ? "other-space" : "fixture-space"
            var usage: [String: Any] = [
                "workspace": ["id": space],
                "go": ["rolling": rolling, "weekly": meter, "monthly": meter],
                "budgets": [],
            ]
            if mode.contains("no-allowance") { usage.removeValue(forKey: "go") }
            data = usage

        default:
            throw QuotaFixtureFailure.invalidRequest
        }
        try self.json(["location": ["directory": directory], "data": data])
    }

    private static func file(_ name: String) -> URL {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(name)
    }

    private static func json(_ object: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: object, options: .sortedKeys)
        data.append(10)
        try FileHandle.standardOutput.write(contentsOf: data)
    }
}

try QuotaClientFixture.run()
