# BusTimeApp

<p align="center">
  <img src="BusTimeApp/Assets.xcassets/AppIcon.appiconset/bus-timetable-1024.png" width="220" alt="BusTimeAppのピクセルアートアイコン">
</p>

コロンブスシティ、海浜幕張駅、ヨーカドー前を結ぶバスについて、「次に乗れる便」を最短の操作で確認するためのiPhoneアプリです。

時刻表を並べるだけではなく、現在地、時間帯、前回の行き先、当日の残り便、土日祝、午前4時の運行日境界まで考慮して、今見るべき経路と便を提示します。通知、Live Activity、ウィジェット、Siri／ショートカットにも同じ時刻表と経路判断を共有しています。

> このアプリの案内は登録済みの予定時刻を基準にしています。遅延・臨時運休は自動反映されません。実際の運行は現地の案内を優先してください。

## 目次

- [対応環境](#対応環境)
- [対応する停留所と経路](#対応する停留所と経路)
- [このアプリで特にこだわったこと](#このアプリで特にこだわったこと)
- [時刻表の配信と通信量を抑える設計](#時刻表の配信と通信量を抑える設計)
- [画面と情報の流れ](#画面と情報の流れ)
- [アーキテクチャ](#アーキテクチャ)
- [プロダクト仕様リファレンス](#プロダクト仕様リファレンス)
- [状態・保存・外部境界のリファレンス](#状態保存外部境界のリファレンス)
- [実装ファイル索引](#実装ファイル索引)
- [エンジニア面接で説明したい技術設計](#エンジニア面接で説明したい技術設計)
- [現在認識している技術的トレードオフと次の改善](#現在認識している技術的トレードオフと次の改善)
- [ビルドと実行](#ビルドと実行)
- [ローカライズの更新](#ローカライズの更新)
- [Debug用の再現機能](#debug用の再現機能)
- [テストとCI](#テストとci)
- [データの保守](#データの保守)
- [保守作業のチェックリスト](#保守作業のチェックリスト)
- [プライバシー概要](#プライバシー概要)

## 対応環境

- iPhone専用
- iOS 27.0以降
- SwiftUI
- アプリ本体、単体テスト、UIテスト、Widget Extensionの4ターゲット
- 外部パッケージ依存なし

ホーム画面ウィジェットとLive Activityを同梱しています。アプリ本体、ウィジェット拡張、テストのDeployment TargetはすべてiOS 27.0です。

## 対応する停留所と経路

停留所名は現地の案内との一致を優先し、表示言語にかかわらず日本語表記を維持します。

| 出発地 | 目的地 | 経路上の扱い |
| --- | --- | --- |
| コロンブスシティ | 海浜幕張駅 | 直行便と買い物便 |
| 海浜幕張駅 | コロンブスシティ | 直行便とヨーカドー前経由便 |
| コロンブスシティ | ヨーカドー前 | 海浜幕張駅経由 |
| 海浜幕張駅 | ヨーカドー前 | 買い物便 |
| ヨーカドー前 | コロンブスシティ | 買い物便 |

便のモデルは始点と終点だけに限定せず、任意個の途中停留所と各停留所の時刻を持てるようにしています。そのため、経由地、停車順、出発・到着時刻を画面、通知、ウィジェットで同じデータから表現できます。

## このアプリで特にこだわったこと

### 1. 開いた瞬間に、いま必要な便が分かる

- ホームではおすすめの便の発着時刻と、現在時刻または指定時刻との差を表示します。
- 経路、運行日、出発／到着検索、時刻のどれを変更しても結果を即時更新します。検索実行ボタンはありません。
- コロンブスシティと海浜幕張駅の間では、ホームと時刻表で「すべて」「直行」「お買い物便」を切り替えられます。経路を変えると「すべて」に戻ります。所要時間の差は同じ運行日・同じ経路の最短の直行便を基準にします。
- 検索結果はおすすめの便とほかの候補を合わせて最大4便に絞り、出発検索では次便から順に、到着検索では指定時刻までに着く便を新しい順に表示します。
- 出発時刻を過ぎた便、1分未満の便、時間と分をまたぐ残り時間を分けて表現します。カウントダウンは分単位で更新します。
- アプリがバックグラウンドにいる間は時計、カウントダウン、天気の定期処理を止め、復帰時に必要な情報だけ更新します。
- 復帰時、過去になった検索時刻は現在時刻へ戻しますが、利用者が指定した未来時刻は保持します。
- 選択中のタブ、運行日、検索種別、検索時刻、前回の行き先を保存し、次回起動時も文脈を引き継ぎます。
- 初回起動では、必要な便の見方、ルートと時刻の選び方、通知／Live Activityを3ページで案内します。最後まで完了したときだけ既読にし、ホームからいつでも見直せます。

### 2. 現在地・時間帯・利用者の選択を競合させない経路判断

- 位置情報が利用できる場合は、3停留所のうち1.5 km以内で最も近い停留所を出発地候補にします。
- 120秒より古い位置情報や、水平精度が500 mを超える情報は採用しません。
- 現在地がない場合は、正午より前を自宅から出る時間帯、正午以降を帰宅する時間帯として経路を提案します。
- 前回の「経路」ではなく、駅かヨーカドー前かという「相手側の停留所」を記憶します。朝夕で向きが逆になっても、行き先の好みを保てます。
- ヨーカドー前行きの最終便後など、候補経路に残り便がなければ、次に利用できる経路へ切り替えます。
- 利用者が手動で選んだ経路は、後から届いた位置情報で勝手に上書きしません。「現在地から選び直す」を明示的に押したときだけ自動判断へ戻します。
- 出発地と目的地を個別のメニューで選べるほか、逆方向の経路が存在するときはワンタップで入れ替えられます。
- 土日祝や全便終了後でも停留所の選択肢自体は隠しません。別の平日の時刻表を調べる操作を妨げないためです。
- なぜその経路になったのかを、現在地・時間帯・手動選択のアイコンと説明で表示します。

### 3. 深夜便と運休日を正しく扱う「午前4時区切り」

- 0:00〜3:59の便は、カレンダー上の当日ではなく前日の運行日に属するものとして扱います。
- 土日と内閣府公表の国民の祝日・休日を運休日として判定します。判定は端末のタイムゾーンに左右されない日本時間固定です。
- 当日の最終便後は空表示で終わらせず、次の実運行日の始発へ繰り越します。
- 週末や祝日をまたぐ検索、通知、ウィジェットも、次に実際に走る平日まで最大14日探索します。
- 深夜に直前の運行日が運休だった場合は、午前4時以降の当日始発から探します。
- 今日から28日分の日付と曜日・祝日を表示します。日付指定時は出発または到着の暦日で検索し、通知には便の運行日を使います。
- 運休日でも時刻表そのものは隠さず、運休の案内と平日ダイヤを同時に確認できます。
- 祝日データは2027年12月31日まで確認済みで、残り有効期間が90日以下になるとテストが失敗する仕組みです。

### 4. 一覧性と操作性を両立した時刻表

- 午前4時を一日の先頭として時間帯ごとにまとめ、0〜3時台の深夜便は末尾へ並べます。
- 通常の文字サイズでは1行6列、アクセシビリティ文字サイズでは1行4列へ自動変更します。
- 各時刻セルは最低44 ptのタップ領域を確保し、通知設定画面へ直接つながります。
- 現在時刻の時間帯、通知済みの便、おすすめ便、出発済みの便、注記のある便を区別します。
- 「カラー以外で区別」を有効にすると、通知済みはベル、おすすめは破線枠として示し、凡例も形状を説明する文言へ変わります。
- VoiceOverには、出発・到着・経由情報・通知状態・出発済みかどうかをまとめた読み上げラベルを渡します。
- 出発済みの便も消さずに残します。次の運行日に対する通知候補として時刻表全体を参照できるためです。
- 運行中で通知がまだ1件もない場合にだけ、時刻セルから通知を設定できることを案内します。

### 5. 通知とLive Activityを同じ便から管理

- 各便の5分前、10分前、15分前から通知時刻を選べます。
- 同じ乗車日の同じ便には通知を1件だけ持ち、再設定時は既存設定を置き換えます。便ごとに安定した一意な通知IDを使います。
- 通知許可が未確認なら設定時に要求し、拒否済みならiOSの設定画面への導線を出します。
- 過去になる通知、運行日を決められない便、登録失敗を別々のエラーとして扱います。
- 通知一覧では個別削除と全件削除ができ、期限切れの保存データは起動時に整理します。
- 通知の保存形式にはバージョンを持たせ、旧形式からの移行を実装しています。壊れた保存データを無理に上書きしません。
- Live Activityはロック画面とDynamic Islandの展開・コンパクト・最小表示に対応し、経路、出発／到着、残り時間、出発済み状態を表示します。
- 残り時間はシステムが時刻に合わせて数え進める表示を使い、アプリが停止していても減っていきます。秒を出さない時間・分表記で表示します。
- 出発時刻をActivityの期限（`staleDate`）として開始時と更新時の両方で渡し、アプリから更新が届かなくても出発後は「出発済み」に切り替えます。アプリからの更新は残り分が変わったときだけ送り、過剰な更新を避けます。
- 実行中のLive Activityは再起動後に復元できます。別便が表示中、機能が許可されていない、すでに出発済みなどの失敗理由も案内します。
- 対応端末ではLive Activityを初期状態で有効にし、設定画面のToggleでいつでも変更・保存できます。
- 通常通知を残したままLive Activityを開始でき、通知が未設定なら5分前通知と一緒に開始できます。

### 6. アプリを開かなくても使えるウィジェットとSiri

- ホーム画面のSmall／Mediumと、ロック画面のAccessory Rectangularウィジェットに対応します。
- 次の便とその次の便、経路、残り時間、現在地から選んだかどうかを表示します。
- WidgetKitの再読み込みが遅れても表示が古くなりにくいよう、先の6便を取得し、最大120分先まで1分ごとのTimelineを事前生成します。出発時には次便が自動で繰り上がります。
- ウィジェットは許可済みの場合だけ位置情報を1回取得し、キャッシュがあれば待たずに利用します。手動経路がある場合は位置情報より優先します。
- アプリとウィジェットはApp Groupで前回の行き先と手動経路を共有します。共有領域が利用できない場合もアプリ単体は標準の保存領域へフォールバックします。
- ウィジェットをタップすると独自URLで表示中の経路を渡し、アプリのホームを同じ経路で開きます。URLには日本語ではなく安定した停留所IDを使います。
- 「ショートカット」アプリのアクションとして、次の3つを登録しています。Siriは日本語・英語の呼びかけで起動できます。
  - 「次のバスを調べる」：アプリを開かず、経路、出発、到着、残り時間を1文で返します。経路は省略でき、省略時はアプリと同じ判断で決めます。出発日時を値として返すので、後続のアクションへ渡せます。
  - 「経路を指定して開く」：指定した経路のホームを開きます。ウィジェットのタップと同じく「自分で選んだ経路」として扱い、位置情報で上書きしません。
  - 「次の便の通知を設定」：指定した経路の次の便に、5・10・15分前の通知を設定します。Live Activityも同時に開始できます。運休日や今日これから通知できる便がないときは、別の運行日へ繰り越さず失敗として終えます。
- 状態を変える後ろの2つは、アプリを開いて既存の通知・Live Activity処理で実行します。通知一覧はコントロールと同じViewModelで管理します。依頼は`ShortcutRequestCenter`が受け渡し、15秒以内に処理されなければショートカットを失敗として終えます。

#### コントロールセンターから乗る便を選ぶ（#152）

コントロールセンターの「＋」から「コントロールを追加」を開き、BusTimeAppの項目を選びます。初回はアプリで時刻表を取得し、通知とLive Activityを許可してください。

- **乗るバスを選ぶ**は編集時に駅行き・マンション行きを設定します。タップするとアプリ上部に直近5便が表示され、「さらに先の便を見る」で一覧を広げられます。経路名を押すと行き先を変更できます。ほかのシートで入力中の場合は、そのシートを閉じてから表示します。コントロールの長押しはiOSの編集操作です。
- **指定した便を開始・終了**は編集時に「駅行き／マンション行き」と「次の便／次の次の便」を選びます。行きと帰りで別々に追加できます。タップ時点で指定した順番の便が発車まで1分超・60分以内なら、アプリを開かずに通知とLive Activityを開始します。対象外の場合は別の便に繰り下げません。同じ設定のボタンをもう一度押すと表示を終了して、コントロールから追加した未配信通知を取り消します。以前からの手動予約は残します。
- 手動選択の候補は端末保存済みのダイヤで出発まで1分超、8時間未満の便です。新規通知は5分前、残り5分以下なら1分前です。深夜便は同じ運行日の続きとして扱います。
- 発車時刻をLive Activityの期限に設定します。アプリ停止中はiOSが期限切れを反映し、次回のアプリ復帰時またはコントロール実行時に終了処理を行います。サーバーからの終了通知は使用していません。

### 7. 時刻・季節・実際の天気で変わるピクセルアート

背景は画像の差し替えではなく、SwiftUIの`Canvas`で4 pt単位のピクセルアートとして描画しています。

- 夜、薄明、夜明け、朝、昼、夕焼け、夕暮れ、夜空のキーフレーム間を連続補間し、空・水面・地面・カード・文字・アクセントを同じ時刻から生成します。キーフレームは時計の時刻ではなく、その日の日の出・南中・日の入りからの前後で持ちます。
- 季節は空の色だけでなく、日の出・日の入り、海と砂浜、雲の形、季節のモチーフまで、日付から連続的に変わります。詳しくは次の「季節の表現」にまとめています。
- 空と海は色数を量子化し、ベイヤーディザと決定的な疑似乱数で、毎フレームちらつかないピクセル表現にしています。
- 太陽と月は時刻に沿って移動します。月は朔望月から月齢と照らされる面を計算し、新月・満月の実日付に対するテストもあります。
- 星の瞬き、流れ星、雲、遠景の街と夜景、海を進む船を重ねています。
- 海にはうねり、白波、岸の泡、太陽・月の反射を描き、約12.4時間周期の潮位で水際を動かします。
- 前景には道路の外側線、かすれた中央線、ひびや摩耗、電柱、たるみのある電線、街灯、季節で姿を変える街路樹、バス停標識とコンクリート基礎を描いています。
- 街灯は日の入り前後に空が暗くなると点き、日の出の30分前に消えます。日の短い冬は早く点いて遅く消えます。雨天では濡れた道路への光と反射を強めます。
- Open-Meteoから海浜幕張駅付近の現在天気を取得し、雲量、風、雨、雪、霧、雷を別々の状態として背景へ反映します。天気取得に端末の現在地は送りません。
- 風で雲・降水・白波の見え方を変え、雨量は3段階、雪は降り方と積雪、雷は稲光、霧は帯状の層として表現します。
- 天気は1分ごとに更新要否を確認し、実通信は15分間隔に抑えます。失敗時は1、2、4、8、15分と待ち時間を伸ばす指数バックオフを使います。
- 取得済み天気はバージョン付きでキャッシュし、通信失敗時も最後の空模様を維持します。未来時刻を持つ不正なキャッシュは破棄します。
- 空の配色は1分ごとに時刻へ追従し、昼夜が切り替わる際は短いアニメーションでなじませます。
- 「視差効果を減らす」が有効な場合は背景と降水を静止画として描きます。非アクティブ時も更新を止めます。
- アプリアイコンも同じ世界観で、正面向きのバス、道路、バス停、空をピクセルアートにまとめています。

#### 季節の表現

季節は月で区切らず、年内の日付（`SeasonalDay`）から次の値を連続的に求めます。描画は季節を直接分岐せず、これらの値だけを見ます。

| 値 | 求め方 | 使い道 |
| --- | --- | --- |
| 日の出・南中・日の入り（`DaylightSchedule`） | 海浜幕張駅付近（北緯35.648度、東経140.042度）と日付から、NOAAの太陽位置の近似式で計算。国立天文台の暦（千葉）との差は数分 | 空のキーフレームの時刻、太陽・月の軌道、太陽と月の入れ替わり、街灯の点灯 |
| 季節の混ざり具合（`SeasonBlend`） | 各季節の代表日（4/15、7/16、10/16、1/15）で最も強く、隣の季節の代表日へ向けてなだらかに移る。5月末・8月末・11月末・2月末が2つの季節のちょうど中間 | 空・海・砂浜・街路樹の色、星の澄み具合、雲の形、モチーフの出し方 |

夏至の昼はおよそ4:25〜19:00、冬至は6:45〜16:30です。南中は経度と均時差により11:23〜11:54で、空の移り変わりの中心も南中に合わせます。薄明の長さは季節であまり変わらないため、昼の長さだけが日付に応じて伸び縮みします。

| 季節 | 昼の空 | 夜明け・夕焼け | 夜 | 海と砂浜 | 雲 | モチーフ |
| --- | --- | --- | --- | --- | --- | --- |
| 春 | かすんだ淡い空。地平線は桃色を帯びた白 | 淡い桃色・藤色ににじむ | 春霞で暗い星が最も隠れる | やわらかく霞んだ青緑の海と明るい砂浜 | 丸い積雲 | 桜の街路樹、舞う花びら、水平線の春霞 |
| 夏 | 濃く高い青。最も鮮やか | 青を混ぜず、濃い橙から赤へ焼ける | 湿った空気で暗い星が隠れる | 明るく澄んだ青緑の海と白く乾いた砂浜 | 地平線から湧き上がる入道雲 | 青葉の街路樹、道路への日差しの照り返し、5日に1度の夜の花火 |
| 秋 | 澄んだ深い青 | 紅や琥珀色が冴える。春より1時間ほど早く暮れる | 澄んで星が多く、月明かりが海に強く落ちる | 深い青の海と色づいた砂浜 | 高い空のうろこ雲とすじ雲 | 紅葉の街路樹、昼の赤とんぼ |
| 冬 | 低く白っぽい空。最も淡い | 共通の夜明け・夕焼け。日が最も短い | 最も澄み、暗い星まで見える | 深く暗い紺の海と灰色がかった砂浜 | 少なく薄い雲 | 葉を落とした街路樹と夜のイルミネーション、朝の霜、くっきり見える対岸の街 |

- 夜空と夕焼けには季節の色を一律に混ぜません。混ぜると、黒に近い紺の夜空が灰色や茶色に濁り、夏の夕焼けが灰紫になるためです。夜空はどの季節も深い紺のままにし、季節の違いは星の見え方で表します。
- 同じ正午の空は、どの季節の組み合わせでもΔE 10以上離れます。春と秋は、同じ時計の時刻でも、日の出・日の入りから同じだけ離れた時刻でもΔE 10以上離れます。
- 隣り合う日の同じ時刻の空の色差は、一年を通してΔE 2.0以下です。月の境目で一晩のうちに空が変わることはありません。
- 季節のモチーフは、景色とカードの読みやすさを壊さない大きさと濃さにとどめます。動くもの（花びら、赤とんぼ、花火）は数を抑え、「視差効果を減らす」が有効なときは止めた一枚として描きます。
- 季節と背景の時刻は、運行判定と同じ日本時間の暦とアプリ内の現在時刻（`AppDate`）で決めます。設定画面のプレビューも、背景本体と同じ日付で描きます。
- Debugビルドでは`-forceSeason`と`-forceDayOfYear`で、時刻はそのままで季節だけを切り替えられます（「Debug用の再現機能」を参照）。

### 8. 背景に埋もれない配色と、利用者が調整できる見た目

- 配色は自動、システム、ライト、ダークから選択できます。自動では背景の昼夜に合わせてColor Schemeを切り替えます。
- 設定画面では背景本体と同じ季節で朝・昼・夕方・夜の背景を小さく並べ、天気の最終更新時刻やキャッシュ表示中かどうかも確認できます。
- カードの透け具合を0〜100%で調整して保存できます。時刻表のような情報密度の高いカードは自動的に少し濃くします。
- 「透明度を下げる」が有効なら設定値に関係なくカードを不透明にし、背景との混色を防ぎます。
- 夕暮れの途中で文字色だけが灰色へ溶けないよう、文字とカード面を同じしきい値で一括切り替えします。
- 背景との相対輝度からアクセント上の文字色を白／黒で選びます。1日24時間×四季について、本文、アクセント、警告・成功色のコントラストを単体テストしています。
- 未選択のチップにも背景を持たせ、景色の明暗に左右されにくくしています。
- システムのLiquid Glassに沿うタブを使います。iOS 26より前のためのカプセル型タブバーはコードに残っていますが、iOS 27.0以上を対象にしているため使われません。
- 画面の本文幅は最大520 ptに抑え、大きいiPhoneでも視線移動が広がりすぎないようにしています。
- ハプティクスはタップ、成功、失敗という明示的な操作結果だけに使い、自動更新では鳴らしません。

### 9. Dynamic Typeと支援機能を後付けにしない

- フォントは`ScaledMetric`を基に拡大し、太字テキスト設定も独自フォント指定へ反映します。
- ホームと時刻表では共通の経路カードに出発地と目的地を縦に並べます。おすすめの便には各停留所名と発着時刻を表示します。アクセシビリティ文字サイズでは、時刻とボタン群を縦並びへ切り替えます。瞬間的な画面幅ではなく文字サイズを基準にするため、レイアウトが不安定になりません。
- 文字サイズに合わせてタップ領域も拡大し、標準時でも最低44 ptを確保します。
- 主要ボタン、タブ、経路選択、時刻セルにVoiceOverのラベルとヒントを付け、装飾アイコンや区切り線は読み上げから除外します。
- 背景はVoiceOverの要素にせず、色反転の対象からも外して、情報と装飾の責務を分けています。
- セクション見出しには見出しTraitsを付け、画面内を見出し単位で移動できます。
- 「ボタンの形」を有効にすると境界線を強め、「カラー以外で区別」では通知・おすすめ状態を形でも示します。
- 「視差効果を減らす」では背景、タブ切り替え、押下時スケールなどの不要な動きを止めます。
- UIテストでは最大文字サイズで主要操作と時刻セルが押せること、アクセシビリティ監査、RTLでも主要操作が保たれることを確認します。

### 10. 日本語・英語・簡体字中国語を一つの原本から生成

- 画面、通知、ウィジェット、Siriの文言を日本語・英語・簡体字中国語で用意しています。
- 文言は`Scripts/localization_strings.py`を唯一の原本とし、String Catalogと型付きの`L10n.swift`を生成します。
- 単数・複数や複数引数を含む文言を、言語に合った形式で生成できます。
- CIで生成物と原本の差分を検出し、翻訳追加後の生成忘れを防ぎます。
- UIテストは3言語で主要画面を起動し、タブと経路選択が操作できることを確認します。
- 開発言語、運行判定、24時間表記は別の責務として扱います。表示言語や端末地域を変えても、日本のバス時刻がずれません。

### 11. 失敗しても主目的を妨げない設計

- ホーム画面とアプリ全体の画面遷移に有限状態機械を使い、空、検索中、結果あり、運休、エラーや各Sheetの状態を一元管理します。
- 天気が取れない場合は時刻表を止めず、最後の天気または晴れの背景で動作を継続します。
- 位置情報が拒否・不正確・古い場合は時間帯判断へフォールバックし、必要なときだけ設定画面への導線を出します。
- App Groupが使えない場合、通知保存が旧形式の場合、Live Activityが使えない場合にも、それぞれ縮退動作を用意しています。
- OSLogを位置情報、通知、永続化、性能、天気のカテゴリへ分けています。
- MetricKitのクラッシュ、ハング、性能情報は外部サービスへ転送せず、受信件数だけを統合ログへ記録します。
- Debugビルドでは現在時刻、天気、背景アニメーション、保存状態を起動引数で固定でき、時刻・天候依存の画面を再現可能にしています。

### 12. プライバシーを機能の境界として明示

- アプリ本体の Privacy Manifest はトラッキングなしを宣言し、API の接続ログに関する診断データをアプリ機能の用途で申告しています。
- Required Reason APIは、アプリ設定とApp Group共有に使うUserDefaultsだけを宣言しています。
- 端末の位置情報は最寄り停留所と経路の選択に使います。天気APIには海浜幕張駅の固定座標を指定し、利用者の現在地を送りません。
- ウィジェットはアプリ側で位置情報が許可されている場合に限り現在地を要求し、自ら許可ダイアログを出しません。
- 天気通信はAPIキー不要のOpen-Meteoへ、現在の天気コード、降水量、雲量、風速だけを問い合わせます。
- アプリとウィジェットは同一のApp Groupだけで設定を共有します。

## 時刻表の配信と通信量を抑える設計

### API 化でダイヤの管理とアプリの配布を独立させる

2026年12月の変更で、時刻表を Cloudflare D1 で管理し、Workers の読み取り専用 API から配信する構成に移しました。運用者はダイヤを一か所で更新でき、既存経路の時刻・便・運行日設定の変更を、アプリの再ビルドや App Store の審査を待たずに届けられます。停留所や経路の選択肢、画面仕様を変える場合はアプリ側の改修も必要です。

API 化と同時に、普段の利用は端末内の保存データで完結するようにしています。時刻検索、タブ切り替え、カウントダウン、Widget、Siri のために、その都度サーバーへ時刻表を問い合わせる処理はありません。ダイヤの管理をしやすくしながら、利用者の通信量、待ち時間、オフラインでの使いやすさも守る設計です。

```mermaid
flowchart LR
    D1[Cloudflare D1 の公開済みダイヤ] --> W[Workers と10分間のエッジキャッシュ]
    W -->|初回取得・変更経路の差分| R[TimetableRepository]
    R --> C[App Group の端末キャッシュ]
    C --> A[ホーム・時刻表・通知]
    C --> E[Widget・Siri・ショートカット]
```

### 更新確認とデータ取得を分ける

| 状況 | 通信と表示の動き |
| --- | --- |
| 初回取得前 | 経路一覧と対応する5経路の時刻表を取得し、検証後に端末へ保存 |
| 保存済みで最終確認から6時間未満 | 保存データを即時表示し、自動更新の通信を省略。アプリ再起動後も確認時刻を引き継ぐ |
| 最終確認から6時間以上経過 | 起動・前面復帰・回線復帰の際に、経路一覧へ `If-None-Match` を付けて更新確認 |
| 変更なし | `304 Not Modified` で本文を省略し、保存した便をそのまま使用 |
| 変更あり | 経路ごとの `version` を比べ、変更された経路だけ `since_version` 付きで差分取得 |
| 差分取得 | `upserts` で追加・変更、`deleted_ids` で削除を反映。運行日設定は経路単位で全件受信 |
| 差分履歴がない・版が巻き戻った | 必要な経路を全件取得。破損した端末キャッシュや接続先変更時も全件取得で復旧 |
| 手動更新 | 引っ張って更新・更新ボタンで6時間の待機を省き、更新確認を実行 |
| オフライン・API 障害・不正なデータ | 検証済みの保存データで表示を継続。初回取得前は取得が必要なことを表示 |

6時間は自動確認を許可する間隔です。バックグラウンドで6時間ごとに必ず通信するタイマーや、更新を端末へ即時通知する仕組みはありません。手動更新にも ETag と経路の版番号を使います。

掲示改定日に未対応のキャッシュに日付がない場合は、最初の通信で6時間の待機と ETag を省略し、経路一覧から同じ版に登録済みの日付を補います。失敗した場合、その起動中の次回以降は通常の待機時間が適用されます。手動更新ではすぐに再試行できます。

### 端末保存とエッジキャッシュで負荷を抑える

`TimetableRepository` は同時に発生した同期をまとめ、変更された全経路の検証が成功してから新しいデータ一式を保存・適用します。端末保存先は App Group の `Timetables/cache-v1.json` で、Widget とショートカットにも共有します。検索や表示用のデータと、通信中・オフラインなどの接続状態を分けて持つため、通信を待たずに保存済みダイヤを使えます。

Workers でも公開 API の完全な応答をエッジごとに10分間キャッシュします。キャッシュがある間は、ETag による304応答を含めて D1 を読みません。エッジの初回アクセス、期限切れ、キャッシュ退避時には D1 を参照します。ダイヤの公開後は、エッジキャッシュと端末の確認タイミングに応じて反映されます。手動更新もエッジキャッシュの有効期限内は保存済みの応答を参照します。

### 配信データの更新日時・掲示の改定日・端末の確認時刻

画面の「データ更新」は、端末に保存された各経路の API レスポンス `updated_at` のうち最新の日時です。掲示改定日が未登録の経路では、従来どおり「最終更新」として表示します。変更なしの304応答やアプリ再起動でも表示日時を維持します。

「掲示の改定日」は、選択中の経路の `source_revised_on` です。マンションの掲示に記載された日本の日付を使い、登録済みの経路に表示します。時刻や運行期間の判定には使いません。

`verifiedAt` は端末が最後に更新確認に成功した時刻として別に保存します。こちらは6時間の通信抑制と、3日以上確認できていない場合の注意表示に使用します。

### データの管理先と検証

本番の公開済みダイヤは D1 の `timetable_revisions`、現行版は `current_timetables` ビューで確認できます。`Backend/seed.json` は初期データとテスト用の原本です。運用中の D1 に対して更新するときは、本番の最新データを読み出し、編集対象以外のダイヤも保持します。

Release アプリには時刻表のテスト fixture を含めず、初回に API から取得します。Debug のテストで使う fixture は `python3 -m Backend.generate_test_fixture` でサーバーの seed から生成します。Swift 内に便の一覧を再追加すると、配信済みダイヤと別の管理元が生まれるため、この構成を保守の基準にします。

端末キャッシュ・6時間の境界・手動確認・ETag・差分と削除・不正な更新からの復旧・API 更新日時の維持は `TimetableRepositoryTests` で検証しています。Worker の本番応答では `X-Timetable-Cache` の `MISS`／`HIT` と304応答も確認しています。

公開 API では、既知の経路・クエリだけを D1 読み取り前に受け付け、IP ごとのリクエスト制限と D1 問い合わせの共有制限を設けています。制限中も端末に保存した時刻表は利用できます。Cloudflare の制限は拠点ごとの近似値であり、分散攻撃や無料枠の枯渇を完全に防ぐ保証はありません。設定、運用上の注意、CI の秘密情報・依存関係検査は [API の防御と限界](Backend/cloudflare/README.md#公開-api-の防御と限界) を参照してください。

具体的なコマンド、D1 のバックアップ、公開後の確認、復旧と AI エージェントの作業ルールは [Cloudflare の運用手順](Backend/cloudflare/README.md) にまとめています。旧 Lightsail は2026年12月5日に停止し、公開ポートを全閉鎖しました。通常運用は Cloudflare のみです。旧構成とデータ保管範囲は [バックエンドの README](Backend/README.md) を参照してください。

## 画面と情報の流れ

```text
現在地 ─┐
時間帯 ─┼─> 経路選択 ─> 運行日・出発/到着・時刻 ─> おすすめと候補の最大4便
手動選択 ┘       │                                  │
                  └─ App Group ─> Widget / Siri      ├─ 通知
                                                     └─ Live Activity

日本時間・土日祝・午前4時境界 ────────────────────────┘
Open-Meteo ─> 天気キャッシュ ─> 時刻・季節連動のピクセル背景
```

## アーキテクチャ

| 領域 | 主な役割 |
| --- | --- |
| `ContentView` / `AppCoordinator` | アプリ全体の状態、ライフサイクル、Sheet、Alert、タブ、Deep Link |
| `BusTimetableViewModel` | 経路判断、検索条件、運行判定、カウントダウン、位置情報、Live Activity |
| `DataModels.swift` | 任意個の停留所を持てる便と停留所時刻のモデル |
| `Shared/BusSchedule.swift` | 共有する停留所・経路・次便検索と Debug テスト用ダイヤ |
| `Features/Timetable/Data` | API の版確認・差分取得・検証・App Group への時刻表保存 |
| `Backend/cloudflare` | Workers の時刻表配信・問い合わせ受付 API、D1 スキーマ、ダイヤ取込ツール |
| `Shared/ServiceCalendar.swift` | 日本時間、土日祝、祝日データ有効期限 |
| `Shared/AppDate.swift` / `SharedAppData.swift` | 再現可能な現在時刻、App Group設定、ウィジェットDeep Link |
| `Shared/AppDiagnostics.swift` / `AppLogger.swift` | MetricKitとカテゴリ別の統合ログ |
| `Features/Home` | 次便を中心にしたホーム、経路・時刻選択、結果表示 |
| `Features/Timetable` | 午前4時区切りの全時刻表、便ごとの通知導線 |
| `Features/Notifications` | 通知時刻計算、権限、登録、保存、一覧管理 |
| `Features/Weather` | Open-Meteo、WMOコード解釈、キャッシュ、再試行、定期更新 |
| `Features/Settings` / `Tutorial` | 表示・カード・Live Activity設定と初回ガイド |
| `DesignSystem` | 時刻・季節配色、ピクセル背景、カード、ボタン、Dynamic Type、ハプティクス |
| `BusTimeWidgetExtension` | ホーム／ロック画面ウィジェット、Live Activity、Dynamic Island |
| `Features/Shortcuts` | App Intent3種（次便回答、経路を開く、通知・Live Activity開始）と、アプリ画面への依頼の受け渡し |
| `Localization` / `Scripts` | 3言語のString Catalogと型付きAPIの生成 |

UIへ状態を公開するサービスの多くは`@MainActor`へ寄せ、天気取得はプロトコル、時刻はProvider、保存先は`UserDefaults`注入にして、通信・時計・保存状態をテストから差し替えられるようにしています。SwiftのStrict Concurrency Checkingは`targeted`、コンパイラ警告はエラーとして扱います。

## プロダクト仕様リファレンス

ここからは、画面で確認できる振る舞いと、実装時に判断材料となる固定仕様をまとめます。概要説明と重なる部分もありますが、時刻表・通知・Widgetを変更するときの基準として、具体値を省略せず記載しています。

### 登録ダイヤの内訳

Cloudflare D1 への移行時に確認した公開ダイヤは平日用で、5経路、合計115件の経路別エントリを持ちます。以下はその時点の内訳で、運用中の最新値は API で確認できます。買い物便は同じ1便を乗車区間ごとの経路へ展開しているため、経路別エントリ数は物理的な車両便数とは一致しません。

| 経路 | 登録数 | 始発 | 最終 | 備考 |
| --- | ---: | --- | --- | --- |
| コロンブスシティ → 海浜幕張駅 | 47 | 6:03発 → 6:10着 | 0:04発 → 0:11着 | 直行便と買い物便を含む |
| 海浜幕張駅 → コロンブスシティ | 47 | 6:11発 → 6:18着 | 0:13発 → 0:19着 | 直行便とヨーカドー前経由便を含む |
| コロンブスシティ → ヨーカドー前 | 7 | 9:30発 → 9:46着 | 16:30発 → 16:46着 | 海浜幕張駅を経由 |
| 海浜幕張駅 → ヨーカドー前 | 7 | 9:38発 → 9:46着 | 16:38発 → 16:46着 | 買い物便 |
| ヨーカドー前 → コロンブスシティ | 7 | 9:46発 → 9:53着 | 16:46発 → 16:53着 | 買い物便 |

買い物便はコロンブスシティを9:30、10:30、11:30、13:30、14:30、15:30、16:30に発車し、8分後に海浜幕張駅、さらに8分後にヨーカドー前、7分後にコロンブスシティへ戻る構成です。12時台は登録されていません。

時刻文字列が`0:xx`でも並べ替え上は24時台相当として扱います。表示は利用者になじみのある`0:xx`を維持し、運行日の計算だけで前日の便として扱います。

### 画面カタログ

| 画面・表示先 | 主な表示 | 主な操作 | 状態や制約 |
| --- | --- | --- | --- |
| 初回チュートリアル | 経路と上部ボタン、日時と便の絞り込み、通知予約を試せる3ページ | 次へ、完了、閉じる | 最終ページを完了した場合だけ既読。ホームのヘルプから再表示可能 |
| ホーム | 経路選択、運行日、出発／到着検索、指定時刻、おすすめと候補の最大4便、残り時間、運休・エラー案内 | 出発地・目的地選択、経路反転、現在地へ戻す、時刻変更、通知設定 | 条件変更直後に検索。当日以外はリアルタイム機能を非表示または無効化 |
| 時刻表 | 午前4時から始まる時間別グリッド、通知済み、おすすめ、出発済み、注記、凡例 | 経路選択、時刻セルから通知設定 | 通常文字は6列、アクセシビリティ文字は4列。各セル44 pt以上 |
| 通知オプション | 対象便、経路、出発／到着、5・10・15分前、Live Activityの状態 | 通知登録、Live Activity開始・終了、設定を開く | 同じ便は1通知。過去になる通知や他運行日の便は登録不可 |
| 通知管理 | 通知権限、実行中Live Activity、登録済み通常通知 | 個別削除、全削除、Activity終了、iOS設定を開く | 期限切れ保存データを整理し、保存内容とOS側の通知を同期 |
| 設定 | 外観、朝・昼・夕・夜のプレビュー、カード不透明度、天気取得状態、Live Activity | 自動／システム／ライト／ダーク、0〜100% Slider、Toggle | 透明度を下げる等のシステム設定が最終表示へ優先して反映 |
| Small Widget | 選択経路と次便 | タップして同じ経路のホームを開く | 先のTimelineから分単位で更新 |
| Medium Widget | 経路、次便とその次の便、残り時間 | 同上 | Smallより詳細な便情報を表示 |
| Accessory Rectangular | ロック画面向けの次便概要 | 同上 | 表示領域に合わせ情報量を制限 |
| Live Activity | 経路、出発・到着、残り分、出発済み状態 | アプリ側から開始・終了 | ロック画面、Dynamic Islandの展開・コンパクト・最小表示に対応 |
| Siri／ショートカット | 経路、出発、到着、残り時間を一文で回答。通知設定の結果も一文で回答 | 「次のバスを調べる」「経路を指定して開く」「次の便の通知を設定」を実行 | 次便回答はUIを開かず共有ダイヤから計算。後ろの2つはアプリを開き、画面と同じ処理で実行 |

### 検索条件と結果の意味

| 条件 | 動作 |
| --- | --- |
| 今日・出発時刻 | 指定時刻以降に出発する便を古い順に最大2件表示 |
| 今日・到着時刻 | 指定時刻までに到着する便を新しい順に最大2件表示。より指定時刻に近い便が先頭 |
| 他の平日 | 平日ダイヤの確認モード。予定時刻は表示するが、現在からの残り時間、通知、Live Activityは扱わない |
| 土日祝の今日 | 運休案内を表示しながら、確認用の平日ダイヤは隠さない |
| 最終便後 | 今日の空結果だけで終わらず、最大14日先まで次の運行日を探す |
| 0:00〜3:59 | 前日の運行日に属する深夜帯。並び順では当日4時以降の末尾 |
| 過去になった検索時刻で復帰 | 今日の検索だけ現在時刻へ進めて再検索 |
| 未来の検索時刻で復帰 | 利用者の指定を保持して再検索 |

### 自動経路判断の優先順位

経路の決定は、後から届く非同期イベントによって利用者の意思が消えないよう、次の順序で行います。

1. 利用者が手動で選んだ経路
2. 明示的に「現在地から選び直す」を実行した後の、有効な現在地から最も近い停留所
3. 現在地が使えない場合の時間帯。日本時間で12時前は自宅から外出、12時以降は相手側停留所から帰宅
4. 前回選んだ相手側停留所。未保存または不正値なら海浜幕張駅
5. 希望経路に残り便がなければ、同じ出発地から次の出発が最も早い利用可能経路

現在地は取得から120秒以内、水平精度500 m以下で、かつ3停留所のいずれかから1,500 m以内の場合だけ採用します。条件外では位置情報エラーとして主機能を止めず、時間帯判断へ縮退します。

### 運行日と日時計算の不変条件

- すべての運行判定は`Asia/Tokyo`相当の日本時間で行い、端末の地域・表示言語から分離します。
- 運行日の境界は午前4時です。午前4時未満の日時に対応する運行日は前日です。
- 土曜日、日曜日、収録済みの日本の祝日・休日は運休日です。
- 次便と通知日時は最大14日先まで探索します。
- 深夜便の出発日時を作るときは、運行日の翌暦日に配置します。
- 今日以外の平日検索は「時刻表参照」であり、「未来の日付を予約する機能」ではありません。
- 祝日データの確認期限は2027年12月31日です。期限の90日前からテストが更新を促します。

### 主要な固定値

| 領域 | 値 | 意図 |
| --- | ---: | --- |
| 運行日境界 | 4:00 | 深夜便を前日の運行へ所属させる |
| 次運行日探索 | 最大14日 | 連休を越えて次便を探しつつ、破損データによる無限探索を避ける |
| 外出／帰宅の境界 | 12:00 | 現在地なしの初期経路を切り替える |
| 自動選択の最大距離 | 1,500 m | 遠方の現在地から無関係な停留所を選ばない |
| 位置情報の最大経過時間 | 120秒 | 古い位置で経路を上書きしない |
| 許容する水平精度 | 500 m以下 | 粗すぎる位置を推薦に使わない |
| ホーム結果件数 | 2便 | 次の判断に必要な情報へ絞る |
| Widget取得候補 | 6便 | Timeline途中で次便を繰り上げられる余裕を持つ |
| Widget Timeline | 最大120分先、1分刻み | System refresh前にも残り時間を進める |
| 通知候補 | 5・10・15分前 | 選択肢を限定し登録ミスを減らす |
| 天気更新 | 成功から15分 | 背景用途に対して通信頻度を抑える |
| 天気更新チェック | 1分 | 長時間のForegroundでも更新時期を逃さない |
| 天気通信timeout | 8秒 | 付加機能の通信で画面を長く待たせない |
| 天気再試行 | 1、2、4、8、15分 | 障害時の連続アクセスを抑える |
| 天気キャッシュ未来許容 | 5分 | 小さな時計ずれは許容し、異常な未来値は拒否 |
| 時刻セル最小サイズ | 44 pt | Appleの操作領域基準とDynamic Typeに対応 |
| 本文最大幅 | 520 pt | 大型iPhoneでの視線移動を抑える |
| ピクセル単位 | 4 pt | 背景全体のドット密度を統一 |
| 日の出・日の入りの計算地点 | 北緯35.648度、東経140.042度 | 背景が描く海浜幕張駅付近の昼の長さと南中時刻に合わせる |
| 街灯の消灯 | 日の出の30分前 | 夜明け前の暗い時間は点け、明るくなる時間帯には点けない |
| 配色遷移 | 0.9秒 | 時刻境界での色の急変を和らげる |

### 天気データの解釈

天気取得先はOpen-Meteoの海浜幕張駅付近固定座標、緯度35.6485608・経度140.0416924です。端末位置はリクエストに含めません。

| 入力 | 判定 | 背景への反映 |
| --- | --- | --- |
| WMO 51、53、55、56、57 | 霧雨 | 雨として雨量3段階を適用 |
| WMO 61、63、65、66、67 | 雨 | 雨として雨量3段階を適用 |
| WMO 80、81、82 | にわか雨 | 雨として雨量3段階を適用 |
| WMO 95、96、99 | 雷雨 | 強い雨と稲光 |
| WMO 71、73、75、77、85、86 | 雪 | 雪片と積雪表現 |
| WMO 45、48 | 霧 | 帯状の霧 |
| 降水量 1 mm/h未満 | 弱い | 少ない降水粒子 |
| 降水量 1以上4 mm/h未満 | 普通 | 中程度の降水粒子 |
| 降水量 4 mm/h以上 | 強い | 多い降水粒子と強い路面反射 |
| 雲量 | 0〜100%相当 | 雲の追加量と空の色味 |
| 風速 | 取得値 | 雲の移動、降水角度、白波。15以上を強風として扱う |

通信失敗時は最後に成功した`SkyWeather`を保持します。キャッシュはversion 1のEnvelopeで保存し、未対応version、decode不能、5分を超える未来timestampは採用しません。Foregroundでは1分Timerが更新要否だけを確認し、Background／InactiveではTimerを停止、Active復帰時に即時確認します。

## 状態・保存・外部境界のリファレンス

### アプリ全体の状態遷移

`AppCoordinator`はSheetとAlertの表示をBooleanの組み合わせではなく、相互排他的な`AppState`として管理します。

| 状態 | 入る主なイベント | 終了イベント・遷移先 |
| --- | --- | --- |
| `dashboard` | 起動済み、各画面の終了 | チュートリアル、設定、通知管理、便選択へ遷移可能 |
| `tutorial` | 初回起動またはヘルプ | 完了で既読保存して`dashboard`、dismissで`dashboard` |
| `settings` | 設定ボタン | dismissで`dashboard` |
| `notifications` | 通知管理ボタン | dismissで`dashboard` |
| `notificationOptions` | 便・時刻セルを選択 | 登録結果、Live Activityエラー、dismissへ遷移 |
| `notificationResult` | 通知登録成功 | 確認後`dashboard`へ戻り一時メッセージを消去 |
| `liveActivityError` | Activity開始失敗 | 確認後`dashboard`へ戻り一時エラーを消去 |

`launch`は1インスタンスにつき一度だけ処理します。`dashboard`以外にいる間の設定・通知・便選択イベントはGuardで拒否し、Sheetの多重表示を防ぎます。

### ホーム検索状態

| `HomeState` | 意味 | UIの扱い |
| --- | --- | --- |
| `idle` | 初期状態またはReset直後 | 初期案内 |
| `searching` | 条件を受けて検索中 | 計算中表示 |
| `ready` | 1件以上の結果あり | 次便カードと後続便 |
| `empty` | 条件内に結果なし | 空状態の説明 |
| `serviceUnavailable(message)` | 運休日などサービス上の理由 | 運休Noticeを出し、参照可能な平日時刻は維持 |
| `failed(message)` | 想定外の検索失敗 | エラー案内。アプリ全体は継続 |

### Sceneライフサイクルと定期処理

| タイミング | 時計・検索 | 位置情報 | 天気 | 通知・設定 |
| --- | --- | --- | --- | --- |
| 初回表示 | 検索と分単位時計を開始 | 経路候補を確認 | キャッシュ復元後、必要なら取得 | 保存済み通知を同期 |
| `active`へ復帰 | 過去の検索時刻を補正し再検索、時計再開 | 再評価。ただし手動経路を優先 | Timer再開、必要なら即時取得 | Live Activity可否を再確認 |
| `inactive`／`background` | 定期時計を停止 | 新規自動判断を進めない | 1分確認Timerを停止 | 保存済み状態は維持 |
| Widget Deep Link | 指定経路へ切り替えてホームタブへ移動 | 手動経路として保持 | 変更なし | 変更なし |

### 永続化キー一覧

キー名は保存形式の互換性に影響するため、変更時にはMigrationまたは意図的なResetが必要です。

| キー | 保存先 | 内容・型 | 初期値／扱い |
| --- | --- | --- | --- |
| `hasSeenTutorial` | `UserDefaults.standard` | Bool | false。完了時のみtrue |
| `home.serviceDay` | Standard | String | 今日／他の平日の選択 |
| `home.searchType` | Standard | String | 出発／到着検索 |
| `home.searchTime` | Standard | Date | 前回の検索時刻。復帰時に過去なら補正 |
| `preferredPartnerStop` | StandardおよびApp Group | 停留所raw value | 未保存・自宅・不正値は海浜幕張駅へFallback |
| `manualRoute` | App Group | 経路raw value | 未選択時はキー削除。Widgetも同じ経路を優先 |
| `scheduledBusNotifications` | Standard | version付きJSON Data | 旧形式をMigration。破損時は上書きせず記録 |
| `weatherCache.v1` | Standard | version、天気、更新日時のJSON Data | version 1。異常な未来日時は拒否 |
| `appearancePreference` | Standard | String | `automatic` |
| `skyCardOpacity` | Standard | Double | 0.5。読み書き時に0〜1へClamp |
| `prefersLiveActivity` | Standard | Bool | 対応端末では明示保存がなければtrue |
| `selectedMainTab` | SceneStorage | `home`／`timetable` | Scene単位で選択タブを復元 |
| `UITestNow` | DebugのProcess Arguments／Defaults | UNIX秒 | テスト中の現在時刻を固定 |
| `forceWeather` | DebugのProcess Arguments／Defaults | Weather Stub名 | 晴れ・3段階の雨を固定 |

`-UITestResetState`はホーム検索、相手側停留所、通知、天気、外観、カード不透明度、Live Activity設定を消去します。チュートリアル状態は各UIテストが`-hasSeenTutorial YES`などで明示し、テストの目的に応じて制御します。

### 通知とLive Activityの失敗分類

| 分類 | 主な原因 | 利用者への対応 |
| --- | --- | --- |
| 権限未確認 | 通知をまだ要求していない | 登録操作時にOS権限を要求 |
| 権限拒否 | 通知がDenied | iOS通知設定への導線を表示 |
| 出発日時なし | 運行日探索で日時を確定できない | 登録せず理由を表示 |
| 通知時刻が過去 | 選んだ5・10・15分前が現在以前 | より近い便・別の間隔を選ぶよう案内 |
| OS登録失敗 | `UNUserNotificationCenter`の追加失敗 | 保存せずエラー表示とカテゴリログ |
| Live Activity非対応・不許可 | OS／端末または設定で無効 | 通常通知だけ利用可能。設定導線を表示 |
| 別便のActivity実行中 | 1件の表示対象と競合 | 実行中便を示し、終了後の開始を促す |
| 対象便が出発済み | 開始時点で時刻を過ぎた | Activityを開始せず理由を表示 |

通知Identifierは`bus_notification_<busID>`です。同じ便を再設定すると同じIdentifierを使って置換し、別便とは衝突しません。通知の表示日時は端末Localeに従いますが、運行日の計算は日本時間のままです。

### 外部サービス・OS機能との境界

| 境界 | 送るもの | 受け取るもの | 失敗時 |
| --- | --- | --- | --- |
| Cloudflare Workers / D1（時刻表） | 公開経路 ID、ETag、取得済み版番号 | 公開ダイヤ・差分・版番号・更新日時 | 端末の検証済み時刻表を維持 |
| Cloudflare Workers / D1（問い合わせ） | 問い合わせ種別、入力本文、選択便の時刻情報（該当時）、アプリバージョン、言語設定 | 受付番号と受信状態 | 入力内容を保持し再試行・コピーを案内 |
| Open-Meteo | 固定座標と必要な現在天気field | WMOコード、降水、雲量、風速 | キャッシュまたは晴れ。時刻表は継続 |
| Core Location | OSへ一時的な現在地を要求 | 端末内の緯度・経度・精度・timestamp | 時間帯と保存済み相手停留所で判断 |
| User Notifications | 通知本文、発火日時、Identifier | 権限とPending Request | エラー分類して未登録のまま維持 |
| ActivityKit | 便の固定属性と分単位のContent State | Activity状態 | 通常通知・アプリ内表示は継続 |
| WidgetKit | App Group設定、共有ダイヤ、Timeline | Widget表示とDeep Link | アプリ本体は独立して動作 |
| MetricKit | 外部送信なし | 端末からの診断Payload | 件数のみOSLogへ記録 |

Deep Linkは`bustimeapp://route/<origin>-<destination>`形式です。停留所識別子は`mansion`、`station`、`yokado`で、例は`bustimeapp://route/mansion-station`です。schemeまたはhostが一致しないURL、存在しない経路の組み合わせは無視します。

### Target・Capability・配布設定

| 項目 | アプリ本体 | Widget Extension |
| --- | --- | --- |
| Bundle ID | `com.hara.BusTimeApp` | `com.hara.BusTimeApp.BusTimeWidgetExtension` |
| Deployment Target | iOS 27.0 | iOS 27.0 |
| Device Family | iPhoneのみ | 親アプリに同梱 |
| Orientation | Portraitのみ | Widgetの各Familyに従う |
| App Group | `group.com.hara.BusTimeApp` | 同左 |
| Live Activities | 対応 | Live Activity UIを提供 |
| Location | 使用理由文を宣言 | `NSWidgetWantsLocation = true`、許可済み時だけ取得 |
| Privacy Manifest | Trackingなし、Collected Dataなし、UserDefaults理由CA92.1 | 同左 |
| Version／Build | 1.0／1 | 1.0／1 |

アプリをiPhone専用にするのは`TARGETED_DEVICE_FAMILY = 1`で行っています。iPadの向き設定を削るだけではiPad Multitasking要件を回避できないため、Target Family自体をiPhoneへ限定しています。

## 実装ファイル索引

### アプリ本体

| ファイル | 責務 |
| --- | --- |
| `BusTimeAppApp.swift` | Entry Point、UIテスト用状態Reset、MetricKit開始 |
| `ContentView.swift` | Root Navigation、タブ、Scene lifecycle、Sheet／Alert、Deep Link、各ViewModelのComposition Root |
| `AppCoordinator.swift` | アプリ横断の有限状態機械と一時選択データ |
| `BusTimetableViewModel.swift` | ホーム検索、経路推薦、位置情報、保存、現在時刻、Live Activity制御 |
| `DataModels.swift` | `Bus`、停留所時刻など便データの基本モデル |
| `BusActivityAttributes.swift` | AppとExtensionで共有するActivity属性、分単位Formatter |

### Feature

| ファイル | 責務 |
| --- | --- |
| `Features/Home/HomeStateMachine.swift` | ホーム検索の状態とReducer |
| `Features/Home/HomeViewModel.swift` | 旧名とのSource Compatibility用typealias |
| `Features/Home/HomeViews.swift` | Header、次便Hero、後続便、Noticeなどの部品 |
| `Features/Home/SearchPanel.swift` | 経路、運行日、検索種別、時刻の入力UI |
| `Features/Timetable/TimetableTabView.swift` | 時間別Grid、凡例、時刻セル、通知導線 |
| `Features/Notifications/NotificationModels.swift` | 権限、登録エラー、保存Metadata、通知日時計算 |
| `Features/Notifications/NotificationViewModel.swift` | 権限確認、OS登録、一覧同期、Migration、削除 |
| `Features/Notifications/NotificationOptionsView.swift` | 便ごとの通知間隔とLive Activity操作 |
| `Features/Notifications/NotificationManagementView.swift` | 権限・通知・Activityの一覧管理 |
| `Features/Inquiry/InquiryService.swift` | 選択便の報告文脈、匿名問い合わせペイロード、Cloudflare API 送信、Debug Stub |
| `Features/Inquiry/InquiryView.swift` | 便エラー報告と設定からの問い合わせを共通で扱うアプリ内フォーム UI |
| `Features/Settings/SettingsViewModel.swift` | 外観、不透明度、Live Activity設定の保存と可用性 |
| `Features/Settings/SettingsView.swift` | 設定画面と時間帯Preview |
| `Features/Tutorial/TutorialViewModel.swift` | 3ページの内容と完了状態 |
| `Features/Tutorial/TutorialView.swift` | 初回／再表示Tutorial UI |
| `Features/Weather/WeatherModels.swift` | 天気状態、雨量段階、WMO解釈、Service Error |
| `Features/Weather/WeatherService.swift` | Open-Meteo通信、Response decode、Debug Stub |
| `Features/Weather/WeatherViewModel.swift` | 15分更新、1分監視、Cache、Backoff、lifecycle |
| `Features/Shortcuts/NextBusIntent.swift` | 次便回答のApp Intent、Siri回答、Shortcut Phraseの登録 |
| `Features/Shortcuts/OpenRouteIntent.swift` | 指定経路のホームを開くApp Intent |
| `Features/Shortcuts/StartBusAlertIntent.swift` | 次の便の通知・Live Activityを開始するApp Intentと、対象便の選択 |
| `Features/Shortcuts/ShortcutOptions.swift` | ショートカットで選べる経路・通知タイミング（`AppEnum`）と経路の自動判断 |
| `Features/Shortcuts/ShortcutRequestCenter.swift` | ショートカットから画面への依頼の受け渡し、結果の返却、タイムアウト |

### Shared・Design System・Localization

| ファイル | 責務 |
| --- | --- |
| `Shared/BusSchedule.swift` | 停留所、5経路、115経路別エントリ、次便と経路推薦 |
| `Shared/ServiceCalendar.swift` | 日本時間、運行日境界、土日祝、祝日有効期限 |
| `Shared/AppDate.swift` | Production／UIテストで差し替え可能な「現在」 |
| `Shared/SharedAppData.swift` | App Group、共有設定、Widget reload、Deep Link encode／decode |
| `Shared/AppDiagnostics.swift` | MetricKit Subscriber lifecycle |
| `Shared/AppLogger.swift` | location、notifications、persistence、performance、timetable、weather、inquiryのLogger |
| `Shared/AppTestSupport.swift` | Debug UIテストの保存状態Reset |
| `DesignSystem/SkyPalette.swift` | 時刻・季節のPalette、日の出・日の入りの計算、季節の混ざり具合、補間、Contrast計算、Environment値 |
| `DesignSystem/SkyBackground.swift` | Canvasによる静的／動的ピクセル背景、天候表現、季節の雲とモチーフ |
| `DesignSystem/SkyComponents.swift` | Card、Button、Chip、Press Style、Layout Metrics |
| `DesignSystem/DynamicTypeSupport.swift` | Scaled font、Bold Text、文字サイズに応じたLayout helper |
| `DesignSystem/SkyHaptics.swift` | タップ・成功・失敗のHaptic境界 |
| `Localization/L10n.swift` | 生成された型付きLocalization API。直接編集しない |
| `Localization/Localizable.xcstrings` | 272件の画面・通知・Widget・Siri文言を持つ生成済みString Catalog |
| `Localization/InfoPlist.xcstrings` | 位置情報の使用理由を日本語・英語・簡体字中国語で表示するString Catalog |

### Widget、テスト、設定、生成ツール

| ファイル | 責務 |
| --- | --- |
| `BusTimeWidgetExtension/BusTimeWidgetBundle.swift` | Widget Extension Entry Point |
| `BusTimeWidgetExtension/NextBusWidget.swift` | Provider、Location、Timeline、Widget Family定義 |
| `BusTimeWidgetExtension/NextBusWidgetView.swift` | Small／Medium／Accessory Rectangular UI |
| `BusTimeWidgetExtension/BusTimeWidgetLiveActivity.swift` | Lock ScreenとDynamic Islandの各Region |
| `BusTimeAppTests/BusTimeAppTests.swift` | Swift Testingによるドメイン・状態・表示計算のテスト |
| `BusTimeAppUITests/BusTimeAppUITests.swift` | XCTest UI操作、Dynamic Type、言語、RTL、Accessibility Audit |
| `BusTimeAppUITests/BusTimeAppUITestsLaunchTests.swift` | 起動確認とScreenshot Attachment |
| `Scripts/localization_strings.py` | 272件の翻訳対訳を持つ唯一の原本 |
| `Scripts/generate_l10n.py` | String Catalogと`L10n.swift`の生成・差分検査 |
| `.github/workflows/ci.yml` | Xcode Matrix、Test、Widget、Lint、Artifact、Summary |
| `BusTimeApp-Info.plist` | URL Scheme定義 |
| `BusTimeApp/BusTimeApp.entitlements` | アプリ本体のApp Group |
| `BusTimeWidgetExtension/Info.plist` | Extension種別、表示名、Widget位置情報利用 |
| `BusTimeWidgetExtension/BusTimeWidgetExtension.entitlements` | ExtensionのApp Group |
| 各`PrivacyInfo.xcprivacy` | Tracking、収集Data、Required Reason API宣言 |
| `project.pbxproj` | Target、Deployment、Bundle ID、Build Settings、File Membership |
| 2つの共有Scheme | AppのBuild／Test／ArchiveとWidget Extension Buildの再現条件 |
| `Assets.xcassets` | App Icon、Accent Color、Asset Catalog Metadata |

画像・色などのAsset Catalogは`BusTimeApp/Assets.xcassets`にあります。App Iconの原本は`AppIcon.appiconset/bus-timetable-1024.png`です。ソースを追加しただけではTarget Membershipに入らない場合があるため、新規ファイルはアプリ本体またはWidgetのどちらへ組み込むかを`project.pbxproj`でも確認します。

## エンジニア面接で説明したい技術設計

このプロジェクトで技術的に重視したのは、機能数を増やすことよりも、「時刻・場所・運行日が変わっても、利用者へ誤解を与える状態を出さないこと」です。以下は、面接で実装を見せながら説明できるよう、課題、設計判断、実装、トレードオフ、検証を分けて整理したものです。

| テーマ | 解決したかった問題 | 主な設計判断 |
| --- | --- | --- |
| 運行日時 | 深夜便を暦日で扱うと運行日がずれる | 午前4時を境界とする運行日モデルを独立させる |
| 経路推薦 | 非同期の位置情報が手動選択を上書きする | 手動・現在地・時間帯の優先順位を状態として保持する |
| データ共有 | アプリとウィジェットで次便が食い違う | 時刻表と検索をUIから分離し、同じドメイン層を共有する |
| ライフサイクル | 長時間起動や復帰後に情報が古くなる | 定期処理を用途別に管理し、非アクティブ時は停止する |
| ネットワーク | 天気API障害が主機能まで止める | キャッシュ、指数バックオフ、縮退表示を組み合わせる |
| WidgetKit | システム任せの更新では残り時間が古くなる | 将来のTimelineを分単位で先に生成する |
| 描画 | 動く背景と読みやすさ・性能を両立したい | Canvasを静的層と動的層に分け、色ごとにPathをまとめる |
| アクセシビリティ | 背景が時間で変わるため目視確認だけでは漏れる | コントラストを計算し、24時間×四季を自動テストする |
| 多言語 | 画面・通知・Widgetで文言管理が分散する | 対訳表からString Catalogと型付きAPIを生成する |
| 品質保証 | 時刻依存UIはテスト実行時刻で結果が変わる | 時計、通信、保存状態、アニメーションを注入・固定する |

### 1. 暦日ではなく「運行日」をドメインとして扱う

主なコード: [`BusTimetableViewModel.swift`](BusTimeApp/BusTimetableViewModel.swift)、[`NotificationModels.swift`](BusTimeApp/Features/Notifications/NotificationModels.swift)、[`ServiceCalendar.swift`](BusTimeApp/Shared/ServiceCalendar.swift)

#### 課題

終便が0時を越える交通アプリでは、`Calendar`上の日付と運行上の一日が一致しません。例えば土曜日0:13の便は、暦上は土曜日でも、ダイヤ上は金曜日の最終便です。単純に「今日の日付＋0:13」で扱うと、休日判定、次便検索、通知、Live Activityのすべてで別の日を指す可能性があります。

#### 設計と実装

- 運行日の境界を`BusNotificationTimeCalculator.serviceDayBoundaryHour = 4`へ集約しています。
- 日付を持たない時刻表検索では、0:00〜3:59を24:00〜27:59相当へずらす`shiftTime(_:)`を使います。これにより、文字列の`0:13`を`23:47`より後へ自然に並べられます。
- 実際の通知日時では、検索用の整数ではなく日本時間の`Calendar`から運行日開始日を作り、深夜便だけ翌暦日に載せます。
- 「現在の運行日に属する出発日時」と「次に実際に走る出発日時」を別APIにしています。前者は出発済み判定、後者は次の運行日への繰り越しに使います。
- 休日判定は`Asia/Tokyo`固定です。端末が海外にあっても、日本の土日祝と便の所属日が変わりません。
- 次の運行日は最大14日探索し、週末、祝日、振替休日をまとめて飛ばします。

この分離が重要なのは、出発済みの便を安易に翌日の便として扱わないためです。ホームのカウントダウンでは「その運行日の便」を使い、当日の全便が終わって次の運行日を案内するときだけ「次に実際に走る日時」へ切り替えています。

#### トレードオフ

時刻表は現地掲示と比較しやすい`HH:mm`文字列で保持しています。そのためデータ入力は読みやすい一方、実行時に時・分への変換が必要です。路線数が大きくなる場合は、初期化時に検証する`ServiceTime`のような値型へ移し、不正な時刻を起動前に検出する設計が次の候補です。

#### 検証

`notificationTimeUsesServiceDayBoundary`、`currentServiceDayKeepsAfterMidnightBusOnTheCorrectDate`、`earlyMorningOfAServiceDayKeepsTheLateNightBuses`、`nextDepartureSkipsTheWeekend`、`nextDepartureSkipsAPublicHoliday`で、境界の前後と休日またぎを個別に固定しています。

### 2. 自動推薦より利用者の意思を優先する

主なコード: [`BusTimetableViewModel.swift`](BusTimeApp/BusTimetableViewModel.swift)、[`BusSchedule.swift`](BusTimeApp/Shared/BusSchedule.swift)

#### 課題

位置情報は画面表示後に非同期で届きます。利用者が先に経路を選んだ直後、遅れて届いた位置情報で選択が戻ると、UIは正しく動いていても操作に対する信頼を失います。また、前回選んだ経路をそのまま復元すると、朝の往路を夕方にも出してしまいます。

#### 設計と実装

- 経路決定を手動選択、現在地、時間帯の3種類として`RouteDecision`に持たせ、画面にも理由を表示します。
- 手動選択後は`hasManualRouteSelection`でロックし、Core LocationのDelegateから更新が届いても経路を変えません。
- 「現在地に合わせる」を押したときだけ手動状態を解除し、明示的に自動選択へ戻します。
- 位置情報は120秒以内、水平精度500 m以内、停留所から1.5 km以内という3段階の条件を通った場合だけ採用します。
- 現在地が使えない場合、正午までは自宅から出る向き、正午以降は自宅へ戻る向きを選びます。
- 保存するのは経路全体ではなく、駅かヨーカドー前かという相手側の停留所です。方向は現在時刻、行き先の好みは過去の選択から決めます。
- 希望経路の便が終わっていれば、同じ向きで次の出発が最も早い経路、それもなければ全経路で最も早い経路へフォールバックします。
- 運休日や全便終了後は「本日の残り便」で候補を絞りません。リアルタイム推薦の都合で、平日ダイヤを調べる操作まで失わせないためです。

#### トレードオフ

推薦は3停留所に最適化した決定的なルールです。機械学習や経路探索を導入していないため説明可能でテストしやすい一方、路線網が増えた場合は、優先条件を値として評価する`RouteRecommendationPolicy`へ分離する余地があります。

#### 検証

`aManuallyChosenRouteIsNotOverwrittenByLocation`、`askingForTheCurrentLocationClearsTheManualChoice`、`theChosenDestinationIsRememberedButTheDirectionFollowsTheClock`、`currentLocationSelectsTheNextAvailableRouteAfterYokadoServiceEnds`で、非同期更新と利用者操作の競合を確認しています。

### 3. 検索結果とリアルタイム機能を別の概念にする

主なコード: [`BusTimetableViewModel.swift`](BusTimeApp/BusTimetableViewModel.swift)、[`ContentView.swift`](BusTimeApp/ContentView.swift)

#### 課題

運休日でも利用者は次の平日の時刻表を調べたい一方、その便に「あと10分」や通知ボタンを出すと、今日走る便だと誤認させます。「検索できるか」と「今乗るための機能を使えるか」は同じ条件ではありません。

#### 設計と実装

- 検索自体は運休日にも継続し、平日ダイヤを返します。
- `isRealtimeContext = isViewingToday && selectedDayHasService`を、カウントダウン、通知、Live Activityを有効にする共通条件にしています。
- 「他の平日」は実在する次の運行日を代表日として選ぶため、土日祝を飛ばした日付表示ができます。
- 出発検索は指定時刻以降の2便、到着検索は指定時刻までに到着する便を近い順に2便返します。到着検索では2便目が「次」ではなく「1本前」になるため、見出しも切り替えます。
- 当日の候補がなくなった場合だけ、出発検索を次の運行日の先頭へ折り返します。日中の検索結果を不用意に翌日へ混ぜません。
- 検索条件の変更はSwiftUIの`onChange`から即時反映します。端末に保存した小規模なダイヤを対象に、条件が変わるたびにローカルで再検索します。
- 初期化時に設定復元と初回検索まで済ませ、空の画面を一度描いてから結果を差し込むレイアウトシフトを避けています。

#### トレードオフ

現在の検索は路線ごとに線形走査とソートを行います。現状の便数では読みやすさを優先できますが、大規模ダイヤなら運行日別に前処理した配列と二分探索へ置き換えるのが適切です。

#### 検証

`arrivalSearchListsTheEarlierServiceSecond`、`daytimeSearchDoesNotWrapToTheNextServiceDay`、`lateNightShowsTheMorningServiceInsteadOfNothing`、`lookingAtAnotherWeekdayHidesRealtimeInformation`、`weekendKeepsTheNoticeAndStillShowsWeekdayTimes`で、検索とリアルタイム表示の境界を守っています。

### 4. 時刻表をUIから分離し、すべての入口で共有する

主なコード: [`DataModels.swift`](BusTimeApp/DataModels.swift)、[`BusSchedule.swift`](BusTimeApp/Shared/BusSchedule.swift)、[`SharedAppData.swift`](BusTimeApp/Shared/SharedAppData.swift)、[`NextBusIntent.swift`](BusTimeApp/Features/Shortcuts/NextBusIntent.swift)

#### 課題

アプリ、ウィジェット、Siriが別々に次便を計算すると、同じ時刻に異なる便を案内する可能性があります。Widget Extensionは別プロセスなので、アプリのViewModelを直接共有することもできません。

#### 設計と実装

- `BusStop`、`BusRoute`、`Bus`、`BusStopTime`をUIに依存しないモデルとして定義しています。
- `Bus`は始点・終点だけでなく任意個の停留所を持ち、買い物便の経由地を特別な分岐なしで扱います。
- アプリのダイヤは `TimetableRepository` が取得・検証し、`TimetableSnapshot` として App Group に保存します。Widget Extension と App Intent も保存済みダイヤを使用します。`BusSchedule` は共有する停留所、経路推薦、次便検索と Debug のテスト用ダイヤを扱います。
- 便IDは停留所名と各時刻の組み合わせから決定的に作ります。通知ID、画面差分、Live Activity追跡で同じ便を指せます。
- App Group で相手側停留所、手動経路、取得済み時刻表を共有します。画面固有の状態はアプリ側で管理します。
- ウィジェットのDeep Linkは日本語の経路名ではなく、`mansion-station`のような安定IDを渡し、アプリ側で`BusRoute`へ復元します。

#### トレードオフ

初回の時刻表取得には通信が必要です。取得後は端末の保存データで検索・表示でき、ダイヤ更新は API から受け取れます。臨時ダイヤや運休も登録できますが、実際の遅延情報との連携はありません。反映時期は端末の6時間の確認間隔とエッジの10分間キャッシュに依存します。

#### 検証

`routeIsResolvedFromOriginAndDestination`、`widgetLinkCarriesTheRouteBothWays`、`widgetLinkIgnoresOtherURLs`、`openingFromTheWidgetSwitchesTheRoute`、`shortcutAnswerNamesTheRouteAndTheNextDeparture`で、プロセスをまたぐ境界を検証しています。

### 5. 画面状態とライフサイクルを明示的に管理する

主なコード: [`AppCoordinator.swift`](BusTimeApp/AppCoordinator.swift)、[`HomeStateMachine.swift`](BusTimeApp/Features/Home/HomeStateMachine.swift)、[`ContentView.swift`](BusTimeApp/ContentView.swift)

#### 課題

複数のSheetやAlertを個別のBoolで管理すると、同時に複数が真になる不正状態が作れます。また、タイマーを起動したままバックグラウンドへ移ると、表示されない画面のために処理を続け、復帰時に古い基準時刻が残ります。

#### 設計と実装

- `AppCoordinator`はダッシュボード、チュートリアル、設定、通知管理、通知結果、Live Activityエラーを排他的な`AppState`として持ちます。
- Viewは状態を直接書き換えず、`AppEvent`を`send(_:)`へ渡します。初回チュートリアルも「閉じた」ではなく「完了した」イベントでだけ既読にします。
- ホームの検索状態は`HomeStateMachine`でidle、searching、ready、empty、serviceUnavailable、failedへ遷移させます。
- `scenePhase`がactiveのとき、時刻、経路可用性、位置情報、Live Activity可用性、天気を再評価します。
- 非アクティブ時には`SkyClock`、ホームの30秒タイマー、天気の1分確認タイマーを停止します。復帰時は同じTimerを重複生成しないよう、各`startTimer()`で既存購読を確認します。
- 検索時刻が過去なら現在へ進めますが、未来なら利用者の意図として保持します。
- 選択タブは`SceneStorage`、検索条件は`UserDefaults`に分け、シーン単位とアプリ全体の永続性を使い分けています。

#### トレードオフ

状態機械により遷移は明確になりますが、画面数がさらに増えると単一Coordinatorのswitchも大きくなります。その段階では機能単位の子Coordinatorへ分割する設計が適しています。

#### 検証

`homeStateMachineTransitions`、`appCoordinatorTransitions`、`tutorialIsOnlyMarkedSeenAfterCompletion`、`appActivationRefreshesPastSearchTimeAndResults`、`homeSearchPreferencesRestoreAcrossLaunches`で状態と復帰動作を確認しています。

### 6. 天気APIを「失敗してもよい付加機能」として隔離する

主なコード: [`WeatherViewModel.swift`](BusTimeApp/Features/Weather/WeatherViewModel.swift)、[`WeatherService.swift`](BusTimeApp/Features/Weather/WeatherService.swift)、[`WeatherModels.swift`](BusTimeApp/Features/Weather/WeatherModels.swift)

#### 課題

天気は背景を豊かにしますが、バス時刻の表示より優先度は低い機能です。通信失敗で画面全体をエラーにしたり、再試行を繰り返して電力と通信量を消費したりすべきではありません。

#### 設計と実装

- 取得処理を`WeatherFetching`プロトコルにし、本番の`OpenMeteoWeatherService`とDebug／テスト用サービスを差し替えます。
- URLは`URLComponents`で組み立て、8秒のtimeout、HTTPステータス、JSON decodeを別々に検査します。
- 海浜幕張駅の固定座標を使い、端末の位置情報と天気通信を分離しています。
- 1分ごとに更新要否を確認し、成功後15分以内は通信しません。
- 失敗時は1、2、4、8、15分へ待ち時間を増やし、API障害中の連続アクセスを避けます。
- `isRefreshing`で同時リクエストを抑止し、UI公開状態は`@MainActor`上で直列に更新します。
- 成功値をversion付きで保存し、再起動直後から前回の空模様を表示します。
- API失敗時は最後の成功値を維持します。キャッシュ時刻が現在より5分を超えて未来なら、時計変更や破損とみなして採用しません。
- 設定画面には成功時刻と、現在はキャッシュを表示しているかを出し、縮退動作を隠しません。
- `-forceWeather`起動引数で通信せずに雨量を固定でき、デザイン確認を再現可能にしています。

#### トレードオフ

地域を固定したことで、個人の現在地に合う天気よりも、対象路線の景色とプライバシーを優先しています。対象地域が増える場合は、路線ごとの固定座標をドメインデータへ持たせる方法が自然です。

#### 検証

`weatherRefreshesOnlyAfterTheInterval`、`weatherKeepsLastValueWhenFetchFails`、`weatherRestoresTheLastSuccessfulValueFromCache`、`weatherRejectsCacheWithAFutureTimestamp`、`weatherFailureUsesExponentialBackoff`で、成功より失敗経路を細かく検証しています。

### 7. WidgetKitの更新タイミングを信用しすぎない

主なコード: [`NextBusWidget.swift`](BusTimeWidgetExtension/NextBusWidget.swift)、[`NextBusWidgetView.swift`](BusTimeWidgetExtension/NextBusWidgetView.swift)、[`BusTimeWidgetLiveActivity.swift`](BusTimeWidgetExtension/BusTimeWidgetLiveActivity.swift)

#### 課題

WidgetKitのTimeline再要求時刻はシステムが最終決定します。現在時刻のEntryを1件だけ返すと、再読み込みが遅れたときに残り時間と「次の便」が古いままになります。

#### 設計と実装

- Timeline作成時に次の6便を取得し、最大120分先まで1分ごとのEntryを先に生成します。
- 各分で出発済みの便を除外し、先頭2件を改めてEntryへ入れます。カウントダウンだけでなく、出発した瞬間の次便繰り上げも事前に表現できます。
- 作成済みEntryの末尾をreload policyに指定し、保持している将来情報を使い切った地点で再要求します。
- ウィジェットは位置情報許可を自ら要求せず、`isAuthorizedForWidgetUpdates`が真の場合だけ1回取得します。キャッシュ済み位置があれば即座に使います。
- 手動経路、現在地、時間帯というアプリと同じ推薦規則を使います。
- Small、Medium、Accessory Rectangularを別レイアウトにし、Smallの主時刻は`ScaledMetric`へ追従させます。
- タップ時は表示中の経路をDeep Linkでアプリへ渡すため、Widgetとアプリの文脈が途切れません。

Live Activity側では、ロック画面とDynamic Islandに同じ`BusActivityAttributes`を使います。Live Activityは描いた内容を保存して表示するため、`TimelineView`では残り時間が進みません。`Text(.currentDate, format: .timer(...))`に1分単位の精度を指定し、システムに秒を含まない残り時間を数え進めさせます。iOS 18より前のための`Text(timerInterval:)`の分岐はコードに残っていますが、iOS 27.0以上では使われません。出発時刻は`staleDate`として毎回渡し、アプリが停止したまま出発しても期限切れをきっかけに「出発済み」へ描き直されます。アプリからのActivity更新は残り分が変わったときだけ送り、秒単位の無意味な更新を避けています。

#### トレードオフ

120分は鮮度とEntry数の上限を両立するための有限な窓です。2時間を超えて再読み込みされない可能性は残るため、最後のEntryで再要求する設計と組み合わせています。

#### 検証

Deep Linkの往復、別URLの拒否、アプリ側の経路切り替え、Live Activityの秒を含まない残り時間、出発時刻を期限にした表示内容と出発済みへの切り替えを単体テストしています。CIではWidget Extensionをアプリ本体とは別にビルドします。

### 8. ピクセル背景をCanvasで生成しながら描画負荷を抑える

主なコード: [`SkyBackground.swift`](BusTimeApp/DesignSystem/SkyBackground.swift)、[`SkyPalette.swift`](BusTimeApp/DesignSystem/SkyPalette.swift)

#### 課題

時刻、季節、天気へ連続的に反応する背景を画像アセットだけで実現すると、組み合わせが増え続けます。一方、画面全体をピクセル単位で毎フレーム再計算すると、装飾のために描画負荷が増えます。

#### 設計と実装

- 4 ptを1セルとし、6段階へ量子化した空と海をSwiftUI `Canvas`で描きます。
- 走査量の多い空、太陽・月、遠景、地面を`staticLayer`へ分離し、定期アニメーションのtickごとには再計算しません。時刻や天気の状態が変わったときだけSwiftUIの再評価対象になります。
- 雲、海、波、反射、星、船、街路樹、街灯、バス停、雪、霧、季節のモチーフ（花びら、赤とんぼ、花火、霜）を`animatedLayer`へ置き、0.4秒間隔の`TimelineView`で更新します。
- 降水、流れ星は発生周期が異なるため独立したTimelineにし、不要な層まで同じ頻度で描き直しません。
- 空と水面は同じ色が続く横方向のセルを1矩形へまとめ、さらに色ごとに1本の`Path`へ集約します。セルごとの`fill`呼び出しを避けます。
- 星、遠景の灯り、道路の摩耗などはseed付き疑似乱数から決め、再描画しても位置が変わらないようにしています。
- 潮位を基準となる1つの岸線として計算し、海、砂浜、泡、反射が別々の位置へずれないようにしています。
- Paletteは背景だけでなく、カード、文字、状態色、地面、標識、街路樹まで一括生成します。別々の色体系が夕暮れで衝突することを避けています。
- 季節は年内の日付（`SeasonalDay`）から、日の出・日の入り（`MakuhariSun`）、季節の混ざり具合（`SeasonBlend`）、雲の形（`SeasonalCloudStyle`）、モチーフの出し方（`SeasonalMotifs`）として導きます。描画関数は季節を直接分岐せず、これらの値だけを見るため、季節の規則を単体テストで確かめられます。
- 「視差効果を減らす」では同じ描画関数へ固定tickを渡します。別の簡易背景へ差し替えず、世界観を保ったまま時間変化だけを止めます。

#### トレードオフ

Canvas生成によりアセット数を抑え、条件の組み合わせを表現できますが、`SkyBackground.swift`は責務が大きいファイルです。描画パス単位の構造体へ分割し、計測可能な境界を作ることが次の改善候補です。

#### 検証

時刻の正規化、太陽・月の画面内位置、日付から求めた日の出・日の入り、街灯時間、月相、季節どうしの色差、隣り合う日の色差、雲の形、季節のモチーフの出し方を単体テストしています。UIテストでは`-SkyBackgroundStill`を渡し、永続アニメーションがUI問い合わせの待機条件へ影響しないようにしています。

### 9. アクセシビリティを見た目ではなく不変条件として検証する

主なコード: [`SkyPalette.swift`](BusTimeApp/DesignSystem/SkyPalette.swift)、[`SkyComponents.swift`](BusTimeApp/DesignSystem/SkyComponents.swift)、[`DynamicTypeSupport.swift`](BusTimeApp/DesignSystem/DynamicTypeSupport.swift)、[`TimetableTabView.swift`](BusTimeApp/Features/Timetable/TimetableTabView.swift)

#### 課題

このアプリは背景色が時刻と季節で変わり、カードの透明度も利用者が調整できます。特定の昼画面だけを目視しても、夕暮れや冬の配色で文字が読める保証にはなりません。

#### 設計と実装

- RGBを相対輝度へ変換し、前景と背景のコントラスト比を計算できるようにしています。
- 24時間を15分刻み、四季すべてでPaletteを生成し、本文と補足文字は4.5:1以上、非テキストの警告・成功色は3:1以上を要求します。
- アクセント上の文字は白または黒をコントラスト計算で選びます。
- 夕暮れで文字色を連続補間すると、途中でカードと同じ灰色へ近づきます。そのため本文色とカード面は同じ境界で昼用・夜用を一括切り替えします。
- `ScaledMetric`で文字を拡大し、明示ウェイトのフォントにも「文字を太くする」を1段階のweight変換として反映します。
- 最小44 ptのタップ領域自体も`ScaledMetric`で拡大し、大きくなったアイコンや文字が固定枠からはみ出さないようにしています。
- アクセシビリティ文字サイズでは、`DynamicTypeStack`がHStackからVStackへ構造を切り替えます。
- 「透明度を下げる」ではカードの好み設定より可読性を優先して不透明化します。
- 「ボタンの形」「カラー以外で区別」「視差効果を減らす」を、それぞれ輪郭、形状、アニメーションへ反映します。
- VoiceOverへ意味のまとまりを1ラベルで渡し、装飾背景、区切り線、重複するアイコンを読み上げ対象から除外します。

#### トレードオフ

カード濃度を最小にした状態は、利用者が風景を優先する明示設定です。コントラストテストは標準濃度を基準にし、「透明度を下げる」では必ず不透明にすることで、好みと支援設定の優先順位を分けています。

#### 検証

計算ベースの配色テストに加え、最大文字サイズで主要操作と時刻セルが押せるテスト、主要ラベルの存在確認、Xcode Accessibility Audit、3言語、RTLレイアウトをUIテストしています。コントラストは時刻・季節を総当たりする単体テスト、クリッピングと操作性は実画面のUIテストという役割分担です。

### 10. 翻訳を生成パイプラインとして扱う

主なコード: [`localization_strings.py`](Scripts/localization_strings.py)、[`generate_l10n.py`](Scripts/generate_l10n.py)、[`Localizable.xcstrings`](BusTimeApp/Localization/Localizable.xcstrings)

#### 課題

画面、通知、ウィジェット、Siriへ同じ概念の文言が広がると、キーの打ち間違い、翻訳の欠落、生成物の直接編集が起きやすくなります。特に数値を含む文言は、英語の単数・複数を単純な`String(format:)`だけでは正しく扱えません。

#### 設計と実装

- `Scripts/localization_strings.py`を272件の文言の唯一の原本にしています。
- Pythonスクリプトが日本語・英語・簡体字中国語のString Catalogと、`L10n.Result.nextBus`のような型付きSwift APIを同時生成します。
- キーの重複を生成前に検出します。
- 引数の型からSwift関数を生成し、言語規則が必要な文言はString Catalogのplural variationと`localizedStringWithFormat`を使います。
- `--check`はファイルを書き換えず、原本から得られる内容と生成物を比較します。CIで差があれば失敗させます。
- アプリとWidget Extensionの両方へ同じCatalogと`L10n`を含め、別Bundleでも同じキーを解決できるようにしています。
- 停留所名は現地表示との一致、enumのraw valueは保存互換性という理由で翻訳対象から明示的に除外します。

#### トレードオフ

原本がPythonのタプルなので、翻訳管理サービスとの双方向同期はありません。チームや言語数が増えた場合は、String Catalogを原本とするか、翻訳サービス用のimport／export層を追加する判断が必要です。

#### 検証

生成物チェックに加え、UIテストを`ja_JP`、`en_US`、`zh_CN`で起動し、ホームと時刻表を実際に操作してスクリーンショットをArtifactへ残します。`ar_SA`では翻訳のフォールバックを含むRTL配置の操作性も確認します。

### 11. 永続化データを将来変更できる形にする

主なコード: [`NotificationViewModel.swift`](BusTimeApp/Features/Notifications/NotificationViewModel.swift)、[`WeatherViewModel.swift`](BusTimeApp/Features/Weather/WeatherViewModel.swift)、[`SettingsViewModel.swift`](BusTimeApp/Features/Settings/SettingsViewModel.swift)

#### 課題

ローカル通知の表示一覧は、OSへ登録したリクエストとは別に、アプリ側でも便・経路・通知時刻を保持する必要があります。構造体を配列のまま保存すると、後からフィールドを追加した際に形式を判別できません。

#### 設計と実装

- 通知一覧は`{ version, notifications }`というEnvelopeでJSON保存します。
- 旧版の配列形式を読めた場合はversion 1へ移行します。
- 期限切れ通知だけを除外し、通知日時順へ正規化してから保存します。
- decode不能なデータは空表示にしますが、その場で上書きしません。原因調査や将来の復旧可能性を残します。
- 天気キャッシュもversion 1を持ち、未対応versionと未来時刻を明示的に拒否します。
- カード濃度は保存前に0〜1へclampし、不正値がUIへ入らないようにします。
- App Groupが作れない環境では標準`UserDefaults`へフォールバックし、アプリ単体の起動を優先します。

#### トレードオフ

通知のOS側Pending Requestとアプリ側メタデータの完全な双方向照合までは行っていません。通知が外部要因で消えた場合まで厳密に同期するなら、起動時に`pendingNotificationRequests()`との突合が必要です。

#### 検証

`legacyNotificationStorageMigratesToVersionedEnvelope`、`corruptNotificationStorageIsNotOverwritten`、`cardOpacityDefaultsToStandardAndPersistsChanges`、天気キャッシュの復元・拒否テストで、正常系だけでなく移行と破損を確認しています。

### 12. テストしにくい「現在」を依存として外へ出す

主なコード: [`BusTimeAppTests.swift`](BusTimeAppTests/BusTimeAppTests.swift)、[`BusTimeAppUITests.swift`](BusTimeAppUITests/BusTimeAppUITests.swift)、[`ci.yml`](.github/workflows/ci.yml)

#### 課題

時刻表アプリの結果、空の色、休日判定、通知時刻は実行した瞬間に依存します。テスト内で`Date()`を直接使うと、深夜や日付変更で再現しない失敗が起きます。天気通信、保存済み設定、永続アニメーションもUIテストを不安定にします。

#### 設計と実装

- `HomeViewModel`、`WeatherViewModel`、`SkyClock`へ`nowProvider`を注入します。
- 暦は`Calendar`、保存先は分離した`UserDefaults` suite、天気は`WeatherFetching`として差し替えます。
- UIテストでは`-UITestNow`で時刻、`-forceWeather clear`で天気、`-SkyBackgroundStill`で背景、`-UITestResetState`で保存状態を固定します。
- 単体テストは80件あり、運行日、経路推薦、状態遷移、通知、天気、配色、月相、Widget Deep Link、多言語日付を対象にしています。
- UIテストは8件あり、主要導線、最大文字サイズ、アクセシビリティ監査、3言語、RTL、起動を対象にしています。
- CIはXcode 27.0と27.2の2環境でDebug／Releaseをビルドし、両方でテストとcoverageを記録します。
- Widget Extensionは別Schemeでビルドし、本体だけ通って拡張が壊れる状態を検出します。
- `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`をプロジェクトとCIの両方で指定し、ローカル設定差で警告が見逃されないようにしています。
- 静的解析、翻訳生成物、TODO／FIXME、警告件数、失敗ログ、xcresultを別々の証拠として残します。

#### トレードオフ

現在のCIはcoverageを記録しますが、最低coverage率によるGateは設けていません。重要なドメイン境界を振る舞いテストで守ることを先に選んでいます。規模が増えた場合は、対象モジュールを限定したcoverage下限を追加する余地があります。

#### 検証

単体テスト内では固定日時、独立した`UserDefaults`、成功・失敗を制御できるWeather Stubを実際に使っています。UIテストの共通起動処理では毎回同じ時刻・天気・保存状態・静止背景を渡し、その上で言語と文字サイズだけをシナリオごとに変えています。これにより、テスト用の差し替え口そのものが継続的に利用されます。

### 13. プライバシーと観測可能性の境界を決める

主なコード: [`PrivacyInfo.xcprivacy`](BusTimeApp/PrivacyInfo.xcprivacy)、[`AppLogger.swift`](BusTimeApp/Shared/AppLogger.swift)、[`AppDiagnostics.swift`](BusTimeApp/Shared/AppDiagnostics.swift)

#### 課題

障害解析のために情報を増やすほど、位置情報を使うアプリではプライバシー上の責任も増えます。また、Timer、Core Location、通信、ActivityKitから別々に状態更新が届くため、観測可能性だけでなく更新競合の抑止も必要です。

#### 設計と実装

- アプリ本体の Privacy Manifest はトラッキングなし、API 接続ログに関する診断データの用途、Required Reason API として UserDefaults の理由を宣言します。
- 位置情報は端末内の最寄り停留所選択に使い、Open-Meteoには固定座標だけを送ります。
- ログはlocation、notifications、persistence、performance、weatherへ分類し、障害箇所を絞れるようにしています。
- MetricKitからクラッシュ、ハング、性能payloadを受け取りますが、外部サービスへ転送せず、受信件数だけを統合ログへ残します。
- UI向けObservableObjectの多くを`@MainActor`に置き、非同期処理の完了後も公開状態をMain Actor上で変更します。
- 天気の同時更新は`isRefreshing`、Live Activityの過剰更新は直前の残り分キャッシュ、Timerの重複は購読のnil確認でそれぞれ抑止します。

#### トレードオフ

外部クラッシュ解析を使わないため、利用者端末を横断した集計や即時アラートはありません。個人向けアプリとしてデータ最小化を優先した判断です。またStrict Concurrency Checkingは現在`targeted`であり、Swift 6の`complete`へ進める際は、Core Location Delegateを持つ`HomeViewModel`のActor境界を明示することが主な改善点です。

#### 検証

アプリ本体と Widget Extension の両方に Privacy Manifest を置き、各ターゲットの通信・保存処理に対応する宣言を管理しています。CIではStrict Concurrency `targeted`と警告のエラー化を全ターゲットへ適用してビルドします。Privacy Manifestの意味的な自動検査は現状未導入であり、将来はArchiveからManifestを抽出して期待値と比較するGateが改善候補です。

## 現在認識している技術的トレードオフと次の改善

面接では、実装済みの工夫だけでなく、現在の制約と次に何を変えるかも説明できます。

| 現在の判断 | 得られている利点 | 規模が増えた場合の改善 |
| --- | --- | --- |
| D1 配信と端末保存、6時間の自動確認、10分のエッジキャッシュ | ダイヤの独立した保守、取得後のオフライン表示、通信量と DB 読み取りの削減 | 緊急ダイヤの配信に必要な反映時間と、通知・キャッシュ失効の運用を検討 |
| `HH:mm`文字列で時刻を保持 | 現地時刻表との比較・編集が容易 | 検証付き`ServiceTime`値型と生成時validation |
| 線形検索で2便を抽出 | 小規模データでは単純で読みやすい | 運行日別indexと二分探索 |
| ルールベースの経路推薦 | 説明可能で再現しやすい | Policy型へ分離し、重みと優先順位をテーブル化 |
| `HomeViewModel`に検索・位置・Activityを集約 | 画面状態を一か所で追跡しやすい | SearchEngine、RouteRecommender、LiveActivityControllerへ分割 |
| `SkyBackground`に描画を集約 | レイヤー順と世界観を一望できる | 描画パス単位へ分割し、計測・Snapshot Testを追加 |
| 固定地点の天気 | 対象路線に一致し、現在地を送らない | 路線ごとの固定観測地点をデータ化 |
| 日の出・日の入りを近似式で計算 | 暦データや通信なしに、日付ごとの昼の長さと南中を求められる | 数分の誤差が問題になれば、暦データとの比較テストを日付の範囲で増やす |
| OSLogとMetricKitのみ | 外部送信なし、構成が小さい | 同意設計を前提に匿名化した障害集計を検討 |
| Strict Concurrency `targeted` | 現行Frameworkとの互換性を保って段階導入 | Actor境界を整理して`complete`へ移行 |
| coverageは記録のみ | 振る舞い中心で重要境界を先にテスト | モジュール別の下限と差分coverageを導入 |

## 面接での短い説明例

> バス時刻表アプリですが、単なる一覧表示ではなく、午前4時を境界にした運行日モデルを中心に設計しました。これにより、0時台の深夜便、土日祝、次の運行日への繰り越しを、検索・通知・Widgetで同じルールとして共有しています。また、非同期の位置情報が利用者の手動選択を上書きしない優先順位、WidgetKitの更新遅延を前提とした120分先までのTimeline生成、時刻と季節で変わる背景のコントラスト総当たりテストに特にこだわりました。現在時刻、通信、保存先を注入できるようにし、80件の単体テストと8件のUIテスト、複数XcodeのCIで境界条件を再現可能にしています。

深掘りされた場合は、次の順で説明すると、見た目だけではなく設計・実装・品質保証まで一貫して伝えられます。

1. 午前4時境界を整数の運行時刻と実日付へどう変換したか
2. 手動選択・位置情報・時間帯推薦の競合をどう防いだか
3. API でダイヤを一元管理し、端末キャッシュと検索ルールをアプリ、Widget、Siriでどう共有したか
4. API失敗、バックグラウンド、Widget更新遅延へどう縮退したか
5. 動的な背景をコントラスト計算とUIテストでどう保証したか
6. 現在のトレードオフを、利用規模が増えたときどう分割・移行するか

## 使用しているApple Framework

- SwiftUI / Combine
- Core Location
- User Notifications
- ActivityKit / WidgetKit
- App Intents
- MetricKit / OSLog

## ビルドと実行

### Xcodeから実行

1. `BusTimeApp.xcodeproj`をXcodeで開きます。
2. Schemeに`BusTimeApp`を選びます。
3. 実行先に接続済みiPhone、またはiPhone Simulatorを選びます。
4. `Run`を実行します。

`Any iOS Device (arm64)`や`Generic iOS Device`はArchive／Build専用で、アプリの実行先にはできません。`A build only device cannot be used to run this target`と表示された場合は、実機またはシミュレータへ変更してください。

実機、Archive、TestFlightでは、Signing & Capabilitiesで自分のTeamを選び、アプリ本体とWidget ExtensionのBundle IDおよびApp Group `group.com.hara.BusTimeApp`をDeveloper Account側にも用意する必要があります。

### コマンドラインでビルド

```sh
xcodebuild build \
  -project BusTimeApp.xcodeproj \
  -scheme BusTimeApp \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO
```

### テスト

利用できるSimulator名に合わせて`name`と`OS`を変更してください。

```sh
xcodebuild test \
  -project BusTimeApp.xcodeproj \
  -scheme BusTimeApp \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' \
  -testLanguage ja \
  -testRegion JP \
  -enableCodeCoverage YES
```

### TestFlight

1. VersionとBuildを更新します。
2. 実行先に`Any iOS Device (arm64)`を選びます。
3. Xcodeの`Product > Archive`を実行します。
4. Organizerで`Distribute App > App Store Connect > Upload`を選びます。
5. App Store Connectで処理完了後、TestFlightの内部テスターまたは外部テスターへ配布します。

配布用ArchiveではiPad向け設定を持たないiPhone専用アプリとしてビルドされます。

## ローカライズの更新

文言は生成物を直接編集せず、原本を更新します。

```sh
# Scripts/localization_strings.pyを編集した後に生成
python3 Scripts/generate_l10n.py

# 原本と生成物が一致しているか確認
python3 Scripts/generate_l10n.py --check
```

詳しい追加方法は[`Scripts/README.md`](Scripts/README.md)にあります。

## Debug用の再現機能

Schemeの起動引数から、時刻や天候に依存する表示を固定できます。

| 起動引数 | 用途 |
| --- | --- |
| `-forceWeather clear` | 晴れとして描画 |
| `-forceWeather rain-light` | 弱い雨として描画 |
| `-forceWeather rain-moderate` | 普通の雨として描画 |
| `-forceWeather rain-heavy` | 強い雨として描画 |
| `-UITestNow <UNIX秒>` | アプリ内の現在時刻を固定 |
| `-forceSeason spring` | 時刻はそのままで、背景の季節だけを春に固定（`summer`、`autumn`、`winter`も指定可） |
| `-forceDayOfYear <1〜366>` | 時刻はそのままで、背景の季節を決める日付だけをその年の指定日に固定。季節の境目の確認用で、`-forceSeason`より優先 |
| `-SkyBackgroundStill` | 背景アニメーションを静止 |
| `-UITestResetState` | UIテストに関係する保存状態を初期化 |

これらはDebugビルド専用、またはUIテスト用で、通常利用の設定として保存されません。

`-UITestNow`は日付ごと固定するため、運行日の判定や時刻表まで変わります。季節の見た目だけを比べたいときは`-forceSeason`か`-forceDayOfYear`を使います。Xcodeでは`SkyBackground.swift`の`季節×時間帯`Previewで、四季と朝・昼・夕方・夜の背景を一覧できます。

## テストとCI

単体テストでは、次の領域を重点的に検証しています。

- ホームとCoordinatorの状態遷移、初回チュートリアル
- 午前4時の運行日境界、深夜便、最終便後、土日祝をまたぐ次便
- 出発／到着検索、他の平日、運休中の時刻表、現在地と手動経路の優先順位
- 通知日時、過去時刻の拒否、通知ID、保存形式の移行と破損時の動作
- Live Activityの既定値、保存、分単位の残り時間
- 天気コード、雨量、雪・霧・雷・風、15分更新、キャッシュ、未来時刻拒否、指数バックオフ
- 24時間×四季の本文・アクセント・状態色コントラスト
- 日付から求めた日の出・日の入りと南中、空と太陽軌道の整合、実際の新月・満月に対する月相
- 季節どうしの空の色差、隣り合う日の色差、海・砂浜・雲・季節のモチーフの描き分け、`-forceSeason`／`-forceDayOfYear`
- カード透過率、透明度を下げる、ボタンの形
- ウィジェットDeep Link、Siri回答、言語に応じた日付表記

UIテストでは、ホーム／時刻表の遷移、最大Dynamic Typeでの主要操作、時刻セルのタップ、VoiceOver向けラベル、Xcodeのアクセシビリティ監査、日本語・英語・簡体字中国語、RTLレイアウト、起動画面を確認します。

### テスト資産の内訳

| Suite | 宣言数 | 実質的な検証 | Framework |
| --- | ---: | ---: | --- |
| `BusTimeAppTests` | 80 `@Test` | 79件 | Swift Testing |
| `BusTimeAppUITests` | 7 | 7件 | XCTest／XCUIApplication |
| `BusTimeAppUITestsLaunchTests` | 1 | 1件 | XCTest／Screenshot Attachment |

単体テストの`example()`はXcode生成時から残る空のTemplateで、振る舞いを検証していません。そのため「80件の宣言」と「79件の実質テスト」を区別しています。今後削除するか実テストへ置き換えるまでは、件数だけで品質を説明しない方針です。

<details>
<summary>単体テスト79件の検証項目を開く</summary>

#### 状態遷移・初回導線

- `homeStateMachineTransitions`: 検索開始、結果あり／なし、運休、失敗、Resetの遷移
- `appCoordinatorTransitions`: Tutorial、設定、通知、便選択、結果、エラー、dismiss
- `tutorialIsOnlyMarkedSeenAfterCompletion`: 閉じただけでは既読にせず、完了時のみ保存

#### 通知日時・保存・Live Activity

- `notificationTimeUsesServiceDayBoundary`: 午前4時境界を通知日時にも適用
- `notificationTimeCannotBeScheduledInThePast`: 過去通知の拒否
- `legacyNotificationStorageMigratesToVersionedEnvelope`: 旧保存形式のversion付きEnvelopeへの移行
- `corruptNotificationStorageIsNotOverwritten`: 壊れた保存Dataを無理に上書きしない
- `currentServiceDayDepartureDoesNotRollToTomorrow`: 当日便を誤って翌日へ送らない
- `currentServiceDayKeepsAfterMidnightBusOnTheCorrectDate`: 0時台便を正しい翌暦日に配置
- `liveActivityRemainingTimeOmitsSeconds`: Activityの残り時間を分単位に限定
- `liveActivityContentExpiresAtDepartureOnEveryUpdate`: 開始時も更新時も出発時刻を期限にする
- `liveActivityShowsDepartedWithoutAnUpdateFromTheApp`: アプリから更新が届かなくても出発後は出発済みにする
- `liveActivityDefaultsOnWhenAvailableAndPersistsChanges`: 対応端末の既定値と保存
- `liveActivityDefaultsOffWhenUnavailable`: 非対応時の無効化
- `notificationIdentifiersAreUniqueForEachBus`: 便ごとの通知Identifier一意性
- `notificationDateFollowsTheDeviceLanguage`: 表示用通知日時だけ端末言語へ追従

#### 設定・カード・アクセシビリティ表示

- `cardOpacityDefaultsToStandardAndPersistsChanges`: 不透明度0.5の既定値と保存
- `cardCoverageFollowsOpacityAndDensity`: 通常／高密度Cardの被覆率
- `showButtonShapesStrengthensTheOutline`: Button Shapes有効時の境界強調
- `accentKeepsItsLabelReadable`: Accent上の文字色選択
- `reduceTransparencyHidesTheSceneBehindCards`: Reduce Transparency時の不透明化
- `appearancePreferencePersists`: 外観4種類の保存
- `homeSearchPreferencesRestoreAcrossLaunches`: 運行日・検索種別・時刻の復元

#### 天気・更新・Cache

- `weatherCodeIdentifiesRainOnly`: WMOコードから雨だけを正しく判定
- `rainIntensityFollowsPrecipitation`: 1／4 mm/h境界の3段階判定
- `weatherCarriesCloudFogThunderAndWind`: 雲・霧・雷・風の保持
- `weatherRefreshesOnlyAfterTheInterval`: 15分未満では再通信しない
- `weatherKeepsLastValueWhenFetchFails`: 失敗しても最後の天気を保持
- `weatherRestoresTheLastSuccessfulValueFromCache`: 起動時Cache復元
- `weatherRejectsCacheWithAFutureTimestamp`: 異常な未来Cacheを拒否
- `weatherFailureUsesExponentialBackoff`: 1、2、4、8、15分のRetry抑制

#### 経路選択・検索・画面復帰

- `routeIsResolvedFromOriginAndDestination`: 停留所の組から5経路を解決
- `routeAndSearchLabelsExplainTheirMeaning`: 経路と検索条件の説明Label
- `yokadoIsRemovedAfterItsLastBusForTheCurrentOrigin`: 最終便後の候補調整
- `currentLocationDoesNotSelectYokadoAfterTheLastDeparture`: 現在地推薦でも終了経路を選ばない
- `currentLocationSelectsTheNextAvailableRouteAfterYokadoServiceEnds`: 同じ出発地の次に使える経路へFallback
- `appActivationRefreshesPastSearchTimeAndResults`: Active復帰で過去条件を補正
- `morningStartsWithARouteLeavingHome`: 午前の外出方向
- `afternoonStartsWithARouteHeadingHome`: 午後の帰宅方向
- `theChosenDestinationIsRememberedButTheDirectionFollowsTheClock`: 相手停留所を保持し方向は時刻へ追従
- `aManuallyChosenRouteIsNotOverwrittenByLocation`: 手動経路優先
- `askingForTheCurrentLocationClearsTheManualChoice`: 明示操作で自動判断へ復帰
- `arrivalSearchListsTheEarlierServiceSecond`: 到着検索の逆順表示
- `lateNightShowsTheMorningServiceInsteadOfNothing`: 終了後に次運行日の始発を表示
- `daytimeSearchDoesNotWrapToTheNextServiceDay`: 通常の時刻指定検索を勝手に翌運行日へ送らない
- `earlyMorningAfterASuspendedDayShowsTodaysFirstService`: 運休翌朝の始発探索
- `earlyMorningOfAServiceDayKeepsTheLateNightBuses`: 4時前の深夜便保持
- `afterTheLastLateNightBusPointsAtTheNextServiceDay`: 深夜最終後の次運行日探索
- `saturdayDaytimeIsStillSuspended`: 土曜の運休状態
- `lookingAtAnotherWeekdayHidesRealtimeInformation`: 他平日のリアルタイム情報非表示
- `weekendKeepsTheNoticeAndStillShowsWeekdayTimes`: 運休Noticeと平日表の併記
- `allStopsStaySelectableOnAWeekend`: 週末でも停留所候補を隠さない
- `stopsStaySelectableAfterTheLastBusOfTheDay`: 全便終了後も検索条件を保持
- `weekdaySearchIsNotMarkedAsSuspended`: 他の平日を運休扱いしない

#### 運行カレンダー

- `nextDepartureSkipsTheWeekend`: 次便探索で土日をSkip
- `nextDepartureSkipsAPublicHoliday`: 祝日をSkip
- `lateNightBusBelongsToThePreviousServiceDay`: 4時前は前運行日
- `serviceCalendarKnowsWeekendsAndHolidays`: 週末と祝日の分類
- `holidayDataHasAForwardLookingValidityWindow`: 祝日Dataが90日以上先まで有効
- `defaultServiceCalendarUsesJapanTime`: 端末設定に依存せず日本時間
- `otherWeekdaySkipsTheWeekend`: 「他の平日」が週末を飛ばす
- `otherWeekdayIsAlwaysAServiceDay`: 選ばれた他平日が運行日

#### 時刻・季節・ピクセル背景

- `skyPaletteSwitchesBetweenDayAndNight`: 昼夜のPalette切替
- `skyPaletteIsContinuousAcrossMidnight`: 24時境界の連続補間
- `celestialPositionStaysWithinScreen`: 太陽・月の描画範囲
- `celestialBodyRisesAtDawnAndPeaksAtNoon`: 季節ごとの日の出と南中での天体軌道の代表点
- `celestialOrbitSharesTheSeasonalDaylightWithTheSky`: 空の色と太陽・月の軌道が同じ日の出・日の入りを使う
- `paletteCarriesTheHourForTimeBasedEffects`: 時刻依存Effectへのhour伝播
- `streetLightsFollowSunsetAndSunrise`: 街灯が日の入り後に点き、日の出の30分前に消える
- `daylightFollowsTheDateAtMakuhari`: 日付から求めた日の出・日の入りが国立天文台の暦（千葉）と4分以内で一致し、南中が正午より前になる
- `skyFollowsTheSunriseAndSunsetOfTheDay`: 冬至の夕方と夏至の明け方の空が、その日の日の出・日の入りに従う
- `seasonalDayKnowsItsMonthInLeapYears`: 年内の日数から月と季節を求め、うるう年も扱う
- `seasonFollowsTheMonth`: 月から四季を決定
- `daylightLengthChangesWithTheSeason`: 夏冬の日照時間差
- `noonStaysBrightInEverySeason`: 全季節の正午が昼Palette
- `seasonFollowsJapanTimeAtTheEndOfTheMonth`: 季節と背景の時刻を、端末のタイムゾーンではなく日本時間の暦で判定
- `previewPalettesKeepTheSeasonOfTheBackground`: 設定画面のプレビューが背景本体の季節を引き継ぐ
- `forcedSeasonChangesOnlyTheDateUsedForSeasons`: `-forceSeason`が時刻を残したまま月日だけを季節の代表日へ移す
- `forcedDayOfYearPicksThatDayAndOutranksTheSeason`: `-forceDayOfYear`の日付指定と優先順位
- `seasonOverrideIgnoresUnknownValues`: 不明な季節名や範囲外の日数を無視
- `springAndAutumnLookDifferentFromDawnToDusk`: 春と秋の空が、同じ時計の時刻（5〜19時）でも日の出・日の入りから同じだけ離れた時刻でもΔE 10以上離れる
- `seaAndShoreChangeWithTheSeason`: 夏の海は明るい青緑、冬の海は深く暗い青。砂浜も夏は明るく、冬は灰色がかる
- `cloudsChangeShapeWithTheSeason`: 夏は入道雲、秋はうろこ雲とすじ雲、冬は少なく薄い雲
- `cloudShapesMoveToTheNextSeasonOneByOne`: 季節が移るあいだは雲ごとに形が切り替わり、一度にすべては入れ替わらない
- `seasonalMotifsAppearInTheirSeason`: 春の花びらと春霞、夏の照り返し、秋の赤とんぼと月明かり、冬のイルミネーション・霜・澄んだ遠景が、それぞれの季節と時間帯だけに現れる
- `summerFireworksRiseOnlyOnSomeNights`: 夏の花火は5日に1度、日没後から21時30分までだけ上がる
- `streetTreeChangesThroughTheYear`: 街路樹が桜・青葉・紅葉と移り、冬は葉を落とす。紅葉は色を保ったまま散っていく
- `nightSkyStaysDeepNavyInEverySeason`: 夜空が季節の色で灰色や茶色に濁らない
- `summerSunsetGlowsDeepOrange`: 夏の夕焼けが青を混ぜず、ほかの季節より濃い橙になる
- `starsShowHowClearTheNightAirIs`: 夜の季節の違いを星の見え方（冬が最も澄み、春が最もかすむ）で表す
- `skyChangesGraduallyFromDayToDay`: 隣り合う日の同じ時刻の空の色差（ΔE）が一年を通して2.0以下
- `seasonsBlendBetweenTheirRepresentativeDays`: 季節の色が代表日で最も強く、隣の季節へ連続して移る
- `seasonsLookDifferentAtNoon`: 同じ正午の空が季節どうしで見分けられる色差（ΔE 10以上）を持つ
- `daytimeSkyShowsEachSeasonsCharacter`: 正午の空の鮮やかさが夏・秋・春・冬の順に下がり、春の地平線は桃色のかすみ、冬は白く冷たい
- `moonPhaseMatchesRealNewAndFullMoons`: 実日付の新月・満月との整合
- `inkSwitchesAtOnceInsteadOfFadingThroughGrey`: 文字色を灰色経由で補間しない
- `cardSurfaceSwitchesTogetherWithTheInk`: Card面と文字色を同じ閾値で切替

#### Contrast・意味色

- `cardTextStaysReadableAtEveryHourAndSeason`: 24時間×四季の本文Contrast
- `cardTextStaysReadableOnEveryDayOfTheYear`: 5日おき×24時間の本文Contrast。季節が移る途中の日も確かめる
- `cardTextStaysReadableOverTheSeaAndGround`: 24時間×四季で、海・砂浜・道路の上に重なるカードの本文Contrast
- `accentTextStaysReadableAtEveryHourAndSeason`: 24時間×四季のAccent Label Contrast
- `semanticStatusColorsStayDistinguishableOnCards`: 警告・成功など意味色の識別性

#### Widget・Siri・Deep Link

- `shortcutAnswerNamesTheRouteAndTheNextDeparture`: Siri回答の経路・次便内容
- `shortcutAnswerForAnExplicitRouteUsesThatRoute`: 経路を指定した回答と、値として返す出発日時
- `shortcutRouteOptionsCoverEveryRouteOfTheApp`、`shortcutOptionsKeepTheirStoredIdentifiers`: 経路の増減への追従と、保存される識別子の固定
- `busAlertSelectionPicksTheNextBusOnTheRoute`、`busAlertSelectionSkipsABusWhoseAlertTimeHasPassed`、`busAlertSelectionRefusesANonServiceDay`、`busAlertSelectionDoesNotCarryOverToTheNextServiceDay`: 通知対象の便の選択
- `shortcutRequestIsHandedToTheAppAndTheResultReturnsToTheShortcut`、`shortcutRequestTimesOutWhenTheAppNeverAnswers`、`aNewShortcutRequestReplacesOneTheAppHasNotTakenYet`: 画面への依頼の受け渡し
- `widgetLinkCarriesTheRouteBothWays`: Deep Linkの往復変換
- `widgetLinkIgnoresOtherURLs`: 他scheme／hostを拒否
- `openingFromTheWidgetSwitchesTheRoute`: Widgetからアプリの経路切替

</details>

<details>
<summary>UIテスト8件の検証項目を開く</summary>

- `testMainTabsSwitchBetweenHomeAndTimetable`: ホームと時刻表の双方向切替
- `testKeyControlsRemainUsableAtLargestTextSize`: 最大文字サイズの主要操作
- `testTimetableCellsRemainTappableAtLargestTextSize`: 最大文字サイズでも時刻セルをTap可能
- `testPrimaryControlsHaveAccessibilityLabels`: 主要ControlのLabel
- `testAccessibilityAudit`: XcodeのAccessibility Audit
- `testSupportedLocalesAndCaptureSnapshots`: 日本語・英語・簡体字中国語の起動、操作、Snapshot添付
- `testRightToLeftLayoutKeepsPrimaryControlsUsable`: RTLで主要操作を維持
- `testLaunch`: 起動とLaunch Screenshot添付

</details>

テストSchemeでは単体テストTargetだけ`parallelizable = NO`です。CIではさらに全体へ`-parallel-testing-enabled NO`と同時Simulator数1を指定し、UIテストが使う時刻固定、保存Reset、位置情報、通知状態を競合させません。

GitHub Actionsでは次を実行します。

- Xcode 27.0／iOS 27.0、Xcode 27.2／iOS 27.2のビルドマトリクス
- Debug／Releaseビルド
- 安定版2環境での単体・UIテストとコードカバレッジ記録
- Widget Extensionの独立ビルド
- 翻訳生成物の整合性確認
- Xcode静的解析
- 警告のエラー化と警告レポート
- 失敗時のビルドログ、常時のテスト結果Artifact保存

### CIをこの構成にした理由

主な設定: [`.github/workflows/ci.yml`](.github/workflows/ci.yml)

CIの目的は、単に一つの環境で`xcodebuild`を成功させることではありません。次の4点を分けて確認できる構成にしています。

1. 普段使うXcodeでDebug／Releaseの両方が成立すること
2. 新旧のSwiftコンパイラとSDKで、条件付きAPIやConcurrency警告が壊れていないこと
3. アプリ本体、Widget Extension、翻訳生成物、静的解析のどこで失敗したかを切り分けられること
4. UIテストが失敗したとき、ログや`xcresult`から再現条件を追えること

#### 実行トリガー

| 設定 | 採用理由 |
| --- | --- |
| `push`の`main`／`develop` | 統合後のブランチが常にビルド可能か確認するため |
| `push`の`feature/**` | PRを作る前の機能ブランチでも早期に問題を発見するため |
| `push`の`release/**` | TestFlightやリリース候補の変更を統合ブランチと同じ基準で確認するため |
| `pull_request`の`main`／`develop` | 取り込み前の必須確認として使うため |
| `workflow_dispatch` | ブランチ更新がなくても、RunnerやXcode更新後に手動で再検証できるようにするため |

同じブランチへ短時間に複数回pushした場合は、`concurrency`のgroupをworkflow名とGit refで作り、古い実行を`cancel-in-progress`で中止します。すでに古くなったcommitへmacOS Runnerを使い続けず、最新commitへ結果を早く返すためです。別ブランチのCIは異なるgroupなので互いに中断しません。

#### 2種類のXcodeマトリクス

| 環境 | この環境で確認したいこと | テスト方針 |
| --- | --- | --- |
| Xcode 27.0／iOS 27.0 | 最低対応OSのSDKとSimulatorでコンパイル・実行できること | Debug／Release、単体・UIテスト |
| Xcode 27.2／iOS 27.2 | Xcode 27系の最新コンパイラとSDKでも警告や挙動が変わらないこと | Debug／Release、単体・UIテスト |

Deployment TargetをiOS 27.0にしているため、iOS 27 SDKを持たないXcode 16・26系ではビルドできません。どちらの環境も、Xcode 27系を載せたGitHub-hosted Runner（`xcode-27`、現在はPreview）で実行します。

1環境だけでは、ローカルで選ばれているXcodeには通るが別コンパイラでは警告がエラーになる、といった問題を見逃します。最低対応OSと同じXcode 27.0と、最新のXcode 27.2を両方残し、最低対応OSでの動作と最新環境での互換性を別々に見ています。

`strategy.fail-fast`は`false`です。例えばXcode 27.0だけが失敗しても27.2を最後まで実行し、特定バージョンの問題か全環境の問題かを1回のCIで判別するためです。所要時間を最短にするより、失敗分布を一度に得ることを優先しています。

Xcode 27.0の行はiOS 27.0のSimulatorで実行するため、最低対応OSでの振る舞いまで確認できます。実機固有の動作（Live Activityの開始、位置情報など）は実機で確認します。

#### Xcode選択にフォールバックを持たせる理由

Xcode 27.0／27.2は`xcode-select`で明示的に選びます。GitHub-hosted Runnerのイメージ更新で指定minor版が一時的に消えた場合は、同じmajor版の最新Xcodeを探すフォールバックを持たせています。

これはRunner更新だけでCI全体が止まることを避けるためですが、厳密なminor版再現性は弱くなります。ログへ実際の`xcodebuild -version`、macOS、Swift、Simulator Runtimeを出すことで、「指定版ではなくフォールバックで動いた」事実を追えるようにしています。リリース認証のように完全な再現性を優先する段階では、フォールバックせず指定Xcode不在を失敗にする判断も必要です。

#### DebugとReleaseを別々にビルドする理由

- Debugだけでは、最適化や`#if DEBUG`の有無が異なるRelease固有のコンパイル問題を検出できません。
- Releaseだけでは、UIテスト用起動引数、Debug Weather Stub、保存状態リセットなどの開発支援コードを確認できません。
- 同じマトリクス内で両方をビルドし、構成差による欠落を検出します。
- `ONLY_ACTIVE_ARCH=YES`で、CIが選んだSimulatorに必要なArchitectureだけをビルドします。Simulator CIでは全Architectureの成果物を作ることより、各Xcodeでのコンパイル結果を早く返すことを優先しています。
- 1つのmatrix job内ではDebug、Release、Testが同じ`build/DerivedData`を使い、同じ実行中の中間生成物を再利用します。
- `set -o pipefail`を指定し、`xcodebuild | tee | tail`の途中でビルドが失敗しても、末尾の`tail`成功によってStepが成功扱いにならないようにしています。
- 画面へは末尾だけを出しつつ、`tee`で完全なログを保存します。通常のログを読みやすくしながら、失敗時の調査情報を失わないためです。

Simulator向けCIなので、`CODE_SIGN_IDENTITY=""`、`CODE_SIGNING_REQUIRED=NO`、`CODE_SIGNING_ALLOWED=NO`を指定します。Apple Developer証明書やProvisioning ProfileをGitHubへ置かず、コンパイル・テストと配布署名を分離するためです。このCIはArchiveやTestFlight Uploadを行うRelease Pipelineではありません。

`SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`はプロジェクト設定だけでなくコマンドラインからも指定します。SchemeやRunner側の設定差に依存せず、Concurrencyやavailabilityを含む警告を新しい技術的負債として取り込まないためです。その上でDebugログ中の警告件数もSummaryへ出し、失敗理由を一覧で確認できるようにしています。

#### テストを安定版2環境で直列実行する理由

- 単体テストだけでなくUIテストも`BusTimeApp` Schemeから実行します。
- `-testLanguage ja`と`-testRegion JP`を固定し、通常シナリオの時刻・日付・日本語ラベルをRunnerの地域設定へ依存させません。
- 多言語テスト自身は起動引数で日本語・英語・簡体字中国語へ切り替えるため、基準言語の固定と多言語検証を両立します。
- `-parallel-testing-enabled NO`とSimulator同時実行数1を指定し、位置情報、通知許可、永続状態、アニメーションを扱うUIテスト同士が同時にSimulatorを奪い合うことを避けます。
- 並列化による速度より、時刻依存UIの再現性を優先しています。
- `-resultBundlePath`で`xcresult`を明示保存し、失敗、スクリーンショット、Accessibility Audit、coverageを後からXcodeで開けるようにしています。
- coverageは`xccov`で記録しますが、現状は最低率によるGateにしていません。重要な運行日境界を振る舞いテストで守ることを先に優先したためです。

#### Widget Extensionを別ジョブにする理由

アプリ本体のSchemeが成功しても、Extension固有の`Info.plist`、Entitlements、WidgetKit／ActivityKitコード、Target Membershipが壊れている可能性があります。そのため`BusTimeWidgetExtension` Schemeを独立した`build-widget`ジョブでビルドします。

本体マトリクスとは分離してmacOS 15上で1回確認することで、同じWidgetビルドを3回繰り返す実行コストを抑えながら、「アプリ本体は成功したがウィジェットだけ失敗した」という結果を明確にします。失敗ログのArtifact名も本体と分けています。

#### 静的解析をビルド・テストから分ける理由

`lint`ジョブは次の役割を持ちます。

- `generate_l10n.py --check`で、272件の対訳原本とString Catalog／`L10n.swift`の生成結果が一致するか確認する
- `xcodebuild analyze`で、通常ビルドだけでは検出しにくい問題を静的解析する
- Swiftファイル一覧をSummaryへ出し、どのコードが解析対象か確認できるようにする
- TODO、FIXME、HACK、XXXを一覧化し、未完事項を見えないままにしない

TODO類は検出してもCIを失敗させません。計画的なTODOまで禁止すると、コメントを消して問題を隠す動機になるためです。コンパイル、翻訳不整合、静的解析エラーはGate、TODO一覧は可視化という役割に分けています。

ビルド・テストと静的解析を別ジョブにすると並列実行でき、失敗画面でも「実行時テストの問題」「コンパイラ互換性」「静的解析・生成物」のどれかをすぐ判別できます。

#### timeout、Artifact、Summaryの理由

- build matrixは30分、Widgetとlintは15分でtimeoutします。Simulator起動や`xcodebuild`がハングした場合にRunnerを消費し続けないためです。
- ビルドログは失敗時だけ、テストの`xcresult`は成功・失敗を問わず保存します。通常時のArtifact量を抑えつつ、テスト結果とcoverageは履歴として確認できるようにしています。
- 保持期間は7日です。直近のPR調査には十分な期間を残し、個人プロジェクトで古い大容量`xcresult`を長期保存しない判断です。
- 最後の`summary`ジョブは`if: always()`で実行し、先行ジョブが失敗してもBuild、Widget、Lintの状態を一つの表へまとめます。
- Summary作成にはXcodeが不要なので、macOS RunnerではなくUbuntu Runnerを使います。

#### DerivedDataキャッシュの意図と現在の課題

`actions/cache`はRunner OS、Xcode版、`project.pbxproj`のhashをkeyにしています。Xcodeやプロジェクト設定が変わったときは別cacheにし、同じ構成の再ビルドだけを再利用する意図です。

ただし現在は、cache対象が標準の`~/Library/Developer/Xcode/DerivedData`なのに対し、`xcodebuild`へ`-derivedDataPath build/DerivedData`を指定しています。そのため、主なビルド生成物はcache対象外で、このStepは意図した高速化へ十分寄与していません。

同一job内では`build/DerivedData`を共有しているためDebug／Release／Test間の再利用はありますが、別のCI実行へ持ち越すcacheとしてはパスを揃える必要があります。

改善する場合は、次のどちらかへ統一します。

1. cache対象をリポジトリ内の`build/DerivedData`へ変更する
2. `-derivedDataPath`をやめ、標準DerivedDataを使う

CIの説明では「cacheがあるから高速」と断定せず、設定先が一致して初めて効果を測れるものとして扱っています。

#### 現在のCIが意図的に扱っていない範囲

| 未実施の項目 | 現在の判断 | 追加するなら |
| --- | --- | --- |
| coverage下限 | 境界条件の振る舞いテストを優先 | モジュール別・差分coverage Gate |
| Release Archive／署名 | 証明書を持たないSimulator CIと分離 | 保護EnvironmentとApp Store Connect APIを使うRelease Workflow |
| TestFlight自動配布 | 手動Archiveで配布判断を残す | tagまたは`release/**`から承認付きUpload |
| Privacy Manifestの意味検査 | 現在はTargetへの同梱とBuildで確認 | ArchiveからManifestを抽出して期待値と比較 |
| 性能回帰テスト | MetricKitの端末内観測を優先 | `XCTMetric`と基準値を専用Jobで実行 |
| Snapshot差分テスト | Dynamic Typeと多言語の操作性を優先 | 固定OS／固定端末の画像差分Jobを追加 |

このように、現在のCIは「署名不要で再現できるコンパイル・振る舞い・静的整合性」を中心にしています。配布、実機、性能の責務まで一つのWorkflowへ詰め込まず、必要になった段階でRelease／Performance Pipelineとして分離できる構成を前提にしています。

#### CI結果の読み方

| 失敗した場所 | 最初に確認するArtifact／出力 | 疑う範囲 |
| --- | --- | --- |
| Xcode 27.0だけ | `build-logs-27.0` | 最低対応OSのSDK・Simulatorとの互換性、availability、警告差 |
| Xcode 27.2だけ | `build-logs-27.2` | Xcode 27後期で変わった警告・Simulator挙動 |
| 2環境のTest | 各`test-results-...`の`xcresult` | 単体・UIのAssertion、Screenshot、Accessibility Audit、時刻固定 |
| Widgetだけ | `widget-build-logs` | Extension Info.plist、Entitlements、Target Membership、WidgetKit／ActivityKit |
| 翻訳検査 | `Lint & Static Analysis` log | 対訳原本変更後の生成忘れ、生成物の直接編集 |
| Analyzeだけ | `Lint & Static Analysis` log | 静的解析、Concurrency、未使用・到達不能などのCompiler診断 |
| 複数Xcodeすべて | 各Build logの最初の共通Error | SourceまたはProject設定そのもの |

`CI Summary`は各jobの結果を集約する表示用です。最後の明示的な`exit 1`はBuild MatrixまたはWidget失敗に対してだけ実行しますが、`lint`自体が失敗した場合もそのjobは失敗状態としてWorkflow全体へ残ります。Branch Protectionを設定する場合は、集約jobだけでなくBuild、Widget、Lintの必要なCheckをRequiredにすることで、表示用Summaryの条件に依存しないGateにできます。

#### CI構成を変更するときの判断基準

- Xcode Matrixを増やすのは、サポート中Compiler、最新Compiler、最低OS Runtimeなど、既存行と異なる保証を追加できる場合に限ります。
- 同じ保証を持つ環境を増やす前に、macOS Runner時間と失敗率を計測します。Matrix追加はすべてのpush／PRの待ち時間と消費時間へ掛かります。
- 新しいJobは「失敗したとき担当範囲を即座に言える」単位に分けます。アプリ、Extension、生成物、配布署名を同じ長いScriptへ混ぜません。
- Testを並列化する場合は、まず時計、`UserDefaults`、通知、Simulator権限をTestごとに完全分離します。単純に並列Flagだけを有効化しません。
- Cacheを変更したら、保存Pathと`-derivedDataPath`を一致させ、Cache hit前後の時間を比較します。効果が測れないCacheは保守対象だけを増やします。
- Release／TestFlight自動化を追加する場合は、署名Secret、App Store Connect API Key、保護Environment、手動承認、Build番号の一意性を通常CIから分離します。
- Coverage Gateを追加する場合は全体率だけでなく、`ServiceCalendar`、通知日時、経路推薦など事故影響の大きいDomainごとに下限または差分基準を検討します。
- UI Snapshot差分をGateにする場合は、OS、端末、言語、文字サイズ、時刻、天気、Reduce Motionを固定し、意図した変更のBaseline更新手順も同時に文書化します。
- GitHub-hosted RunnerのImage変更へ追従するときは、実際に選ばれたXcodeとSimulator RuntimeをLogで確認し、READMEのMatrix表も同じPRで更新します。
- Workflow変更後は`workflow_dispatch`で対象Branchを実行し、成功時だけでなく、意図的な失敗でArtifactとSummaryが残ることも確認します。

## データの保守

AI エージェントは作業前に [AGENTS.md](AGENTS.md) と [D1 の作業ルール](Backend/cloudflare/README.md#ai-エージェント向けの作業ルール) を確認してください。

- 本番ダイヤは Cloudflare D1 で管理します。[運用手順](Backend/cloudflare/README.md) に従って、最新データの取得、ローカル検証、バックアップ、本番への取込、公開確認を行います。アプリ、通知、Widget、Siri は取得後の端末キャッシュを利用します。
- 祝日一覧は内閣府「国民の祝日について」のCSVを基にしています。現在の確認期限は2027年12月31日です。
- 祝日データを更新したら、`holidayDataValidThrough`も同時に更新します。90日先まで有効でない場合はCI上の単体テストで検出されます。
- 天気はOpen-MeteoのWMO天気コードを解釈しています。取得不能でもバス時刻表の利用には影響しません。

## 保守作業のチェックリスト

### 時刻表を変更する

1. [Cloudflare の運用手順](Backend/cloudflare/README.md) で本番の現行ダイヤを取得し、編集用 JSON を作成します。初期 seed と本番データの差を確認します。
2. 出発、途中停留所、到着の順序と所要時間を確認します。同一の買い物便を複数経路へ展開している箇所は同時に変更します。
3. 各`Bus`のIDが既存便と衝突していないか確認します。IDは通知Identifier、保存済み通知、Live Activityの対象判定にも使われます。
4. `0:xx`便が前運行日の深夜便として並ぶこと、4:00以降との順序が崩れないことを確認します。
5. ホームの出発／到着検索、時刻表、通知日時、Widget Timeline、Siri回答の関連テストを実行します。
6. ローカルで生成 SQL を適用・確認し、本番 D1 のバックアップ後に取り込みます。経路の版番号、API の更新日時、キャッシュ反映を確認し、テスト用 seed・fixture とこの README の内訳も必要に応じて更新します。

### 停留所または経路を追加する

1. `BusStop`へ表示名、安定Identifier、位置、Iconを追加します。
2. `BusRoute`へ始点・終点、案内文、往路／復路として成立する組を追加します。
3. D1 向けのダイヤ、`Backend/seed.json`、取込ツールの対応経路検証と生成 fixture を更新し、現在地推薦、相手停留所保存、最終便後Fallbackを確認します。経路の追加にはアプリ更新も必要です。
4. Deep LinkのIdentifierを一度公開したら変更しません。変更が必要なら旧URLもdecodeできるMigrationを用意します。
5. Widgetの各Family、Siri回答、検索Menu、経路Swap、VoiceOver Label、多言語文言を確認します。
6. ショートカット3種は実機の「ショートカット」アプリで確認します。特に「次の便の通知を設定」のLive Activity開始は、前面でないと開始できないためシミュレータだけでは不十分です。
6. App Groupへ保存済みの旧raw valueを読んだときのFallbackをTestします。

### 祝日データを更新する

1. 内閣府の公開情報と照合して`ServiceCalendar.swift`の祝日・休日を更新します。
2. `holidayDataValidThrough`を、実際に確認した最終日へ更新します。未来日を確認せず期限だけ延ばしません。
3. 振替休日、国民の休日、年をまたぐ週末、4時前の前運行日を代表日でTestします。
4. `holidayDataHasAForwardLookingValidityWindow`を実行し、少なくとも90日先まで確認済みであることを確かめます。
5. READMEの確認期限を更新します。

### 文言または対応言語を変更する

1. `Scripts/localization_strings.py`の`ENTRIES`を編集します。`.xcstrings`と`L10n.swift`は直接編集しません。
2. Format引数の型・順序、英語Plural、日本語・中国語の語順を確認します。
3. `python3 Scripts/generate_l10n.py`で2生成物を更新します。
4. `python3 Scripts/generate_l10n.py --check`で原本との一致を確認します。
5. 日本語・英語・簡体字中国語のUIテストを実行し、切れ、操作不能、Accessibility Labelを確認します。
6. 言語追加時はUIだけでなく通知、Widget、Siri、日付Formatter、Shortcut Phraseも対象にします。

### 保存形式やキーを変更する

1. 既存利用者の値を読み続ける必要があるか判断し、必要ならversion付きEnvelopeとMigrationを追加します。
2. decode不能時に初期値へ上書きして復旧不能にしないか確認します。通知保存は破損Dataを保持してLogへ残す方針です。
3. App Groupの値はアプリとWidgetの両Processから同じ形式で読めることを確認します。
4. UIテストReset対象へ新Keyを追加し、テスト間で状態が漏れないようにします。
5. 永続化キー一覧、Privacy ManifestのRequired Reason、Migration Testを更新します。

### 天気項目や背景表現を変更する

1. Open-Meteo Requestへ追加するfieldと、取得目的を明確にします。利用者の現在地を天気APIへ送らない境界を維持します。
2. Response Model、WMO Interpreter、`SkyWeather`、Canvas表現を別々に更新します。
3. 未知コード、欠損Response、timeout、offline、古いCache、未来Cacheで時刻表が動き続けることを確認します。
4. 1分の確認と15分の通信間隔を混同せず、長時間Foreground、Background、Active復帰をTestします。
5. Reduce Motion、Reduce Transparency、明暗・四季のContrast、描画性能を確認します。

### App Iconやピクセル背景を変更する

1. App Iconは1024×1024の原本とAsset Catalogの割当を確認します。透明部分や必須Slotの未割当がないことをArchiveで確認します。Dark／Tinted用Slotは現在専用画像を持たず、標準IconからのSystem表現を使います。
2. バス、道路、バス停の向きとPerspectiveを揃え、アプリ内のCanvas背景と明るさ・色数・4 pt Pixel感を合わせます。
3. Iconだけを見て判断せず、ホーム画面上、ライト／ダーク壁紙、TestFlight Buildで確認します。
4. 背景変更では本文Cardを重ね、24時間×四季と悪天候で文字が読めることをContrast Testと実機目視の両方で確認します。
5. 季節の表現を変えるときは、`-forceSeason`・`-forceDayOfYear`と`季節×時間帯`のPreviewで、四季と季節の境目の日を見比べます。季節どうしの色差（`seasonsLookDifferentAtNoon`、`springAndAutumnLookDifferentFromDawnToDusk`）、隣り合う日の色差（`skyChangesGraduallyFromDayToDay`）、海・砂浜・道路の上のContrast（`cardTextStaysReadableOverTheSeaAndGround`）が通ることを確認します。

### Signing、App Group、TestFlightを変更する

1. アプリ本体とWidget ExtensionでTeam、Bundle ID、Version、Buildを確認します。
2. Developer Portalと両EntitlementsのApp Group `group.com.hara.BusTimeApp`を一致させます。
3. Location、Live Activities、Widget Extension、URL Scheme、Privacy ManifestがArchiveへ含まれることを確認します。
4. Generic／Any iOS DeviceはBuild・Archive専用です。画面確認は実機またはSimulatorを選びます。
5. Archive Validation後にUploadし、App Store ConnectのProcessing、Export Compliance、Test Information、Tester Groupを確認します。
6. TestFlight上でアプリ起動、Widget追加、Deep Link、通知、Live Activity、設定共有を実機確認します。
7. 配布後はBuild番号を再利用しません。同じVersionの修正版でもBuildを増やします。

### 変更完了の共通条件

- DebugとReleaseのアプリ本体が警告なしでBuildできる
- Widget Extensionが独立してBuildできる
- 影響範囲の単体・UIテストが成功する
- 翻訳生成物の`--check`が成功する
- `xcodebuild analyze`が成功する
- Dynamic Type、VoiceOver Label、Reduce Motion、Reduce Transparency、Button Shapes、色以外で区別への影響を確認した
- 新しい通信、保存、権限、収集Dataがある場合はPrivacy Manifestと説明文を更新した
- 固定値、画面、保存Key、Target設定、CI保証が変わった場合はREADMEを同じPRで更新した

## プライバシー概要

プライバシーポリシー・利用規約の本文はポートフォリオサイトで管理し、アプリの設定画面から外部ブラウザで開きます。

- プライバシーポリシー: https://hr0101.dev/apps/bustimeapp/privacy/
- 利用規約: https://hr0101.dev/apps/bustimeapp/terms/
- ページのソース: `/Users/Rhara/portfolio_site/src/app/apps/bustimeapp/{privacy,terms}/page.tsx`

公開時は `portfolio_site` の静的ビルドを既存のS3・CloudFrontへ反映し、両URLがHTTP 200で本文を表示することを確認してください。App Store ConnectのプライバシーポリシーURLにも同じURLを設定します。

| 項目 | 扱い |
| --- | --- |
| トラッキング | なし |
| 収集データ | アプリ本体の Privacy Manifest で API 接続ログに関する診断データと、アプリ内問い合わせのユーザー入力コンテンツを申告 |
| お問い合わせ | 匿名で Cloudflare Workers へ送信し D1 保存・通知（氏名、メールアドレス、現在地、端末識別子は非送信） |
| 位置情報 | 最寄り停留所と経路の端末内選択に使用 |
| 天気 | 海浜幕張駅の固定座標でOpen-Meteoへ問い合わせ |
| 経路設定・時刻表の共有 | App Group 内の UserDefaults と検証済み時刻表ファイル |
| 診断 | MetricKitの受信件数を端末の統合ログへ記録。外部転送なし |
