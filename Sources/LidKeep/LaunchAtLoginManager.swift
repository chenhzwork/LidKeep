import Foundation

final class LaunchAtLoginManager {
    static let shared = LaunchAtLoginManager()

    private let label = "com.lidkeep.app"
    private let defaultAppExecutable = "/Applications/LidKeep.app/Contents/MacOS/LidKeep"

    private var agentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    private init() {}

    var isEnabled: Bool {
        FileManager.default.fileExists(atPath: agentURL.path)
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        enabled ? installAgent() : removeAgent()
    }

    private func executablePath() -> String {
        if let bundleExec = Bundle.main.executablePath,
           bundleExec.hasPrefix("/Applications/") {
            return bundleExec
        }
        if FileManager.default.isExecutableFile(atPath: defaultAppExecutable) {
            return defaultAppExecutable
        }
        return Bundle.main.executablePath ?? defaultAppExecutable
    }

    private func installAgent() -> Bool {
        let dir = agentURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [executablePath()],
                "RunAtLoad": true,
                "KeepAlive": false,
                "ProcessType": "Interactive"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: agentURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func removeAgent() -> Bool {
        guard FileManager.default.fileExists(atPath: agentURL.path) else { return true }
        do {
            try FileManager.default.removeItem(at: agentURL)
            return true
        } catch {
            return false
        }
    }
}
