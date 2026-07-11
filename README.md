# mpcvol-swift
mpc volume controller on swift

## Description
ほぼGeminiさんに作ってもらった、カーソルキーでmpcの音量を変えるコマンドラインユーティリティーです。

mpc volumeだと音量の変化がわからないのでTUIで操作できるようにしたものです。

実際に聞きながら音量を変えられるのが便利だと思います。

![](assets/2026-03-10-20-45-36.png)

Swiftの学習目的でGo版のものをGeminiさんと一緒に移植してみましたが、結構大変でした……

## Usage

- ↑ / ↓ : 5% ずつ調整
- ← / → : 1% ずつ調整
- Enter / Esc / q : 終了
