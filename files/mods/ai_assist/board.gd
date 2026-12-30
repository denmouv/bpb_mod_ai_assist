extends "res://mods/ai_assist/ui.gd"
const Steps = preload("res://mods/ai_assist/steps.gd")
var steps = Steps.new()
var signature = ""
var objects = []


func _available():
    return active and game.isShopActive() and not combat.visible and game.draggedItem == null and not game.isMenuOpen() and not game.canCancelSwitch and not blocker.isActive() and not game.replacementPending and game.inventoryEditMode == 0 and not steps.pulling(game.rerollRope)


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

func _snapshot():
    if not _available():
        return {}
    var state = {"round": game.curRound, "gold": game.getGold(), "class_id": game.curClass,
        "reroll_cost": shop.getRerollCost(), "choose_one": shop.chooseOneShop,
        "can_combat": game.isSwitchToCombatPossible() and game.startCombatButton.enabled and not shop.chooseOneShop, "trade_active": game.SELLBOX.tradeNode.isTradeActive(),
        "shop": [], "board": [], "storage": []}
    state.loadout = game.curLoadout
    state.mode = game.curMode
    state.wins = game.wins
    state.losses = game.losses
    state.tries = game.tries
    state.survival = game.survivalMode
    state.can_reroll = steps.can_pull(game, shop, util)
    var trade = game.SELLBOX.tradeNode
    state.want = trade.wantItem.getIndex() if state.trade_active else null
    state.give = trade.giveItem.getIndex() if state.trade_active else null
    state.give_data = trade.getTradeGiveData() if state.trade_active else null
    state.rerolls = shop.rerollsThisRound
    state.health = game.PLAYER.getBaseMaxHealth()
    state.base_stamina = game.PLAYER.getBaseMaxStamina()
    var owned = []
    for item in game.PLAYER.INVENTORY.getItems() + game.STORAGEBOX.getItems():
        if not is_instance_valid(item):
            return {}
        if not item.placed and not item.visible and not steps.has_grid_items(game):
            continue
        var row = _item(item)
        row.index = owned.size()
        owned.append(item)
        row.tradable = state.trade_active and trade.isTradable(item)
        row.locked = item.isLocked()
        row.sell_price = item.getSellPrice()
        row.gems = []
        row.gems_ids = []
        row.gems_uids = []
        for gem in item.getGems():
            row.gems_ids.append(gem.getIndex() if is_instance_valid(gem) else null)
            row.gems_uids.append(str(gem.get_instance_id()) if is_instance_valid(gem) else null)
        for gem in item.getGemsNoNull():
            row.gems.append(gem.getName())
        if item.placed:
            if item.occupiedCells.empty():
                return {}
            var pos = item.getTopLeftCell()
            row.x = int(pos.x)
            row.y = int(pos.y)
            row.rot = item.getFaceDirection() * 90
            row.cells = _pairs(item.occupiedCells)
            state.board.append(row)
        else:
            state.storage.append(row)
    for slot in range(shop.slots.size()):
        var offer = shop.slots[slot]
        if offer.bought or not is_instance_valid(offer.item) or offer.item in owned:
            continue
        var row = _item(offer.item)
        row.slot = slot
        row.can_freeze = offer.canPlayerReserve()
        row.price = offer.item.getSalePrice() if offer.onSale else offer.item.getPrice()
        if offer.free:
            row.price = 0
        row.buyable = row.price <= state.gold and offer.item.isPickingPossible()
        row.sale = offer.onSale
        row.reserved = offer.reserved
        state.shop.append(row)
    return state


func _identity():
    # 本机 P3 需要跨步识别同款物品。
    var ids = []
    for item in game.PLAYER.INVENTORY.getItems() + game.STORAGEBOX.getItems():
        if is_instance_valid(item) and (item.placed or item.visible or steps.has_grid_items(game)):
            ids.append(item.get_instance_id())
    for offer in shop.slots:
        if not offer.bought and is_instance_valid(offer.item):
            ids.append(offer.item.get_instance_id())
    return ids


func _unchanged():
    return signature != "" and signature == JSON.print(_snapshot()) and objects == _identity()


func _node(action):
    if action.has("slot"):
        return shop.slots[int(action.slot)].item
    if action.has("index"):
        var items = game.PLAYER.INVENTORY.getItems() + game.STORAGEBOX.getItems()
        for item in items:
            if is_instance_valid(item) and item.get_instance_id() == objects[int(action.index)]:
                return item
    return null
