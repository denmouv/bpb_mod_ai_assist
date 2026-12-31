extends "res://shop_fixture.gd"
# 仅测试用，合成玩家与场景。
class Stock:
    var items = []
    var tilemap = TileMap.new()
    var active = false
    var wantItem
    var giveItem
    var center = Vector2(100,100)
    var game
    var valid = true
    var strict_general_coverage = false
    var pose
    var pushes = 0

    func isTradable(item):
        return active and wantItem.getIndex() == item.getIndex()

    func getTradeGiveData():
        return null

    func getStorageRect():
        return Rect2(0,0,200,200)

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
        if strict_general_coverage and game.inventoryEditMode==0:
            var cells = [pose[0],pose[0]+(Vector2.DOWN if pose[1]%2 else Vector2.RIGHT)]
            for cell in cells:
                if cell.x<0 or cell.x>=9 or cell.y<0 or cell.y>=7:
                    return false
                var covered = false
                for other in items:
                    if cell in other.occupiedCells:
                        if other.isBag()==item.isBag():
                            return false
                        covered = covered or other.isBag()
                if not item.isBag() and not covered:
                    return false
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
    var menu_open = false

    func isRing(_item):
        return false

    func isSwitchToCombatPossible():
        return canSwitchToCombat and curMode!=Mode.Lobbies

    func isActive():
        return blocked
    var curRound = 3
    var curClass = 2
    var curLoadout = 1
    enum Mode { Ranked, Unranked, Lobbies, Unselected, History }
    var curMode = Mode.Unranked
    var canSwitchToCombat = true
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
        return menu_open


class TestItem:
    extends "res://socket_fixture.gd"
    pass


class TestUtil:
    extends Node
    var time = 20.0
    var chineseFont1 = load("res://test.otf" if File.new().file_exists("res://test.otf") else "res://test.ttf")
    var chineseFont2 = load("res://title.ttf")


# Synthetic room objects expose the original vanilla local-member Ready API.
class TestRoomMember:
    extends Reference
    var readyForCombat = false


class TestLobbyTimer:
    extends Node
    var timerActive = true
    var remainingRoundTime = 45.0
    var waitingLabel = Label.new()
    var readyButton = Button.new()
    var own
    var ready_calls = 0

    func _ready():
        add_child(waitingLabel)
        waitingLabel.hide()
        add_child(readyButton)

    func onReadyPressed():
        ready_calls += 1
        own.readyForCombat = not own.readyForCombat


class TestRoomLobby:
    extends Reference
    var gameHasStarted = true
    var memberData = {"local":TestRoomMember.new(),"other":TestRoomMember.new()}
    var lobbyTimer
    var active = true

    func isInLobby():
        return active

    func isActiveMember():
        return active

    func isMe(key):
        return key=="local"

    func getOwnMemberData():
        return memberData["local"]


class TestRunDatabase:
    extends Node
    var lobbies = TestRoomLobby.new()

    func _ready():
        var timer = TestLobbyTimer.new()
        timer.own = lobbies.getOwnMemberData()
        lobbies.lobbyTimer = timer
        add_child(timer)
