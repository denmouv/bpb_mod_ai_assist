extends "res://assist_fixture.gd"

var failed = 0
var count = 0


func _check(ok, label):
    count += 1
    if ok:
        print("PASS: ",label)
    if not ok:
        print("FAILED: ", label)
        failed += 1


func _add(parent, node, key):
    node.name = key
    parent.add_child(node)
    return node


func _init():
    call_deferred("_run")


func _run():
    _check(ProjectSettings.load_resource_pack("res://candidate.zip", true), "runtime mount")
    var main = _add(root, Node.new(), "Main")
    var combat = _add(main, TestCombat.new(), "Combat")
    combat.hide()
    _add(root, TestUtil.new(), "Util")
    var game = _add(root, TestGame.new(), "Game")
    game.options = _add(game, load("res://Options.tscn").instance(), "Options")
    game.options.hide()
    var shop = _add(main, TestShop.new(), "Shop")
    var blocker = _add(root, TestGame.new(), "InputBlocker")
    _add(root, TestGame.new(), "ItemBook")
    _add(root, TestGame.new(), "CustomRules")
    _add(root, Crafting.new(), "CraftingManager")
    game.STORAGEBOX.game = game
    _add(shop, Node.new(), "Reroll")
    var rope = _add(shop.get_node("Reroll"), TestRope.new(), "RerollRope")
    rope.game = game
    game.rerollRope = rope
    game.gridStorage = _add(shop, Control.new(), "Grid")
    game.gridStorage.hide()
    _add(shop.get_node("Reroll/RerollRope"), Node.new(), "Tag")
    rope.tag = {"sprite": _add(shop.get_node("Reroll/RerollRope/Tag"), Sprite.new(), "Tag")}
    _add(shop, game.startCombatButton, "Start")
    _add(shop, game.PLAYER.INVENTORY.tilemap, "Tilemap")
    var owned = TestItem.new()
    owned.placed = true
    var sword = TestItem.new()
    sword.weapon = true
    game.PLAYER.INVENTORY.items.append(owned)
    game.STORAGEBOX.items.append(TestItem.new())
    for item in [owned,sword,game.STORAGEBOX.items[0]]:
        item.game = game
    var icon = Image.new()
    icon.create(120, 84, false, Image.FORMAT_RGB8)
    icon.fill(Color("#895538"))
    var texture = ImageTexture.new()
    texture.create_from_image(icon)
    sword.sprite.texture = texture
    sword.sprite.position = Vector2(1490, 458)
    _add(shop, sword.sprite, "Sword")
    _add(shop, owned.sprite, "Owned")
    _add(shop, game.STORAGEBOX.items[0].sprite, "Storage")
    var offer = TestOffer.new()
    offer.item = sword
    shop.slots = [{"bought": true}, {"bought": false, "item": null}, offer]
    var mod = _add(main, load("res://mods/ai_assist/main.gd").new(), "Mod_ai_assist")
    mod.set_process(false)
    _room_carry_tests(mod)
    mod.set_process(false)
    _check(mod.bpb_unload(),"fixture cleanup")
    for node in [root.get_node("InputBlocker"), root.get_node("ItemBook"),root.get_node("CustomRules"), game]:
        for obj in [node.startCombatButton, node.PLAYER.INVENTORY.tilemap,node.STORAGEBOX.tilemap,node.SELLBOX.tradeNode.tilemap]:
            if not obj.is_inside_tree():
                obj.free()
    print("ROOM_AUTO_CARRY checks=",count," failed=",failed)
    quit(1 if failed else 0)


func _room_carry_tests(mod):
    mod.set_process(false)
    mod._close()
    var game = mod.game
    var combat = mod.combat
    var blocker = mod.blocker
    var old_mode = game.curMode
    var old_round = game.curRound
    var old_state = game.state
    var old_ready = game.ready_for_shop
    var old_visible = combat.visible
    game.menu_open=false
    game.ready_for_shop=true
    game.state=game.State.Shop
    game.curRound=1
    combat.hide()
    blocker.blocked=false
    var db = _add(root,TestRunDatabase.new(),"RunDatabase")
    var lobby = db.lobbies
    var timer = lobby.lobbyTimer
    var member = lobby.getOwnMemberData()
    game.curMode=game.Mode.Lobbies
    _check(not game.isSwitchToCombatPossible() and mod.steps.room_state(mod)=="eligible","room uses Ready not normal combat")
    # Explicit room Auto was on; native timer expires before any model Ready.
    _check(mod.cycle.arm_room(mod),"observe true active local room origin")
    mod.room_auto_requested=true
    mod.auto_play=true
    timer.remainingRoundTime=0.0
    timer.timerActive=false
    mod._process(0)
    _check(mod.room_auto_requested and not mod.auto_play and mod.cycle.waiting and timer.ready_calls==0 and mod.ticket=="","natural countdown suspends before commerce, without clicking Ready")
    game.emit_signal("menu_close")
    _check(mod.room_auto_requested and mod.cycle.waiting and mod.run.text=="停止","countdown native UI close retains explicit Auto")
    var previous_skips = combat.skips
    game.state=game.State.Combat
    combat.show()
    combat.phase=combat.Phase.RoundResultSkippable
    mod._process(0)
    _check(mod.room_auto_requested and not mod.auto_play and combat.skips==previous_skips+1 and timer.ready_calls==0,"same native combat result keeps intent and no Ready")
    game.state=game.State.Shop
    game.curRound=2
    timer.remainingRoundTime=45.0
    timer.timerActive=true
    blocker.blocked=true
    mod._process(0)
    _check(mod.room_auto_requested and not mod.auto_play and mod.cycle.waiting,"next room shop waits for actual native readiness")
    combat.hide()
    blocker.blocked=false
    mod._process(0)
    _check(mod.room_auto_requested and mod.auto_play and not mod.cycle.waiting and timer.ready_calls==0,"same room round1 to2 inherits true without own Ready")
    game.emit_signal("menu_close")
    _check(mod.room_auto_requested and not mod.auto_play and mod.cycle.waiting,"late next-round UI close before first actual frame retains intent")
    mod._process(0)
    mod.cycle.finish_room_handoff(mod)
    game.emit_signal("menu_close")
    _check(not mod.room_auto_requested and not mod.auto_play and not mod.cycle.waiting,"ordinary room UI close after handoff stops")
    # Own Ready also waits without a fixed five-second timeout or a second click.
    game.curRound=1
    _check(mod.cycle.arm_room(mod),"observe second explicit room Auto origin")
    mod.room_auto_requested=true
    mod.auto_play=true
    timer.onReadyPressed() # synthetic local native callback, no real room action
    _check(mod.steps.room_state(mod)=="ready" and timer.ready_calls==1,"fixture local Ready positive")
    mod.cycle.pause_room(mod)
    mod.cycle.room_tick(mod,OS.get_ticks_msec()+90000)
    mod._process(0)
    _check(mod.room_auto_requested and not mod.auto_play and mod.cycle.waiting and timer.ready_calls==1 and mod.ticket=="","room Ready wait never times out, buys, re-readies or un-readies")
    mod._toggle_auto()
    _check(member.readyForCombat and timer.ready_calls==1 and not mod.room_auto_requested,"manual stop never un-readies")
    member.readyForCombat=false
    game.curRound=2
    mod._process(0)
    _check(not mod.room_auto_requested and not mod.auto_play and timer.ready_calls==1,"room next round inherits off")
    # Exercise actual main._execute -> room_ready after verified original layout.
    # The synthetic fixture uses one ordinary on-board bag; no model or game.
    game.curRound=1
    var saved_slots = mod.shop.slots
    mod.shop.slots = []
    var bag = game.PLAYER.INVENTORY.items[0]
    var saved_bag = [bag.bag,bag.gid,bag.direction,bag.occupiedCells]
    bag.bag=true
    bag.gid=11
    bag.direction=0
    bag.occupiedCells=[Vector2(2,1),Vector2(3,1)]
    _check(mod.cycle.arm_room(mod),"arm room route exact eligible state")
    mod.room_auto_requested=true
    mod.auto_play=true
    _check(mod._read(),"read actual room final board fixture")
    if not mod.current.empty():
        var placements = []
        var bench = []
        for row in mod.current.board:
            placements.append({"uid":row.uid,"index":row.index,"gid":row.gid,"x":row.x,"y":row.y,"rot":row.rot})
        for row in mod.current.storage:
            bench.append({"uid":row.uid,"index":row.index,"gid":row.gid})
        mod.layout_round=mod.current.round
        mod.layout_assets={"before":mod.current,"plan":{"placements":placements,"storage":bench},"stamp":mod.recipes.stamp(mod.current)}
        mod.phase="combat"
        mod.choices=[{"type":"combat","probability":1}]
        _check(mod._ready_to_fight(),"actual original final layout and binding proof")
        var starts = game.startCombatButton.starts
        mod._execute()
        _check(timer.ready_calls==2 and member.readyForCombat and game.startCombatButton.starts==starts and mod.cycle.waiting and mod.room_auto_requested and not mod.auto_play,"real main route marks Ready exactly once after verified layout, never starts combat")
    mod._close()
    member.readyForCombat=false
    mod.shop.slots=saved_slots
    bag.bag=saved_bag[0]
    bag.gid=saved_bag[1]
    bag.direction=saved_bag[2]
    bag.occupiedCells=saved_bag[3]
    # Direct Combat when countdown and UI transition occurred between frames.
    game.curRound=1
    _check(mod.cycle.arm_room(mod),"arm direct native combat transition")
    mod.room_auto_requested=true
    mod.auto_play=true
    game.state=game.State.Combat
    combat.phase=combat.Phase.Combat
    mod._process(0)
    _check(mod.room_auto_requested and not mod.auto_play and mod.cycle.waiting,"observed Combat itself proves natural room boundary")
    mod._close()
    # Real menu, survival prompt, title/new run, wrong round and membership loss stop.
    for reason in ["menu","survival","title","jump","leave"]:
        game.curRound=1
        game.state=game.State.Shop
        _check(mod.cycle.arm_room(mod),"arm fixture room guard "+reason)
        mod.room_auto_requested=true
        mod.auto_play=true
        if reason=="menu":
            game.menu_open=true
        elif reason=="survival":
            game.state=game.State.Combat
            combat.show()
            combat.survivalPromptActive=true
        elif reason=="title":
            game.state=game.State.Title
        elif reason=="jump":
            game.curRound=3
        else:
            lobby.active=false
        mod._process(0)
        _check(not mod.room_auto_requested and not mod.auto_play and not mod.cycle.waiting,"no room carry through "+reason)
        game.menu_open=false
        combat.survivalPromptActive=false
        combat.hide()
        lobby.active=true
    game.state=game.State.Shop
    game.curRound=1
    mod._process(0)
    _check(not mod.room_auto_requested and not mod.auto_play and mod.ticket=="","new room run starts off")
    # Normal original cycle has not changed, no room intent or Ready routing.
    game.curMode=game.Mode.Unranked
    mod.auto_play=true
    mod.current={"round":1}
    mod.cycle.enter(mod)
    game.curRound=2
    mod.cycle.tick(mod,OS.get_ticks_msec())
    _check(mod.auto_play and not mod.room_auto_requested and not mod.cycle.waiting,"original normal mode carries as before")
    mod._close()
    db.free()
    game.curMode=old_mode
    game.curRound=old_round
    game.state=old_state
    game.ready_for_shop=old_ready
    combat.visible=old_visible
    mod.set_process(true)
