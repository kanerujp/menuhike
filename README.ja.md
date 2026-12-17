<h1>
  <picture><source media="(prefers-color-scheme: dark)" srcset="logo/menuhike-polygon-dark.svg"><img src="logo/menuhike-polygon.svg" width="400" alt="Menu Hike"></picture>
</h1>

[English](README.md) | 日本語

Macのメニューバーを整理する小さなアプリです。アイコンの出し入れと、Macの使用状況の表示だけに絞っています。

開発中です（0.1）。配布はまだしていません。

<p>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/panel-cpu-dark.png"><img src="docs/panel-cpu-light.png" width="260" align="top" alt="CPUのパネル"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/panel-memory-dark.png"><img src="docs/panel-memory-light.png" width="260" align="top" alt="メモリのパネル"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/panel-network-dark.png"><img src="docs/panel-network-light.png" width="260" align="top" alt="通信量のパネル"></picture>
</p>

## できること

- **アイコンを隠す：** 選んだアプリのアイコンを、「m」のクリックで出し入れします。塗りの「m」は非表示中、線の「m」は表示中です。
- **macOSのアイコンも：** Wi-Fi、Bluetooth、バッテリー、サウンドなども、同じように隠せます（時計とコントロールセンターを除く）。
- **オフのアイコンも：** システム設定でオフにしたアイコンを、隠したアイコンと一緒に出せます。
- **自動で隠す：** 出したアイコンを、5秒から1分の間で選んだ時間のあとに隠せます。
- **左にまとめる：** 隠すアイコンを「m」の左に集めます。オフにすると元の並びに戻ります。
- **間隔を変える：** アイコンの間隔を、macOSの標準より狭くできます。
- **すき間を作る：** 幅を選べる空のアイコンを置いて、アイコンをグループに分けられます。
- **使用状況を出す：** CPU、GPU、メモリ、通信量から選んで、メニューバーに表示します。
- **詳しく見る：** 数字を押すと、直近5分のグラフ、上位のプロセス、メモリの内訳、内部IPと外部IPなどを表示します。
- **一般の設定：** ログイン時に開くかどうかと、外観（システムに合わせる・ライト・ダーク）を選べます。

日本語と英語に対応しています。

## 動作環境

- macOS 27以降
- ビルドにはXcode 27（27.3で確認）

## ビルド

```bash
./build.sh Release
```

テスト、ビルド、翻訳もれの確認を続けて行います。できあがったアプリは `build/dd/Build/Products/Release/MenuHike.app` にあります。引数を省くとDebugでビルドします。

## 最初の設定

1. アプリを開くと、設定画面が出ます。
2. 「ファイルを選ぶ…」を押し、`group.com.apple.controlcenter.plist` を選んで許可します。
3. 隠したいアイコンを「ふだんは隠す」に移し、「反映」を押します。

「隠すアイコンを「m」の左にまとめる」を初めてオンにするときは、`com.apple.MenuBar.plist` の許可も求めます。

「m」が見当たらないときは、アプリをもう一度開くと設定画面が出ます。

## 仕組みと安全のための決まり

アイコンの出し入れは、「システム設定」の「メニューバー」にあるスイッチと同じ設定を書き換えて行います。公開されたAPIではないため、macOSのアップデートで動かなくなることがあります。

- 変える前に、対象のアプリや元の位置を `~/Library/Application Support/MenuHike/` に記録します。
- 最初に許可したとき、設定ファイルの控えを同じ場所の `Backups` に残します。
- 終了すると、隠したアイコンは表示に戻ります。強制終了などで戻らなかった場合は、アプリを開き直して「m」を押すと戻ります。
- システム設定で自分がオフにしたアプリには触りません。
- 設定の形が想定と違うときは、何も書き換えません。

間隔は `NSStatusItemSpacing` というmacOSの設定を変えます。Menu Hikeを終了しても残るので、戻すときは「標準に戻す」を選んで「反映」を押します。

- 新しい間隔になるのは、アプリを開き直したときです。選んだアプリは、「反映」のときに普通に終了して開き直します。強制終了はしません。
- セキュリティソフトやVPNのアプリは開き直しません。

## 外部との通信

外部IPを表示するときだけ、[country.is](https://country.is/) に問い合わせます。通信量のパネルを開いている間だけで、結果は5分間使い回します。Macやアプリの情報は送りません。設定の「使用状況」でオフにできます。

ほかに、アプリが外部と通信することはありません。

## 数字についての注意

- CPUとGPUは使用率です。温度は表示しません。
- 「上位のプロセス」には、WindowServerなど、macOSの一部の処理は入りません。
- 受信には、アップデートなど、macOS自身の通信が入らないことがあります。

## フォルダ

| 場所 | 中身 |
|---|---|
| `Core/` | 設定の読み書き、並べ替え、計測 |
| `MenuHike/` | 画面、メニューバーの表示、翻訳 |
| `MenuHikeTests/` | テスト |
| `logo/` | ロゴ、アプリアイコン、「m」の元データ |
| `docs/` | READMEの画像 |
| `prototype/` | 仕組みを確かめたときの試作 |

## ライセンス

コードは[MITライセンス](LICENSE)です。

「Menu Hike」の名前、ロゴ、アプリアイコン、キャラクターは対象外です。改造したものを配るときは、別の名前と絵に差し替えてください。詳しくは[BRAND.md](BRAND.md)にあります。
