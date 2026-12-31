import AppKit

enum UpdateState: Equatable {
    case none
    case available(version: String, downloadURL: URL)
    case downloading(progress: Double)
    case ready(localURL: URL)
}

final class UpdateService: ObservableObject {
    static let shared = UpdateService()
    private init() {}

    private let repoAPI = "https://api.github.com/repos/theDanButuc/Claude-Usage-Monitor/releases/latest"

    @Published var updateState: UpdateState = .none

    func checkForUpdates() {
        guard let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else { return }
        // Local builds (scripts/build.sh without --version, or Xcode) carry a
        // "-dev" version. They are not installs of a release, so don't offer to
        // replace them with one.
        guard !currentVersion.contains("-dev") else { return }

        // The app was replaced while running (e.g. by Homebrew): start the new
        // version instead of offering the same update again.
        if let installed = Self.installedVersion, installed != currentVersion {
            quitAndRelaunch(replacing: currentVersion)
            return
        }

        var request = URLRequest(url: URL(string: repoAPI)!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard
                let self,
                let data,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let tag  = json["tag_name"] as? String
            else { return }

            let latest = tag.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
            guard latest.compare(currentVersion, options: .numeric) == .orderedDescending else { return }

            let downloadURL: URL? = (json["assets"] as? [[String: Any]])?.first
                .flatMap { $0["browser_download_url"] as? String }
                .flatMap { URL(string: $0) }

            DispatchQueue.main.async {
                switch self.updateState {
                case .downloading, .ready:
                    break // don't interrupt an in-progress download
                default:
                    if let url = downloadURL {
                        self.updateState = .available(version: latest, downloadURL: url)
                    }
                }
            }
        }.resume()
    }

    // MARK: - Install

    /// Opens the DMG and quits: Finder refuses to replace an app that is running.
    /// The new version starts by itself once it has been copied.
    func install(from localURL: URL) {
        guard let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              NSWorkspace.shared.open(localURL) else { return }
        quitAndRelaunch(replacing: currentVersion)
    }

    /// Version of the app on disk. `Bundle.main` keeps the one that was launched.
    private static var installedVersion: String? {
        let plist = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
        return NSDictionary(contentsOf: plist)?["CFBundleShortVersionString"] as? String
    }

    /// Waits for this process to quit and for another, completely copied version
    /// to be in its place, then opens it. After 10 minutes it opens whatever is
    /// there, so cancelling the install doesn't leave the user without the app.
    private static let relaunchScript = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        i=0
        while [ $i -lt 600 ]; do
            v=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$2/Contents/Info.plist" 2>/dev/null)
            [ -n "$v" ] && [ "$v" != "$3" ] && /usr/bin/codesign --verify "$2" 2>/dev/null && break
            sleep 1
            i=$((i + 1))
        done
        /usr/bin/open "$2"
        """

    private func quitAndRelaunch(replacing version: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", Self.relaunchScript, "relaunch",
                             "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath, version]
        do { try process.run() } catch {
            NSLog("[UpdateService] Relaunch failed: %@", error.localizedDescription)
            return   // keep running rather than quit with nothing to restart us
        }
        NSApp.terminate(nil)
    }

    // MARK: - Download

    func downloadUpdate(from url: URL) {
        guard case .available(let version, _) = updateState else { return }
        updateState = .downloading(progress: 0)

        let task = URLSession.shared.downloadTask(with: url) { [weak self] tempURL, _, error in
            guard let self else { return }
            if let error = error {
                NSLog("[UpdateService] Download failed: %@", error.localizedDescription)
                DispatchQueue.main.async {
                    self.updateState = .available(version: version, downloadURL: url)
                }
                return
            }
            guard let tempURL else { return }
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("ClaudeUsageMonitor-\(version).dmg")
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: tempURL, to: dest)
                DispatchQueue.main.async { self.updateState = .ready(localURL: dest) }
            } catch {
                NSLog("[UpdateService] Move failed: %@", error.localizedDescription)
                DispatchQueue.main.async { self.updateState = .available(version: version, downloadURL: url) }
            }
        }

        let observation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            DispatchQueue.main.async { self?.updateState = .downloading(progress: progress.fractionCompleted) }
        }
        objc_setAssociatedObject(task, "progressObs", observation, .OBJC_ASSOCIATION_RETAIN)

        task.resume()
    }
}
