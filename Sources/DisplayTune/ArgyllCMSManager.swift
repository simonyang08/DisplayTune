import ColorSync
import CoreGraphics
import DisplayTuneColorProfiles
import Foundation

struct ArgyllChoice: Identifiable, Hashable {
    let index: Int
    let title: String

    var id: Int { index }
}

@MainActor
final class ArgyllCMSManager: ObservableObject {
    enum ToolStatus: Equatable {
        case checking
        case unavailable
        case ready(String)

        var title: String {
            switch self {
            case .checking: return "正在检测 ArgyllCMS…"
            case .unavailable: return "未安装 ArgyllCMS"
            case let .ready(path): return "ArgyllCMS 已就绪 · \(path)"
            }
        }
    }

    @Published private(set) var toolStatus: ToolStatus = .checking
    @Published private(set) var displays: [ArgyllChoice] = []
    @Published private(set) var instruments: [ArgyllChoice] = []
    @Published var selectedDisplayIndex = 1
    @Published var selectedInstrumentIndex = 1
    @Published var targetLuminance = 120
    @Published private(set) var log = ""
    @Published private(set) var isRunning = false
    @Published private(set) var completedProfileURL: URL?

    private var runningProcess: Process?
    private var inputPipe: Pipe?
    private var outputPipe: Pipe?

    init() {
        probe()
    }

    deinit {
        runningProcess?.terminate()
        outputPipe?.fileHandleForReading.readabilityHandler = nil
    }

    func probe() {
        toolStatus = .checking
        completedProfileURL = nil
        Task.detached(priority: .userInitiated) {
            let dispcal = Self.findExecutable(named: "dispcal")
            let spotread = Self.findExecutable(named: "spotread")
            guard let dispcal, let spotread else {
                await MainActor.run {
                    self.toolStatus = .unavailable
                    self.displays = []
                    self.instruments = []
                    self.log = "请先安装 ArgyllCMS：brew install argyll-cms"
                }
                return
            }

            let displayOutput = Self.runProbe(executable: dispcal)
            let instrumentOutput = Self.runProbe(executable: spotread)
            let displayChoices = ArgyllCMSProbeParser.parseChoices(
                displayOutput,
                preferredKeywords: ["display", "screen", "lcd", "vg2481", "color"]
            ).map { ArgyllChoice(index: $0.index, title: $0.title) }
            let instrumentChoices = ArgyllCMSProbeParser.parseChoices(
                instrumentOutput,
                preferredKeywords: [
                    "usb", "i1", "x-rite", "calibrite", "spyder",
                    "colormunki", "datacolor", "spectro", "colorimeter"
                ]
            ).map { ArgyllChoice(index: $0.index, title: $0.title) }

            await MainActor.run {
                self.toolStatus = .ready(dispcal.deletingLastPathComponent().path)
                self.displays = displayChoices.isEmpty
                    ? [ArgyllChoice(index: 1, title: "显示器 1（ArgyllCMS 默认）")]
                    : displayChoices
                self.instruments = instrumentChoices.isEmpty
                    ? [ArgyllChoice(index: 1, title: "校色仪 1（连接后重新检测）")]
                    : instrumentChoices
                self.selectedDisplayIndex = self.displays.first?.index ?? 1
                self.selectedInstrumentIndex = self.instruments.first?.index ?? 1
                self.log = [
                    "显示器检测：",
                    displayOutput,
                    "",
                    "校色仪检测：",
                    instrumentOutput
                ].joined(separator: "\n")
            }
        }
    }

    func startCalibration(displayName: String) {
        guard
            !isRunning,
            let executable = Self.findExecutable(named: "dispcal")
        else {
            log = "ArgyllCMS dispcal 不可用"
            return
        }

        let safeName = displayName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DisplayTune-Argyll-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: workDirectory,
                withIntermediateDirectories: true
            )
        } catch {
            log = "无法创建测量目录：\(error.localizedDescription)"
            return
        }

        let outputProfile = workDirectory.appendingPathComponent(
            "DisplayTune Measured - \(safeName).icc"
        )
        let outputBase = workDirectory.appendingPathComponent("measurement")
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.currentDirectoryURL = workDirectory
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        process.arguments = [
            "-v",
            "-d", String(selectedDisplayIndex),
            "-c", String(selectedInstrumentIndex),
            "-m",
            "-q", "m",
            "-t", "6500",
            "-gs",
            "-b", String(min(max(targetLuminance, 80), 200)),
            "-F",
            "-P", "0.5,0.5,1.0",
            "-o", outputProfile.path,
            "-O", "DisplayTune Measured - \(safeName)",
            outputBase.path
        ]

        log = "正在启动校色仪测量…\n"
        completedProfileURL = nil
        isRunning = true
        runningProcess = process
        inputPipe = input
        outputPipe = output

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else {
                return
            }
            Task { @MainActor in
                self?.log.append(text)
            }
        }

        process.terminationHandler = { [weak self] process in
            CGDisplayRestoreColorSyncSettings()
            Task { @MainActor in
                guard let self else { return }
                self.outputPipe?.fileHandleForReading.readabilityHandler = nil
                self.isRunning = false
                self.runningProcess = nil
                self.inputPipe = nil
                self.outputPipe = nil

                if
                    process.terminationStatus == 0,
                    FileManager.default.fileExists(atPath: outputProfile.path),
                    Self.verifyProfile(at: outputProfile)
                {
                    self.completedProfileURL = outputProfile
                    self.log.append("\n测量完成，ICC 已通过 ColorSync 验证。\n")
                } else {
                    self.log.append(
                        "\n测量未完成或 ICC 验证失败，退出码 \(process.terminationStatus)。\n"
                    )
                }
            }
        }

        do {
            try process.run()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            isRunning = false
            runningProcess = nil
            inputPipe = nil
            outputPipe = nil
            log.append("启动失败：\(error.localizedDescription)")
        }
    }

    func sendContinue() {
        guard isRunning else { return }
        try? inputPipe?.fileHandleForWriting.write(contentsOf: Data("\n".utf8))
    }

    func cancel() {
        runningProcess?.terminate()
        CGDisplayRestoreColorSyncSettings()
    }

    private nonisolated static func findExecutable(named name: String) -> URL? {
        let environmentPaths = ProcessInfo.processInfo.environment["PATH"]?
            .split(separator: ":")
            .map(String.init) ?? []
        let roots = environmentPaths + [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin"
        ]
        for root in roots {
            let url = URL(fileURLWithPath: root, isDirectory: true)
                .appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    private nonisolated static func runProbe(executable: URL) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = ["-?"]
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 10) {
                if process.isRunning {
                    process.terminate()
                }
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return error.localizedDescription
        }
    }

    private nonisolated static func verifyProfile(at url: URL) -> Bool {
        guard
            let unmanaged = ColorSyncProfileCreateWithURL(url as CFURL, nil)
        else {
            return false
        }
        let profile = unmanaged.takeRetainedValue()
        return ColorSyncProfileVerify(profile, nil, nil)
    }
}
