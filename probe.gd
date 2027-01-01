extends "res://assist_fixture.gd"

var failed = 0
var count = 0

func _check(ok, label):
    count += 1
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
    yield(self, "idle_frame")
    _check(not mod.popup.visible and mod.weight_panel == null, "no title or settings popup")
    game.state = game.State.Shop
    game.ready_for_shop = true
    blocker.blocked = true
    yield(self, "idle_frame")
    _check(mod.popup.visible and mod.run.disabled, "shop strip visible while native action blocked")
    blocker.blocked = false
    yield(self, "idle_frame")
    _check(mod.popup.visible and not mod.run.disabled and mod.run.text == "自动", "shop auto entry")
    _check(mod.popup.rect_size == Vector2(286,56) and mod.popup.get_child_count() == 5, "only auto delay controls")
    var fixture = _add(root, load("res://weight_probe.gd").new(), "WeightFixture")
    fixture.seed_profile()
    load("res://skin_probe.gd").new().verify(self, mod)
    mod.delay = 10.0
    mod.run.emit_signal("pressed")
    _check(mod.run.clicks == 1 and mod.credits.clicks == 0 and mod.auto_play and mod.preparing, "native auto click isolated")
    _check(mod.run.text == "停止", "stop caption")
    _check(mod._snapshot().board[0].has("uid"), "P3 instance")
    _check(mod._snapshot().board[0].gems_ids == [null] and mod._snapshot().health == 25, "P3 slots")
    _check(mod.policy.score_line({"count":1000,"wins":687,"candidates":10}).find("68.7%") >= 0, "win rate")
    for _step in range(80):
        yield(create_timer(0.05), "timeout")
        if not mod.auto_play or not mod.choices.empty():
            break
    _check(is_instance_valid(mod.installed_notice),"verified upgrade notice")
    _check(mod.auto_play and mod.launcher.ready and not mod.launcher.waiting and not mod.choices.empty() and mod.next_step > OS.get_ticks_msec(), "mock P3 response and countdown")
    _check(mod.policy.marks(mod.current, {"phase":"layout","highlights":[]}) == null, "no fake odds")
    _check(mod.policy.marks(mod.current, {"phase":"shop","highlights":[{"type":"buy","slot":99,"probability":1}]}) == null, "invalid highlight")
    var event = InputEventMouseButton.new()
    event.button_index = BUTTON_LEFT
    event.pressed = true
    event.position = mod.less_button.get_global_rect().position + Vector2(10,10)
    mod._input(event)
    mod.delay = 1.0
    mod.less_button.emit_signal("pressed")
    _check(mod.auto_play and mod.delay == 0.5 and File.new().file_exists(mod.CFG), "delay click never takes over")
    event.position = Vector2(1000,700)
    mod._input(event)
    _check(not mod.auto_play and mod.popup.visible and mod.choices.empty() and mod.frames.rows.empty(), "outside click takes over but strip remains")
    var state = mod._snapshot()
    _check(state.shop.size() == 1 and state.shop[0].slot == 2 and state.shop[0].reserved, "retained slots")
    _check(state.shop[0].shape == [[1,1]] and state.shop[0].buyable and state.can_reroll, "shop mask and shape")
    _check(state.shop[0].price == 3 and state.shop[0].sale, "sale price")
    _check(state.board.size() == 1 and state.board[0].rot == 270 and state.board[0].x == 2, "board")
    _check(state.storage.size() == 1 and state.round == 3 and state.gold == 4, "state")
    shop.slots[2].free = true
    offer.onSale = false
    offer.price = offer.normalPrice
    offer.priceLabel.text = "0"
    _check(mod._snapshot().shop[0].price == 0, "free")
    shop.slots[2].free = false
    offer.onSale = true
    offer.price = offer.salePrice
    offer.priceLabel.text = "6"
    game.gold = 1
    _check(not mod._snapshot().shop[0].buyable, "insufficient gold")
    shop.chooseOneShop = true
    _check(mod._snapshot().choose_one and not mod.policy._legal(mod._snapshot(), {"type":"combat","probability":1}), "skill menu")
    shop.chooseOneShop = false
    game.gold = 4
    var choices = [{"type":"freeze","slot":2,"probability":0.05},{"type":"buy","slot":2,"probability":0.95}]
    _check(mod.policy.visible_choices(state, choices).size() == 1, "strict five percent")
    _check(mod.policy.visible_choices(state, [{"type":"buy","slot":1,"probability":1}]) == null, "empty slot")
    _check(mod.policy.visible_choices(state, [{"type":"buy","slot":2,"probability":0.8}]) == null, "invalid sum")
    _check(mod.policy.visible_choices(state, [{"type":"sell","index":-1,"probability":1}]) == null, "illegal index")
    var geometry = state.duplicate(true)
    geometry.board[0].bag = true
    var place = {"type":"place","index":1,"x":2,"y":1,"rot":90,"probability":1}
    _check(mod.policy.visible_choices(geometry, [place]) != null, "rotated placement")
    place.rot = 0
    _check(mod.policy.visible_choices(geometry, [place]) != null, "item layer permits floating")
    _check(mod.policy.visible_choices(state,[place]) == null,"overlapping items forbidden")
    place.rot = 90
    place.x = 9
    _check(mod.policy.visible_choices(geometry, [place]) == null, "outside")
    _check(mod.policy.visible_choices(state, [{"type":"reroll","probability":0.6},{"type":"reroll","probability":0.4}]) == null, "duplicate")
    _check(mod.policy.visible_choices(state, [{"type":"combat","probability":1,"slot":0}]) == null, "unknown field")
    _check(mod.policy.visible_choices(state, [{"type":"other","probability":1}]) == null, "unknown action")
    _check(mod._read(), "read actual P3 frame")
    mod.frames.highlight(mod, [{"type":"buy","slot":2,"probability":0.95}])
    _check(mod.frames.rows.size() == 1 and mod.frames.rows[0].node == sword.sprite, "target frame")
    var purchase = {"type":"buy","slot":2,"x":0,"y":0,"rot":0,"probability":0.10}
    mod.frames.highlight(mod, [{"type":"freeze","slot":2,"probability":0.09999},purchase], purchase)
    _check(mod.frames.rows.size() == 2 and mod.frames.rows[1].node == sword.sprite, "10 percent threshold")
    _check(mod.frames.rows[0].planned and mod.frames.rows[0].bounds == Rect2(0,0,2,1), "single buy destination")
    var original_shape = mod.current.storage[0].shape
    mod.current.storage[0].shape = [[1,0,0],[1,1,1]]
    var planned = {"type":"place","index":1,"x":3,"y":2,"rot":90,"probability":1}
    mod.frames.highlight(mod, [], planned)
    var destination = mod.frames.rows[0]
    _check(mod.frames.rows.size() == 1 and destination.planned and destination.bounds == Rect2(3,2,2,3), "one rotated L bounding rectangle")
    destination.node.cell_size = Vector2(80,80)
    destination.node.scale = Vector2(0.5,0.5)
    destination.node.position = Vector2(40,15)
    _check(mod.frames._rect(destination) == Rect2(160,95,80,120), "board transform")
    mod.frames.highlight(mod, [planned], planned)
    _check(mod.frames.rows.size() == 2 and mod.frames.rows[0].planned and mod.frames.rows[1].node == game.STORAGEBOX.items[0].sprite, "place target and one gold outline")
    mod.frames.highlight(mod, [], {"type":"arrange","plan":{"placements":[planned,purchase]}})
    _check(mod.frames.rows.size() == 2 and mod.frames.rows[0].bounds == Rect2(3,2,2,3) and mod.frames.rows[1].bounds == Rect2(0,0,2,1), "one outline per item in batch")
    mod.current.storage[0].shape = original_shape
    mod.frames.highlight(mod, choices)

    var capture = OS.get_environment("BPB_ASSIST_SCREEN")
    if not capture.empty():
        yield(VisualServer, "frame_post_draw")
        var screenshot = root.get_texture().get_data()
        screenshot.flip_y()
        _check(screenshot.save_png(capture) == OK, "screenshot")
    mod._close()
    # 实际回环请求。临时阻塞两帧后，同一盘也必须从头预览。
    mod.delay = 0.1
    owned.bag = true
    owned.placed = false
    game.PLAYER.INVENTORY.items.erase(owned)
    game.STORAGEBOX.items.append(owned)
    mod.run.emit_signal("pressed")
    for _i in range(100):
        yield(create_timer(0.01),"timeout")
        if mod.next_step > 0:
            break
    _check(mod.phase == "layout" and mod.next_step >= OS.get_ticks_msec() + 2900, "initial three second review")
    blocker.blocked = true
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(mod.auto_play and mod.next_step == 0 and mod.frames.rows.empty(), "interrupt preview")
    blocker.blocked = false
    var resumed = mod.settle
    for _i in range(80):
        yield(create_timer(0.01), "timeout")
        if mod.next_step > 0:
            break
    _check(mod.phase == "layout" and mod.next_step >= resumed + 3000 and mod.next_step >= OS.get_ticks_msec() + 2900, "full review after two blocked frames")
    _check(mod.layout_round == -1, "preview is not a completed layout")
    # 模拟已落位盘面，核验通过后才允许开战按普通延迟执行。
    if mod.choices.empty():
        quit(1)
        return
    var witness = {"before":mod.current,"mode":"verify","plan":mod.choices[0].plan,"earliest":0,"deadline":OS.get_ticks_msec()+4000}
    mod._cancel()
    mod.next_step = 0
    game.STORAGEBOX.items.erase(owned)
    game.PLAYER.INVENTORY.items.append(owned)
    owned.placed = true
    mod.arrangement = witness
    mod._verify_arrangement(OS.get_ticks_msec())
    _check(mod.layout_round == -1, "wait for a second stable frame")
    mod._verify_arrangement(OS.get_ticks_msec()+50)
    _check(mod.layout_round == game.curRound, "verified layout completed")
    yield(load("res://ipc_probe.gd").new().after_layout(self,mod),"completed")
    mod._schedule()
    _check(mod.next_step < OS.get_ticks_msec() + 200, "verified layout need not wait twice")
    mod._close()
    owned.bag = false
    mod.delay = 1.0
    mod.run.emit_signal("pressed")
    for i in range(3):
        yield(self,"idle_frame")
    var first = mod.ticket
    _check(not mod._valid({"schema":"bpb.action.v1","request_id":"other","actions":[],"advice":"ok"}), "wrong id")
    _check(not mod._valid({"schema":"bpb.action.v1","request_id":first,"actions":[],"advice":3}), "bad advice")
    mod.run.emit_signal("pressed")
    _check(mod.popup.visible and not mod.launcher.waiting and mod.ticket == "", "stop cancels request, strip remains")
    load("res://arrange_probe.gd").new().run(self, mod.policy, mod.arranger, mod.steps)
    mod.auto_play = true
    _check(mod._read(),"unverified board snapshot")
    mod._offer([{"type":"combat","probability":1}],{"phase":"combat","highlights":[],"wins":1,"count":1000,"candidates":1})
    _check(not mod.auto_play and game.startCombatButton.starts==0,"reject combat before layout")
    var actions = load("res://action_probe.gd").new()
    mod.set_process(false)
    yield(actions.run(self, mod), "completed")
    load("res://recipe_probe.gd").new().run(self,mod)
    yield(load("res://mount_probe.gd").new().run(self,mod),"completed")
    mod.set_process(true)
    mod.delay = 10.0
    _prime(mod, {"type":"combat","probability":1})
    _check(mod.auto_play and mod.policy.visible_choices(mod.current, [{"type":"store_all","probability":1}]) != null, "P3 rearrange")
    mod._execute()
    _check(game.startCombatButton.starts == 1 and mod.auto_play and mod.cycle.waiting and mod.popup.visible, "switch pending retains stop")
    game.canCancelSwitch = true
    yield(self, "idle_frame")
    _check(mod.popup.visible and not mod.run.disabled, "can stop during cancelled switch")
    event.position = Vector2(1000,700)
    mod._input(event)
    _check(not mod.auto_play and not mod.cycle.waiting and mod.popup.visible, "manual cancel does not erase strip")
    game.canCancelSwitch = false
    yield(self, "idle_frame")
    _check(mod.popup.visible and not mod.run.disabled and mod.run.text == "自动", "can resume after cancel")
    _prime(mod, {"type":"combat","probability":1})
    mod._execute()
    _check(game.startCombatButton.starts == 2 and mod.auto_play and mod.cycle.waiting, "restarted automatic combat")
    game.ready_for_shop = false
    game.state = game.State.Combat
    combat.show()
    combat.phase = combat.Phase.RoundResult
    yield(self, "idle_frame")
    _check(mod.auto_play and not mod.popup.visible and combat.skips == 0, "await result")
    combat.phase = combat.Phase.RoundResultSkippable
    blocker.blocked = true
    yield(self, "idle_frame")
    _check(combat.skips == 0, "result blocked")
    blocker.blocked = false
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(combat.skips == 1 and mod.auto_play, "skip once")
    game.curRound += 1
    game.state = game.State.Shop
    game.ready_for_shop = true
    blocker.blocked = true
    yield(self, "idle_frame")
    _check(mod.auto_play and mod.popup.visible and mod.choices.empty(), "shop strip reappears before combat scene hides")
    combat.hide()
    blocker.blocked = false
    for _step in range(60):
        yield(create_timer(0.05), "timeout")
        if not mod.choices.empty():
            break
    _check(mod.auto_play and mod.current.round == 4 and mod.next_step > 0 and mod.popup.visible, "mock P3 resumes next shop")
    _prime(mod, {"type":"combat","probability":1})
    mod._execute()
    game.state = game.State.Combat
    combat.show()
    combat.phase = combat.Phase.RunResultSkippable
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(not mod.auto_play and combat.skips == 2 and game.startCombatButton.starts == 3, "final result stops")
    game.state = game.State.Shop
    combat.hide()
    for _i in range(12):
        _prime(mod, {"type":"freeze","probability":1,"slot":2})
        mod._execute()
    _check(mod.auto_play and offer.reserved, "more than ten automatic actions")
    mod._close()
    mod.delay = 0.5
    _prime(mod, {"type":"freeze","probability":1,"slot":2})
    yield(create_timer(0.2), "timeout")
    _check(offer.reserved, "wait before executing")
    yield(create_timer(0.36), "timeout")
    _check(not offer.reserved and mod.auto_play and mod.settle > 0, "automatic action")
    yield(create_timer(0.4), "timeout")
    _check(mod.auto_play and not mod.choices.empty(), "next decision")
    var key = InputEventKey.new()
    key.scancode = KEY_SPACE
    key.pressed = true
    mod.run.release_focus()
    mod.less_button.release_focus()
    mod.more_button.release_focus()
    mod._input(key)
    _check(not mod.auto_play and mod.popup.visible, "keyboard takeover")
    game.gold = 4
    _prime(mod, {"type":"reroll","probability":1})
    var expected_gold = game.gold
    game.gold = 5
    mod._execute()
    _check(game.gold == expected_gold + 1 and mod.auto_play and mod.choices.empty(), "stale P3 reanalyses instead of acting")
    mod._close()
    game.gold = 4
    _prime(mod, {"type":"reroll","probability":1})
    _check(mod.frames.rows[0].node == rope.tag.sprite, "standard rope")
    var physics = _add(shop, PhysicsRope.new(), "Physics")
    physics.tagSprite = _add(physics, Sprite.new(), "Moving")
    rope.hide()
    rope.physicsRope = physics
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(mod.frames.rows[0].node == physics.tagSprite, "transfer to physics rope")
    physics.rerollReadyTime = 30.0
    _check(not mod._snapshot().can_reroll, "rope cooldown")
    physics.rerollReadyTime = 0.0
    physics.grabbed = true
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(not mod.auto_play and mod.frames.rows.empty() and game.gold == 4 and mod.popup.visible, "pull takeover")
    physics.grabbed = false
    _prime(mod, {"type":"reroll","probability":1})
    mod._execute()
    _check(rope.physical_pulls == 1 and game.gold == 3, "physical reroll")
    _prime(mod, {"type":"reroll","probability":1})
    physics.queue_free()
    rope.physicsRope = null
    rope.show()
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(mod.frames.rows[0].node == rope.tag.sprite, "return to standard rope")
    mod._close()
    yield(load("res://ipc_probe.gd").new().run(self, mod), "completed")
    yield(fixture.run(self, mod), "completed")
    game.draggedItem = sword
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(mod._snapshot().empty() and mod.popup.visible and mod.run.disabled, "drag blocks action, not strip")
    game.draggedItem = null
    game.state = game.State.Combat
    combat.show()
    yield(self, "idle_frame")
    _check(mod._snapshot().empty() and not mod.popup.visible, "combat")
    _check(mod.bpb_can_unload() and mod.bpb_unload() and not game.is_connected("menu_close", mod, "_menu_closed"), "unload")
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(not is_instance_valid(mod.weight_panel), "queued panel was freed")
    for node in [root.get_node("InputBlocker"), root.get_node("ItemBook"),root.get_node("CustomRules"), game]:
        for obj in [node.startCombatButton, node.PLAYER.INVENTORY.tilemap, node.STORAGEBOX.tilemap, node.SELLBOX.tradeNode.tilemap]:
            if not obj.is_inside_tree():
                obj.free()
    print("AI_ASSIST checks=", count, " failed=", failed)
    quit(1 if failed else 0)


func _prime(mod, action):
    # Fixture-only injection through the same native validation/action path.
    mod.auto_play = true
    _check(mod._read(), "prepare exact P3 frame")
    var phase = "combat" if action.type == "combat" else "shop"
    var decision = {"phase":phase, "highlights":[action], "confidence":1.0}
    if phase == "combat":
        var row = mod.current.board[0]
        var pose = {"uid":row.uid,"index":row.index,"gid":row.gid,"x":row.x,"y":row.y,"rot":row.rot}
        var bench = []
        for other in mod.current.storage:
            bench.append({"uid":other.uid,"index":other.index,"gid":other.gid})
        mod.layout_assets = {"before":mod.current,"plan":{"placements":[pose],"storage":bench}}
        mod.layout_round = mod.current.round
        mod.layout_assets.stamp = mod.recipes.stamp(mod.current)
        decision.expected_bindings = mod.current.bindings
        decision["count"] = 1000
        decision["wins"] = 613
        decision["candidates"] = 10
        decision["highlights"] = []
        decision["confidence"] = null
    mod._offer([action], decision)
    mod._sync_strip()
    _check(not mod.choices.empty(), "fixture action accepted")
