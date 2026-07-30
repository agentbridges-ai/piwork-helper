import Foundation

struct HelperPaths: Sendable {
    let socketPath: String
    let stagingRoot: String

    static func current(environment: [String: String] = ProcessInfo.processInfo.environment) -> HelperPaths {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return HelperPaths(
            socketPath: environment["PIWORK_HELPER_SOCKET"]
                ?? "\(home)/.piwork/run/native-helper.sock",
            stagingRoot: environment["PIWORK_HELPER_STAGING_ROOT"]
                ?? "\(home)/.piwork/helper/staging"
        )
    }

    func prepare() throws {
        try createPrivateDirectory(URL(fileURLWithPath: socketPath).deletingLastPathComponent().path)
        try createPrivateDirectory(stagingRoot)
    }

    func validateManagedFile(_ path: String) throws -> URL {
        let root = URL(fileURLWithPath: stagingRoot, isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let candidate = URL(fileURLWithPath: path, isDirectory: false)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let prefix = root.path.hasSuffix("/") ? root.path : "\(root.path)/"
        guard candidate.path.hasPrefix(prefix) else {
            throw HelperProtocolError.invalidRequest(
                "Native helper accepts only Piwork-managed files."
            )
        }
        var isDirectory: ObjCBool = false
        guard
            FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
            !isDirectory.boolValue
        else {
            throw HelperProtocolError.invalidRequest("Managed file is missing.")
        }
        return candidate
    }

    private func createPrivateDirectory(_ path: String) throws {
        try FileManager.default.createDirectory(
            atPath: path,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
    }
}
