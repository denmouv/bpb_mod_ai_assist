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
        if event == "" or is_instance_valid(host.http):
            return
        if host.launcher.kind == "http":
            host.provider.send(host, event, result_state(game))
        elif event == "survival":
            host._close()
        else:
            advance(host, event)
        return
    if is_instance_valid(host.http):
        host._fail("结算界面已变化，已停止。")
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
        and not game.canCancelSwitch and game.inventoryEditMode == 0)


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


func result_state(game):
    return {"round":game.curRound, "class_id":game.curClass, "loadout":game.curLoadout,
        "mode":game.curMode, "wins":game.wins, "losses":game.losses, "tries":game.tries,
        "survival":game.survivalMode}


func advance(host, event):
    host.combat.skipIfPossible()
    if event == "run_result":
        host._close()
