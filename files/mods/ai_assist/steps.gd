extends Reference
# 单步执行。仅调用商店已有操作，操作失败时停止，不尝试替代指令。
const ADDED = 0
const STORED = 4
const SOLD = 5
const SOCKETED = 6


# 物理绳会把标签重新挂到活动绳段，且每回合都可能换实例。
func rope_tag(rope):
    if is_instance_valid(rope.physicsRope):
        return rope.physicsRope.tagSprite
    return rope.tag.sprite


func pulling(rope):
    return rope.isGrabbed() or (is_instance_valid(rope.physicsRope) and rope.physicsRope.isGrabbed())


func can_pull(game, shop, util):
    var rope = game.rerollRope
    if rope.disabled or pulling(rope) or shop.chooseOneShop or game.getGold() < shop.getRerollCost():
        return false
    var target = rope_tag(rope)
    var source = rope.physicsRope if is_instance_valid(rope.physicsRope) else rope
    return is_instance_valid(target) and target.is_visible_in_tree() and util.time > source.rerollReadyTime and util.time > game.lastItemDropTime + 0.5


func has_grid_items(game):
    return is_instance_valid(game.gridStorage) and game.gridStorage.visible and not game.STORAGEBOX.getItems().empty()


func apply(game, shop, action, item, util = null, receiver = null):
    if not game.isShopActive() or game.isMenuOpen() or game.draggedItem != null:
        return false
    if game.canCancelSwitch or game.inventoryEditMode != 0 or game.replacementPending:
        return false
    var inventory = game.PLAYER.INVENTORY
    match action.type:
        "store_all":
            if inventory.getItems().empty():
                return false
            # 原生一键收起只处理普通物品，确认腾空后再收背包。
            game.STORAGEBOX.pushAllToStorage()
            var bags = inventory.getItems().duplicate()
            for bag in bags:
                if not bag.isBag():
                    return false
            game.STORAGEBOX.pushItemsToStorage(bags)
            return inventory.getItems().empty()
        "combat":
            if not game.isSwitchToCombatPossible() or not game.startCombatButton.enabled:
                return false
            game.startCombatButton.activateButton()
            return true
        "reroll":
            var rope = game.rerollRope
            if not can_pull(game, shop, util):
                return false
            var before = game.getGold()
            if is_instance_valid(rope.physicsRope):
                rope.onPhysicsRopePulled()
            else:
                rope.onPulled()
            return game.getGold() < before
        "freeze":
            var offer = shop.slots[int(action.slot)]
            if not offer.canPlayerReserve():
                return false
            var reserved = offer.reserved
            offer.onReserveButtonPressed()
            return reserved != offer.reserved
    if not is_instance_valid(item) or not item.isPickingPossible():
        return false
    if action.type == "lock":
        var old = item.isLocked()
        item.setLocked(not old)
        return item.isLocked() != old
    if action.type in ["sell", "trade"]:
        if item.isLocked() or item.isBag() or game.SELLBOX.tradeNode.isTradable(item) != (action.type == "trade"):
            return false
    if action.type in ["socket","unsocket"]:
        return socket_step(game, action, item, receiver)
    # 已落板背包可能携带其他物品，移动交给玩家，避免连带改变布局。
    if item.isBag() and item.placed:
        return false
    item.pickup()
    if game.draggedItem != item:
        return false
    if action.has("x"):
        var dest = Vector2(action.x, action.y)
        inventory.orientItem(item, dest, int(action.rot / 90))
        if not inventory.canAddItemOrBag(item):
            item.cancelDrag()
            return false
        item.dragged = false
        var result = inventory.tryAddItem(item, false)
        if result != ADDED:
            item.dragged = true
            item.cancelDrag()
            return false
        # 原版从箱中拿起时会延迟执行 rotateToDeferred(0)。
        # 同帧落板须按队列顺序补上落位方向，才能与已占格保持一致。
        item.call_deferred("rotateToDeferred", deg2rad(action.rot))
        item.dropIntoInventory(false)
        item.reactToDropResult(result)
        return game.draggedItem == null
    if action.type in ["sell","trade"]:
        # 同一帧使用原生出售落下逻辑，让游戏处理宝石和售出事件。
        var box = game.SELLBOX
        var was_hovered = box.hovered
        item.global_position = box.box.global_position
        box.hovered = true
        var sold = item.drop()
        box.hovered = was_hovered
        item.reactToDropResult(sold)
        return sold == SOLD and game.draggedItem == null and (action.type != "trade" or not box.tradeNode.isTradeActive())
    item.global_position = game.STORAGEBOX.center
    var stored = item.drop()
    item.reactToDropResult(stored)
    return stored == STORED and game.draggedItem == null


# 只向空槽落下，避免交换造成第二件物品悬在鼠标上。摘下时 Gem.pickup 会记住
# 原插槽，需要清除 hoveredSocket 才能沿原生 drop 路径落到仓库。
func socket_step(game, action, item, receiver):
    var insert = action.type == "socket"
    var owner = receiver if insert else item
    var i = int(action.socket)
    if not is_instance_valid(owner) or i < 0 or i >= owner.sockets.size() or not owner.isPickingPossible():
        return false
    var slot = owner.sockets[i]
    if not is_instance_valid(slot) or not slot.isAvailable() or slot.isEmpty() != insert:
        return false
    var gem = item if insert else slot.getGem()
    if not is_instance_valid(gem) or not gem.isGem() or gem == owner or gem.fusing or not gem.isPickingPossible():
        return false
    gem.pickup()
    if game.draggedItem != gem:
        return false
    gem.hoveredSocket = slot if insert else null
    gem.global_position = slot.global_position if insert else game.STORAGEBOX.center
    var outcome = gem.drop()
    gem.reactToDropResult(outcome)
    if game.draggedItem != null:
        return false
    if insert:
        return outcome == SOCKETED and slot.getGem() == gem
    return outcome == STORED and slot.isEmpty() and gem in game.STORAGEBOX.getItems()
