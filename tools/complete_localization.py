from pathlib import Path
import csv, json

ROOT=Path(__file__).resolve().parents[1]
CSV=ROOT/'data/translations.csv'
rows=[]
with CSV.open(encoding='utf-8-sig', newline='') as f:
    rows=list(csv.reader(f))
header=rows[0]
existing={r[0] for r in rows[1:] if r}

# Explicit product/UI copy. Tuple order: (zh_TW, zh_CN, en, ja, ko) -- all five required;
# a missing zh_CN entry shifts every later language one column (the command-center bug). Keys intentionally remain stable source strings for the
# existing catalog convention; runtime still uses I18n.t/tr for every visible value.
M={
'指揮中心 - Zi基地':('指揮中心 - Zi基地','指挥中心 - Zi基地','Command Center - Zi Base','司令部 - Zi基地','지휘 본부 - Zi 기지'),
'指揮中心 - AI 挑戰賽':('指揮中心 - AI 挑戰賽','指挥中心 - AI 挑战赛','Command Center - AI Challenge','司令部 - AIチャレンジ','지휘 본부 - AI 도전'),
'指揮中心 - 線上 PVP':('指揮中心 - 線上 PVP','指挥中心 - 线上 PVP','Command Center - Online PVP','司令部 - オンラインPVP','지휘 본부 - 온라인 PVP'),
'鋼鐵獸魂：Zi紀元':('鋼鐵獸魂：Zi紀元','钢铁兽魂：Zi纪元','Steel Beast Soul: Era of Zi','鋼鉄獣魂：Ziの時代','강철수혼: Zi 시대'),
'歡迎回到 Zi 基地，指揮官。':('歡迎回到 Zi 基地，指揮官。','欢迎回到 Zi 基地，指挥官。','Welcome back to Zi Base, Commander.','Zi基地へようこそ、司令官。','Zi 기지에 돌아온 것을 환영합니다, 지휘관.'),
'在這裡管理獸魂機體、準備戰役，並探索未來的對戰模式。所有入口都會保留清楚的功能邊界，現階段的線上內容不會被誤標為已完成。':('在這裡管理獸魂機體、準備戰役，並探索未來的對戰模式。所有入口都會保留清楚的功能邊界，現階段的線上內容不會被誤標為已完成。','在这里管理兽魂机体、准备战役，并探索未来的对战模式。所有入口都会保留清楚的功能边界，现阶段的线上内容不会被误标为已完成。','Manage beast mechs, prepare missions, and explore future modes. Online features are not live yet.','獣機を整備し、戦役に備え、未来の対戦モードを探れ。オンライン機能は未開放だ。','수혼 기체를 관리하고 작전을 준비하세요. 온라인 기능은 아직 열리지 않았습니다.'),
'目前可用：戰役、編成、合成爐、圖鑑與關卡獎勵。未來可擴充：AI 挑戰規則、每日 / 特殊關卡、道具商店、PVP 房間與賽季；這些入口目前只呈現規劃狀態，不會建立虛假的網路連線。':('目前可用：戰役、編成、合成爐、圖鑑與關卡獎勵。未來可擴充：AI 挑戰規則、每日 / 特殊關卡、道具商店、PVP 房間與賽季；這些入口目前只呈現規劃狀態，不會建立虛假的網路連線。','目前可用：战役、编成、合成炉、图鉴与关卡奖励。未来可扩充：AI 挑战规则、每日 / 特殊关卡、道具商店、PVP 房间与赛季；这些入口目前只呈现规划状态，不会建立虚假的网络连线。','Available: campaign, loadout, forge, codex and rewards. Future AI trials, events, shops and PVP are planning placeholders only.','利用可能：戦役、編成、合成炉、図鑑、報酬。AI試練、イベント、ショップ、PVPは計画中だ。','이용 가능: 캠페인, 편성, 합성로, 도감, 보상. AI 도전과 PVP는 계획 단계입니다.'),
'戰役出擊':('戰役出擊','战役出击','Campaign','キャンペーン','캠페인'),'編制 / 倉庫':('編制 / 倉庫','编成 / 仓库','Loadout / Hangar','編成 / 格納庫','편성 / 격납고'),'合成爐':('合成爐','合成炉','Forge','合成炉','합성로'),'圖鑑與合體研究':('圖鑑與合體研究','图鉴与合体研究','Codex & Fusion Lab','図鑑と合体研究','도감 및 합체 연구'),
'AI 挑戰賽 (預留)':('AI 挑戰賽 (預留)','AI 挑战赛（预留）','AI Challenge (Reserved)','AIチャレンジ（準備中）','AI 도전 (준비 중)'), '線上 PVP (尚未開放)':('線上 PVP (尚未開放)','线上 PVP（尚未开放）','Online PVP (Coming Soon)','オンラインPVP（準備中）','온라인 PVP (준비 중)'),
'進入既有的關卡選擇、編成與戰鬥流程。':('進入既有的關卡選擇、編成與戰鬥流程。','进入既有的关卡选择、编成与战斗流程。','Choose missions, build your squad, and enter battle.','ステージを選び、編成して戦場へ。','스테이지를 선택하고 편성해 전투에 나섭니다.'),
'調整出擊機體、裝備與魂石，查看目前資源。':('調整出擊機體、裝備與魂石，查看目前資源。','调整出击机体、装备与魂石，查看目前资源。','Tune deployed mechs, gear and soul stones.','出撃機、装備、魂石を整えろ。','출격 기체와 장비, 혼석을 관리합니다.'),
'把素材、裝備與魂石合成更高階的戰力。':('把素材、裝備與魂石合成更高階的戰力。','把素材、装备与魂石合成更高阶的战力。','Forge materials, gear and soul stones into stronger arms.','素材、装備、魂石を合成して戦力を高める。','소재와 장비, 혼석을 합성해 전력을 강화합니다.'),
'單機特殊規則與 AI 試煉的預留入口。':('單機特殊規則與 AI 試煉的預留入口。','单机特殊规则与 AI 试炼的预留入口。','Reserved entry for solo AI trials and special rules.','特殊ルールとAI試練の準備中。','싱글 AI 도전과 특수 규칙을 위한 준비 중인 입구입니다.'),
'房間、配對與賽季功能尚未開放。':('房間、配對與賽季功能尚未開放。','房间、配对与赛季功能尚未开放。','Rooms, matchmaking and seasons are coming soon.','ルーム、マッチング、シーズンは準備中。','방, 매칭, 시즌 기능은 준비 중입니다.'),
'在戰役準備中查看合體、反應與地形知識。':('在戰役準備中查看合體、反應與地形知識。','在战役准备中查看合体、反应与地形知识。','Review fusion, reactions and terrain intel in the campaign prep.','戦役準備で合体、反応、地形情報を確認。','작전 준비에서 합체, 반응, 지형 정보를 확인하세요.'),
'指揮中心藍圖':('指揮中心藍圖','指挥中心蓝图','Command Center Blueprint','司令部ブループリント','지휘 본부 설계도'),
'尚未開放':('尚未開放','尚未开放','Coming Soon','準備中','준비 중'),'返回指揮中心':('返回指揮中心','返回指挥中心','Return to Command Center','司令部へ戻る','지휘 본부로'),
'點擊或按空白鍵繼續':('點擊或按空白鍵繼續','点击或按空格键继续','Click or press Space to continue','クリックまたはスペースで続行','클릭 또는 스페이스로 계속'),
'點擊或按空白鍵開始':('點擊或按空白鍵開始','点击或按空格键开始','Click or press Space to begin','クリックまたはスペースで開始','클릭 또는 스페이스로 시작'),
'合體完成・%s':('合體完成・%s','合体完成・%s','Fusion Complete: %s','合体完成・%s','합체 완료: %s'),'抵抗':('抵抗','抵抗','Resist','耐えた','저항'),'魂石解放!':('魂石解放!','魂石解放!','Soul Unleashed!','魂石解放！','혼석 해방!'),'地形共鳴':('地形共鳴','地形共鸣','Terrain Resonance','地形共鳴','지형 공명'),'能量晶 +1':('能量晶 +1','能量晶 +1','Energy Crystal +1','エネルギー晶石 +1','에너지 크리스털 +1'),'合體中!':('合體中!','合体中!','Fusing!','合体中！','합체 중!'),'合體被打斷!':('合體被打斷!','合体被打断!','Fusion Interrupted!','合体阻止！','합체 중단!'),'首領':('首領','首领','BOSS','ボス','보스'),
}
# Story actors and lines are also catalogued by source text.
story=json.loads((ROOT/'data/story_dialogues.json').read_text(encoding='utf-8'))
story_lines=list(story.get('prologue',[]))
story_lines += [line for st in story.get('stages',{}).values() for phase in ('start','end') for line in st.get(phase,[])]
for chapter in story_lines:
    for field in ('speaker','text'):
        key=str(chapter.get(field,''))
        if not key or key in M or key in existing: continue
        # Placeholder only for story lines missing from the CSV entirely;
        # never overwrite existing translations with the source text.
        M[key]=(key,key,key,key,key)
# Add data keys for all ids so display helpers have complete stable entries.
ids={'unit':['tiger','wolf','eagle','rhino','turtle','fox','hyena','scorpion','bear','croc','boss_croc','boss_bear'],
     'skill':['twinfang_overdrive','flame_claw','gale_slash','thunder_dive','quake_ram','tide_cannon','heal_wave','dazzle','blessing']}
for prefix, vals in ids.items():
    for v in vals:
        key=f'{prefix}.{v}'
        if key not in existing and key not in M: M[key]=(key,key,key,key,key)
# Fallback rows for key names already used by runtime; complete all values as non-empty.
# Repair rows written by the old 4-tuple version (languages shifted one column):
for row in rows[1:]:
    if row and row[0] in M and len(M[row[0]])==5 and M[row[0]] != (row[0],)*5:
        row[1:6]=list(M[row[0]])
for key,val in M.items():
    if key not in existing:
        assert len(val)==5, (key, len(val))
        rows.append([key,val[0],val[1],val[2],val[3],val[4]])
        existing.add(key)
with CSV.open('w',encoding='utf-8',newline='') as f:
    csv.writer(f, lineterminator='\n').writerows(rows)
print('rows',len(rows),'added',len(existing)-len({r[0] for r in csv.reader(CSV.open(encoding="utf-8")) if r}))
