import Darwin
import Foundation

final class QuotaProcessSession {
    private let child: QuotaOwnedChild
    private let input = Pipe()
    private let output = Pipe()
    private let diagnostics = Pipe()
    private let budget: QuotaProcessBudget
    private var pending = Data()
    private var outputEnded = false
    private var diagnosticsEnded = false
    private var inputClosed = false

    init(
        executable: TrustedQuotaExecutable,
        arguments: [String],
        directory: URL,
        budget: QuotaProcessBudget
    ) throws {
        self.budget = budget
        try budget.check()
        try executable.revalidate(maximumBytes: budget.policy.maximumExecutableBytes)
        try Self.prepareDescriptors([
            self.input.fileHandleForWriting.fileDescriptor,
            self.output.fileHandleForReading.fileDescriptor,
            self.diagnostics.fileHandleForReading.fileDescriptor,
        ])
        try budget.check()
        self.child = try QuotaOwnedChild(
            executable: executable.url,
            arguments: arguments,
            directory: directory,
            descriptors: [
                self.input.fileHandleForReading.fileDescriptor,
                self.output.fileHandleForWriting.fileDescriptor,
                self.diagnostics.fileHandleForWriting.fileDescriptor,
            ]
        )
        try? self.input.fileHandleForReading.close()
        try? self.output.fileHandleForWriting.close()
        try? self.diagnostics.fileHandleForWriting.close()
    }

    private static func prepareDescriptors(_ descriptors: [Int32]) throws {
        for descriptor in descriptors {
            let flags = fcntl(descriptor, F_GETFL)
            guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) == 0 else {
                throw QuotaFailure.unsupported
            }
        }
        guard fcntl(descriptors[0], F_SETNOSIGPIPE, 1) == 0 else {
            throw QuotaFailure.unsupported
        }
    }

    func send(_ data: Data) throws {
        guard !self.inputClosed, data.count <= self.budget.policy.maximumFrameBytes else {
            throw QuotaFailure.invalidResponse
        }
        var offset = 0
        while offset < data.count {
            try self.budget.check()
            let count = data.withUnsafeBytes { bytes in
                Darwin.write(
                    self.input.fileHandleForWriting.fileDescriptor,
                    bytes.baseAddress?.advanced(by: offset),
                    data.count - offset
                )
            }
            if count > 0 {
                offset += count
            } else if count < 0, errno == EAGAIN || errno == EINTR {
                try self.pump()
            } else {
                throw QuotaFailure.invalidResponse
            }
        }
    }

    func line() throws -> Data {
        while true {
            try self.budget.check()
            if let end = self.pending.firstIndex(of: UInt8(ascii: "\n")) {
                guard end <= self.budget.policy.maximumFrameBytes else {
                    throw QuotaFailure.invalidResponse
                }
                let line = Data(self.pending[..<end])
                self.pending.removeSubrange(...end)
                try self.budget.frame()
                return line
            }
            guard !self.outputEnded,
                self.pending.count <= self.budget.policy.maximumFrameBytes
            else { throw QuotaFailure.invalidResponse }
            try self.pump()
        }
    }

    func document() throws -> Data {
        self.closeInput()
        try self.finish()
        return self.pending
    }

    func finish() throws {
        self.closeInput()
        while self.child.isRunning || !self.outputEnded || !self.diagnosticsEnded {
            try self.budget.check()
            try self.pump()
        }
        guard self.child.succeeded else {
            throw QuotaFailure.invalidResponse
        }
    }

    func close() {
        self.closeInput()
        self.child.close(policy: self.budget.policy)
        try? self.output.fileHandleForReading.close()
        try? self.diagnostics.fileHandleForReading.close()
    }

    private func pump() throws {
        try self.budget.check()
        var descriptors = [
            pollfd(
                fd: self.outputEnded ? -1 : self.output.fileHandleForReading.fileDescriptor,
                events: Int16(POLLIN),
                revents: 0
            ),
            pollfd(
                fd: self.diagnosticsEnded
                    ? -1 : self.diagnostics.fileHandleForReading.fileDescriptor,
                events: Int16(POLLIN),
                revents: 0
            ),
        ]
        let ready = Darwin.poll(
            &descriptors,
            nfds_t(descriptors.count),
            self.budget.policy.readinessMilliseconds
        )
        guard ready >= 0 || errno == EINTR else { throw QuotaFailure.invalidResponse }
        for index in descriptors.indices where descriptors[index].revents != 0 {
            let descriptor = descriptors[index]
            guard descriptor.revents & Int16(POLLERR | POLLNVAL) == 0 else {
                throw QuotaFailure.invalidResponse
            }
            try self.receive(descriptor.fd, isOutput: index == 0)
        }
    }

    private func receive(_ descriptor: Int32, isOutput: Bool) throws {
        var bytes = [UInt8](repeating: 0, count: self.budget.policy.readBytes)
        let count = Darwin.read(descriptor, &bytes, bytes.count)
        if count > 0 {
            try self.budget.consume(count)
            if isOutput { self.pending.append(contentsOf: bytes.prefix(count)) }
        } else if count == 0 {
            if isOutput { self.outputEnded = true } else { self.diagnosticsEnded = true }
        } else if errno != EAGAIN, errno != EINTR {
            throw QuotaFailure.invalidResponse
        }
    }

    private func closeInput() {
        guard !self.inputClosed else {
            return
        }
        self.inputClosed = true
        try? self.input.fileHandleForWriting.close()
    }

    deinit { self.close() }
}
