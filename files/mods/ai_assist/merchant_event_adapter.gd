extends Reference
# Passive hooks only, literal vanilla 1.1.10 source signatures confirmed.
# This object owns only temporary signal connections; all event state, scope,
# ordering, raw state and committed evidence belong to MerchantCheckpoint.
const LIVE_AUTHORITY_QUALIFIED=false
var connections=[]
var receiver
var host_ref
var game_ref
var shop_ref
var offer_refs=[]

func bind_actual(host,ledger,book):
    if not LIVE_AUTHORITY_QUALIFIED:
        return false
    return _bind(host,ledger,book)

func bind_fixture(host,ledger,book):
    # Isolated source fixtures only; deliberately not a live authority grant.
    return _bind(host,ledger,book)

func link(obj,signal_name,method,params=[]):
    if not is_instance_valid(obj) or not obj.has_signal(signal_name) or obj.is_connected(signal_name,self,method):
        return false
    if obj.connect(signal_name,self,method,params)!=OK:
        return false
    connections.append([weakref(obj),signal_name,method])
    return true

func _bind(host,ledger,book):
    if not connections.empty() or not host.game.has_method("getNumStartedRuns"):
        return false
    receiver=weakref(ledger)
    host_ref=weakref(host)
    var game=host.game
    game_ref=weakref(game)
    shop_ref=weakref(host.shop)
    for row in [["item_picked_up","picked"],["item_dropped","dropped"],
        ["item_bought","bought"],["special_item_bought","special"],
        ["item_sold","sold"],["item_crafted","crafted"],["inventory_changed","inventory"],
        ["crafting_finished","craft_finished"],["shop_opened","opened"],["shop_closed","closed"],
        ["fresh_run_started","barrier"],["runstate_loaded","barrier"],["run_over","barrier"]]:
        if not link(game,row[0],row[1]):
            detach()
            return false
    if not link(host.shop,"shop_refreshed","refreshed") or not link(book,"item_instantiated_deferred","birth"):
        detach()
        return false
    # Original ShopOffer.gd:33,65–67 proves the real handler connection.
    # Signal callback order is NOT assumed, even when connected later.
    for i in range(host.shop.slots.size()):
        var offer=host.shop.slots[i]
        if not is_instance_valid(offer) or not is_instance_valid(offer.reserveButton):
            detach()
            return false
        if not offer.reserveButton.is_connected("pressed",offer,"onReserveButtonPressed") or not link(offer.reserveButton,"pressed","reserved",[weakref(offer),i]):
            detach()
            return false
        offer_refs.append(weakref(offer))
    return true

func intact():
    if host_ref==null or host_ref.get_ref()==null or connections.empty():
        return false
    var host=host_ref.get_ref()
    if game_ref.get_ref()!=host.game or shop_ref.get_ref()!=host.shop or host.shop.slots.size()!=offer_refs.size():
        return false
    for c in connections:
        var emitter=c[0].get_ref()
        if not is_instance_valid(emitter) or not emitter.is_connected(c[1],self,c[2]):
            return false
    for i in range(offer_refs.size()):
        var offer=offer_refs[i].get_ref()
        if not is_instance_valid(offer) or offer!=host.shop.slots[i] or not is_instance_valid(offer.reserveButton) or not offer.reserveButton.is_connected("pressed",offer,"onReserveButtonPressed"):
            return false
    return true

func detach():
    for c in connections:
        var obj=c[0].get_ref()
        if is_instance_valid(obj) and obj.is_connected(c[1],self,c[2]):
            obj.disconnect(c[1],self,c[2])
    connections.clear()
    receiver=null
    host_ref=null
    game_ref=null
    shop_ref=null
    offer_refs.clear()

func atom(kind,data={}):
    if receiver!=null and receiver.get_ref()!=null and host_ref!=null and host_ref.get_ref()!=null:
        receiver.get_ref().source_event(host_ref.get_ref(),kind,data)

func identity(item):
    return {"uid":str(item.get_instance_id()),"gid":item.getIndex()} if is_instance_valid(item) and item.has_method("getIndex") else {}

func picked():
    atom("pick",identity(host_ref.get_ref().game.draggedItem))

func dropped(item,result):
    var row=identity(item)
    row.result=result
    atom("drop",row)

func bought(item,discount):
    var row=identity(item)
    row.discount=discount
    atom("buy",row)

func special(item):
    atom("special_buy",identity(item))

func sold(item):
    atom("sell",identity(item))

func crafted(descriptor):
    atom("craft",{"gid":descriptor.getIndex()} if is_instance_valid(descriptor) and descriptor.has_method("getIndex") else {})

func inventory():
    atom("inventory")

func craft_finished():
    atom("craft_finished")

func refreshed():
    var host=host_ref.get_ref()
    atom("refresh",{"rerolls":host.shop.rerollsThisRound,"gold":host.game.getGold()})

func birth(item):
    # Deferred event is NOT a synchronous ownership lifetime proof.
    atom("birth_deferred",identity(item))

func reserved(weak_offer,slot):
    var offer=weak_offer.get_ref()
    var row=identity(offer.item) if is_instance_valid(offer) else {}
    if row.empty():
        atom("unknown")
        return
    row.slot=slot
    row.sampled_reserved=offer.reserved # not a post-handler proof
    atom("reserve_button_notice",row)

func opened():
    if receiver!=null and receiver.get_ref()!=null:
        receiver.get_ref().open_event_epoch(host_ref.get_ref())

func closed():
    atom("program_shop_closed")

func barrier():
    if receiver!=null and receiver.get_ref()!=null:
        receiver.get_ref().invalidate_event_epoch()

# Only literal, demonstrated single-transaction role sequences are known.
# Unknown nested actions MUST NOT degrade to another successful policy family.
func callback_roles(kind,atoms,item):
    var roles=[]
    for a in atoms:
        roles.append(a.kind)
        if a.kind in ["pick","drop","buy","sell","special_buy"] and (a.data.get("uid")!=item.get("uid") or a.data.get("gid")!=item.get("gid")):
            return false
    if kind in ["roll","display_refresh"]:
        return roles==["refresh"]
    if kind=="buy":
        if item.get("special",false):
            return roles in [["drop","buy","special_buy"],["pick","drop","buy","special_buy"],["drop","buy","special_buy","refresh"],["pick","drop","buy","special_buy","refresh"]]
        return roles in [["drop","buy"],["pick","drop","buy"]]
    if kind=="sell":
        return roles in [["sell","drop"],["pick","sell","drop"]]
    if kind in ["exchange","owned_move"]:
        return roles in [["drop"],["pick","drop"]]
    # Complex programmatic macro authority is still unqualified.
    return false
