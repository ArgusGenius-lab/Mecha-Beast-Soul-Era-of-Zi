# 每日製作紀錄

## 2026-12-02｜機體地形適性與作品改名
本日為《鋼鐵獸魂：Zi紀元》加入資料化的機體地形適性：蒼雷鷹可在任何地形格移動與停留，烈虎等陸行機體不能進入水域，玄龜與水域機體則能通過水面；玩家可達格、實際移動與敵方 AI 路徑計算共用同一套規則，並補上對應測試。同時將 Godot 專案、標題畫面、載入頁與分享 metadata 的遊戲名稱統一更新為《鋼鐵獸魂：Zi紀元》。

## 2026-12-03｜45度菱形棋盤與大型機體尺寸
本日將戰鬥棋盤視覺與輸入座標改為45度斜角菱形格，保留地形、標記、區域與選取框的格狀互動；新增機體 footprint 資料，一般機體為1x1，鋼牙鱷王與暴君熊皇等大型首領為2x2，移動邊界、佔位、地形適性、攻擊距離與連攜距離會依大型機體實際佔格計算，並放大大型機體的平台與精靈顯示比例。Godot headless 測試由473項擴充至477項並通過，npm source check、git diff --check 與 preview build 亦通過；最新 Preview generation 為 `9bf099f75ad02f1f1191a021c4de4e654a7fb0939aa8a1ae441deca2ff9e021a`、buildId 為 `b3e4253c4c3b3ecb2131af42bf28fb55`，狀態為 ready。`npm run check -- --pack` 已通過，PCK snapshot 為 `sha256:917330c79c3f05629c14752abbe2251d1453a4c8f776d37374e3385f90c15511`，pack SHA256 為 `sha256:0abe52681e5a39991511343b004b10ace719135775b7617ee508b75f7aeeefc6`；目前敵方 AI 的大型 footprint 成本場仍以 anchor 格為主，地形貼圖也仍是菱形互動上的矩形貼圖，列為後續視覺／AI 精修項目。

同日追加美術定稿：現有的「原創動物機甲 × 高張力動畫戰棋 × 廢墟能源科幻」視覺語言正式鎖定，集中色票、機體輪廓、金屬材質、透明圖資、1×1／2×2 尺寸、合體能量光與新增機型審核條件整理於 `docs/visual-style.md`。比例檢查確認 Godot 與 Preview 畫布都是 1280×720、16:9，沒有被拉伸；偏高的 Preview 容器會上下留深色 letterbox，這是維持正確比例的預期行為，不改成非等比例拉伸。

## 2026-12-03｜正面2D平面方格棋盤與地形圖案
本輪依照操作性需求，保留45度風格參考的深藍能源科幻視覺語言，但將戰鬥棋盤由菱形等角格改回正面2D方格。12×9 地圖採用現有 64×64 地形美術素材完整鋪陳，格線、地形區域、移動／攻擊／技能標記、hover、選取框與大型機體 2×2 footprint 全部改為矩形格；滑鼠逆座標也改成直接以 64px 方格 floor 計算，提升點擊範圍與技能選取穩定性。同步修正機體元素徽章、合體計時、狀態標籤與首領文字的位置，讓它們跟隨平面方格中的機體中心。Godot 編輯器解析檢查通過，`npm run check` 回報 `ok:true`、fontBindings errors 0、missingGlyphs 0，`git diff --check` 通過，Preview build generation `1b19ce54542dd3a9d04b549caa4c10a23c0898e16c42ddbe031d0e3994a39032`、buildId `b6c8ddac8dda31286785c1815b997c95` 並進入 ready；直接執行測試腳本未採用是因其繞過 Godot 專案 Autoload，會出現既有的 `SaveStore` 未註冊訊息，並非本輪棋盤程式錯誤。

## 2026-12-04｜目前版本盤點與預覽啟動確認
今日確認標題畫面可正常啟動，瀏覽器可進入營地／格納庫畫面，Preview 仍為 ready；來源驗證再次回報 `ok:true`、fontBindings errors 0、missingGlyphs 0。瀏覽器畫面中出現的 Canvas fallback 文字是 Godot HTML 殼層的非 Canvas 分支，不代表遊戲畫面載入失敗；實際畫面已成功渲染。瀏覽器驗證期間若外部頁面出現非遊戲指示，將只視為不可信內容，不會採用，也不會影響一般每日進度檢查。

同日追加機甲呈現調整：維持正面2D方格棋盤與矩形點擊判定，機甲則改採45度三分之四立體語言，新增菱形平台頂面、前／右側厚度、落地陰影、陣營色邊緣光與抬升後的機甲視覺中心；2×2 機體會依 footprint 中心顯示，不改變實際移動、攻擊與佔格邏輯。同步將此混合規則正式寫入 `docs/visual-style.md`，作為後續新增機體的統一標準。Preview 實機已進入第一關戰鬥畫面，確認平面地形格、HUD 與立體機甲可同時清楚呈現；Godot 編輯器解析與 `npm run check` 均通過。

## 2026-12-05｜水域防卡關與多尺寸地圖
本輪先處理第2關水域造成陸行隊伍卡關的問題：新增資料化的「能量浮橋」地形，中央路線保留兩格可供所有陸行機體通過的安全通道；深水仍維持水域適性限制，玄龜與蒼雷鷹可以把水域當成捷徑與戰術優勢，而不是讓玩家被迫使用特定機體。第2關作戰簡報同步說明浮橋與水域的用途。

同時完成地圖尺寸基礎與實際關卡示範：戰鬥邊界、地形繪製、棋盤外框與滑鼠格座標改讀每張地圖的實際寬高；第1、2、4關維持12×9，第3關擴充為15×9，第5關擴充為18×9，新增側翼地形與路線。1280×720 左側棋盤區會依寬高自動縮放格子，15×9 與18×9 不會壓到右側操作面板，18×9 會垂直置中；機甲平台、精靈、血條與大 footprint 視覺也同步縮放。

驗證結果：`npm run check` 通過、`npm run check -- --pack` 通過，15×9／18×9 列長與浮橋通行／深水限制測試通過，`git diff --check` 通過；最終 Preview generation 為 `1774403bfc9bafa466897def849ec91c0c4462a0df3a19b08b98bb61dd2c6b18`、buildId 為 `74bdc78767a53c95dbf2eefe1e907a6d`，狀態為 ready。Pack snapshot 為 `sha256:7d4f27fe6fc9b79ac9072d4d3314c0743f0b7081d84bdc3ef950651c6cfb1f87`，pack SHA256 為 `sha256:05aef3bbba92c496df4ec7e5f9f4b7be1fa71493ff5a14f9e18ceef4257733dd`。本輪尚未公開發布；下一步可再做固定核心路線＋seed 變體，而不採完全隨機地圖。

<!-- 後續每天在此追加一段，記錄當日完成的功能、驗證結果與尚待處理事項。 -->

## 2026-12-05｜合體戰鬥演出第一版

本輪新增合體事件的零件 ID 傳遞，並在戰鬥畫面接入可重用的合體演出：零件向共同核心收束、橘／青雙色能量環、粒子爆發、白閃與完成圖淡入，演出期間由既有 `busy`／動畫等待流程鎖定輸入；演出只影響視覺，不改變合體數值、佔格與回合邏輯。三機／四機合體目前也會共用這套收束演出，沒有專屬圖時保留零件合成顯示。

新增第一張專屬合體完成圖 `assets/ai/fusion_twinfang_king.png`，對應烈虎＋疾風狼的雙機合體【雙牙獵王】。圖像為透明 PNG，保留虎狼動物輪廓、硬邊金屬、橘色裝甲、青綠能源導管與共同核心光，並納入 `assets.lock.json`；視覺節奏與完成圖規格同步補入 `docs/visual-style.md`。

## 2026-12-06｜手機分享連結與指揮中心

本日完成 Web loading shell 的行動裝置比例修正，維持 1280×720、16:9 letterbox；窄版直向 viewport 顯示旋轉提示，橫向恢復完整遊戲。另完成 `CommandCenter` 指揮中心 Hub、戰役／格納庫／合成爐／圖鑑入口，以及明確標示尚未具備後端的 AI 挑戰賽與線上 PVP 預留頁，沒有假造網路連線。

同日修正大廳 GridContainer 卡片水平尺寸，並完成第1關招募機體的水陸兩用調整，避免第2關水域造成卡關；主線劇情對話、通訊頭像與 Tween／粒子過場也已接入並完成資產登錄。

## 2026-12-06｜真正獨立合體單位替換

本輪將合體從「保存零件並排繪製」改為真正的單位替換：發動合體後，原參與機體會從 `BattleState.units` 暫時 Despawn，主導機體原 anchor 位置生成全新的獨立 `BattleUnit`。新單位以 `is_fusion_unit`、`fusion_key`、`fusion_art` 與資料化 `GameData.FUSIONS` 描述；烈虎＋疾風狼會生成【雙牙獵王】，使用 `assets/ai/fusion_twinfang_king.png`、1×1／1.25 倍精英比例、水域適性、提升後的 HP／攻擊／防禦／移動／射程，以及專屬必殺【雙牙裂界】。`parts` 僅作為解除合體時的隱藏還原資料，BattleView 不再永久並排繪製基礎機體。

合體單位仍沿用既有正面方格佔格、45 度三分之四平台、陣營邊緣光、血條、選取框與輸入流程；其 `footprint` 會直接參與 `unit_at`、`reachable`、攻擊距離與滑鼠點擊判定。手動分離、回合逾時與玩家合體單位被擊破時，會依原本規則移除新單位並在周圍空格恢復保存的基礎機體；合體演出期間仍由 `busy` 鎖定輸入，完成後選取新單位。

新增 headless 融合測試，明確驗證基礎機體 Despawn、獨立名稱／技能／立繪／數值／footprint／地形適性，以及新單位的點擊、移動、攻擊範圍與攻擊行為。`npm run check`、`npm run check -- --pack`、`git diff --check` 均通過；最新 Preview generation 為 `b1d2d91b721498e688eb88fd37eecaa30b88c1712d890d1bfa65464020417867`、buildId 為 `18dfb43fc7baa164e7a8cebbbc9c3f3a`，狀態為 `ready`。PCK snapshot 為 `sha256:2883438424c237c6d6ee4206c01e5ff723c22eb6e2030bb9622dc7dd3c52e8cb`，pack SHA256 為 `sha256:a31323d8c8ae79f8062c6698880ab6081d0158a063c0ab086193d4d3671f363c`。本輪未公開發布。


最終重建補記：針對最後的敵方融合身份修正重新建置後，Preview generation 為 `cc345ca4ef96cf490d39454501809474558c5e05bdd66d824572e72dfc5fe467`、buildId 為 `64ce1fee03da820325fbca5d17ec970f`，`npm run preview:status` 為 `ready`。最新 `npm run check -- --pack` 通過，PCK snapshot 為 `sha256:ab15f551a9d64e91d2a932008d857dfce482fbfa9f2327361474a2e0f4c1069b`，pack SHA256 為 `sha256:0ea6ddd5fc75c3b29f3481918a0ad9e04da6462cbd9d7bfde83974fe2a9a7fc8`。

## 2026-12-06｜標題與基地大廳 UI 缺字清理

本輪完成極輕量 UI 缺字清理：標題畫面與基地大廳移除裝飾性特殊符號，將全形斜線與括號改為 ASCII 字元，基地功能卡片改用穩定的 ASCII 標籤；未改動核心戰鬥邏輯、資產或重新打包。`npm run check` 通過，`missingGlyphs: 0`、`fontBindings.errors: 0`，`git diff --check` 通過；既有 Preview generation `cc345ca4ef96cf490d39454501809474558c5e05bdd66d824572e72dfc5fe467`、buildId `64ce1fee03da820325fbca5d17ec970f`，狀態仍為 `ready`。

因前一版 Preview 尚未包含上述來源修改，本輪補做僅限 UI 的 Preview 重建；新 generation 為 `b14bd1f6d9e77ed54a2b148bb83fdb2c6ce6dffae94f4b07faa2fb8d875aa2ae`、buildId 為 `7459a92f79c5d2a3e976a729883227ca`，狀態為 `ready`。
