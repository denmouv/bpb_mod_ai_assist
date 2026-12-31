extends Reference
# 从开战按下到下轮商店就绪；常驻条由主节点按实际商店状态显示。
var waiting = false
var start_time = 0
var previous_round = 0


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


func reset_room():
    room_context = {}
    room_round = 0
    room_handoff = false


func arm_room(host):
    var context = host.steps._room_context(host)
    if context.empty() or host.steps.room_state(host)!="eligible":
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
        if room_handoff and host.steps.room_state(host)=="eligible" and host._available():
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
    if host.steps.room_state(host)!="eligible" or not host._available():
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
