extends Reference


func config(test, path, value):
    var file = File.new()
    test._check(file.open(path, File.WRITE) == OK, "provider fixture writable")
    file.store_string(JSON.print(value))
    file.close()


func run(test, mod):
    var launcher = mod.launcher
    var game = mod.game
    var combat = mod.combat
    var cfg = launcher.CONFIG
    test._check(launcher.configure() == "" and launcher.kind == "builtin", "absent provider is builtin")
    var padded = File.new()
    for length in [1024,1025]:
        var choice = JSON.print({"kind":"http"})
        padded.open(cfg, File.WRITE)
        padded.store_string(choice + " ".repeat(length-choice.length()))
        padded.close()
        test._check((launcher.configure() == "") == (length == 1024), "provider config byte limit")
    for bad in [{}, 0, {"kind":"http","port":1}, {"kind":"http","url":"https://example.invalid"}, {"kind":"npz","sha256":"abc"}, {"kind":"builtin","runs":2}]:
        config(test, cfg, bad)
        test._check(launcher.configure() != "", "malformed configuration refused")
    config(test, cfg, {"kind":"npz","sha256":mod.MANIFEST_SHA})
    test._check(launcher.configure() == "" and launcher.kind == "npz", "custom weights")
    test._check(launcher.matches({"model":"A2A-P3-custom","precision":"fp32","generation":0,"sha256":mod.MANIFEST_SHA}), "custom identity accepted")
    test._check(not launcher.matches({"model":"A2A-P3","precision":"fp32","generation":332,"sha256":launcher.WEIGHTS}), "builtin never substitutes for custom")
    test._check(not launcher.matches({"model":"A2A-P3-custom","precision":"fp32","generation":0,"sha256":launcher.WEIGHTS}), "digest pinned")
    config(test, cfg, {"kind":"http"})
    launcher.sha = "no bundled core"
    test._check(launcher.configure() == "" and launcher.kind == "http" and launcher.start_once(1) != "", "external provider independent and never launches")
    var reply = {"schema":"bpb.ai.v1","request_id":"old","action":{"type":"combat"}}
    test._check(not mod.provider.valid(reply,"new","shop"), "replay refused")
    reply.path = "run"
    test._check(not mod.provider.valid(reply,"old","shop"), "no execution or extra fields")
    reply.erase("path")
    test._check(not mod.provider.valid(reply,"old","run_result"), "shop command refused outside shop")
    reply.action = {"type":"start"}
    test._check(not mod.provider.valid(reply,"old","shop"), "cannot start a new game via public request")
    var examples = File.new()
    test._check(examples.open("res://examples.json", File.READ) == OK, "protocol samples")
    var docs = JSON.parse(examples.get_as_text()).result
    examples.close()
    test._check(mod.provider.valid(docs.reply,docs.request.request_id,"shop"), "protocol reply")
    docs.reply.action.probability = 1
    docs.arrange.probability = 1
    test._check(mod.policy._legal(docs.request.state, docs.reply.action), "protocol purchase")
    test._check(mod.policy._legal(docs.request.state, docs.arrange), "protocol legal layout")
    var state = mod._snapshot()
    var gem = state.storage[0]
    gem.gem = true
    var action = {"type":"socket","index":1,"host":0,"socket":0,"probability":1}
    test._check(mod.policy._legal(state, action), "socket empty slot")
    state.board[0].gems_ids[0] = 31
    test._check(not mod.policy._legal(state, action), "cannot replace gem")
    test._check(mod.policy._legal(state, {"type":"unsocket","index":0,"socket":0,"probability":1}), "unsocket filled slot")
    state.trade_active = true
    gem.tradable = true
    test._check(mod.policy._legal(state, {"type":"trade","index":1,"probability":1}), "explicit trade")
    test._check(not mod.policy._legal(state, {"type":"sell","index":1,"probability":1}), "cannot sell a trading target by accident")
    mod.delay = 0.1
    mod._toggle_auto()
    var first = mod.ticket
    for i in range(120):
        yield(test, "idle_frame")
        if not mod.choices.empty() or not mod.auto_play:
            break
    test._check(first.length() == 32 and mod.ticket.empty() and mod.phase == "combat" and mod.auto_play and mod.next_step > OS.get_ticks_msec() + 2800, "public service no P3 schema, three second review")
    test._check(mod.frames.rows.size() == 1 and mod.frames.rows[0].p == 0.9, "public highlights")
    mod._execute()
    game.state = game.State.Combat
    combat.show()
    combat.phase = combat.Phase.RoundResultSkippable
    var skips = combat.skips
    for i in range(120):
        yield(test, "idle_frame")
        if combat.skips != skips:
            break
    test._check(combat.skips == skips+1 and mod.auto_play, "external round result")
    combat.survivalPromptActive = true
    for i in range(120):
        yield(test, "idle_frame")
        if not combat.survivalPromptActive:
            break
    test._check(not combat.survivalPromptActive and mod.auto_play, "external survival")
    combat.phase = combat.Phase.RunResultSkippable
    for i in range(120):
        yield(test, "idle_frame")
        if not mod.auto_play:
            break
    test._check(combat.skips == skips+2 and not mod.auto_play and mod.ticket == "", "external end stops")
    game.state = game.State.Title
    combat.hide()
    yield(test, "idle_frame")
    test._check(not mod.popup.visible and not mod.auto_play, "no new run")
    game.state = game.State.Shop
    mod._toggle_auto()
    test._check(mod.ticket != first, "distinct requests")
    mod._close()
    yield(test.create_timer(0.12), "timeout")
    test._check(not mod.auto_play and mod.choices.empty() and mod.http == null, "cancel and ignore delayed reply")
