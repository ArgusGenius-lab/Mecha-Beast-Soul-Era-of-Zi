
## 2026-12-13｜重玩字幕門檻與五語系本地化

本輪完成已通關關卡的重玩流程：BattleScreen 會在進入關卡時檢查 `Campaign.cleared`，已通關關卡重玩時跳過開場／結尾 StoryDialogue，改顯示一般作戰簡報；第五關仍保留通關感謝視窗，未修改戰鬥數值、棋盤座標或合體邏輯。

新增原生 `data/translations.csv`（標頭 `keys,zh_TW,zh_CN,en,ja,ko`，共260列）與五個 Godot `.translation` 資源，註冊至 `project.godot`。I18n 支援繁中、簡中、英文、日文、韓文，自動偵測 Web `navigator.language`／`OS.get_locale()`、手動循環切換、TranslationServer 套用與 SaveStore 偏好保存；Title 與 CommandCenter 右上角均加入語言切換按鈕。GameData 的元素、機體、技能、地形、關卡與核心合體名稱提供本地化 getter。新增完整 Noto Sans CJK Regular fallback 與授權檔，支援日文假名／漢字、韓文及 ASCII。

驗證結果：`npm run check` 通過，`fontBindings.errors: 0`、`missingGlyphs: 0`；Godot headless 測試通過 508 checks；`git diff --check` 通過。Preview 已重建並 ready：generation `b2f7d4c38e05a514d9225c9d0616e09e4a05e1d36fce5ef03d73229d78582516`、buildId `952b8d51a1598334c791750c7ab24ff4`。本輪僅更新 Preview，未進行正式發布。
