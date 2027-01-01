extends Reference


func verify(test, mod):
    var native = load("res://Interface/PopupMessage.tscn").instance()
    var source = native.get_node("Label/Sheet")
    test._check(mod.paper is NinePatchRect and mod.paper.texture == source.texture, "native paper texture")
    test._check(mod.paper.patch_margin_left == source.patch_margin_left and mod.paper.patch_margin_right == source.patch_margin_right, "native paper margins")
    test._check(abs(mod.paper.rect_size.y * mod.paper.rect_scale.y - mod.popup.rect_size.y) < 1, "strip paper fits single row")
    test._check(mod.run.flat and mod.run.get_stylebox("hover") == mod.credits.get_stylebox("focus"), "flat button")
    test._check(not mod.run.localized and mod.run.translationKey == "", "custom caption")
    test._check(mod.run.get_font("font").outline_size == mod.credits.get_font("font").outline_size, "outline")
    test._check(mod.run.get_color("font_color_hover") == mod.credits.get_color("font_color_hover"), "hover color")
    for button in [mod.run,mod.less_button,mod.more_button]:
        test._check(button.mouse_filter == Control.MOUSE_FILTER_STOP and not button.disabled, "independent button input")
    test.root.notification(MainLoop.NOTIFICATION_WM_MOUSE_ENTER)
    var hovers = mod.run.hovers
    move(mod.run)
    test._check(mod.run.hovers == hovers+1 and mod.run.is_hovered(), "native hover handler")
    blocked(test,mod)
    room(test,mod)
    native.free()


func install(test,parent,game):
    # 原生拖动或转场时，输入层会临时禁用已有控件的鼠标响应。
    var template = game.options.get_node("Sheet/CreditsButton")
    template.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var mod = test._add(parent,load("res://mods/ai_assist/main.gd").new(),"Mod_ai_assist")
    test._check(template.mouse_filter == Control.MOUSE_FILTER_IGNORE,"template remains owned by game")
    template.mouse_filter = Control.MOUSE_FILTER_STOP
    return mod


func move(button):
    var event = InputEventMouseMotion.new()
    event.position = button.get_global_transform_with_canvas().xform(button.rect_size/2)
    event.global_position = event.position
    _send(event)


func click(button):
    move(button)
    for down in [true,false]:
        var event = InputEventMouseButton.new()
        event.button_index = BUTTON_LEFT
        event.position = button.get_global_transform_with_canvas().xform(button.rect_size/2)
        event.global_position = event.position
        event.pressed = down
        _send(event)


func _send(event):
    Input.parse_input_event(event)
    Input.flush_buffered_events()


func blocked(test,mod):
    var original = mod.delay
    click(mod.more_button)
    test._check(mod.delay>original and not mod.auto_play,"delay plus through native pointer")
    click(mod.less_button)
    test._check(mod.delay==original and not mod.auto_play,"delay minus through native pointer")
    mod.blocker.blocked = true
    mod._sync_strip()
    click(mod.run)
    test._check(not mod.auto_play and mod.run.clicks == 0, "no start while blocked")
    test._check(mod.strip_note.is_visible_in_tree() and "商店" in mod.strip_note.text, "blocked reason on hover")
    move(mod.more_button)
    test._check(not mod.strip_note.visible,"leave hides blocked reason")
    mod.blocker.blocked = false
    mod._sync_strip()
    test._check(not mod.run.disabled and not mod.auto_play,"unblocked never starts automatically")
    mod.run.mouse_filter = Control.MOUSE_FILTER_IGNORE
    mod.auto_play = true
    mod._sync_strip()
    click(mod.run)
    test._check(not mod.auto_play and mod.run.clicks==0, "stop remains usable during native drag")
    mod.run.mouse_filter = Control.MOUSE_FILTER_STOP
    mod._sync_strip()


func room(test,mod):
    var db=test._add(test.root,preload("res://assist_fixture.gd").TestRunDatabase.new(),"RunDatabase")
    var timer=db.lobbies.lobbyTimer
    var member=db.lobbies.getOwnMemberData()
    var game=mod.game
    var saved=game.curMode
    game.curMode=game.Mode.Lobbies
    timer.readyButton.disabled=true
    mod._sync_strip()
    test._check(not mod.run.disabled and mod.cycle.arm_room(mod),"room shopping without Ready")
    var frame=mod._snapshot()
    test._check(not frame.empty() and not frame.can_finish and not frame.can_combat,"no finish without Ready")
    test._check(not mod.steps.room_ready(mod) and timer.ready_calls==0,"original Ready guard")
    timer.readyButton.disabled=false
    timer.readyButton.hide()
    frame=mod._snapshot()
    test._check(not frame.empty() and not frame.can_finish, "hidden Ready permits shop only")
    timer.readyButton.show()
    for kind in ["handoff","ready","expired","inactive","spectator"]:
        timer.waitingLabel.visible=kind=="handoff"
        member.readyForCombat=kind=="ready"
        timer.remainingRoundTime=0 if kind=="expired" else 45
        timer.timerActive=kind!="inactive"
        db.lobbies.active=kind!="spectator"
        mod._sync_strip()
        click(mod.run)
        test._check(mod.run.disabled and not mod.auto_play and mod.strip_note.visible and mod._snapshot().empty(),"room guard "+kind)
    db.lobbies.active=true
    mod.cycle.reset_room()
    game.curMode=saved
    db.free()
    mod._sync_strip()
