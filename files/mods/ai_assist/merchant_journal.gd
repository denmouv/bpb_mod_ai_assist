extends Reference
var expected=""
var layout_proof={}
var staged={}
var paused_key=""
var handed_layer=-1
var confirmed=0
# 只在本局内存保留已验证的购物问答。停止仍退出进程，恢复只重建推理上下文。
var journal = []
var journal_bytes = 0
var paused_at = ""
var paused_model = ""
var replay = -1
var over_limit = false
var recovering = false
var merchant_epoch=[]
var paused_objects=[]
var paused_revision=-1
var preview_pending=false
var user_resume=false
var context=""
var previous_id=""
var last_ticket=""
var journal_context=""
var checkpoint=preload("res://mods/ai_assist/merchant_checkpoint.gd").new()
var last_action=[]
func forget():
    layout_proof={}
    staged={}
    paused_key=""
    confirmed=0
    journal.clear()
    journal_bytes = 0
    paused_at = ""
    paused_model = ""
    replay = -1
    over_limit = false
    recovering = false
    paused_objects=[]
    paused_revision=-1
    journal_context=""
func epoch(host):
    return [host.game.curRound,host.game.curClass,host.game.curLoadout,host.game.curMode,host.game.PLAYER.get_instance_id()]
var history=preload("res://mods/ai_assist/manual_history.gd").new()

# A manual transaction can finish the exact pending decision only when
# both the vanilla signal and the post-state identify the same action.
func match_manual(host,before,after,a):
    if paused_at.empty() or journal.empty() or journal.back().complete or not known_shop(host):return
    if host.cycle.progress_key(before)!=paused_key or not layout_proof.empty():return
    var row=journal.back()
    if row.phase!="shop" or row.state.sha256_text()!=paused_at:return
    var offered=JSON.parse(row.action).result[0]
    if offered.type!=a.type or offered.has("enable") or offered.has("disable"):return
    if a.type in ["buy","freeze"]:
        if offered.slot!=a.slot:return
    elif a.type in ["sell","trade","place","store"]:
        var old=before.board+before.storage
        if old[int(offered.index)].uid!=a.uid:return
    elif a.type!="reroll":
        return
    if a.type in ["buy","place"]:
        var placed=history.by_id(after.board,a.uid)
        if offered.has("x"):
            if placed==null or placed.x!=offered.x or placed.y!=offered.y or placed.rot!=offered.rot:return
        elif placed!=null:return
    row.complete=true
    row.after=checkpoint.raw_sha
    row.origin="manual"
    confirmed+=1
    paused_at=checkpoint.raw_sha
    paused_key=checkpoint.physical_sha
    paused_revision=checkpoint.revision
    paused_objects=host._identity()
    handed_layer=after.layer

func observe(host):
    history.observe(host,self)
func known_shop(host):
    return not merchant_epoch.empty() and merchant_epoch==epoch(host) and host.game.state==host.game.State.Shop
func complete(host,before):
    preview_pending=false
    var completed_ticket=last_ticket
    checkpoint.completed(host,before,last_action,completed_ticket)
    if last_action.size()==1 and completed_ticket!="":
        history.trace("ai",last_action[0].type,last_action[0],true)
    last_ticket=""
    last_action=[]
    if journal.empty() or over_limit:return
    if completed_ticket=="" or journal.back().get("ticket")!=completed_ticket or journal.back().complete or host.cycle.progress_key(JSON.parse(journal.back().state).result)!=host.cycle.progress_key(before):
        forget()
    else:
        journal.back().complete=true
        confirmed+=1
func seal_after(state):
    if not journal.empty() and journal.back().complete and journal.back().after=="":
        journal.back().after=JSON.print(state).sha256_text()
# Only a verified preview can be retired. The worker keeps confirmed
# history/spent on merchant_refresh. Its local replay must keep them too.

func retire_unexecuted(host):
    if not journal.empty() and not journal.back().complete:
        journal_bytes -= journal.back().state.to_utf8().size()
        journal.pop_back()
    if not journal.empty():
        # Only the masks of the NEXT decision changed. Chain the previous
        # completed transaction to that readback, never to a stale proposal.
        journal.back().after = host.signature.sha256_text()


func interrupt(host,pause_shop):
    if (not host.auto_play or host.preparing) and not paused_at.empty() and known_shop(host):
        return
    var idle=host.sequence.queue.empty() and host.sequence.hand==null and host.mounts.pending==null and host.recipes.pending==null and host.arrangement==null
    var state={}
    if known_shop(host):
        if not idle:
            checkpoint.interrupt_partial()
        elif host.auto_play:
            state=host._snapshot()
            if not checkpoint.save(host,state,"pause"):
                checkpoint.mark_gap()
    if idle and pause_shop and host.auto_play and not journal.empty() and not over_limit and not host.cycle.waiting:
        var stable=not state.empty() and not host.capture_pending and state.round==journal[0].round
        var finished=journal.back().complete and host.cycle.progress_pending!=""
        var preview=stable and not host.current.empty() and host._identity()==host.objects and host.cycle.progress_key(state)==host.cycle.progress_key(host.current)
        if stable and (preview or finished):
            if host.layout_round!=-1:
                if not host.recipes.verified(host,state) or not journal.back().complete:
                    forget()
                    return
                layout_proof=host.layout_assets.duplicate(true)
            staged={}
            if finished:
                seal_after(state)
            paused_at=JSON.print(state).sha256_text()
            paused_key=host.cycle.progress_key(state)
            handed_layer=state.layer
            paused_objects=host._identity()
            paused_model=expected
            paused_revision=checkpoint.revision
            replay=-1
            recovering=false
            return
    forget()


func check_pause(host):
    if paused_at!="":
        var state=host._snapshot()
        if state.empty() or host.capture_pending or paused_revision!=checkpoint.revision or paused_objects!=host._identity():
            forget()
            return
        # Returning control can change the edit layer. Rebind only this
        # synchronous handover if no item, lock, quote or geometry changed.
        var prior=state.duplicate(true)
        prior.layer=handed_layer
        if host.cycle.progress_key(prior)!=paused_key:
            forget()
            return
        paused_key=host.cycle.progress_key(state)
        checkpoint.set_event_state(host,state)


func reserve(host,state):
    journal_bytes+=state.to_utf8().size()
    if journal.size()<128 and journal_bytes<=4194304:
        return true
    forget()
    over_limit=true
    host.run.hint_tooltip="本轮记录已满，恢复时不重复入店。"
    return false


# 战前只在实物和配方已经回读、准备发下一次请求时确认上一步。
# 不把全收、整盘、镶嵌或配方算成模型购物，也不重复执行它们。
func verified_stage(host):
    if staged.empty() or over_limit:return
    if staged.phase=="shop":
        if not host.current.board.empty() or host.current.layer!=0:
            return
    elif host.layout_round<0 or not host.recipes.verified(host,host.current):
        return
    if reserve(host,staged.state):
        merchant_epoch=epoch(host)
        staged.complete=true
        staged.after=host.signature.sha256_text()
        journal.append(staged)
        staged={}
        checkpoint.set_event_state(host,host.current)


func remember(host,response):
    if response.phase=="wait" or response.phase=="combat":
        return
    if response.phase=="entry":
        forget()
        return
    if over_limit:return
    var state=host.signature
    var action=JSON.print(response.actions)
    if response.phase!="shop" or response.actions[0].type=="store_all":
        staged={"state":state,"round":host.current.round,"phase":response.phase,"action":action}
        return
    merchant_epoch=epoch(host)
    checkpoint.save(host,host.current,"ai")
    if not journal.empty() and not journal.back().complete and journal.back().state==state and journal.back().action==action:
        journal.back().ticket=last_ticket
        return
    if not journal.empty() and (not journal.back().complete or journal.back().after!=state.sha256_text()):
        forget()
        over_limit=true
        host.run.hint_tooltip="本轮记录不连续，恢复时不重复入店。"
        return
    if reserve(host,state):
        journal.append({"state":state,"round":host.current.round,"phase":"shop","action":action,
            "complete":false,"after":"","ticket":last_ticket})


func replay_matches(response):
    var row=journal[replay]
    return response.get("phase")==row.phase and JSON.print(response.actions)==row.action


func restore_layout(host):
    if layout_proof.empty():return true
    host.layout_round=host.current.round
    host.layout_assets=layout_proof.duplicate(true)
    if host.recipes.verified(host,host.current):
        return true
    host._fail("战前盘面已经变化，未执行之前的操作。")
    return false


func begin_request(host):
    context=""
    previous_id=""
    last_ticket=""
    if known_shop(host):
        checkpoint.save(host,host.current,"manual")
    if user_resume and paused_at!="" and paused_revision==checkpoint.revision and paused_model==expected and known_shop(host) and paused_key==host.cycle.progress_key(host.current) and paused_objects==host.objects and not journal.empty():
        if paused_at!=host.signature.sha256_text() or (not journal.back().complete and journal.back().state!=host.signature):
            retire_unexecuted(host)
        if journal.empty():
            context="merchant_resume.v1"
            journal_context=context
            user_resume=false
            paused_at=""
            paused_model=""
            return true
        if not restore_layout(host):return false
        replay=0
        recovering=true
        context=journal_context
        host.run.hint_tooltip="正在恢复本轮购物记录…"
    else:
        forget()
        if known_shop(host):
            if not user_resume:
                host._fail("同回合上下文已丢失，已停止自动，不重复入店。")
                return false
            context="merchant_resume.v1"
            journal_context=context
            host.run.hint_tooltip="按当前实际商店重新决策；历史可能不完整，不重复入店。"
    user_resume=false
    paused_at=""
    paused_model=""
    return true
