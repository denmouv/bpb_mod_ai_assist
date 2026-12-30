extends Reference
# Only an empty, fully preflighted board is rebuilt in the same callback.
# Native placement still emits its real events; never claim engine/RNG atomicity.


func prepare(host, action):
    if not host._available() or not host._unchanged() or not host.policy._legal(host.current, action):
        return {"status": "stale"}
    if not host.game.PLAYER.INVENTORY.getItems().empty():
        return {"status": "invalid"}
    # 逐件核对原生仓库，不以可见性或绘制顺序代替实物身份。
    var box = host.game.STORAGEBOX.getItems()
    var all_roots = {}
    for row in host.current.storage:
        all_roots[row.uid] = row.gid
    if box.size() != all_roots.size():
        return {"status": "invalid"}
    for root in box:
        if not is_instance_valid(root) or not all_roots.has(str(root.get_instance_id())) or all_roots[str(root.get_instance_id())] != root.getIndex() or root.placed:
            return {"status": "invalid"}
        all_roots.erase(str(root.get_instance_id()))
    if not all_roots.empty():
        return {"status": "invalid"}
    var nodes = []
    for pose in action.plan.placements:
        var item = host._node(pose)
        if not is_instance_valid(item) or str(item.get_instance_id()) != pose.uid or item.getIndex() != pose.gid or item.placed or not item in host.game.STORAGEBOX.getItems():
            return {"status": "invalid"}
        if item.isBag() and host.get_node("/root/CustomRules").getCannotPickBags():
            return {"status": "invalid"}
        if not item.isPickingPossible():
            return {"status": "wait"}
        nodes.append(item)
    return {"status": "ready", "nodes": nodes}


# No yielding, timers or per-item requests: native orientation and snapped
# coordinates are set immediately. Native particles/tweens remain authentic.
func apply(host, action, nodes):
    var placements = action.plan.placements
    for i in range(placements.size()):
        var pose = placements[i]
        var item = nodes[i]
        if not is_instance_valid(item) or str(item.get_instance_id()) != pose.uid or item.placed or not item in host.game.STORAGEBOX.getItems() or not item.isPickingPossible():
            return false
        var step = {"type": "place", "x": pose.x, "y": pose.y, "rot": pose.rot}
        if not host.steps.arranged(host.game, step, item):
            return false
        if not is_instance_valid(item) or not item.placed or item.getTopLeftCell() != Vector2(pose.x, pose.y) or item.getFaceDirection() * 90 != pose.rot:
            return false
    return true


func _root_map(state):
    var found = {}
    for row in state.board + state.storage:
        if found.has(row.uid):
            return null
        var stable = row.duplicate(true)
        for key in ["index", "x", "y", "rot", "cells", "neighbors", "recipe_products", "special_zone", "can_store", "can_place", "can_lock", "can_socket", "can_unsocket", "can_sell", "tradable"]:
            stable.erase(key)
        for gem in stable.get("mounts",[]):
            for key in ["neighbors","recipe_products","can_lock"]:
                gem.erase(key)
        found[row.uid] = JSON.print(stable, "", true)
    return found


func _shop(state):
    var rows = []
    for offer in state.shop:
        var stable = offer.duplicate(false)
        stable.erase("buyable")
        stable.erase("can_place")
        stable.erase("can_freeze")
        rows.append(stable)
    return JSON.print(rows, "", true)


func same_assets(before, after):
    if after.empty():
        return false
    for key in ["round", "class_id", "gold", "rerolls", "reroll_cost", "choose_one", "trade_active", "want", "give", "health", "base_stamina"]:
        if before.get(key) != after.get(key):
            return false
    if _shop(before) != _shop(after):
        return false
    var a = _root_map(before)
    var b = _root_map(after)
    if a == null or b == null or a.size() != b.size():
        return false
    for uid in a:
        if not b.has(uid) or a[uid] != b[uid]:
            return false
    return true


func _cell_set(pairs):
    var result = {}
    for pair in pairs:
        var key = Vector2(pair[0], pair[1])
        if result.has(key):
            return null
        result[key] = true
    return result


func verified(policy, before, plan, after):
    if not same_assets(before, after) or after.board.size() != plan.placements.size() or after.storage.size() != plan.storage.size():
        return false
    var by_uid = {}
    for pose in plan.placements:
        by_uid[pose.uid] = pose
    for row in after.board:
        if not by_uid.has(row.uid):
            return false
        var pose = by_uid[row.uid]
        if row.x != pose.x or row.y != pose.y or row.rot != pose.rot:
            return false
        var actual = _cell_set(row.cells)
        var expected = policy.cells(row.shape, pose.x, pose.y, pose.rot)
        if actual == null or actual.size() != expected.size():
            return false
        for cell in expected:
            if not actual.has(cell):
                return false
        by_uid.erase(row.uid)
    var remaining = {}
    for entry in plan.storage:
        remaining[entry.uid] = true
    for row in after.storage:
        if not remaining.has(row.uid):
            return false
        remaining.erase(row.uid)
    return by_uid.empty() and remaining.empty()


# Reversible *physical* fallback only. Native callbacks and sound RNG are not
# reversible; if ownership/economy/locks/gems changed, do not touch it again.
func return_to_storage(host, before):
    if not host._available() or not same_assets(before, host._snapshot()):
        return false
    if host.game.PLAYER.INVENTORY.getItems().empty():
        return true
    if host.get_node("/root/CustomRules").getCannotPickBags():
        return false
    return host.sequence.begin(host, {"type": "store_all"}, true)


func recovered(before, after):
    return same_assets(before, after) and after.board.empty()
