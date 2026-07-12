# mpcvol-swift
mpc volume controller on swift

## Description
ほぼGeminiさんに作ってもらった、カーソルキーでmpcの音量を変えるコマンドラインユーティリティーです。

mpc volumeだと音量の変化がわからないのでTUIで操作できるようにしたものです。

実際に聞きながら音量を変えられるのが便利だと思います。

![alt text](<assets/スクリーンショット 2026-07-11 212246.png>)

Swiftの学習目的でGo版のものをGeminiさんと一緒に移植してみましたが、結構大変でした……

## Usage

### Command Line Mode

```bash
# Set volume to an absolute percentage (0-100)
$ mpcvol 70

# Relative adjustment (Increase by 5%)
$ mpcvol +5

# Relative adjustment (Decrease by 5%)
# Note: Use `--` before negative numbers to prevent them from being treated as options.
$ mpcvol -- -5
```

## TUI Mode (Interactive)
```
Key Controls:
    ↑ / ↓   : Adjust volume by 5%
    ← / →   : Adjust volume by 1%
Exit:
    q / Esc / Ctrl+C
```