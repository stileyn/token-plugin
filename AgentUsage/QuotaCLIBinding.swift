import Darwin
import Foundation

enum QuotaClientKind: String, CaseIterable, Identifiable, Sendable {
    case codex = "Codex"
    case openCode = "OpenCode Go"

    var id: String { self.rawValue }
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

struct QuotaCLIPrepared: Sendable {
    let binding: QuotaCLIBinding
    let reading: QuotaReading
}

struct QuotaCLIBinding: Equatable, Sendable {
    let kind: QuotaClientKind
    let executable: TrustedQuotaExecutable
    let directory: QuotaClientDirectory
    let serviceID: Int32?
}
