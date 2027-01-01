extends Reference
# 从开战按下到下轮商店就绪；常驻条由主节点按实际商店状态显示。
var waiting = false
var start_time = 0
var previous_round = 0
# Guard genuine native-completed actions, not inference requests. No forced
# FINISH or change of action probabilities; an explicit stop protects user.
const CYCLE_VISITS=3
const MAX_OBSERVED_STATES=256
var progress_round=0
var progress_pending=""
var progress_visits={}
var progress_order=[]
var clear_deadline=0
var clear_key=""

func clear_timed_out(host,now):
    if clear_deadline>0 and now>=clear_deadline:
        host._fail("已选择开战，但物品持续无法收纳；已停止自动，不强制开战。")
        return true
    return false

func review_clear(host,actions,decision):
    if decision.get("phase")=="wait":
        if decision.get("wait_reason")!="finish_clear_pending" or typeof(actions)!=TYPE_ARRAY or not actions.empty() or host.current.can_store_all or host.current.choose_one:
            host._fail("开战待收纳回执不符。")
            return true
        var key=progress_key(host.current)
        if clear_deadline==0:
            clear_deadline=OS.get_ticks_msec()+5000
            clear_key=key
        if key!=clear_key or clear_timed_out(host,OS.get_ticks_msec()):
            if key!=clear_key:
                host._fail("待收纳期间实物状态已变化。")
            return true
        host.phase="wait"
        host.next_step=0
        host.run.hint_tooltip="已选开战，等待原版物品可收纳后正常战前摆放…"
        host.settle=OS.get_ticks_msec()+150
        return true
    if clear_deadline>0 and not (decision.get("phase")=="shop" and typeof(actions)==TYPE_ARRAY and actions.size()==1 and actions[0].get("type")=="store_all" and host.current.can_store_all and progress_key(host.current)==clear_key):
        host._fail("待收纳阶段回执或实物不符，未开战。")
        return true
    return false


func shop_diagnostic(d):
    var m=d.get("merchant")
    if typeof(m)!=TYPE_DICTIONARY or typeof(m.get("finish_offered"))!=TYPE_BOOL:
        return ""
    if not m.finish_offered:
        var reason="原版当前不允许开战"
        if m.get("choose_one",false):
            reason="原版选一商店"
        elif m.get("roots",-1)==0:
            reason="尚无持有物品"
        return "开战候选未出现："+reason
    var p=m.get("finish_probability")
    var group=m.get("selected_group")
    var mass=m.get("group_mass")
    var chosen=m.get("chosen")
    if not typeof(p) in [TYPE_INT,TYPE_REAL] or not (p>=0 and p<=1) or not typeof(chosen)==TYPE_STRING or not typeof(mass)==TYPE_ARRAY or not (typeof(group) in [TYPE_INT,TYPE_REAL] and group>=0 and group<mass.size() and group==int(group)):
        return ""
    var weight=mass[int(group)]
    if not typeof(weight) in [TYPE_INT,TYPE_REAL] or not (weight>=0 and weight<=1.0001):
        return ""
    return "开战 %.1f%% · 选中 %s 组 %.1f%% · 已确认 %d 步" % [100*p,chosen,100*weight,int(m.get("verified_actions",0))]


func reset_shop_progress():
    progress_round=0
    progress_pending=""
    progress_visits.clear()
    progress_order.clear()
    clear_deadline=0
    clear_key=""


func progress_key(state):
    var copy=state.duplicate(true)
    for key in ["can_finish","can_combat","can_store_all","can_move_bags","can_reroll"]:
        copy.erase(key)
    for row in copy.board+copy.storage+copy.shop:
        for key in row.keys():
            if key.begins_with("can_") or key=="buyable":
                row.erase(key)
        for gem in row.get("mounts",[]):
            gem.erase("can_lock")
    return JSON.print(copy,"",true).sha256_text()


func remember_progress(key,increment):
    var visits=progress_visits.get(key,0)+increment
    progress_visits[key]=visits
    progress_order.erase(key)
    progress_order.append(key)
    # Bound local diagnostic memory, not number of legal merchant actions.
    if progress_order.size()>MAX_OBSERVED_STATES:
        progress_visits.erase(progress_order.pop_front())
    return visits


func shop_completed(host,before):
    if host.phase!="shop":
        return
    host.launcher.complete(host,before)
    if progress_round!=before.round:
        reset_shop_progress()
        progress_round=before.round
    progress_pending=progress_key(before)
    if not progress_visits.has(progress_pending):
        remember_progress(progress_pending,1)


func shop_button_done(host,choice):
    shop_completed(host,host.current)
    host.settle=OS.get_ticks_msec()+(800 if choice.type=="reroll" else 100)


func shop_progress(host,state):
    if progress_round!=state.round:
        reset_shop_progress()
        progress_round=state.round
    if progress_pending.empty():
        return true
    var key=progress_key(state)
    var before=progress_pending
    progress_pending=""
    if key==before:
        host._fail("商店操作完成后没有可确认的实际变化，已停止自动，不重复交易。")
        return false
    var visits=remember_progress(key,1)
    if visits>=CYCLE_VISITS:
        host._fail("本轮已多次回到同一经营状态，已停止自动，避免循环操作。")
        return false
    return true


func enter(host):
    waiting = true
    previous_round = host.current.round
    start_time = OS.get_ticks_msec()


func tick(host, now):
    var game = host.game
    var combat = host.combat
    if game.state == game.State.Title or game.isMenuOpen():
        host._close()
        return
    if is_instance_valid(game.warning) and game.warning.is_inside_tree():
        var warning = game.warning
        if warning.label.translationKey != "HINT_BoughtNothing":
            host._close()
        elif not game.canCancelSwitch and warning.visible and warning.animation.current_animation == "":
            warning.onConfirmPressed()
        return
    if game.state == game.State.Combat:
        var event = result_event(host)
        if event == "":
            return
        if event == "survival":
            host._close()
        else:
            advance(host, event)
        return
    if not host._available():
        return
    if game.curRound == previous_round:
        if now - start_time > 5000:
            host._fail("未能开战或已取消，请在商店重新点击自动。")
        return
    waiting = false
    host.settle = now + 350


func transient(host):
    var game = host.game
    return (game.state == game.State.Shop and not game.isMenuOpen()
        and game.draggedItem == null and not host.steps.pulling(game.rerollRope)
        and not game.canCancelSwitch and game.inventoryEditMode in [0,1,2])


func result_event(host):
    var combat = host.combat
    if host.game.state != host.game.State.Combat or host.game.isMenuOpen() or host.blocker.isActive() or not combat.UI.visible:
        return ""
    if combat.survivalPromptActive:
        return "survival"
    if combat.phase == combat.Phase.RunResultSkippable:
        return "run_result"
    if combat.phase == combat.Phase.RoundResultSkippable:
        return "round_result"
    return ""


func advance(host, event):
    host.combat.skipIfPossible()
    if event == "run_result":
        host._close()


# Room-only lifecycle. Normal single-player enter/tick/advance are unchanged.
var room_context = {}
var room_round = 0
var room_handoff = false


func reset_room(keep_shop=false):
    if not keep_shop:
        reset_shop_progress()
    else:
        clear_deadline=0
        clear_key=""
    room_context = {}
    room_round = 0
    room_handoff = false


func arm_room(host):
    var context = host.steps._room_context(host)
    if context.empty() or not host.steps.room_state(host) in ["eligible","shopping"]:
        return false
    if host.game.curRound<1 or host.game.curRound>18:
        return false
    room_context = context
    room_round = host.game.curRound
    room_handoff = false
    return true


func same_room(host):
    if room_context.empty() or host.game.curMode!=host.game.Mode.Lobbies:
        return false
    var current = host.steps._room_context(host)
    return (not current.empty() and current.lobby==room_context.lobby
        and current.own==room_context.own and current.timer==room_context.timer)


func room_boundary(host):
    var game = host.game
    if not same_room(host) or game.isMenuOpen() or game.state==game.State.Title:
        return false
    if game.curRound==room_round+1 and room_round<18 and game.state==game.State.Shop:
        return true
    if game.curRound!=room_round:
        return false
    if game.state==game.State.Combat:
        return true
    if game.state!=game.State.Shop:
        return false
    # Vanilla LobbyTimer: remainingRoundTime<=0 forces combat; timerActive
    # may already be false and prepareCombat may clear own Ready.
    return (room_context.own.readyForCombat or room_context.timer.remainingRoundTime<=0
        or room_handoff)


func pause_room(host):
    if not waiting:
        previous_round = room_round
        start_time = OS.get_ticks_msec()
    waiting = true
    suspend_room_auto(host)


func finish_room_handoff(host):
    if room_handoff and same_room(host) and host.game.state==host.game.State.Shop and host.game.curRound==room_round:
        room_handoff = false


func room_tick(host,now):
    var game = host.game
    if not same_room(host) or game.state==game.State.Title or game.isMenuOpen():
        host._close()
        return true
    if not waiting:
        # A late native UI closure can pause a handoff until the first actual
        # new frame, but must not indefinitely suspend a ready shop.
        if room_handoff and game.state==game.State.Shop and game.curRound==room_round:
            if not room_context.own.readyForCombat and room_context.timer.remainingRoundTime>0:
                return false
            room_handoff = false
        if not room_boundary(host):
            if game.state==game.State.Shop and game.curRound==room_round:
                return false
            host._close()
            return true
        pause_room(host)
    if game.state==game.State.Combat:
        if game.curRound!=room_round:
            host._close()
            return true
        var event = result_event(host)
        if event=="survival":
            host._close()
        elif event!="":
            advance(host,event)
        return true
    if game.state!=game.State.Shop:
        return true
    if game.curRound==room_round:
        if room_handoff and host.steps.room_state(host) in ["eligible","shopping"] and host._available():
            waiting=false
            host.auto_play=true
            host.manual_layer=game.inventoryEditMode
            host.settle=now+350
            return true
        if not room_boundary(host):
            # Own Ready was lost without a native countdown/combat boundary.
            # Respect cancellation; never re-click Ready.
            host._close()
        return true
    if game.curRound!=room_round+1 or room_round>=18:
        host._close()
        return true
    if not host.steps.room_state(host) in ["eligible","shopping"] or not host._available():
        return true
    room_round = game.curRound
    waiting = false
    room_handoff = true
    host.auto_play = true
    host.manual_layer = game.inventoryEditMode
    host.settle = now+350
    return true


func suspend_room_auto(host):
    # Stop stale shop execution without restoring an old edit layer.
    if not host.auto_play:
        return
    host.launcher.interrupt(host,false)
    host.mounts.pending = null
    host.recipes.clear()
    host.sequence.cancel(host.game)
    host._cancel()
    host.launcher.end()
    host.manual_layer = -1
    host.snapshot_since = 0
    host.layout_assets = {}
    host.arrangement = null
    host.layout_round = -1
    host.next_step = 0
    host.settle = 0
    host.auto_play = false


func handle_room_combat(host,choice):
    if choice.type!="combat" or host.steps.room_state(host)=="normal":
        return false
    if not host.room_auto_requested or not host.steps.room_ready(host):
        host._fail("房间未允许准备，请手动检查盘面。")
        return true
    # Ready is the native local-member transition, not force combat.
    if host.room_auto_requested:
        pause_room(host)
    return true
