
## 2026-12-13｜多國語言專有名詞風格微調與正式候選版本

本輪潤飾五語系專有名詞：英文遊戲標題改為 `Steel Beast Soul: Era of Zi`，日文改為 `鋼鉄獣魂：Ziの時代`；【雙牙獵王】改為英文 `Twinfang Rex`、日文 `双牙猟王`；【雙牙裂界】改為英文 `Twinfang Rift`、日文 `双牙裂界`。烈虎、疾風狼、蒼雷鷹、鐵犀、玄龜、幻狐與敵方機體採用簡潔霸氣的機械動物英文名稱；日文採用漢字＋片假名的熱血命名。同步更新基礎技能英文／日文名稱。

驗證結果：`npm run check` 通過，`fontBindings.errors: 0`、`missingGlyphs: 0`；Godot headless 通過 508 checks；`git diff --check` 通過。Preview 已更新為 generation `036a4aa841061e2b2bda7e54a21b6e899010130ba60da3aba962ea1eab2b1ad0`、buildId `cbce3ec03bfbad48c22f893ddbeaf0f1`，狀態 ready。

正式候選版本已保存並推送至 canonical main：commit `11e3c48ed9d11c944fcb7644126ddc24bcdc098e`，snapshot `sha256:ad19b92a2dc52ec0d604e6827ef9c7cb0bf0457549e0735c90226d7a7ed35306`；平台 readback 顯示 `preparation: ready`、`gamePublishReady: true`。專案既有 `publishing.auto_publish=true`，canonical push 已觸發正式發布流程；正式網址維持 `https://fusetactics-gpqcae9p.manus.game`，發布結果由 Dashboard／平台流程回報。

已產生 itch.io HTML5 打包檔：[steel-beast-soul-zi-era-11e3c48-web.zip](/home/ubuntu/fusetactics/steel-beast-soul-zi-era-11e3c48-web.zip)。ZIP 根目錄包含 `index.html`、`index.pck`、`index.wasm`、`index.js` 與必要 Web 執行檔；檔案 SHA256：`8affdee52f0f78dbd5e8616b557b387f8936e82f5a78b6904ee6dc5fbaf71f56`。

## 2026-12-15｜多語系 runtime 全盤修復與 Godot 交接包

本輪修正四類執行期多語系問題：重新對齊 CommandCenter 說明與藍圖文字的 CSV 欄位；補齊 Forge 資源、材料、裝備、魂石與配方產物的 `item.*` 翻譯；將 `data/story_dialogues.json` 的說話者與全部劇情段落接回五語 CSV；並將戰鬥 HUD／Mission Briefing 的關卡標題、目標前綴、Tips、Controls 與說明按鈕改為穩定翻譯 key。戰鬥簡報現在使用 `ui.stage_title`、`ui.objective` 與 `stage.<id>.tip.<n>`，不再直接顯示原始繁中資料。

驗證結果：`npm run check` 通過，`localization rows=472`、`hardcodedCjk=0`、`missingKeys=0`、`missingGlyphs=0`、`fontBindings.errors=0`；Godot headless 匯入與 `git diff --check` 通過。runtime smoke 已確認 en、ja、zh_CN、ko 的道具名稱、開場劇情與作戰目標均回傳對應語言。Preview build generation `4de1ebc279cf4a70b9fb39e882357b1090c78b94154e5073177ed54e7cd5cf51`、buildId `97c2c4b0d7e66fd0ed01dabb9eb9ab22`，狀態 ready，HTTP 200。

已建立 Godot 原始碼交接包：[steel-beast-soul-zi-era-godot-source.zip](/home/ubuntu/fusetactics/steel-beast-soul-zi-era-godot-source.zip)。ZIP 根目錄包含 `project.godot`，包含完整 `.gd`、`.tscn`、CSV／JSON、多語 translation resources、圖片、音效與設定；排除 `.godot/`、`build/`、`dist/`、`site/` 與 `.git/`。檔案大小 82,964,701 bytes，SHA256 `8771e07f96983e847753f5d94ed02f3eb085a4a2843bde38236f1b30e99b5428`。

## 2026-12-18｜三機史前巨獸／四機人型騎士重新設計（本地完成、未推送）

Chen 定案形態分類：二機＝獸型進化、三機＝史前巨獸、四機＝人型騎士。舊 9 種三機與舊 2 種四機重新設計替代，保留合體 key/id、組合、技能與數值，只換名稱／形態定位／立繪（同檔名覆蓋、`art_path` 不變）：

- 三機（機械史前巨獸）：天翔獸王→劍齒天翔虎皇（機械劍齒虎）、玄炎山嶽→熔岩甲龍皇（機械甲龍）、嵐光神獸→始祖光翼鳥皇（機械始祖鳥）、蒼嶽狼王→太古恐狼皇（機械恐狼）、聖潮天翼→海翼蛇頸龍皇（機械蛇頸龍）、紅蓮聖雀→紅蓮小盜龍皇（機械小盜龍）、霧牙獵王→霧牙巨鬣獸皇（機械巨鬣獸）、天雷炎壘→天雷棘龍皇（機械棘龍）、嵐潮天狼→嵐潮巨鯊皇（機械巨齒鯊）。
- 四機（人型騎士）：四象獸神→Zi・四象聖騎士、蒼穹獸神→Zi・蒼穹天騎士。
- 資料驅動：`FUSIONS` 32 種全加 `form` 欄位（`beast_evolution`／`prehistoric`／`humanoid`，含新 4 三機與新 2 四機），`GameData.form_for_count()`／`fusion_form()` 輔助函式，生成式合體 spec 與 `BattleUnit.form` 同步；role 全三／四機加「史前巨獸・／人型騎士・」前綴，emblem 適度更新。圖鑑標題改為「雙機合體・獸型進化／三機合體・史前巨獸／四機合體・人型騎士」；無專屬名泛稱改為「史前巨獸・{element}」與「究極騎士」。
- 五語：`data/translations.csv` 對應 `fusion.*` 名稱與 `.role`、技能 desc 提及舊名、劇情（第 10 關圖鑑解鎖台詞）、關卡提示與圖鑑提示全數同步改名（英美式機甲、日熱血漢字、簡／韓在地化）；全域搜尋舊名零殘留（程式／翻譯／劇情／測試／立繪規格）。順修既有 bug：`unit.hyena/scorpion/bear/croc` 繁中值原為 key 本身。翻譯 binary 資源已重建（`tools/build_translations.gd`，含 `data/translations/` 副本同步）。
- 專屬特效（與二機不同、依 `fusion_tier`／`form` 判定而非個別名單）：合體演出三機大地撼動（1.65 秒、地面裂紋、塵土衝擊波）／四機全屏大頁面 cut-in（2.0 秒、光翼光環、星塵）；大絕招 cut-in 三機能量裂紋＋2.5 倍粗光束、四機星海流光＋0.12 秒黑白 Impact Frame。形狀特效同步：無 gameplay `shape` 的重設計三／四機大絕招新增純視覺戰場形狀演出（目標格＋aoe 十字鄰格，不動技能數值），有 shape 的頂級技能維持精確形狀格。
- 測試補強：三機全 `prehistoric`、四機全 `humanoid`、二機全 `beast_evolution`（15／13／4）、11 種新名鍵存在且名稱正確、全部 32 種 FX tier 分派／大絕招 extras／形狀特效涵蓋。截圖驗證（Xvfb capture）：劍齒天翔虎皇大絕招 cut-in（裂紋＋橫幅）與 Zi・四象聖騎士四機合體全屏頁面。
- 驗證結果：`check_localization` rows=829、hardcodedCjk=0、missingKeys=0；字型覆蓋 chars=2318、missingGlyphs=0；Godot test PASS 2049 checks。
- 狀態：本地工作樹完成，**未推送 GitHub、未合併 main、未部署 Pages**；11 張重設計立繪待同檔名覆蓋（規格見 `docs/fusion-art-spec.md`，狀態標「待重製」）。

### 製作紀錄慣例（2026-12-18 起）

今後每次工作完成後，都要在本檔追加當日條目（做了什麼、檢查數字、狀態：本地／已合併／已部署、待辦），並同步更新進度總覽 `鋼鐵獸魂_Zi紀元_製作進度總覽-2026-12-15至18.md`；未上線的內容必須明標，避免誤稱已發布。
