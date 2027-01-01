extends Reference
# 商店动作拆为原生按键、拾取、下一帧落下、读回。每段均可被玩家打断。
var queue = []
var hand = null
var before = {}
var origin = ""
var deadline = 0
var ready_at = 0
var rollback = false
var error = ""


func _step(kind, item = null, action = {}, slot = null, normal = false):
    queue.append({"kind":kind, "item":item, "action":action, "slot":slot, "normal":normal})


func begin(host, action, undo = false):
    if not queue.empty() or hand != null or not host._available():
        return false
    before = host._snapshot()
    if before.empty() or (not undo and not host.policy._legal(before,action)):
        return false
    origin = action.type
    rollback = undo
    error = ""
    ready_at = 0
    deadline = OS.get_ticks_msec()+5000
    if origin == "store_all":
        if not before.can_store_all:
            return false
        var items = host._roots()
        for item in items:
            if item.placed and not item.isBag():
                _step("push")
                break
        for item in items:
            if item.placed and item.isBag():
                _step("store",item)
        for item in items:
            for socket in item.sockets:
                if not socket.isEmpty():
                    _step("unsocket",socket.getGem(),{},socket)
        _step("normal")
        if not undo and host.phase=="shop":
            host.cycle.clear_deadline=0
            host.cycle.clear_key=""
    else:
        var target = host._node(action)
        if not is_instance_valid(target):
            return false
        if action.has("enable"):
            var plan = host.policy.shop_enable.plan(host.policy,before,action)
            if plan == null:
                return false
            var pending = []
            for kind in ["store","place"]:
                var operations = plan.stores if kind == "store" else plan.places
                for pose in operations:
                    var item = host._node(pose)
                    if not is_instance_valid(item) or str(item.get_instance_id()) != pose.uid or item.getIndex() != pose.gid:
                        return false
                    pending.append({"kind":kind,"item":item,"action":{} if kind=="store" else pose,"slot":null,"normal":true})
            queue += pending
            _step(origin,target,action,null,true)
            return true
        if origin in ["sell","trade"] and target.placed:
            _step("store",target)
        if origin in ["socket","unsocket"]:
            var owner = target if origin == "unsocket" else host._node({"index":action.host})
            if not is_instance_valid(owner) or action.socket >= owner.sockets.size():
                return false
            var socket = owner.sockets[int(action.socket)]
            _step(origin,target if origin == "socket" else socket.getGem(),action,socket)
        else:
            _step(origin,target,action,null,action.get("disable",false))
    return true


func cancel(game):
    if is_instance_valid(hand) and game.draggedItem == hand:
        hand.cancelDrag()
    hand = null
    queue.clear()
    before = {}


func _allowed(host,step):
    var game = host.game
    var item = step.item
    if not is_instance_valid(item) or item.fusing:
        return false
    var stock = game.STORAGEBOX.getItems()
    var field = game.PLAYER.INVENTORY.getItems()
    if step.kind in ["socket","unsocket"]:
        var slot = step.slot
        if not is_instance_valid(slot) or not slot.isAvailable() or not item.isGem():
            return false
        var owner = slot.getItem()
        if not is_instance_valid(owner) or not owner.is_visible_in_tree() or not owner in field+stock or owner.fusing:
            return false
        if step.kind == "unsocket":
            return slot.getGem() == item
        if step.action.has("uid"):
            if (str(item.get_instance_id())!=step.action.uid or str(owner.get_instance_id())!=step.action.host_uid
                or not owner.placed or not owner in field or not item in stock or item.socket!=null):
                return false
        return slot.isEmpty() and owner != item and item in field+stock
    if step.kind == "buy":
        var offer = host.shop.slots[int(step.action.slot)]
        if offer.bought or offer.item != item or not item.affordable:
            return false
        var amount = host.steps.price(offer)
        return amount >= 0 and amount <= game.getGold() and amount == host.policy.target(before,step.action).price
    if step.kind == "lock":
        return item in field+stock and (not item.isBag() or item.canLockBag())
    if step.kind == "store":
        return item.placed and item in field and (not item.isBag() or not host.rules.getCannotPickBags())
    if item.placed or not item in stock:
        return false
    if step.kind in ["sell","trade"]:
        var trade = game.SELLBOX.tradeNode
        if not item.canBeSold() or item.isLocked() or trade.isTradable(item) != (step.kind == "trade"):
            return false
        if step.kind == "trade":
            return (trade.isTradeActive() and trade.wantItem.getIndex() == before.want
                and trade.giveItem.getIndex() == before.give and trade.getTradeGiveData() == before.give_data)
        return item.getSellPrice() == host.policy.target(before,step.action).sell_price
    return step.kind == "place"


func _pick(host, step):
    var item = step.item
    var game = host.game
    if step.normal and not host.steps.change_layer(host,0):
        return "error"
    if not _allowed(host,step):
        return "error"
    var target = host.steps.layer(item)
    if not step.normal and (step.kind == "store" or step.action.has("x") or game.inventoryEditMode != 0):
        if not host.steps.change_layer(host,target) or not _allowed(host,step):
            return "error"
    if step.kind == "unsocket" and step.slot.getItem().isMovingBack():
        return "wait"
    if not host.steps.focus_item(item):
        return "wait"
    if step.kind == "lock":
        return "ok" if host.steps.toggle_lock(game,item,not item.isLocked()) else "error"
    item.pickup()
    if game.draggedItem != item:
        return "error"
    hand = item
    return "wait"


func _drop(host,step):
    var game = host.game
    if not is_instance_valid(hand) or game.draggedItem != hand or hand != step.item:
        return false
    if step.normal and game.inventoryEditMode != 0:
        return false
    var item = hand
    var box = game.SELLBOX
    var selling = step.kind in ["sell","trade"]
    var placed = step.action.has("x")
    var expected = host.steps.STORED
    if selling:
        if not item.canBeSold() or not box.is_processing() or not box.is_visible_in_tree() or item.isLocked():
            return false
        if box.tradeNode.isTradable(item) != (step.kind == "trade"):
            return false
        if step.kind == "trade" and (box.tradeNode.giveItem.getIndex() != before.give or box.tradeNode.getTradeGiveData() != before.give_data):
            return false
        item.global_position = box.box.global_position
        expected = host.steps.SOLD
    elif placed:
        var inv = game.PLAYER.INVENTORY
        var a = step.action
        if game.inventoryEditMode != (0 if step.normal else host.steps.layer(item)):
            return false
        var turns = (int(a.rot/90)-int(item.getFaceDirection())+4)%4
        for _turn in range(turns):
            item.rotateRight()
        if item.getFaceDirection()*90 != a.rot:
            return false
        inv.orientItem(item,Vector2(a.x,a.y),int(a.rot/90))
        if not inv.canAddItemOrBag(item):
            return false
        expected = host.steps.ADDED
    elif step.kind == "socket":
        var slot = step.slot
        if not is_instance_valid(slot) or not slot.isAvailable() or not slot.isEmpty() or not slot.getItem().is_visible_in_tree():
            return false
        item.global_position = slot.global_position
        expected = host.steps.SOCKETED
    else:
        item.global_position = step.get("aim_point",game.STORAGEBOX.center)
    if step.kind == "buy" and not _allowed(host,step):
        return false
    # 原版 SellBox._process 用矩形命中鼠标。以模拟指针的实际落点命中同一矩形。
    var over_sell = box.rect.has_point(item.global_position)
    if selling != over_sell or (step.kind != "socket" and game.STORAGEBOX.isHovered() != (expected == host.steps.STORED)):
        return false
    if item.isGem() and item.hoveredSocket != (step.slot if step.kind == "socket" else null):
        return false
    var old_hover = box.hovered
    box.hovered = over_sell
    var result = item.drop()
    box.hovered = old_hover
    item.reactToDropResult(result)
    if game.draggedItem == null:
        hand = null
    if result != expected or game.draggedItem != null:
        return false
    if selling:
        if item in game.STORAGEBOX.getItems():
            return false
        if step.kind == "trade":
            if box.tradeNode.isTradeActive() or game.getGold() != before.gold:
                return false
            var previous = {}
            for row in before.board + before.storage:
                previous[row.uid] = true
            for got in game.STORAGEBOX.getItems():
                if got.getIndex() == before.give and not previous.has(str(got.get_instance_id())):
                    return before.give_data == null or got.getData() == before.give_data
            return false
        return box.tradeNode.isTradeActive() == before.trade_active
    if step.kind == "buy":
        var bought = host.policy.target(before,step.action)
        if game.getGold() > before.gold-bought.price:
            return false
        var offer = host.shop.slots[int(step.action.slot)]
        if not offer.bought and offer.item == item:
            return false
    if step.kind == "socket":
        return step.slot.getGem() == item
    if step.kind == "unsocket" and not step.slot.isEmpty():
        return false
    if placed:
        return (item in game.PLAYER.INVENTORY.getItems() and item.placed and
            item.getTopLeftCell() == Vector2(step.action.x, step.action.y) and item.getFaceDirection()*90 == step.action.rot)
    # 购买可能触发原版揭晓、拆分或赠品，交给结算后的观测复核。
    return step.kind == "buy" or (not item.placed and item in game.STORAGEBOX.getItems())


func _advance(host,step):
    var game = host.game
    if hand != null:
        if not is_instance_valid(hand) or game.draggedItem != hand:
            return "error"
        if not hand.canBeDropped():
            return "wait"
        if hand.isGem():
            var aimed = _aim_gem(host,step)
            if aimed != "ok":
                return aimed
        return "ok" if _drop(host,step) else "error"
    if game.draggedItem != null:
        return "error"
    if step.kind == "push":
        return "ok" if host.steps.button(game,host.shop,{"type":"push"},host.util) else "error"
    if step.kind == "normal":
        if not game.PLAYER.INVENTORY.getItems().empty():
            return "error"
        return "ok" if host.steps.change_layer(host,0) else "error"
    return _pick(host,step)


func _all_ids(state):
    var ids = {}
    for row in state.board + state.storage:
        ids[row.uid] = row.gid
        for i in range(row.gems_ids.size()):
            if row.gems_uids[i] != null:
                ids[row.gems_uids[i]] = row.gems_ids[i]
    return JSON.print(ids,"",true)


func _cleared(host):
    var after = host._snapshot()
    if after.empty() or after.layer != 0 or not after.board.empty() or _all_ids(before) != _all_ids(after):
        return false
    if after.gold != before.gold or after.rerolls != before.rerolls or after.round != before.round:
        return false
    var locks = {}
    for row in before.board + before.storage:
        locks[row.uid] = row.locked
    for row in after.storage:
        if not row.gems.empty() or (locks.has(row.uid) and locks[row.uid] != row.locked):
            return false
    return true


func tick(host,now):
    var game = host.game
    if now < ready_at:
        return "wait"
    if now >= deadline or not host.steps.editable(host) or game.curRound != before.round or game.getGold() != before.gold or host.shop.rerollsThisRound != before.rerolls:
        error = "操作条件已改变或等待超时。"
        return "error"
    var step = queue.front()
    var result = _advance(host,step)
    if result != "ok":
        if result == "error":
            error = "原版未允许或未完成操作（%s）。" % step.kind
        return result
    queue.pop_front()
    if not queue.empty():
        ready_at = now+100
        deadline = now+5000
        return "wait"
    if origin == "store_all" and not _cleared(host):
        error = "全收后的实物、锁定、宝石或编辑层不符。"
        return "error"
    return "done"


func process(host,now):
    var result = tick(host,now)
    if result == "error":
        host._fail(error)
    elif result == "done":
        if rollback:
            var old = before
            host._close()
            host.arrangement = {"before":old,"mode":"rollback","earliest":now+100,"deadline":now+4000}
            host._sync_strip()
        else:
            if host.phase=="shop" and origin!="store_all":
                host.cycle.shop_completed(host,before)
            host.settle = now+550


# 玩家手中物品会跟随鼠标。在物理帧开始时保持拖拽目标，等待重叠区域刷新。
func _hold(game,item,point):
    if is_instance_valid(item) and is_instance_valid(game) and hand==item and game.draggedItem==item:
        item.global_position = point


func _aim_gem(host,step):
    var game = host.game
    var desired = null
    var point = game.STORAGEBOX.center
    if step.kind == "socket":
        desired = step.slot
        if not is_instance_valid(desired) or not desired.isEmpty() or not desired.isAvailable():
            return "error"
        var owner = desired.getItem()
        if not is_instance_valid(owner) or owner.fusing or not owner.is_visible_in_tree():
            return "error"
        if (not host.policy._int_in(step.action.socket,owner.sockets.size())
            or owner.sockets[int(step.action.socket)]!=desired):
            return "error"
        if step.action.has("uid") and (not owner.placed or str(owner.get_instance_id())!=step.action.host_uid
            or str(hand.get_instance_id())!=step.action.uid or not owner in game.PLAYER.INVENTORY.getItems()):
            return "error"
        point = desired.global_position
    elif step.kind in ["sell","trade"]:
        point = game.SELLBOX.box.global_position
    else:
        # 堆叠的仓库装备也可能有孔。若目标为空仓区域，避开孔位后再落下。
        var positions = [Vector2.ZERO,Vector2(0,-150),Vector2(0,50),Vector2(90,-90),Vector2(-90,-90)]
        var offset = int(step.get("misses",0)/4)%positions.size()
        if offset>0 and game.STORAGEBOX.getStorageRect().has_point(point+positions[offset]):
            point += positions[offset]
        step.aim_point = point
    hand.global_position = point
    var tree = Engine.get_main_loop()
    if not tree.is_connected("physics_frame",self,"_hold"):
        tree.connect("physics_frame",self,"_hold",[game,hand,point],CONNECT_ONESHOT)
    var frame = Engine.get_physics_frames()
    if not step.has("aim_frame"):
        step.aim_frame = frame
    if frame<=step.aim_frame:
        return "wait"
    # 由原版 Gem 自行在真实重叠区内选择最近可用孔，不赋值给 hoveredSocket。
    hand._process(1.0/60.0)
    if hand.hoveredSocket != desired:
        step.misses = step.get("misses",0)+1
        return "wait"
    return "ok"
