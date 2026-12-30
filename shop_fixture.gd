extends SceneTree
# 购物报价、保留和刷新绳的隔离测试替身。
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


class Crafting:
    extends Node
    var updatePending = false
    var itemsAvailablePending = []
    var itemsRemovedPending = []
