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
    _finish_tests(mod)
    mod.set_process(false)
    _check(mod.bpb_unload(),"fixture cleanup")
    for node in [root.get_node("InputBlocker"), root.get_node("ItemBook"),root.get_node("CustomRules"), game]:
        for obj in [node.startCombatButton, node.PLAYER.INVENTORY.tilemap,node.STORAGEBOX.tilemap,node.SELLBOX.tradeNode.tilemap]:
            if not obj.is_inside_tree():
                obj.free()
    print("FINISH_SAFETY checks=",count," failed=",failed)
    quit(1 if failed else 0)



func _finish_tests(mod):
    var game=mod.game
    game.state=game.State.Shop
    game.ready_for_shop=true
    game.inventoryEditMode=0
    mod.combat.hide()
    mod.blocker.blocked=false
    var old_owned=game.PLAYER.INVENTORY.items[0]
    var bag=TestItem.new();bag.game=game;bag.gid=11;bag.bag=true;bag.placed=true
    bag.sprite.free()
    game.PLAYER.INVENTORY.items.append(bag)
    mod.rules.restricted=false
    var state=mod._snapshot()
    _check(not state.empty() and state.can_finish and state.can_combat and state.can_store_all,"ordinary populated board still enters original P3 clear")
    bag.moving=true
    state=mod._snapshot()
    _check(state.can_finish and not state.can_store_all and mod.capture_pending,"transient bag move does not change actual Game FINISH legality")
    mod.auto_play=true
    _check(not mod._read() and mod.auto_play and mod.settle>0,"capture waits for transient bag without sending or clearing")
    bag.moving=false
    _check(mod._read() and mod.current.can_store_all,"native movable bag recovered; original clear allowed")
    # Mechanical worker reply from actual new contract. No actual model in Godot fixture.
    var blocked=mod.current.duplicate(true);blocked.can_store_all=false
    mod.current=blocked
    var wait={"phase":"wait","wait_reason":"finish_clear_pending","actions":[]}
    mod.policy.review(mod,[],wait)
    _check(mod.auto_play and mod.phase=="wait" and mod.cycle.clear_deadline>0 and mod.settle>0 and game.startCombatButton.starts==0,"real transaction waits without keep-layout or Ready")
    var first_deadline=mod.cycle.clear_deadline
    mod.policy.review(mod,[],wait)
    _check(mod.cycle.clear_deadline==first_deadline,"repeated wait never extends deadline")
    mod.current=state.duplicate(true);mod.current.can_store_all=true
    # Actual physical board differs only permission; same selected FINISH
    # follows existing store-all and no direct combat instruction.
    mod.current=mod._snapshot()
    var clear={"phase":"shop","actions":[{"type":"store_all","probability":1}],"confidence":null,"highlights":[]}
    mod.policy.review(mod,clear.actions,clear)
    _check(mod.auto_play and mod.phase=="shop" and not mod.choices.empty() and mod.choices[0].type=="store_all" and game.startCombatButton.starts==0,"permission regained continues normal P3 entry")
    mod._close()
    mod.auto_play=true;mod.current=blocked
    mod.policy.review(mod,[],wait)
    _check(mod.cycle.clear_timed_out(mod,mod.cycle.clear_deadline) and not mod.auto_play and game.startCombatButton.starts==0,"timeout stops without force combat")
    mod.auto_play=true;mod.current=blocked
    var bad=wait.duplicate(true);bad.wait_reason="other"
    mod.policy.review(mod,[],bad)
    _check(not mod.auto_play,"unknown wait receipt rejected")
    mod.auto_play=true;mod.current=blocked
    mod.policy.review(mod,[],wait)
    var changed=blocked.duplicate(true);changed.gold+=1
    mod.current=changed
    mod.policy.review(mod,[],wait)
    _check(not mod.auto_play and game.startCombatButton.starts==0,"material change during wait stops")
    game.curRound+=1
    mod.auto_play=true;mod.phase="shop"
    state=mod._snapshot()
    mod.cycle.shop_completed(mod,state)
    var identical=state.duplicate(true);identical.can_reroll=not identical.can_reroll
    _check(not mod.cycle.shop_progress(mod,identical) and not mod.auto_play,"completed no real state change stops without retry even transient flag differs")
    mod.auto_play=true;mod.phase="shop"
    var a=mod._snapshot();var b=a.duplicate(true);b.gold+=1
    mod.cycle.shop_completed(mod,a)
    _check(mod.cycle.shop_progress(mod,b),"genuine changed state accepted")
    _check(mod.cycle.shop_progress(mod,b),"no-action observation not counted")
    mod.cycle.shop_completed(mod,b)
    _check(mod.cycle.shop_progress(mod,a),"first return accepted")
    mod.cycle.shop_completed(mod,a)
    _check(mod.cycle.shop_progress(mod,b),"second changed cycle step accepted")
    mod.cycle.shop_completed(mod,b)
    _check(not mod.cycle.shop_progress(mod,a) and not mod.auto_play and game.startCombatButton.starts==0,"third state visit stop, never force combat")
    mod.auto_play=true;mod.phase="shop"
    var novel=mod._snapshot()
    var pass_novel=true
    for i in range(260):
        var nxt=novel.duplicate(true);nxt.gold+=1
        mod.cycle.shop_completed(mod,novel)
        pass_novel=pass_novel and mod.cycle.shop_progress(mod,nxt)
        novel=nxt
    _check(pass_novel and mod.auto_play and mod.cycle.progress_visits.size()==256,"bounded memory, 260 novel completed actions do not force or stop")
    var m={"merchant":{"finish_offered":true,"finish_probability":0.4,"selected_group":2,"group_mass":[0,0,0.6],"chosen":"switch","verified_actions":12}}
    _check("40.0%" in mod.cycle.shop_diagnostic(m) and "60.0%" in mod.cycle.shop_diagnostic(m),"display actual conditional choice and group sum distinctly")
    mod.policy.review(mod,[],{"phase":"hold","stop_reason":"shop_unverified_action"})
    _check(not mod.auto_play and "不重试交易" in mod.run.hint_tooltip,"native classified hold explicit no retry")
    mod._close()
