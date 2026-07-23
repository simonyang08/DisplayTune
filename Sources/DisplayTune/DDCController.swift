import AppKit
import CoreFoundation
import CoreGraphics
import Darwin
import DisplayTuneCore
import Foundation
import IOKit

private typealias DDCVCPCode = DDCFeature

struct DDCFeatureValue: Sendable {
    let current: Int
    let maximum: Int

    var percentage: Double {
        guard maximum > 0 else { return 0 }
        return min(max(Double(current) / Double(maximum), 0), 1)
    }
}

struct DDCReadout: Sendable {
    let brightness: DDCFeatureValue?
    let contrast: DDCFeatureValue?
    let redGain: DDCFeatureValue?
    let greenGain: DDCFeatureValue?
    let blueGain: DDCFeatureValue?

    var isSupported: Bool {
        !capabilities.isEmpty
    }

    var capabilities: DDCCapabilities {
        var features = Set<DDCFeature>()
        if brightness != nil { features.insert(.brightness) }
        if contrast != nil { features.insert(.contrast) }
        if redGain != nil { features.insert(.redGain) }
        if greenGain != nil { features.insert(.greenGain) }
        if blueGain != nil { features.insert(.blueGain) }
        return DDCCapabilities(supportedFeatures: features)
    }
}

struct DDCWriteRequest: Sendable {
    var brightness: Double?
    var contrast: Double?
    var redGain: Double?
    var greenGain: Double?
    var blueGain: Double?
}

enum DDCConnectionStatus: Equatable {
    case checking
    case supported
    case unsupported
    case failed(String)

    var title: String {
        switch self {
        case .checking: return "正在检测 DDC/CI…"
        case .supported: return "DDC/CI 硬件控制可用"
        case .unsupported: return "显示器未响应 DDC/CI"
        case let .failed(message): return message
        }
    }
}

enum DDCMappingStatus: Equatable, Sendable {
    case checking
    case registryMatched(score: Int)
    case singleDisplayFallback
    case ambiguous(displayCount: Int, serviceCount: Int)
    case unavailable(String)

    var title: String {
        switch self {
        case .checking:
            return "正在匹配显示器"
        case .registryMatched:
            return "IORegistry 精确匹配"
        case .singleDisplayFallback:
            return "单显示器安全回退"
        case .ambiguous:
            return "多显示器映射不明确"
        case .unavailable:
            return "未找到 DDC 通道"
        }
    }

    var detail: String {
        switch self {
        case .checking:
            return "正在关联 CoreGraphics 显示器与 DDC 服务。"
        case let .registryMatched(score):
            return "已按硬件属性匹配，置信分数 \(score)。"
        case .singleDisplayFallback:
            return "当前仅有一台外接显示器，允许使用兼容映射。"
        case let .ambiguous(displayCount, serviceCount):
            return "检测到 \(displayCount) 台外接显示器和 \(serviceCount) 个 DDC 服务，已禁止写入。"
        case let .unavailable(message):
            return message
        }
    }

    var isWriteSafe: Bool {
        switch self {
        case .registryMatched, .singleDisplayFallback:
            return true
        case .checking, .ambiguous, .unavailable:
            return false
        }
    }
}

final class DDCController: @unchecked Sendable {
    static let shared = DDCController()

    private typealias ServiceCreateFunction =
        @convention(c) (CFAllocator?, Int32) -> UnsafeMutableRawPointer?
    private typealias ServiceCreateWithServiceFunction =
        @convention(c) (CFAllocator?, io_service_t) -> UnsafeMutableRawPointer?
    private typealias ReadI2CFunction =
        @convention(c) (
            UnsafeMutableRawPointer,
            UInt32,
            UInt32,
            UnsafeMutableRawPointer,
            UInt32
        ) -> IOReturn
    private typealias WriteI2CFunction =
        @convention(c) (
            UnsafeMutableRawPointer,
            UInt32,
            UInt32,
            UnsafeRawPointer,
            UInt32
        ) -> IOReturn

    private struct CachedService {
        let reference: UnsafeMutableRawPointer
        let registryID: UInt64?
        let mappingStatus: DDCMappingStatus
    }

    private struct CachedReadValue {
        let value: DDCFeatureValue
        let expiresAt: Date

        var isExpired: Bool {
            Date() >= expiresAt
        }
    }

    private struct DisplaySignature {
        let id: CGDirectDisplayID
        let vendorID: UInt32
        let modelID: UInt32
        let serialNumber: UInt32
        let width: Int
        let height: Int
        let name: String
    }

    private struct ServiceCandidate {
        let entry: io_service_t
        let registryID: UInt64?
        let vendorID: UInt32?
        let modelID: UInt32?
        let serialNumber: UInt32?
        let width: Int?
        let height: Int?
        let productName: String?
        let isExternal: Bool
    }

    private struct MatchCandidate {
        let displayID: CGDirectDisplayID
        let entry: io_service_t
        let registryID: UInt64?
        let score: Int
        let secondBestScore: Int
    }

    private let lock = NSLock()
    private let frameworkHandle: UnsafeMutableRawPointer?
    private let createService: ServiceCreateFunction?
    private let createServiceWithService: ServiceCreateWithServiceFunction?
    private let readI2C: ReadI2CFunction?
    private let writeI2C: WriteI2CFunction?
    private var services: [CGDirectDisplayID: CachedService] = [:]
    private var readCache: [CGDirectDisplayID: [DDCVCPCode: CachedReadValue]] = [:]
    private var mappingStatuses: [CGDirectDisplayID: DDCMappingStatus] = [:]

    private let cacheTTL: TimeInterval = 5
    private let readRetryCount = 3
    private let writeRetryCount = 3
    private let ddcAddress: UInt32 = 0x37
    private let ddcDataAddress: UInt32 = 0x51

    private init() {
        let paths = [
            "/System/Library/PrivateFrameworks/IOMobileFramebuffer.framework/IOMobileFramebuffer",
            "/System/Library/Frameworks/IOKit.framework/IOKit"
        ]

        var loadedHandle: UnsafeMutableRawPointer?
        var loadedCreate: ServiceCreateFunction?
        var loadedCreateWithService: ServiceCreateWithServiceFunction?
        var loadedRead: ReadI2CFunction?
        var loadedWrite: WriteI2CFunction?

        for path in paths {
            guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { continue }
            guard
                let createSymbol = dlsym(handle, "IOAVServiceCreate"),
                let createWithServiceSymbol = dlsym(handle, "IOAVServiceCreateWithService"),
                let readSymbol = dlsym(handle, "IOAVServiceReadI2C"),
                let writeSymbol = dlsym(handle, "IOAVServiceWriteI2C")
            else {
                dlclose(handle)
                continue
            }

            loadedHandle = handle
            loadedCreate = unsafeBitCast(createSymbol, to: ServiceCreateFunction.self)
            loadedCreateWithService = unsafeBitCast(
                createWithServiceSymbol,
                to: ServiceCreateWithServiceFunction.self
            )
            loadedRead = unsafeBitCast(readSymbol, to: ReadI2CFunction.self)
            loadedWrite = unsafeBitCast(writeSymbol, to: WriteI2CFunction.self)
            break
        }

        frameworkHandle = loadedHandle
        createService = loadedCreate
        createServiceWithService = loadedCreateWithService
        readI2C = loadedRead
        writeI2C = loadedWrite
    }

    deinit {
        lock.lock()
        releaseAllServicesUnlocked()
        lock.unlock()

        if let frameworkHandle {
            dlclose(frameworkHandle)
        }
    }

    var isRuntimeAvailable: Bool {
        readI2C != nil && writeI2C != nil &&
            (createServiceWithService != nil || createService != nil)
    }

    func readAll(displayID: CGDirectDisplayID) -> DDCReadout? {
        lock.lock()
        defer { lock.unlock() }

        mappingStatuses[displayID] = .checking
        guard let service = serviceUnlocked(for: displayID) else {
            return nil
        }

        let brightness = readFeatureUnlocked(.brightness, displayID: displayID, service: service)
        let contrast = readFeatureUnlocked(.contrast, displayID: displayID, service: service)
        let redGain = readFeatureUnlocked(.redGain, displayID: displayID, service: service)
        let greenGain = readFeatureUnlocked(.greenGain, displayID: displayID, service: service)
        let blueGain = readFeatureUnlocked(.blueGain, displayID: displayID, service: service)

        return DDCReadout(
            brightness: brightness,
            contrast: contrast,
            redGain: redGain,
            greenGain: greenGain,
            blueGain: blueGain
        )
    }

    @discardableResult
    func write(
        _ request: DDCWriteRequest,
        displayID: CGDirectDisplayID,
        commandDelayMicroseconds: UInt32 = 55_000
    ) -> Int {
        lock.lock()
        defer { lock.unlock() }

        guard let service = serviceUnlocked(for: displayID) else {
            return 0
        }

        let values: [(DDCVCPCode, Double?)] = [
            (.brightness, request.brightness),
            (.contrast, request.contrast),
            (.redGain, request.redGain),
            (.greenGain, request.greenGain),
            (.blueGain, request.blueGain)
        ]

        var successCount = 0
        for (code, percentage) in values {
            guard let percentage else { continue }
            // Never guess support or the raw range. A VCP parameter is writable
            // only after that exact parameter has responded to a read probe.
            guard
                let verifiedFeature =
                    cachedFeatureValueUnlocked(code, displayID: displayID) ??
                    readFeatureUnlocked(code, displayID: displayID, service: service)
            else {
                continue
            }
            let maximum = verifiedFeature.maximum
            let rawValue = Int(
                (min(max(percentage, 0), 1) * Double(max(maximum, 1))).rounded()
            )

            if writeFeatureUnlocked(
                code,
                value: rawValue,
                service: service,
                commandDelayMicroseconds: commandDelayMicroseconds
            ) {
                invalidateFeatureCacheUnlocked(code, displayID: displayID)
                successCount += 1
            }
        }

        return successCount
    }

    func invalidate(displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        releaseServiceUnlocked(for: displayID)
        readCache.removeValue(forKey: displayID)
        mappingStatuses.removeValue(forKey: displayID)
    }

    func invalidateDisconnectedDisplays(activeDisplayIDs: Set<CGDirectDisplayID>) {
        lock.lock()
        defer { lock.unlock() }

        let staleIDs = Set(services.keys).subtracting(activeDisplayIDs)
        for displayID in staleIDs {
            releaseServiceUnlocked(for: displayID)
        }
        readCache = readCache.filter { activeDisplayIDs.contains($0.key) }
        mappingStatuses = mappingStatuses.filter { activeDisplayIDs.contains($0.key) }
    }

    func invalidateAll() {
        lock.lock()
        defer { lock.unlock() }
        releaseAllServicesUnlocked()
        readCache.removeAll()
        mappingStatuses.removeAll()
    }

    func mappingStatus(for displayID: CGDirectDisplayID) -> DDCMappingStatus {
        lock.lock()
        defer { lock.unlock() }
        return mappingStatuses[displayID] ?? .checking
    }

    private func serviceUnlocked(
        for displayID: CGDirectDisplayID
    ) -> UnsafeMutableRawPointer? {
        if let cached = services[displayID] {
            mappingStatuses[displayID] = cached.mappingStatus
            return cached.reference
        }

        if let resolved = resolveServiceFromRegistryUnlocked(for: displayID) {
            services[displayID] = resolved
            return resolved.reference
        }

        if let fallback = fallbackServiceByIndexUnlocked(for: displayID) {
            services[displayID] = fallback
            mappingStatuses[displayID] = fallback.mappingStatus
            return fallback.reference
        }

        if mappingStatuses[displayID] == .checking {
            mappingStatuses[displayID] = .unavailable("没有找到可安全关联的外接显示器 DDC 服务。")
        }
        return nil
    }

    private func resolveServiceFromRegistryUnlocked(
        for displayID: CGDirectDisplayID
    ) -> CachedService? {
        guard let createServiceWithService else {
            mappingStatuses[displayID] = .unavailable("系统未提供 IOAVServiceCreateWithService。")
            return nil
        }

        let displays = currentExternalDisplaysUnlocked()
        guard displays.contains(where: { $0.id == displayID }) else {
            mappingStatuses[displayID] = .unavailable("目标显示器当前不在外接显示器列表中。")
            return nil
        }

        let serviceCandidates = enumerateServiceCandidatesUnlocked()
        guard !serviceCandidates.isEmpty else {
            mappingStatuses[displayID] = .unavailable("IORegistry 中没有发现外接 DCPAVServiceProxy。")
            return nil
        }

        let mappings = buildServiceMappingsUnlocked(
            displays: displays,
            services: serviceCandidates
        )
        defer {
            for candidate in serviceCandidates {
                IOObjectRelease(candidate.entry)
            }
        }

        guard let matched = mappings.first(where: { $0.displayID == displayID }) else {
            mappingStatuses[displayID] = displays.count > 1 || serviceCandidates.count > 1
                ? .ambiguous(
                    displayCount: displays.count,
                    serviceCount: serviceCandidates.count
                )
                : .unavailable("DDC 服务未能与当前显示器的硬件属性匹配。")
            return nil
        }

        guard let serviceReference = createServiceWithService(
            kCFAllocatorDefault,
            matched.entry
        ) else {
            mappingStatuses[displayID] = .unavailable("创建 IOAVService 失败。")
            return nil
        }

        let mappingStatus = DDCMappingStatus.registryMatched(score: matched.score)
        mappingStatuses[displayID] = mappingStatus
        return CachedService(
            reference: serviceReference,
            registryID: matched.registryID,
            mappingStatus: mappingStatus
        )
    }

    private func fallbackServiceByIndexUnlocked(
        for displayID: CGDirectDisplayID
    ) -> CachedService? {
        guard let createService else { return nil }

        let displays = currentExternalDisplaysUnlocked()
        guard
            displays.count == 1,
            displays.first?.id == displayID
        else {
            if displays.count > 1 {
                mappingStatuses[displayID] = .ambiguous(
                    displayCount: displays.count,
                    serviceCount: 0
                )
            }
            return nil
        }

        guard let serviceReference = createService(kCFAllocatorDefault, 0) else {
            mappingStatuses[displayID] = .unavailable("单显示器兼容 DDC 服务创建失败。")
            return nil
        }

        let mappingStatus = DDCMappingStatus.singleDisplayFallback
        mappingStatuses[displayID] = mappingStatus
        return CachedService(
            reference: serviceReference,
            registryID: nil,
            mappingStatus: mappingStatus
        )
    }

    private func currentExternalDisplaysUnlocked() -> [DisplaySignature] {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success else {
            return []
        }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &ids, &displayCount) == .success else {
            return []
        }

        return ids.prefix(Int(displayCount)).compactMap { displayID in
            guard CGDisplayIsBuiltin(displayID) == 0 else { return nil }
            return DisplaySignature(
                id: displayID,
                vendorID: CGDisplayVendorNumber(displayID),
                modelID: CGDisplayModelNumber(displayID),
                serialNumber: CGDisplaySerialNumber(displayID),
                width: Int(CGDisplayPixelsWide(displayID)),
                height: Int(CGDisplayPixelsHigh(displayID)),
                name: screenName(for: displayID)
            )
        }
    }

    private func buildServiceMappingsUnlocked(
        displays: [DisplaySignature],
        services: [ServiceCandidate]
    ) -> [MatchCandidate] {
        var matches: [MatchCandidate] = []

        for display in displays {
            let scored = services
                .map { service in
                    (service, score(display: display, service: service))
                }
                .filter { $0.1 > 0 }
                .sorted { lhs, rhs in
                    if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                    return (lhs.0.registryID ?? 0) < (rhs.0.registryID ?? 0)
                }

            guard let best = scored.first else { continue }
            let secondBestScore = scored.dropFirst().first?.1 ?? 0
            matches.append(
                MatchCandidate(
                    displayID: display.id,
                    entry: best.0.entry,
                    registryID: best.0.registryID,
                    score: best.1,
                    secondBestScore: secondBestScore
                )
            )
        }

        var accepted: [MatchCandidate] = []
        var takenEntries = Set<UInt64>()
        let serviceCount = services.count
        let displayCount = displays.count

        for candidate in matches.sorted(by: { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.displayID < rhs.displayID
        }) {
            let registryID = candidate.registryID ?? UInt64(candidate.displayID)
            guard !takenEntries.contains(registryID) else { continue }

            let shouldAccept: Bool
            if displayCount == 1 && serviceCount == 1 {
                shouldAccept = true
            } else if candidate.score >= 120 {
                shouldAccept = true
            } else if candidate.score >= 80 && candidate.score > candidate.secondBestScore {
                shouldAccept = true
            } else {
                shouldAccept = false
            }

            guard shouldAccept else { continue }
            accepted.append(candidate)
            takenEntries.insert(registryID)
        }

        return accepted
    }

    private func enumerateServiceCandidatesUnlocked() -> [ServiceCandidate] {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault,
                IOServiceMatching("DCPAVServiceProxy"),
                &iterator
            ) == KERN_SUCCESS
        else {
            return []
        }
        defer {
            IOObjectRelease(iterator)
        }

        var services: [ServiceCandidate] = []
        var entry = IOIteratorNext(iterator)
        while entry != IO_OBJECT_NULL {
            if let candidate = makeServiceCandidateUnlocked(entry: entry) {
                services.append(candidate)
            } else {
                IOObjectRelease(entry)
            }
            entry = IOIteratorNext(iterator)
        }
        return services
    }

    private func makeServiceCandidateUnlocked(
        entry: io_service_t
    ) -> ServiceCandidate? {
        let chain = registryChainUnlocked(startingAt: entry)
        defer {
            for item in chain.dropFirst() {
                IOObjectRelease(item)
            }
        }

        let location = propertyValueUnlocked(named: "Location", onAnyOf: chain) as? String
        let externalFlag = propertyValueUnlocked(named: "external", onAnyOf: chain) as? Bool
        let displayWidth = numericPropertyUnlocked(named: "DisplayWidth", onAnyOf: chain)
        let displayHeight = numericPropertyUnlocked(named: "DisplayHeight", onAnyOf: chain)
        let vendorID = numericPropertyUnlocked(named: "DisplayVendorID", onAnyOf: chain)
            .map(UInt32.init(truncatingIfNeeded:))
        let modelID = numericPropertyUnlocked(named: "DisplayProductID", onAnyOf: chain)
            .map(UInt32.init(truncatingIfNeeded:))
        let serialFromNode = numericPropertyUnlocked(named: "DisplaySerialNumber", onAnyOf: chain)
            .map(UInt32.init(truncatingIfNeeded:))

        let displayAttributes = propertyValueUnlocked(named: "DisplayAttributes", onAnyOf: chain) as? [String: Any]
        let productAttributes = displayAttributes?["ProductAttributes"] as? [String: Any]
        let productName = productAttributes?["ProductName"] as? String
        let serialFromAttributes = numericValueUnlocked(productAttributes?["SerialNumber"])
            .map(UInt32.init(truncatingIfNeeded:))

        let isExternal = location == "External" || externalFlag == true
        guard isExternal else { return nil }

        var registryID: UInt64 = 0
        let result = IORegistryEntryGetRegistryEntryID(entry, &registryID)
        let safeRegistryID = result == KERN_SUCCESS ? registryID : nil

        return ServiceCandidate(
            entry: entry,
            registryID: safeRegistryID,
            vendorID: vendorID,
            modelID: modelID,
            serialNumber: serialFromAttributes ?? serialFromNode,
            width: displayWidth,
            height: displayHeight,
            productName: productName,
            isExternal: isExternal
        )
    }

    private func registryChainUnlocked(startingAt entry: io_service_t) -> [io_service_t] {
        var chain: [io_service_t] = [entry]
        var current = entry

        for _ in 0..<10 {
            var parent: io_service_t = IO_OBJECT_NULL
            guard
                IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS,
                parent != IO_OBJECT_NULL
            else {
                break
            }
            chain.append(parent)
            current = parent
        }

        return chain
    }

    private func score(
        display: DisplaySignature,
        service: ServiceCandidate
    ) -> Int {
        guard service.isExternal else { return 0 }

        var score = 0

        if let vendorID = service.vendorID, vendorID == display.vendorID {
            score += 25
        }
        if let modelID = service.modelID, modelID == display.modelID {
            score += 30
        }
        if
            display.serialNumber != 0,
            let serialNumber = service.serialNumber,
            serialNumber == display.serialNumber
        {
            score += 80
        }
        if
            let width = service.width,
            let height = service.height,
            width == display.width,
            height == display.height
        {
            score += 20
        }
        if
            let productName = service.productName?.trimmingCharacters(in: .whitespacesAndNewlines),
            !productName.isEmpty
        {
            let displayName = display.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if displayName.compare(productName, options: .caseInsensitive) == .orderedSame {
                score += 25
            } else if displayName.localizedCaseInsensitiveContains(productName) ||
                productName.localizedCaseInsensitiveContains(displayName)
            {
                score += 12
            }
        }

        return score
    }

    private func readFeatureUnlocked(
        _ code: DDCVCPCode,
        displayID: CGDirectDisplayID,
        service: UnsafeMutableRawPointer
    ) -> DDCFeatureValue? {
        if let cached = cachedFeatureValueUnlocked(code, displayID: displayID) {
            return cached
        }

        guard let readI2C, let writeI2C else { return nil }

        for _ in 0..<readRetryCount {
            var request: [UInt8] = [0x82, 0x01, code.rawValue]
            request.append(checksum([0x6E, 0x51] + request))
            let requestCount = UInt32(request.count)
            let writeResult = request.withUnsafeBytes {
                writeI2C(
                    service,
                    ddcAddress,
                    ddcDataAddress,
                    $0.baseAddress!,
                    requestCount
                )
            }
            guard writeResult == kIOReturnSuccess else {
                usleep(25_000)
                continue
            }

            usleep(45_000)

            var response = [UInt8](repeating: 0, count: 11)
            let responseCount = UInt32(response.count)
            let readResult = response.withUnsafeMutableBytes {
                readI2C(
                    service,
                    ddcAddress,
                    ddcDataAddress,
                    $0.baseAddress!,
                    responseCount
                )
            }

            guard
                readResult == kIOReturnSuccess,
                response.count >= 11,
                checksumValid(response),
                response[2] == 0x02,
                response[3] == 0,
                response[4] == code.rawValue
            else {
                usleep(35_000)
                continue
            }

            let maximum = Int(response[6]) << 8 | Int(response[7])
            let current = Int(response[8]) << 8 | Int(response[9])
            let value = DDCFeatureValue(current: current, maximum: maximum)
            cacheFeatureValueUnlocked(value, for: code, displayID: displayID)
            return value
        }

        return nil
    }

    private func writeFeatureUnlocked(
        _ code: DDCVCPCode,
        value: Int,
        service: UnsafeMutableRawPointer,
        commandDelayMicroseconds: UInt32
    ) -> Bool {
        guard let writeI2C else { return false }

        let safeValue = min(max(value, 0), 65_535)
        var request: [UInt8] = [
            0x84,
            0x03,
            code.rawValue,
            UInt8((safeValue >> 8) & 0xFF),
            UInt8(safeValue & 0xFF)
        ]
        request.append(checksum([0x6E, 0x51] + request))
        let requestCount = UInt32(request.count)

        for _ in 0..<writeRetryCount {
            let result = request.withUnsafeBytes {
                writeI2C(
                    service,
                    ddcAddress,
                    ddcDataAddress,
                    $0.baseAddress!,
                    requestCount
                )
            }
            usleep(max(commandDelayMicroseconds, 55_000))
            if result == kIOReturnSuccess {
                return true
            }
            usleep(30_000)
        }

        return false
    }

    private func cachedFeatureValueUnlocked(
        _ code: DDCVCPCode,
        displayID: CGDirectDisplayID
    ) -> DDCFeatureValue? {
        guard let cached = readCache[displayID]?[code] else {
            return nil
        }
        guard !cached.isExpired else {
            readCache[displayID]?[code] = nil
            return nil
        }
        return cached.value
    }

    private func cacheFeatureValueUnlocked(
        _ value: DDCFeatureValue,
        for code: DDCVCPCode,
        displayID: CGDirectDisplayID
    ) {
        readCache[displayID, default: [:]][code] = CachedReadValue(
            value: value,
            expiresAt: Date().addingTimeInterval(cacheTTL)
        )
    }

    private func invalidateFeatureCacheUnlocked(
        _ code: DDCVCPCode,
        displayID: CGDirectDisplayID
    ) {
        readCache[displayID]?[code] = nil
    }

    private func releaseServiceUnlocked(for displayID: CGDirectDisplayID) {
        guard let cached = services.removeValue(forKey: displayID) else { return }
        Unmanaged<AnyObject>.fromOpaque(cached.reference).release()
    }

    private func releaseAllServicesUnlocked() {
        let allServices = services.values
        services.removeAll()
        for service in allServices {
            Unmanaged<AnyObject>.fromOpaque(service.reference).release()
        }
    }

    private func propertyValueUnlocked(
        named name: String,
        onAnyOf entries: [io_service_t]
    ) -> Any? {
        for entry in entries {
            if let value = propertyValueUnlocked(named: name, on: entry) {
                return value
            }
        }
        return nil
    }

    private func propertyValueUnlocked(
        named name: String,
        on entry: io_service_t
    ) -> Any? {
        IORegistryEntryCreateCFProperty(
            entry,
            name as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue()
    }

    private func numericPropertyUnlocked(
        named name: String,
        onAnyOf entries: [io_service_t]
    ) -> Int? {
        numericValueUnlocked(propertyValueUnlocked(named: name, onAnyOf: entries))
    }

    private func numericValueUnlocked(_ value: Any?) -> Int? {
        switch value {
        case let intValue as Int:
            intValue
        case let int32Value as Int32:
            Int(int32Value)
        case let int64Value as Int64:
            Int(int64Value)
        case let uint32Value as UInt32:
            Int(uint32Value)
        case let uint64Value as UInt64:
            Int(uint64Value)
        case let number as NSNumber:
            number.intValue
        default:
            nil
        }
    }

    private func screenName(for displayID: CGDirectDisplayID) -> String {
        NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
        })?.localizedName ?? "显示器 \(displayID)"
    }

    private func checksumValid(_ bytes: [UInt8]) -> Bool {
        guard bytes.count >= 2 else { return false }
        let expected = checksum([0x50] + Array(bytes.dropLast()))
        return expected == bytes[bytes.count - 1]
    }

    private func checksum(_ bytes: [UInt8]) -> UInt8 {
        bytes.reduce(0, ^)
    }
}
