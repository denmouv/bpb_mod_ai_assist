extends SceneTree
# 仅测试用，合成商店与玩家。端口由 Python 夹具动态分配。
class Stock:
    var items = []
    var tilemap = TileMap.new()

    func isTradeActive():
        return false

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


class TestGame:
    extends Node
    signal menu_close
    var options
    var PLAYER = Character.new()
    var STORAGEBOX = Stock.new()
    var SELLBOX = {"tradeNode": Stock.new()}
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


class TestItem:
    var bag = false
    var occupiedCells = [Vector2(2, 1), Vector2(2, 2)]
    var rotation_degrees = -90.0
    var visible = true
    var placed = false
    var sprite = Sprite.new()

    func isPickingPossible():
        return true

    func getCollisionCells():
        return [Vector2.ZERO, Vector2.RIGHT]

    func getExtensionCells():
        return getCollisionCells()

    func isLocked():
        return false

    func getSellPrice():
        return 2

    func getFaceDirection():
        return 3
    var weapon = false

    func getName():
        return "Sample"

    func getTranslatedName(_one_line):
        return "样品"

    func getIndex():
        return 123

    func isGem():
        return false

    func isBag():
        return bag

    func isWeapon():
        return weapon

    func getPrice():
        return 6

    func getSalePrice():
        return 3

    func getGems():
        return [null]

    func getGemsNoNull():
        return []

    func getTopLeftCell():
        return occupiedCells[0]


class TestUtil:
    extends Node
    var time = 20.0
    var chineseFont1 = load("res://test.otf" if File.new().file_exists("res://test.otf") else "res://test.ttf")
    var chineseFont2 = load("res://title.ttf")
