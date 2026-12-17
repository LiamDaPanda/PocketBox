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
    static let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PocketBox.log")
    // One file per launch, so it cannot grow without limit across sessions.
    private static let handle: FileHandle? = {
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
        stats.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        log.isEditable = false
        log.backgroundColor = .clear
        log.textColor = .lightGray
        log.font = .monospacedSystemFont(ofSize: 10, weight: .regular)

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
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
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
        let text = PocketBoxLog.text
        guard log.text != text, !log.isDragging, !log.isDecelerating else { return }
        log.text = text
        log.scrollRangeToVisible(NSRange(location: (text as NSString).length, length: 0))
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func share(_ sender: UIButton) {
        let sheet = UIActivityViewController(activityItems: [PocketBoxLog.file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = sender
        present(sheet, animated: true)
    }
}
