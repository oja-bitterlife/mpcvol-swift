import ArgumentParser
import Foundation
import _Concurrency

let version = "1.0.1"

// ==========================================
// キー入力のパース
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
// メインアプリケーション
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
