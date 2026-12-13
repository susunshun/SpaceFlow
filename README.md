# SpaceFlow

SpaceFlowは、マウスのドラッグ・ホイール・ボタン操作でmacOSのSpacesを切り替えるApple Silicon向けのアプリです。

## インストール

Apple Silicon搭載Mac向けのプレビューです。ネイティブ操作の実機確認はmacOS 27.0.1の内蔵60 Hz画面で行っています。OSごとの確認状況は [macOS互換性](docs/compatibility.md) を参照してください。

1. [GitHub Releases](https://github.com/susunshun/SpaceFlow/releases) のAssetsから `SpaceFlow-*-macos-arm64.zip` をダウンロードします。ZIPと同名の `.sha256` を取得すると、両方を置いたフォルダで `shasum -a 256 -c SpaceFlow-*-macos-arm64.zip.sha256` を実行して照合できます。
2. 旧版を使用中の場合は、そのメニューから終了します。ZIPを展開し、`SpaceFlow.app` を「アプリケーション」フォルダに移して開きます。
3. プレビューはアドホック署名で、Appleの公証を受けていません。macOSが初回起動を止めた場合は、ダウンロード元とチェックサムを確認し、システム設定の「プライバシーとセキュリティ」でSpaceFlowの「このまま開く」を選びます。管理対象Macでは、この選択肢を利用できない場合があります。 [Appleの案内](https://support.apple.com/en-us/102445)
4. メニューバーの「権限を要求」から「アクセシビリティ」と「入力監視」を許可します。SpaceFlowを開き直して「有効にする」を選びます。

## ビルドと起動

Xcode 27.2で確認しています。リポジトリのルートで実行します。Xcodeを別の場所に置いている場合は `DEVELOPER_DIR` を合わせてください。

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project SpaceFlow.xcodeproj -scheme SpaceFlow \
  -destination 'platform=macOS,arch=arm64' \
  -configuration Release -derivedDataPath build build

open build/Build/Products/Release/SpaceFlow.app
```

検証中はビルド先から直接起動できます。常用の検証パスが必要なら、Finderで `SpaceFlow.app` をユーザーの「アプリケーション」フォルダにコピーし、そのコピーだけを起動してください。アプリはローカル検証用のアドホック署名でビルドされます。

ZIPを再作成するには、リポジトリのルートで次を実行します。

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./scripts/package.sh
```

`build/Phase5/dist` にZIPとSHA-256チェックサムを出力します。`SPACEFLOW_PACKAGE_BUILD_DIR` でビルド先を指定できます。スクリプトはarm64バイナリ、展開後の署名、同梱ライセンスを確認します。

## 操作

1. Mission Controlで3つのデスクトップを用意し、中央のデスクトップを選びます。
2. メニューバーの「SpaceFlow」から「権限を要求」を選びます。システム設定の「プライバシーとセキュリティ」でSpaceFlowに「アクセシビリティ」と「入力監視」を許可し、SpaceFlowを再起動します。
3. 「有効にする」を選びます。**Option＋中ボタン**（ホイールの押し込み）を押したまま横へドラッグします。中ボタンがない場合は、**Option＋Shift＋普段のクリック**を押したまま横へ動かしてください。トラックパッドでは、1本指でクリックしたまま横に動かします。確定を試す場合は、修飾キーを押したまま先にクリックを離します。
4. 途中でマウスだけを止める、逆向きに戻す、少しだけ動かしてボタンを離す、十分に動かしてから離す、を左右で試します。**Esc**でもキャンセルできます。
5. メニューの「送信頻度」で「ディスプレイ同期」「60 Hz固定」「120 Hz固定」を選べます。

緊急停止は **Control＋Option＋Shift＋Esc**、またはメニューの「すぐに無効化」です。有効・無効は再起動後も保持されます。0.1.3では、画面ロックやスリープで操作を中断し、ロック解除やスリープ復帰後は有効設定と権限を確認して入力監視を再開します。監視中は登録済みのキーとボタンの組み合わせをSpaces操作に予約します。手順と判定基準は [実機テスト計画](docs/test-plan.md) に記載しています。

### 一般設定と詳細設定

メニューの「設定…」で、ログイン時の起動、メニューバー表示、権限、動作状況を確認できます。メニューバーを非表示にした場合は、Finderで同じ `SpaceFlow.app` を開き直すと設定が表示されます。ログイン起動にmacOSの承認が必要な場合は、「システム設定でログイン項目を許可」から設定できます。詳細設定では感度、デッドゾーン、確定距離、送信頻度、デバッグログを調整できます。

### 操作の割り当て

| 操作 | 初期設定 |
| --- | --- |
| ドラッグ | Option＋中ボタン、またはOption＋Shift＋左ボタンを押しながら横へドラッグ |
| ホイール | Control＋Option＋中ボタンを押しながら回転 |
| ボタンで左・右へ切り替え | Option＋サイドボタン4（左）、ボタン5（右） |

「設定…」の「操作」で初期設定を編集できます。「追加」で操作を選び、割り当て欄をクリックします。登録したいキーを押しながら、ダイアログ内でマウスボタンを押してください。登録中は入力監視を一時停止し、登録を終えると再開します。「保存」で変更が反映されます。ドラッグとホイールは感度・反転、ボタン操作はアニメーション時間を設定できます。割り当ては再起動後も保持されます。

同じマウスボタンに複数の操作がある場合は、押している修飾キーと指定された左右が一致する割り当てから選びます。その中で通常キー付きの割り当てが1つ成立すると、それを優先します。異なる通常キー付きの割り当てが同時に成立した場合は、クリックをmacOSへ渡します。

### オンにしても未許可と表示される場合

アドホック署名のビルドを更新すると、macOSが旧ビルドに記録した許可を引き継げないことがあります。「権限を要求」から「このアプリをFinderに表示」を選ぶと、起動中のアプリを確認できます。「アクセシビリティ」と「入力監視」の未許可の項目で、古いSpaceFlowの登録を削除してから、表示された `SpaceFlow.app` を追加し直し、起動し直してください。「入力監視」に未表示の場合も「＋」から追加できます。

「イベント送信」だけが未許可なら、メニューで「権限を要求」をもう一度選び、macOSの確認ダイアログに従ってください。Xcodeから実行する開発版は「SpaceFlow Debug」と表示され、Release版とは別に許可を管理します。

## 自動検証

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project SpaceFlow.xcodeproj -scheme SpaceFlow \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build test

build/Build/Products/Release/SpaceFlow.app/Contents/MacOS/SpaceFlow --probe
```

`--probe` はイベントの生成とシリアライズ後の読み戻しを確認します。Spacesの画面応答は [実機テスト計画](docs/test-plan.md) で評価します。

`--probe-frame-clock` はメインディスプレイで3方式のコールバック間隔を計測します。ジェスチャーイベントの投稿や入力監視は行いません。

- [技術検証の結果](docs/technical-spike.md)
- [アーキテクチャ](docs/architecture.md)
- [対応状況](docs/compatibility.md)
- [第三者ライセンス](THIRD-PARTY-NOTICES.txt)
