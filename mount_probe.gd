extends Reference
const Fixture = preload("res://socket_fixture.gd")
const Helpers = preload("res://recipe_probe.gd")
var helper = Helpers.new()


class PhysicsOwner:
    extends Node2D
    var sockets = []
    var fusing = false


class PhysicsSlot:
    extends Node2D
    func getItem():
        return get_parent()
    func isAvailable():
        return true
    func isEmpty():
        return true


class Cursor:
    extends Node2D
    func _process(_dt):
        # 模拟拖拽物品每帧被原版鼠标逻辑拉离目标。
        global_position = Vector2(500,500)


class PhysicsGem:
    extends Cursor
    var sensor
    var hoveredSocket
    func _process(_dt):
        hoveredSocket = null
        var best = INF
        for area in sensor.get_overlapping_areas():
            var target = area.get_parent()
            var d = global_position.distance_squared_to(target.global_position)
            if target.isAvailable() and d < best:
                best = d
                hoveredSocket = target


func sensor(parent):
    var hit = Area2D.new()
    var shape = CollisionShape2D.new()
    var circle = CircleShape2D.new()
    circle.radius = 18
    shape.shape = circle
    hit.add_child(shape)
    parent.add_child(hit)
    return hit


func physical(test,mod):
    var owner = PhysicsOwner.new()
    var gem = PhysicsGem.new()
    test.root.add_child(owner)
    test.root.add_child(gem)
    for i in range(2):
        var slot = PhysicsSlot.new()
        owner.add_child(slot)
        slot.global_position = Vector2(180+20*i,220)
        owner.sockets.append(slot)
        sensor(slot)
    gem.sensor = sensor(gem)
    mod.sequence.hand = gem
    mod.game.draggedItem = gem
    var step = {"kind":"socket","slot":owner.sockets[1],"action":{"socket":1}}
    var result = ""
    var deadline = OS.get_ticks_msec()+1500
    while OS.get_ticks_msec()<deadline:
        yield(test,"idle_frame")
        result = mod.sequence._aim_gem(mod,step)
        if result!="wait":
            break
    test._check(result=="ok" and gem.sensor.get_overlapping_areas().size()==2,"two real overlapping socket areas")
    test._check(gem.hoveredSocket==step.slot,"native nearest slot during cursor movement")
    mod.sequence.hand = null
    mod.game.draggedItem = null
    owner.queue_free()
    gem.queue_free()


func uid(obj):
    return str(obj.get_instance_id())


func prime(test,mod):
    mod.auto_play = true
    mod.settle = 0
    test._check(mod._read(),"verified root frame")
    var poses = []
    var stock = []
    for row in mod.current.board:
        poses.append({"index":row.index,"uid":row.uid,"gid":row.gid,"x":row.x,"y":row.y,"rot":row.rot})
    for row in mod.current.storage:
        stock.append({"index":row.index,"uid":row.uid,"gid":row.gid})
    mod.layout_round = mod.current.round
    mod.layout_assets = {"before":mod.current.duplicate(true),"stamp":mod.recipes.stamp(mod.current),
        "plan":{"placements":poses,"storage":stock}}
    test._check(mod.recipes.verified(mod,mod.current),"approved geometry before sockets")


func order(mod,owner,gem,index,slot):
    var a = {"type":"socket","index":index,"uid":uid(gem),"host":1,"host_uid":uid(owner),"socket":slot,"probability":1}
    mod._offer(JSON.parse(JSON.print([a])).result,{"phase":"mount","highlights":[]})


func play(test,mod):
    mod._execute()
    var now = OS.get_ticks_msec()
    for k in range(18):
        yield(test.create_timer(0.025),"timeout")
        now += 100
        if mod.sequence.queue.empty():
            break
        mod.sequence.process(mod,now)
    test._check(mod.auto_play and mod.sequence.queue.empty() and mod.mounts.pending!=null,"drop waits for native socket")
    if not mod.auto_play:
        test.quit(1)


func check_mount(test,mod):
    var now = OS.get_ticks_msec()
    mod.mounts.tick(mod,now)
    var last = mod.game.lastItemDropTime
    mod.game.lastItemDropTime = mod.util.time
    mod.mounts.tick(mod,now+125)
    test._check(mod.mounts.pending!=null and not mod.mounts.pending.has("sample"),"wait until native reroll cooldown")
    mod.game.lastItemDropTime = last
    mod.mounts.tick(mod,now+150)
    test._check(mod.mounts.pending!=null,"wait for second stable mount read")
    mod.mounts.tick(mod,now+200)
    test._check(mod.auto_play and mod.mounts.pending==null and mod._read() and mod.recipes.verified(mod,mod.current),"accepted exact socket delta")


func run(test,mod):
    yield(physical(test,mod),"completed")
    var game = mod.game
    var inv = game.PLAYER.INVENTORY
    var box = game.STORAGEBOX
    var old = [inv.items,box.items,game.curRound,game.curClass,game.curLoadout,mod.shop.slots]
    var bag = helper.piece(game,68,0,0,2,4,[])
    var owner = helper.piece(game,123,0,0,2,3,[])
    owner.weapon = true
    var extra = Fixture.GemSlot.new()
    extra.owner = weakref(owner)
    extra.global_position = Vector2(260,510)
    owner.sockets.append(extra)
    var loose = helper.piece(game,86,0,3,1,1,[87])
    var a = helper.piece(game,86,0,0,1,1,[87])
    var b = helper.piece(game,86,0,0,1,1,[87])
    for gem in [loose,a,b]:
        gem.gem = true
        gem.sockets.clear()
        gem.placed = gem==loose
    inv.items = [bag,owner,loose]
    box.items = [b,a]
    bag.contents = [owner,loose]
    owner.adjacent = [loose]
    loose.adjacent = [owner]
    owner.bags = [bag]
    loose.bags = [bag]
    game.curRound = 7
    game.curClass = 1
    game.curLoadout = 2
    mod.shop.slots = []
    prime(test,mod)
    var first = mod.current.duplicate(true)
    test._check(first.board[1].gems_ids==[null,null] and first.storage[0].can_socket and first.board[1].can_socket,"two usable slots")
    test._check(not mod.mounts.complete(first) and not mod._ready_to_fight(),"mount stage required")
    var forged = {"type":"socket","index":2,"uid":uid(loose),"host":1,"host_uid":uid(owner),"socket":0,"probability":1}
    test._check(not mod.policy._legal(first,forged),"leave placed gem alone")
    forged.index = 3
    forged.uid = uid(b)
    test._check(not mod.policy._legal(first,forged),"twin cannot replace owner UID")
    forged.uid = uid(a)
    forged.host_uid = uid(bag)
    test._check(not mod.policy._legal(first,forged),"host UID mismatch")
    helper.finish(mod,[])
    test._check(not mod.auto_play and game.startCombatButton.starts==0,"cannot skip available slots")
    prime(test,mod)
    order(mod,owner,b,4,1)
    mod._execute()
    mod.sequence.process(mod,OS.get_ticks_msec())
    test._check(game.draggedItem==b,"precise gem picked")
    mod._close()
    test._check(game.draggedItem==null and b in box.items and extra.isEmpty() and mod.mounts.pending==null,"takeover before drop")
    prime(test,mod)
    order(mod,owner,b,4,1)
    mod._execute()
    mod.sequence.process(mod,OS.get_ticks_msec())
    extra.open = false
    yield(test,"idle_frame")
    mod.sequence.process(mod,OS.get_ticks_msec()+200)
    extra.open = true
    test._check(not mod.auto_play and b in box.items and extra.isEmpty(),"permission withdrawn after pickup")
    prime(test,mod)
    order(mod,owner,b,4,1)
    b.detect = false
    mod._execute()
    mod.sequence.process(mod,OS.get_ticks_msec())
    for k in range(3):
        yield(test.create_timer(0.025),"timeout")
        mod.sequence.process(mod,OS.get_ticks_msec())
    test._check(game.draggedItem==b and extra.isEmpty(),"no overlap cannot force a socket")
    mod.sequence.process(mod,mod.sequence.deadline+1)
    b.detect = true
    test._check(not mod.auto_play and b in box.items,"missed slot times out safely")
    prime(test,mod)
    order(mod,owner,a,3,0)
    yield(play(test,mod),"completed")
    test._check(owner.sockets[0].getGem()==a and extra.isEmpty() and b in box.items and loose.placed,"exact first slot")
    helper.bind(loose,0,a)
    check_mount(test,mod)
    var second = mod.current.duplicate(true)
    test._check(second.board[1].gems_uids==[uid(a),null] and second.storage.size()==1,"updated ownership")
    test._check(second.board[1].mounts[0].neighbors==[uid(owner),uid(loose)],"mounted adjacency via carrier")
    test._check(second.bindings[0].inputs==[uid(a)] and second.board[2].neighbors.has(uid(a)),"real root to socket bond")
    order(mod,owner,b,3,1)
    yield(play(test,mod),"completed")
    check_mount(test,mod)
    var final = mod.current.duplicate(true)
    test._check(mod.mounts.complete(final) and final.storage.empty(),"all remaining gems in sockets")
    test._check(final.board[1].mounts[0].uid==uid(a) and final.board[1].mounts[1].uid==uid(b),"mounts sorted by slot")
    test._check(final.board[1].mounts[1].neighbors==[uid(owner),uid(loose),uid(a)],"sibling ordering")
    test._check(final.board[1].mounts[0].recipe_products==[87] and final.board[1].mounts[0].can_lock,"mounted recipe and lock")
    var evidence = File.new()
    test._check(evidence.open("res://mount-frames.json",File.WRITE)==OK,"mount observations")
    evidence.store_string(JSON.print([first,second,final]))
    evidence.close()
    var lock = {"type":"lock","index":1,"uid":uid(a),"socket":1,"locked":true,"probability":1}
    test._check(not mod.policy._legal(final,lock),"mounted lock target cannot substitute slot zero")
    lock.socket = 0
    var receipt = {"phase":"recipe","highlights":[],"expected_bindings":[],"expected_special_bindings":[]}
    mod._offer(JSON.parse(JSON.print([lock])).result,receipt)
    test._check(not mod.choices.empty(),"mounted lock offered")
    mod._execute()
    test._check(a.locked and not owner.locked and not b.locked,"native lock affects socketed instance only")
    helper.unbind(loose)
    helper.verify(test,mod)
    test._check(mod._read() and mod._ready_to_fight(),"lock proof includes socketed asset")
    helper.finish(mod,[])
    test._check(mod.auto_play and mod.choices[0].type=="combat","final socket and recipe verified")
    extra.gem = a
    owner.sockets[0].gem = b
    b.socket = owner.sockets[0]
    a.socket = extra
    mod._execute()
    test._check(not mod.auto_play and game.startCombatButton.starts==0,"swapped twins after approval block combat")
    mod._close()
    for node in [bag,owner,loose,a,b]:
        node.sockets.clear()
        node.socket = null
        node.adjacent.clear()
        node.contents.clear()
        node.bags.clear()
        node.sprite.free()
    inv.items = old[0]
    box.items = old[1]
    game.curRound = old[2]
    game.curClass = old[3]
    game.curLoadout = old[4]
    mod.shop.slots = old[5]
