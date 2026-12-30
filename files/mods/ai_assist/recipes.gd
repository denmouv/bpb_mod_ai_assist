extends Reference
# 只读原版已结算的合成边。搜索、候选试探均不在玩家的游戏对象上执行。
# 祭坛、稳定与不稳定重组器、闪亮斗篷在 recipes_updated 后直接占用材料。
const SPECIAL = [254,279,280,342]
var expected = null
var pending = null


func clear():
    expected = null
    pending = null


func settled(manager):
    return (is_instance_valid(manager) and not manager.updatePending
        and manager.itemsAvailablePending.empty() and manager.itemsRemovedPending.empty())


func _earlier(a,b):
    return a.base < b.base


func _zone(item,field):
    # 不调用过滤掉已占用者的 getAffectedItems。若缓存与实时覆盖不一致，不解算。
    var covered = item.getItemsInside() if item.getIndex()==254 else item.getItemsInAffectedCells()
    if item.getIndex()!=254 and covered != item.getItemsInAffectedCells_cached():
        return null
    var ids = []
    for other in covered:
        if not field.has(other) or item==other:
            return null
        ids.append(field[other])
    return ids


func _protected(state):
    var result = {}
    for row in state.board:
        if row.gid in SPECIAL:
            if row.special_zone == null:
                return null
            result[row.uid] = true
            for uid in row.special_zone:
                result[uid] = true
    for binding in state.special_bindings:
        result[binding.base] = true
        for uid in binding.inputs:
            result[uid] = true
    # 任何改锁都会重新触发星环检查。保护区域已占用者及其整组普通配方。
    for binding in state.bindings:
        if _touches(binding,result):
            result[binding.base] = true
            for uid in binding.inputs:
                result[uid] = true
    return result


func _touches(binding,fixed):
    if fixed.has(binding.base):
        return true
    for uid in binding.inputs:
        if fixed.has(uid):
            return true
    return false


func _retained(bindings,fixed):
    var result = []
    for binding in bindings:
        if _touches(binding,fixed):
            result.append(binding)
    return JSON.print(result,"",true)


func _metadata(item,row,field):
    var neighbors = item.getItemsInside() if item.isBag() else item.getNeighborItemsAndGems()+item.getTouchedBags()
    row.neighbors = []
    for other in neighbors:
        if not field.has(other) or other==item or field[other] in row.neighbors:
            return false
        row.neighbors.append(field[other])
    if row.gid in SPECIAL:
        row.special_zone = _zone(item,field)
    row.recipe_products = []
    for recipe in item.descriptor.recipes:
        row.recipe_products.append(recipe.fusedItem.getIndex())
    return true


func capture(manager,state,owned):
    if not settled(manager):
        return false
    var field = {}
    for row in state.board:
        var item = owned[row.index]
        field[item] = row.uid
        for gem in item.getGemsNoNull():
            field[gem] = str(gem.get_instance_id())
    for row in state.board:
        var item = owned[row.index]
        # 保留原顺序和被占用的候选，不能用 getCraftableNeighbors 过滤掉抢料者。
        if not _metadata(item,row,field):
            return false
        for mount in row.mounts:
            var gem = item.sockets[mount.slot].getGem()
            if field.get(gem)!=mount.uid or not _metadata(gem,mount,field):
                return false
    state.bindings = []
    state.special_bindings = []
    var taken = {}
    for base in field:
        var recipe = base.curRecipe
        if recipe == null and base.bondedIngredients.empty():
            continue
        if base.isLocked() or base.isBoundAsIngredient() or base.bondedIngredients.empty():
            return false
        var number = -1
        if recipe == null:
            if not base.getIndex() in SPECIAL:
                return false
        else:
            number = base.descriptor.recipes.find(recipe)
            if number < 0 or base.bondedIngredients.size() > recipe.getNumIngredients():
                return false
        var inputs = []
        for ingredient in base.bondedIngredients:
            if not field.has(ingredient) or ingredient == base or taken.has(ingredient):
                return false
            if ingredient.bondedBaseItem != base or not ingredient.isBoundAsIngredient() or ingredient.isLocked():
                return false
            inputs.append(field[ingredient])
            taken[ingredient] = true
        if recipe == null:
            state.special_bindings.append({"base":field[base],"inputs":inputs})
        else:
            state.bindings.append({"base":field[base],"product":recipe.fusedItem.getIndex(),
                "recipe":number,"inputs":inputs,"ready":base.isRecipeFinished()})
    for item in field:
        if item.isBoundAsIngredient() != taken.has(item):
            return false
    state.special_bindings.sort_custom(self,"_earlier")
    state.bindings.sort_custom(self,"_earlier")
    var fixed = _protected(state)
    for row in state.board:
        if fixed == null or fixed.has(row.uid):
            row.can_lock = false
        for gem in row.mounts:
            if fixed==null or fixed.has(gem.uid):
                gem.can_lock = false
    return settled(manager)


func topology(state):
    var rows = []
    for item in state.board:
        rows.append([item.uid,item.neighbors,item.recipe_products,item.get("special_zone")])
        for gem in item.mounts:
            rows.append([item.uid,gem.slot,gem.uid,gem.gid,gem.neighbors,gem.recipe_products])
    return JSON.print([rows,state.special_bindings],"",true)


func stamp(state):
    var locks = []
    for row in state.board:
        locks.append(row.locked)
        for gem in row.mounts:
            locks.append(gem.locked)
    return JSON.print([topology(state),locks,state.bindings],"",true)


# 摆放及每次改锁后至少两帧重新观察同一盘面。异步队列未清空不计入稳定帧。
func stable(host,record,state,now):
    # 拖放后半秒内刷新绳的合法性还会变化。等原版冷却结束，避免把它误判为换盘。
    if (state.empty() or host.capture_pending or not settled(host.crafting)
        or host.util.time <= host.game.lastItemDropTime+0.5):
        record.erase("sample")
        return false
    var sample = JSON.print([state.board,state.storage,state.bindings,state.special_bindings],"",true)
    if record.get("sample") != sample:
        record.sample = sample
        record.earliest = now+40
        return false
    return now >= record.earliest


func verified(host,state):
    var assets = host.layout_assets
    return (not state.empty() and host.layout_round == state.round and state.layer == 0
        and pending == null and settled(host.crafting) and assets.get("stamp") == stamp(state)
        and host.arranger.verified(host.policy,assets.before,assets.plan,state))


func _valid_expected(host,action,bindings):
    var state = host.current
    if typeof(bindings) != TYPE_ARRAY or bindings.size() > 96:
        return false
    var roots = {}
    var used = {}
    var nodes = {}
    for root in state.board:
        var owner = host._node(root)
        if not is_instance_valid(owner):
            return false
        for row in [root]+root.mounts:
            roots[row.uid] = row
            nodes[row.uid] = owner.sockets[row.slot].getGem() if row.has("slot") else owner
            if (action.locked if row.uid == action.uid else row.locked):
                used[row.uid] = true
    var previous = ""
    for binding in bindings:
        if typeof(binding) != TYPE_DICTIONARY or binding.size() != 5 or typeof(binding.get("base")) != TYPE_STRING:
            return false
        var uid = binding.base
        if not roots.has(uid) or used.has(uid) or uid <= previous:
            return false
        previous = uid
        used[uid] = true
        var root = roots[uid]
        if not host.policy._int_in(binding.get("recipe"),root.recipe_products.size()):
            return false
        var index = int(binding.recipe)
        if not host.policy._int_in(binding.get("product"),519) or binding.product != root.recipe_products[index]:
            return false
        var item = nodes[uid]
        if not is_instance_valid(item) or str(item.get_instance_id()) != uid:
            return false
        var recipe = item.descriptor.recipes[index]
        var inputs = binding.get("inputs")
        if typeof(inputs) != TYPE_ARRAY or inputs.empty() or inputs.size() > recipe.getNumIngredients():
            return false
        if typeof(binding.get("ready")) != TYPE_BOOL or binding.ready != (inputs.size() == recipe.getNumIngredients()):
            return false
        for other in inputs:
            if typeof(other) != TYPE_STRING or not roots.has(other) or used.has(other) or not other in root.neighbors:
                return false
            used[other] = true
    return true


func approve(host,action,decision):
    expected = null
    if not verified(host,host.current) or not host.mounts.complete(host.current) or host.mounts.pending!=null:
        return false
    var bindings = decision.get("expected_bindings")
    var extra = decision.get("expected_special_bindings",[])
    if typeof(extra)!=TYPE_ARRAY or JSON.print(extra,"",true)!=JSON.print(host.current.special_bindings,"",true):
        return false
    for row in host.current.board:
        if row.gid in SPECIAL and not decision.has("expected_special_bindings"):
            return false
    if decision.phase == "combat":
        return (action.type == "combat" and typeof(bindings) == TYPE_ARRAY
            and JSON.print(bindings,"",true) == JSON.print(host.current.bindings,"",true))
    if (decision.get("recipe_unresolved",false) or action.type != "lock" or not action.size() in [5,6] or host.current.round >= 18
        or not _valid_expected(host,action,bindings)):
        return false
    var fixed = _protected(host.current)
    if fixed == null or fixed.has(action.uid) or _retained(bindings,fixed)!=_retained(host.current.bindings,fixed):
        return false
    # 原始竞争者必须确实占用材料。禁止凭空给无绑定的实物加锁。
    if action.locked:
        var found = false
        for binding in host.current.bindings:
            if action.uid == binding.base or action.uid in binding.inputs:
                found = true
        if not found:
            return false
    expected = JSON.print(bindings,"",true)
    return true


func apply(host,action):
    var game = host.game
    var owner = host._node(action)
    if not is_instance_valid(owner) or not owner.placed:
        return false
    var item = owner
    if action.has("socket"):
        if not host.policy._int_in(action.socket,owner.sockets.size()):
            return false
        var slot = owner.sockets[int(action.socket)]
        item = slot.getGem()
        if not is_instance_valid(item) or item.socket!=slot or item.getItem()!=owner or not slot.isAvailable():
            return false
    if (expected == null or not is_instance_valid(item) or str(item.get_instance_id()) != action.uid
        or item.isLocked() == action.locked or not verified(host,host.current)):
        return false
    # 只在整盘承托验证通过后切层，确保切回普通层不会收走悬空件。
    if not host.steps.change_layer(host,host.steps.layer(item)):
        return false
    var actual = host._snapshot()
    if (actual.empty() or stamp(actual) != host.layout_assets.stamp or not host.auto_play
        or not host.arranger.verified(host.policy,host.layout_assets.before,host.layout_assets.plan,actual)
        or not host.steps.focus_item(item)):
        return false
    if not host.steps.toggle_lock(game,item,action.locked):
        return false
    if not host.auto_play or not host.steps.change_layer(host,0):
        return false
    var updated = host.layout_assets.before.duplicate(true)
    var count = 0
    for root in updated.board+updated.storage:
        for row in [root]+root.mounts:
            if row.uid == action.uid and row.locked != action.locked:
                row.locked = action.locked
                count += 1
    if count != 1:
        return false
    var now = OS.get_ticks_msec()
    pending = {"expected":expected,"before":updated,"deadline":now+4000,"earliest":now+40,
        "topology":topology(actual)}
    expected = null
    host.run.hint_tooltip = "正在核对合成配方…"
    return true


func tick(host,now):
    if not host.auto_play or now >= pending.deadline:
        host._fail("合成状态未稳定，已停止自动。")
        return
    if now < pending.earliest:
        return
    var after = host._snapshot()
    if not stable(host,pending,after,now):
        return
    var proof = host.layout_assets
    if (after.layer != 0 or topology(after) != pending.topology or JSON.print(after.bindings,"",true) != pending.expected
        or not host.arranger.verified(host.policy,pending.before,proof.plan,after)):
        host._fail("合成锁或配方材料与预期不符，已停止自动。")
        return
    proof.locking = true
    proof.before = pending.before
    proof.stamp = stamp(after)
    pending = null
    host.settle = now
