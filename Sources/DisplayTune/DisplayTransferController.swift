import CoreGraphics
import DisplayTuneColorProfiles
import Foundation

final class DisplayTransferController: @unchecked Sendable {
    static let shared = DisplayTransferController()

    private struct TransferTable {
        let red: [CGGammaValue]
        let green: [CGGammaValue]
        let blue: [CGGammaValue]

        var count: UInt32 {
            UInt32(min(red.count, green.count, blue.count))
        }
    }

    private let lock = NSLock()
    private var baselines: [CGDirectDisplayID: TransferTable] = [:]

    private init() {}

    @discardableResult
    func captureBaseline(
        for displayID: CGDirectDisplayID,
        force: Bool = false
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if !force, baselines[displayID] != nil {
            return true
        }
        guard let table = readCurrentTable(displayID: displayID) else {
            return false
        }
        baselines[displayID] = table
        return true
    }

    @discardableResult
    func apply(
        to displayID: CGDirectDisplayID,
        brightness: Double,
        redMultiplier: Double,
        greenMultiplier: Double,
        blueMultiplier: Double
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if baselines[displayID] == nil {
            baselines[displayID] = readCurrentTable(displayID: displayID)
        }
        guard let baseline = baselines[displayID], baseline.count > 0 else {
            return false
        }

        let safeBrightness = min(max(brightness, 0), 1)
        let redScale = safeBrightness * min(max(redMultiplier, 0), 1)
        let greenScale = safeBrightness * min(max(greenMultiplier, 0), 1)
        let blueScale = safeBrightness * min(max(blueMultiplier, 0), 1)

        if
            abs(redScale - 1) < 0.0001,
            abs(greenScale - 1) < 0.0001,
            abs(blueScale - 1) < 0.0001
        {
            return setTable(baseline, displayID: displayID)
        }

        let adjusted = TransferTable(
            red: baseline.red.map { min(max($0 * Float(redScale), 0), 1) },
            green: baseline.green.map { min(max($0 * Float(greenScale), 0), 1) },
            blue: baseline.blue.map { min(max($0 * Float(blueScale), 0), 1) }
        )
        return setTable(adjusted, displayID: displayID)
    }

    @discardableResult
    func applyVisualCalibration(
        to displayID: CGDirectDisplayID,
        calibration: VisualMatchCalibration
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if baselines[displayID] == nil {
            baselines[displayID] = readCurrentTable(displayID: displayID)
        }
        guard let baseline = baselines[displayID], baseline.count > 0 else {
            return false
        }

        let scales = calibration.normalizedChannelScales
        func adjusted(
            _ values: [CGGammaValue],
            scale: Double
        ) -> [CGGammaValue] {
            values.map {
                CGGammaValue(
                    calibration.adjustedValue(
                        Double($0),
                        channelScale: scale
                    )
                )
            }
        }

        return setTable(
            TransferTable(
                red: adjusted(baseline.red, scale: scales.red),
                green: adjusted(baseline.green, scale: scales.green),
                blue: adjusted(baseline.blue, scale: scales.blue)
            ),
            displayID: displayID
        )
    }

    @discardableResult
    func restoreBaseline(for displayID: CGDirectDisplayID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let baseline = baselines[displayID] else {
            return false
        }
        return setTable(baseline, displayID: displayID)
    }

    func invalidate(displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        baselines.removeValue(forKey: displayID)
    }

    func invalidateAll() {
        lock.lock()
        defer { lock.unlock() }
        baselines.removeAll()
    }

    private func readCurrentTable(
        displayID: CGDirectDisplayID
    ) -> TransferTable? {
        let capacity = CGDisplayGammaTableCapacity(displayID)
        guard capacity > 0 else { return nil }

        var red = [CGGammaValue](repeating: 0, count: Int(capacity))
        var green = [CGGammaValue](repeating: 0, count: Int(capacity))
        var blue = [CGGammaValue](repeating: 0, count: Int(capacity))
        var sampleCount: UInt32 = 0

        let result = CGGetDisplayTransferByTable(
            displayID,
            capacity,
            &red,
            &green,
            &blue,
            &sampleCount
        )
        guard result == .success, sampleCount > 0 else { return nil }

        let count = Int(min(sampleCount, capacity))
        return TransferTable(
            red: Array(red.prefix(count)),
            green: Array(green.prefix(count)),
            blue: Array(blue.prefix(count))
        )
    }

    private func setTable(
        _ table: TransferTable,
        displayID: CGDirectDisplayID
    ) -> Bool {
        guard table.count > 0 else { return false }
        let result = table.red.withUnsafeBufferPointer { redBuffer in
            table.green.withUnsafeBufferPointer { greenBuffer in
                table.blue.withUnsafeBufferPointer { blueBuffer in
                    CGSetDisplayTransferByTable(
                        displayID,
                        table.count,
                        redBuffer.baseAddress,
                        greenBuffer.baseAddress,
                        blueBuffer.baseAddress
                    ) == .success
                }
            }
        }
        guard result else { return false }
        guard let readback = readCurrentTable(displayID: displayID) else {
            return false
        }
        return tablesAreEquivalent(table, readback)
    }

    private func tablesAreEquivalent(
        _ expected: TransferTable,
        _ actual: TransferTable
    ) -> Bool {
        let count = Int(min(expected.count, actual.count))
        guard count > 1 else { return false }
        let indices = Set([
            0,
            count / 4,
            count / 2,
            count * 3 / 4,
            count - 1
        ])
        let tolerance: CGGammaValue = 0.005
        for index in indices {
            if
                abs(expected.red[index] - actual.red[index]) > tolerance ||
                abs(expected.green[index] - actual.green[index]) > tolerance ||
                abs(expected.blue[index] - actual.blue[index]) > tolerance
            {
                return false
            }
        }
        return true
    }
}
