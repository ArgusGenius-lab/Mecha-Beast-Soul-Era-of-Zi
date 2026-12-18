# 《鋼鐵獸魂：Zi紀元》每日製作紀錄

本文件集中記錄專案從初始腳手架、核心玩法、美術與介面調整、多語系修復、Web 發布，到 GitHub 交接的完整歷程。後續製作紀錄請繼續追加在本文件，不另開分散版本。

## 專案基本資料

- **遊戲名稱：**《鋼鐵獸魂：Zi紀元》
- **英文名稱：** Steel Beast Soul: Era of Zi
- **引擎：** Godot 4.7.2
- **平台：** Web / HTML5
- **主要玩法：** 類戰棋戰鬥、動物機甲、合體與合成、關卡推進
- **正式發布網址：** https://fusetactics-gpqcae9p.manus.game
- **GitHub 儲存庫：** https://github.com/ArgusGenius-lab/Mecha-Beast-Soul-Era-of-Zi
- **主要分支：** `main`

## 2026-11-29｜建立專案腳手架

建立 Godot 遊戲初始專案與基本 Web 遊戲結構。完成專案設定、初始場景、腳本目錄、資產目錄與基本建置流程。

初始架構包含標題畫面、營地／基地畫面、戰鬥畫面、遊戲資料層與 Web 匯出設定，作為後續戰棋、合體、合成與多語系功能的基礎。

Git 提交：`f34ac01` — `Initial project scaffold`

## 2026-11-30｜完成第一版 Fusion Tactics 遊戲框架

完成第一版 Fusion Tactics 遊戲流程，建立從標題畫面進入遊戲、準備戰鬥、進入關卡與結算的基本循環。

初步加入動物機甲、敵方單位、戰鬥棋盤、機體資料與合體玩法方向。

Git 提交：`6c36c36` — `Release Fusion Tactics game`

## 2026-12-01｜修正 Godot Web 預覽輸入與畫布縮放

修正 Godot Web Preview 的畫布輸入縮放問題，處理瀏覽器畫面比例與滑鼠／觸控座標不一致造成的點擊偏移。

同步確認 Web 預覽可以啟動，並改善不同瀏覽器視窗尺寸下的操作穩定性。

Git 提交：`a5bf08a` — `Fix Godot Web preview canvas input scaling`

## 2026-12-03｜建立 45 度戰棋棋盤與機體佔格系統

完成 45 度菱形棋盤模板，加入小型與大型動物機甲的不同佔格規格。基礎方向為小型機甲使用 1×1 或 2×2 佔格，大型機甲可使用更大的 footprint，並在移動、選取、攻擊範圍與碰撞判定中維持一致。

同步處理 45 度平台、機體比例、棋盤格定位與戰鬥操作的基礎結構。

Git 提交：`525c22f` — `完成45度菱形棋盤與1x1/2x2機體系統`

## 2026-12-03｜鎖定動物機甲美術方向與 16:9 畫面規範

確立專案的動物機甲美術方向，參考熱血機甲動畫與獸型機械設計，但建立專案自身的深藍科幻、橘／青能源光與機械獸輪廓語言。

鎖定 16:9 遊戲畫面比例，避免 Web 預覽在手機或窄視窗中顯示為過度長條。後續 UI、戰鬥棋盤與基地大廳均以此比例作為主要排版基準。

Git 提交：`b095052` — `鎖定動物機甲美術風格與16比9畫面規範`

## 2026-12-04｜改用正面 2D 平面棋盤與地形美術

依照操作回饋，將戰鬥棋盤由難以點擊的 45 度棋盤視覺調整為正面 2D 平面格狀模型。保留機體與平台的立體感，但讓格線、地形圖案、選取框與技能操作回到容易辨識的正面平面。

放大戰鬥格子與點擊區域，改善滑鼠與觸控操作。加入平原、森林、山地、火山、水域、遺跡與晶體等地形圖案，提升地圖辨識度。

Git 提交：`b7530fc` — `完成正面2D平面方格棋盤與地形圖案操作優化`

## 2026-12-04｜統一立體機甲與正面棋盤視覺

整合 45 度立體機甲平台與正面 2D 棋盤，讓機體仍保有立體平台、陣營邊緣光與科幻能源效果，同時讓戰鬥格子保持清楚、可點擊與容易閱讀。

Git 提交：`854aa20` — `統一45度立體機甲與正面2D棋盤視覺`

## 2026-12-04 至 2026-12-05｜第二關水域、浮橋與可變地圖尺寸

針對第二關水域造成部分機體無法通過的問題，加入水域與浮橋相關地圖結構，並調整關卡地形限制。第一關通關獎勵改為具備水陸兩用能力的機體，讓玩家能自然進入第二關，而不會因未取得飛行或水陸適性而卡關。

地圖尺寸由固定 12×9 擴充為可依關卡使用不同尺寸，支援 15×9、18×9 等更寬地圖方向。棋盤渲染、攝影機、機體佔格與點擊判定同步採用自適應處理。

Git 提交：

- `4b52cf6` — `第2關浮橋與可變地圖尺寸基礎`
- `f9ad8a9` — `第2關浮橋與多尺寸自適應棋盤`

## 玩法與系統設計迭代紀錄

### 動物機甲與合體系統

建立烈虎、疾風狼、蒼雷鷹、鐵犀、玄龜、幻狐等基礎機體，以及敵方機械獸。機體資料包含生命值、移動力、攻擊範圍、地形適性、技能與 footprint。

合體方向由早期的機體並排顯示，逐步調整為真正的單位替換邏輯：合體演出完成後，參與合體的基礎機體移除，於主導機體位置生成獨立的新合體單位。雙牙獵王具備獨立名稱、能力值、必殺技、地形適性與專屬立繪，不再以兩台基礎機體相靠顯示。

### 戰鬥演出

加入輕量化 Tween 與粒子演出方向，不改動核心戰鬥數值：

- 第一關前的黑底打字機序幕與青藍粒子。
- 第四關首領登場的畫面震動與紅色警戒閃光。
- 第一關與第三關過關時的橘／青資料光流與核心掠奪提示。
- 第五關通關時的青藍勝利光柱與感謝視窗。
- 合體時的能量收束、合體完成圖與新機體登場效果。

### 指揮中心與基地大廳

建立 ZI 基地指揮中心作為遊戲主大廳。戰役準備、合成爐、圖鑑與出擊入口集中在基地大廳中，並預留線上 PVP 與獨立 AI 挑戰模式的擴充位置。

修正基地功能卡片辨識度不足、預留卡片造成的版面混亂、按鈕文字置中與長文字折行問題。資源列、功能卡片、藍圖說明與語言切換按鈕均接入即時刷新流程。

### 合成爐與道具資料

建立合成爐介面與配方資料，涵蓋材料、裝備、魂石、配方產物與隱藏配方。資料層統一使用翻譯 key，並修正切換語系時資源名稱、道具名稱、配方名稱與說明未刷新問題。

### 通訊頭像與視覺資產

加入三張通訊頭像：指揮官、副官與不明 AI。同步加入基地、戰鬥、結算、標題背景、合體徽章、機體、地形、裝備、材料、魂石與 UI 圖示。

素材來源與資產清單同步記錄於 `assets.lock.json` 與 `asset-provenance.json`。

## 2026-12-06｜目前版本正式發布與 Web 打包

完成目前版本的 Web 建置與發布流程。正式版本 commit：`cb1674cc04ede1413f268adbf7239bfcbe63f296`。

已產生可上傳 itch.io 的 HTML5 壓縮檔，包含根目錄 `index.html`、`.pck`、`.wasm`、`.js` 與必要執行檔：

- [steel-beast-soul-zi-era-cb1674cc-web.zip](/home/ubuntu/fusetactics/steel-beast-soul-zi-era-cb1674cc-web.zip)

## 2026-12-07 至 2026-12-12｜多語系系統與介面防漏修復

建立五國語言 runtime 系統：繁體中文 `zh_TW`、簡體中文 `zh_CN`、英文 `en`、日文 `ja`、韓文 `ko`。

完成項目包括：

- 建立 `data/translations.csv`，統一維護五語翻譯。
- 產生並註冊五種 `.translation` 資源。
- 加入瀏覽器語言自動偵測與手動切換。
- 將 SaveStore 的語言偏好接入 runtime。
- 在標題畫面與指揮中心加入語言切換按鈕。
- 修正主字型與 CJK fallback，支援繁中、簡中、日文、韓文與 ASCII。
- 統一 Button、Label、RichTextLabel 的水平與垂直置中。
- 修正長英文、日文、韓文標題的裁切、折行與按鈕寬度。
- 將戰役準備、戰鬥 HUD、作戰簡報、Tips、Controls、劇情對話與基地大廳全部改為翻譯 key。
- 修正場景 `.tscn` 預設文字、Dictionary、Array、JSON 與字串拼接造成的 runtime 殘留繁中。
- 修正非繁中語系進入戰鬥後被錯誤降回英文的二分法判斷。
- 修正 `ui.xxx` 原始 key 直接顯示在畫面的問題。
- 修正 CSV 語言欄位錯位，避免日文顯示韓文、簡中顯示英文、英文顯示日文。
- 補齊 Forge 資源、材料、裝備、魂石、配方產物與描述。
- 將劇情 JSON 的說話者名稱與全部對話段落接回五語 CSV。

同步建立多語系規範文件：[docs/localization-style.md](/home/ubuntu/fusetactics/docs/localization-style.md)。

## 2026-12-13｜專有名詞風格微調與正式候選版本

更新五語系專有名詞風格：

- 英文遊戲標題：`Steel Beast Soul: Era of Zi`
- 日文遊戲標題：`鋼鉄獣魂：Ziの時代`
- 雙牙獵王英文：`Twinfang Rex`
- 雙牙獵王日文：`双牙猟王`
- 雙牙裂界英文：`Twinfang Rift`
- 雙牙裂界日文：`双牙裂界`

烈虎、疾風狼、蒼雷鷹、鐵犀、玄龜、幻狐與敵方機體同步採用簡潔有力的機械動物英文命名。日文採用熱血漢字與片假名風格。基礎技能名稱同步潤飾。

驗證結果：

- `npm run check` 通過。
- `fontBindings.errors: 0`。
- `missingGlyphs: 0`。
- Godot headless 通過 508 checks。
- `git diff --check` 通過。
- Preview generation：`036a4aa841061e2b2bda7e54a21b6e899010130ba60da3aba962ea1eab2b1ad0`。
- Preview buildId：`cbce3ec03bfbad48c22f893ddbeaf0f1`。
- Preview 狀態：ready。

正式候選版本：`11e3c48ed9d11c944fcb7644126ddc24bcdc098e`。

既有正式網址維持：`https://fusetactics-gpqcae9p.manus.game`。

## 2026-12-13｜itch.io 宣傳素材

完成 itch.io 商店首頁宣傳素材，沿用專案深藍科幻能源戰場、橘／青雙色能源與合體機體風格。

演出內容包含烈虎與疾風狼對峙、中央能量收束、雙牙獵王登場與必殺特效。完成輸出：

- [marketing/itch_cover.gif](/home/ubuntu/fusetactics/marketing/itch_cover.gif)
- [marketing/itch_cover.png](/home/ubuntu/fusetactics/marketing/itch_cover.png)

規格為 630×500 px，GIF 控制在 itch.io 網頁載入可接受的大小範圍內。

## 2026-12-15｜多語系 runtime 全盤修復與 Godot 原始碼交接包

本輪集中修正四類執行期多語系問題：

1. 重新對齊 CommandCenter 說明與藍圖文字的 CSV 欄位。
2. 補齊 Forge 資源、材料、裝備、魂石與配方產物的 `item.*` 翻譯。
3. 將 `data/story_dialogues.json` 的說話者與全部劇情段落接回五語 CSV。
4. 將戰鬥 HUD 與 Mission Briefing 的關卡標題、目標前綴、Tips、Controls 與說明按鈕改為穩定翻譯 key。

戰鬥簡報現在使用 `ui.stage_title`、`ui.objective` 與 `stage.<id>.tip.<n>`，不再直接顯示原始繁中資料。

驗證結果：

- `npm run check` 通過。
- `localization rows=472`。
- `hardcodedCjk=0`。
- `missingKeys=0`。
- `missingGlyphs=0`。
- `fontBindings.errors=0`。
- Godot headless 匯入通過。
- `git diff --check` 通過。
- runtime smoke 已確認 `en`、`ja`、`zh_CN`、`ko` 的道具名稱、開場劇情與作戰目標均回傳對應語言。
- Preview generation：`4de1ebc279cf4a70b9fb39e882357b1090c78b94154e5073177ed54e7cd5cf51`。
- Preview buildId：`97c2c4b0d7e66fd0ed01dabb9eb9ab22`。
- Preview 狀態：ready，HTTP 200。

已建立完整 Godot 原始碼交接包：[steel-beast-soul-zi-era-godot-source.zip](/home/ubuntu/fusetactics/steel-beast-soul-zi-era-godot-source.zip)。

ZIP 根目錄包含 `project.godot`，並包含 `.gd`、`.tscn`、CSV／JSON、多語 translation resources、圖片、音效與設定檔。已排除 `.godot/`、`build/`、`dist/`、`site/` 與 `.git/`。

## 2026-12-15｜完整專案初始化與 GitHub 推送

整理 Git 追蹤規則，移除原本會忽略 `assets` 圖片、音效與字型的規則，確保完整遊戲素材納入 Git。保留以下排除項目：

- `.godot/`
- `build/`
- `dist/`
- `site/`
- `node_modules/`
- Manus 暫存／日誌
- Web export ZIP 與 Godot 原始碼交接 ZIP

提交前完成憑證掃描，確認沒有 GitHub Token、私鑰或其他 secrets 進入提交。

建立完整專案提交：`ada40279099d694f05fd2f3ed0bfc944843b2a6b`。

提交包含 116 個檔案，包含程式碼、場景、多語系資源、遊戲素材、字型、工具、文件與 itch.io 宣傳素材。隨後推送至私人 GitHub 儲存庫：

- [ArgusGenius-lab/Mecha-Beast-Soul-Era-of-Zi](https://github.com/ArgusGenius-lab/Mecha-Beast-Soul-Era-of-Zi)
- 分支：`main`
- 遠端 SHA：`ada40279099d694f05fd2f3ed0bfc944843b2a6b`
- 遠端與本地 SHA 已核對一致。
- 儲存庫狀態：Private。

推送過程沒有把 Token 寫入 Git remote、commit、專案檔案或日誌。

## 2026-12-18｜整合完整製作紀錄

將早期玩法、美術、棋盤、地圖、合體、基地大廳、合成爐、戰鬥演出、發布、多語系、宣傳素材、交接 ZIP 與 GitHub 推送集中整理到本文件。

後續新增內容請以日期為標題，記錄以下項目：

- 本日完成的功能與修改檔案。
- 測試與驗證結果。
- Preview 或正式發布資訊。
- 新增的資產、文件與下載檔案。
- 尚未完成或預留的後續工作。

## 目前可交接內容

- Godot 原始碼交接包：[steel-beast-soul-zi-era-godot-source.zip](/home/ubuntu/fusetactics/steel-beast-soul-zi-era-godot-source.zip)
- itch.io Web export：[steel-beast-soul-zi-era-cb1674cc-web.zip](/home/ubuntu/fusetactics/steel-beast-soul-zi-era-cb1674cc-web.zip)
- itch.io 動態宣傳封面：[marketing/itch_cover.gif](/home/ubuntu/fusetactics/marketing/itch_cover.gif)
- itch.io 靜態主視覺：[marketing/itch_cover.png](/home/ubuntu/fusetactics/marketing/itch_cover.png)
- GitHub：[Mecha-Beast-Soul-Era-of-Zi](https://github.com/ArgusGenius-lab/Mecha-Beast-Soul-Era-of-Zi)
