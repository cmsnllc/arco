# AGENTS.md

## 何か

Arc の精神的後継ブラウザ。Ladybird を土台に、Ladybird 本体へのパッチとして作る。名前の Arco はイタリア語で「弓、弧」。楽譜ではピッツィカートの後に「弓に戻って弾け」という指示になる。

現状は spike (使い捨ての試作) の段階。普段使いには耐えない。

## 構成

```
ladybird/   Ladybird 本体 (git submodule, upstream の特定コミットに固定)
patches/    Ladybird へのパッチ列 (git format-patch 形式、番号順に当てる)
overlay/    Ladybird の木に上書きコピーするバイナリ (アイコン)。パス構成は ladybird/ と同じ
assets/     overlay の元素材 (icon-source.png: アイコンの原画 2000x2000)
scripts/
  apply-patches.sh    submodule を固定コミットに戻し、patches/ を branch `arco` に git am で当て、overlay/ をコピーする
  refresh-patches.sh  submodule の branch `arco` のコミットを patches/ に書き戻す
  pin-ladybird.sh     固定コミットを更新して stage する
  build.sh            macOS + nix でビルドする
  package-dmg.sh      ビルド結果を署名・公証済みの dmg にする (dist/ に出る)
  make-icons.sh       assets/icon-source.png から overlay/ のアイコンを作り直す (門を中心に 1400px を切り出して約 1.43 倍にズーム)
```

- overlay/ の中身はコミットされず `ladybird/` の作業ツリーに置かれるだけなので、`refresh-patches.sh` のパッチには入らない。PNG をパッチに入れて `patches/` を重くしないため

- submodule は `ignore = all`。パッチを当てたりビルドしたりしても、親リポジトリの `git status` には出ない
- 固定コミットは親リポジトリの gitlink (`git ls-tree HEAD ladybird`) が正。スクリプトはそこから読む

## 改造の作業手順

1. `scripts/apply-patches.sh`
2. `ladybird/` の中で branch `arco` にコミットを足す (既存パッチを直すなら `git rebase -i` で該当コミットを直す)
3. `scripts/refresh-patches.sh` で `patches/` を作り直して、親リポジトリでコミットする

`apply-patches.sh` は branch `arco` を固定コミットから作り直す。`patches/` に書き戻してない作業は消えるので、先に `refresh-patches.sh` する。

## upstream への追従

1. `scripts/pin-ladybird.sh <新しいコミット>` で固定コミットを更新する (stage まで)。submodule が `ignore = all` なので `git add ladybird` では更新されない
2. 親リポジトリでコミットする (`scripts/apply-patches.sh` は HEAD の固定コミットを読むので、先にコミットが要る)
3. `scripts/apply-patches.sh` で当て直す。`git am --3way` が衝突したら `ladybird/` の中で解消して `git am --continue`
4. `scripts/refresh-patches.sh` でパッチを作り直してコミットする

## ビルド (macOS)

`scripts/build.sh` が Ladybird の `Meta/ladybird.py build` を、nix で用意したツール込みで実行する。システムには何も入れない。初回は 40 分前後、`ladybird/Build` は数 GB になる。

nix-darwin 環境で踏んだ罠と、スクリプトでの回避:

- **m4 マクロ**: `nix shell` は `ACLOCAL_PATH` を設定しない。vcpkg の autotools 系ポート (gperf, libb2 など) が autoconf-archive / libtool / pkg-config / gettext のマクロを見つけられずに落ちる。`ACLOCAL_PATH` を明示する
- **libtool の取り違え**: GNU libtool を PATH に入れると `/usr/bin/libtool` を上書きして、skia の `libtool -static` が落ちる。GNU 側は `libtoolize` だけを足す
- **Python の証明書**: python.org 版 Python は CA 証明書を持たず、ビルド時の pip が `CERTIFICATE_VERIFY_FAILED` で落ちる。`SSL_CERT_FILE=/etc/ssl/cert.pem`
- **Rust のバージョン**: `ladybird/rust-toolchain.toml` と違う rustc だと Rust 部分が組めない (新しい警告が `-Dwarnings` でエラーになる等)。rust-overlay から同じバージョンを取る
- **nix の GC**: CMakeCache に Rust のストアパスが残るので、GC で消えるとビルドが壊れる。`.gcroots/` に GC ルートを張る
- **submodule を worktree と誤認**: `Meta/ladybird.py` は `.git` がファイルだと worktree とみなして vcpkg を親側に置こうとする。submodule も `.git` がファイルなので巻き込まれる。`0004` で `/worktrees/` を含む時だけ worktree とみなすように直した

配布用のビルドは `LADYBIRD_VERSION` を付ける。初回の configure で CMakeCache に入るので、後から変えるなら `ladybird/Build/release` を消して組み直す。

```sh
LADYBIRD_VERSION=2026.11.29 scripts/build.sh
```

## 配布 (dmg)

```sh
scripts/package-dmg.sh   # ARCO_SKIP_NOTARIZE=1 で公証の手前で止まる
```

流れ: `cmake --install` で自己完結した `Arco.app` を組む → `.app` の外を指す rpath を消す → ライブラリ・プラグイン → ヘルパー → 本体の順に Developer ID + hardened runtime で署名 (ヘルパーと本体はビルドが生成する `*.release.entitlements`) → dmg → dmg に署名 → `notarytool` で公証 → staple → `spctl` で確認。

前提:

- ログインキーチェーンに `Developer ID Application: Coming Soon, LLC (7829W4P7WS)` の証明書と秘密鍵。発行はチームのアカウント所有者しかできない (Admin では不可)。Admin が CSR を作って所有者に発行してもらえば、秘密鍵を受け渡さずに済む
- `notarytool` の認証情報をキーチェーンプロファイル `arco-notary` で保存済み (`xcrun notarytool store-credentials arco-notary --apple-id <Apple ID> --team-id 7829W4P7WS`、パスワードは account.apple.com の App 用パスワード)
- 初回の `codesign` で出るキーチェーンのダイアログは「常に許可」にする。放置すると署名がその場で止まり、許可が遅れるとタイムスタンプの時刻差で失敗する

罠:

- install のルールは `<prefix>/lib/*.dylib` を `.app` にコピーしてから Ladybird 自身のライブラリを `<prefix>/lib` に入れる。真っさらの prefix だと `liblagom-*` が `.app` に入らず、起動時に dyld が落ちる。スクリプトで後からコピーしている
- `hdiutil create -srcfolder` はこの macOS で `リソースが使用中です` で失敗する。`hdiutil makehybrid` は全ファイルの `com.apple.provenance` を化けさせて署名を壊す。ブランクの書き込み可能イメージをマウントして `ditto` で詰め、`hdiutil convert` で圧縮している
- `hdiutil detach` は効かないことがある。`/usr/sbin/diskutil eject` で外す
- `/usr/sbin` が PATH にない環境があるので、`diskutil` / `spctl` は絶対パスで呼ぶ

## spike で入っている改造

- `0001` Space とタブの共有: タブは Space に属し、他の window には view を持たない「影」のタブとして並ぶ。影を選ぶ (か「Bring it here」) と本物の view が移ってくる。タブを閉じると全 window から消え、window を閉じるとそこにあった本物は同じ Space の別 window に引っ越す
- `0002` Space B の Profile: `WebView::IsPrivate` に `ProfileB` を足し、Space B の window のページは専用 DB の `BrowsingSession` (Cookie / localStorage / HSTS) を使う。File → New Window in Space B で開く
- `0003` Arco へのリブランド: `Arco.app`、バンドル ID `llc.cmsn.arco` (開発版は `llc.cmsn.arco.Development`)、プロダクト名 Arco。プロファイル・クラッシュレポート・多重起動防止 (Mach ポート名) を `Arco` に分け、インストール済みの Ladybird とデータを共有したり URL を渡したりしない。更新チェック (と Sparkle) は既定で OFF。Ladybird の appcast を見て本家で上書きしてしまうため。`LADYBIRD_VERSION` を環境変数から入れられるようにした
- `0004` submodule を git worktree と誤認しない (ビルドの節を参照)
- アイコンは overlay/。macOS 26 以降は Icon Composer 形式 (`AppIcon.icon`、原画を全面に敷き OS が角丸に切る)、それより前は角丸と余白を焼き込んだ `app_icon.iconset`

ページの中身 (ようこそ画面の「Welcome to Ladybird」やロゴ、タブバーのメニューボタンのロゴ) はまだ Ladybird のまま。

既知の問題:

- 選択中のタブを閉じた時、隣の影が選ばれると別 window から本物を勝手に持ってくる
- 選択中のタブが影の window ではアドレスバーなどが空になる
- `IsPrivate` に相乗りした近道のため、既存コードの「プライベートでない時だけ」の判定 (約30か所) で Space B はプライベート扱いになる。履歴もディスクキャッシュも無効。本番では Profile ID を `IsPrivate` とは別に通す
- Space は A / B の2つ固定。window の中で Space を切り替える UI はない
- Hub によるタブの破棄 (`discard_tab`) と、再起動後の Space B の復元は未対応

## ライセンス

- Arco (この repo とパッチ) は BSD-2-Clause、著作権者は Coming Soon, LLC (`LICENSE`)
- Ladybird も BSD-2-Clause (`ladybird/LICENSE`)。パッチは Ladybird のファイルを直接書き換えるので、ライセンスを揃えてファイル単位の混在を避けている。元ファイルの著作権ヘッダは書き換えない
- ビルドしたバイナリを配布する時は、依存ライブラリのライセンスも付いてくる (Qt は LGPLv3 で動的リンク、ffmpeg はビルド設定次第で LGPL か GPL)。Ladybird のビルドが生成する `LICENSES.txt` を同梱する

## 設計ドキュメント

rill の project `arc-successor` にある (`2026-11-28-arc-successor/`)。
