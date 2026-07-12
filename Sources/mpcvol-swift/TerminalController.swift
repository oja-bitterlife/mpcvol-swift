import Foundation

// ==========================================
// Linux 用 端末制御（Raw Mode / 画面制御）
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
