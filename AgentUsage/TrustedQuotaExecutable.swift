import Darwin
import Foundation
import MachO
import Security

private struct QuotaExecutableStamp: Equatable, Sendable {
    let device: UInt64
    let inode: UInt64
    let size: UInt64
    let modified: Date
}

struct TrustedQuotaExecutable: Equatable, Sendable {
    private static let nativeHeaders: Set<UInt32> = [
        MH_MAGIC, MH_CIGAM, MH_MAGIC_64, MH_CIGAM_64,
        FAT_MAGIC, FAT_CIGAM, FAT_MAGIC_64, FAT_CIGAM_64,
    ]
    private static let validationFlags = SecCSFlags(
        rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate
    ).union(.noNetworkAccess)
    let url: URL
    private let selectionURL: URL
    private let stamp: QuotaExecutableStamp
    private let codeID: Data
    private let requirement: Data

    static func select(_ url: URL, maximumBytes: Int) throws -> Self {
        try Task.checkCancellation()
        guard url.isFileURL, url.host == nil || url.host == "localhost",
            let values = try? url.resourceValues(forKeys: [.volumeIsLocalKey]),
            values.volumeIsLocal == true
        else { throw QuotaFailure.authenticationRequired }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        let before = try Self.snapshot(resolved, maximumBytes: maximumBytes)
        let identity = try Self.signature(resolved, requirement: nil)
        guard before == (try Self.snapshot(resolved, maximumBytes: maximumBytes)) else {
            throw QuotaFailure.authenticationRequired
        }
        try Task.checkCancellation()
        return Self(
            url: resolved,
            selectionURL: url.standardizedFileURL,
            stamp: before,
            codeID: identity.codeID,
            requirement: identity.requirement
        )
    }

    static func permitsMode(_ mode: mode_t) -> Bool {
        mode & (S_ISUID | S_ISGID) == 0
    }

    private static func snapshot(_ url: URL, maximumBytes: Int) throws -> QuotaExecutableStamp {
        guard url.isFileURL, maximumBytes > 0 else { throw QuotaFailure.authenticationRequired }
        guard
            let values = try? url.resourceValues(forKeys: [
                .volumeIsLocalKey, .isRegularFileKey, .isSymbolicLinkKey,
            ]), let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            values.volumeIsLocal == true, values.isRegularFile == true,
            values.isSymbolicLink == false,
            FileManager.default.isExecutableFile(atPath: url.path),
            let device = attributes[.systemNumber] as? UInt64,
            let inode = attributes[.systemFileNumber] as? UInt64,
            let size = attributes[.size] as? UInt64,
            let modified = attributes[.modificationDate] as? Date,
            size > 0, size <= UInt64(maximumBytes)
        else { throw QuotaFailure.authenticationRequired }
        guard let input = try? FileHandle(forReadingFrom: url) else {
            throw QuotaFailure.authenticationRequired
        }
        defer { try? input.close() }
        var metadata = stat()
        guard fstat(input.fileDescriptor, &metadata) == 0, Self.permitsMode(metadata.st_mode) else {
            throw QuotaFailure.authenticationRequired
        }
        let length = MemoryLayout<UInt32>.size
        guard let prefix = try? input.read(upToCount: length), prefix.count == length else {
            throw QuotaFailure.authenticationRequired
        }
        let header = prefix.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        guard Self.nativeHeaders.contains(header) else { throw QuotaFailure.authenticationRequired }
        return QuotaExecutableStamp(
            device: device,
            inode: inode,
            size: size,
            modified: modified
        )
    }

    private static func signature(
        _ url: URL,
        requirement: Data?
    ) throws -> (codeID: Data, requirement: Data) {
        var expected: SecRequirement?
        if let requirement {
            guard
                SecRequirementCreateWithData(requirement as CFData, SecCSFlags(), &expected)
                    == errSecSuccess
            else {
                throw QuotaFailure.authenticationRequired
            }
        }
        var code: SecStaticCode?
        let attributes = [kSecCodeAttributeArchitecture as String: "arm64"] as CFDictionary
        let status = SecStaticCodeCreateWithPathAndAttributes(
            url as CFURL,
            SecCSFlags(),
            attributes,
            &code
        )
        guard status == errSecSuccess, let code,
            SecStaticCodeCheckValidity(code, Self.validationFlags, expected) == errSecSuccess
        else { throw QuotaFailure.authenticationRequired }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(), &information) == errSecSuccess,
            let dictionary = information as? [String: Any],
            let uniqueID = dictionary[kSecCodeInfoUnique as String] as? Data
        else { throw QuotaFailure.authenticationRequired }
        var designated: SecRequirement?
        var data: CFData?
        guard SecCodeCopyDesignatedRequirement(code, SecCSFlags(), &designated) == errSecSuccess,
            let designated,
            SecRequirementCopyData(designated, SecCSFlags(), &data) == errSecSuccess, let data
        else { throw QuotaFailure.authenticationRequired }
        return (uniqueID, data as Data)
    }
    func revalidate(maximumBytes: Int) throws {
        try Task.checkCancellation()
        guard self.selectionURL.resolvingSymlinksInPath().standardizedFileURL == self.url,
            self.stamp == (try Self.snapshot(self.url, maximumBytes: maximumBytes))
        else {
            throw QuotaFailure.authenticationRequired
        }
        let identity = try Self.signature(self.url, requirement: self.requirement)
        guard identity.codeID == self.codeID,
            self.stamp == (try Self.snapshot(self.url, maximumBytes: maximumBytes))
        else { throw QuotaFailure.authenticationRequired }
        try Task.checkCancellation()
    }
}
