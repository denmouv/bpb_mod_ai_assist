extends Reference
# Passive observations only. No native handler invocation or assumption that
# an animation, click or item callback proves completion of a transaction.
const LIMIT = 256
var events = []
var owner_ref
var game_ref
var shop_ref
var edges = []
var offers = {}
var locks = {}
var dirty = true
var next_scan = 0


func _alive(obj):
    return typeof(obj)==TYPE_OBJECT and is_instance_valid(obj)


func _manual(boundary=false):
    if owner_ref==null:
        return false
    var host=owner_ref.get_ref()
    if not _alive(host) or host.auto_play or not _alive(host.game) or not _alive(host.shop):
        return false
    if host.game!=game_ref.get_ref() or host.shop!=shop_ref.get_ref():
        return false
    return boundary or host.game.state==host.game.State.Shop


func _connect(list,obj,key,method,args=[]):
    if not _alive(obj) or not obj.has_signal(key) or obj.is_connected(key,self,method):
        return false
    if obj.connect(key,self,method,args)!=OK:
        return false
    list.append([weakref(obj),key,method])
    return true


func _disconnect(list):
    for entry in list:
        var obj=entry[0].get_ref()
        if _alive(obj) and obj.is_connected(entry[1],self,entry[2]):
            obj.disconnect(entry[1],self,entry[2])
    list.clear()


func _remove_all(pool):
    for entry in pool.values():
        _disconnect(entry.edges)
    pool.clear()


func detach():
    _disconnect(edges)
    _remove_all(offers)
    _remove_all(locks)
    owner_ref=null
    game_ref=null
    shop_ref=null
    dirty=true
    next_scan=0
    events=[]


func watch(host):
    if not _alive(host) or not _alive(host.game) or not _alive(host.shop):
        if owner_ref!=null:
            detach()
        return
    if owner_ref==null or host!=owner_ref.get_ref() or host.game!=game_ref.get_ref() or host.shop!=shop_ref.get_ref():
        var replaced=owner_ref!=null
        detach()
        owner_ref=weakref(host)
        game_ref=weakref(host.game)
        shop_ref=weakref(host.shop)
        if replaced:
            _barrier("rebind")
        for hook in [["item_picked_up","_pick"],["item_dropped","_drop"],["item_bought","_buy"],
                ["special_item_bought","_special"],["item_sold","_sell"],["item_crafted","_crafted"],
                ["crafting_finished","_craft_done"],["edit_mode_changed","_edit"],
                ["inventory_changed","_changed"]]:
            _connect(edges,host.game,hook[0],hook[1])
        for key in ["shop_opened","shop_closed","fresh_run_started","runstate_loaded",
                "runstate_suspended","run_over","continue_loaded","return_to_title"]:
            _connect(edges,host.game,key,"_barrier",[key])
        _connect(edges,host.shop,"shop_refreshed","_refresh")
    if host.game.state!=host.game.State.Shop:
        _remove_all(offers)
        _remove_all(locks)
        dirty=true
        return
    _buttons(host.shop)
    if host.auto_play:
        dirty=true
        return
    var now=OS.get_ticks_msec()
    if dirty or now>=next_scan:
        dirty=false
        next_scan=now+250
        _lock_players(host.game)


func _bound(row,item,player):
    if row==null or row.obj.get_ref()!=item or row.player.get_ref()!=player:
        return false
    var link=row.edges[0]
    return player.is_connected(link[1],self,link[2])


func _prune(pool,seen):
    for key in pool.keys():
        if not seen.has(key):
            _disconnect(pool[key].edges)
            pool.erase(key)


func _bind(pool,key,item,player,signal_name,method,args):
    if not _alive(player):
        return false
    if _bound(pool.get(key),item,player):
        return true
    if pool.has(key):
        _disconnect(pool[key].edges)
        pool.erase(key)
    var row={"obj":weakref(item),"player":weakref(player),"edges":[]}
    if not _connect(row.edges,player,signal_name,method,args):
        return false
    pool[key]=row
    return true


func _buttons(shop):
    var seen={}
    for i in range(shop.slots.size()):
        var offer=shop.slots[i]
        if not _alive(offer):
            continue
        # Vanilla hotkeys bypass reserveButton.pressed. Both paths update
        # reserved before playing the tag animation. Observe one source only.
        var tag=offer.get("reserveAnimation")
        if _alive(tag):
            if _bind(offers,i,offer,tag,"animation_started","_reserve",[weakref(offer),i]):
                seen[i]=true
        elif _bind(offers,i,offer,offer.get("reserveButton"),"pressed","_pressed",[weakref(offer),i]):
            seen[i]=true
    _prune(offers,seen)


func _lock_players(game):
    var seen={}
    var inventory=game.PLAYER.INVENTORY if _alive(game.PLAYER) else null
    for group in [inventory,game.STORAGEBOX]:
        if not _alive(group) or not group.has_method("getItemsAndGems"):
            continue
        for item in group.getItemsAndGems():
            if not _alive(item):
                continue
            var id=item.get_instance_id()
            if _bind(locks,id,item,item.get("lockAnimation"),"animation_started","_lock",[weakref(item)]):
                seen[id]=true
    _prune(locks,seen)


func take():
    var result=events
    events=[]
    return result


func _record(kind,item=null,data={},slot=-1):
    var row={"kind":kind,"uid":"","gid":-1,"slot":slot}
    if _alive(item):
        row.uid=str(item.get_instance_id())
        if item.has_method("getIndex") and (not "descriptor" in item or _alive(item.descriptor)):
            row.gid=item.getIndex()
    for key in data:
        row[key]=data[key]
    if events.size()>=LIMIT:
        events.pop_front()
        events[0]={"kind":"gap","reason":"overflow","uid":"","gid":-1,"slot":-1}
    events.append(row)


func _slot_of(item):
    if not _alive(item):
        return -1
    var all=shop_ref.get_ref().slots
    for i in range(all.size()):
        if _alive(all[i]) and all[i].get("item")==item:
            return i
    return -1


func _socket(item):
    if not _alive(item) or not item.has_method("isGem") or not item.isGem():
        return {}
    var slot=item.get("socket")
    if not _alive(slot) or not slot.has_method("getItem"):
        return {}
    var parent=slot.getItem()
    if not _alive(parent) or typeof(parent.get("sockets"))!=TYPE_ARRAY:
        return {}
    return {"socket_owner":str(parent.get_instance_id()),"socket_index":parent.sockets.find(slot)}


func _changed():
    dirty=true


func _barrier(reason):
    dirty=true
    if _manual(true):
        _record("barrier",null,{"reason":reason})


func _pick():
    if _manual():
        var item=game_ref.get_ref().draggedItem
        _record("pick",item,_socket(item),_slot_of(item))


func _drop(item,result):
    dirty=true
    if _manual():
        var info=_socket(item)
        info.result=result
        _record("drop",item,info,_slot_of(item))


func _buy(item,discount):
    dirty=true
    if _manual():
        _record("buy",item,{"discount":bool(discount)},_slot_of(item))


func _special(item):
    if _manual():
        _record("special_buy",item,{},_slot_of(item))


func _sell(item):
    dirty=true
    if _manual():
        _record("sell",item)


func _refresh():
    if _manual():
        _record("refresh",null,{"rerolls":shop_ref.get_ref().rerollsThisRound,"gold":game_ref.get_ref().getGold()})


func _reserve(animation,ref,slot):
    if animation in ["Reserve","Unreserve"]:
        _pressed(ref,slot)


func _pressed(ref,slot):
    if not _manual():
        return
    var offer=ref.get_ref()
    var shop=shop_ref.get_ref()
    if not _alive(offer) or slot>=shop.slots.size() or shop.slots[slot]!=offer or not _alive(offer.item):
        _record("gap",null,{"reason":"offer"})
        return
    _record("reserve",offer.item,{"reserved":offer.reserved},slot)


func _lock(animation,ref):
    if not _manual() or not animation in ["Lock","Unlock"]:
        return
    var item=ref.get_ref()
    if not _alive(item) or not item.has_method("isLocked"):
        return
    var game=game_ref.get_ref()
    # Pool reuse must not turn unrelated animations into player actions.
    for group in [game.PLAYER.INVENTORY,game.STORAGEBOX]:
        if _alive(group) and group.has_method("getItemsAndGems") and item in group.getItemsAndGems():
            _record("lock",item,{"locked":item.isLocked()})
            return


func _crafted(descriptor):
    dirty=true
    if _manual():
        _record("craft",descriptor)


func _craft_done():
    dirty=true
    if _manual():
        _record("craft_finished")


func _edit():
    if _manual():
        _record("edit",null,{"layer":game_ref.get_ref().inventoryEditMode})
