extends Reference
# 静态可核对的几何规则。落位仍由游戏的原生判定二次确认。
const TYPES = ["buy", "freeze", "reroll", "combat", "place", "store", "lock", "sell"]


func _int_in(n, size):
    return typeof(n) in [TYPE_REAL, TYPE_INT] and n >= 0 and n < size and n == int(n)


func target(state, action):
    if action.has("slot"):
        for item in state.shop:
            if item.slot == action.slot:
                return item
    if action.has("index"):
        return (state.board + state.storage)[int(action.index)]
    return {}


func cells(shape, x, y, rot):
    var points = []
    var minimum = Vector2(INF, INF)
    var original = []
    for i in range(shape.size()):
        for j in range(shape[i].size()):
            if shape[i][j] == 1:
                original.append(Vector2(j, i))
    for point in original:
        for _i in range(int(rot / 90)):
            point = Vector2(-point.y, point.x)
        points.append(point)
        minimum.x = min(minimum.x, point.x)
        minimum.y = min(minimum.y, point.y)
    for i in range(points.size()):
        points[i] += Vector2(x, y) - minimum
    return points


func _room(state, row):
    var room = {}
    for item in state.board:
        if item.get("index") == row.get("index"):
            continue
        if item.bag:
            for pair in item.cells:
                room[Vector2(pair[0], pair[1])] = true
    if not row.bag:
        for item in state.board:
            if item.bag or item.get("index") == row.get("index"):
                continue
            for pair in item.cells:
                room.erase(Vector2(pair[0], pair[1]))
    return room


func _fits(row, room, x, y, rot):
    if row.shape.empty():
        return false
    for point in cells(row.shape, x, y, rot):
        if point.x < 0 or point.x >= 9 or point.y < 0 or point.y >= 7:
            return false
        if room.has(point) == row.bag:
            return false
    return true


func _first_fit(state, row):
    var room = _room(state, row)
    for rot in [0, 90, 180, 270]:
        for y in range(7):
            for x in range(9):
                if _fits(row, room, x, y, rot):
                    return {"x": x, "y": y, "rot": rot}
    return {}


func _legal(state, action):
    if typeof(action) != TYPE_DICTIONARY or not action.get("type") in TYPES:
        return false
    var kind = action.type
    var p = action.get("probability")
    if not typeof(p) in [TYPE_INT, TYPE_REAL] or not (p > 0 and p <= 1):
        return false
    if kind == "combat":
        return action.size() == 2 and state.can_combat and not state.choose_one
    if kind == "reroll":
        return action.size() == 2 and state.can_reroll
    if kind in ["buy", "freeze"]:
        if not _int_in(action.get("slot"), 5) or action.has("index"):
            return false
    elif not _int_in(action.get("index"), state.storage.size() + state.board.size()) or action.has("slot"):
        return false
    var row = target(state, action)
    if row.empty():
        return false
    match kind:
        "buy":
            if not row.buyable:
                return false
            if action.size() == 3:
                return true
        "freeze":
            return action.size() == 3 and not state.choose_one
        "lock":
            return action.size() == 3 and not row.bag
        "sell":
            return action.size() == 3 and not row.bag and not row.locked and not state.trade_active
        "store":
            return action.size() == 3 and not row.bag and row.has("cells")
        "place":
            if row.bag and row.has("cells"):
                return false
    if action.size() != 6 or not _int_in(action.get("x"), 9) or not _int_in(action.get("y"), 7):
        return false
    if not _int_in(action.get("rot"), 271) or not action.rot in [0, 90, 180, 270]:
        return false
    return _fits(row, _room(state, row), action.x, action.y, action.rot)


func _higher(a, b):
    return a.probability > b.probability


func visible_choices(state, actions):
    if typeof(actions) != TYPE_ARRAY or actions.empty() or actions.size() > 128:
        return null
    var total = 0.0
    var seen = {}
    var visible = []
    for action in actions:
        if not _legal(state, action):
            return null
        var key = [action.type, action.get("slot"), action.get("index"), action.get("x"), action.get("y"), action.get("rot")]
        var token = JSON.print(key)
        if seen.has(token):
            return null
        seen[token] = true
        total += action.probability
        if action.probability > 0.05:
            visible.append(action)
    if abs(total - 1.0) > 0.0001:
        return null
    visible.sort_custom(self, "_higher")
    return visible


func describe(state, action):
    var row = target(state, action)
    var where = ""
    if action.has("x"):
        where = " → (%d,%d) %d°" % [action.x, action.y, action.rot]
    match action.type:
        "buy":
            return "买 %s · %d 金%s" % [row.label, row.price, where if where != "" else " → 入库"]
        "place":
            return "放 %s%s" % [row.label, where]
        "store":
            return "收起 " + row.label
        "freeze":
            return ("取消保留 " if row.reserved else "保留 ") + row.label
        "lock":
            return ("解锁 " if row.locked else "锁定 ") + row.label
        "sell":
            return "卖出 %s · 得 %d 金" % [row.label, row.sell_price]
        "reroll":
            return "刷新 · %d 金" % state.reroll_cost
        "combat":
            return "开始战斗"


func offline(state):
    var result = []
    var armed = false
    for item in state.board:
        armed = armed or item.weapon
    for item in state.storage:
        var pose = _first_fit(state, item)
        if pose.empty():
            continue
        pose.type = "place"
        pose.index = item.index
        pose.probability = 14
        result.append(pose)
        if result.size() >= 4:
            break
    for item in state.shop:
        if not item.buyable:
            if not item.reserved and item.sale and not state.choose_one:
                result.append({"type": "freeze", "slot": item.slot, "probability": 3})
            continue
        var action = _first_fit(state, item)
        if action.empty() and not state.choose_one:
            continue
        action.type = "buy"
        action.slot = item.slot
        action.probability = 12 if item.weapon and not armed else (7 if item.sale or item.bag else 3)
        result.append(action)
    if not state.choose_one:
        if state.can_reroll:
            result.append({"type": "reroll", "probability": 2})
        if state.can_combat:
            result.append({"type": "combat", "probability": 6 if state.gold < 3 else 1})
    var total = 0.0
    for option in result:
        total += option.probability
    for option in result:
        option.probability = option.probability / total
    return result
