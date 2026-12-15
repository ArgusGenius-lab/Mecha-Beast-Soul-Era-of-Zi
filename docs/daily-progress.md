
## 2026-12-13｜多國語言專有名詞風格微調與正式候選版本

本輪潤飾五語系專有名詞：英文遊戲標題改為 `Steel Beast Soul: Era of Zi`，日文改為 `鋼鉄獣魂：Ziの時代`；【雙牙獵王】改為英文 `Twinfang Rex`、日文 `双牙猟王`；【雙牙裂界】改為英文 `Twinfang Rift`、日文 `双牙裂界`。烈虎、疾風狼、蒼雷鷹、鐵犀、玄龜、幻狐與敵方機體採用簡潔霸氣的機械動物英文名稱；日文採用漢字＋片假名的熱血命名。同步更新基礎技能英文／日文名稱。

驗證結果：`npm run check` 通過，`fontBindings.errors: 0`、`missingGlyphs: 0`；Godot headless 通過 508 checks；`git diff --check` 通過。Preview 已更新為 generation `036a4aa841061e2b2bda7e54a21b6e899010130ba60da3aba962ea1eab2b1ad0`、buildId `cbce3ec03bfbad48c22f893ddbeaf0f1`，狀態 ready。

正式候選版本已保存並推送至 canonical main：commit `11e3c48ed9d11c944fcb7644126ddc24bcdc098e`，snapshot `sha256:ad19b92a2dc52ec0d604e6827ef9c7cb0bf0457549e0735c90226d7a7ed35306`；平台 readback 顯示 `preparation: ready`、`gamePublishReady: true`。專案既有 `publishing.auto_publish=true`，canonical push 已觸發正式發布流程；正式網址維持 `https://fusetactics-gpqcae9p.manus.game`，發布結果由 Dashboard／平台流程回報。

已產生 itch.io HTML5 打包檔：[steel-beast-soul-zi-era-11e3c48-web.zip](/home/ubuntu/fusetactics/steel-beast-soul-zi-era-11e3c48-web.zip)。ZIP 根目錄包含 `index.html`、`index.pck`、`index.wasm`、`index.js` 與必要 Web 執行檔；檔案 SHA256：`8affdee52f0f78dbd5e8616b557b387f8936e82f5a78b6904ee6dc5fbaf71f56`。

## 2026-12-15｜多語系 runtime 全盤修復與 Godot 交接包

本輪修正四類執行期多語系問題：重新對齊 CommandCenter 說明與藍圖文字的 CSV 欄位；補齊 Forge 資源、材料、裝備、魂石與配方產物的 `item.*` 翻譯；將 `data/story_dialogues.json` 的說話者與全部劇情段落接回五語 CSV；並將戰鬥 HUD／Mission Briefing 的關卡標題、目標前綴、Tips、Controls 與說明按鈕改為穩定翻譯 key。戰鬥簡報現在使用 `ui.stage_title`、`ui.objective` 與 `stage.<id>.tip.<n>`，不再直接顯示原始繁中資料。

驗證結果：`npm run check` 通過，`localization rows=472`、`hardcodedCjk=0`、`missingKeys=0`、`missingGlyphs=0`、`fontBindings.errors=0`；Godot headless 匯入與 `git diff --check` 通過。runtime smoke 已確認 en、ja、zh_CN、ko 的道具名稱、開場劇情與作戰目標均回傳對應語言。Preview build generation `4de1ebc279cf4a70b9fb39e882357b1090c78b94154e5073177ed54e7cd5cf51`、buildId `97c2c4b0d7e66fd0ed01dabb9eb9ab22`，狀態 ready，HTTP 200。

已建立 Godot 原始碼交接包：[steel-beast-soul-zi-era-godot-source.zip](/home/ubuntu/fusetactics/steel-beast-soul-zi-era-godot-source.zip)。ZIP 根目錄包含 `project.godot`，包含完整 `.gd`、`.tscn`、CSV／JSON、多語 translation resources、圖片、音效與設定；排除 `.godot/`、`build/`、`dist/`、`site/` 與 `.git/`。檔案大小 82,964,701 bytes，SHA256 `8771e07f96983e847753f5d94ed02f3eb085a4a2843bde38236f1b30e99b5428`。
