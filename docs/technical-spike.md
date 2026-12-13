# Phase 0 技術検証

## 結果

2026-12-13にApple M4、macOS 27.0.1（26A434）、内蔵60 Hzディスプレイ、Xcode 27.2で検証した。

| 対象 | 結果 |
| --- | --- |
| Apple Silicon向けリリースビルド | 成功。アドホック署名、バンドル内ライセンス、常駐アプリとしての起動を確認 |
| macOS 27のAPI | `SLEventSetIOHIDEvent`、`SLEventCopyIOHIDEvent`、`HIDEvent` の必要なメソッドを解決できた |
| `CGEventSetHIDEvent` / `CGEventSetIOHIDEvent` | ローカルのCoreGraphicsでエクスポートを確認できなかった。Mac Mouse Fixの同名関数は自前のラッパー |
| HIDイベントの往復 | 全4フェーズで生成とシリアライズ後の読み戻しに成功。イベント種別、座標、水平軸、進捗、終了速度を照合 |
| 旧形式の生成 | 同じ27.0.1のプロセス内で、旧CGEventフィールド形式の4フェーズを生成して読み戻せた |
| ドラッグロジック | XCTest 5件成功。デッドゾーン、入力集約、途中停止、反転、短距離キャンセル、距離と速度による確定を確認 |
| Dock/WindowServerへの配信と画面応答 | 27.0.1の実機で、ドラッグ中の追従、途中停止、反転、キャンセル、左右の確定をユーザーが確認 |

この構成では、ネイティブの画面追従から左右への確定までを確認できた。実機結果をPhase 1の基準とする。別のOS、マウス機種、複数ディスプレイ、標準の3本指スワイプとの比較計測は、[実機テスト計画](test-plan.md) に沿って追加評価する。

### 同日の権限設定後の再検証

署名が異なるDebug版とRelease版のアプリIDを分離した後、Release版をmacOSの設定から再許可した。実機のRelease版でアクセシビリティ、入力監視、イベント送信がすべて許可済みになり、120 Hz設定でCGEventTapの開始を確認した。

内蔵の60 Hzディスプレイに3つのデスクトップを用意し、ユーザーがOption＋Shift＋クリックでドラッグした。移動に合わせて画面が動き、クリックを保持して1〜2秒止まると画面が止まり、逆方向へ動かすと画面も戻った。少しずれた位置でクリックを離すと、元のデスクトップに滑らかに戻った。隣の画面が大きく見える位置からクリックを離すと左右とも滑らかに切り替わり、複数回の往復でも画面やポインターは固まらなかった。往復回数は未計測で、20回の耐久条件は保留する。

## 方式選定

- **Mac Mouse Fix** の現行 `master`（`eccb787`）と安定版3.1.0（`603646c`）を確認した。3.1.0はmacOS 27での3本指相当ジェスチャーの復旧を公表している。現行の `TouchSimulator` は27系でHIDペイロードに切り替え、旧形式には終了イベントの再送処理を持つ。標準ブランチのブリッジでは固定オフセットへの書き込みが残っている。 [現行TouchSimulator](https://github.com/noah-nuebling/mac-mouse-fix/blob/eccb787b86e872aa486ab5c4fdb4d23f01ddd3ee/Helper/Core/Touch/TouchSimulator.m) · [現行ブリッジ](https://github.com/noah-nuebling/mac-mouse-fix/blob/eccb787b86e872aa486ab5c4fdb4d23f01ddd3ee/Shared/IOKit/CGEventHIDEventBridge.m) · [3.1.0リリース](https://github.com/noah-nuebling/mac-mouse-fix/releases/tag/3.1.0)
- **互換性の議論**では、#1871が27ベータの連続ジェスチャー障害、#1876がキー入力での暫定回避、#2026とPR #2025が高ポーリングレート時のイベント過多を扱う。PR #1936と#1924のSkyLightセッター方式を調べ、27系では `SLEventSetIOHIDEvent` を動的に解決する方式を採用した。進捗と終了速度の符号をそろえる。 [#1871](https://github.com/noah-nuebling/mac-mouse-fix/issues/1871) · [#1876](https://github.com/noah-nuebling/mac-mouse-fix/issues/1876) · [#2026](https://github.com/noah-nuebling/mac-mouse-fix/issues/2026) · [PR #2025](https://github.com/noah-nuebling/mac-mouse-fix/pull/2025) · [PR #1936](https://github.com/noah-nuebling/mac-mouse-fix/pull/1936) · [PR #1924](https://github.com/noah-nuebling/mac-mouse-fix/pull/1924)
- **dockswipe**（`1a761f6`）に基づき、旧形式の水平進捗、イベントフェーズ、補助のgestureイベントを実装した。MITライセンスをアプリとリポジトリに収録した。 [dockswipe.m](https://github.com/oomol-lab/dockswipe/blob/1a761f6f47bdb3259bdbac5d207fefd82fe364d8/dockswipe.m) · [ライセンス](https://github.com/oomol-lab/dockswipe/blob/1a761f6f47bdb3259bdbac5d207fefd82fe364d8/LICENSE)
- **iss**（`13d5dfb`）は実際のスワイプを受けて即時切り替えを行う。27系用のシリアライズ形式と方向の参考にした。SpaceFlowでは速度をつけて即時切り替えするイベント列や、生のHIDキューバイト列の組み立てを採用していない。 [iss.c](https://github.com/joshuarli/iss/blob/13d5dfbba1aaf1e711ca8b6896e3b9b2680dc76e/iss.c) · [ライセンス](https://github.com/joshuarli/iss/blob/13d5dfbba1aaf1e711ca8b6896e3b9b2680dc76e/LICENSE)

Mac Mouse Fixとissは方式の調査に使用した。実装コードやヘッダーの転載・組み込みはdockswipeに由来する旧形式のフィールド設定に限る。

## 画面検証で問題が出た場合

1. 反応が一切ない場合は、権限、隣接デスクトップ、メニューの「検証中」表示を確認する。前提がそろっても動かない場合は、イベントの配送位置、CGEventとHIDイベントの時刻およびDock側の受理条件を調べる。
2. 途中追従するが終了時だけ跳ね返る場合は、実トラックパッドの終了フェーズと比較し、進捗と速度の符号、速度の上限、確定しきい値を切り分ける。
3. 画面が途中で固まる場合は、フレームの欠落と終了の欠落を切り分ける。27系で終了再送を比較する場合は、次のBeganをまたがない条件で行う。旧形式では200 ms後の再送を1回だけ行う。
4. 不具合が再現するOSビルドは対応表に記録し、修正の実機確認まで対応済みとしない。
