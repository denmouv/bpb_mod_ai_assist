extends Reference


func run(test,mod):
    yield(test.create_timer(0.15),"timeout")
    load("res://manual_signals_probe.gd").new().run(test)
    var service = mod.launcher
    var store = mod.weight_panel.store
    test._check(service.configure() == "" and service.expected == service.DEFAULT_SHA, "automatic G432 migration")
    var config = File.new()
    for length in [1024,1025]:
        var choice = JSON.print({"kind":"npz","sha256":service.DEFAULT_SHA})
        config.open(service.CONFIG, File.WRITE)
        config.store_string(choice + " ".repeat(length-choice.length()))
        config.close()
        test._check((service.configure() == "") == (length == 1024), "provider config byte limit")
    for bad in [{}, {"kind":"http","port":1}, {"kind":"http","url":"https://example.invalid"}, {"kind":"npz","sha256":"abc"}, {"kind":"builtin","runs":2}]:
        config.open(service.CONFIG,File.WRITE)
        config.store_string(JSON.print(bad))
        config.close()
        test._check(service.configure() != "" and not service.legacy,"reject malformed configuration")
    config.open(service.CONFIG,File.WRITE)
    config.store_string(JSON.print({"kind":"builtin"}))
    config.close()
    store.prepare()
    for i in range(100):
        yield(test.create_timer(0.02),"timeout")
        if not store.busy:
            break
    test._check(store.prepared and service.expected == service.DEFAULT_SHA, "migrate old default selection")
    var identity = {"ok":true,"sha256":service.DEFAULT_SHA,"generation":432,"model":"A2A-P3"}
    test._check(service.matches(identity),"initial weights")
    identity.sha256 = "invalid"
    test._check(not service.matches(identity),"foreign model")
    test._check(not mod._valid({"schema":"bpb.action.v1","layout_schema":"bpb.arrange.v1","request_id":"old","actions":[],"advice":"x"}),"replay refused")
    test._check(not mod.auto_play and not service.waiting and service.session.empty(),"idle after stop")
    mod.run.emit_signal("pressed")
    for i in range(20):
        yield(test,"idle_frame")
        if service.waiting:
            break
    var folder = service.session
    test._check(service.waiting and not folder.empty(), "one pending request")
    service.deadline = 1
    service.next_poll = 0
    service.tick(mod, OS.get_ticks_msec())
    test._check(not mod.auto_play and not service.waiting and "超时" in mod.run.hint_tooltip,"timeout revokes automation")
    yield(test.create_timer(0.12),"timeout")
    test._check(File.new().file_exists(folder.plus_file("stop")),"early stop cancels a session before ready")
    yield(pause_test(test,mod), "completed")
    var state = mod._snapshot()
    var gem = state.storage[0]
    gem.gem = true
    gem.can_socket = true
    var action = {"type":"socket","index":1,"host":0,"socket":0,"probability":1}
    test._check(mod.policy._legal(state, action), "socket empty slot")
    state.board[0].gems_ids[0] = 31
    state.board[0].can_unsocket = true
    test._check(not mod.policy._legal(state, action), "cannot replace gem")
    test._check(mod.policy._legal(state, {"type":"unsocket","index":0,"socket":0,"probability":1}), "unsocket filled slot")
    state.trade_active = true
    gem.tradable = true
    gem.can_sell = false
    test._check(mod.policy._legal(state, {"type":"trade","index":1,"probability":1}), "explicit trade")
    test._check(not mod.policy._legal(state, {"type":"sell","index":1,"probability":1}), "cannot sell a trading target by accident")


func wait_offer(test,mod):
    mod.run.emit_signal("pressed")
    for i in range(120):
        yield(test.create_timer(0.02),"timeout")
        if not mod.auto_play or not mod.choices.empty():
            break
    test._check(mod.auto_play and mod.phase=="shop" and not mod.choices.empty(),"shop preview")


func pause_test(test,mod):
    var marker = File.new()
    marker.open("res://resume-test",File.WRITE)
    marker.close()
    var service = mod.launcher
    var gold = mod.game.gold
    var delay = mod.delay
    mod.delay = 10.0
    yield(wait_offer(test,mod),"completed")
    var old = service.session
    var count = mod.counter
    mod.run.emit_signal("pressed")
    test._check(service.session.empty() and not mod.auto_play and mod.choices.empty(),"stop clears live actions")
    test._check(service.journal.size()==1 and service.paused_at!="","hold checked shop context")
    yield(wait_offer(test,mod),"completed")
    test._check(old!=service.session and mod.counter==count+2,"separate replay and live request")
    test._check(service.journal.size()==1 and mod.game.gold==gold,"no duplicate actions or entries")
    mod.run.emit_signal("pressed")
    mod.game.gold += 1
    count = mod.counter
    yield(wait_offer(test,mod),"completed")
    test._check(mod.counter==count+1 and mod.game.gold==gold+1,"discard manual change")
    mod.run.emit_signal("pressed")
    service.paused_model = "other"
    count = mod.counter
    yield(wait_offer(test,mod),"completed")
    test._check(mod.counter==count+1,"discard weight switch")
    mod.run.emit_signal("pressed")
    yield(wait_offer(test,mod),"completed")
    mod.sequence.queue.append({"kind":"test"})
    service.interrupt(mod,true)
    test._check(service.journal.empty(),"no partial action replay")
    mod.sequence.queue.clear()
    mod._close()
    yield(wait_offer(test,mod),"completed")
    service.interrupt(mod,true)
    mod.game.gold += 1
    service.check_pause(mod)
    test._check(service.journal.empty(),"handover drift forgets history")
    mod.game.gold -= 1
    mod._close()
    yield(wait_offer(test,mod),"completed")
    mod.run.emit_signal("pressed")
    mod.run.emit_signal("pressed")
    for i in range(300):
        yield(test,"idle_frame")
        if service.recovering and service.replay == -1:
            break
    test._check(service.recovering and service.replay == -1,"replay ends before live query")
    mod.game.gold += 1
    service.tick(mod,OS.get_ticks_msec()+30)
    test._check(service.journal.empty() and service.session.empty() and mod.choices.empty(),"last reply drift")
    mod.game.gold -= 1
    mod._close()
    yield(wait_offer(test,mod),"completed")
    mod.run.emit_signal("pressed")
    service.journal[0].action = "invalid"
    mod.run.emit_signal("pressed")
    for i in range(120):
        yield(test.create_timer(0.02),"timeout")
        if not mod.auto_play:
            break
    test._check(not mod.auto_play and mod.choices.empty() and service.journal.empty() and mod.game.gold==gold+1,"replay mismatch stops")
    mod._close()
    mod.game.gold = gold
    yield(merchant_lifecycle(test,mod),"completed")
    yield(manual_history(test,mod),"completed")
    mod.delay = delay
    Directory.new().remove("res://resume-test")


# Existing mock runs the real client IPC/sequence code, never the native model.
# It makes one actual synthetic native-method purchase/freeze/reroll per call.
func merchant_lifecycle(test,mod):
    var service=mod.launcher
    var game=mod.game
    var gold=game.gold
    var r=mod.shop.rerollsThisRound
    var round_no=game.curRound
    game.curRound+=1
    service.observe(mod)
    yield(wait_offer(test,mod),"completed")
    var owned=mod._identity()
    var count=mod.counter
    mod._execute()
    mod.shop.rerollsThisRound+=1 # fixture rope only decrements gold; production native also increments count
    test._check(game.gold==gold-1 and mod.settle>0 and service.journal.back().complete,"actual reroll completed before settle")
    var click=InputEventMouseButton.new()
    click.button_index=BUTTON_LEFT
    click.position=Vector2(1800,1000)
    click.pressed=true
    mod._input(click)
    test._check(not mod.auto_play and service.paused_at!="" and service.journal.back().after!="" and mod._identity()==owned,"click during settle checkpoints actual after, no bag or trade replay")
    yield(wait_offer(test,mod),"completed")
    test._check(game.gold==gold-1 and mod.counter==count+2 and mod._identity()==owned,"settle resume replays context only; no second actual reroll")
    # No player action: animation blocks snapshot while a new request is pending.
    mod._execute()
    mod.shop.rerollsThisRound+=1
    mod.settle=0
    mod.set_process(false)
    mod._request()
    var folder=service.session
    var pending=mod.ticket
    var transient=mod._roots()[0]
    transient.moving=true
    service.tick(mod,OS.get_ticks_msec()+25)
    test._check(service.waiting and not service.sent and service.session==folder and mod.ticket==pending,"capture_pending before send retains unsent exact ticket")
    mod.blocker.blocked=true
    mod._process(0)
    test._check(service.waiting and service.session==folder and mod.ticket==pending,"automatic animation keeps same pending worker/ticket")
    mod.blocker.blocked=false
    transient.moving=false
    game.startCombatButton.enabled=false
    service.tick(mod,OS.get_ticks_msec()+50)
    test._check(service.journal.back().after==mod.signature.sha256_text() and service.confirmed==2,"first live send reseals completed readback after cooldown")
    var reply_path=folder.plus_file("response.json")
    for i in range(120):
        yield(test.create_timer(0.02),"timeout")
        if File.new().file_exists(reply_path):
            break
    test._check(service.sent and File.new().file_exists(reply_path),"actual same ticket worker response arrived")
    transient.moving=true
    service.tick(mod,OS.get_ticks_msec()+100)
    test._check(service.waiting and service.sent and File.new().file_exists(reply_path) and service.session==folder and mod.ticket==pending and mod.choices.empty(),"capture_pending after verified response keeps file, ticket and worker; no action")
    transient.moving=false
    game.startCombatButton.enabled=true
    service.tick(mod,OS.get_ticks_msec()+125)
    mod.set_process(true)
    for i in range(120):
        yield(test.create_timer(0.02),"timeout")
        if not mod.auto_play or not mod.choices.empty():
            break
    test._check(mod.auto_play and not mod.choices.empty() and service.session==folder and game.gold==gold-2,"same material changed permission resumes actual current worker")
    # Actual previous response offered but not executed: permission-only
    # change retires only that precise ticket and preserves the process.
    game.startCombatButton.enabled=not game.startCombatButton.enabled
    mod._stale()
    for i in range(120):
        yield(test.create_timer(0.02),"timeout")
        if not mod.auto_play or not mod.choices.empty():
            break
    test._check(mod.auto_play and not mod.choices.empty() and service.session==folder and game.gold==gold-2 and mod._identity()==owned,"unexecuted ticket relinquished; no cold entry or duplicate transaction")
    # Reroll cooldown and the native combat button can change while the
    # proposal is visible. Neither retires any completed transaction.
    test._check(not service.over_limit and service.journal.size()==3,"two confirmed steps survive both permission refresh paths")
    var loop_visits=mod.cycle.progress_visits.duplicate()
    mod.run.emit_signal("pressed")
    test._check(mod.cycle.progress_visits.size()==loop_visits.size() and not loop_visits.empty(),"pause retains same-shop loop budget")
    game.startCombatButton.enabled=true
    count=mod.counter
    mod.run.emit_signal("pressed")
    for i in range(300):
        yield(test,"idle_frame")
        if service.recovering and service.replay==0:break
    game.startCombatButton.enabled=false
    for i in range(120):
        yield(test.create_timer(0.02),"timeout")
        if not mod.auto_play or not mod.choices.empty():break
    test._check(service.confirmed==2 and service.journal.size()==3 and not service.over_limit,"cooldown change during replay preserves completed prefix")
    test._check(mod.counter==count+3 and game.gold==gold-2 and mod._identity()==owned,"only completed history replays after permission change")
    game.startCombatButton.enabled=true
    mod.run.emit_signal("pressed")
    count=mod.counter
    yield(wait_offer(test,mod),"completed")
    test._check(mod.counter==count+3 and service.journal.size()==3 and game.gold==gold-2,"pause after hover change keeps completed steps")
    mod.run.emit_signal("pressed")
    mod.run.emit_signal("pressed")
    for i in range(300):
        yield(test,"idle_frame")
        if service.recovering and service.replay == -1:
            break
    test._check(service.recovering and service.replay == -1,"change cooldown after replayed preview")
    game.startCombatButton.enabled=false
    for i in range(120):
        yield(test.create_timer(0.02),"timeout")
        if not mod.auto_play or not mod.choices.empty():break
    test._check(not service.recovering and mod.auto_play and not mod.choices.empty() and service.confirmed==2 and service.journal.size()==3 and game.gold==gold-2,"mask changes in flight retire only the last ticket")
    game.startCombatButton.enabled=not game.startCombatButton.enabled
    mod._stale()
    for i in range(120):
        yield(test.create_timer(0.02),"timeout")
        if not mod.auto_play or not mod.choices.empty():break
    # Actual material difference never automatically consumes the old proposal.
    game.gold+=1
    mod._stale()
    test._check(not mod.auto_play and service.session.empty() and mod.choices.empty(),"material drift stops instead of silent re-entry")
    yield(wait_offer(test,mod),"completed")
    test._check(mod.auto_play and game.gold==gold-1 and mod._identity()==owned,"explicit user same-round resample does not clear the actual board")
    # Actual completed AI readbacks vs unexecuted previews are distinct.
    var cp=service.checkpoint
    mod._close(true)
    test._check(cp.serial>=2 and not cp.events.empty() and cp.state.gold==game.gold,"explicit pause saved actual stable checkpoint, not a policy action")
    var current=mod._snapshot()
    var offer=mod.shop.slots[int(current.shop[0].slot)]
    var paused_raw=JSON.print(current)
    var paused_serial=cp.serial
    test._check(service.paused_at!="" and not service.journal.empty(),"eligible exact no-change replay before manual ABA")
    offer.onReserveButtonPressed()
    cp.next_capture=0
    service.observe(mod)
    offer.onReserveButtonPressed()
    cp.next_capture=0
    service.observe(mod)
    test._check(cp.serial==paused_serial+2 and cp.unknown_prefix and JSON.print(mod._snapshot())==paused_raw and service.journal.empty() and service.paused_at=="" and service.known_shop(mod),"manual ABA observed twice invalidates replay though final raw and UID exactly equal")
    count=mod.counter
    yield(wait_offer(test,mod),"completed")
    test._check(mod.counter==count+1 and mod._identity()==owned and cp.serial==paused_serial+2,"ABA resumes actual state once, not stale historical replay")
    mod._close(true)
    test._check(service.paused_at!="","new uninterrupted suffix checkpoint eligible")
    mod.blocker.blocked=true
    cp.next_capture=0
    service.observe(mod)
    mod.blocker.blocked=false
    cp.next_capture=0
    service.observe(mod)
    test._check(service.paused_at=="" and service.journal.empty() and cp.unknown_prefix and cp.state.gold==game.gold,"unresolved paused gap latches invalidation while preserving checkpoint")
    count=mod.counter
    yield(wait_offer(test,mod),"completed")
    test._check(mod.counter==count+1,"gap explicit resume skips duplicate entry")
    mod._close(true)
    offer.onReserveButtonPressed()
    cp.save(mod,mod._snapshot(),"manual")
    test._check(cp.events.back().source=="manual_observed" and cp.events.back().action.type=="freeze","manual actual freeze observed, no fake policy history")
    var before_cash=game.gold
    test._check(mod.steps.button(game,mod.shop,{"type":"reroll"},mod.util),"manual actual reroll native button")
    mod.shop.rerollsThisRound+=1
    cp.save(mod,mod._snapshot(),"manual")
    test._check(cp.events.back().source=="manual_observed" and cp.events.back().action.type=="reroll" and cp.state.gold==before_cash-1,"manual exact observed reroll cost and sequence")
    offer.onReserveButtonPressed()
    game.gold+=1
    cp.save(mod,mod._snapshot(),"manual")
    test._check(cp.events.back().source=="unknown" and cp.unknown_prefix and cp.state.gold==game.gold,"multiple changes preserve real state but do not invent ordered history")
    # New genuine round must not retain merchant-entry ownership.
    game.state=game.State.Combat
    service.observe(mod)
    test._check(service.merchant_epoch.empty() and service.journal.empty() and cp.state.empty() and cp.events.empty(),"actual combat boundary retires merchant epoch")
    game.curRound=round_no
    game.state=game.State.Shop
    game.gold=gold
    mod.shop.rerollsThisRound=r


func after_layout(test,mod):
    var ids=mod._identity()
    var gold=mod.game.gold
    mod.delay=10.0
    for step in range(2):
        for i in range(120):
            yield(test.create_timer(0.02),"timeout")
            if not mod.auto_play or not mod.choices.empty():break
        test._check(mod.auto_play and mod.layout_round==mod.game.curRound and mod.phase=="combat" and mod._ready_to_fight(),"verified post-layout decision "+str(step))
        test._check(mod.game.gold==gold and ids==mod._identity() and mod.game.startCombatButton.starts==0,"never return to shopping after verified layout")
        if step==0:
            mod.run.emit_signal("pressed")
            test._check(not mod.launcher.layout_proof.empty() and mod.layout_round==-1 and mod.choices.empty(),"hold proof but no live layout")
            mod.run.emit_signal("pressed")
    mod.delay=0.1


func manual_history(test,mod):
    var svc=mod.launcher
    var history=svc.history
    load("res://manual_history_probe.gd").new().run(test,mod)
    var game=mod.game
    var old_round=game.curRound
    var gold=game.gold
    var count=mod.shop.rerollsThisRound
    var offer=mod.shop.slots[2]
    game.curRound+=1
    svc.observe(mod)
    var before=mod._snapshot()
    offer.onReserveButtonPressed()
    var note={"kind":"reserve","slot":2,"reserved":offer.reserved,"uid":before.shop[0].uid,"gid":before.shop[0].gid}
    history.batch.append(note)
    history.consume(mod,svc,mod._snapshot())
    test._check(history.manual_count==1 and history.acts.freeze==1 and svc.journal.empty(),"observe player before first activation")
    offer.onReserveButtonPressed()
    history.batch.append(dict_note(note,offer.reserved))
    history.consume(mod,svc,mod._snapshot())
    yield(wait_offer(test,mod),"completed")
    var ticket=mod.counter
    mod.run.emit_signal("pressed")
    test._check(mod.steps.button(game,mod.shop,{"type":"reroll"},mod.util),"player performs displayed reroll")
    mod.shop.rerollsThisRound+=1
    history.batch.append({"kind":"refresh","uid":"","gid":-1,"slot":-1,"rerolls":count+1,"gold":game.gold})
    history.consume(mod,svc,mod._snapshot())
    test._check(history.acts.get("reroll")==1 and svc.confirmed==1 and svc.journal.back().get("origin")=="manual","exact player action linked")
    yield(wait_offer(test,mod),"completed")
    test._check(mod.counter==ticket+2 and game.gold==gold-1 and svc.confirmed==1,"manual step verified in fresh session without charging twice")
    mod.run.emit_signal("pressed")
    history.batch=[note,dict_note(note,not note.reserved)]
    var prior=svc.checkpoint.revision
    history.consume(mod,svc,mod._snapshot())
    test._check(svc.checkpoint.revision>prior and history.lost and history.manual_count==3,"two notices do not invent a successful trade")
    mod._close()
    game.curRound=old_round
    game.gold=gold
    mod.shop.rerollsThisRound=count
    svc.observe(mod)
    test._check(history.manual_count==0 and history.recent.empty(),"new round resets manual history")


func dict_note(note,reserved):
    var copy=note.duplicate()
    copy.reserved=reserved
    return copy
