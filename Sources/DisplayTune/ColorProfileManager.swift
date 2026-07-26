import ColorSync
import CoreGraphics
import DisplayTuneCameraProtocol
import DisplayTuneColorProfiles
import DisplayTuneCore
import Foundation

struct ColorProfileDescriptor: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable {
        case measured
        case appleDisplayP3
        case sRGBTarget
        case macMatched
        case factory
        case calibrated
        case sRGB
    }

    let id: String
    let title: String
    let detail: String
    let url: URL?
    let mode: ColorProfileMode
    let kind: Kind
}

struct ColorProfileApplyResult: Sendable {
    let success: Bool
    let activeProfileURL: URL?
    let message: String
}

enum ColorProfileManager {
    private static let sRGBURL = URL(
        fileURLWithPath: "/System/Library/ColorSync/Profiles/sRGB Profile.icc"
    )

    static func availableProfiles(
        displayID: CGDirectDisplayID,
        displayName: String,
        includeAppleDisplayP3Target: Bool
    ) -> [ColorProfileDescriptor] {
        var profiles: [ColorProfileDescriptor] = []
        var seenPaths = Set<String>()

        if includeAppleDisplayP3Target,
           let appleDisplayP3 = try? ensureAppleDisplayP3Profile(
               displayName: displayName
           )
        {
            profiles.append(appleDisplayP3)
            if let url = appleDisplayP3.url?.standardizedFileURL {
                seenPaths.insert(url.path)
            }
        }

        if let sRGBTarget = try? ensureSRGBTargetProfile(
            displayName: displayName
        ) {
            profiles.append(sRGBTarget)
            if let url = sRGBTarget.url?.standardizedFileURL {
                seenPaths.insert(url.path)
            }
        }

        if let factoryURL = factoryProfileURL(displayID: displayID) {
            if let macMatched = try? ensureMacMatchedProfile(
                displayID: displayID,
                displayName: displayName
            ) {
                profiles.append(macMatched)
                let macMatchedURL = macMatched.url!.standardizedFileURL
                seenPaths.insert(macMatchedURL.path)
            }

            profiles.append(
                ColorProfileDescriptor(
                    id: "display-default",
                    title: "显示器原厂 ICC",
                    detail: factoryURL.lastPathComponent,
                    url: factoryURL,
                    mode: .displayDefault,
                    kind: .factory
                )
            )
            seenPaths.insert(factoryURL.standardizedFileURL.path)
        } else {
            profiles.append(
                ColorProfileDescriptor(
                    id: "display-default",
                    title: "显示器默认",
                    detail: "由 macOS 和 ColorSync 管理",
                    url: nil,
                    mode: .displayDefault,
                    kind: .factory
                )
            )
        }

        for url in matchingCalibratedProfiles(displayName: displayName) {
            let path = url.standardizedFileURL.path
            guard !seenPaths.contains(path) else { continue }
            seenPaths.insert(path)
            let isMeasured = url.lastPathComponent.hasPrefix("DisplayTune Measured -")
            let isAppleDisplayP3 = url.lastPathComponent.hasPrefix(
                "DisplayTune Apple Display P3 -"
            )
            let isMacMatched = url.lastPathComponent.hasPrefix(
                "DisplayTune Mac Match -"
            )
            let isSRGBTarget = url.lastPathComponent.hasPrefix(
                "DisplayTune sRGB Target -"
            )
            let kind: ColorProfileDescriptor.Kind = isMeasured
                ? .measured
                : isAppleDisplayP3
                    ? .appleDisplayP3
                    : isSRGBTarget
                        ? .sRGBTarget
                    : isMacMatched
                        ? .macMatched
                        : .calibrated
            profiles.append(
                ColorProfileDescriptor(
                    id: "custom:\(path)",
                    title: profileDescription(at: url) ?? url.deletingPathExtension().lastPathComponent,
                    detail: url.path.replacingOccurrences(
                        of: FileManager.default.homeDirectoryForCurrentUser.path,
                        with: "~"
                    ),
                    url: url,
                    mode: .custom,
                    kind: kind
                )
            )
        }

        if FileManager.default.fileExists(atPath: sRGBURL.path) {
            profiles.append(
                ColorProfileDescriptor(
                    id: "system-srgb",
                    title: "sRGB IEC61966-2.1",
                    detail: "仅用于 sRGB 内容兼容检查",
                    url: sRGBURL,
                    mode: .sRGB,
                    kind: .sRGB
                )
            )
        }

        return profiles.sorted {
            profilePriority($0.kind) < profilePriority($1.kind)
        }
    }

    static func ensureAppleDisplayP3Profile(
        displayName: String
    ) throws -> ColorProfileDescriptor {
        let generated = try AppleDisplayP3ProfileGenerator.ensureGenerated(
            displayName: displayName
        )
        let url = generated.url.standardizedFileURL
        return ColorProfileDescriptor(
            id: "custom:\(url.path)",
            title: "Apple Display P3 — \(displayName)",
            detail: "P3 原色 · D65 · Apple/macOS SDR sRGB EOTF · 视觉目标，非仪器实测",
            url: url,
            mode: .custom,
            kind: .appleDisplayP3
        )
    }

    static func ensureMacMatchedProfile(
        displayID: CGDirectDisplayID,
        displayName: String
    ) throws -> ColorProfileDescriptor {
        guard let factoryURL = factoryProfileURL(displayID: displayID) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let generated = try MacMatchedProfileGenerator.ensureGenerated(
            factoryProfileURL: factoryURL,
            displayName: displayName
        )
        let url = generated.url.standardizedFileURL
        return ColorProfileDescriptor(
            id: "custom:\(url.path)",
            title: "Mac 匹配 — \(displayName)",
            detail: "D65 · macOS sRGB TRC · 保留面板原色色域（可写入视觉校正）",
            url: url,
            mode: .custom,
            kind: .macMatched
        )
    }

    static func ensureSRGBTargetProfile(
        displayName: String
    ) throws -> ColorProfileDescriptor {
        let generated = try MacMatchedProfileGenerator.ensureGenerated(
            factoryProfileURL: MacMatchedProfileGenerator.systemSRGBURL,
            displayName: displayName,
            variant: .sRGBTarget
        )
        let url = generated.url.standardizedFileURL
        return ColorProfileDescriptor(
            id: "custom:\(url.path)",
            title: "sRGB 视觉目标 — \(displayName)",
            detail: "sRGB 原色 · D65 · macOS sRGB TRC · 可写入视觉校正",
            url: url,
            mode: .custom,
            kind: .sRGBTarget
        )
    }

    static func saveVisualCalibration(
        _ calibration: VisualMatchCalibration,
        displayID: CGDirectDisplayID,
        displayName: String,
        targetKind: ColorProfileDescriptor.Kind
    ) throws -> ColorProfileDescriptor {
        let descriptor: ColorProfileDescriptor
        switch targetKind {
        case .appleDisplayP3:
            descriptor = try ensureAppleDisplayP3Profile(
                displayName: displayName
            )
        case .macMatched:
            descriptor = try ensureMacMatchedProfile(
                displayID: displayID,
                displayName: displayName
            )
        case .sRGBTarget:
            descriptor = try ensureSRGBTargetProfile(
                displayName: displayName
            )
        default:
            throw CocoaError(.featureUnsupported)
        }
        guard let url = descriptor.url else {
            throw CocoaError(.fileNoSuchFile)
        }
        switch descriptor.kind {
        case .appleDisplayP3:
            _ = try AppleDisplayP3ProfileGenerator.updateVisualCalibration(
                profileURL: url,
                calibration: calibration
            )
        case .macMatched, .sRGBTarget:
            _ = try MacMatchedProfileGenerator.updateVisualCalibration(
                profileURL: url,
                calibration: calibration
            )
        default:
            throw CocoaError(.featureUnsupported)
        }
        return descriptor
    }

    static func saveCameraCalibration(
        _ solution: CameraCalibrationSolution,
        displayID: CGDirectDisplayID,
        displayName: String,
        targetKind: ColorProfileDescriptor.Kind
    ) throws -> ColorProfileDescriptor {
        let descriptor: ColorProfileDescriptor
        switch targetKind {
        case .appleDisplayP3:
            descriptor = try ensureAppleDisplayP3Profile(
                displayName: displayName
            )
        case .sRGBTarget:
            descriptor = try ensureSRGBTargetProfile(
                displayName: displayName
            )
        case .macMatched:
            descriptor = try ensureMacMatchedProfile(
                displayID: displayID,
                displayName: displayName
            )
        default:
            throw CocoaError(.featureUnsupported)
        }
        guard let url = descriptor.url else {
            throw CocoaError(.fileNoSuchFile)
        }
        _ = try CameraProfileCorrection.apply(
            profileURL: url,
            solution: solution
        )
        return descriptor
    }

    static func resetVisualCalibration(
        for descriptor: ColorProfileDescriptor
    ) throws {
        guard let url = descriptor.url else {
            throw CocoaError(.fileNoSuchFile)
        }
        switch descriptor.kind {
        case .appleDisplayP3:
            _ = try AppleDisplayP3ProfileGenerator.updateVisualCalibration(
                profileURL: url,
                calibration: .neutral
            )
        case .macMatched, .sRGBTarget:
            _ = try MacMatchedProfileGenerator.updateVisualCalibration(
                profileURL: url,
                calibration: .neutral
            )
        default:
            throw CocoaError(.featureUnsupported)
        }
    }

    static func installMeasuredProfile(
        from sourceURL: URL,
        displayName: String
    ) throws -> ColorProfileDescriptor {
        guard
            FileManager.default.fileExists(atPath: sourceURL.path),
            let unmanaged = ColorSyncProfileCreateWithURL(sourceURL as CFURL, nil)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let profile = unmanaged.takeRetainedValue()
        guard ColorSyncProfileVerify(profile, nil, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let directory = MacMatchedProfileGenerator.defaultProfilesDirectory
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let safeName = displayName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let destination = directory.appendingPathComponent(
            "DisplayTune Measured - \(safeName).icc"
        )
        if sourceURL.standardizedFileURL != destination.standardizedFileURL {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destination)
        }
        return ColorProfileDescriptor(
            id: "custom:\(destination.standardizedFileURL.path)",
            title: profileDescription(at: destination)
                ?? "仪器测量 — \(displayName)",
            detail: "由校色仪实测生成 · D65 · sRGB TRC",
            url: destination,
            mode: .custom,
            kind: .measured
        )
    }

    static func selectionID(
        mode: ColorProfileMode,
        customProfilePath: String?
    ) -> String {
        switch mode {
        case .displayDefault:
            return "display-default"
        case .custom:
            guard let customProfilePath else { return "display-default" }
            return "custom:\(URL(fileURLWithPath: customProfilePath).standardizedFileURL.path)"
        case .sRGB:
            return "system-srgb"
        }
    }

    static func apply(
        _ mode: ColorProfileMode,
        customProfilePath: String?,
        to displayID: CGDirectDisplayID
    ) -> ColorProfileApplyResult {
        let requestedURL: URL?
        switch mode {
        case .displayDefault:
            requestedURL = nil
        case .custom:
            guard let customProfilePath else {
                return ColorProfileApplyResult(
                    success: false,
                    activeProfileURL: currentProfileURL(displayID: displayID),
                    message: "没有选择自定义 ICC 文件"
                )
            }
            requestedURL = URL(fileURLWithPath: customProfilePath)
        case .sRGB:
            requestedURL = sRGBURL
        }

        if let requestedURL,
           !FileManager.default.fileExists(atPath: requestedURL.path)
        {
            return ColorProfileApplyResult(
                success: false,
                activeProfileURL: currentProfileURL(displayID: displayID),
                message: "ICC 文件不存在：\(requestedURL.lastPathComponent)"
            )
        }

        guard setCustomProfile(requestedURL, displayID: displayID) else {
            return ColorProfileApplyResult(
                success: false,
                activeProfileURL: currentProfileURL(displayID: displayID),
                message: "ColorSync 拒绝了 ICC 配置"
            )
        }

        // Reload the calibration curves from the newly selected ColorSync profile.
        // Software color filters must be applied on top of this baseline, not replace it.
        CGDisplayRestoreColorSyncSettings()

        let activeURL = currentProfileURL(displayID: displayID)
        let verified: Bool
        switch mode {
        case .displayDefault:
            let factoryURL = factoryProfileURL(displayID: displayID)
            verified = factoryURL.map {
                urlsReferToSameFile(activeURL, $0)
            } ?? (activeURL != nil)
        case .custom, .sRGB:
            verified = urlsReferToSameFile(activeURL, requestedURL)
        }

        return ColorProfileApplyResult(
            success: verified,
            activeProfileURL: activeURL,
            message: verified
                ? "ColorSync 已加载 \(activeURL?.lastPathComponent ?? "显示器默认 ICC")"
                : "ICC 已提交，但 ColorSync 回读结果不一致"
        )
    }

    static func currentProfileURL(displayID: CGDirectDisplayID) -> URL? {
        guard let info = deviceInfo(displayID: displayID) else { return nil }
        guard
            let customKey = stringKey(kColorSyncCustomProfiles),
            let factoryKey = stringKey(kColorSyncFactoryProfiles),
            let defaultKey = stringKey(kColorSyncDeviceDefaultProfileID),
            let profileURLKey = stringKey(kColorSyncDeviceProfileURL),
            let factoryProfiles = info[factoryKey] as? [String: Any]
        else {
            return nil
        }
        let customProfiles = info[customKey] as? [String: Any] ?? [:]
        return ColorSyncDeviceProfileResolver.activeProfileURL(
            customProfiles: customProfiles,
            factoryProfiles: factoryProfiles,
            defaultProfileIDKey: defaultKey,
            profileURLKey: profileURLKey
        )
    }

    static func profileDescription(at url: URL) -> String? {
        guard
            let profile = ColorSyncProfileCreateWithURL(url as CFURL, nil)?.takeRetainedValue(),
            let description = ColorSyncProfileCopyDescriptionString(profile)?.takeRetainedValue()
        else {
            return nil
        }
        return description as String
    }

    private static func matchingCalibratedProfiles(displayName: String) -> [URL] {
        let roots = [
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/ColorSync/Profiles", isDirectory: true),
            URL(fileURLWithPath: "/Library/ColorSync/Profiles", isDirectory: true)
        ]
        let normalizedDisplayName = normalized(displayName)
        var candidates: [(url: URL, date: Date)] = []

        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for case let url as URL in enumerator {
                guard ["icc", "icm"].contains(url.pathExtension.lowercased()) else {
                    continue
                }
                if url.path.hasPrefix("/Library/ColorSync/Profiles/Displays/") {
                    continue
                }
                let description = profileDescription(at: url) ?? ""
                let searchable = normalized(url.lastPathComponent + " " + description)
                guard searchable.contains(normalizedDisplayName) else { continue }
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                candidates.append((url, values?.contentModificationDate ?? .distantPast))
            }
        }

        return candidates
            .sorted { lhs, rhs in lhs.date > rhs.date }
            .map(\.url)
    }

    private static func setCustomProfile(
        _ profileURL: URL?,
        displayID: CGDirectDisplayID
    ) -> Bool {
        guard
            let unmanagedUUID = CGDisplayCreateUUIDFromDisplayID(displayID),
            let defaultProfileKey = kColorSyncDeviceDefaultProfileID?.takeUnretainedValue(),
            let userScopeKey = kColorSyncProfileUserScope?.takeUnretainedValue(),
            let hostScopeKey = kColorSyncProfileHostScope?.takeUnretainedValue(),
            let displayClass = kColorSyncDisplayDeviceClass?.takeUnretainedValue()
        else {
            return false
        }

        let uuid = unmanagedUUID.takeRetainedValue()
        let profileValue: Any = profileURL ?? kCFNull as Any
        let info = [
            defaultProfileKey as String: profileValue,
            userScopeKey as String: kCFPreferencesCurrentUser as Any,
            hostScopeKey as String: kCFPreferencesCurrentHost as Any
        ] as CFDictionary

        return ColorSyncDeviceSetCustomProfiles(displayClass, uuid, info)
    }

    private static func deviceInfo(
        displayID: CGDirectDisplayID
    ) -> [String: Any]? {
        guard
            let unmanagedUUID = CGDisplayCreateUUIDFromDisplayID(displayID),
            let displayClass = kColorSyncDisplayDeviceClass?.takeUnretainedValue()
        else {
            return nil
        }
        let uuid = unmanagedUUID.takeRetainedValue()
        guard let info = ColorSyncDeviceCopyDeviceInfo(displayClass, uuid)?.takeRetainedValue() else {
            return nil
        }
        return info as? [String: Any]
    }

    private static func factoryProfileURL(displayID: CGDirectDisplayID) -> URL? {
        guard let info = deviceInfo(displayID: displayID) else { return nil }
        return factoryProfileURL(from: info)
    }

    private static func factoryProfileURL(from info: [String: Any]) -> URL? {
        guard
            let factoryKey = stringKey(kColorSyncFactoryProfiles),
            let defaultKey = stringKey(kColorSyncDeviceDefaultProfileID),
            let profileURLKey = stringKey(kColorSyncDeviceProfileURL),
            let factoryProfiles = info[factoryKey] as? [String: Any]
        else {
            return nil
        }
        return ColorSyncDeviceProfileResolver.activeProfileURL(
            customProfiles: [:],
            factoryProfiles: factoryProfiles,
            defaultProfileIDKey: defaultKey,
            profileURLKey: profileURLKey
        )
    }

    private static func stringKey(_ value: Unmanaged<CFString>?) -> String? {
        value?.takeUnretainedValue() as String?
    }

    private static func normalized(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .filter { $0.isLetter || $0.isNumber }
            .lowercased()
    }

    private static func profilePriority(
        _ kind: ColorProfileDescriptor.Kind
    ) -> Int {
        switch kind {
        case .measured: return 0
        case .appleDisplayP3: return 1
        case .sRGBTarget: return 2
        case .macMatched: return 3
        case .calibrated: return 4
        case .factory: return 5
        case .sRGB: return 6
        }
    }

    private static func urlsReferToSameFile(_ lhs: URL?, _ rhs: URL?) -> Bool {
        guard let lhs, let rhs else { return false }
        return lhs.standardizedFileURL.path == rhs.standardizedFileURL.path
    }
}
