extends Reference
const Fixture = preload("res://assist_fixture.gd")


func make(game,gid,bag=false):
    var item = Fixture.TestItem.new()
    item.game = game
    item.gid = gid
    item.bag = bag
    item.sprite.free()
    return item


func act(test,mod,action,expect="done"):
    var seq = mod.sequence
    mod.objects = mod._identity()
    action.probability = 1
    var started = seq.begin(mod,action)
    test._check(started or expect=="error","start "+action.type)
    var result = "wait"
    var now = OS.get_ticks_msec()
    for _i in range(32):
        yield(test,"idle_frame")
        now += 125
        if not started:
            result="error"
            break
        result = seq.tick(mod,now)
        if result != "wait":
            break
    test._check(result == expect,"native "+action.type+" "+result+" "+seq.error)
    seq.cancel(mod.game)


func run(test,mod):
    var game = mod.game
    var inv = game.PLAYER.INVENTORY
    var box = game.STORAGEBOX
    var old_board = inv.items
    var old_stock = box.items
    var offer = mod.shop.slots[2]
    var trade = game.SELLBOX.tradeNode
    var item = make(game,5)
    var bag = make(game,11,true)
    var gem = make(game,31)
    gem.gem = true
    inv.items = [bag,item]
    box.items = []
    item.placed = true
    bag.placed = true
    item.locked = true
    item.sockets[0].gem = gem
    gem.attached = item.sockets[0]
    game.setInventoryEditMode(1)
    var price = offer.price
    offer.price = 0
    test._check(mod._snapshot().empty(),"wait for uninitialized price")
    offer.price = price
    var snap = mod._snapshot()
    test._check(snap.layer==1 and snap.can_finish and not snap.can_combat,"only finish in edit mode")
    test._check(snap.board[0].gid==5 and snap.board[0].can_unsocket and snap.board[1].gid==11,"UID order and socket visibility")
    test._check(snap.shop[0].buyable and not offer.item.isPickingPossible(),"opposite layer can buy through legal switch")
    test._check(not snap.board[0].can_sell and snap.board[0].can_lock,"protect locked stock")
    mod.rules.restricted = true
    test._check(not mod._snapshot().can_store_all and not mod._snapshot().board[1].can_store,"no hidden pickup of restricted bags")
    mod.rules.restricted = false
    yield(act(test,mod,{"type":"store_all"}),"completed")
    test._check(game.inventoryEditMode == 0 and inv.items.empty() and box.items.size()==3,"clear roots and detach gems")
    test._check(box.pushes==1 and bag.events==["picked","drop",4] and item.events.empty(),"button then individual bag")
    test._check(item.locked and gem.events==["picked","drop",4] and item.sockets[0].isEmpty(),"unlock separate from clearing")
    test._check(not mod._snapshot().can_store_all,"no repeat")
    item.visible = false
    snap = mod._snapshot()
    test._check(snap.storage.size()==3 and not snap.storage[0].can_sell and mod.capture_pending,"never silently discard hidden stock")
    item.visible = true
    yield(act(test,mod,{"type":"lock","index":0}),"completed")
    test._check(not item.locked and mod._snapshot().storage[0].can_sell,"unlock readback")
    yield(act(test,mod,{"type":"lock","index":0}),"completed")
    test._check(item.locked and game.locks == 1,"native locking event")
    yield(act(test,mod,{"type":"sell","index":0},"error"),"completed")
    yield(act(test,mod,{"type":"lock","index":0}),"completed")
    yield(act(test,mod,{"type":"socket","index":0,"host":1,"socket":0},"error"),"completed")
    yield(act(test,mod,{"type":"socket","index":2,"host":0,"socket":0}),"completed")
    test._check(item.sockets[0].getGem()==gem,"native insertion")
    test._check(mod._snapshot().can_store_all and inv.items.empty(),"only socketed storage")
    yield(act(test,mod,{"type":"unsocket","index":0,"socket":0}),"completed")
    test._check(gem in box.items and item.sockets[0].isEmpty(),"native detach")
    var pose = {"type":"place","index":0,"x":7,"y":3,"rot":270}
    inv.valid = false
    yield(act(test,mod,pose,"error"),"completed")
    test._check(item.events.back()=="cancelled" and game.draggedItem==null,"illegal placement cancels pickup")
    inv.valid = true
    item.floating = true
    item.events.clear()
    game.layers.clear()
    yield(act(test,mod,pose),"completed")
    test._check(item.placed and game.inventoryEditMode==2 and item.getTopLeftCell()==Vector2(7,3),"floating item placement")
    test._check(item.events==["picked","orient","check","drop",0],"manual orientation and drop")
    yield(act(test,mod,{"type":"place","index":1,"x":2,"y":1,"rot":0}),"completed")
    test._check(game.inventoryEditMode==1 and item.placed and bag.placed,"bag independent of floating gear")
    yield(act(test,mod,{"type":"store","index":1}),"completed")
    test._check(not bag.placed and item.placed and not 0 in game.layers,"bag alone never forces layer zero")
    trade.active = true
    trade.wantItem = item
    trade.giveItem = make(game,7)
    snap = mod._snapshot()
    test._check(snap.board[0].tradable and not snap.board[0].can_sell and snap.storage[0].can_sell,"exchange or unrelated sale")
    yield(act(test,mod,{"type":"sell","index":1}),"completed")
    test._check(trade.active and game.gold==6 and not bag in box.items,"bag sold without consuming trade")
    yield(act(test,mod,{"type":"sell","index":0},"error"),"completed")
    # 提交错误交易前拒绝在场件的收仓副作用。
    test._check(item.placed,"unlicensed sale leaves board unchanged")
    item.events.clear()
    yield(act(test,mod,{"type":"trade","index":0}),"completed")
    test._check(item.events==["picked","drop",4,"picked","drop",5] and trade.giveItem in box.items and not trade.active,"on-board exchange via storage")
    test._check(mod._snapshot().can_store_all and inv.items.empty(),"empty edit layer still needs closing")
    yield(act(test,mod,{"type":"store_all"}),"completed")
    test._check(game.inventoryEditMode==0,"empty layer closed")
    var sword = offer.item
    sword.offer = offer
    game.setInventoryEditMode(1)
    yield(act(test,mod,{"type":"buy","slot":2,"x":0,"y":0,"rot":90}),"completed")
    test._check(game.gold==3 and sword.placed and offer.bought and game.inventoryEditMode==2,"direct purchase in item layer")
    offer.bought = false
    inv.items.erase(sword)
    sword.placed = false
    sword.offer = offer
    yield(act(test,mod,{"type":"buy","slot":2}),"completed")
    test._check(game.gold == 0 and sword in box.items,"purchase into storage")
    offer.bought = false
    box.items.erase(sword)
    game.gold = 4
    var take = {"type":"place","index":0,"x":0,"y":0,"rot":0,"probability":1}
    mod.objects = mod._identity()
    test._check(mod.sequence.begin(mod,take),"prepare interrupted drag")
    test._check(mod.sequence.tick(mod,OS.get_ticks_msec())=="wait" and game.draggedItem != null,"wait for real drop frame")
    mod.auto_play = true
    mod._close()
    test._check(game.draggedItem==null and mod.sequence.queue.empty(),"stop cancels own unfinished drag")
    game.layers.clear()
    mod.auto_play = true
    mod.manual_layer = 1
    mod._close()
    test._check(game.inventoryEditMode==1,"restore previous edit layer on takeover")
    mod._close()
    test._check(game.layers==[1],"no edit on manual close")
    game.setInventoryEditMode(0)
    inv.items = old_board
    box.items = old_stock
    trade.wantItem = null
    trade.giveItem = null
