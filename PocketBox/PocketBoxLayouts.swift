// PocketBox: per-game control layouts stored as JSON.
// Bundled presets live in PocketBox/Layouts/*.layout.json. A layout edited on the
// phone is written to Documents/Layouts/<game>.json and wins over the bundled one.

import UIKit

@objc(PocketBoxLayouts)
final class PocketBoxLayouts: NSObject {
    // v2: layouts built by 1.0.12 and older can hold infinite sizes, so they are rebuilt once
    private static let signaturesKey = "PocketBox.layoutSignatures.v3"
    private static let referenceHeight: CGFloat = 390

    static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Layouts", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func userFile(_ game: String) -> URL {
        let safe = game.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "_")
        return folder.appendingPathComponent(safe + ".json")
    }

    private static func parse(_ data: Data) -> [String: Any]? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              json["controls"] is [[String: Any]] else { return nil }
        return json
    }

    private static func layoutData(for game: String) -> Data? {
        if let data = try? Data(contentsOf: userFile(game)) {
            if parse(data) != nil { return data }
            PocketBoxLog.add("Layout file for \(game) is not valid JSON, using the bundled preset")
        }
        let key = game.lowercased().replacingOccurrences(of: "’", with: "'")
        var fallback: Data?
        for url in Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        where url.lastPathComponent.hasSuffix(".layout.json") {
            guard let data = try? Data(contentsOf: url), let json = parse(data) else { continue }
            if json["game"] as? String == "default" { fallback = data }
            if (json["match"] as? [String] ?? []).contains(where: { key.contains($0) }) { return data }
        }
        return fallback
    }

    /// Selects (and builds when needed) the control profile for a Sunshine app.
    @objc(selectForGame:)
    static func select(game: String?) {
        PocketBoxLog.mark("Layout: select for \(game ?? "nil")")
        let manager = OSCProfilesManager.sharedManager(.zero)
        _ = manager.getSelectedProfile() // imports the stock profiles on first run
        PocketBoxLog.mark("Layout: stock profiles ready")
        guard let game, !game.isEmpty, game != "Desktop", let data = layoutData(for: game), let json = parse(data) else {
            manager.setProfileToSelected(0)
            return
        }
        var signatures = UserDefaults.standard.dictionary(forKey: signaturesKey) as? [String: String] ?? [:]
        let signature = data.stableHash
        if signatures[game] != signature || !manager.profileNameAlreadyExist(game) {
            PocketBoxLog.mark("Layout: building profile")
            guard let profile = makeProfile(game: game, json: json, manager: manager) else { return }
            PocketBoxLog.mark("Layout: profile built with \(profile.buttonStatesEncoded.count) controls")
            let profiles = manager.getAllProfiles()
            if let index = manager.getIndex(byName: game) {
                profiles.replaceObject(at: Int(index), with: profile)
            } else {
                profiles.add(profile)
            }
            manager.persistProfileOrder(profiles)
            PocketBoxLog.mark("Layout: profile stored")
            signatures[game] = signature
            UserDefaults.standard.set(signatures, forKey: signaturesKey)
            PocketBoxLog.add("Loaded layout for \(game)")
        }
        if let index = manager.getIndex(byName: game) { manager.setProfileToSelected(index) }
        PocketBoxLog.mark("Layout: selected \(manager.getSelectedProfile().name)")
    }

    /// Writes an edited profile back to Documents/Layouts.
    static func export(_ profile: OSCProfile) {
        var signatures = UserDefaults.standard.dictionary(forKey: signaturesKey) as? [String: String] ?? [:]
        guard signatures[profile.name] != nil else { return } // not a game layout
        let manager = OSCProfilesManager.sharedManager(.zero)
        let controls: [[String: Any]] = profile.buttonStatesEncoded.compactMap { item in
            guard let data = item as? Data else { return nil }
            let state = manager.unarchiveButtonStateEncoded(data)
            guard state.widgetType == 1 else { return nil }
            var control: [String: Any] = [
                "cmd": state.name, "label": state.alias,
                "pos": [Double(state.position.x), Double(state.position.y)],
            ]
            for key in stateDefaults.keys { control[key] = state.value(forKey: key) }
            return control
        }
        let json: [String: Any] = ["game": profile.name, "controls": controls]
        do {
            let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: userFile(profile.name), options: .atomic)
            signatures[profile.name] = data.stableHash
            UserDefaults.standard.set(signatures, forKey: signaturesKey)
            PocketBoxLog.add("Saved layout for \(profile.name)")
        } catch {
            PocketBoxLog.add("Could not save layout for \(profile.name): \(error)")
        }
    }

    // Every value here can also be set per control in the JSON, under the same name.
    private static let stateDefaults: [String: Any] = [
        "widthFactor": 1.0, "heightFactor": 1.0, "widgetShape": "square", "buttonMode": 2,
        "gamingWidgetStyle": 1, "componentSizeFactor": 1.9, "touchPointAnchored": false,
        "sensitivityFactorX": 0.55, "sensitivityFactorY": 0.55, "slideThreshold": 6.0,
        "decelerationRateX": 0.5, "decelerationRateY": 0.5, "stickIndicatorOffset": 95.0, "minStickOffset": 0.0,
        "backgroundAlpha": 0.62, "labelAlpha": 1.0, "borderAlpha": -0.4, "highlightAlpha": 0.9, // negative border alpha = light border
        "borderWidth": 1.5, "highlightSizeFactor": 1.0,
        "vibrationStyle": 1, "autoTapInterval": 45, "autoTapRepeats": 0,
        "bulkMoveEnabled": true, "animatesTransition": true, "dockedAlpha": 0.2,
        "yawFactor": 1.0, "pitchFactor": 1.0, "rollFactor": 1.0, "walkModeThreshold": 16383.0,
        "sprintKeyThreshold": 0.6, "walkKeyThreshold": 0.08,
    ]

    private static func makeProfile(game: String, json: [String: Any], manager: OSCProfilesManager) -> OSCProfile? {
        let profiles = manager.getAllProfiles().compactMap { $0 as? OSCProfile }
        guard let base = profiles.first(where: { $0.name == game }) ?? profiles.first,
              let profile = base.mutableCopy() as? OSCProfile else { return nil }

        // Inside LiveContainer the first window can have no size, so measure the screen
        // itself and take the insets from whichever window reports the largest ones.
        let size = UIScreen.main.bounds.size
        // Streams are landscape, whatever the current orientation is.
        let screen = CGSize(width: max(size.width, size.height), height: min(size.width, size.height))
        guard screen.width > 0, screen.height > 0 else {
            PocketBoxLog.mark("Layout: no screen size, keeping the stock controls")
            return nil
        }
        let windows = UIApplication.shared.windows.filter { $0.bounds.width > 0 && $0.bounds.height > 0 }
        let landscape = windows.contains { $0.bounds.width > $0.bounds.height }
        let reported = windows.map { $0.safeAreaInsets.bottom }.max() ?? 0
        // In landscape the home bar needs 21 pt. In portrait iOS reports 34 pt for the same bar.
        // No usable window at all: assume a home bar on every phone taller than the home-button models.
        let bottomInset: CGFloat = windows.isEmpty ? (screen.width >= 812 ? 21 : 0)
            : reported <= 0 ? 0 : (landscape ? reported : min(reported, 21))
        PocketBoxLog.mark("Layout: screen \(Int(screen.width))x\(Int(screen.height)), bottom inset \(Int(bottomInset))")

        let states = NSMutableArray()
        for (index, control) in (json["controls"] as? [[String: Any]] ?? []).enumerated() {
            guard let state = makeState(control, sequence: Int16(index), screen: screen, bottomInset: bottomInset),
                  let data = try? NSKeyedArchiver.archivedData(withRootObject: state, requiringSecureCoding: true)
            else {
                PocketBoxLog.add("Skipped control \(index) of \(game)")
                continue
            }
            states.add(data)
        }
        profile.name = game
        profile.isSelected = false
        profile.buttonStatesEncoded = states
        profile.layoutOrientation = .landscape
        profile.embedWithDefaultLayout = false
        profile.gamepadOverlayEnabled = false
        profile.unfoldedExclusiveFolderSequence = -1
        profile.postExclusiveUnfoldedSequences = []
        profile.normalizedStreamViewOffset = .zero // video centred, full height
        profile.streamViewScale = 1
        profile.touchMode = Int32(TouchMode.disabled.rawValue) // touches beside the controls must not move the PC mouse
        return profile
    }

    private static func makeState(_ control: [String: Any], sequence: Int16, screen: CGSize, bottomInset: CGFloat) -> OnScreenButtonState? {
        func number(_ key: String) -> CGFloat? { (control[key] as? NSNumber).map { CGFloat($0.doubleValue) } }
        guard let cmd = control["cmd"] as? String, !cmd.isEmpty else { return nil }
        PocketBoxLog.mark("Layout: control \(cmd)")

        var values = stateDefaults
        var position = CGPoint.zero
        if let pos = control["pos"] as? [NSNumber], pos.count == 2 {
            position = CGPoint(x: pos[0].doubleValue, y: pos[1].doubleValue)
        } else {
            let scale = min(max(screen.height / referenceHeight, 0.9), 1.3)
            let left = number("left").map { $0 * scale }
            let right = number("right").map { $0 * scale }
            let top = number("top").map { $0 * scale }
            let bottom = number("bottom").map { $0 * scale + bottomInset }
            let width = (number("d") ?? number("w")).map { $0 * scale } ?? (screen.width - (left ?? 0) - (right ?? 0))
            let height = (number("d") ?? number("h")).map { $0 * scale } ?? (screen.height - (top ?? 0) - (bottom ?? 0))
            guard width > 0, height > 0 else { return nil }
            let x = left ?? (screen.width - (right ?? 0) - width)
            let y = top ?? (screen.height - (bottom ?? 0) - height)
            position = CGPoint(x: (x + width / 2) / screen.width, y: (y + height / 2) / screen.height)
            // The widget code stores sizes as 1/10000 of the long screen side.
            values["widthFactor"] = width / screen.width * 10000
            values["heightFactor"] = height / screen.width * 10000
            if control["d"] != nil { values["widgetShape"] = "round" }
            if let alpha = number("alpha") { values["backgroundAlpha"] = alpha }
            if let sensitivity = number("sensitivity") {
                values["sensitivityFactorX"] = sensitivity
                values["sensitivityFactorY"] = sensitivity
            }
            values["touchPointAnchored"] = control["floating"] as? Bool ?? false
            if cmd == "TOOLBOX" || cmd == "QUITAPP" { values["buttonMode"] = 4 } // movable, as functional buttons require
            if cmd == "DPAD" {
                values["gamingWidgetStyle"] = 5
                values["sensitivityFactorX"] = 0
                values["sensitivityFactorY"] = 0
            }
        }
        for key in stateDefaults.keys {
            if let value = control[key] { values[key] = value }
        }

        // A size or position that is not a real number crashes the widget code
        let numbers = [position.x, position.y] + values.values.compactMap { ($0 as? NSNumber).map { CGFloat($0.doubleValue) } }
        guard numbers.allSatisfy({ $0.isFinite }) else { return nil }

        let state = OnScreenButtonState(buttonName: cmd, buttonType: 1, andPosition: position)
        for (key, value) in values { state.setValue(value, forKey: key) }
        state.alias = control["label"] as? String ?? cmd
        state.sequence = sequence
        state.parentSequence = -1
        state.sequenceSet = []
        return state
    }
}

private extension Data {
    /// `hashValue` changes on every launch, this does not (FNV-1a).
    var stableHash: String {
        String(reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }, radix: 16)
    }
}
