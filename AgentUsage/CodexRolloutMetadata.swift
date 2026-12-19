struct CodexSessionMetadata: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case threadID = "id"
        case provider = "model_provider"
        case forkedFrom = "forked_from_id"
        case parentThreadID = "parent_thread_id"
    }

    let threadID: String
    let provider: String?
    let forkedFrom: String?
    let parentThreadID: String?
}

struct CodexResponseMetadata: Decodable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case threadID = "thread_id"
        case rootTurnID = "root_turn_id"
        case responseID = "response_id"
        case modelID = "model"
        case counters = "usage"
        case cumulative = "thread_token_usage"
    }

    let rootTurnID: String
    let threadID: String
    let responseID: String
    let modelID: String?
    let counters: CodexTokenCounters
    let cumulative: CodexTokenCounters
}

struct CodexLegacyMetadata: Decodable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case cumulative = "total_token_usage"
        case last = "last_token_usage"
    }

    let cumulative: CodexTokenCounters
    let last: CodexTokenCounters
}

struct CodexGuardianAttribution: Decodable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case parentTurnID = "parent_turn_id"
        case modelID = "model"
    }

    let parentTurnID: String
    let modelID: String
}

struct CodexGuardianMetadata: Decodable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case responseID = "response_id"
        case attribution = "guardian"
        case counters = "token_usage"
    }

    let responseID: String
    let attribution: CodexGuardianAttribution?
    let counters: CodexTokenCounters?
}

struct CodexRolloutMetadata: Decodable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case recordTimestamp = "timestamp"
        case eventType = "type"
        case content = "payload"
        case modelID = "model"
        case usageInfo = "info"
    }

    enum Item: Sendable {
        case session(CodexSessionMetadata)
        case model(String)
        case response(CodexResponseMetadata)
        case legacy(CodexLegacyMetadata)
        case guardian(CodexGuardianMetadata)
        case ignored
    }

    let timestamp: String?
    let item: Item

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        self.timestamp = try fields.decodeIfPresent(String.self, forKey: .recordTimestamp)
        switch try fields.decode(String.self, forKey: .eventType) {
        case "session_meta":
            self.item = .session(try fields.decode(CodexSessionMetadata.self, forKey: .content))

        case "turn_context":
            let payload = try fields.nestedContainer(keyedBy: CodingKeys.self, forKey: .content)
            self.item = .model(try payload.decode(String.self, forKey: .modelID))

        case "token_usage_record":
            self.item = .response(try fields.decode(CodexResponseMetadata.self, forKey: .content))

        case "event_msg":
            let payload = try fields.nestedContainer(keyedBy: CodingKeys.self, forKey: .content)
            switch try payload.decode(String.self, forKey: .eventType) {
            case "token_count":
                self.item =
                    try payload.decodeIfPresent(CodexLegacyMetadata.self, forKey: .usageInfo)
                    .map(Item.legacy) ?? .ignored

            case "raw_response_completed":
                self.item = .guardian(
                    try fields.decode(CodexGuardianMetadata.self, forKey: .content)
                )

            default:
                self.item = .ignored
            }

        default:
            self.item = .ignored
        }
    }
}
