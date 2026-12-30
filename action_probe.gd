extends Reference
# 仅模拟可见的交互接口。用实参、回调顺序和最终落点检查单步分派。
class Inventory:
    var items = []

    func getItems():
        return items

    var pose
    var can_add = true
    var result = 0

    func orientItem(item, point, direction):
        pose = [point, direction]
        item.events.append("orient")

    func canAddItemOrBag(item):
        item.events.append("check")
        return can_add

    func tryAddItem(item, hotswap):
        item.events.append("try")
        return 1 if hotswap or item.dragged else result


class Storage:
    var center = Vector2(150,300)
    var inv
    var events = []
    var items = []

    func getItems():
        return items

    func pushAllToStorage():
        for item in inv.items.duplicate():
            if not item.isBag():
                inv.items.erase(item)
                events.append("stored")

    func pushItemsToStorage(items):
        for item in items:
            inv.items.erase(item)
            events.append("bag")


class Trade:
    var active = false

    func isTradable(_item):
        return active

    func isTradeActive():
        return active


class Start:
    var enabled = true
    var count = 0

    func activateButton():
        count += 1


class TestGame:
    var PLAYER = {"INVENTORY": Inventory.new()}
    var STORAGEBOX = Storage.new()
    var SELLBOX = {"box":{"global_position":Vector2(500,200)}, "tradeNode":Trade.new(), "hovered":false}
    var draggedItem = null
    var inventoryEditMode = 0
    var replacementPending = false
    var canCancelSwitch = false
    var gold = 4
    var startCombatButton = Start.new()

    func getGold():
        return gold

    func isShopActive():
        return true

    func isMenuOpen():
        return false

    func isSwitchToCombatPossible():
        return true


class SocketFixture:
    var global_position = Vector2.ZERO
    var gem

    func isEmpty():
        return gem == null

    func getGem():
        return gem

    func isAvailable():
        return true


class TestItem:
    var sockets = []
    var hoveredSocket
    var gem = false
    var fusing = false
    var attached

    func isGem():
        return gem
    var events = []
    var game
    var global_position
    var angle = 0

    func rotateToDeferred(target):
        angle = target

    var placed = false
    var dragged = false
    var locked = false
    var pickable = true

    func isPickingPossible():
        return pickable

    func pickup():
        if attached != null:
            hoveredSocket = attached
            attached.gem = null
            attached = null
        call_deferred("rotateToDeferred", 0.0)
        game.draggedItem = self
        dragged = true
        events.append("picked")

    var bag = false

    func isBag():
        return bag

    func isLocked():
        return locked

    func setLocked(value):
        locked = value

    func cancelDrag():
        game.draggedItem = null
        events.append("cancelled")

    func drop():
        events.append("drop")
        if hoveredSocket != null:
            attached = hoveredSocket
            attached.gem = self
            hoveredSocket = null
            return 6
        if game.SELLBOX.hovered and global_position == game.SELLBOX.box.global_position:
            game.SELLBOX.tradeNode.active = false
            return 5
        if global_position == game.STORAGEBOX.center:
            game.STORAGEBOX.items.append(self)
            return 4
        return 2

    func dropIntoInventory(hotswap):
        events.append("swapped" if hotswap else "placed")

    func reactToDropResult(result):
        events.append(result)
        game.draggedItem = null


func run(test, steps):
    var game = TestGame.new()
    var item = TestItem.new()
    item.game = game
    var shop = {}
    var inv = game.PLAYER.INVENTORY
    game.STORAGEBOX.inv = inv
    var bag = TestItem.new()
    bag.bag = true
    inv.items = [bag, item]
    test._check(steps.apply(game, shop, {"type":"store_all"}, null) and inv.items.empty(), "clear board")
    test._check(game.STORAGEBOX.events == ["stored", "bag"], "empty before storing bags")
    test._check(not steps.apply(game, shop, {"type":"store_all"}, null), "no repeated clear")
    test._check(steps.apply(game, shop, {"type":"lock"}, item) and item.locked, "lock")
    test._check(not steps.apply(game, shop, {"type":"sell"}, item), "sell blocked by lock")
    test._check(steps.apply(game, shop, {"type":"lock"}, item) and not item.locked, "unlock")
    game.SELLBOX.tradeNode.active = true
    test._check(not steps.apply(game, shop, {"type":"sell"}, item) and item.events.empty(), "trade")
    test._check(steps.apply(game, shop, {"type":"trade"}, item) and not game.SELLBOX.tradeNode.active, "trade through native sellbox")
    item.events.clear()
    test._check(not steps.apply(game, shop, {"type":"trade"}, item), "inactive trade")
    var receiver = TestItem.new()
    receiver.sockets.append(SocketFixture.new())
    var insert = {"type":"socket","socket":0}
    test._check(not steps.apply(game, shop, insert, item, null, receiver), "non gem rejected")
    item.gem = true
    test._check(steps.apply(game, shop, insert, item, null, receiver) and receiver.sockets[0].gem == item, "native gem drop into empty socket")
    test._check(not steps.apply(game, shop, insert, item, null, receiver), "no gem swap")
    test._check(steps.apply(game, shop, {"type":"unsocket","socket":0}, receiver) and receiver.sockets[0].isEmpty() and item in game.STORAGEBOX.items, "detach into storage")
    test._check(not steps.apply(game, shop, {"type":"unsocket","socket":0}, receiver), "empty socket")
    item.gem = false
    item.events.clear()
    test._check(steps.apply(game, shop, {"type":"sell"}, item), "sell")
    test._check(item.events == ["picked", "drop", 5] and not game.SELLBOX.hovered, "sold callback")
    for kind in ["buy", "store"]:
        item.events = []
        test._check(steps.apply(game, shop, {"type":kind}, item), kind)
        test._check(item.events == ["picked", "drop", 4], kind + " to box")
    for kind in ["place", "buy"]:
        item.events = []
        var action = {"type":kind,"x":7,"y":3,"rot":270}
        test._check(steps.apply(game, shop, action, item), kind + " on board")
        yield(test, "idle_frame")
        test._check(is_equal_approx(item.angle, deg2rad(270)), "storage pickup must not undo rotation")
        test._check(inv.pose == [Vector2(7,3),3] and item.events == ["picked","orient","check","try","placed",0], kind + " order")
        item.events = []
        inv.can_add = false
        test._check(not steps.apply(game, shop, action, item) and item.events.back() == "cancelled" and game.draggedItem == null, "illegal placement")
        inv.can_add = true
        inv.result = 2
        test._check(not steps.apply(game, shop, action, item) and item.events.back() == "cancelled" and game.draggedItem == null, "rejected drop")
        inv.result = 0
    game.inventoryEditMode = 1
    test._check(not steps.apply(game, shop, {"type":"lock"}, item), "edit mode")
    game.inventoryEditMode = 0
    game.replacementPending = true
    test._check(not steps.apply(game, shop, {"type":"buy"}, item), "replacement")
    game.replacementPending = false
    item.pickable = false
    test._check(not steps.apply(game, shop, {"type":"place"}, item), "unavailable")
    game.startCombatButton.enabled = false
    test._check(not steps.apply(game, shop, {"type":"combat"}, null), "disabled")
    game.startCombatButton.enabled = true
    test._check(steps.apply(game, shop, {"type":"combat"}, null) and game.startCombatButton.count == 1, "combat")
    game.STORAGEBOX.items.clear()
