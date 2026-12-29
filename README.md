# 宵の環 | Ring of Dusk

[ブラウザで遊ぶ](https://biwakonbu.github.io/boxel-games/ring-of-dusk/) · [Godot プロジェクト](project/) · [ブラウザ版のファイル](https://github.com/co-routine/ring-of-dusk/tree/gh-pages)

日が沈む塔の上で、騎士と空飛ぶ番人が対峙します。盾を構える向きと、たった一度の反撃を決めるタイミングが鍵です。

![夕暮れの塔で騎士と番人が対峙する場面](docs/duel.png)

## 最初の一戦

動き出すと戦闘が始まります。番人の方を向き、光弾が届く少し前に `Z` を一度。守りが開いたら、核のそばまで進んで `X` で斬ります。一撃目のあとに番人は反対側に移ります。向き直ってもう一度受けて斬り、最後に宝箱まで歩くとクリアです。

| キー | 操作 |
| --- | --- |
| 矢印 / WASD | 8方向に移動し、向きを変える |
| Z / X | 盾を構える / 斬る |
| 1 / 2 / 3 | 輪郭 / 配色 / 動きの緩急を切り替える |
| R | 演出設定を保ったままやり直す |

## サンプルとして読む

騎士の待機・歩行・防御・斬撃には、同じ立体モデルを8方向から撮った[画像](project/Sheets/)を使います。左右反転せず、盾と剣を持つ手の違いを保ちます。画面は 640 × 360、更新は毎秒60回、音はありません。

[戦闘の判定](project/Stage/sim.gd)、[入力と表示の更新](project/Stage/main.gd)、[騎士の描画](project/Stage/actor.gd) を分けています。[設定](project/profile.json) を変えると、盾が光弾を防ぐ時間や、斬撃を当てる瞬間を比較できます。

## 手元で動かす

[Godot 4.8](https://godotengine.org/download/archive/4.8-stable/) の標準版で [project.godot](project/project.godot) をインポートし、F5 で起動します。素材は同梱しており、Boxel Editor は不要です。

ウィンドウを開かずに検証するには、リポジトリのルートで以下を実行します。`godot` には手元の実行ファイルのパスも指定できます。

```sh
godot --headless --path project --import
godot --headless --path project --script res://test_duel.gd
```

入力の記録から、盾で受けて斬る一連の操作、宝箱での勝利、再開、防御しない場合の敗北を検証します。

ブラウザ版は WebGL 2 と WebAssembly を使います。タッチでは左のスティックをドラッグし、右のボタンで操作できます。標準の Web 書き出しは Godot の同じ版のエクスポートテンプレートをインストールし、`build/` を作ってから `godot --headless --path project --export-release Web` を実行します。公開版の操作パネルは [gh-pages](https://github.com/co-routine/ring-of-dusk/tree/gh-pages) にあります。

## ライセンス

© 2026 Ring of Dusk contributors

| 対象 | ライセンス |
| --- | --- |
| コード、シーン、シェーダー、設定、文章 | [MIT](LICENSE) |
| ゲームの画像・スプライトと掲載画像 | [CC BY 4.0](LICENSES/CC-BY-4.0.txt) |

コードを複製・再配布するときは著作権表示と許諾文を添えてください。画像のクレジット例を示します。改変時は変更点も記載してください。

> [Ring of Dusk](https://github.com/co-routine/ring-of-dusk) © 2026 Ring of Dusk contributors · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

Web 版に同梱する Godot と第三者のライブラリには[個別のライセンス](https://biwakonbu.github.io/boxel-games/ring-of-dusk/credits.html)が適用されます。
