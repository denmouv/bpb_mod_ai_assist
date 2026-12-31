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
    gem.socket = item.sockets[0]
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
    yield(enable_probe(test,mod),"completed")
    inv.items = old_board
    box.items = old_stock
    trade.wantItem = null
    trade.giveItem = null

# Synthetic game fixture, real plugin legality and native-style pickup/drop path.
func enable_probe(test,mod):
    var game = mod.game
    var inv = game.PLAYER.INVENTORY
    var box = game.STORAGEBOX
    var old_inventory = inv.items
    var old_stock = box.items
    var old_slots = mod.shop.slots
    var old_game = inv.game
    var old_gold = game.gold
    game.gold = 12
    inv.game = game
    inv.strict_general_coverage = true
    var bag = make(game,11,true)
    bag.placed = true
    bag.direction = 0
    bag.occupiedCells = [Vector2(0,0),Vector2(1,0)]
    var effect = make(game,123)
    effect.direction = 0
    inv.items = [bag]
    box.items = [effect]
    var bought_bag = make(game,11,true)
    var quote = Fixture.TestOffer.new()
    quote.item = bought_bag
    bought_bag.offer = quote
    bought_bag.restrict_purchase_layer = true
    mod.shop.slots = [{"bought":true},{"bought":true},quote]
    game.setInventoryEditMode(2)
    test._check(not mod._snapshot().shop[0].buyable,"regression fixture: item-only mode blocks bag offer")
    game.setInventoryEditMode(0)
    game.layers.clear()
    var on = {"type":"place","index":1,"x":0,"y":0,"rot":0,"enable":[],"probability":1}
    test._check(mod.policy._legal(mod._snapshot(),on),"direct covered enable legal")
    yield(act(test,mod,on),"completed")
    test._check(effect.placed and bag.placed and game.inventoryEditMode==0 and game.layers.empty(),
        "covered enable stays ordinary and does not move existing bag")
    var snap = mod._snapshot()
    test._check(snap.layer==0 and snap.shop[0].buyable and mod.policy._legal(snap,{"type":"buy","slot":2,"probability":1}),
        "immediately after enable next bag purchase remains legal")
    yield(act(test,mod,{"type":"buy","slot":2}),"completed")
    test._check(bought_bag in box.items and quote.bought and game.gold==9 and game.inventoryEditMode==0,
        "actual next bag bought through normal mode")
    var at = -1
    for row in mod._snapshot().board:
        if row.uid==str(effect.get_instance_id()):
            at = row.index
    yield(act(test,mod,{"type":"store","index":at,"disable":true}),"completed")
    test._check(effect in box.items and game.inventoryEditMode==0,"merchant disable also stays ordinary")

    bag.placed = false
    inv.items = []
    box.items = [bag]
    effect = make(game,123)
    quote = Fixture.TestOffer.new()
    quote.item = effect
    effect.offer = quote
    mod.shop.slots = [{"bought":true},{"bought":true},quote]
    var support = {"uid":str(bag.get_instance_id()),"index":0,"gid":bag.gid,"x":1,"y":1,"rot":0}
    var buy = {"type":"buy","slot":2,"x":1,"y":1,"rot":0,"enable":[support],"probability":1}
    snap = mod._snapshot()
    test._check(mod.policy._legal(snap,buy),"owned bag supports merchant purchase")
    var bad = buy.duplicate(true)
    bad.enable = []
    test._check(not mod.policy._legal(snap,bad),"no bag coverage is not enabled")
    bad = buy.duplicate(true)
    bad.enable[0].uid = "foreign"
    test._check(not mod.policy._legal(snap,bad),"foreign support refused")
    bad = buy.duplicate(true)
    bad.x = 8
    test._check(not mod.policy._legal(snap,bad),"7x9 edge overflow refused")
    bad = buy.duplicate(true)
    bad.y = 2
    test._check(not mod.policy._legal(snap,bad),"partial or absent coverage refused")
    mod.rules.restricted = true
    test._check(not mod.policy._legal(mod._snapshot(),buy),"native bag restriction refuses support")
    mod.rules.restricted = false
    var before_gold = game.gold
    inv.valid = false
    yield(act(test,mod,buy,"error"),"completed")
    test._check(not quote.bought and game.gold==before_gold and not effect.placed and game.inventoryEditMode==0,
        "native failed supporting placement never purchases target or changes merchant mode")
    inv.valid = true
    yield(act(test,mod,buy),"completed")
    test._check(quote.bought and effect.placed and bag.placed and game.gold==before_gold-3 and game.inventoryEditMode==0,
        "owned supporting bag then buy/enable, no extra bag purchase")

    # A moved support bag requires its current gear to be removed first,
    # even when the final gear pose is unchanged. Validate the same queue order.
    var other_bag = make(game,11,true)
    box.items.append(other_bag)
    var next_effect = make(game,123)
    box.items.append(next_effect)
    snap = mod._snapshot()
    var bag_row
    var gear_row
    var other_row
    var next_row
    for row in snap.board+snap.storage:
        if row.uid==str(bag.get_instance_id()):
            bag_row=row
        elif row.uid==str(effect.get_instance_id()):
            gear_row=row
        elif row.uid==str(other_bag.get_instance_id()):
            other_row=row
        elif row.uid==str(next_effect.get_instance_id()):
            next_row=row
    var shifted = {"uid":bag_row.uid,"index":bag_row.index,"gid":bag_row.gid,"x":3,"y":1,"rot":0}
    var replacement = {"uid":other_row.uid,"index":other_row.index,"gid":other_row.gid,"x":1,"y":1,"rot":0}
    var move = {"type":"place","index":next_row.index,"x":3,"y":1,"rot":0,
        "enable":[shifted,replacement],"probability":1}
    var sequence_plan = mod.policy.shop_enable.plan(mod.policy,snap,move)
    test._check(sequence_plan!=null and sequence_plan.stores.size()==2 and sequence_plan.places.size()==3,
        "moved bag restores dependent gear without moving unrelated roots")
    if sequence_plan!=null and sequence_plan.stores.size()==2:
        test._check(sequence_plan.stores[0].uid==gear_row.uid and sequence_plan.stores[1].uid==bag_row.uid,
            "support move stores gear before bags")
    # A bag in the shop is acquired last. A final arrangement requiring it
    # beneath gear placed before checkout is not an executable enable.
    var offered_bag = make(game,11,true)
    var bag_offer = Fixture.TestOffer.new()
    bag_offer.item = offered_bag
    offered_bag.offer = bag_offer
    mod.shop.slots = [{"bought":true},{"bought":true},bag_offer]
    snap = mod._snapshot()
    var unsupported_gear = {"uid":gear_row.uid,"index":gear_row.index,"gid":gear_row.gid,"x":3,"y":1,"rot":0}
    var target_bag_buy = {"type":"buy","slot":2,"x":3,"y":1,"rot":0,
        "enable":[unsupported_gear],"probability":1}
    test._check(not mod.policy._legal(snap,target_bag_buy),"gear cannot rely on unbought target bag")
    target_bag_buy.enable = []
    test._check(mod.policy._legal(snap,target_bag_buy),"direct already-supported target bag remains legal")
    # Mock Reference offer/item cycle was never checked out in this negative fixture.
    offered_bag.offer = null
    bag_offer.item = null
    inv.strict_general_coverage = false
    inv.game = old_game
    inv.items = old_inventory
    box.items = old_stock
    mod.shop.slots = old_slots
    game.gold = old_gold
