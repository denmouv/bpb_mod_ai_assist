extends Reference


func run(test,mod):
    yield(test.create_timer(0.15),"timeout")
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
    mod.delay = delay
    Directory.new().remove("res://resume-test")
