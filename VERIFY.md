# 動作確認手順

## ビルドとテスト

```bash
mise run build     # Debug（mycast Dev）。署名 xcconfig が無ければ ad-hoc で通る
mise run test      # Sources/Core の純粋関数（あいまい一致・順位・履歴の判定・絵文字検索・計算・パネルの配置・経過時間）
mise run run       # /Applications/mycast Dev.app に置いて起動し直す（旧プロセスの終了を待つ）
```

ログは `~/Library/Logs/mycast/mycast-dev.log`（常用版は `mycast.log`）。先頭の語がイベント名:
`launch` / `db.migrated to vN` / `index.apps_updated` / `hotkey.registered` / `hotkey.register_failed` /
`panel.shown` / `panel.closed reason=…` / `panel.focus_failed` / `clipboard.recorded` / `clipboard.purged` / `paste.posted` /
`paste.fallback_copy reason=…` / `launch.app` / `launch.pane` / `calc.copied` /
`system.armed` / `system.sent` / `system.failed` / `system.quit_all` / `system.dry_run` / `system.permission_unchecked`。

## 検証フック（dev 版のみ・フォーカスを奪わない）

常駐中の dev に、バイナリを直接起動して引数を渡す（2 個目のプロセスは引数を既存インスタンスへ転送して終了する）。
`--show` はパネルを出すだけで、アクティブ化も入力ソースの切り替えもしない＝作業中のユーザーの邪魔をしない。
`--key enter` はシステム操作の行だけを受け付け、実行は dry run（`system.dry_run` をログに出すだけ）。
貼り付け・アプリ起動の Enter は撃てない（他のアプリに作用してしまうため。`hook.enter_refused` になる）。

```bash
B="/Applications/mycast Dev.app/Contents/MacOS/mycast Dev"
"$B" --show root --query term --dump --snapshot /tmp/s.png --hide
"$B" --show clipboard --key down --snapshot /tmp/c.png --hide
"$B" --show emoji --query いいね --dump --hide
"$B" --show root --query "3 + (34 *2)" --dump --snapshot /tmp/calc.png --hide   # items の先頭が "= 71 [Calculator]"
# 確認待ち → 検索語を変えると解除 → 2 回で dry run。ログが armed, armed, dry_run の順になる
"$B" --show root --query restart --key enter --query restar --key enter --key enter
"$B" --show root --query shut --key enter --snapshot /tmp/armed.png --hide   # 行が「Press ↵ again to Shut Down」
tail ~/Library/Logs/mycast/mycast-dev.log   # hook.dump に mode / query / selection / count / 先頭 10 件
```

- `--snapshot` はプロセス内描画なので画面収録の許可が要らない。背景のぼかしは写らない（撮影中だけ不透明にする）ので、**レイアウト確認用**
- `--key` は `down|up|left|right|escape|enter`

## カーソルの近くに出す配置の検証（mini の会話）

`--show` はフックなので中央に出る。カーソルの近くに出るかは、mini の画面で本物のホットキーを押して見る。
station の desktop の hover は Station のウィンドウに阻まれることがあるので、カーソルは `CGWarpMouseCursorPosition` で動かす。

```bash
cat > /tmp/warp.swift <<'SWIFT'
import CoreGraphics
let a = CommandLine.arguments
CGWarpMouseCursorPosition(CGPoint(x: Double(a[1])!, y: Double(a[2])!))   // 左上原点の画面座標
SWIFT
swiftc -O /tmp/warp.swift -o /tmp/warp && /tmp/warp 1580 918   # 右下寄り → パネルはカーソルの上・左へずれる
# station の desktop で dev のホットキー（⌥⇧⌘V）を押してスクショ。ログの anchor と見比べる
grep panel.shown ~/Library/Logs/mycast/mycast-dev.log | tail -1   # … anchor=1580,162（AppKit 座標）
```

履歴の行の見た目は、`MYCAST_DATA_DIR` の空のフォルダで一度起動して DB を作り、終了してから `clipboard` に行を入れ
（`source_app` に Chrome 等の bundle id、`images/` に PNG を置いた画像の行も）、起動し直して `--show clipboard --snapshot` で撮る。

## 移行（スキーマ変更）の検証

使い捨てのデータディレクトリは移行を通らないので、**旧スキーマの fixture を置いてから起動する**。
`MYCAST_DATA_DIR` で dev のデータ置き場を差し替えられる（dev 版のみ）。

```bash
FX=$(mktemp -d)
sqlite3 $FX/mycast.sqlite <<'EOF'
CREATE TABLE usage (key TEXT PRIMARY KEY, count INTEGER NOT NULL, last_used REAL NOT NULL);
CREATE TABLE app_cache (path TEXT PRIMARY KEY, name TEXT NOT NULL, english TEXT NOT NULL);
INSERT INTO usage VALUES('emoji:🎉', 3, strftime('%s','now'));
PRAGMA user_version = 1;
EOF
pkill -x "mycast Dev"; while pgrep -x "mycast Dev" >/dev/null; do sleep 0.2; done
open -g --env MYCAST_DATA_DIR=$FX "/Applications/mycast Dev.app"
# ログに db.migrated to v2 だけが出る・usage の行が残る・user_version が最新になる
# 同じ fixture でもう一度起動して db.migrated が出ない（冪等）ことも見る
```

保存期間（3 か月）の削除は、`last_copied_at` を 100 日前にした行と、どの行からも参照されない画像を
fixture に入れて起動し直すと `clipboard.purged rows=1 files=1` になる。

**履歴の検証で `NSPasteboard` に書かない**（ユーザーのクリップボードを上書きする）。fixture の DB に行を直接入れる。

## 人が確認するもの（合成イベントでは確かめない）

- ⌃L（dev は ⌃⌥L）でパネルが**カーソルのある画面**に出る。1 画面・2 画面（内蔵 + Studio Display）の両方。
  ⇧⌘V・⌃⌘Space（dev は ⌥⇧⌘V・⌃⌥⌘Space）は**カーソルのすぐ右下**に出て、画面の下端・右端の近くでははみ出さない。
  開いたままカーソルを別の画面へ動かして `c` で展開しても、パネルは元の画面に留まる。どの画面を選んだかはログの `panel.shown … screen=<displayID>`
- 日本語入力中に開いても 1 打目から英字になる。Esc で閉じた後、元のアプリが日本語入力に戻る
- 開いた後にかなキーで日本語入力に切り替えられる（ルート検索・クリップボード履歴・絵文字のどれでも）。変換中の Enter は確定だけで、項目を実行しない
- 他のアプリをクリックして閉じたとき、そのアプリが前面のまま（元のアプリに戻らない）
- `c` → Enter、または ⇧⌘V（dev は ⌥⇧⌘V）→ 履歴で Enter → 元のアプリに貼り付く。⌘Enter はコピーだけで元のアプリに戻る
- `3 + (34 *2)` → Enter で `71` がコピーされ、元のアプリに戻る（貼り付けはしない）
- `e` → Enter、または ⌃⌘Space（dev は ⌃⌥⌘Space）→ 絵文字を Enter で貼り付け
- memode で入力中に ⌃L → 履歴で Enter → memode に貼り付き、memode は隠れない（`paste.handoff` → memode 側 `panel.paste`）。Esc・⌘Enter では memode にそのまま打てる（`handoff.sent url=memode://focus`）。
  memode を出していないときは `panel.shown … return_to=-` で今まで通り。フックで確かめられる範囲（判定と Esc の `focus`）は memode の VERIFY.md「mycast との受け渡し」
- アクセシビリティ許可が無いときは、コピーだけになりトーストが出る
- パスワード入力欄（ブラウザのログインフォーム・`sudo` 中のターミナル等）でも履歴の Enter で貼り付く。ログは `paste.posted … secure_input=1`
- システム操作の本物の実行（dry run では撃たない）: Lock Screen・Sleep はそのまま、Restart・Shut Down は作業を保存してから。
  常用版（Hardened Runtime）で `system.failed` が出ないこと（出たら entitlement か Apple Event の許可）
- Close All Apps: Finder と mycast が残り、未保存の書類があるアプリは保存確認で止まる
- 常用版: 再ログイン後もログイン項目として常駐し、⌃L が効く

## dev と常用の併存

- 常用: `/Applications/mycast.app`（`io.github.nyshk97.mycast` / ⌃L・⌃⌘Space・⇧⌘V / データ `~/Library/Application Support/mycast/`）
- dev: `/Applications/mycast Dev.app`（`io.github.nyshk97.mycast.dev` / ⌃⌥L・⌃⌥⌘Space・⌥⇧⌘V / データ `mycast-dev/`）
- bundle id・ホットキー・データが別なので同時に動かせる。ただし両方がクリップボードを記録する
