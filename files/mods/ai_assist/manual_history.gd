extends Reference
# Signals record intent and order, the next stable snapshot confirms outcomes.
# No raw board, input coordinates or player identifiers leave this shop.
var signals = preload("res://mods/ai_assist/manual_signals.gd").new()
var scope = []
var batch = []
var recent = []
var serial = 0
var manual_count = 0
var acts = {}
var lost = false

func reset():
    scope=[]
    batch.clear()
    recent.clear()
    serial = 0
    manual_count = 0
    acts.clear()
    lost = false


func trace(source,kind,data,verified):
    serial += 1
    recent.append({"sequence":serial,"source":source,"kind":kind,
        "action":data.duplicate(true),"verified":verified})
    if recent.size()>256:
        recent.pop_front()
    if source=="manual" and verified:
        manual_count += 1
        acts[kind] = acts.get(kind,0)+1


func report():
    return {"manual_count":manual_count,"by_type":acts.duplicate(),
        "incomplete":lost,"actions":recent.duplicate(true),"pending":batch.duplicate(true)}


func by_id(rows,uid):
    for row in rows:
        if row.uid==uid:return row
    return null


func roots(s):
    return s.board+s.storage


func signature(s):
    var out={}
    for row in roots(s):
        out[row.uid]=[row.gid,row.locked,row.get("x"),row.get("y"),row.get("rot"),row.gems_uids]
    return out


func locks(s):
    var values={}
    for row in roots(s):
        values[row.uid]=row.locked
        for gem in row.get("mounts",[]):values[gem.uid]=gem.locked
    return values


func sockets(s):
    var values={}
    for row in roots(s):
        for slot in range(row.gems_uids.size()):
            var uid=row.gems_uids[slot]
            if uid!=null:values[uid]=[row.uid,slot]
    return values


func classify(host,cp,before,after):
    var simple=cp.manual_observation(host,before,after)
    if simple.type!="unknown":return simple
    if before.rerolls!=after.rerolls:return simple
    var old=roots(before)
    var now=roots(after)
    var delta=after.gold-before.gold
    var removed=[]
    var added=[]
    for r in old:
        if by_id(now,r.uid)==null:removed.append(r)
    for r in now:
        if by_id(old,r.uid)==null:added.append(r)
    var same_offers=before.shop.size()==after.shop.size()
    for offer in before.shop:
        var next=by_id(after.shop,offer.uid)
        if next==null or next.gid!=offer.gid or next.slot!=offer.slot:
            same_offers=false
            var bought=by_id(added,offer.uid)
            if bought!=null and bought.gid==offer.gid and delta==-offer.price and added.size()==1 and removed.empty():
                return {"type":"buy","uid":offer.uid,"gid":offer.gid,"slot":offer.slot,"price":offer.price}
        elif next.reserved!=offer.reserved:
            same_offers=false
    if not same_offers:return simple
    if removed.size()==1:
        var r=removed[0]
        if before.trade_active and not after.trade_active and r.gid==before.want and added.size()==1 and added[0].gid==before.give and delta==0:
            return {"type":"trade","uid":r.uid,"gid":r.gid,"received":added[0].gid}
        if added.empty() and delta>0 and delta==r.get("sell_price") and r.can_sell:
            return {"type":"sell","uid":r.uid,"gid":r.gid,"gold":delta}
    if delta!=0:return simple
    var prev=sockets(before)
    var curr=sockets(after)
    for uid in curr:
        if not prev.has(uid) and by_id(old,uid)!=null and added.empty() and removed.size()==1:
            return {"type":"socket","uid":uid,"host_uid":curr[uid][0],"socket":curr[uid][1]}
    for uid in prev:
        if not curr.has(uid) and by_id(now,uid)!=null and removed.empty() and added.size()==1:
            return {"type":"unsocket","uid":uid,"host_uid":prev[uid][0],"socket":prev[uid][1]}
    if not added.empty() or not removed.empty():return simple
    var changed=[]
    var old_locks=locks(before)
    var new_locks=locks(after)
    for uid in old_locks:
        if new_locks.has(uid) and new_locks[uid]!=old_locks[uid]:
            changed.append({"type":"lock","uid":uid,"locked":new_locks[uid]})
    if changed.size()==1:return changed[0]
    var a=signature(before)
    var b=signature(after)
    for uid in a:
        if a[uid]!=b[uid]:
            var row=by_id(now,uid)
            var kind="store" if by_id(after.storage,uid)!=null else ("place" if by_id(before.storage,uid)!=null else "move")
            changed.append({"type":kind,"uid":uid,"gid":row.gid})
    if changed.size()==1:return changed[0]
    if changed.empty() and before.layer!=after.layer:return {"type":"edit","layer":after.layer}
    return simple

func coherent(action,before,after):
    if batch.empty():return false
    var names=[]
    var uid=action.get("uid","")
    var drop=null
    for msg in batch:
        if uid!="" and (msg.uid!=uid or msg.gid!=action.get("gid",msg.gid)):return false
        if msg.kind=="drop":drop=msg
        names.append(msg.kind)
    var last=batch.back()
    match action.type:
        "reroll":
            return (names==["refresh"] and last.gold==after.gold and last.rerolls==after.rerolls
                and last.rerolls==before.rerolls+1 and last.gold==before.gold-before.reroll_cost)
        "freeze":
            return names==["reserve"] and last.slot==action.slot and last.reserved==action.reserved
        "lock":
            return names==["lock"] and last.locked==action.locked
        "edit":
            return names==["edit"] and last.layer==after.layer
        "buy":
            if drop==null or last.kind!="buy":return false
            if names.front()=="pick":names.pop_front()
            if names==["drop","reserve","buy"]:
                var old=by_id(before.shop,uid)
                var notice=batch[batch.size()-2]
                if not old.reserved or notice.reserved or notice.slot!=old.slot:return false
            elif names!=["drop","buy"]:return false
            return drop.result==4 if by_id(after.storage,uid)!=null else drop.result in [0,1]
        "sell":
            return names in [["sell","drop"],["pick","sell","drop"]] and last.result==5
        "trade","place","store","move","socket","unsocket":
            if not names in [["drop"],["pick","drop"]]:return false
            var results={"trade":[5],"place":[0,1],"store":[4],"move":[0,1],
                "socket":[6,7],"unsocket":[0,1,4]}
            return last.result in results[action.type]
    return false


func consume(host,service,now):
    var cp=service.checkpoint
    var before=cp.state
    var changed=not before.empty() and cp.physical_sha!=host.cycle.progress_key(now)
    var action=classify(host,cp,before,now) if changed and cp.pending.empty() else {"type":"unknown"}
    var verified=coherent(action,before,now)
    var prior=cp.revision
    var can_link=verified and not cp.gap and prior==service.paused_revision
    if not cp.save(host,now,"manual"):
        cp.mark_gap()
        return
    if not batch.empty() and cp.revision==prior:
        # Multiple clicks may leave the final inventory unchanged.
        cp.record("manual_unresolved",{"type":"unknown"},cp.raw_sha,cp.raw_sha)
        cp.unknown_prefix=true
    if cp.revision!=prior:
        var entry=cp.events.back()
        entry.notices=batch.duplicate(true)
        if verified:
            entry.action=action
            entry.source="manual_observed"
            trace("manual",action.type,action,true)
        elif not batch.empty() or changed:
            lost=true
            trace("manual",action.type,action,false)
        if can_link:
            service.match_manual(host,before,now,action)
    batch.clear()


func observe(host,service,flush=false):
    var cp=service.checkpoint
    var shop=host.game.state==host.game.State.Shop
    var key=service.epoch(host) if shop else []
    if key!=scope:
        reset()
        scope=key
        cp.clear()
        service.forget()
        service.merchant_epoch.clear()
    if not shop:
        signals.detach()
        return
    signals.watch(host)
    var notices=signals.take()
    for msg in notices:
        if msg.kind=="barrier":
            reset()
            scope=key.duplicate()
            cp.clear()
            service.forget()
            service.merchant_epoch.clear()
            continue
        trace("signal",msg.kind,msg,false)
        if msg.kind=="gap" or batch.size()>=256:
            batch.clear()
            cp.mark_gap()
            lost=true
        batch.append(msg)
    if host.auto_play:return
    var now=OS.get_ticks_msec()
    if not flush and notices.empty() and now<cp.next_capture:return
    cp.next_capture=now+100
    var state=host._snapshot() if host._available() else {}
    if not state.empty() and not host.capture_pending:
        consume(host,service,state)
    elif flush or (service.known_shop(host) and batch.empty()):
        cp.mark_gap()
        if flush and not batch.empty():
            trace("manual","unknown",{"notices":batch.size()},false)
            lost=true
            batch.clear()
    if service.paused_at!="" and cp.revision!=service.paused_revision:
        service.forget()
