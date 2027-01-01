extends Reference
# Execution-layer checkpoint, never a model STORE action. The existing launcher
# replay cache contains queries; this is the actual native readback sequence.
# No raw data is written to disk or sent outside the existing IPC.
const MAX_EVENTS=256
const MAX_WIRE=262144
var state={}
var raw_sha=""
var physical_sha=""
var events=[]
var serial=0
var revision=0
var pending={}
var unknown_prefix=false
var gap=false
var next_capture=0
func clear():
    state={}
    raw_sha=""
    physical_sha=""
    events.clear()
    serial=0
    revision=0
    pending={}
    unknown_prefix=false
    gap=false
    next_capture=0
func record(source,action,before,after,ticket=""):
    serial+=1
    revision+=1
    events.append({"sequence":serial,"source":source,"action":action,
        "before":before,"after":after,"ticket":ticket})
    if events.size()>MAX_EVENTS:
        events.pop_front()
        unknown_prefix=true
func completed(host,before,actions,ticket):
    if ticket=="" or typeof(actions)!=TYPE_ARRAY or actions.size()!=1:
        return
    var digest=JSON.print(before).sha256_text()
    if state.empty() or physical_sha!=host.cycle.progress_key(before) or not pending.empty():
        mark_gap()
    pending={"before":digest,"physical":host.cycle.progress_key(before),"action":actions[0].duplicate(true),"ticket":ticket}
func mark_gap():
    if not gap:
        revision+=1
    gap=true
    unknown_prefix=true
func interrupt_partial():
    # An unfinished native queue/hand is not a completed action.
    mark_gap()
    pending={}
    if event_mode:active_ai={} # incomplete native transaction, never committed
func manual_observation(host,before,after):
    # Adjacent stable readouts, not a claim that no intervening action occurred.
    if not before.choose_one:
        for a in before.shop:
            for b in after.shop:
                if a.uid!=b.uid or a.slot!=b.slot or a.reserved==b.reserved or not a.can_freeze:
                    continue
                var candidate=after.duplicate(true)
                for row in candidate.shop:
                    if row.uid==a.uid:
                        row.reserved=a.reserved
                if host.cycle.progress_key(candidate)==host.cycle.progress_key(before):
                    return {"type":"freeze","uid":a.uid,"slot":a.slot,"reserved":b.reserved}
    if before.can_reroll and before.reroll_cost>0 and after.rerolls==before.rerolls+1 and after.gold==before.gold-before.reroll_cost:
        var candidate=after.duplicate(true)
        for key in ["shop","gold","rerolls","reroll_cost"]:
            candidate[key]=before[key]
        if host.cycle.progress_key(candidate)==host.cycle.progress_key(before):
            return {"type":"reroll","cost":before.reroll_cost}
    return {"type":"unknown"}
func save(host,actual,source):
    if actual.empty() or host.capture_pending:
        return false
    var raw=JSON.print(actual)
    if raw.to_utf8().size()>MAX_WIRE:
        mark_gap()
        return false
    var digest=raw.sha256_text()
    var physical=host.cycle.progress_key(actual)
    if not state.empty():
        if not pending.empty():
            var event_source="unknown" if gap else ("ai_no_change" if physical==pending.physical else "ai_completed_readback")
            record(event_source,pending.action,pending.before,digest,pending.ticket)
            if event_source!="ai_completed_readback":
                unknown_prefix=true
            pending={}
        elif physical!=physical_sha:
            var action=manual_observation(host,state,actual) if source=="manual" and not gap else {"type":"unknown"}
            record("manual_observed" if action.type!="unknown" else "unknown",action,raw_sha,digest)
            # Snapshot evidence is not an authoritative event stream. Do not
            # restore a fabricated full model history after manual takeover.
            unknown_prefix=true
    state=actual.duplicate(true)
    raw_sha=digest
    physical_sha=physical
    if gap:
        unknown_prefix=true
        gap=false
    return true
func observe_paused(host,now):
    if now<next_capture:
        return
    next_capture=now+100
    if not host._available() or not save(host,host._snapshot(),"manual"):
        mark_gap()
func observe_launcher(host,launcher):
    if not launcher.merchant_epoch.empty() and (host.game.state!=host.game.State.Shop or launcher.merchant_epoch!=launcher.epoch(host)):
        launcher.forget()
        launcher.merchant_epoch.clear()
        clear()
    elif launcher.known_shop(host) and not host.auto_play:
        observe_paused(host,OS.get_ticks_msec())
        if launcher.paused_at!="" and revision!=launcher.paused_revision:
            launcher.forget()
func snapshot_status(host,recovering):
    var state=host._snapshot()
    if state.empty() or host.capture_pending:
        return "pending"
    if host._identity()!=host.objects or host.cycle.progress_key(state)!=host.cycle.progress_key(host.current):
        return "changed"
    var wire=JSON.print(state)
    if wire==host.signature:
        return "same"
    if not recovering:
        host.current=state
        host.signature=wire
    return "permissions"
func expired(host,now,waiting,preview_pending,deadline):
    if (waiting or preview_pending) and now>=deadline:
        host._fail("本机模型或盘面稳定等待超时，已停止自动。")
        return true
    return false
# Source-observed history is the successor to the same events/state ledger.
# Current release/V1.1 replay remains unchanged until actual binder authority.
const HistoryAdapter=preload("res://mods/ai_assist/merchant_event_adapter.gd")
const MAX_EVENT_BYTES=4194304
var adapter=HistoryAdapter.new()
var event_mode=false
var event_scope=[]
var continuity=0
var callback_serial=0
var staged=[]
var initial_state={}
var event_bytes=0
var reserve_seen={}
var active_ai={}
var ended=false
func attach_actual_events(host,book):
    event_mode=adapter.bind_actual(host,self,book)
    return event_mode
func attach_fixture_events(host,book):
    event_mode=adapter.bind_fixture(host,self,book)
    return event_mode
func event_identity(host):
    return [host.game.getNumStartedRuns(),host.game.curRound,host.game.curClass,host.game.curLoadout,host.game.curMode,host.game.PLAYER.get_instance_id(),continuity]
func invalidate_event_epoch():
    continuity+=1
    if not staged.empty():
        record("unknown",{"type":"epoch_invalidated"},raw_sha,"",active_ai.get("ticket",""))
        events.back()["callbacks"]=staged.duplicate(true)
        events.back()["scope"]=event_scope.duplicate()
        events.back()["exact"]=false
    staged.clear()
    reserve_seen.clear()
    active_ai={}
    mark_gap()
    ended=true
func open_event_epoch(host):
    # Fresh native shop_opened, never a same-run raw equality heuristic.
    clear()
    continuity+=1
    event_scope=event_identity(host)
    callback_serial=0
    staged.clear()
    reserve_seen.clear()
    active_ai={}
    initial_state={}
    event_bytes=0
    ended=false
func begin_ai_event(host,ticket,action,before):
    # Caller must be the original verified execution entry before native action,
    # not the policy preview. No accepted completion until real callback/readback.
    if not event_mode or ended or event_scope!=event_identity(host) or ticket=="" or not active_ai.empty() or not staged.empty() or state.empty() or host.cycle.progress_key(before)!=physical_sha:
        mark_gap()
        return false
    active_ai={"ticket":ticket,"action":action.duplicate(true),"complete":false}
    return true
func complete_ai_event(ticket):
    if active_ai.empty() or active_ai.ticket!=ticket or active_ai.complete:
        mark_gap()
        return false
    active_ai.complete=true
    return true
func source_event(host,kind,data):
    if not event_mode or event_scope.empty() or ended:
        return
    if event_identity(host)!=event_scope:
        invalidate_event_epoch()
        return
    if kind=="reserve_button_notice":
        var old=reserve_seen.get(str(data.get("slot",-1)))
        if old==null or old.uid!=data.get("uid") or old.gid!=data.get("gid"):
            mark_gap()
        # Preserve every notice; Godot signal order may sample before or after
        # native handler. Only the settled single-notice readback proves flip.
    callback_serial+=1
    staged.append({"sequence":callback_serial,"kind":kind,"data":data.duplicate(true),
        "origin":"ai" if not active_ai.empty() else ("manual" if not host.auto_play else "unknown"),
        "ticket":active_ai.get("ticket","")})
    if staged.size()>MAX_EVENTS:
        staged.pop_front()
        mark_gap()
func set_event_state(host,actual):
    state=actual.duplicate(true)
    raw_sha=JSON.print(state).sha256_text()
    physical_sha=host.cycle.progress_key(state)
    reserve_seen.clear()
    for row in state.shop:
        reserve_seen[str(row.slot)]={"uid":row.uid,"gid":row.gid,"reserved":row.reserved}
func exact_record(host,kind,origin,before,after,callbacks,ticket="",action={}):
    var a=JSON.print(before)
    var b=JSON.print(after)
    if a.to_utf8().size()>MAX_WIRE or b.to_utf8().size()>MAX_WIRE or events.size()>=MAX_EVENTS or event_bytes+a.to_utf8().size()+b.to_utf8().size()>MAX_EVENT_BYTES:
        mark_gap()
        return false
    var item={"type":kind,"action":action.duplicate(true)}
    record(origin,item,a.sha256_text(),b.sha256_text(),ticket)
    var e=events.back()
    e["kind"]=kind
    e["scope"]=event_scope.duplicate()
    e["before_wire"]=a
    e["after_wire"]=b
    e["callbacks"]=callbacks.duplicate(true)
    e["exact"]=true
    event_bytes+=JSON.print(e).to_utf8().size()
    if event_bytes>MAX_EVENT_BYTES:
        e["exact"]=false
        mark_gap()
        return false
    return true
func unknown_event(host,actual):
    record("unknown",{"type":"unknown"},raw_sha,JSON.print(actual).sha256_text(),active_ai.get("ticket",""))
    events.back()["callbacks"]=staged.duplicate(true)
    events.back()["scope"]=event_scope.duplicate()
    events.back()["exact"]=false
    mark_gap()
    staged.clear()
    active_ai={}
    set_event_state(host,actual)
    return false
func select_callbacks(kind):
    var result=[]
    for e in staged:
        if e.kind==kind:
            result.append(e)
    return result
func count_uid(rows,uid):
    for row in rows:
        if row.uid==uid:
            return row
    return null
func owned(raw,uid):
    return count_uid(raw.board+raw.storage,uid)
func active(raw,uid):
    return count_uid(raw.board,uid)!=null
func freeze_batch(host,actual):
    if staged.size()!=1:
        return false # multiple native button notices with no stable read => unknown
    var e=staged[0]
    if not e.kind in ["reserve_button_notice","ai_confirmed_freeze"] or e.origin=="unknown":
        return false
    var a=count_uid(state.shop,e.data.uid)
    var b=count_uid(actual.shop,e.data.uid)
    if a==null or b==null or a.slot!=e.data.slot or b.slot!=a.slot or a.gid!=e.data.gid or b.gid!=a.gid:
        return false
    var check_state=actual.duplicate(true)
    count_uid(check_state.shop,a.uid).reserved=a.reserved
    if host.cycle.progress_key(check_state)!=host.cycle.progress_key(state):
        return false
    var action={"uid":a.uid,"gid":a.gid,"slot":a.slot,"old_reserved":a.reserved,"reserved":b.reserved}
    if a.reserved==b.reserved:
        return e.origin=="manual" and exact_record(host,"reserve_no_change",e.origin,state,actual,[e],e.ticket,action)
    if state.choose_one or not a.can_freeze:
        return false
    if e.origin=="ai":
        if active_ai.action.get("type")!="freeze" or active_ai.action.get("slot")!=a.slot or e.kind!="ai_confirmed_freeze":
            return false
        action.selected_action=active_ai.action.duplicate(true)
    return exact_record(host,"freeze",e.origin,state,actual,[e],e.ticket,action)
func drain_event_checkpoint(host,actual):
    if not event_mode or event_scope.empty() or ended or actual.empty() or host.capture_pending:
        return false
    if event_scope!=event_identity(host):
        invalidate_event_epoch()
        return false
    if not adapter.intact():
        return unknown_event(host,actual)
    if state.empty():
        if not staged.empty():
            return unknown_event(host,actual)
        initial_state=actual.duplicate(true)
        set_event_state(host,actual)
        return true
    if not active_ai.empty() and not active_ai.complete:
        return false # do not count merely offered or partial AI actions
    if staged.empty() and not active_ai.empty() and active_ai.action.get("type")=="freeze":
        # Direct AI calls the original handler rather than emitting pressed.
        # Only explicit executor completion plus actual same-offer flip qualifies.
        for a in state.shop:
            var b=count_uid(actual.shop,a.uid)
            if a.slot==active_ai.action.get("slot") and b!=null and b.gid==a.gid and b.reserved!=a.reserved:
                callback_serial+=1
                staged.append({"sequence":callback_serial,"kind":"ai_confirmed_freeze","origin":"ai","ticket":active_ai.ticket,
                    "data":{"uid":a.uid,"gid":a.gid,"slot":a.slot,"old_reserved":a.reserved,"reserved":b.reserved}})
    if staged.empty():
        if host.cycle.progress_key(actual)!=physical_sha or not active_ai.empty():
            return unknown_event(host,actual)
        set_event_state(host,actual)
        return true
    if gap or unknown_prefix:
        return unknown_event(host,actual)
    if freeze_batch(host,actual):
        staged.clear()
        active_ai={}
        set_event_state(host,actual)
        return true
    # One outer operation per settled snapshot; nested signals are child
    # evidence. Multiple complex actions without intermediate readout are
    # retained as unknown rather than assigning a fake order/physical result.
    var buys=select_callbacks("buy")
    var specials=select_callbacks("special_buy")
    var sells=select_callbacks("sell")
    var drops=select_callbacks("drop")
    var rolls=select_callbacks("refresh")
    var crafts=select_callbacks("craft")
    var kind=""
    var item={}
    if buys.size()==1 and sells.empty() and specials.size()<=1 and drops.size()==1 and drops[0].data.uid==buys[0].data.uid and drops[0].sequence<buys[0].sequence and drops[0].data.result in [0,1,4,6,7] and (specials.empty() or (specials[0].data.uid==buys[0].data.uid and specials[0].sequence>buys[0].sequence)):
        kind="buy"
        item=buys[0].data.duplicate(true)
        item.special=not specials.empty()
    elif sells.size()==1 and buys.empty() and drops.size()==1 and drops[0].data.uid==sells[0].data.uid and sells[0].sequence<drops[0].sequence and drops[0].data.result==5:
        kind="sell"
        item=sells[0].data.duplicate(true)
    elif buys.empty() and sells.empty() and drops.size()==1 and drops[0].data.result==5 and state.trade_active and not actual.trade_active and actual.gold==state.gold:
        kind="exchange"
        item=drops[0].data.duplicate(true)
    elif buys.empty() and sells.empty() and drops.empty() and rolls.size()==1 and rolls[0].data.rerolls==state.rerolls+1 and actual.rerolls==state.rerolls+1 and actual.gold==state.gold-state.reroll_cost:
        kind="roll"
    elif buys.empty() and sells.empty() and drops.empty() and rolls.size()==1 and rolls[0].data.rerolls==state.rerolls and actual.rerolls==state.rerolls and actual.gold==state.gold:
        kind="display_refresh" # no actual paid reroll
    elif buys.empty() and sells.empty() and rolls.empty() and drops.size()==1 and drops[0].data.result in [0,1,4,6,7]:
        kind="owned_move"
        item=drops[0].data.duplicate(true)
        if owned(state,item.uid)==null or owned(actual,item.uid)==null:
            kind=""
    if not active_ai.empty() and active_ai.action.get("type") in ["store_all","arrange","lock","socket","unsocket","combat"]:
        kind="program"
        item=active_ai.action.duplicate(true)
    # A missing synchronous life event or unresolved synthesis may not be
    # inferred by matching uid/gid after a pooled node is reused.
    for birth in select_callbacks("birth_deferred"):
        if owned(state,birth.data.get("uid",""))!=null or owned(actual,birth.data.get("uid",""))!=null:
            mark_gap()
    if not crafts.empty():
        mark_gap()
    if kind=="" or gap or not adapter.callback_roles(kind,staged,item):
        return unknown_event(host,actual)
    var origin="ai" if not active_ai.empty() else "manual"
    for e in staged:
        if e.origin!=origin:
            return unknown_event(host,actual)
    if not active_ai.empty():
        item["selected_action"]=active_ai.action.duplicate(true)
    if not exact_record(host,kind,origin,state,actual,staged,active_ai.get("ticket",""),item):
        return unknown_event(host,actual)
    staged.clear()
    active_ai={}
    set_event_state(host,actual)
    return true
func export_event_checkpoint():
    if event_mode and not ended and (not adapter.intact() or event_identity(adapter.host_ref.get_ref())!=event_scope):
        invalidate_event_epoch()
    var valid=event_mode and not ended and not unknown_prefix and not gap and not initial_state.empty() and staged.empty() and active_ai.empty()
    # Fixture export is for actual source qualification only. Production
    # native receiver must not admit it until actual source authority GO.
    return {"schema":"bpb.merchant.checkpoint.v1","known":valid,
        "authority":"source_fixture_only","scope":event_scope.duplicate(),"initial_wire":JSON.print(initial_state),
        "events":events.duplicate(true),"current_wire":JSON.print(state),"pending_callbacks":staged.duplicate(true),"pending_ai":active_ai.duplicate(true),
        "reason":"" if valid else "unobserved_or_unverified_event"}
