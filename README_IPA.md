# CraftBridge — 未署名 IPA ビルドキット（PC・Mac不要）

このZIPには、GitHub Actions の無料 macOS ランナーで**本物の未署名 `.ipa`**をビルドするための XcodeGen プロジェクト一式が入っています。

## スマホ（iPhone / iPad）だけで .ipa を作る手順
1. GitHub にログインし、新しいリポジトリを作成します（Public でも Private でも可）。
2. このZIPを展開した中身をリポジトリへアップロードします。
3. **iPhoneの「ファイル」アプリでは `.github/` フォルダが隠しフォルダで見えません。** その場合は GitHub 上で **「Add file」→「Create new file」** を押し、ファイル名に **`.github/workflows/main.yml`** と入力して、同梱の **`github-workflow/main.yml`** の中身（またはアプリ画面の「main.yml をコピー」）をそのまま貼り付けて保存してください。
4. リポジトリの **「Actions」** タブを開き、**「Build Unsigned IPA」** → **「Run workflow」** をタップします。
5. 2〜4分ほど待つとビルドが完了し、Artifacts から **`CraftBridge-unsigned-ipa`（`CraftBridge-unsigned.ipa`）** をダウンロードできます。

## インストール方法（未署名IPA対応ツール）
- TrollStore（対応iOSバージョンの場合そのまま永続インストール）
- SideStore / AltStore / ESign / Sideloadly 等でご自身の証明書を使って署名してインストール

## 主な機能
- **アプリ内ファイル管理（「ファイル」ボタン）**: iPhoneのアプリ内 `Documents` フォルダ（iOSの「ファイル」アプリ連携対応）で、閲覧・新規フォルダ作成・設定テキスト作成／編集・スワイプ削除・外部取り込み・共有シート経由のMinecraft送信ができます。
- **BDSレス RakNet UDP コア（「起動」／「詳細」ボタン）**: `BedrockServerEngine.swift` でポート 19132/UDP を直接開き、Ping/Pong と初期ハンドシェイクに応答します。
- **パック／BDS一式同梱**: `BundledPacks/CraftBridge-SafeChatGuard.mcpack` と `BundledBDS/CraftBridge-BDS-Server.zip` を同梱しています。

## 含まれる設定
- 接続先URL: https://ais-dev-eruf6f5gbekawajvcjvjwi-19063069832.asia-southeast1.run.app/
- Bundle ID: jp.craftbridge.manager
- アプリ名: CraftBridge
- 注意: このアプリは管理パネル・ファイル管理・RakNet初期応答コアをiPhoneアプリ化する構成です。完全な地形・モブ・戦闘処理を行うワールドサーバー自体はiOSの制限上アプリ単体では動作しません。
