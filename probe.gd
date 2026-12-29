extends SceneTree
# 仅测试用，合成商店与玩家。端口由 Python 夹具动态分配。
class Stock:
    var items = []
    var tilemap = TileMap.new()

    func isTradeActive():
        return false

    func getItems():
        return items


class TestGame:
    extends Node
    signal menu_close
    var options
    var PLAYER = {"INVENTORY": Stock.new()}
    var STORAGEBOX = Stock.new()
    var SELLBOX = {"tradeNode": Stock.new()}
    var draggedItem = null
    var gridStorage
    var rerollRope
    var lastItemDropTime = 0.0
    var canCancelSwitch = false
    var inventoryEditMode = 0
    var replacementPending = false
    var startCombatButton = Button.new()

    func isSwitchToCombatPossible():
        return true

    func isActive():
        return false
    var curRound = 3
    var curClass = 2
    var gold = 4
    var ready_for_shop = false

    func getGold():
        return gold

    func isShopActive():
        return ready_for_shop

    func isMenuOpen():
        return false


class TestOffer:
    var reserved = true
    var item
    var onSale = true
    var bought = false
    var free = false

    func canPlayerReserve():
        return not bought

    func onReserveButtonPressed():
        reserved = not reserved


class PhysicsRope:
    extends Node2D
    var tagSprite
    var grabbed = false
    var rerollReadyTime = 0.0

    func isGrabbed():
        return grabbed


class TestRope:
    extends Button
    var game
    var tag
    var physicsRope
    var rerollReadyTime = 0.0
    var physical_pulls = 0

    func isGrabbed():
        return false

    func onPhysicsRopePulled():
        physical_pulls += 1
        onPulled()

    func onPulled():
        game.gold -= 1


class TestShop:
    extends Node
    var slots = []
    var chooseOneShop = false

    func getRerollCost():
        return 1


class TestItem:
    var occupiedCells = [Vector2(2, 1), Vector2(2, 2)]
    var rotation_degrees = -90.0
    var visible = true
    var placed = false
    var sprite = Sprite.new()

    func isPickingPossible():
        return true

    func getCollisionCells():
        return [Vector2.ZERO, Vector2.RIGHT]

    func isLocked():
        return false

    func getSellPrice():
        return 2

    func getFaceDirection():
        return 3
    var weapon = false

    func getName():
        return "Sample"

    func getTranslatedName(_one_line):
        return "样品"

    func getIndex():
        return 123

    func isBag():
        return false

    func isWeapon():
        return weapon

    func getPrice():
        return 6

    func getSalePrice():
        return 3

    func getGemsNoNull():
        return []

    func getTopLeftCell():
        return occupiedCells[0]


class TestUtil:
    extends Node
    var time = 20.0
    var chineseFont1 = load("res://test.otf" if File.new().file_exists("res://test.otf") else "res://test.ttf")
    var chineseFont2 = load("res://title.ttf")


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
    var combat = _add(main, Node2D.new(), "Combat")
    combat.hide()
    _add(root, TestUtil.new(), "Util")
    var game = _add(root, TestGame.new(), "Game")
    game.options = _add(game, load("res://Options.tscn").instance(), "Options")
    game.options.hide()
    var shop = _add(main, TestShop.new(), "Shop")
    _add(root, TestGame.new(), "InputBlocker")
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
    shop.slots = [{"bought": true}, {"bought": false, "item": owned}, offer]
    var mod = _add(main, load("res://mods/ai_assist/main.gd").new(), "Mod_ai_assist")
    yield(self, "idle_frame")
    _check(not mod.entry.visible, "title")
    _check(mod.bpb_configure() and mod.popup.visible and mod.ask.disabled, "guide")
    load("res://skin_probe.gd").new().verify(self, mod)
    mod.bpb_configure()
    game.emit_signal("menu_close")
    _check(not mod.popup.visible, "menu_close")
    game.ready_for_shop = true
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(mod.entry.visible, "shop")
    mod.entry.emit_signal("pressed")
    _check(mod.entry.clicks == 1 and mod.credits.clicks == 0, "native click isolated")
    var state = mod._snapshot()
    _check(state.shop.size() == 1 and state.shop[0].slot == 2 and state.shop[0].reserved, "retained slots")
    _check(state.shop[0].shape == [[1,1]] and state.shop[0].buyable and state.can_reroll, "shop mask and shape")
    _check(state.shop[0].price == 3 and state.shop[0].sale, "sale price")
    _check(state.board.size() == 1 and state.board[0].rot == 270 and state.board[0].x == 2, "board")
    _check(state.storage.size() == 1 and state.round == 3 and state.gold == 4, "state")
    _check("离线规则" in mod.status.text and mod.http == null and not mod.frames.rows.empty(), "offline rule")
    shop.slots[2].free = true
    _check(mod._snapshot().shop[0].price == 0, "free")
    shop.slots[2].free = false
    game.gold = 1
    mod._offline()
    _check(not "买 " in mod.note.text, "insufficient gold")
    shop.chooseOneShop = true
    mod._offline()
    _check(not "刷新" in mod.note.text and not "开战" in mod.note.text, "skill")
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
    _check(mod.policy.visible_choices(geometry, [place]) == null, "missing cells")
    place.rot = 90
    place.x = 9
    _check(mod.policy.visible_choices(geometry, [place]) == null, "outside")
    _check(mod.policy.visible_choices(state, [{"type":"reroll","probability":0.6},{"type":"reroll","probability":0.4}]) == null, "duplicate")
    _check(mod.policy.visible_choices(state, [{"type":"combat","probability":1,"slot":0}]) == null, "unknown field")
    _check(mod.policy.visible_choices(state, [{"type":"other","probability":1}]) == null, "unknown action")
    mod._offline()
    mod._offer("离线规则", choices, "样品正在打折，买后还剩 1 金。请先确认背包空间。")
    _check(mod.frames.rows.size() == 1 and mod.frames.rows[0].node == sword.sprite, "target frame")
    var capture = OS.get_environment("BPB_ASSIST_SCREEN")
    if not capture.empty():
        yield(VisualServer, "frame_post_draw")
        var screenshot = root.get_texture().get_data()
        screenshot.flip_y()
        _check(screenshot.save_png(capture) == OK, "screenshot")
    mod._start()
    _check(mod.auto_play and mod.next_step > OS.get_ticks_msec(), "countdown")
    var event = InputEventMouseButton.new()
    event.button_index = BUTTON_LEFT
    event.pressed = true
    mod._input(event)
    _check(not mod.auto_play and mod.choices.empty() and mod.frames.rows.empty(), "takeover")
    mod._offline()
    mod._offer("本地", [{"type":"sell","index":1,"probability":1}], "卖出")
    mod._start()
    _check(not mod.auto_play and mod.single.text == "确认卖出", "sale confirmation")
    mod._less()
    mod._toggle()
    _check(mod.delay == 2.5 and not mod.frames.pulse and File.new().file_exists(mod.CFG), "settings")
    mod.ask.emit_signal("pressed")
    for _step in range(80):
        yield(create_timer(0.05), "timeout")
        if mod.http == null:
            break
    _check("规则示例" in mod.note.text and "买 样品" in mod.note.text and not mod.ask.disabled, "loopback")
    mod._ask()
    var first = mod.ticket
    _check(not mod._valid({"schema":"bpb.action.v1","request_id":"other","actions":[],"advice":"ok"}), "wrong id")
    _check(not mod._valid({"schema":"bpb.action.v1","request_id":first,"actions":[],"advice":3}), "bad advice")
    game.gold = 3
    yield(create_timer(0.6), "timeout")
    _check(mod.http == null and "盘面已变化" in mod.note.text, "changed")
    mod._ask()
    mod._close()
    _check(not mod.popup.visible and mod.http == null and mod.ticket == "", "cancel")
    load("res://action_probe.gd").new().run(self, mod.steps)
    mod._open()
    mod._offer("测试", [{"type":"combat","probability":1}], "准备")
    mod._start()
    _check(not mod.auto_play and mod.run.disabled and mod.single.text == "确认开战", "combat requires click")
    mod._offline()
    mod._offer("测试", [{"type":"freeze","probability":1,"slot":2}], "保留")
    mod.delay = 0.5
    mod.run.emit_signal("pressed")
    yield(create_timer(0.2), "timeout")
    _check(offer.reserved, "wait before executing")
    yield(create_timer(0.55), "timeout")
    _check(not offer.reserved and mod.auto_play and mod.settle > 0, "automatic action")
    yield(create_timer(0.9), "timeout")
    _check(mod.auto_play and not mod.choices.empty(), "next decision")
    var key = InputEventKey.new()
    key.scancode = KEY_SPACE
    key.pressed = true
    Input.parse_input_event(key)
    yield(self, "idle_frame")
    _check(not mod.auto_play, "keyboard takeover")
    mod._offline()
    mod._offer("测试", [{"type":"reroll","probability":1}], "刷新")
    mod.single.emit_signal("pressed")
    _check(game.gold == 2 and not mod.auto_play and mod.choices.empty(), "single reroll")
    mod._offline()
    mod._offer("测试", [{"type":"reroll","probability":1}], "刷新")
    mod._start()
    game.gold = 4
    yield(create_timer(0.7), "timeout")
    _check(game.gold == 4 and not mod.auto_play and mod.choices.empty(), "cancel stale auto")
    mod._offline()
    mod._offer("测试", [{"type":"reroll","probability":1}], "刷新")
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
    mod._start()
    physics.grabbed = true
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(not mod.auto_play and mod.frames.rows.empty() and game.gold == 4, "pull takeover")
    physics.grabbed = false
    mod._open()
    mod._offer("测试", [{"type":"reroll","probability":1}], "刷新")
    mod.single.emit_signal("pressed")
    _check(rope.physical_pulls == 1 and game.gold == 3, "physical reroll")
    mod._offline()
    mod._offer("测试", [{"type":"reroll","probability":1}], "刷新")
    physics.queue_free()
    rope.physicsRope = null
    rope.show()
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(mod.frames.rows[0].node == rope.tag.sprite, "return to standard rope")
    game.gridStorage.show()
    mod._offline()
    _check(mod._snapshot().empty() and "普通储物箱" in mod.note.text, "grid storage")
    game.gridStorage.hide()
    mod._close()
    game.draggedItem = sword
    _check(mod._snapshot().empty(), "drag")
    game.draggedItem = null
    mod._open()
    combat.show()
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    _check(mod._snapshot().empty() and not mod.popup.visible, "combat")
    _check(mod.bpb_can_unload() and mod.bpb_unload() and not game.is_connected("menu_close", mod, "_close"), "unload")
    for node in [root.get_node("InputBlocker"), game]:
        for obj in [node.startCombatButton, node.PLAYER.INVENTORY.tilemap, node.STORAGEBOX.tilemap, node.SELLBOX.tradeNode.tilemap]:
            if not obj.is_inside_tree():
                obj.free()
    print("AI_ASSIST checks=", count, " failed=", failed)
    quit(1 if failed else 0)
