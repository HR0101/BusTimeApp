# 時刻表DB・API・管理画面

本番アプリの配信先は Cloudflare Workers + D1 です。このディレクトリには、SQLite の永続 DB と FastAPI を使う既存の API・管理画面もあります。移行時のデータは5経路・115便です。初回起動時だけ`seed.json`を取り込みます。再起動時は既存DBを維持します。Cloudflare D1 にデータを移し、Workers から読み取り専用 API を提供する手順は [Cloudflare への配備](cloudflare/README.md) を参照してください。

2026-12-05 に旧 Lightsail サーバーを停止し、公開ポートを全閉鎖しました。本番運用は Cloudflare のみです。以下の FastAPI はローカル確認・過去構成の参照用として保持し、通常運用では旧サーバーを起動しません。停止記録とデータの保管範囲は [旧サーバーの運用停止](deploy/README.md#旧サーバーの運用停止2026-12-05) を参照してください。

FastAPI 管理画面の編集結果は、その FastAPI が接続する SQLite に保存されます。Cloudflare D1 への反映には [ダイヤ更新の取込手順](cloudflare/README.md#既存の本番-d1-でダイヤを更新する) が必要です。

## ローカルで起動

リポジトリのルートで実行します。Python 3.12を使用します。

```sh
python3 -m venv .venv
.venv/bin/pip install -r Backend/requirements.lock
# ランダムな管理者キーを生成し、同じターミナルで起動。キーはログに出しません。
export ADMIN_API_KEY="$(.venv/bin/python -c 'import secrets; print(secrets.token_urlsafe(48))')"
export TIMETABLE_DB_PATH="$PWD/data/timetable.sqlite3"
.venv/bin/uvicorn Backend.main:app --host 127.0.0.1 --port 8000
```

`http://localhost:8000/admin`を開き、生成したキーを入力します。キーはパスワードマネージャーなどで管理してください。キー未設定では読み取りだけが有効で、全変更APIは503を返します。設定するキーは32文字以上が必要です。`/docs`、`/redoc`、`/openapi.json`は公開しません。

管理画面では経路とダイヤを選び、便を追加・編集・削除できます。変更内容を確認して即時公開または日時指定で予約公開します。運休・臨時運行は「運行日・臨時ダイヤ・運休」で設定します。指定日のダイヤが通常ダイヤに優先し、同じ種類では優先度が高い設定を使用します。有効期間は両端を含みます。指定日に運休を設定すれば通常便も運休になります。予約公開は公開日時以降の最初の読み取りで適用されます。予約後にデータが変わり適用できなくなった場合は予約一覧に失敗を表示し、他の予約の処理は続行します。

CSV書き出しは全便、取り込みはIDによる追加・更新です。CSVから消した便は削除されません。時刻は4:00〜翌4:00の運行日内で増加する必要があります。停留所の順番と出発・到着を含めて検証します。取り込み・一括編集は全件成功時だけ確定します。

## アプリへの接続

`BusTimeApp-Info.plist`の`TimetableAPIBaseURL`に、運用するHTTPSのAPIルート（例 `https://bus.example.jp/api/v1`）を設定してビルドします。アプリが利用する公開エンドポイントは読み取り専用です。

DebugビルドのシミュレーターではLaunch Argumentsに次の2項目を指定できます。

```
TimetableAPIBaseURL
http://localhost:8000/api/v1
```

本番ビルドはHTTPSのみを受け付けます。ローカル接続のATS許可はローカルホストに限定しています。起動・フォアグラウンド復帰・回線復帰時、最後の成功した確認から6時間以上たっている場合に経路一覧を ETag 付きで再確認し、変更された経路のみ差分を取得します。手動更新は6時間の待機を省きます。削除された便も反映し、全経路の検証が成功してから画面へ適用します。ウィジェットとショートカットは App Group に保存された最新の取得データを使い、日付指定の臨時ダイヤを該当日だけ表示します。

公開エンドポイントは読み取り専用です。

| Method / path (`/api/v1`配下) | 内容 |
|---|---|
| GET `/routes`, `/stops` | 経路・停留所一覧 |
| GET `/timetables/{route_id}` | 全便・ダイヤ・版番号 |
| GET `/timetables/{route_id}/changes?since_version=1` | 更新便・削除ID・ダイヤ設定 |
| POST `/timetables` | 便を追加 |
| PUT / DELETE `/timetables/{id}` | 便の変更・削除 |
| PUT `/schedules/{id}` | 運行日設定を追加・変更 |
| POST `/admin/preview`, `/admin/batch` | 一括変更のプレビュー・確定 |
| GET / POST `/admin/publications` | 予約一覧・予約登録 |
| GET `/admin/export.csv` | 全便を書き出し |
| POST `/admin/import.csv?preview=true` | CSVプレビュー（falseで確定） |

変更APIと`/admin`配下のデータAPIには`X-Admin-Key`が必要です。公開レスポンスは`schema_version=1`と経路単位の`version`を持ちます。ETag一致なら304で本文を省略します。差分は最終状態へ集約し、`upserts`と`deleted_ids`で返します。ダイヤ設定は小さいため常に全件を返します。`since_version=0`は全現存便を返します。サーバーより先の版を要求した場合は422になるため全取得してください。

## Dockerで運用

```sh
docker build -f Backend/Dockerfile -t bustime-api .
docker volume create bustime-data
docker run -d --name bustime-api --restart unless-stopped \
  --env ADMIN_API_KEY --mount source=bustime-data,target=/data \
  -p 127.0.0.1:8000:8000 bustime-api
```

永続ボリュームはUID 10001で読み書き可能にします（名前付きボリュームは初回のコンテナ所有権を引き継ぎます）。HTTPS終端のリバースプロキシ経由で公開し、管理画面には管理者だけがアクセスできるように運用します。1つのDBは同一ホストのローカルディスク上で使用します。複数ホストでSQLiteファイルを共有しません。DBの定期バックアップにはSQLiteのbackup APIを使ってください。稼働中の`.sqlite3`だけをコピーするとWALの内容を取りこぼします。DBを復元して版が巻き戻った場合、アプリは版の差を検知して全件再取得します。管理者キー変更は環境変数を更新して再起動します。

従来の FastAPI の公開先は `https://bus-api.hr0101.dev/api/v1` です。アプリの新しいビルドは Cloudflare Workers の `https://bustime-timetable.hararyuto0101.workers.dev/api/v1` を使用します。

## 検証

```sh
.venv/bin/pytest Backend/test_api.py Backend/test_security.py -q
python3 -m Backend.generate_test_fixture
git diff --exit-code BusTimeAppTests/Fixtures/timetableSeed.json
```

APIテストは認証、入力検証、CRUD、削除差分、ETag、トランザクション、予約公開、運休、CSV、再起動後の永続性に加え、本文解析前の認証・サイズ制限・回数制限・保護ヘッダーを確認します。iOSの`TimetableRepositoryTests`ではテスト用の115便、ETag・変更経路だけの取得・削除・画面反映・臨時運休を検証します。

## iOSのオフラインキャッシュ

アプリは App Group の `Timetables/cache-v1.json` へ検証済みデータを原子的に保存します。経路ごとの版番号・名前、運行日設定、便と停留所ID・名前・時刻、ETag、最終確認時刻を保持します。従来の Application Support にあるキャッシュも移行時に読み込めます。停留所の位置と経路の選択肢はアプリ内の定義を使います。時刻表のキャッシュは端末バックアップから除外します。

次回起動時は保存したダイヤを即座に表示します。最後の確認成功から6時間未満なら通信を省略し、6時間以上たっている場合に ETag と版番号を確認します。ネットワーク未接続時は保存データを使い、通信復帰を`NWPathMonitor`で検出したら同期を再開します。API障害や不正なレスポンスでは正常なキャッシュを維持します。接続先を変更した場合は以前のキャッシュを表示に使い、新しい接続先から全件を取り直します。

ホームと時刻表の両方で接続状態と最終更新を表示し、下へ引くか更新ボタンで手動確認できます。3日以上確認できていない場合は注意を表示します。画面の「最終更新」は保存済み API データの各経路の `updated_at` の最大値です。変更なしの304応答では、通信抑制に使う内部の `verifiedAt` だけを更新します。初回取得前は接続・取得を案内し、一度取得するとオフラインでも時刻表を表示できます。

Debugのシミュレーター検証では`-UITestTimetableOffline`を追加するとネットワーク未接続状態を再現できます。一度APIから取得したあと、同じ接続先でアプリを終了・再起動すれば、保存した便とオフライン表示を確認できます。実機の機内モードでは追加の設定は不要です。

## hr0101.devへの配備準備

Lightsail + Cloudflareで`bus-api.hr0101.dev`を公開するCompose設定と運用・セキュリティ手順は[deploy/README.md](deploy/README.md)を参照してください。

## 依存関係のセキュリティ確認

`Backend/requirements.lock` を `pip-audit -r Backend/requirements.lock` で検査し、GitHub Actions でも同じ検査を行います。certifi は2026.10.19、opentelemetry-api は1.45.2へ更新しています。ロックファイルの変更だけでは、従来の Lightsail 上で稼働中のコンテナは更新されません。[配備手順](deploy/README.md#更新バックアップ) に従って再ビルドし、稼働中のバージョンと API の応答を確認してください。Cloudflare Worker はこれらの Python パッケージを使用しません。
