import ArgumentParser
import Foundation
import _Concurrency

let version = "1.0.0"

// ==========================================
// 1. MPC コマンド制御（低レイヤー処理の隠蔽）
// ==========================================
struct MPC {
    /// 外部プロセス(mpc)を実行して、出力を文字列で受け取る
    static func run(arguments: [String], silent: Bool = false) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["mpc"] + arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        // チラつき・ゴミ防止のミュート処理
        process.standardError = silent ? Pipe() : FileHandle.standardError

        try? process.run()
        process.waitUntilExit()

        if silent { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

// ==========================================
// 2. データモデル
// ==========================================
struct MPCVolumeModel {
    private(set) var volume: Int = 0
    private(set) var mpcLines: [String] = []

    /// 現在の mpc の状態を完全に同期する
    static func fetchCurrentState() -> MPCVolumeModel {
        let output = MPC.run(arguments: [])
        let lines = output.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var volNum = 0
        for line in lines {
            if let prefixRange = line.range(of: "volume:") {
                let searchRange = prefixRange.upperBound..<line.endIndex
                if let suffixRange = line.range(of: "%", range: searchRange) {
                    let volStr = line[prefixRange.upperBound..<suffixRange.lowerBound]
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    volNum = Int(volStr) ?? 0
                }
            }
        }
        return MPCVolumeModel(volume: volNum, mpcLines: lines)
    }

    /// 音量を更新し、モデル内部の最新ステータスを再取得する
    mutating func updateVolume(diff: Int) {
        let nextVol = max(0, min(self.volume + diff, 100))
        _ = MPC.run(arguments: ["volume", "\(nextVol)"], silent: true)
        self = Self.fetchCurrentState()
    }

    /// TUI描画用のバッファ行配列を出力
    func renderLines() -> [String] {
        let barWidth = 30
        let filled = max(0, min(self.volume * barWidth / 100, barWidth))
        let bar =
            String(repeating: "■", count: filled) + String(repeating: " ", count: barWidth - filled)

        return [
            "mpcvol-swift v\(version)",
            "[\(bar)]  \(self.volume)%",
        ]
    }
}

// ==========================================
// 3. Linux 用 端末制御（Raw Mode / 画面制御）
// ==========================================
struct TerminalController {
    private var originalTermios = termios()

    /// ANSI エスケープシーケンスの定義
    enum ANSI {
        static let hideCursor = "\u{1B}[?25l"
        static let showCursor = "\u{1B}[?25h"
        static let clearLine = "\u{1B}[J"
        static func moveUp(_ lines: Int) -> String {
            return "\r\u{1B}[\(lines)A"
        }
    }

    mutating func enableRawMode() {
        tcgetattr(0, &originalTermios)
        var raw = originalTermios
        // 行バッファ(ICANON)とエコーバック(ECHO)を解除
        raw.c_lflag &= ~tcflag_t(ICANON | ECHO)
        raw.c_cc.16 = 0  // VMIN: 即時復帰
        raw.c_cc.17 = 5  // VTIME: 500ms タイムアウト
        tcsetattr(0, TCSAFLUSH, &raw)
    }

    func disableRawMode() {
        var term = originalTermios
        tcsetattr(0, TCSAFLUSH, &term)
    }

    func writeRaw(_ text: String) {
        write(1, text, text.utf8.count)
        try? FileHandle.standardOutput.synchronize()
    }
}

// ==========================================
// 4. キー入力のパース
// ==========================================
enum KeyInput {
    case up, down, right, left
    case quit
    case unknown

    static func parse(buffer: [UInt8], count: Int) -> KeyInput {
        guard count > 0 else { return .unknown }

        // 矢印キー（マルチバイト・エスケープシーケンス）
        if count >= 3 && buffer[0] == 27 && buffer[1] == 91 {
            switch buffer[2] {
            case 65: return .up
            case 66: return .down
            case 67: return .right
            case 68: return .left
            default: return .unknown
            }
        }

        // 単一文字 (Ctrl+C: 3, Esc: 27, 'q': 113)
        let ch = buffer[0]
        if ch == 3 || ch == 27 || ch == 113 {
            return .quit
        }

        return .unknown
    }
}

// ==========================================
// 5. メインアプリケーション
// ==========================================
@main
struct MPCVolumeApp: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mpcvol",
        abstract: "mpc volume controller with inline TUI",
        version: version
    )

    @Argument(help: "音量の変更値 (例: +5, -5, 50)")
    var volumeChange: String?

    mutating func run() async throws {
        // --- 1. 引数が指定された場合のダイレクト実行 ---
        if let change = volumeChange {
            _ = MPC.run(arguments: ["volume", change])
            let model = MPCVolumeModel.fetchCurrentState()
            if let volLine = model.mpcLines.first(where: { $0.hasPrefix("volume:") }) {
                print(volLine)
            }
            return
        }

        // --- 2. インライン TUI モード ---
        var model = MPCVolumeModel.fetchCurrentState()
        var terminal = TerminalController()

        terminal.enableRawMode()
        terminal.writeRaw(TerminalController.ANSI.hideCursor)

        // 終了時のお片付けを確実に保証
        defer {
            let cleanupCmd = "\n" + TerminalController.ANSI.showCursor
            terminal.writeRaw(cleanupCmd)
            terminal.disableRawMode()
        }

        var previousLineCount = 0

        // レンダリング用クロージャ
        let render = { (m: MPCVolumeModel) in
            var output = ""
            // 2行出力のうち「1行分だけ上に上がる」元のロジックを継承
            if previousLineCount > 0 {
                output +=
                    TerminalController.ANSI.moveUp(previousLineCount - 1)
                    + TerminalController.ANSI.clearLine
            }

            let uiLines = m.renderLines()
            previousLineCount = uiLines.count
            output += uiLines.joined(separator: "\n")

            terminal.writeRaw(output)
        }

        // 初回描画
        render(model)

        // メインループ
        var shouldQuit = false
        while !shouldQuit {
            var buffer = [UInt8](repeating: 0, count: 8)
            let readCount = read(0, &buffer, buffer.count)

            if readCount <= 0 {
                await Task.yield()
                continue
            }

            var hasChanged = false

            // 💡 綺麗に構造化された Enum で分岐処理
            switch KeyInput.parse(buffer: buffer, count: readCount) {
            case .up:
                model.updateVolume(diff: 5)
                hasChanged = true
            case .down:
                model.updateVolume(diff: -5)
                hasChanged = true
            case .right:
                model.updateVolume(diff: 1)
                hasChanged = true
            case .left:
                model.updateVolume(diff: -1)
                hasChanged = true
            case .quit:
                shouldQuit = true
            case .unknown:
                break
            }

            if hasChanged {
                render(model)
            }
        }
    }
}
