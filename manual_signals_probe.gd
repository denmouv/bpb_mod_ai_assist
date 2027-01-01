extends Reference

class Notice:
    signal animation_started(animation)
    signal pressed

class Replica:
    var lockAnimation=Notice.new()
    var locked=false
    var socket=null
    var sockets=[]
    func getIndex():
        return 57
    func isLocked():
        return locked
    func isGem():
        return socket!=null

class Socket:
    var owner
    func getItem():
        return owner.get_ref()

class Offer:
    var item=Replica.new()
    var reserved=false
    var reserveAnimation=Notice.new()
    var reserveButton=Notice.new()
    func flip():
        reserved=not reserved
        reserveAnimation.emit_signal("animation_started","Reserve" if reserved else "Unreserve")

class Merchant:
    signal shop_refreshed
    var slots=[Offer.new()]
    var rerollsThisRound=1

class Group:
    var items=[]
    func getItemsAndGems():
        return items.duplicate()

class Character:
    var INVENTORY=Group.new()

class Game:
    enum State { Title, Shop }
    var state=State.Shop
    var PLAYER=Character.new()
    var STORAGEBOX=Group.new()
    var draggedItem=null
    var inventoryEditMode=1
    signal item_picked_up
    signal item_dropped(item,result)
    signal item_bought(item,discount)
    signal special_item_bought(item)
    signal item_sold(item)
    signal item_crafted(item)
    signal crafting_finished
    signal edit_mode_changed
    signal inventory_changed
    signal runstate_loaded
    signal shop_closed
    func getGold():
        return 4

class Host:
    var game=Game.new()
    var shop=Merchant.new()
    var auto_play=false


func run(test):
    var observer=load("res://mods/ai_assist/manual_signals.gd").new()
    var host=Host.new()
    var game=host.game
    var shop=host.shop
    var offer=shop.slots[0]
    var item=offer.item
    var id=str(item.get_instance_id())
    var gem=Replica.new()
    var slot=Socket.new()
    slot.owner=weakref(item)
    item.sockets=[slot]
    gem.socket=slot
    game.STORAGEBOX.items=[item,gem]
    observer.watch(host)
    observer.watch(host)
    offer.flip()
    offer.flip()
    var rows=observer.take()
    test._check(rows.size()==2 and rows[0].kind=="reserve" and rows[0].slot==0 and rows[0].reserved and not rows[1].reserved,"observe both same-frame reserve clicks")
    test._check(observer.take().empty(),"drain once")
    game.draggedItem=item
    game.emit_signal("item_picked_up")
    game.emit_signal("item_dropped",item,4)
    game.emit_signal("item_bought",item,true)
    game.emit_signal("special_item_bought",item)
    shop.emit_signal("shop_refreshed")
    rows=observer.take()
    test._check(rows.size()==5 and rows[0].kind=="pick" and rows[0].uid==id and rows[1].result==4 and rows[2].discount and rows[2].slot==0 and rows[3].kind=="special_buy","read-only purchase callback order")
    test._check(rows[4].kind=="refresh" and rows[4].rerolls==1 and rows[4].gold==4,"read refresh counters")
    game.emit_signal("item_sold",item)
    game.emit_signal("item_dropped",item,5)
    game.emit_signal("item_dropped",gem,6)
    game.draggedItem=gem
    game.emit_signal("item_picked_up")
    rows=observer.take()
    test._check(rows.size()==4 and rows[0].kind=="sell" and rows[1].result==5 and rows[2].socket_owner==id and rows[3].socket_index==0,"distinguish sell and gem targets")
    game.emit_signal("edit_mode_changed")
    gem.locked=true
    gem.lockAnimation.emit_signal("animation_started","Lock")
    game.emit_signal("item_crafted",item)
    game.emit_signal("crafting_finished")
    rows=observer.take()
    test._check(rows.size()==4 and rows[0].layer==1 and rows[1].kind=="lock" and rows[1].locked and rows[2].gid==57 and rows[3].kind=="craft_finished","edit and lock notifications")
    game.STORAGEBOX.items.clear()
    gem.lockAnimation.emit_signal("animation_started","Unlock")
    game.emit_signal("inventory_changed")
    observer.watch(host)
    test._check(observer.take().empty() and gem.lockAnimation.get_signal_connection_list("animation_started").empty(),"released item no longer observed")
    host.auto_play=true
    offer.flip()
    game.emit_signal("item_dropped",item,4)
    shop.emit_signal("shop_refreshed")
    test._check(observer.take().empty(),"never count automatic callbacks as manual")
    host.auto_play=false
    var replacement=Offer.new()
    shop.slots[0]=replacement
    observer.watch(host)
    offer.flip()
    replacement.flip()
    game.emit_signal("runstate_loaded")
    rows=observer.take()
    test._check(rows.size()==2 and rows[0].uid==str(replacement.item.get_instance_id()) and rows[1].kind=="barrier","rebind slot without stale clicks and latch load")
    for _i in range(268):
        replacement.flip()
    rows=observer.take()
    test._check(rows.size()==256 and rows[0].kind=="gap" and rows.back().reserved==replacement.reserved,"bounded overflow explicitly gaps")
    for row in rows:
        for value in row.values():
            if typeof(value)==TYPE_OBJECT:
                test._check(false,"manual ledger cannot retain objects")
    game.emit_signal("shop_closed")
    game.state=Game.State.Title
    observer.watch(host)
    replacement.flip()
    rows=observer.take()
    test._check(rows.size()==1 and rows[0].reason=="shop_closed" and replacement.reserveAnimation.get_signal_connection_list("animation_started").empty(),"release slot hooks on exit")
    game.state=Game.State.Shop
    host.shop=Merchant.new()
    observer.watch(host)
    shop.emit_signal("shop_refreshed")
    host.shop.emit_signal("shop_refreshed")
    rows=observer.take()
    test._check(rows.size()==2 and rows[0].reason=="rebind" and rows[1].kind=="refresh","rebind only current merchant")
    var animation=AnimationPlayer.new()
    var actual=host.shop.slots[0]
    actual.reserveAnimation=animation
    animation.add_animation("Reserve",Animation.new())
    animation.add_animation("Unreserve",Animation.new())
    observer.watch(host)
    actual.reserved=true
    animation.play("Reserve")
    actual.reserved=false
    animation.play("Unreserve")
    rows=observer.take()
    test._check(rows.size()==2 and rows[0].reserved and not rows[1].reserved,"observe native animation starts")
    observer.detach()
    animation.free()
    observer.detach()
    game.emit_signal("item_sold",item)
    test._check(observer.take().empty() and game.get_signal_connection_list("item_sold").empty(),"detach idempotent")
