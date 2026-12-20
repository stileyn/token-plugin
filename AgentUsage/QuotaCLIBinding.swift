import Foundation

enum QuotaClientKind: String, CaseIterable, Identifiable, Sendable {
    case codex = "Codex"
    case openCode = "OpenCode Go"

    var id: String { self.rawValue }
    var providerName: String { self == .openCode ? "OpenCode" : self.rawValue }
    var disclosure: String {
        switch self {
        case .codex:
            """
            Starts the selected Codex client and reads limits for its active ChatGPT user and workspace.
            The client may refresh authentication and contact its configured endpoints.
            No prompts or usage reports are requested. Connection and consent last for this app session.
            """

        case .openCode:
            """
            Starts the selected OpenCode client and may start or reuse its service.
            The client may refresh authentication and providers, request spending budgets,
            and record the temporary location in project metadata. Agent Usage discards budgets.
            Checks bind its active OAuth connection and workspace for this session.
            Reconnect after in-place credential changes or switch-back.
            """
        }
    }
    var version: String {
        switch self {
        case .codex:
            CodexQuotaProtocol.supportedVersion

        case .openCode:
            OpenCodeGoQuotaProtocol.supportedVersion
        }
    }
}

final class QuotaClientDirectory: Equatable, Sendable {
    let url: URL

    init() throws {
        let root = FileManager.default.temporaryDirectory
        guard (try? root.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true else {
            throw QuotaFailure.unsupported
        }
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch { throw QuotaFailure.unsupported }
        guard let physical = realpath(directory.path, nil) else {
            try? FileManager.default.removeItem(at: directory)
            throw QuotaFailure.unsupported
        }
        defer { free(physical) }
        self.url = URL(
            fileURLWithFileSystemRepresentation: physical,
            isDirectory: true,
            relativeTo: nil
        )
    }

    static func == (lhs: QuotaClientDirectory, rhs: QuotaClientDirectory) -> Bool {
        lhs.url == rhs.url
    }

    deinit { try? FileManager.default.removeItem(at: self.url) }
}

struct QuotaPrepared: Sendable {
    let binding: QuotaBinding
    let reading: QuotaReading
    var savedKey: QuotaSavedKey?
}

struct QuotaCLIBinding: Equatable, Sendable {
    let kind: QuotaClientKind
    let executable: TrustedQuotaExecutable
    let directory: QuotaClientDirectory
    let serviceID: Int32?
}
