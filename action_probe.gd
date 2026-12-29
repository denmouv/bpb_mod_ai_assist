extends Reference
# 仅模拟可见的交互接口。用实参、回调顺序和最终落点检查单步分派。
class Inventory:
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


class Trade:
    var active = false

    func isTradeActive():
        return active


class Start:
    var enabled = true
    var count = 0

    func activateButton():
        count += 1


class TestGame:
    var PLAYER = {"INVENTORY": Inventory.new()}
    var STORAGEBOX = {"center": Vector2(150,300)}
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


class TestItem:
    var events = []
    var game
    var global_position
    var placed = false
    var dragged = false
    var locked = false
    var pickable = true

    func isPickingPossible():
        return pickable

    func pickup():
        game.draggedItem = self
        dragged = true
        events.append("picked")

    func isBag():
        return false

    func isLocked():
        return locked

    func setLocked(value):
        locked = value

    func cancelDrag():
        game.draggedItem = null
        events.append("cancelled")

    func drop():
        events.append("drop")
        if game.SELLBOX.hovered and global_position == game.SELLBOX.box.global_position:
            return 5
        if global_position == game.STORAGEBOX.center:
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
    test._check(steps.apply(game, shop, {"type":"lock"}, item) and item.locked, "lock")
    test._check(not steps.apply(game, shop, {"type":"sell"}, item), "sell blocked by lock")
    test._check(steps.apply(game, shop, {"type":"lock"}, item) and not item.locked, "unlock")
    game.SELLBOX.tradeNode.active = true
    test._check(not steps.apply(game, shop, {"type":"sell"}, item) and item.events.empty(), "trade")
    game.SELLBOX.tradeNode.active = false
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
