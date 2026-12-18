// PocketBox: in-app log and debug screen (logs, latency, fps).

import UIKit

@objc(PocketBoxLog)
final class PocketBoxLog: NSObject {
    private static let queue = DispatchQueue(label: "pocketbox.log", qos: .utility)
    private static var lines: [String] = []
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()
    private static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let file = documents.appendingPathComponent("PocketBox.log")
    static let previousFile = documents.appendingPathComponent("PocketBox.previous.log")
    static let crashFile = documents.appendingPathComponent("PocketBox.crash.txt")
    // One file per launch plus the one before it, so logs cannot grow without limit
    // and the log of a run that crashed is still there on the next start.
    private static let handle: FileHandle? = {
        try? FileManager.default.removeItem(at: previousFile)
        try? FileManager.default.moveItem(at: file, to: previousFile)
        FileManager.default.createFile(atPath: file.path, contents: nil,
                                       attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return try? FileHandle(forWritingTo: file)
    }()

    @objc(add:)
    static func add(_ message: String) {
        let now = Date()
        queue.async {
            let line = formatter.string(from: now) + " " + message
            lines.append(line)
            if lines.count > 1000 { lines.removeFirst(lines.count - 800) }
            handle?.write((line + "\n").data(using: .utf8) ?? Data())
        }
    }

    static var text: String { queue.sync { lines.joined(separator: "\n") } }

    /// Like add, but on disk before it returns: for steps that may be the last thing the app does.
    @objc(mark:)
    static func mark(_ message: String) {
        add(message)
        queue.sync { handle?.synchronizeFile() }
    }

    /// The crash report and the log tail of the previous run, when there are any.
    static var previousRunText: String {
        var parts: [String] = []
        if let crash = try? String(contentsOf: crashFile, encoding: .utf8) {
            parts.append("=== LAST CRASH ===\n" + crash)
        }
        if let previous = try? String(contentsOf: previousFile, encoding: .utf8) {
            let tail = previous.split(separator: "\n").suffix(60).joined(separator: "\n")
            parts.append("=== END OF PREVIOUS RUN ===\n" + tail)
        }
        return parts.isEmpty ? "" : parts.joined(separator: "\n") + "\n=== THIS RUN ===\n"
    }

    // Called while the process is dying: write at once, without the queue.
    private static func recordCrash(_ report: String) {
        let stamp = formatter.string(from: Date())
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let text = "\(stamp) PocketBox \(version)\n\(report)\n"
        FileHandle.standardError.write(text.data(using: .utf8) ?? Data())
        try? text.write(to: crashFile, atomically: false, encoding: .utf8)
    }

    private static var statsTimer: Timer?

    /// Writes fps, bitrate and latency to the log every 15 seconds while a stream runs.
    private static func startStreamStats() {
        statsTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
            guard let stats = StreamFrameViewController.sharedInstance()?.pocketBoxStats() else { return }
            add("Stats: " + stats.replacingOccurrences(of: "\n", with: " | "))
        }
    }

    /// Saves why the app died, so that the Debug screen can show it after the next start.
    @objc static func installCrashCapture() {
        _ = handle // rotate the logs before anything is written
        startStreamStats()
        NSSetUncaughtExceptionHandler { exception in
            PocketBoxLog.recordCrash("Exception \(exception.name.rawValue): \(exception.reason ?? "")\n"
                + exception.callStackSymbols.joined(separator: "\n"))
        }
        for number in [SIGABRT, SIGILL, SIGSEGV, SIGBUS, SIGTRAP, SIGFPE] {
            signal(number) { number in
                signal(number, SIG_DFL)
                PocketBoxLog.recordCrash("Signal \(number)\n" + Thread.callStackSymbols.joined(separator: "\n"))
                raise(number)
            }
        }
    }
}

/// Starts a stream of "Dante's Inferno" from a PC that does not exist, so that an automated
/// run can prove that the control layout loads. Only runs with the -PocketBoxSelfTest argument.
@objc(PocketBoxSelfTest)
final class PocketBoxSelfTest: NSObject {
    @objc static func runIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-PocketBoxSelfTest") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            guard let root = UIApplication.shared.windows.first?.rootViewController,
                  let main = find(MainFrameViewController.self, in: root) else {
                PocketBoxLog.add("SELFTEST FAIL no main screen")
                return
            }
            let host = TemporaryHost()
            host.name = "selftest"
            host.uuid = "selftest"
            host.activeAddress = "127.0.0.1"
            host.address = "127.0.0.1"
            host.httpsPort = 47984
            let app = TemporaryApp()
            app.id = "1"
            app.name = "Dante's Inferno"
            app.host = host
            PocketBoxLog.add("SELFTEST launching")
            main.perform(NSSelectorFromString("launchApp:"), with: app)
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                let labels = OnScreenWidgetView.mapping.values.map { $0.cmdString }.sorted().joined(separator: ",")
                let ok = OnScreenWidgetView.mapping.count >= 10
                PocketBoxLog.add("SELFTEST \(ok ? "PASS" : "FAIL") widgets=\(OnScreenWidgetView.mapping.count) \(labels)")
            }
        }
    }

    private static func find<T: UIViewController>(_ type: T.Type, in controller: UIViewController) -> T? {
        if let match = controller as? T { return match }
        let next = controller.children + [controller.presentedViewController].compactMap { $0 }
        for child in next {
            if let match = find(type, in: child) { return match }
        }
        return nil
    }
}

@objc(PocketBoxDebugViewController)
final class PocketBoxDebugViewController: UIViewController {
    private let stats = UILabel()
    private let log = UITextView()
    private var timer: Timer?

    @objc(presentFrom:)
    static func present(from presenter: UIViewController) {
        let debug = PocketBoxDebugViewController()
        // Over-screen keeps the stream view in the window, so the stream goes on.
        debug.modalPresentationStyle = .overFullScreen
        presenter.present(debug, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor.black.withAlphaComponent(0.88)

        stats.numberOfLines = 0
        stats.textColor = .white
        // Follow the text size chosen in iOS Settings
        stats.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 13, weight: .medium))
        stats.adjustsFontForContentSizeCategory = true
        log.isEditable = false
        log.backgroundColor = .clear
        log.textColor = .lightGray
        log.textColor = UIColor(white: 0.85, alpha: 1)
        log.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .monospacedSystemFont(ofSize: 11, weight: .regular))
        log.adjustsFontForContentSizeCategory = true
        log.accessibilityLabel = "Log"

        let buttons = UIStackView(arrangedSubviews: [
            button("Share log", #selector(share)), UIView(), button("Close", #selector(close)),
        ])
        let stack = UIStackView(arrangedSubviews: [buttons, stats, log])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
        ])
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
    }

    private func button(_ title: String, _ action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func refresh() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let live = StreamFrameViewController.sharedInstance()?.pocketBoxStats()
        stats.text = "PocketBox \(version), iOS \(UIDevice.current.systemVersion)\n"
            + (live ?? "No stream running. FPS and latency show here during a stream.")
        let text = PocketBoxLog.previousRunText + PocketBoxLog.text
        guard log.text != text, !log.isDragging, !log.isDecelerating else { return }
        log.text = text
        // A crash report sits at the top, so stay there when one exists
        guard PocketBoxLog.previousRunText.isEmpty else { return }
        log.scrollRangeToVisible(NSRange(location: (text as NSString).length, length: 0))
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func share(_ sender: UIButton) {
        // One file with the last crash, the end of the previous run and this run
        let report = FileManager.default.temporaryDirectory.appendingPathComponent("PocketBox-report.txt")
        let header = stats.text ?? ""
        let body = PocketBoxLog.previousRunText.isEmpty
            ? "(no crash report and no previous run on file)\n" + PocketBoxLog.text
            : PocketBoxLog.previousRunText + PocketBoxLog.text
        try? (header + "\n\n" + body).write(to: report, atomically: true, encoding: .utf8)
        let sheet = UIActivityViewController(activityItems: [report], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = sender
        present(sheet, animated: true)
    }
}

/// The stream settings PocketBox is built around: 16:9 720p at 60 fps, as the games render.
@objc(PocketBoxDefaults)
final class PocketBoxDefaults: NSObject {
    /// Enough for 720p60 HEVC with fast motion, low enough for a PC that is itself on Wi-Fi.
    static let bitrateKbps = 12000
    // Bump the number to push new values to installed copies once. Later changes in Settings stay.
    private static let marker = "PocketBox.streamDefaults.v2"

    @objc static func applyIfNeeded() {
        // Dark by default, once: it suits a game app and the user can change it in Settings.
        if !UserDefaults.standard.bool(forKey: "PocketBox.darkTheme.v1") {
            let data = DataManager()
            data.retrieveSettings()?.appTheme = NSNumber(value: UIUserInterfaceStyle.dark.rawValue)
            data.saveDataSynchronously()
            UserDefaults.standard.set(true, forKey: "PocketBox.darkTheme.v1")
        }
        // Small fps / bitrate / latency line at the top of the stream, on by default, once.
        // Menu, "stats overlay" switches it off.
        if !UserDefaults.standard.bool(forKey: "PocketBox.statsOverlay.v1") {
            let data = DataManager()
            if let settings = data.retrieveSettings() {
                settings.statsOverlayEnabled = true
                settings.statsOverlayLevel = 1 // the one-line version
                data.saveDataSynchronously()
            }
            UserDefaults.standard.set(true, forKey: "PocketBox.statsOverlay.v1")
        }
        guard !UserDefaults.standard.bool(forKey: marker) else { return }
        let data = DataManager()
        guard let settings = data.retrieveSettings() else { return }
        let before = "\(settings.width ?? 0)x\(settings.height ?? 0) at \(settings.framerate ?? 0) fps, \(settings.bitrate ?? 0) kbps"
        settings.framerate = 60
        settings.resolutionSelected = 0 // the 1280x720 entry; "full screen" is not 16:9
        settings.width = 1280
        settings.height = 720
        settings.bitrate = NSNumber(value: bitrateKbps)
        data.saveDataSynchronously()
        UserDefaults.standard.set(true, forKey: marker)
        PocketBoxLog.add("Stream settings were \(before), now 1280x720 at 60 fps, \(bitrateKbps) kbps")
    }
}
