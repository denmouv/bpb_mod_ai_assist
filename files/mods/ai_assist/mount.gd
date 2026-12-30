extends Reference
# 每次只验证服务选中的一颗仓库宝石，不补选其他宿主或孔位。
var pending = null


func complete(state):
    for gem in state.storage:
        if gem.gem and gem.can_socket:
            for owner in state.board:
                if owner.can_socket and null in owner.gems_ids:
                    return false
            break
    return true


func approve(host,a):
    var state = host.current
    if (a.type!="socket" or a.size()!=7 or a.probability!=1 or pending!=null
        or host.layout_assets.get("locking",false) or not host.recipes.verified(host,state)):
        return false
    var gem = host._node(a)
    var owner = host._node({"index":a.host})
    if (not is_instance_valid(gem) or not is_instance_valid(owner)
        or not gem.isGem() or gem.placed or gem.socket!=null or gem.fusing
        or not gem in host.game.STORAGEBOX.getItems() or not owner.placed or owner.fusing
        or not owner in host.game.PLAYER.INVENTORY.getItems()
        or str(gem.get_instance_id())!=a.uid or str(owner.get_instance_id())!=a.host_uid
        or not host.policy._int_in(a.socket,owner.sockets.size())):
        return false
    var slot = owner.sockets[int(a.socket)]
    return (is_instance_valid(slot) and slot.getItem()==owner and slot.isAvailable()
        and slot.isEmpty() and slot.is_visible_in_tree() and owner.is_visible_in_tree())


func begin(host,a):
    if not approve(host,a):
        return false
    # 仅在观测副本上投影本次获准的唯一变化。其余实物、孔位、锁和摆放必须保持原样。
    var projected = host.current.duplicate(true)
    var plan = host.layout_assets.plan.duplicate(true)
    var owner = projected.board[int(a.host)]
    var gem = projected.storage[int(a.index)-projected.board.size()]
    if owner.uid!=a.host_uid or gem.uid!=a.uid or owner.gems_uids[int(a.socket)]!=null:
        return false
    var count = 0
    for i in range(plan.storage.size()):
        if plan.storage[i].uid == a.uid and plan.storage[i].gid == gem.gid:
            plan.storage.remove(i)
            count = 1
            break
    if count!=1:
        return false
    projected.storage.remove(int(a.index)-projected.board.size())
    var rank = 0
    for i in range(int(a.socket)):
        if owner.gems_uids[i]!=null:
            rank += 1
    owner.gems_uids[int(a.socket)] = a.uid
    owner.gems_ids[int(a.socket)] = gem.gid
    owner.gems.insert(rank,gem.name)
    owner.mounts.insert(rank,{"uid":a.uid,"gid":gem.gid,"slot":int(a.socket),"locked":gem.locked})
    pending = {"before":projected,"plan":plan,"uid":a.uid,"owner":owner.uid,"slot":int(a.socket)}
    return true


func _continuous(host,after):
    # 新邻接边只能来自该宝石。原版允许补满半成品，不应替换原有配方和材料。
    var reduced = after.duplicate(true)
    var found = 0
    for root in reduced.board:
        root.neighbors.erase(pending.uid)
        for i in range(root.mounts.size()-1,-1,-1):
            var gem = root.mounts[i]
            if gem.uid == pending.uid:
                if root.uid!=pending.owner or gem.slot!=pending.slot or not root.uid in gem.neighbors:
                    return false
                found += 1
                root.mounts.remove(i)
            else:
                gem.neighbors.erase(pending.uid)
    if found!=1 or host.recipes.topology(reduced)!=host.recipes.topology(host.current):
        return false
    for bond in host.current.bindings:
        var preserved = false
        for actual in after.bindings:
            if actual.base!=bond.base:
                continue
            if actual.product!=bond.product or actual.recipe!=bond.recipe or actual.inputs.size()<bond.inputs.size():
                return false
            if bond.ready and (not actual.ready or actual.inputs.size()!=bond.inputs.size()):
                return false
            for i in range(bond.inputs.size()):
                if actual.inputs[i]!=bond.inputs[i]:
                    return false
            preserved = true
        if not preserved:
            return false
    return true


func tick(host,now):
    if not pending.has("deadline"):
        pending.deadline = now+4000
        pending.earliest = now+100
        host.run.hint_tooltip = "正在核对宝石、孔位与配方…"
    if not host.auto_play or now>=pending.deadline:
        host._fail("镶嵌后状态未稳定，未开战。")
        return
    if now<pending.earliest:
        return
    var after = host._snapshot()
    if not host.recipes.stable(host,pending,after,now):
        return
    if (after.layer!=0 or not host.arranger.verified(host.policy,pending.before,pending.plan,after)
        or not _continuous(host,after)):
        host._fail("镶嵌后的宝石、孔位或配方不符，已停止自动。")
        return
    host.layout_assets.before = after.duplicate(true)
    host.layout_assets.plan = pending.plan
    host.layout_assets.stamp = host.recipes.stamp(after)
    pending = null
    host.settle = now
