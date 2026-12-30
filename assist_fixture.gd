extends SceneTree
# 仅测试用，合成商店与玩家。端口由 Python 夹具动态分配。
class Stock:
    var items = []
    var tilemap = TileMap.new()
    var active = false
    var wantItem
    var giveItem
    var center = Vector2(100,100)
    var game
    var valid = true
    var pose
    var pushes = 0

    func isTradable(item):
        return active and wantItem.getIndex() == item.getIndex()

    func getTradeGiveData():
        return null

    func isHovered():
        return game.draggedItem.global_position == center

    func pushAllToStorage():
        pushes += 1
        for item in game.PLAYER.INVENTORY.items.duplicate():
            if not item.isBag():
                game.PLAYER.INVENTORY.items.erase(item)
                items.append(item)
                item.placed = false

    func orientItem(item, point, direction):
        pose = [point,direction]
        item.global_position = Vector2(600,500)
        item.events.append("orient")

    func canAddItemOrBag(item):
        item.events.append("check")
        return valid

    func place(item):
        item.occupiedCells = [pose[0],pose[0]+(Vector2.DOWN if pose[1]%2 else Vector2.RIGHT)]
        item.placed = true
        items.append(item)

    func isTradeActive():
        return active

    func getItems():
        return items


class TestStart:
    extends Button
    var enabled = true
    var starts = 0

    func activateButton():
        starts += 1


class TestCombat:
    extends Node2D
    enum Phase { Combat, OffScreen, RoundResult, RoundResultSkippable, RunResult, RunResultSkippable }
    var phase = Phase.Combat
    var survivalPromptActive = false
    var UI = {"visible":true}
    var skips = 0

    func cancelSurvivalMode():
        survivalPromptActive = false

    func startSurvivalMode():
        survivalPromptActive = false
        phase = Phase.OffScreen

    func skipIfPossible():
        skips += 1
        phase = Phase.OffScreen


class Character:
    var INVENTORY = Stock.new()

    func getBaseMaxHealth():
        return 25

    func getBaseMaxStamina():
        return 5.0


class Sell:
    var tradeNode = Stock.new()
    var hovered = false
    var box = {"global_position":Vector2(300,100)}
    var rect = Rect2(280,80,40,40)
    var shown = true
    func is_processing():
        return shown
    func is_visible_in_tree():
        return shown


class TestGame:
    extends Node
    signal menu_close
    var options
    var PLAYER = Character.new()
    var STORAGEBOX = Stock.new()
    var SELLBOX = Sell.new()
    var SELECTING = false
    var itemsAreFusing = false
    var restricted = false
    var layers = []
    var locks = 0

    func getCannotPickBags():
        return restricted

    func setInventoryEditMode(mode):
        if draggedItem != null:
            return
        inventoryEditMode = mode
        layers.append(mode)
        if mode == 0:
            for item in PLAYER.INVENTORY.items.duplicate():
                if item.floating:
                    PLAYER.INVENTORY.items.erase(item)
                    STORAGEBOX.items.append(item)
                    item.placed = false

    func cancelSwitch():
        canCancelSwitch = false

    func onItemLocked():
        locks += 1
    var draggedItem = null
    var gridStorage
    var rerollRope
    var lastItemDropTime = 0.0
    var canCancelSwitch = false
    var inventoryEditMode = 0
    var replacementPending = false
    var startCombatButton = TestStart.new()
    enum State { Title, Shop, Combat }
    var state = State.Title
    var warning
    var blocked = false

    func isRing(_item):
        return false

    func isSwitchToCombatPossible():
        return true

    func isActive():
        return blocked
    var curRound = 3
    var curClass = 2
    var curLoadout = 1
    var curMode = 1
    var wins = 2
    var losses = 0
    var tries = 4
    var survivalMode = false
    var gold = 4
    var ready_for_shop = false

    func getGold():
        return gold

    func isShopActive():
        return ready_for_shop and state == State.Shop

    func isMenuOpen():
        return false


class TestOffer:
    var reserved = true
    var item
    var onSale = true
    var bought = false
    var normalPrice = 71
    var salePrice = 83
    var price = 83
    var salePriceLabel = {"text":"3"}
    var priceLabel = {"text":"6"}
    var free = false

    func canPlayerReserve():
        return not bought

    func onReserveButtonPressed():
        reserved = not reserved


class PhysicsRope:
    extends Node2D
    var tagSprite
    var grabbed = false
    var rerollReadyTime = 0.0

    func isGrabbed():
        return grabbed


class TestRope:
    extends Button
    var game
    var tag
    var physicsRope
    var rerollReadyTime = 0.0
    var physical_pulls = 0

    func isGrabbed():
        return false

    func onPhysicsRopePulled():
        physical_pulls += 1
        onPulled()

    func onPulled():
        game.gold -= 1


class TestShop:
    extends Node
    var slots = []
    var chooseOneShop = false
    var rerollsThisRound = 0

    func getRerollCost():
        return 1


class GemSlot:
    var owner
    var gem
    var open = true
    var global_position = Vector2(150,500)
    func getItem():
        return owner.get_ref()
    func isEmpty():
        return gem == null
    func getGem():
        return gem
    func isAvailable():
        return open


class TestItem:
    var game
    var bag = false
    var gid = 123
    var sockets = []
    var fusing = false
    var draggingParent = null
    var affordable = true
    var focus = false
    var moving = false
    var allowed = true
    var can_sell = true
    var lockable = false
    var locked = false
    var gem = false
    var floating = false
    var global_position = Vector2.ZERO
    var attached
    var hoveredSocket
    var events = []
    var direction = 3
    var pickup_frame = 0
    var offer
    var forbid_drop = false

    func _init():
        var slot = GemSlot.new()
        slot.owner = weakref(self)
        sockets.append(slot)

    func is_visible_in_tree():
        return visible
    func isMovingBack():
        return moving
    func canGainFocus():
        return not focus and allowed
    func gainFocus():
        focus = canGainFocus()
    func loseFocus():
        focus = false
    func canBePicked():
        return focus and isPickingPossible() and not (bag and placed and game.restricted)
    func canBeDropped():
        return not forbid_drop and Engine.get_frames_drawn() > pickup_frame
    func canBeLocked():
        return canBePicked() and (not bag or lockable)
    func canBeSold():
        return can_sell
    func canLockBag():
        return lockable
    func unlockCombining():
        locked = false
    func lockCombining():
        locked = true
    func pickup():
        if not canBePicked():
            return
        if attached != null:
            hoveredSocket = attached
            attached.gem = null
            attached = null
        game.PLAYER.INVENTORY.items.erase(self)
        game.STORAGEBOX.items.erase(self)
        placed = false
        pickup_frame = Engine.get_frames_drawn()
        game.draggedItem = self
        events.append("picked")
    func cancelDrag():
        events.append("cancelled")
        if offer == null and not self in game.STORAGEBOX.items:
            game.STORAGEBOX.items.append(self)
        game.draggedItem = null
        focus = false
    func rotateRight():
        direction = (direction+1)%4
    func drop():
        events.append("drop")
        if hoveredSocket != null:
            attached = hoveredSocket
            attached.gem = self
            hoveredSocket = null
            return 6
        if game.STORAGEBOX.isHovered():
            game.STORAGEBOX.items.append(self)
            return 4
        if game.SELLBOX.hovered and game.SELLBOX.rect.has_point(global_position):
            var trade = game.SELLBOX.tradeNode
            if trade.isTradable(self):
                trade.active = false
                game.STORAGEBOX.items.append(trade.giveItem)
            else:
                game.gold += getSellPrice()
            return 5
        if global_position == Vector2(600,500):
            game.PLAYER.INVENTORY.place(self)
            return 0
        return 2
    func reactToDropResult(result):
        events.append(result)
        game.draggedItem = null
        focus = false
        if offer != null and result in [4,0]:
            offer.bought = true
            game.gold -= int(offer.salePriceLabel.text if offer.onSale else offer.priceLabel.text)
            offer = null
    var occupiedCells = [Vector2(2, 1), Vector2(2, 2)]
    var rotation_degrees = -90.0
    var visible = true
    var placed = false
    var sprite = Sprite.new()

    func isPickingPossible():
        return allowed and not moving and game.draggedItem == null and game.inventoryEditMode in [0,1 if bag else 2]

    func getCollisionCells():
        return [Vector2.ZERO, Vector2.RIGHT]

    func getExtensionCells():
        return getCollisionCells()

    func isLocked():
        return locked

    func getSellPrice():
        return 2

    func getFaceDirection():
        return direction
    var weapon = false

    func getName():
        return "Sample"

    func getTranslatedName(_one_line):
        return "样品"

    func getIndex():
        return gid

    func isGem():
        return gem

    func isBag():
        return bag

    func isWeapon():
        return weapon

    func getPrice():
        return 6

    func getSalePrice():
        return 3

    func getGems():
        return [sockets[0].gem]

    func getGemsNoNull():
        return [] if sockets[0].isEmpty() else getGems()

    func getTopLeftCell():
        return occupiedCells[0]


class TestUtil:
    extends Node
    var time = 20.0
    var chineseFont1 = load("res://test.otf" if File.new().file_exists("res://test.otf") else "res://test.ttf")
    var chineseFont2 = load("res://title.ttf")
