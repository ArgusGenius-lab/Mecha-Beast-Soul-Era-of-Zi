from pathlib import Path
import csv
root=Path(__file__).resolve().parents[1]
p=root/'scripts/game/battle.gd';s=p.read_text()
repls={
'say("敵方的合體被打斷了!")':'say(I18n.t("battle.enemy_fusion_interrupted"))',
'say("%s 被擊破!" % u.display_name)':'say(I18n.t("battle.defeated", {"name": u.display_name}))',
'say("合體時間結束,機體自動分離。")':'say(I18n.t("battle.fusion_expired"))',
'say("據點佔領中… (%d/2)" % hold_turns)':'say(I18n.t("battle.occupying", {"count": hold_turns}))',
'say("時間耗盡,任務失敗…")':'say(I18n.t("battle.time_out"))',
'say("%s 與地形融合,獲得【地形共鳴】!" % u.display_name)':'say(I18n.t("battle.terrain_resonance", {"name": u.display_name}))',
'say("取得能量晶 (%d)。" % crystals)':'say(I18n.t("battle.crystal_gained", {"count": crystals}))',
'say("%s 使用【%s】修復了 %s。" % [u.display_name, s.name, target.display_name])':'say(I18n.t("battle.skill_heal", {"user": u.display_name, "skill": GameData.skill_name(str(pending.get("skill", ""))), "target": target.display_name}))',
'say("%s 使用【%s】強化了 %s。" % [u.display_name, s.name, target.display_name])':'say(I18n.t("battle.skill_buff", {"user": u.display_name, "skill": GameData.skill_name(str(pending.get("skill", ""))), "target": target.display_name}))',
'say("%s 使用【%s】!" % [u.display_name, s.name])':'say(I18n.t("battle.skill_used", {"user": u.display_name, "skill": GameData.skill_name(str(pending.get("skill", "")))}))',
'say("%s 發動【合體必殺】!" % u.display_name)':'say(I18n.t("battle.fusion_skill", {"name": u.display_name}))',
'say("%s 與 %s 發動連攜【%s】!" % [u.display_name, p.display_name, info.name])':'say(I18n.t("battle.combo_used", {"user": u.display_name, "partner": p.display_name, "name": info.name}))',
'say("合體成功!【%s】登場!" % f.display_name)':'say(I18n.t("battle.fusion_success", {"name": f.display_name}))',
'say("%s 被擊潰,強制分離!各機以 1 點耐久脫離。" % f.display_name)':'say(I18n.t("battle.fusion_broken", {"name": f.display_name}))',
'say("能量晶注入 %s:攻擊力上升並回復耐久。" % u.display_name)':'say(I18n.t("battle.crystal_infused", {"name": u.display_name}))',
'say("警告:%s 與 %s 正在合體!請在下一回合前擊破或暈眩其中一機。" % [a.display_name, b.display_name])':'say(I18n.t("battle.fusion_warning", {"a": a.display_name, "b": b.display_name}))',
'say("敵方合體完成:【%s】!" % f.display_name)':'say(I18n.t("battle.enemy_fusion_done", {"name": f.display_name}))',
}
for a,b in repls.items():
 if a not in s: print('MISS',a)
 s=s.replace(a,b)
p.write_text(s)

p=root/'scripts/ui/battle_screen.gd';s=p.read_text()
repls={
'UiKit.label("能量 %s" % "●".repeat(u.en) + "○".repeat(maxi(0, u.max_en - u.en)), 13, UiKit.CYAN)':'UiKit.label(UiKit.T("ui.energy", {"value": "●".repeat(u.en) + "○".repeat(maxi(0, u.max_en - u.en))}), 13, UiKit.CYAN)',
'UiKit.label("合體剩餘 %d 回合" % u.fuse_turns, 13, UiKit.ORANGE_HI)':'UiKit.label(UiKit.T("ui.fusion_turns", {"turns": u.fuse_turns}), 13, UiKit.ORANGE_HI)',
'UiKit.label("魂石:%s" % GameData.item_name(u.soul), 13, UiKit.GOLD)':'UiKit.label(UiKit.T("ui.soul", {"name": GameData.item_name(u.soul)}), 13, UiKit.GOLD)',
'UiKit.label("每回合對非火屬性地面機體造成 %d 傷害" % int(terr.hazard), 12, UiKit.BAD)':'UiKit.label(UiKit.T("ui.terrain_hazard", {"damage": int(terr.hazard)}), 12, UiKit.BAD)',
'_add_action("%s　能量 %d　射程 %d" % [GameData.skill_name(sid), int(s.cost), state.skill_range(u, sid)], "normal",':'_add_action(UiKit.T("ui.skill_button", {"name": GameData.skill_name(sid), "cost": int(s.cost), "range": state.skill_range(u, sid)}), "normal",',
'UiKit.label("荒野覺醒篇　通關確認", 28, UiKit.ORANGE_HI)':'UiKit.label(UiKit.T("result.arc_complete"), 28, UiKit.ORANGE_HI)',
'UiKit.wrap_label("感謝指揮官一路帶領機獸軍團突破五座戰場。\\n所有通關紀錄、招募機體與合體研究成果已安全保存。", 18, UiKit.TEXT)':'UiKit.wrap_label(UiKit.T("result.arc_thanks"), 18, UiKit.TEXT)',
'UiKit.button("確認並查看戰果", "primary", Vector2(0, 48), 18)':'UiKit.button(UiKit.T("result.view_results"), "primary", Vector2(0, 48), 18)',
}
for a,b in repls.items():
 if a not in s: print('MISS UI',a)
 s=s.replace(a,b)
p.write_text(s)

p=root/'scripts/ui/battle_view.gd';s=p.read_text()
repls={
'"text": "連攜・%s" % str(data.name)':'"text": UiKit.T("fx.combo", {"name": str(data.name)})',
'"text": "抵抗"':'"text": UiKit.T("fx.resist")',
'"text": "合體完成・%s" % str(data.name)':'"text": UiKit.T("fx.fusion_done", {"name": str(data.name)})',
'"text": "魂石解放!"':'"text": UiKit.T("fx.soul_awaken")',
'"text": "地形共鳴"':'"text": UiKit.T("fx.terrain_resonance")',
'"text": "能量晶 +1"':'"text": UiKit.T("fx.crystal_plus")',
'"text": "合體中!"':'"text": UiKit.T("fx.fusing")',
'"text": "合體被打斷!"':'"text": UiKit.T("fx.fusion_interrupted")',
'"合%d" % u.fuse_turns':'UiKit.T("fx.fuse_count", {"count": u.fuse_turns})',
}
for a,b in repls.items(): s=s.replace(a,b)
p.write_text(s)

p=root/'data/translations.csv'
with p.open(newline='',encoding='utf-8-sig') as f: rows=list(csv.DictReader(f))
fields=['keys','zh_TW','zh_CN','en','ja','ko']; existing={r['keys'] for r in rows}
vals={
'battle.enemy_fusion_interrupted':['敵方的合體被打斷了!','敌方的合体被打断了!','Enemy fusion interrupted!','敵軍合体を阻止！','적군 합체 중단!'],
'battle.defeated':['{name} 被擊破!','{name} 被击破!','{name} destroyed!','{name}撃破！','{name} 격파!'],
'battle.fusion_expired':['合體時間結束，機體自動分離。','合体时间结束，机体自动分离。','Fusion time expired. Units separate.','合体時間終了。機体を分離。','합체 시간이 끝나 기체가 분리된다.'],
'battle.occupying':['據點佔領中… ({count}/2)','据点占领中… ({count}/2)','Capturing base… ({count}/2)','拠点占領中… ({count}/2)','거점 점령 중… ({count}/2)'],
'battle.time_out':['時間耗盡，任務失敗…','时间耗尽，任务失败…','Time out. Mission failed…','時間切れ。ミッション失敗…','시간 초과. 임무 실패…'],
'battle.terrain_resonance':['{name} 與地形融合，獲得【地形共鳴】!','{name} 与地形融合，获得【地形共鸣】!','{name} resonates with the terrain!','{name}、地形と共鳴！','{name} 지형 공명 발동!'],
'battle.crystal_gained':['取得能量晶 ({count})。','获得能量晶 ({count})。','Energy crystals gained ({count}).','エネルギー結晶を取得（{count}）。','에너지 결정 획득 ({count}).'],
'battle.skill_heal':['{user} 使用【{skill}】修復了 {target}。','{user} 使用【{skill}】修复了 {target}。','{user} used [{skill}] to repair {target}.','{user}は【{skill}】で{target}を修復。','{user}이(가) 【{skill}】로 {target} 수리.'],
'battle.skill_buff':['{user} 使用【{skill}】強化了 {target}。','{user} 使用【{skill}】强化了 {target}。','{user} used [{skill}] to boost {target}.','{user}は【{skill}】で{target}を強化。','{user}이(가) 【{skill}】로 {target} 강화.'],
'battle.skill_used':['{user} 使用【{skill}】!','{user} 使用【{skill}】!','{user} used [{skill}]!','{user}、【{skill}】発動！','{user} 【{skill}】 발동!'],
'battle.fusion_skill':['{name} 發動【合體必殺】!','{name} 发动【合体必杀】!','{name} unleashes a fusion finisher!','{name}、合体必殺を放つ！','{name} 합체 필살기 발동!'],
'battle.combo_used':['{user} 與 {partner} 發動連攜【{name}】!','{user} 与 {partner} 发动连携【{name}】!','{user} and {partner} launch [{name}]!','{user}と{partner}、【{name}】連携！','{user}과 {partner} 연계 【{name}】!'],
'battle.fusion_success':['合體成功!【{name}】登場!','合体成功!【{name}】登场!','Fusion complete! [{name}] enters!','合体成功！【{name}】出陣！','합체 성공! 【{name}】 등장!'],
'battle.fusion_broken':['{name} 被擊潰，強制分離!各機以 1 點耐久脫離。','{name} 被击溃，强制分离!各机以 1 点耐久脱离。','{name} destroyed. Forced split; each unit escapes with 1 HP.','{name}撃破。強制分離、各機は耐久1で離脱。','{name} 격파. 강제 분리, 각 기체 내구 1로 이탈.'],
'battle.crystal_infused':['能量晶注入 {name}：攻擊力上升並回復耐久。','能量晶注入 {name}：攻击力上升并恢复耐久。','Energy crystal infused into {name}: attack up, HP restored.','{name}に結晶注入：攻撃上昇、耐久回復。','{name} 에너지 결정 주입: 공격력 상승, 내구 회복.'],
'battle.fusion_warning':['警告：{a} 與 {b} 正在合體!請在下一回合前擊破或暈眩其中一機。','警告：{a} 与 {b} 正在合体!请在下一回合前击破或眩晕其中一机。','Warning: {a} and {b} are fusing! Defeat or stun one before next turn.','警告：{a}と{b}が合体中！次ターンまでに撃破かスタンを！','경고: {a}와 {b} 합체 중! 다음 턴 전 하나를 격파하거나 기절시켜라.'],
'battle.enemy_fusion_done':['敵方合體完成:【{name}】!','敌方合体完成:【{name}】!','Enemy fusion complete: [{name}]!','敵軍合体完了：【{name}】！','적군 합체 완료: 【{name}】!'],
'ui.energy':['能量 {value}','能量 {value}','Energy {value}','エネルギー {value}','에너지 {value}'],
'ui.fusion_turns':['合體剩餘 {turns} 回合','合体剩余 {turns} 回合','Fusion: {turns} turns left','合体残り{turns}ターン','합체 {turns}턴 남음'],
'ui.soul':['魂石：{name}','魂石：{name}','Soul: {name}','ソウル：{name}','소울: {name}'],
'ui.terrain_hazard':['每回合對非火屬性地面機體造成 {damage} 傷害','每回合对非火属性地面机体造成 {damage} 伤害','Deals {damage} damage each turn to non-fire ground units','毎ターン、非火属性地上機に{damage}ダメージ','매 턴 비화속 지상 기체에 {damage} 피해'],
'ui.skill_button':['{name}　能量 {cost}　射程 {range}','{name}　能量 {cost}　射程 {range}','{name}  Energy {cost}  Range {range}','{name}　EN {cost}　射程 {range}','{name}　에너지 {cost}　사거리 {range}'],
'result.arc_complete':['荒野覺醒篇　通關確認','荒野觉醒篇　通关确认','WILDERNESS AWAKENING — CLEAR','荒野覚醒篇　クリア確認','황야 각성편　클리어 확인'],
'result.arc_thanks':['感謝指揮官一路帶領機獸軍團突破五座戰場。\n所有通關紀錄、招募機體與合體研究成果已安全保存。','感谢指挥官一路带领机兽军团突破五座战场。\n所有通关记录、招募机体与合体研究成果已安全保存。','Thank you, Commander. All clear records, recruits, and fusion research are safely saved.','指揮官、五つの戦場を突破した。クリア記録、仲間、合体研究は保存された。','지휘관, 다섯 전장을 돌파했습니다. 클리어 기록과 동료, 합체 연구를 저장했습니다.'],
'result.view_results':['確認並查看戰果','确认并查看战果','View Battle Results','戦果を確認','전과 확인'],
'fx.combo':['連攜・{name}','连携・{name}','COMBO: {name}','連携・{name}','연계 · {name}'],
'fx.resist':['抵抗','抵抗','RESIST','耐性','저항'],
'fx.fusion_done':['合體完成・{name}','合体完成・{name}','FUSION COMPLETE: {name}','合体完了・{name}','합체 완료 · {name}'],
'fx.soul_awaken':['魂石解放!','魂石解放!','SOUL AWAKENED!','ソウル解放！','소울 해방!'],
'fx.terrain_resonance':['地形共鳴','地形共鸣','TERRAIN RESONANCE','地形共鳴','지형 공명'],
'fx.crystal_plus':['能量晶 +1','能量晶 +1','ENERGY CRYSTAL +1','エネルギー結晶 +1','에너지 결정 +1'],
'fx.fusing':['合體中!','合体中!','FUSING!','合体中！','합체 중!'],
'fx.fusion_interrupted':['合體被打斷!','合体被打断!','FUSION INTERRUPTED!','合体阻止！','합체 중단!'],
'fx.fuse_count':['合{count}','合{count}','FUSE {count}','合{count}','합체 {count}'],
}
for k,v in vals.items():
 if k not in existing: rows.append(dict(zip(fields,[k]+v)))
with p.open('w',newline='',encoding='utf-8-sig') as f:
 w=csv.DictWriter(f,fieldnames=fields,lineterminator='\n');w.writeheader();w.writerows(rows)
