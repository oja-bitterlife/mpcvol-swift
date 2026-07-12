import Foundation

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

        // 💡 同一ターゲット内の main.swift にある version 定数をそのまま参照できます
        return [
            "mpcvol-swift v\(version)",
            "[\(bar)]  \(self.volume)%",
        ]
    }
}
