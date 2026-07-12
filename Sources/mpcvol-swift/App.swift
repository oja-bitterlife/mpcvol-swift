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
            return [
                65: .up,
                66: .down,
                67: .right,
                68: .left,
            ][buffer[2]] ?? .unknown
        }

        // 単一文字 (Ctrl+C: 3, Esc: 27, 'q': 113)
        if [3, 27, 113].contains(buffer[0]) { return .quit }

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

    @Argument(help: "音量の変更値 (例: +5, -- -5, 50)")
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

        // rendererを初期化して最初の描画を行う
        var renderer = Renderer(terminal: terminal)
        renderer.render(model)

        // メインループ
        MAIN_LOOP: while true {
            var buffer = [UInt8](repeating: 0, count: 8)
            let readCount = read(0, &buffer, buffer.count)

            if readCount <= 0 {
                await Task.yield()
                continue
            }

            // キー入力で分岐処理
            let keyInput = KeyInput.parse(buffer: buffer, count: readCount)
            if keyInput == .quit {
                break MAIN_LOOP
            } else if let diff = [
                .up: 5,
                .down: -5,
                .right: 1,
                .left: -1,
            ][keyInput] {
                model.updateVolume(diff: diff)
                renderer.render(model)
            }
        }
    }
}
