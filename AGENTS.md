<!-- BEGIN TIMETABLE MAINTENANCE -->
# 時刻表のデータ管理と通信仕様

このプロジェクトのダイヤ管理・同期を変更する前に、[README の設計説明](README.md#時刻表の配信と通信量を抑える設計) と [Cloudflare の運用手順・AI エージェント向けルール](Backend/cloudflare/README.md) を確認してください。

- 本番ダイヤは Cloudflare D1 の `timetable_revisions` と `current_timetables` で管理し、Worker `bustime-timetable` の読み取り専用 API から配信します。接続先は `Backend/cloudflare/wrangler.jsonc` が基準です。
- ダイヤの変更は本番の現行データを確認してから、`publish.py` による検証・SQL 生成、ローカル確認、本番バックアップ、取込、公開検証の順に進めます。既存の版履歴を保ち、修正・取り消しも新しい版で公開します。
- アプリは端末保存を優先します。自動確認は最終確認成功から6時間以上経過した起動・復帰・回線復帰時と、通知を登録している端末のバックグラウンド更新（実行時刻はiOSが決定）で行い、ETag と経路の版番号で変更された経路だけを取得します。手動更新は6時間の待機を省略し、Worker の10分間のエッジキャッシュを利用します。
- 画面の「データ更新」は保存済み API ダイヤの `updated_at` の最大値です。「掲示の改定日」は選択中の経路の `source_revised_on` に日本の日付で保存します。端末の `verifiedAt` は更新確認の間隔と古さの判定に使います。
- Release の便データは API と App Group の保存データから扱います。`Backend/seed.json` は初期値・テストの原本で、iOS の fixture は `python3 -m Backend.generate_test_fixture` で生成します。ローカルの旧 FastAPI 管理画面はローカル SQLite にのみ保存されるため、本番 D1 への反映は `publish.py` による正規の取込手順で行います（旧 Lightsail サーバーは退役停止済みのため再起動しません）。

<!-- END TIMETABLE MAINTENANCE -->
