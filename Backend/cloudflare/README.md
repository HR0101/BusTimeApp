# Cloudflare D1 時刻表 API

本番の時刻表を D1 で管理し、Workers の読み取り専用 API から配信します。API 化の目的は、既存経路のダイヤを一か所で保守し、アプリのリリースと独立して更新できるようにすることです。アプリは取得済みデータを端末に保存し、変更された経路の取得と更新確認を組み合わせて通信量を抑えます。設計全体は [プロジェクトの README](../../README.md#時刻表の配信と通信量を抑える設計) を参照してください。

## 本番の管理先

| 対象 | 設定 |
| --- | --- |
| 公開 API | `https://bustime-timetable.hararyuto0101.workers.dev/api/v1` |
| Worker | `bustime-timetable` |
| D1 binding | `DB` |
| D1 database | `bustime-timetable` |
| database ID | `e1f20b66-a8b4-4fe2-916d-4ed4084b0e78` |
| 配備設定 | `Backend/cloudflare/wrangler.jsonc` |
| Worker の原本 | `Backend/cloudflare/worker.mjs` |
| スキーマ | `Backend/cloudflare/migrations/0001_timetable.sql` から `0005_service_calendar.sql` |
| 取込ツール | `Backend/cloudflare/publish.py` |

Workers Free と D1 を使う構成です。初期移行では3停留所・5経路・15件の運行日設定・115便を確認しました。現行の内容と版は D1 または公開 API で確認します。

## データと版番号の扱い

`stops` が停留所、`route_revisions` が経路別の便と掲示改定日の履歴、`service_calendar` が全経路共通の臨時運休期間の履歴です。移行前の行はそのまま保持し、新しい便の行の schedules は空配列です。`timetable_revisions` はv1の差分用に各版の便を解決するビューです。運行設定の取得には最新の共通カレンダーを展開する `current_timetables` を使います。

### カレンダー対応アプリの配信確認

0005の適用とカレンダーの初期化を済ませてからWorkerを配備します。古い経路一覧がエッジに残っている間は、新アプリも従来の経路別APIを使用します。

- `GET /api/v1/routes` の `calendar_version` と `closures` を最新の `service_calendar` 行と照合します。各経路の `version` は `trip_version` と `calendar_version` の大きい方です。
- 全経路の `/api/v1/trips/{id}` と `/changes?since_version=N` を既存の `/api/v1/timetables/{id}` とその差分に照合します。新APIの `schedules` のみ空配列で、便、削除ID、版、改定日が一致します。
- 新旧レスポンスは元のキャッシュを共有しますが、それぞれの本文に対応するETagを返します。同一URLへの条件付き再取得が304になることも確認します。

### 臨時運休の登録と取り消し

平日は通常運行、土日祝は運休です。日本時間午前4時区切りの運行日を使います。臨時運休は下記のように開始日・終了日を含む期間で登録します。日付順、重複なし、全期間の合計366日以内とします。臨時運行や経路固有の変更は対象外です。

```json
[{"from":"2026-12-30","to":"2027-01-03"}]
```

1. `SELECT * FROM service_calendar ORDER BY version DESC LIMIT 1` と現行APIの全経路を照合し、closuresの**全期間**をJSONに書き出して編集します。1日だけなら両端を同じ日付にします。取り消しは該当期間を除外し、全解除は空配列にします。
2. `python3 -m Backend.cloudflare.publish --calendar /tmp/closures.json --output /tmp/bustime-change.sql` で生成します。本番バックアップがあれば `--dry-run "$backup_path"` を付け、変更前後の運休期間と版を確かめます。通常の更新と同様にローカルで現行データと変更後を確認し、本番バックアップ後に版の競合がないことを確認して適用します。
3. 全経路の公開版が進みます。便の複製は発生しません。全件と旧版からの差分のschedulesが一致し、カレンダー単独更新ではupserts、deleted_idsが空であることを確認します。

`--seed` と `--from-api` は共通カレンダーがない場合のみ初期化します。0005適用直後は旧設定を返します。全経路が同じ版の状態で、現行の公開APIから `--from-api` でSQLを生成し、初期化してください。全経路の運行設定が一致すれば版を維持します。初期化後に運行設定の異なる通常取込は失敗します。臨時運休の変更には必ず `--calendar` を使ってください。

`publish.py` は既存の `Backend.database.Database` による入力検証を経て SQL を生成します。現在のダイヤと内容が違う経路に新しい履歴を追加し、同一内容の再取込では版を進めません。停留所は ID による upsert です。全対応経路を含む入力が必要で、入力から取り除いた便は、その経路の新しい履歴にも含まれなくなります。JSON 内の並び順は比較に影響しません。

次の入力は SQL を作らずにエラーで止めます。

- 停留所の座標が数値でない、有限でない、範囲外である（`true` や文字列の数字も含む）
- 停留所・経路に知らない項目がある（`source_revised_on` の綴り間違いで改定日が更新されない事故を防ぐ）
- ID が重複している、必要な項目がない、便が1本もない経路がある
- `--from-api` で取得した版番号が正の整数でない
- `--from-api` の URL が HTTPS でない（この Mac で動かす API だけは HTTP も使える）

同じ便の時刻だけを変えるときは、便の `id` を変えずに `stops` の時刻を編集します。アプリは `id` を手がかりに、登録済みの通知を新しい時刻へ移します。`id` を変えると別の便とみなし、元の便の通知を取り消します。

| 値 | 意味 |
| --- | --- |
| `schema_version` | API のデータ形式。現行は1 |
| 経路の `version` | ダイヤの版。差分取得と更新検知に使用 |
| 経路の `updated_at` | そのダイヤ履歴の更新日時。`--seed` では生成時、`--from-api` では検証用 DB での再構成時の日時を使用 |
| 経路の `source_revised_on` | マンションの掲示に記載された改定日（日本の日付、`YYYY-MM-DD`）。未登録は `null` |
| 端末の `verifiedAt` | 端末の最終確認成功時刻。通信間隔と古さの注意判定に使用 |

「データ更新」は、保存済み各経路の `updated_at` のうち最新の日時です。「掲示の改定日」は選択中の経路の `source_revised_on` を表示します。経路一覧・全件取得・差分取得で改定日を配信します。

## ローカルで確認

リポジトリのルートで実行します。Python 3.12 と `Backend/requirements.lock` の依存関係、Node.js 22.12 以降、Wrangler 4 を使用します。以下の `python3` は依存関係を導入済みの仮想環境で実行します。`node --version` で Node.js の要件も確認してください。この Mac の Homebrew の Node.js 24 を使う場合は、実行前に `export PATH="/opt/homebrew/opt/node@24/bin:$PATH"` で切り替えられます。

```sh
python3 -m Backend.cloudflare.publish --output /tmp/bustime-timetable.sql
npx wrangler@4.170.0 d1 migrations apply DB --local --cwd Backend/cloudflare
npx wrangler@4.170.0 d1 execute DB --local --cwd Backend/cloudflare --file /tmp/bustime-timetable.sql
npx wrangler@4.170.0 dev --cwd Backend/cloudflare
```

Debug の Launch Arguments に `TimetableAPIBaseURL` と `http://127.0.0.1:8787/api/v1` を指定するとシミュレーターから接続できます。Release は HTTPS を使用します。

## 既存の本番 D1 でダイヤを更新する

`wrangler.jsonc` はすでに存在する本番 D1 に接続しています。通常のダイヤ更新では、この DB と版履歴を継続利用します。

1. 対象の経路と変更内容を現地の案内に照合します。現在の公開内容・版番号を確認し、編集する JSON と本番の差を把握します。`Backend/seed.json` は初期値とテストの原本なので、運用後の本番データも確認します。
2. 現行 API から編集用 JSON を作ります。次のコマンドは現在の全経路を取得します。直前に本番を更新した場合は10分のエッジキャッシュに注意し、後述の D1 の現行版と API が一致してから作業を進めます。

   ```sh
   python3 - <<'PY'
   import json
   from pathlib import Path
   from Backend.cloudflare.publish import download_seed

   seed, versions = download_seed('https://bustime-timetable.hararyuto0101.workers.dev/api/v1')
   text = json.dumps(seed, ensure_ascii=False, indent=2) + '\n'
   Path('/tmp/bustime-original.json').write_text(text)
   Path('/tmp/bustime-edit.json').write_text(text)
   print('編集開始時の経路別バージョン', versions)
   PY
   ```

   `/tmp/bustime-original.json` は編集せず、変更を取り消すときの元データとして作業記録と一緒に保管します。

3. `/tmp/bustime-edit.json` の必要な箇所を編集し、取込 SQL を生成します。出発・途中停留所・到着の順序、便 ID、運行日設定を確認します。同じ買い物便を複数経路へ展開している箇所は整合させます。掲示改定日を登録するときは、対象経路の `routes[].source_revised_on` を編集します。掲示改定日だけの変更も新しい版になります。キーを省略すると既存値を維持し、明示的な `null` で取り消します。

   ```sh
   python3 -m Backend.cloudflare.publish --seed /tmp/bustime-edit.json --output /tmp/bustime-change.sql &&
     npx wrangler@4.170.0 d1 migrations apply DB --local --cwd Backend/cloudflare &&
     npx wrangler@4.170.0 d1 execute DB --local --cwd Backend/cloudflare --file /tmp/bustime-change.sql
   ```

4. ローカル Worker で変更後の時刻・削除・運休・深夜便を確認します。取り込む JSON は全経路を含むため、作業中に別の管理者が更新した場合は最新データへ変更を再適用します。本番の版をもう一度確認してから取り込みます。
5. Wrangler の認証先と対象 DB を確認し、本番の SQL バックアップを保存します。バックアップは復旧まで保管できる場所へ移し、保存先を作業記録に残します。

   ```sh
   npx wrangler@4.170.0 whoami
   backup_path="/tmp/bustime-before-change-$(date +%Y%m%d-%H%M%S).sql"
   npx wrangler@4.170.0 d1 export DB --remote --cwd Backend/cloudflare --output "$backup_path"
   npx wrangler@4.170.0 d1 execute DB --remote --cwd Backend/cloudflare \
     --command 'SELECT route_id, version, updated_at FROM current_timetables ORDER BY route_id'
   ```

6. 手順5のバックアップの写しで予行演習をします。`--dry-run` はメモリー上の写しに SQL を適用し、経路ごとの版と、追加・変更・削除される便の ID を表示します。本番には接続しません。

   ```sh
   python3 -m Backend.cloudflare.publish --seed /tmp/bustime-edit.json \
     --output /tmp/bustime-change.sql --dry-run "$backup_path"
   ```

   表示が意図した変更と一致し、コマンドが成功したときだけ、続けて本番 D1 に取り込みます。失敗した場合は `/tmp/bustime-change.sql` に前回の内容が残っているため、取り込まないでください。

   ```sh
   npx wrangler@4.170.0 d1 execute DB --remote --cwd Backend/cloudflare --file /tmp/bustime-change.sql
   ```

   Wrangler は `--remote --file` の取込が途中で失敗すると DB が元の状態に戻ると案内しています（4.170.0 の表示で確認。本番で失敗させる試験はしていません）。取込全体は D1 がトランザクションにするため、SQL に `BEGIN`／`COMMIT` を書き足さないでください。

7. D1 の現行版と件数を確認し、10分のキャッシュ反映を踏まえて API の全件・差分・ETag を確認します。失敗した場合も実際の現行版と停留所を読み返し、途中の状態を把握してから再試行します。変更経路の版と `updated_at`、未変更経路の維持、削除便の反映を作業記録に残します。

旧 Lightsail（`bus-api.hr0101.dev`）は2026-12-05に停止し、公開ポートを全閉鎖しました。通常運用は本 README の D1 更新手順だけを使用し、移行や確認のために旧サーバーを再起動しないでください。退役状況と課金停止手順は [Backend/deploy/README.md](../deploy/README.md#旧サーバーの運用停止退役管理2026-12-05) を参照してください。

ローカルで起動した FastAPI 管理画面（`http://127.0.0.1:8000`）で試作・編集したデータを D1 用 SQL に変換する場合は、手順3の SQL 生成でローカル API を指定し、D1 現行データとの差を確認してから取り込みます。

```sh
python3 -m Backend.cloudflare.publish \
  --from-api http://127.0.0.1:8000/api/v1 --output /tmp/bustime-change.sql
```

運用上の変更をテストにも反映する場合は `Backend/seed.json` を更新し、`python3 -m Backend.generate_test_fixture` で iOS テストの fixture を再生成します。fixture は生成物として管理します。

## 公開後の確認

```sh
npx wrangler@4.170.0 d1 execute DB --remote --cwd Backend/cloudflare \
  --command 'SELECT route_id, version, updated_at, json_array_length(schedules) AS schedules, json_array_length(buses) AS trips FROM current_timetables ORDER BY route_id'
curl -fsS https://bustime-timetable.hararyuto0101.workers.dev/health
curl -i https://bustime-timetable.hararyuto0101.workers.dev/api/v1/routes
curl -fsS https://bustime-timetable.hararyuto0101.workers.dev/api/v1/timetables/mansion-station
curl -fsS 'https://bustime-timetable.hararyuto0101.workers.dev/api/v1/timetables/mansion-station/changes?since_version=1'
```

差分確認には更新前に記録した版番号を `since_version` に指定します。`/routes` の ETag を `If-None-Match` に入れて再確認し、未変更なら304になることも確認します。`X-Timetable-Cache` が `HIT` の応答は D1 の読み取りを省略しています。公開 API の GET／HEAD 以外は405を返します。`/health` は Worker の生存確認だけを行い、D1 へ問い合わせません。データ配信の準備状態は `/api/v1/routes` で確認します。アプリの時刻表同期は `/api/v1/routes` を使用します。

## 端末保存と更新確認

| 層 | 動作 |
| --- | --- |
| 端末 | App Group の `Timetables/cache-v1.json` を即時表示。最後の成功した確認から6時間未満は自動通信を省略 |
| 更新確認 | 6時間を過ぎた起動・前面復帰・回線復帰と、通知を登録している端末のバックグラウンド更新で ETag を確認。変更経路だけ版に応じて差分取得 |
| 手動更新 | 端末側の6時間の待機を省略して確認。エッジキャッシュは利用 |
| Worker | 完全な公開 API 応答をエッジごとに600秒保存。保存済み応答から304も返す |
| D1 | キャッシュの初回アクセス、期限切れ、退避時に読み取り |

レスポンスの ETag は名前空間（`r2-`）付きで、ローテーションすると旧 ETag を持つ端末には304ではなく200で最新の応答を返します。経路一覧のキャッシュが退避された場合も版を固定しない経路別のキャッシュは使わず、経路一覧を1回再構築（全経路で共有、D1読み取り1回）してから版指定の応答を取得します。

変更検知と変更されたダイヤの取得を分けて、端末の通信量と D1 の読み取りを抑えます。初回や復旧時は必要な全件を受信します。差分は便の追加・変更・削除を持ち、運行日設定は経路単位で全件を返します。アプリは全変更経路を検証してから原子的に保存します。API 障害時は保存済みダイヤを利用できます。

6時間が経過した瞬間に必ず通信する処理はありません。通知を登録している端末はバックグラウンドでも確認しますが、実行時刻は iOS が決めます。ダイヤの公開から表示への反映は、エッジキャッシュと、ユーザーの起動・更新確認・バックグラウンド更新のタイミングに左右されます。

## Worker の変更と新規環境

Worker のロジックを変更した場合は、`node --test Backend/cloudflare/worker.test.mjs` とキャッシュ・ETag・差分の検証を行ってから配備します。掲示改定日に対応する初回配備は、本番バックアップを取得し、マイグレーション `0002_source_revised_on.sql` を適用してから Worker を配備します。改定日は現行の本番ダイヤを取得し、対象経路の改定日だけを設定して通常手順で取り込みます。

```sh
npx wrangler@4.170.0 deploy --cwd Backend/cloudflare
```

本番の初回公開時は、Wrangler に Worker スクリプトの書き込み権限が不足していたため、サインイン済み Cloudflare Dashboard のコード編集から同じソースを配備しました。CLI で権限エラーが出た場合は認証先と付与範囲を確認します。Dashboard を使う場合も `worker.mjs` と同じソースを貼り付け、`DB` が上記の D1 を指していること、下記の4つの rate limit binding が設定済みであることと、配備後の API 応答を確認します。

別環境を新設するときは、その環境専用の D1 を作成し、対象を区別できる Wrangler 設定を用意します。マイグレーション、初期ダイヤ取込、Worker 配備、API 検証を順に実施します。スキーマ変更時は追加のマイグレーションで、既存の履歴とアプリとの互換性を扱います。本番へ適用する前にバックアップとローカルでの移行確認を行います。対象の確認後、次のコマンドで未適用のマイグレーションを実行します。

```sh
npx wrangler@4.170.0 d1 migrations apply DB --remote --cwd Backend/cloudflare
```

## 復旧

取込が失敗したときは、まず D1 の現行版と停留所を読み返し、バックアップ時点から変わっていないことを確認します。変わっていなければ、原因を直して SQL を生成し直します。

ダイヤを戻すときは、戻したい内容の全経路 JSON（更新手順で保管した `/tmp/bustime-original.json` など）を取込ツールへ渡し、変更経路の新しい版として公開します。既存履歴を残すことで、以前の版を持つ端末にも差分を返せます。

その間に臨時運休を変えていると、古い JSON の運行設定が一致せず取込は失敗します。現行 API から編集用 JSON を作り直し、便だけを戻してください。臨時運休を戻すときは `--calendar` に以前の期間を渡します。

D1 の [Time Travel](https://developers.cloudflare.com/d1/reference/time-travel/) でも過去の時点へ戻せますが、最後の手段とします。DB 全体を上書きするため、その時点より後に届いた `inquiries` の問い合わせも消えます。戻せる期間は Workers Free で7日以内です。使う前に最新のバックアップを取り、問い合わせを控えてください。

DB 全体をバックアップから復元するときは、復元先と影響範囲を確認します。端末より版番号が小さくなった場合、アプリは必要な経路を全件取得します。差分履歴が見つからず API が404／422を返した場合も、全件取得へ切り替えます。復元後は D1 の現行版、API の内容、端末の表示をそれぞれ確認します。

### 問い合わせ受付と通知設定

アプリ内の「時刻表の誤りを報告」および設定画面の「ご意見・お問い合わせ」は、`POST /api/v1/inquiries` へ送信され D1 の `inquiries` テーブルに保存されます。改修版を配備するときは、事前バックアップを取得し、マイグレーション `0005_service_calendar.sql` を先に適用してください。

アプリは同じ下書きを再送するときに同じ `Idempotency-Key`（UUID v4）を送ります。保存済みの内容と一致する再送は HTTP 200 と元の受付番号を返し、再保存・再通知は行いません。同じキーで内容が異なる場合は HTTP 409 です。旧クライアントとの互換のためキーを省略できます。省略した送信はそれぞれ新規受付になります。

D1 への保存後、以下の環境変数・Secret が設定されていれば Slack とメールの両方へ非同期通知します（未設定のチャネルはスキップし、通知が失敗しても D1 への保存とアプリへの応答は維持します）。

| 変数 / Secret | 用途 | 設定例 |
| --- | --- | --- |
| `SLACK_WEBHOOK_URL` | Slack Incoming Webhook への即時通知（Secret） | `npx wrangler@4.170.0 secret put SLACK_WEBHOOK_URL --cwd Backend/cloudflare` |
| `RESEND_API_KEY` | Resend API によるメール送信（Secret） | `npx wrangler@4.170.0 secret put RESEND_API_KEY --cwd Backend/cloudflare` |
| `INQUIRY_EMAIL_FROM` | メール送信元アドレス（`wrangler.jsonc` の `vars` に `noreply@hr0101.dev` を設定） | `noreply@hr0101.dev` |
| `INQUIRY_EMAIL_TO` | メール宛先（省略時は `hr0101.dev@gmail.com`） | `hr0101.dev@gmail.com` |

受信した問い合わせは読み取り API では公開しません。管理者が D1 で直接確認・ステータス更新します。公開プライバシーポリシーのアプリ内問い合わせに関する記述は、別リポジトリ `portfolio_site` の `src/app/apps/bustimeapp/privacy/page.tsx` で管理します。

```sh
npx wrangler@4.170.0 d1 execute DB --remote --cwd Backend/cloudflare \
  --command "SELECT id, category, route_name, service_date, departure_time, message, status, created_at FROM inquiries ORDER BY created_at DESC LIMIT 20"
```

## AI エージェント向けの作業ルール

- 作業前に本 README、`wrangler.jsonc`、`worker.mjs`、`publish.py` と iOS の `TimetableRepository` を確認し、対象がローカルか本番かをコマンドの `--local`／`--remote` まで含めて判断する。
- 本番 D1 の最新状態を基準に変更する。初期 seed、従来の FastAPI、公開 API のキャッシュの関係を確認し、管理者間の更新競合も確認する。
- 通常の更新は検証済み JSON から `publish.py` で SQL を生成し、ローカル確認と本番バックアップを経て適用する。全対応経路と編集対象外のデータを保持する。
- 公開済み履歴は差分配信の基準として保持し、ダイヤ修正や取り消しは新しい版を追加する。スキーマ変更はマイグレーションとして記録する。
- 経路・停留所・便・運行日の安定 ID、午前4時の運行日境界、途中停留所の時刻順序を保つ。対応経路を変える際はアプリ、seed、取込時の検証、テストをまとめて更新する。
- Release のダイヤは API と端末キャッシュで扱い、テスト用ダイヤはサーバー seed から生成する。管理者の認証は運用端末で保持し、アプリには読み取り専用エンドポイントを設定する。
- 自動確認の6時間、ETag、変更経路の差分取得、同時同期の集約、検証後の原子的保存、エッジの10分キャッシュを変更する際は、通信量と反映遅延への影響を README とテストにも反映する。
- `updated_at` はデータの更新日時、`verifiedAt` は端末の確認日時として維持する。画面の最終更新表示は API のデータ更新日時を使う。
- 本番への反映後は版番号、日時、件数、公開 API、キャッシュ応答を確認する。ダイヤの通常更新、Worker の配備、アプリの再ビルドと App Store 提出を、依頼された作業範囲に合わせて実施する。

## 独自ドメインへの移行

`workers.dev` のままでは、Worker より手前で働く WAF のルールを自分で設定できません。独自ドメインへ移す場合は、[Custom Domains](https://developers.cloudflare.com/workers/configuration/routing/custom-domains/) を使い、次の順で進めます。**公開済みのアプリには `workers.dev` の URL が入っているため、先に止めると旧版の時刻表更新と問い合わせができなくなります。**

1. 使うドメインが、同じ Cloudflare アカウントの有効なゾーンにあることを確認します。
2. `wrangler.jsonc` に `"routes": [{ "pattern": "<ホスト名>", "custom_domain": true }]` を追加します。`"workers_dev": true` は残します。省略すると、次の配備で `workers.dev` が無効になります。
3. 配備後、両方のホストで `/health`、一覧、全件、差分、304、問い合わせを確認します。エッジキャッシュはホストごとに分かれ、D1 の枠は共有されます。
4. `BusTimeApp-Info.plist` と `BusTimeApp-Debug-Info.plist` の `TimetableAPIBaseURL` を同じ値に変え、アプリを公開します。端末の保存データは接続先ごとに区別するため、**更新後の最初の通信が終わるまで時刻表が表示されません。** 公開前に、旧ホストの保存データを引き継ぐかを決めます。
5. Workers のログで `workers.dev` 宛ての要求を確認し、旧版の利用が十分に減ってから `"workers_dev": false` にして配備します。Dashboard だけで無効にすると、次の配備で有効に戻ります。

## 公開 API の防御と限界

時刻表配信エンドポイント（`/api/v1/routes`、`/api/v1/stops`、`/api/v1/timetables/...`）は読み取り専用（`GET` / `HEAD` のみ）です。経路 ID は対応済み5経路だけを許可し、未知の経路、不正な版番号、重複・未知のクエリを D1 の問い合わせ前に拒否します。時刻表読み取り SQL は固定の `SELECT` とプレースホルダーを使用します。

書き込みは `POST /api/v1/inquiries` のみ受け付け、問い合わせ内容の取得エンドポイントは公開しません。`Content-Type: application/json`、16 KiB 以下の JSON、許可フィールド、本文 2,000 Unicode スカラーの上限、日付・時刻・経路を検証します。時刻は `H:MM` と `HH:MM` を受け付け、`HH:MM` で保存します。Slack のメンションとリンクのプレビューを抑止し、メールはプレーンテキストで送信します。アプリへ Cloudflare のトークンや通知用 Secret を埋め込まないでください。

Wrangler 設定に次の native rate limit binding を定義しています。Dashboard からソースだけを配備する場合は、**コードより先にすべて設定**します。名前・namespace・制限・期間を設定ファイルと一致させます。未設定または保護機能の障害時は 503 で停止し、D1 へはアクセスしません（`INQUIRY_*` が未設定でも時刻表読み取りは継続します）。

| binding | namespace | 上限とキー |
| --- | --- | --- |
| `REQUEST_LIMITER` | `67904418731` | Cloudflare が付けたクライアント IP ごとに300件／60秒。キャッシュへのアクセスも対象 |
| `DATABASE_LIMITER` | `67904418732` | 時刻表の D1 読み取り直前に判定。`database-reads`（一覧・停留所・現行ダイヤ）と `database-history`（差分に使う旧版）の2つのキーで、それぞれ60回／60秒 |
| `INQUIRY_LIMITER` | `67904418733` | クライアント IP ごとに5件／60秒。`POST /api/v1/inquiries` のみ対象 |
| `INQUIRY_WRITE_LIMITER` | `67904418734` | 共有キー `inquiry-writes` で30件／60秒。問い合わせの D1 書き込み直前に判定 |

問い合わせは時刻表読み取りのリクエスト枠を消費しません。拠点単位の枠に加え、D1 の新規受付は全拠点で直近1時間に60件、直近24時間に200件までです。件数の照合と新規受付は単一の SQL 文で行います。上限に達したら HTTP 429 を返し、D1 の上限では `Retry-After: 3600`、拠点単位の上限では `Retry-After: 60` を付けます。エラー応答には `Cache-Control: no-store` を返します。

`REQUEST_LIMITER` と `INQUIRY_LIMITER` のキーは `CF-Connecting-IP` です。本番では Cloudflare が必ず付け、利用者が送った値は使われません。値が無い場合は `unknown` という1つの枠を共有するので、制限が緩むことはありません。

2つの D1 の枠は、1人のアクセスで全員の更新が止まらないように分けています。

- `database-reads` の結果は、一覧、停留所、5経路の現行ダイヤという決まった数のキャッシュに収まります。要求を変えても D1 の読み取りは増えません。
- `database-history` で読む版は利用者が選べます。欠番の版を指定された結果も600秒キャッシュし、同じ要求の繰り返しで D1 を読みません。枠を超えた場合は422を返し、アプリは差分の代わりにキャッシュ済みの全件を取得します。

キャッシュキーは検証済みパラメーターと経路の公開版から生成します。`/api/v1/routes` がエッジキャッシュにある間は各経路の応答・差分もその版に揃え、一覧更新後は新しい版のキーを参照することで一覧と差分の版ずれを防ぎます。`01` と `1` は同一視し、未来の `since_version` を変えても現在の全件キャッシュを再利用します。HEAD や条件付き GET も完全な GET 応答から処理し、空本文によるキャッシュ汚染を防ぎます。HTTPS、HSTS、nosniff、フレーム埋め込み禁止、CSP を使用し、内部エラーの詳細を公開しません。

[Cloudflare の rate limit binding](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/) は拠点単位の近似的な制限です。全世界で共有する厳密な上限ではありません。Worker 内で判定するため、拒否したリクエストも Worker の呼び出しを消費します。分散攻撃による無料枠の枯渇を完全には防げません。より強い入口対策が必要な場合は、Worker より手前の WAF とプランの適用範囲・費用を確認します。制限を追加しただけで無料枠や可用性を保証したとは扱わないでください。

GitHub Actions の `Security checks` は全 Git 履歴の Gitleaks 検査と、Python の固定依存関係の `pip-audit` を実行します。Gitleaks は公式バイナリのチェックサムを検証します。`.gitleaksignore` は履歴中の公開ホスト名の誤検知2件だけを fingerprint で除外しています。新しい検出を広い除外設定で隠さないでください。GitHub 側の secret scanning・push protection と依存関係のアラート・自動修正も併用します。

認証情報は必要最小限の権限で運用端末に保持し、ログ・PR・README・アプリへ出力しません。D1 のダイヤ変更では事前バックアップと版履歴を維持します。Cloudflare や GitHub の管理者権限・多要素認証は、それぞれの所有者が管理します。セキュリティ修正の検証はローカルの低い上限で行い、本番へ大量アクセスを送る試験は行いません。
