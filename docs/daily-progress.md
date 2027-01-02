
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

## 2026-12-18｜合體重複檢查（只檢查、未刪除）
- 基礎機體 6 台：烈虎、疾風狼、蒼雷鷹、鐵犀、玄龜、幻狐。專屬合體 32 種（雙機 15／三機 13／四機 4），組合 key、名稱、立繪 art、主技能皆無完全重複。
- 覆蓋率：雙機 15/15 全滿、三機 13/20、四機 4/15；未定義三機 7 組、四機 11 組仍可走泛用合體 spec（無專屬立繪／圖鑑條目）。
- 定位相近但非重複：三機水系飛行 2 種、火系飛行 2 種、地系地面重裝 3 種；四機光系飛行騎士 3 種。結論不建議刪，待 Chen 確認；若要精簡再列候選與存檔／圖鑑影響。

## 2026-12-18｜三大核心調整：分批解鎖／CAS 延後／重刷 AI 進化
- 入隊分批：開局烈虎／疾風狼／蒼雷鷹，玄龜第 5 關、鐵犀第 7 關、幻狐第 9 關開戰前加入；出擊數 3/3/3/3/4/4/5/5/6/6，早期敵軍與 s4/s5/s6/s8 敵方強度（enemy_scale）同步下修。
- 藍圖分階段（32 種）：基礎雙機 8 種（第 1 關首通）、進階雙機 7 種（第 5 關首通）、三機首批 6 種（第 8 關首通，含暴龍皇／猛獁神／三角戰車龍／翼龍王）、三機其餘 7 種（第 10 關首通）、四機 4 種鎖定預告（第 11 關／AI 試煉塔）；圖鑑未解鎖顯示「??? 尚未取得藍圖」，合體選單只顯示已解鎖。舊存檔已通關進度補解鎖不倒退，舊存檔四機保留（legacy_quad）。
- CAS 全部 6 款延後第 11 關／AI 試煉塔：第 7/8/9 關首通改贈核心碎片（shard 5/6/6），劇情與 UI 鎖定預告同步；舊存檔已解鎖 CAS 保留不沒收。
- 重刷 AI 警戒：存檔記錄每關累計通關次數，選關顯示警戒等級；滿 3 次 Lv.1 敵攻防 +15%、首領穿戴玩家未取得 CAS、碎片獎勵 +30%；滿 5 次 Lv.2 攻防 +25%、AI 集火低血／治療／受困友軍、相鄰精英低血黑暗雙機合體（紫紅、每場上限 2 次）、碎片 +60%＋征服者徽章。
- 五語 rows=850、hardcodedCjk=0、missingKeys=0、missingGlyphs=0；Godot test PASS 2041（新增 _test_pacing）。npm check 後段需 GAME_RUNTIME 本機不可跑。

## 2026-12-18 晚間：四機人型改鋼彈式機甲、神話風保留給 5 機
- Chen 定案：原四機神話風設計保留給未來 5 機超合體神話機體（圖鑑 ??? 藍圖預告、docs/visual-style.md 記錄）；四機（四象聖騎士／蒼穹天騎士／創世聖騎士／深淵龍騎戰神）重設計為鋼彈式人型機甲（天線頭、胸甲核心、肩甲裙甲、背包光翼、手持武器，原創不複製），4 張 512 透明 PNG 同檔名覆蓋待上傳 assets/。
- 檢查：五語 858 列零漏翻、missingGlyphs=0、Godot test PASS 2041。
- 追加防護：repo LICENSE 版權聲明、標題畫面版權署名五語、assets.lock 四機立繪雜湊更新、匯出包作者/版本標記；5 機神話形態不入圖鑑，僅 docs 內部記錄。

## 2026-12-18 20:44 立繪複查與發布定案
- GitHub 遠端比對：assets/ai/ 有 27 張最新版＋雙牙獵王；assets/ 仍舊版 25 張且缺新增 6 種；4 張新增三機（暴龍皇／猛獁神／三角戰車龍／翼龍王）兩處皆缺。已備最終 31 張補傳包傳 assets/。
- Chen 定案：GitHub 做測試，itch.io 公開遊玩爭取贊助（取代不公開建議）。

## 2026-12-18 晚間：版權防護加強
- 追加來源追蹤標記與版本標記，配合 LICENSE 與標題署名；不影響遊玩。
- 檢查：五語 857 列零漏翻、Godot test PASS 2041、Web 匯出驗證通過。

## 2027-01-02｜試煉塔「AI 防火牆破解戰」與艾恩中樞：雙層維度矩陣

本日從 GitHub `main` 最新基準繼續開發，新增三大區試煉塔戰略層：每區 3×3 九宮格節點加 1 個區域守衛，首節點可自由選擇，後續只能從相鄰節點推進；支援三列、三欄與兩條對角線的三連線判定。每個區域維護獨立的節點永久清除、最後節點、Boss 部位削弱、支援節點、AI 警戒與邏輯終端狀態。

已完成的程式整合：

- `Campaign` 新增 `trial_tower` 持久化狀態、`to_dict()`／`from_dict()` 與舊存檔 migration；新增節點可用性、相鄰合法性、三連線、Boss disabled parts、支援、終端與守衛查詢／結算 API。
- 新增 `TrialTowerScreen` 三區 UI、九宮格節點選擇、區域守衛狀態、Boss 削弱摘要、支援節點摘要與語系刷新；戰鬥勝利後才永久清除一般節點，敗戰不會提前消耗。
- `Main` 新增試煉塔路由、節點出擊、守衛節點映射、BattleScreen 啟動與勝利結算返回；修復 `show_command_center()` 第 277 行多餘縮排解析錯誤。
- `BattleScreen`／既有 `BattleState` 完成最小可玩 trial context 接入：HUD log 顯示試煉協議、節點與 Boss 削弱部位，結算資料保留 `trial_context`。
- `CommandCenter` 的 AI 入口改為試煉塔資訊／鎖定提示；`GameData.TRIAL_TOWER` 提供三區協議、九宮格節點與 Boss 部位資料。
- 追加試煉塔五語 CSV 翻譯列，修正 `trial.protocol.element` 的日文欄位錯位，重建五份 `.translation` binary；Web loading shell 改為只使用每次匯出皆存在的 `index.manifest.json`，避免 Preview build 請求不存在的可選 manifest。

驗證結果：

- Godot headless：`[game-generic-tests] PASS: 4091 checks`。
- `git diff --check`：通過。
- localization checker：通過，`rows=1506`、`hardcodedCjk=0`、`missingKeys=0`。
- 完整 `npm run check`：目前未標記為通過；遊戲測試本體已輸出 PASS，但 runtime verifier 仍被 Godot 結束時的既有資源洩漏診斷攔截（58 Canvas texture RIDs、97 shaped text resources、4 font resources、10 resources in use）。未將此結果誤報為完整 check PASS。
- Preview：`npm run preview:build` 成功；generation `94fd1f56464afa4936d9d64b9a5b3a318dbd6f83617b8e7b401514b134304356`、buildId `21ecd56c0458c19c05e5af6aadc8aa1f`，狀態 `ready`。

本輪尚未完整實作的戰鬥層 hooks（刻意保留既有 BattleScreen／BattleState 流程，避免虛報完成）：兩座邏輯終端機實際佔領一回合與協議逆轉、二度超頻及 15% 耐久消耗／逆轉效果翻倍、完整火控／重力／元素協議數值效果、超巨型 Boss 多部位獨立血條與行動順序、每兩回合裝甲頻率切換、三／四機合體與分離強制機制、CAS 反制，以及中繼站／空投補給對後續戰鬥的完整數值掛鉤。戰略層資料與 HUD context 已接入，但上述完整戰鬥 hooks 仍待後續迭代。

Git 狀態：功能 commit `f7fca7a33f5c8decaa4cad6d49aabcd2071c03b8` 已成功推送至私人 GitHub repository 的 `main`；本行紀錄更新將另以追加 commit 同步推送。
