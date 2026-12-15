from pathlib import Path
root=Path(__file__).resolve().parents[1]

def repl(path, mapping):
 p=root/path; s=p.read_text()
 for a,b in mapping.items(): s=s.replace(a,b)
 p.write_text(s)

repl(Path('scripts/ui/command_center.gd'), {
'_title = UiKit.label("指揮中心 - Zi基地", 25, UiKit.ORANGE_HI)':'_title = UiKit.label(UiKit.T("指揮中心 - Zi基地"), 25, UiKit.ORANGE_HI)',
'var sub := UiKit.label("鋼鐵獸魂：Zi紀元", 13, UiKit.MUTED)':'var sub := UiKit.label(UiKit.T("鋼鐵獸魂：Zi紀元"), 13, UiKit.MUTED)',
'_build_reserved("AI 挑戰賽", "單機對戰模式的擴充入口", "未來可在此挑戰獨立 AI 編隊、特殊規則與排行榜外的本機試煉。第一階段先保留模式邊界，尚未加入獨立 AI 關卡資料。", UiKit.CYAN)':'_build_reserved(UiKit.T("AI 挑戰賽"), UiKit.T("單機對戰模式的擴充入口"), UiKit.T("未來可在此挑戰獨立 AI 編隊、特殊規則與排行榜外的本機試煉。第一階段先保留模式邊界，尚未加入獨立 AI 關卡資料。"), UiKit.CYAN)',
'_build_reserved("線上 PVP 對戰", "房間、配對與賽季系統預留入口", "線上連線功能尚未開放。目前遊戲仍是單機本地存檔，不會在此假裝建立連線或配對。未來可接入房間、配對、重播與賽季服務。", UiKit.ORANGE_HI)':'_build_reserved(UiKit.T("線上 PVP 對戰"), UiKit.T("房間、配對與賽季系統預留入口"), UiKit.T("線上連線功能尚未開放。目前遊戲仍是單機本地存檔，不會在此假裝建立連線或配對。未來可接入房間、配對、重播與賽季服務。"), UiKit.ORANGE_HI)',
'iv.add_child(UiKit.label("歡迎回到 Zi 基地，指揮官。", 25, UiKit.GOLD))':'iv.add_child(UiKit.label(UiKit.T("歡迎回到 Zi 基地，指揮官。"), 25, UiKit.GOLD))',
'iv.add_child(UiKit.wrap_label("在這裡管理獸魂機體、準備戰役，並探索未來的對戰模式。所有入口都會保留清楚的功能邊界，現階段的線上內容不會被誤標為已完成。", 15, UiKit.TEXT))':'iv.add_child(UiKit.wrap_label(UiKit.T("在這裡管理獸魂機體、準備戰役，並探索未來的對戰模式。所有入口都會保留清楚的功能邊界，現階段的線上內容不會被誤標為已完成。"), 15, UiKit.TEXT))',
'iv.add_child(UiKit.label("戰役進度：%d / %d 關解鎖　・　已通關 %d 關　・　編隊 %d 台" % [campaign.unlocked + 1, GameData.stage_count(), campaign.cleared.size(), campaign.roster.size()], 14, UiKit.CYAN))':'iv.add_child(UiKit.label(UiKit.T("戰役進度：%d / %d 關解鎖　・　已通關 %d 關　・　編隊 %d 台" % [campaign.unlocked + 1, GameData.stage_count(), campaign.cleared.size(), campaign.roster.size()]), 14, UiKit.CYAN))',
'grid.add_child(_card("戰役出擊", "進入既有的關卡選擇、編成與戰鬥流程。", "primary", "CAMPAIGN",':'grid.add_child(_card(UiKit.T("戰役出擊"), UiKit.T("進入既有的關卡選擇、編成與戰鬥流程。"), "primary", "CAMPAIGN",',
'grid.add_child(_card("編制 / 倉庫", "調整出擊機體、裝備與魂石，查看目前資源。", "normal", "LOADOUT",':'grid.add_child(_card(UiKit.T("編制 / 倉庫"), UiKit.T("調整出擊機體、裝備與魂石，查看目前資源。"), "normal", "LOADOUT",',
'grid.add_child(_card("合成爐", "把素材、裝備與魂石合成更高階的戰力。", "normal", "FORGE",':'grid.add_child(_card(UiKit.T("合成爐"), UiKit.T("把素材、裝備與魂石合成更高階的戰力。"), "normal", "FORGE",',
'grid.add_child(_card("AI 挑戰賽 (預留)", "單機特殊規則與 AI 試煉的預留入口。", "normal", "AI",':'grid.add_child(_card(UiKit.T("AI 挑戰賽 (預留)"), UiKit.T("單機特殊規則與 AI 試煉的預留入口。"), "normal", "AI",',
'grid.add_child(_card("線上 PVP (尚未開放)", "房間、配對與賽季功能尚未開放。", "ghost", "PVP",':'grid.add_child(_card(UiKit.T("線上 PVP (尚未開放)"), UiKit.T("房間、配對與賽季功能尚未開放。"), "ghost", "PVP",',
'grid.add_child(_card("圖鑑與合體研究", "在戰役準備中查看合體、反應與地形知識。", "normal", "RESEARCH",':'grid.add_child(_card(UiKit.T("圖鑑與合體研究"), UiKit.T("在戰役準備中查看合體、反應與地形知識。"), "normal", "RESEARCH",',
'nv.add_child(UiKit.label("指揮中心藍圖", 17, UiKit.CYAN))':'nv.add_child(UiKit.label(UiKit.T("指揮中心藍圖"), 17, UiKit.CYAN))',
'nv.add_child(UiKit.wrap_label("目前可用：戰役、編成、合成爐、圖鑑與關卡獎勵。未來可擴充：AI 挑戰規則、每日 / 特殊關卡、道具商店、PVP 房間與賽季；這些入口目前只呈現規劃狀態，不會建立虛假的網路連線。", 14, UiKit.MUTED))':'nv.add_child(UiKit.wrap_label(UiKit.T("目前可用：戰役、編成、合成爐、圖鑑與關卡獎勵。未來可擴充：AI 挑戰規則、每日 / 特殊關卡、道具商店、PVP 房間與賽季；這些入口目前只呈現規劃狀態，不會建立虛假的網路連線。"), 14, UiKit.MUTED))',
'var mark := UiKit.label("尚未開放", 34, accent)':'var mark := UiKit.label(UiKit.T("尚未開放"), 34, accent)',
'var back := UiKit.button("返回指揮中心", "primary", Vector2(0, 52), 20)':'var back := UiKit.button(UiKit.T("返回指揮中心"), "primary", Vector2(0, 52), 20)',
})
repl(Path('scripts/ui/story_dialogue.gd'), {
'_hint = UiKit.label("點擊或按空白鍵繼續", 13, UiKit.MUTED)':'_hint = UiKit.label(UiKit.T("點擊或按空白鍵繼續"), 13, UiKit.MUTED)',
'var speaker := str(line.get("speaker", "系統"))':'var speaker_key := str(line.get("speaker", "系統"))\n\tvar speaker := UiKit.T(speaker_key)',
'var full_text := str(line.get("text", ""))':'var full_text := UiKit.T(str(line.get("text", "")))',
'_hint.text = "點擊或按空白鍵繼續" if index + 1 < lines.size() else "點擊或按空白鍵開始"':'_hint.text = UiKit.T("點擊或按空白鍵繼續") if index + 1 < lines.size() else UiKit.T("點擊或按空白鍵開始")',
})
# title: leave 1280 logical layout but give the English title a safe full-width box and responsive font size.
p=root/'scripts/ui/title_screen.gd'; s=p.read_text(); s=s.replace('var title := UiKit.label(UiKit.T("鋼鐵獸魂：Zi紀元"), 96, Color.WHITE)','var title_size := 78 if I18n.current_locale() in ["en", "ko"] else 96\n\tvar title := UiKit.label(UiKit.T("鋼鐵獸魂：Zi紀元"), title_size, Color.WHITE)'); s=s.replace('UiKit.at(title, 240, 200, 800, 130)','UiKit.at(title, 120, 200, 1040, 130)'); p.write_text(s)
