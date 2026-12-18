# 多國語言命名與 UI 排版規範

本文件是《鋼鐵獸魂：Zi紀元》新增或修改機體、技能、武裝、關卡與介面文字時的共同規範。遊戲支援以下五種語言：`zh_TW`、`zh_CN`、`en`、`ja`、`ko`。

## 翻譯資料來源

所有可見遊戲文字統一維護於 `data/translations.csv`。CSV 標頭固定為：

```text
keys,zh_TW,zh_CN,en,ja,ko
```

每一列使用穩定的翻譯 key。程式透過 `I18n.t()` 或 `UiKit.T()` 讀取文字，不直接在 UI 中複製同一段多國語言字串。新增或修改 CSV 後，必須重新產生並保留下列 Godot 翻譯資源：

- `data/translations.zh_TW.translation`
- `data/translations.zh_CN.translation`
- `data/translations.en.translation`
- `data/translations.ja.translation`
- `data/translations.ko.translation`

五個 `.translation` 檔案必須持續登記於 `project.godot` 的 `[internationalization] locale/translations`。若資料格式或產生流程變更，需同步檢查 CSV、產生檔與 `project.godot` 登記內容。

### Key 命名

- 遊戲標題與介面文案沿用穩定的原文 key，或使用具領域意義的分組 key，例如 `unit.tiger`、`skill.twinfang_rift`、`stage.u1.name`。
- 機體、技能、武裝、地形與關卡名稱應優先使用 `unit.*`、`skill.*`、`item.*`、`terrain.*`、`stage.*` 等分組。
- 需要插值的文字使用 `{n}`、`{i}`、`{r}` 等明確 token。五種語言都必須保留相同 token，不能只在單一語言中加入或刪除。
- 不把 UI 尺寸、換行符號或語言判斷寫入翻譯值。換行與版面由控制項的自動換行設定處理。

## 五國語言命名風格

| 語言 | 命名標準 |
| --- | --- |
| `zh_TW` | 使用自然、清楚的繁體中文。保留機甲戰棋的熱血感，但避免過度堆疊形容詞與不必要符號。 |
| `zh_CN` | 使用符合簡中戰棋玩家習慣的詞彙。採用自然的遊戲用語，避免逐字替換繁中或生硬機翻。 |
| `en` | 使用美式機甲動畫風格，接近 Zoids 類型的簡潔、強力命名。優先使用短詞與易讀的動詞或名詞，並控制按鈕、卡片與 HUD 的字串長度。例：`Twinfang Rex`、`Twinfang Rift`。 |
| `ja` | 使用熱血機甲戰棋風格。機體與技能優先採用霸氣日文漢字，必要時使用「漢字＋片假名」組合，避免平淡直譯。例：`双牙猟王`、`双牙裂界`。 |
| `ko` | 使用韓國戰棋玩家熟悉的自然遊戲用語。保留機甲與戰術辨識度，避免機械式逐字翻譯與過長句子。 |

新增專有名詞時，五個欄位都必須完成。英文與日文的風格修訂也要同步回填 CSV，不得只改某一個 `.translation` 產物。

## UI 置中與版面規範

所有多國語言 UI 元件都要以「可變長度文字」設計。適用對象包含標題畫面、指揮中心、語言切換按鈕、戰鬥 HUD、Label、Button、RichTextLabel、卡片標籤、彈窗提示與結果畫面。

### 文字控制項

- `Label` 的 `horizontal_alignment` 固定為 `HORIZONTAL_ALIGNMENT_CENTER`。
- `Label` 的 `vertical_alignment` 固定為 `VERTICAL_ALIGNMENT_CENTER`。
- `Button` 的 `alignment` 固定為 `HORIZONTAL_ALIGNMENT_CENTER`。Godot Button 的文字垂直位置由按鈕內容區塊垂直置中；按鈕不得用手動左上角偏移模擬垂直對齊。
- `RichTextLabel` 的水平與垂直對齊都固定為置中，並使用 `TextServer.AUTOWRAP_ARBITRARY` 以支援中日韓文字斷行。
- 可換行的 `Label` 使用 `TextServer.AUTOWRAP_ARBITRARY`。長句不以固定空格或人工分行維持版面。
- 文字控制項應使用可用寬度。共享工廠建立的 Label 允許水平延展，讓文字在容器變寬或翻譯變長時仍保持幾何中心。
- 按鈕、卡片與彈窗應開啟自動換行。若字串仍可能超出高度，應增加控制項最小高度或降低該元件的字級，不得讓文字超出外框。

### 容器與卡片

- `VBoxContainer` 的縱向內容需要置中時，設定 `alignment = BoxContainer.ALIGNMENT_CENTER`。
- 卡片內的圖示、標題與說明使用置中的 VBoxContainer；卡片本身需保留足夠的最小寬度與高度。
- 語言切換按鈕使用固定且足夠的最小寬度。按鈕文字變長時允許換行，不以左對齊或負的 position offset 修正。
- 彈窗的標題、正文、提示與操作列都要置中。正文使用自動換行，操作列使用等寬或可延展按鈕。
- HUD 的標題列、回合資訊、目標文字、操作按鈕與事件紀錄需在各自容器內保持中心線一致。棋盤座標、滑鼠命中區與戰鬥數值不得因文字排版修正而改變。
- 不使用手動 `position` 偏移、負 margin 或語言專用座標來補償文字寬度。需要不同語言的版面空間時，調整容器尺寸、最小高度或字級。

目前共享規則集中於 `scripts/ui/ui_kit.gd`，其他 UI 工廠也必須遵循相同設定。直接建立 `Label`、`Button` 或 `RichTextLabel` 時，建立後立即套用本節的對齊與換行屬性。

## 語言切換與字型

遊戲啟動時優先使用 `SaveStore` 儲存的語言偏好。若尚未手動選擇，Web 使用 `navigator.language`，其他環境使用 `OS.get_locale()` 備援。語系對應如下：

- `zh-TW`、`zh-HK`、`zh-Hant` → `zh_TW`
- 其他 `zh` → `zh_CN`
- `ja` → `ja`
- `ko` → `ko`
- 其他語系 → `en`

切換語言時呼叫 `TranslationServer.set_locale()`，並將選擇寫回 `SaveStore`。標題畫面與指揮中心右上角都提供語言切換按鈕。動態建立的 UI 必須經由 `tr()`、`I18n.t()` 或 `UiKit.T()` 取得文字，切換後重新建立或更新文字控制項。

主要字型與 fallback 必須涵蓋繁中、簡中、日文漢字與假名、韓文及 ASCII。新增字型或字型資源時保留相應授權檔，並確認 Web 匯出可載入完整字型鏈。

## 每次翻譯變更的檢查

完成任何翻譯或文字排版修改後，依序執行：

```bash
npm run check
git diff --check
```

`npm run check` 必須確認：

- `missingGlyphs: 0`
- `fontBindings errors: 0`
- 現有 Godot headless 測試通過
- 翻譯資源能正常載入

完成程式修改後，再執行一次 Preview 建置與狀態檢查。Preview 驗證只確認目前版本能啟動與渲染，不代表正式發布；除非另有授權，不執行 Publish。

## 2026-12-15 全域補齊規則

所有玩家可見文字都必須經過 `UiKit.T()`／`I18n.t()`，包括標題、指揮中心卡片、副標、資源列、戰役準備、戰鬥 HUD、技能與裝備說明、事件浮字、結果畫面，以及 `data/story_dialogues.json` 的角色名與對話。`GameData` 內的名稱、摘要、目標、提示、地形、技能、裝備與套裝效果只能透過顯示輔助方法輸出，不得在 UI 直接讀取原始中文欄位。

劇情對話使用 `data/translations.csv` 的穩定原文鍵，日文需維持超級機器人／獸機動畫的熱血語氣；英文需短句化、保留機甲戰棋節奏；簡中與韓文需使用玩家熟悉的戰棋術語。對話框固定啟用 `TextServer.AUTOWRAP_ARBITRARY`，並保留可延展寬度；說話者列、對話正文與提示列皆須水平及垂直置中。

### 每次變更的驗收清單

1. 搜尋 `.gd`、`.tscn`、`data/*.json` 與 `data/translations.csv`，確認新增的顯示文字具有翻譯鍵。
2. 確認 `Label` 使用 `HORIZONTAL_ALIGNMENT_CENTER` 與 `VERTICAL_ALIGNMENT_CENTER`；`Button` 使用置中、任意字元自動換行，長標題需使用安全寬度或依語系縮放。
3. 確認 5 語言鍵值完整、格式化 placeholder 完整一致，並執行 `npm run check`、Godot headless 檢查與 `git diff --check`。
4. 只在檢查通過後執行 `npm run preview:build`，再以 `npm run preview:status` 確認 `phase: ready` 與 `buildPhase: ready`，並驗證 Preview HTTP 回應為 200。

## 架構說明（2026-12-15 修復後確認）

- 本專案實際入口為 `I18n.t()`／`UiKit.T()`：先查 Godot `TranslationServer`（`.translation` 資源），再查 runtime 載入的 `data/translations.csv` catalog，最後 fallback 到 legacy JSON。`tr()` 只會查 TranslationServer，無法涵蓋 CSV catalog 與 `{token}` 插值，因此**不要**為了規格文字把全部呼叫改成 `tr()`；新文字一律走 `I18n.t()`／`UiKit.T()` 並在 CSV 補五語列。
- Web 匯出必須在 `export_presets.cfg` 的 `include_filter` 包含 `data/*.csv,data/*.json`，否則匯出包缺少 runtime catalog 與劇情 JSON，會出現「編輯器正常、匯出後大量繁中」的問題。
- `tools/complete_localization.py` 歷史版本曾因 tuple 少簡中欄造成 CSV 語言錯位；現版以五欄 tuple 修復，且不得覆寫既有劇情翻譯。執行後務必跑 `tools/check_localization.py` 與 `tools/audit_localization.py`。
- `npm run check` = `check_localization.py` + Manus `verify.mjs`（需 Manus runtime）。在本機非 Manus 環境，verify 可能因 runtime 缺失失敗；此時以 check_localization、audit_localization、字型 codepoint 覆蓋審計與 Godot headless test suite 作為替代驗證，並在回報中區分兩者結果，不得假裝 verify 通過。
- 標題畫面主標題使用安全滿版寬度（40..1240）置中，en/ko 字級 46px、其餘 88px，`clip_text = false`，確保單行完整不裁切。
