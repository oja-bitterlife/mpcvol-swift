import ArgumentParser
import Foundation

// ==========================================
// 1. データモデル：mpc から情報を取り出す
// ==========================================
struct MPCVolumeModel {
    var volume: Int = 0
    var mpcLines: [String] = []

    static func fetchCurrentState() -> MPCVolumeModel {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["mpc"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try? process.run()
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return MPCVolumeModel() }

        let cleanedLines = output.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var volNum = 0
        for line in cleanedLines {
            if let prefixRange = line.range(of: "volume:") {
                let searchRange = prefixRange.upperBound..<line.endIndex
                if let suffixRange = line.range(of: "%", range: searchRange) {
                    let volStr = line[prefixRange.upperBound..<suffixRange.lowerBound]
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    volNum = Int(volStr) ?? 0
                }
            }
        }

        return MPCVolumeModel(volume: volNum, mpcLines: cleanedLines)
    }

    mutating func updateVolume(diff: Int) {
        let nextVol = max(0, min(self.volume + diff, 100))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["mpc", "volume", "\(nextVol)"]

        // 💡 mpcの出力を完全にミュート（チラつき・ゴミの完全防止）
        let silentPipe = Pipe()
        process.standardOutput = silentPipe
        process.standardError = silentPipe

        try? process.run()
        process.waitUntilExit()

        self = Self.fetchCurrentState()
    }

    func view() -> [String] {
        var lines: [String] = []

        let barWidth = 30
        let filled = max(0, min(self.volume * barWidth / 100, barWidth))
        let bar =
            String(repeating: "■", count: filled) + String(repeating: " ", count: barWidth - filled)

        // 💡 1行目：バージョン
        lines.append("mpcvol-swift v1.0.0")
        // 💡 2行目：現在のボリュームとコンパクトなバー
        lines.append("[\(bar)]  \(self.volume)%")

        return lines
    }
}

// ==========================================
// 2. Linux 用の非ブロッキング・キー入力制御
// ==========================================
struct RawModeTracker {
    var originalTermios = termios()

    mutating func enableRawMode() {
        // 標準入力(0)の現在の端末属性を取得
        tcgetattr(0, &originalTermios)

        var raw = originalTermios
        // ICANON (行バッファリング) と ECHO (入力のエコーバック) をオフにする
        raw.c_lflag &= ~tcflag_t(ICANON | ECHO)
        // 最小入力バイト数を0、タイムアウトを0.5秒（500ms）に設定（非ブロック読み込み）
        raw.c_cc.16 = 0  // VMIN
        raw.c_cc.17 = 5  // VTIME

        tcsetattr(0, TCSAFLUSH, &raw)
    }

    func disableRawMode() {
        var term = originalTermios
        tcsetattr(0, TCSAFLUSH, &term)
    }
}

// ==========================================
// 3. メインアプリケーション
// ==========================================
@main
struct MPCVolumeApp: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mpcvol",
        abstract: "mpc volume controller with inline TUI"
    )

    @Argument(help: "音量の変更値 (例: +5, -5, 50)")
    var volumeChange: String?

    mutating func run() async throws {
        if let change = volumeChange {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["mpc", "volume", change]
            try? process.run()
            process.waitUntilExit()

            let model = MPCVolumeModel.fetchCurrentState()
            if let volLine = model.mpcLines.first(where: { $0.hasPrefix("volume:") }) {
                print(volLine)
            }
            return
        }

        // --- インラインTUIモード ---
        var model = MPCVolumeModel.fetchCurrentState()
        var tracker = RawModeTracker()
        tracker.enableRawMode()

        // 💡 起動時にカーソルを非表示にする
        print("\u{1B}[?25l", terminator: "")
        try? FileHandle.standardOutput.synchronize()

        defer {
            // 改行（\n）を1ついれてプロンプトの被りを防ぎ、カーソルを表示に戻して、ローモードを解除
            let exitCmd = "\n\u{1B}[?25h"
            write(1, exitCmd, exitCmd.utf8.count)
            try? FileHandle.standardOutput.synchronize()

            tracker.disableRawMode()
        }

        var lineCount = 0

        // 描画ロジック
        let render = { (m: MPCVolumeModel) in
            // 💡 lineCount（2行）ではなく、1行減らして「1行だけ上に上がる」ように変更
            if lineCount > 0 {
                let resetCmd = "\r\u{1B}[\(lineCount - 1)A\u{1B}[J"
                write(1, resetCmd, resetCmd.utf8.count)
            }

            let uiLines = m.view()
            lineCount = uiLines.count

            // 全行を改行コード（\n）で結合して生出力（末尾改行なし）
            let fullOutput = uiLines.joined(separator: "\n")
            write(1, fullOutput, fullOutput.utf8.count)

            try? FileHandle.standardOutput.synchronize()
        }

        render(model)

        var shouldQuit = false
        while !shouldQuit {
            var buffer = [UInt8](repeating: 0, count: 8)
            let readCount = read(0, &buffer, buffer.count)

            if readCount <= 0 {
                await Task.yield()
                continue
            }

            var hasChanged = false

            // 矢印キーなどのマルチバイト・エスケープシーケンスの解析
            if readCount >= 3 && buffer[0] == 27 && buffer[1] == 91 {
                switch buffer[2] {
                case 65:  // 上矢印 [A
                    model.updateVolume(diff: 5)
                    hasChanged = true
                case 66:  // 下矢印 [B
                    model.updateVolume(diff: -5)
                    hasChanged = true
                case 67:  // 右矢印 [C
                    model.updateVolume(diff: 1)
                    hasChanged = true
                case 68:  // 左矢印 [D
                    model.updateVolume(diff: -1)
                    hasChanged = true
                default:
                    break
                }
            } else {
                // 単一キー（q や Ctrl+C）
                let ch = buffer[0]
                if ch == 3 || ch == 27 || ch == 113 {  // Ctrl+C, Esc, 'q'
                    shouldQuit = true
                }
            }

            if hasChanged {
                render(model)
            }
        }
    }
}
