import Darwin
import Foundation

final class QuotaOwnedChild {
    private var identifier: pid_t?
    private var status: Int32?

    var isRunning: Bool {
        guard let identifier = self.identifier else {
            return false
        }
        var result: Int32 = 0
        var waited: pid_t
        repeat { waited = waitpid(identifier, &result, WNOHANG) } while waited < 0 && errno == EINTR
        if waited == identifier {
            self.identifier = nil
            self.status = result
        } else if waited < 0, errno != EINTR {
            self.identifier = nil
        }
        return self.identifier != nil
    }

    var succeeded: Bool { self.status == 0 }

    init(executable: URL, arguments: [String], directory: URL, descriptors: [Int32]) throws {
        var actions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw QuotaFailure.unsupported }
        defer { posix_spawn_file_actions_destroy(&actions) }
        try Self.configure(&actions, directory: directory, descriptors: descriptors)
        var attributes: posix_spawnattr_t?
        guard posix_spawnattr_init(&attributes) == 0 else { throw QuotaFailure.unsupported }
        defer { posix_spawnattr_destroy(&attributes) }
        guard posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)) == 0 else {
            throw QuotaFailure.unsupported
        }
        let environment = [
            "HOME=" + FileManager.default.homeDirectoryForCurrentUser.path,
            "PATH=/usr/bin:/bin", "LANG=C", "LC_ALL=C",
            "TMPDIR=" + FileManager.default.temporaryDirectory.path,
        ]
        let parameters = ([executable.path] + arguments).map { strdup($0) } + [nil]
        let variables = environment.map { strdup($0) } + [nil]
        defer {
            for parameter in parameters { free(parameter) }
            for variable in variables { free(variable) }
        }
        guard parameters.dropLast().allSatisfy({ $0 != nil }),
            variables.dropLast().allSatisfy({ $0 != nil })
        else { throw QuotaFailure.unsupported }
        var child: pid_t = 0
        let result = posix_spawn(
            &child,
            executable.path,
            &actions,
            &attributes,
            parameters,
            variables
        )
        guard result == 0, child > 0 else { throw QuotaFailure.unsupported }
        self.identifier = child
    }

    private static func configure(
        _ actions: inout posix_spawn_file_actions_t?,
        directory: URL,
        descriptors: [Int32]
    ) throws {
        guard descriptors.count == Int(STDERR_FILENO) + 1 else { throw QuotaFailure.unsupported }
        for (index, descriptor) in descriptors.enumerated() {
            guard posix_spawn_file_actions_adddup2(&actions, descriptor, Int32(index)) == 0 else {
                throw QuotaFailure.unsupported
            }
        }
        let result: Int32
        if #available(macOS 26, *) {
            result = posix_spawn_file_actions_addchdir(&actions, directory.path)
        } else {
            result = posix_spawn_file_actions_addchdir_np(&actions, directory.path)
        }
        guard result == 0 else { throw QuotaFailure.unsupported }
    }

    func close(policy: QuotaProcessPolicy) {
        self.signal(SIGTERM)
        let deadline = ContinuousClock.now.advanced(by: policy.terminationGrace)
        while self.isRunning, ContinuousClock.now < deadline {
            _ = Darwin.poll(nil, 0, policy.readinessMilliseconds)
        }
        self.signal(SIGKILL)
        let reapDeadline = ContinuousClock.now.advanced(by: policy.terminationGrace)
        while self.isRunning, ContinuousClock.now < reapDeadline {
            _ = Darwin.poll(nil, 0, policy.readinessMilliseconds)
        }
        guard let identifier = self.identifier else {
            return
        }
        self.identifier = nil
        DispatchQueue.global(qos: .utility).async {
            var result: Int32 = 0
            while waitpid(identifier, &result, 0) < 0, errno == EINTR { continue }
        }
    }

    private func signal(_ value: Int32) {
        guard self.isRunning, let identifier = self.identifier else {
            return
        }
        _ = Darwin.kill(identifier, value)
    }
}
