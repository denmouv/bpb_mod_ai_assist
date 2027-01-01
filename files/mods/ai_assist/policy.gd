extends Reference
# 静态可核对的几何规则。落位仍由游戏的原生判定二次确认。
const TYPES = ["buy", "freeze", "reroll", "combat", "place", "store", "lock", "sell", "store_all", "arrange", "trade", "socket", "unsocket"]
# P3 decoder.execution.REPLACED_ON_DROP (backend also validates its actual set).
const REPLACED_ON_DROP = [263, 353, 432, 455]
var shop_enable = preload("res://mods/ai_assist/shop_enable.gd").new()


func _replaced(gid):
    return gid in REPLACED_ON_DROP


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


func _room(state, row, separate = false):
    var room = {}
    if separate and not row.bag:
        for y in range(7):
            for x in range(9):
                room[Vector2(x,y)] = true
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


func _legal(state, action):
    if typeof(action) != TYPE_DICTIONARY or not action.get("type") in TYPES:
        return false
    var kind = action.type
    var p = action.get("probability")
    if not typeof(p) in [TYPE_INT, TYPE_REAL] or not (p > 0 and p <= 1):
        return false
    if kind == "arrange":
        return p == 1 and action.size() == 3 and arrangement(state, action.get("plan"))
    if kind == "store_all":
        return action.size() == 2 and state.can_store_all
    if kind == "combat":
        return action.size() == 2 and state.layer == 0 and state.can_combat and not state.choose_one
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
            if not row.can_place:
                return false
        "freeze":
            return action.size() == 3 and not state.choose_one and row.can_freeze
        "lock":
            if action.size() == 3:
                return row.can_lock
            if action.has("socket"):
                if not row.has("cells") or not _int_in(action.socket,row.gems_uids.size()) or action.size()!=6:
                    return false
                for gem in row.mounts:
                    if gem.slot==action.socket and gem.uid==action.get("uid"):
                        return (gem.can_lock and typeof(action.get("locked"))==TYPE_BOOL
                            and gem.locked!=action.locked and p==1)
                return false
            return (action.size()==5 and row.can_lock and row.has("cells") and row.uid==action.get("uid")
                and typeof(action.get("locked"))==TYPE_BOOL and row.locked!=action.locked and p==1)
        "sell", "trade":
            return (action.size() == 3 and not row.locked and (not row.has("cells") or row.can_store)
                and (row.tradable and state.trade_active if kind == "trade" else row.can_sell and not row.tradable))
        "socket":
            if not action.size() in [5,7] or not row.gem or not row.can_socket or not _int_in(action.get("host"), state.storage.size() + state.board.size()) or action.host == action.index:
                return false
            var receiver = (state.board + state.storage)[int(action.host)]
            if action.size()==7 and (row.has("cells") or not receiver.has("cells")
                or receiver.uid!=action.get("host_uid") or row.uid!=action.get("uid") or p!=1):
                return false
            return receiver.can_socket and _int_in(action.get("socket"), receiver.gems_ids.size()) and receiver.gems_ids[int(action.socket)] == null
        "unsocket":
            return action.size() == 4 and row.can_unsocket and _int_in(action.get("socket"), row.gems_ids.size()) and row.gems_ids[int(action.socket)] != null
        "store":
            var merchant = action.size()==4 and typeof(action.get("disable"))==TYPE_BOOL and action.disable
            return (action.size() == 3 or merchant) and row.can_store and row.has("cells")
        "place":
            if not row.can_place or row.has("cells"):
                return false
    if action.has("enable"):
        return kind in ["buy","place"] and action.size()==7 and shop_enable.plan(self,state,action)!=null
    if action.size() != 6 or not _int_in(action.get("x"), 9) or not _int_in(action.get("y"), 7):
        return false
    if not _int_in(action.get("rot"), 271) or not action.rot in [0, 90, 180, 270]:
        return false
    return _fits(row, _room(state, row, true), action.x, action.y, action.rot)


# The action is one complete target, not a distribution over independent poses.
# Build the same bag/content occupancy as native placement from an empty board.
func arrangement(state, plan):
    if typeof(plan) != TYPE_DICTIONARY or plan.size() != 4 or plan.get("schema") != "bpb.arrange.v1":
        return false
    if state.layer != 0 or plan.get("round") != state.round or not state.board.empty() or state.choose_one or not state.has("rerolls"):
        return false
    if typeof(plan.get("placements")) != TYPE_ARRAY or typeof(plan.get("storage")) != TYPE_ARRAY:
        return false
    if plan.placements.empty() or plan.placements.size() + plan.storage.size() != state.storage.size() or state.storage.size() > 96:
        return false
    var seen = {}
    if not _arrange_assets(state):
        return false
    var sim = state.duplicate(false)
    sim.board = []
    var ordinary = false
    for pose in plan.placements:
        if typeof(pose) != TYPE_DICTIONARY or pose.size() != 6 or not _int_in(pose.get("index"), state.storage.size()):
            return false
        var row = state.storage[int(pose.index)]
        if not _same_arrange_root(row, pose, seen):
            return false
        if row.gid in REPLACED_ON_DROP or (row.bag and ordinary):
            return false
        ordinary = ordinary or not row.bag
        if not _int_in(pose.get("x"), 9) or not _int_in(pose.get("y"), 7) or not _int_in(pose.get("rot"), 271) or not pose.rot in [0, 90, 180, 270]:
            return false
        if not _fits(row, _room(sim, row), pose.x, pose.y, pose.rot):
            return false
        var placed = row.duplicate(false)
        placed.cells = []
        for cell in cells(row.shape, pose.x, pose.y, pose.rot):
            placed.cells.append([int(cell.x), int(cell.y)])
        sim.board.append(placed)
    for entry in plan.storage:
        if typeof(entry) != TYPE_DICTIONARY or entry.size() != 3 or not _int_in(entry.get("index"), state.storage.size()):
            return false
        if not _same_arrange_root(state.storage[int(entry.index)], entry, seen):
            return false
    return seen.size() == state.storage.size()


func _arrange_assets(state):
    # Every root and socket child belongs to one actual current instance.
    var identities = {}
    for i in range(state.storage.size()):
        var row = state.storage[i]
        if row.get("index") != i or not _int_in(row.get("gid"), 519) or not _unique_uid(row.get("uid"), identities):
            return false
        if typeof(row.get("gems_ids")) != TYPE_ARRAY or typeof(row.get("gems_uids")) != TYPE_ARRAY or row.gems_uids.size() != row.gems_ids.size():
            return false
        for j in range(row.gems_ids.size()):
            var gem = row.gems_ids[j]
            var uid = row.gems_uids[j]
            if gem == null:
                if uid != null:
                    return false
            elif not _int_in(gem, 519) or not _unique_uid(uid, identities):
                return false
    for offer in state.shop:
        if not _unique_uid(offer.get("uid"), identities):
            return false
    return true


func _unique_uid(uid, identities):
    if typeof(uid) != TYPE_STRING or uid.empty() or uid.length() > 32 or identities.has(uid):
        return false
    identities[uid] = true
    return true


func _same_arrange_root(row, entry, seen):
    if typeof(entry.get("uid")) != TYPE_STRING or entry.uid != row.get("uid") or entry.get("index") != row.index or not _int_in(entry.get("gid"), 519) or entry.gid != row.gid or seen.has(entry.uid):
        return false
    seen[entry.uid] = true
    return true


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


func marks(state, decision, require_score = true):
    if not decision.get("phase") in ["entry", "shop", "layout", "mount", "recipe", "combat"]:
        return null
    if require_score and decision.phase in ["layout", "combat"] and score_line(decision).empty():
        return null
    var result = decision.get("highlights")
    if typeof(result) != TYPE_ARRAY or result.size() > 10 or (decision.phase == "layout" and not result.empty()):
        return null
    var total = 0.0
    for action in result:
        if not _legal(state, action) or action.type == "arrange":
            return null
        total += action.probability
    if total > 1.0001:
        return null
    return result


func score_line(decision):
    var count = decision.get("count")
    var wins = decision.get("wins")
    var size = decision.get("candidates")
    if not _int_in(count, 100001) or count == 0 or not _int_in(wins, count + 1) or not _int_in(size, 11) or size == 0:
        return ""
    return "%d 选 1 · 胜率 %.1f%%（%d 场）" % [size, 100.0 * wins / count, count]


func review(host,actions,decision):
    if host.cycle.review_clear(host,actions,decision):
        return
    if decision.get("phase")=="hold":
        var reasons={"finish_clear_changed":"开战收纳前实物状态已变化，停止自动。",
            "shop_no_progress":"商店操作未改变状态，停止重复请求。",
            "shop_unverified_action":"上一步操作回执不符，已停止自动，不重试交易。"}
        if typeof(actions)!=TYPE_ARRAY or not actions.empty() or not reasons.has(decision.get("stop_reason")):
            host._fail("模型停止回执无效，已停止自动。")
        else:
            host._fail(reasons[decision.stop_reason])
        return
    var state = host.current
    var visible = visible_choices(state, actions)
    if visible == null or visible.empty():
        host._fail("模型操作与当前盘面不符，请重试。")
        return
    var choice = visible[0]
    var phase = decision.get("phase","")
    if phase == "entry" and (not choice.type in ["store_all","lock"] or (choice.type == "lock"
        and (choice.size()!=3 or not target(state,choice).locked or target(state,choice).has("cells")))):
        host._fail("进店整理指令不符。")
        return
    if (phase == "layout") != (visible.size()==1 and choice.type=="arrange") or (phase=="layout" and decision.get("confidence")!=null):
        host._fail("整盘摆放协议不符。")
        return
    if phase == "mount":
        if actions.size()!=1 or not host.mounts.approve(host,choice):
            host._fail("镶嵌目标与当前仓库或孔位不符，已停止自动。")
            return
    elif choice.type=="socket":
        host._fail("镶嵌时机不符，已停止自动。")
        return
    elif phase in ["combat","recipe"]:
        if actions.size()!=1 or not host.recipes.approve(host,choice,decision):
            host._fail("尚未核验本轮配方或整盘结果，未开战。")
            return
    elif host.layout_round != -1 or choice.type == "combat" or (choice.type == "lock" and phase != "entry"):
        host._fail("操作与当前合成阶段不符，已停止。")
        return
    var highlights = marks(state, decision)
    if highlights == null:
        host._fail("模型选择概率无效。")
        return
    host.choices = visible
    host.phase = phase
    host.frames.highlight(host,highlights,choice)
    host.run.hint_tooltip = score_line(decision) if phase in ["layout","combat"] else ""
    if phase == "mount":
        host.run.hint_tooltip = "准备镶嵌宝石"
    if phase == "recipe":
        host.run.hint_tooltip = "准备锁定合成材料" if choice.locked else "准备解锁合成材料"
    if phase=="shop":
        host.run.hint_tooltip=host.cycle.shop_diagnostic(decision)
    if phase == "combat" and decision.get("recipe_unresolved",false):
        host.run.hint_tooltip += " · 合成冲突未解决，保留原配方"
        push_warning("AI 辅助：未找到可核验的改锁路径，保留原配方。")
    if host.auto_play:
        host._schedule()
