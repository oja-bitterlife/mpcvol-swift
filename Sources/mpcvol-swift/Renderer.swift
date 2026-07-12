import Foundation

struct Renderer {
    private var previousLineCount: Int = 0
    private var terminal: TerminalController

    init(terminal: TerminalController) {
        self.terminal = terminal
    }

    mutating func render(_ model: MPCVolumeModel) {
        var output = ""

        // 2行出力のうち「1行分だけ上に上がる」元のロジックを継承
        if previousLineCount > 0 {
            output +=
                TerminalController.ANSI.moveUp(previousLineCount - 1)
                + TerminalController.ANSI.clearLine
        }

        let uiLines = model.renderLines()
        previousLineCount = uiLines.count
        output += uiLines.joined(separator: "\n")

        terminal.writeRaw(output)
    }
}
