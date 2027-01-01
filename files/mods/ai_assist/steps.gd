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


func price(offer):
    # 仅读取原版 updatePrice 已显示、与本次报价绑定的数字，动画未报出时不下单。
    var quote = offer.salePrice if offer.onSale else offer.normalPrice
    if quote == null or offer.price == 0 or offer.price != quote:
        return -1
    var shown = offer.salePriceLabel.text if offer.onSale else offer.priceLabel.text
    if not shown.is_valid_integer():
        return -1
    var expected = 0 if offer.free else (offer.item.getSalePrice() if offer.onSale else offer.item.getPrice())
    return int(shown) if int(shown) == expected else -1


func layer(item):
    return 1 if item.isBag() else 2


func editable(host):
    var game = host.game
    return (game.isShopActive() and not game.isMenuOpen() and not game.canCancelSwitch
        and not game.replacementPending and not game.itemsAreFusing and not game.SELECTING
        and not host.blocker.isActive() and not pulling(game.rerollRope))


# Lobby mode has no ordinary StartCombatButton. Use the native timer's own
# Ready callback only for the current local member, after final board validation.
func _room_context(host):
    var db = host.get_node_or_null("/root/RunDatabase")
    if not is_instance_valid(db) or not is_instance_valid(db.lobbies):
        return {}
    var lobby = db.lobbies
    if not lobby.isInLobby() or not lobby.isActiveMember() or not lobby.gameHasStarted:
        return {}
    var own = null
    for key in lobby.memberData:
        if lobby.isMe(key):
            if own != null:
                return {}
            own = lobby.memberData[key]
    if not is_instance_valid(own) or typeof(own.readyForCombat)!=TYPE_BOOL:
        return {}
    if own != lobby.getOwnMemberData():
        return {}
    var timer = lobby.lobbyTimer
    if not is_instance_valid(timer) or not timer.has_method("onReadyPressed"):
        return {}
    return {"lobby":lobby,"own":own,"timer":timer}


func _ready_button_enabled(button):
    if not is_instance_valid(button) or not button.is_visible_in_tree():
        return false
    # Actual LobbyTimer.tscn ReadyButton is a FocusGrabbingTextureButton;
    # its native enable()/disable() write TextureButton.disabled. Unknown fails closed.
    for property in button.get_property_list():
        if property.name=="disabled":
            var value = button.get("disabled")
            return typeof(value)==TYPE_BOOL and not value
    return false


func room_state(host):
    var game = host.game
    if game.curMode!=game.Mode.Lobbies:
        return "normal"
    var context = _room_context(host)
    if context.empty():
        return "waiting"
    var timer = context.timer
    if context.own.readyForCombat:
        return "ready"
    if (game.state!=game.State.Shop or not game.canSwitchToCombat or game.draggedItem!=null
        or game.curRound<1 or game.curRound>18 or not timer.timerActive or not (timer.remainingRoundTime>0)
        or not is_instance_valid(timer.waitingLabel) or timer.waitingLabel.visible
        or not is_instance_valid(timer.readyButton) or not timer.readyButton is BaseButton):
        return "waiting"
    # 局内购物与按下 Ready 是两项权限。等待开店和已经准备的玩家仍不可购物。
    return "eligible" if _ready_button_enabled(timer.readyButton) else "shopping"


func room_ready(host):
    if (room_state(host)!="eligible" or not editable(host) or host.game.inventoryEditMode!=0
        or host.shop.chooseOneShop or host.phase!="combat" or not host._ready_to_fight()):
        return false
    var context = _room_context(host)
    if context.empty() or context.own.readyForCombat:
        return false
    context.timer.onReadyPressed()
    # The native callback sets own Ready synchronously; it does not start battle.
    var after = _room_context(host)
    return (not after.empty() and after.lobby==context.lobby and after.timer==context.timer
        and after.own==context.own and after.own.readyForCombat)


func change_layer(host,mode):
    var game = host.game
    if not mode in [0,1,2] or not editable(host) or game.draggedItem != null:
        return false
    if game.inventoryEditMode != mode:
        # 与 EditModeButtons 对应按钮相同的调用及门控。仅清空后或用户交还时回普通层。
        game.setInventoryEditMode(mode)
        game.cancelSwitch()
    return game.inventoryEditMode == mode


func focus_item(item):
    if not item.is_visible_in_tree() or not item.isPickingPossible() or item.isMovingBack() or item.fusing:
        return false
    if not item.focus:
        item.gainFocus()
    if item.canBePicked():
        return true
    if item.focus:
        item.loseFocus()
    return false


# 对齐 Item._input 的 lock_combining 分支，包括锁定教学与取消开战。
func toggle_lock(game,item,locked):
    if not item.canBeLocked() or item.isLocked() == locked:
        item.loseFocus()
        return false
    if locked:
        item.lockCombining()
        game.onItemLocked()
    else:
        item.unlockCombining()
    game.cancelSwitch()
    item.loseFocus()
    return item.isLocked() == locked


func button(game, shop, action, util):
    if not game.isShopActive() or game.isMenuOpen() or game.draggedItem != null:
        return false
    if game.canCancelSwitch or game.replacementPending:
        return false
    match action.type:
        "push":
            # PushToStorageButton.trigger 只收非背包。背包必须走逐个拾取。
            game.cancelSwitch()
            game.STORAGEBOX.pushAllToStorage()
            for item in game.PLAYER.INVENTORY.getItems():
                if not item.isBag():
                    return false
            return true
        "combat":
            if game.inventoryEditMode != 0 or shop.chooseOneShop or not game.isSwitchToCombatPossible() or not game.startCombatButton.enabled:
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
    return false


# 仅供完成整盘预检后的同帧摆放使用。单件操作统一走 interactions.gd。
func arranged(game, action, item):
    if game.draggedItem != null or game.inventoryEditMode != 0 or not item.isPickingPossible():
        return false
    var inventory = game.PLAYER.INVENTORY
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
    return false
