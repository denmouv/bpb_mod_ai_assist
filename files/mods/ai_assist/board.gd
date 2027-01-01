extends "res://mods/ai_assist/ui.gd"
const Policy = preload("res://mods/ai_assist/policy.gd")
const Steps = preload("res://mods/ai_assist/steps.gd")
var steps = Steps.new()
var mounts = preload("res://mods/ai_assist/mount.gd").new()
var recipes = preload("res://mods/ai_assist/recipes.gd").new()
onready var crafting = get_node("/root/CraftingManager")
var signature = ""
var objects = []
var capture_pending = false
onready var rules = get_node("/root/CustomRules")


func _available():
    return (active and not combat.visible and game.draggedItem == null and
        game.inventoryEditMode in [0,1,2] and steps.editable(self)
        and steps.room_state(self) in ["normal","eligible","shopping"])


func _item(item):
    var result = {"gid": item.getIndex(), "name": item.getName(), "label": item.getTranslatedName(true),
        "gem": item.isGem(), "bag": item.isBag(), "weapon": item.isWeapon(), "shape": []}
    result.uid = str(item.get_instance_id())
    if get_node("/root/ItemBook").isRing(item):
        result.pd = item.getData()
    if result.gid in [62, 196, 198, 200]:
        result.hatch = item.getData()
    if result.gid == 487:
        result.paid = int(item.getData())
    var shape = item.getExtensionCells() if item.isBag() else item.getCollisionCells()
    if not shape.empty():
        var box = Rect2(shape[0], Vector2.ZERO)
        for cell in shape:
            box = box.expand(cell)
        for y in range(int(box.size.y) + 1):
            var line = []
            for x in range(int(box.size.x) + 1):
                line.append(1 if box.position + Vector2(x, y) in shape else 0)
            result.shape.append(line)
    return result

func _pairs(cells):
    var pairs = []
    for cell in cells:
        pairs.append([int(cell.x), int(cell.y)])
    return pairs

func _earlier(a,b):
    return a.get_instance_id() < b.get_instance_id()


func _roots():
    # 数组顺序会随浮动仓库和切层改变。按区、数值 UID 固定物理索引。
    var field = game.PLAYER.INVENTORY.getItems().duplicate()
    var stock = game.STORAGEBOX.getItems().duplicate()
    for item in field + stock:
        if not is_instance_valid(item):
            return []
    field.sort_custom(self,"_earlier")
    stock.sort_custom(self,"_earlier")
    return field + stock


func _reachable(item):
    # 换层会切换 pickingEnabled。跨层公布的是可达性，真正拿起前再查 canBePicked。
    if not item.is_visible_in_tree() or item.fusing or item.isMovingBack() or item.draggingParent != null:
        return false
    if item.placed and item.isBag() and rules.getCannotPickBags():
        return false
    if game.inventoryEditMode in [0,steps.layer(item)]:
        return item.isPickingPossible() and (item.focus or item.canGainFocus())
    return true


func _snapshot():
    if not _available() or not recipes.settled(crafting):
        return {}
    var room = steps.room_state(self)
    if not room in ["normal","eligible","shopping"]:
        return {}
    var finish = game.isSwitchToCombatPossible() and game.startCombatButton.enabled if room=="normal" else room=="eligible"
    var state = {"round": game.curRound, "gold": game.getGold(), "class_id": game.curClass,
        "reroll_cost": shop.getRerollCost(), "choose_one": shop.chooseOneShop,
        "can_combat": finish and not shop.chooseOneShop, "trade_active": game.SELLBOX.tradeNode.isTradeActive(),
        "shop": [], "board": [], "storage": []}
    capture_pending = false
    state.layer = game.inventoryEditMode
    state.can_move_bags = not rules.getCannotPickBags()
    state.can_finish = state.can_combat
    state.can_combat = state.can_finish and state.layer == 0
    state.loadout = game.curLoadout
    state.mode = game.curMode
    state.wins = game.wins
    state.losses = game.losses
    state.tries = game.tries
    state.survival = game.survivalMode
    state.can_reroll = steps.can_pull(game, shop, util)
    var trade = game.SELLBOX.tradeNode
    if state.trade_active and (not is_instance_valid(trade.wantItem) or not is_instance_valid(trade.giveItem)):
        return {}
    state.want = trade.wantItem.getIndex() if state.trade_active else null
    state.give = trade.giveItem.getIndex() if state.trade_active else null
    state.give_data = trade.getTradeGiveData() if state.trade_active else null
    state.rerolls = shop.rerollsThisRound
    state.health = game.PLAYER.getBaseMaxHealth()
    state.base_stamina = game.PLAYER.getBaseMaxStamina()
    var owned = _roots()
    var field = game.PLAYER.INVENTORY.getItems()
    if owned.size() != field.size() + game.STORAGEBOX.getItems().size():
        return {}
    var needs_store = state.layer != 0 or not field.empty()
    var can_clear = true
    var seen = {}
    for item in owned:
        if item.placed != (item in field) or seen.has(item):
            return {}
        seen[item] = true
        var row = _item(item)
        row.index = state.board.size()+state.storage.size()
        var reachable = _reachable(item)
        var restricted = item.isBag() and item.placed and rules.getCannotPickBags()
        capture_pending = capture_pending or (not reachable and not restricted)
        row.locked = item.isLocked()
        row.can_lock = reachable and (not row.bag or item.canLockBag())
        row.can_place = reachable and not item.placed
        row.can_store = reachable and item.placed
        var sellable = reachable and not row.locked and item.canBeSold()
        var sought = state.trade_active and trade.isTradable(item)
        row.tradable = sellable and sought
        row.can_sell = sellable and not sought
        row.sell_price = item.getSellPrice()
        row.mounts = []
        row.gems = []
        row.gems_ids = []
        row.gems_uids = []
        row.can_socket = reachable and row.gem
        row.can_unsocket = false
        for slot in item.sockets:
            if not is_instance_valid(slot) or slot.getItem()!=item:
                return {}
            var gem = slot.getGem()
            if gem == null:
                row.gems_ids.append(null)
                row.gems_uids.append(null)
                row.can_socket = row.can_socket or (reachable and slot.isAvailable())
            else:
                if (not is_instance_valid(gem) or seen.has(gem) or not gem.isGem() or gem.socket!=slot
                    or slot.getItem()!=item or gem.getItem()!=item):
                    return {}
                if not slot.isAvailable():
                    return {}
                seen[gem] = true
                row.gems_ids.append(gem.getIndex())
                row.gems_uids.append(str(gem.get_instance_id()))
                row.gems.append(gem.getName())
                needs_store = true
                var removable = slot.isAvailable() and _reachable(gem)
                if item.placed:
                    row.mounts.append({"uid":str(gem.get_instance_id()),"gid":gem.getIndex(),
                        "slot":row.gems_ids.size()-1,"locked":gem.isLocked(),"can_lock":removable})
                row.can_unsocket = row.can_unsocket or removable
                can_clear = can_clear and removable
                capture_pending = capture_pending or not removable
        if item.placed:
            if item.occupiedCells.empty():
                return {}
            can_clear = can_clear and row.can_store
            var pos = item.getTopLeftCell()
            row.x = int(pos.x)
            row.y = int(pos.y)
            row.rot = item.getFaceDirection() * 90
            row.cells = _pairs(item.occupiedCells)
            state.board.append(row)
        else:
            state.storage.append(row)
    state.can_store_all = needs_store and can_clear
    for slot in range(shop.slots.size()):
        var offer = shop.slots[slot]
        if offer.bought or offer.item == null:
            continue
        if not is_instance_valid(offer.item) or seen.has(offer.item):
            return {}
        seen[offer.item] = true
        var row = _item(offer.item)
        row.slot = slot
        row.can_freeze = offer.canPlayerReserve()
        # ShopOffer.buy 实际扣的是已保存的报价，包括免费和活动减价。
        row.price = steps.price(offer)
        if row.price < 0:
            return {}
        row.buyable = row.price <= state.gold and offer.item.affordable and _reachable(offer.item)
        if row.price <= state.gold and not row.buyable:
            capture_pending = true
        row.can_place = row.buyable and not row.gid in Policy.REPLACED_ON_DROP
        # Real visible offer socket/lock state for general enable feasibility only.
        row.enable_empty_sockets = []
        for socket in offer.item.sockets:
            if not is_instance_valid(socket) or socket.getItem()!=offer.item:
                return {}
            row.enable_empty_sockets.append(socket.isEmpty())
        row.enable_locked = offer.item.isLocked()
        row.sale = offer.onSale
        row.reserved = offer.reserved
        state.shop.append(row)
    return state if recipes.capture(crafting,state,owned) else {}


func _identity():
    var ids = []
    for item in _roots():
        ids.append(item.get_instance_id())
    return ids


func _unchanged():
    var state=_snapshot()
    return not state.empty() and not capture_pending and signature!="" and signature==JSON.print(state) and objects==_identity()


func _node(action):
    if action.has("slot"):
        return shop.slots[int(action.slot)].item
    if action.has("index"):
        var items = game.PLAYER.INVENTORY.getItems() + game.STORAGEBOX.getItems()
        for item in items:
            if is_instance_valid(item) and item.get_instance_id() == objects[int(action.index)]:
                return item
    return null
