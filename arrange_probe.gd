extends Reference
# Synthetic original-call contract; no actual game, model or engine rollback claim.
class Rules:
    var blocked = false
    func getCannotPickBags():
        return blocked


class Root:
    var gid
    var shape
    var bag = false
    var placed = false
    var dragged = false
    var pickable = true
    var direction = 0
    var point = Vector2.ZERO
    var game
    var gems_ids = []
    var gems_uids = []
    var locked = false

    func getIndex():
        return gid
    func isBag():
        return bag
    func isPickingPossible():
        return pickable
    func getTopLeftCell():
        return point
    func getFaceDirection():
        return direction
    func rotateToDeferred(_target):
        pass
    func pickup():
        dragged = true
        game.draggedItem = self
    func cancelDrag():
        dragged = false
        game.draggedItem = null
    func dropIntoInventory(_swapped):
        pass
    func reactToDropResult(_result):
        game.draggedItem = null


class Inventory:
    var items = []
    var fail_gid = -1
    var moves = []
    var game

    func getItems():
        return items
    func orientItem(item, point, direction):
        item.point = point
        item.direction = direction
    func canAddItemOrBag(item):
        return item.gid != fail_gid
    func tryAddItem(item, hotswap):
        if hotswap or item.dragged:
            return 1
        game.STORAGEBOX.items.erase(item)
        items.append(item)
        item.placed = true
        moves.append(item.gid)
        return 0


class Storage:
    var items = []
    var inv
    func getItems():
        return items
    func pushAllToStorage():
        for item in inv.items.duplicate():
            if not item.bag:
                inv.items.erase(item)
                items.append(item)
                item.placed = false
    func pushItemsToStorage(bags):
        for bag in bags:
            inv.items.erase(bag)
            items.append(bag)
            bag.placed = false


class Game:
    var PLAYER = {"INVENTORY": Inventory.new()}
    var STORAGEBOX = Storage.new()
    var draggedItem = null
    var canCancelSwitch = false
    var inventoryEditMode = 0
    var replacementPending = false
    func isShopActive():
        return true
    func isMenuOpen():
        return false


class Host:
    var policy
    var steps
    var game = Game.new()
    var shop = {}
    var util = null
    var current = {}
    var rules = Rules.new()
    var stale = false
    var gold = 9

    func setup(p, s):
        policy = p
        steps = s
        game.PLAYER.INVENTORY.game = game
        game.STORAGEBOX.inv = game.PLAYER.INVENTORY
        current = _snapshot()
    func _available():
        return game.draggedItem == null
    func _unchanged():
        return not stale and JSON.print(current) == JSON.print(_snapshot())
    func get_node(_name):
        return rules
    func _node(pose):
        for item in game.STORAGEBOX.items:
            if str(item.get_instance_id()) == pose.uid:
                return item
        return null
    func root(gid, shape, bag = false):
        var item = Root.new()
        item.gid = gid
        item.shape = shape
        item.bag = bag
        item.game = game
        game.STORAGEBOX.items.append(item)
        return item
    func dispose():
        var inv = game.PLAYER.INVENTORY
        for item in inv.items + game.STORAGEBOX.items:
            item.game = null
        inv.items.clear()
        game.STORAGEBOX.items.clear()
        inv.game = null
        game.STORAGEBOX.inv = null
    func _snapshot():
        var doc = {"round": 3, "gold": gold, "class_id": 1, "rerolls": 0, "reroll_cost": 1, "choose_one": false,
            "trade_active": false, "want": null, "give": null, "health": 25, "base_stamina": 5, "shop": [], "board": [], "storage": []}
        var i = 0
        for item in game.PLAYER.INVENTORY.items + game.STORAGEBOX.items:
            var row = {"uid": str(item.get_instance_id()), "gid": item.gid, "shape": item.shape, "bag": item.bag,
                "index": i, "locked": item.locked, "gems_ids": item.gems_ids.duplicate(), "gems_uids": item.gems_uids.duplicate()}
            if item.placed:
                row.x = int(item.point.x)
                row.y = int(item.point.y)
                row.rot = item.direction * 90
                row.cells = []
                for cell in policy.cells(item.shape, row.x, row.y, row.rot):
                    row.cells.append([int(cell.x), int(cell.y)])
                doc.board.append(row)
            else:
                doc.storage.append(row)
            i += 1
        return doc


func entry(row):
    return {"uid": row.uid, "gid": row.gid, "index": row.index}


func pose(row, x, y, rot):
    var result = entry(row)
    result.x = x
    result.y = y
    result.rot = rot
    return result


func scenario(policy, steps):
    var host = Host.new()
    var pack = host.root(7, [[1,1],[1,1]], true)
    var sword = host.root(123, [[1,1]])
    sword.gems_ids = [188, null]
    sword.gems_uids = ["gem-instance", null]
    var single = host.root(39, [[1]])
    host.root(40, [[1]])
    host.setup(policy, steps)
    var roots = host.current.storage
    var action = {"type": "arrange", "probability": 1, "plan": {"schema":"bpb.arrange.v1","round":3,
        "placements":[pose(roots[0],0,0,0),pose(roots[1],0,0,90),pose(roots[2],1,1,0)],
        "storage":[entry(roots[3])]}}
    return {"host":host,"action":action,"pack":pack,"sword":sword,"single":single}


func run(test, policy, arranger, steps):
    var data = scenario(policy, steps)
    var h = data.host
    var a = data.action
    test._check(policy.visible_choices(h.current, [a]) == [a], "whole layout sole probability")
    for mode in ["duplicate", "overlap", "unsupported", "bag after gear", "foreign root", "stale round", "incomplete", "bad rotation"]:
        var bad = a.duplicate(true)
        match mode:
            "duplicate":
                bad.plan.storage[0] = entry(h.current.storage[2])
            "overlap":
                bad.plan.placements[2].x = 0
            "unsupported":
                bad.plan.placements[2].x = 8
            "bag after gear":
                var first = bad.plan.placements.pop_front()
                bad.plan.placements.append(first)
            "foreign root":
                bad.plan.placements[1].uid = "foreign"
            "stale round":
                bad.plan.round = 2
            "incomplete":
                bad.plan.storage.clear()
            "bad rotation":
                bad.plan.placements[1].rot = 91
        test._check(not policy._legal(h.current, bad), "whole layout rejects " + mode)
    var changed = h.current.duplicate(true)
    changed.storage[2].gems_ids = [188]
    changed.storage[2].gems_uids = ["gem-instance"]
    test._check(not policy._legal(changed, a), "duplicate socket instance")
    changed = h.current.duplicate(true)
    var replacement = a.duplicate(true)
    changed.storage[1].gid = 263
    replacement.plan.placements[1].gid = 263
    test._check(not policy._legal(changed, replacement), "nonreversible native replacements refused")
    h.stale = true
    test._check(arranger.prepare(h, a).status == "stale", "stale preflight no native mutations")
    h.stale = false
    h.rules.blocked = true
    test._check(arranger.prepare(h, a).status == "invalid", "native bag rule")
    h.rules.blocked = false
    data.single.pickable = false
    test._check(arranger.prepare(h, a).status == "wait" and h.game.PLAYER.INVENTORY.moves.empty(), "all items ready before first mutation")
    data.single.pickable = true
    var ready = arranger.prepare(h, a)
    test._check(ready.status == "ready" and ready.nodes.size() == 3, "complete preflight")
    var result = arranger.apply(h, a, ready.nodes)
    test._check(typeof(result) == TYPE_BOOL and result and h.game.PLAYER.INVENTORY.moves == [7,123,39], "same callback all native placements bag-first")
    var final = h._snapshot()
    test._check(arranger.verified(policy, h.current, a.plan, final), "exact whole board storage complement and sockets")
    var wrong = final.duplicate(true)
    wrong.board[1].gems_uids[0] = "other-gem"
    test._check(not arranger.verified(policy, h.current, a.plan, wrong), "socket identity drift")
    wrong = final.duplicate(true)
    wrong.board[1].cells[0][0] = 2
    test._check(not arranger.verified(policy, h.current, a.plan, wrong), "physical cells not guessed")
    wrong = final.duplicate(true)
    wrong.storage[0].locked = true
    test._check(not arranger.verified(policy, h.current, a.plan, wrong), "storage lock drift")
    wrong = final.duplicate(true)
    wrong.gold += 1
    test._check(not arranger.verified(policy, h.current, a.plan, wrong), "economy drift")
    h.dispose()
    data = scenario(policy, steps)
    h = data.host
    a = data.action
    ready = arranger.prepare(h, a)
    h.game.PLAYER.INVENTORY.fail_gid = 123
    test._check(not arranger.apply(h, a, ready.nodes) and h.game.PLAYER.INVENTORY.moves == [7], "late native rejection stops batch, no substitute")
    h.gold += 1
    test._check(not arranger.return_to_storage(h, h.current) and h.game.PLAYER.INVENTORY.items.size() == 1, "unproven asset change never mutates rollback")
    h.gold -= 1
    test._check(arranger.return_to_storage(h, h.current) and arranger.recovered(h.current, h._snapshot()), "safe physical return verifies actual roots")
    h.dispose()
