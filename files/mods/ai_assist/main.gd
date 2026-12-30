extends "res://mods/ai_assist/board.gd"
const Policy = preload("res://mods/ai_assist/policy.gd")
const Cycle = preload("res://mods/ai_assist/cycle.gd")
const Arrange = preload("res://mods/ai_assist/arrange.gd")
const LAYOUT_SCHEMA = "bpb.arrange.v1"
var policy = Policy.new()
var cycle = Cycle.new()
var provider = preload("res://mods/ai_assist/provider.gd").new()
var arranger = Arrange.new()
var arrangement = null
var http
var weight_panel
var counter = 0
var ticket = ""
var next_check = 0
var choices = []
var current = {}
var auto_play = false
var next_step = 0
var pending_since = 0
var settle = 0
const LOCAL = "http://127.0.0.1:8766"
const MANIFEST_SHA = "a6e58136c75c2fce2eaed280e87bf3c43c195e0265d7b3ae29b4dca15ffe3a0f"
const Launcher = preload("res://mods/ai_assist/launcher.gd")
var launcher = Launcher.new(OS.get_executable_path().get_base_dir().plus_file("bpb_ai"), MANIFEST_SHA)
var retry_at = 0
var p3_ready = false
var layout_round = -1
var phase = ""


func _input(event):
    if auto_play and event.is_pressed() and not event.is_echo() and not _strip_event(event):
        _close()


func _notification(what):
    if what == NOTIFICATION_WM_FOCUS_OUT and active and is_instance_valid(popup):
        _close()


func _sync_strip():
    # Shop visibility is independent of temporary native action blockers.
    # A cancelled switch or a lingering combat scene must never erase the entry.
    if not is_instance_valid(popup):
        return
    popup.visible = active and game.state == game.State.Shop and not game.isMenuOpen()
    if popup.visible:
        _position_strip()
    run.text = "停止" if auto_play else "自动"
    run.disabled = not auto_play and (arrangement != null or not _available())


func _process(_delta):
    if not _install():
        return
    _sync_strip()
    var now = OS.get_ticks_msec()
    if arrangement != null:
        _verify_arrangement(now)
        return
    if not auto_play:
        return
    if launcher.kind != "http" and not p3_ready and is_instance_valid(http):
        launcher.observe(http)
    if cycle.waiting:
        cycle.tick(self, now)
        _sync_strip()
        return
    if not _available():
        if cycle.transient(self):
            if settle == 0:
                _cancel()
                next_step = 0
            settle = now + 300
            return
        _close()
        return
    for row in frames.rows:
        if row.get("refresh", false):
            row.node = steps.rope_tag(game.rerollRope)
    if retry_at > 0:
        if now >= retry_at:
            _request()
        return
    if settle > 0:
        if now >= settle:
            settle = 0
            _request()
        return
    if signature != "" and now >= next_check and not is_instance_valid(http):
        next_check = now + 250
        if not _unchanged():
            _stale()
            return
    if next_step > 0 and now >= next_step:
        _execute()


func _read():
    _cancel()
    current = _snapshot()
    if current.empty():
        _stale()
        return false
    signature = JSON.print(current)
    objects = _identity()
    return true


func _offer(actions, decision):
    var visible = policy.visible_choices(current, actions)
    if visible == null or visible.empty():
        _fail("模型操作与当前盘面不符，请重试。")
        return
    choices = visible
    phase = decision.get("phase", "")
    if (phase == "layout") != (choices.size() == 1 and choices[0].type == "arrange") or (phase == "layout" and decision.get("confidence") != null):
        _fail("整盘摆放协议不符。")
        return
    var marks = policy.marks(current, decision, launcher.kind != "http")
    if marks == null:
        _fail("模型选择概率无效。")
        return
    frames.highlight(self, marks, choices[0])
    run.hint_tooltip = policy.score_line(decision) if phase in ["layout", "combat"] else ""
    if auto_play:
        _schedule()


func _toggle_auto():
    if auto_play:
        _close()
        return
    if not _available() or arrangement != null or not bpb_can_unload():
        return
    var issue = launcher.configure()
    if issue == "" and launcher.kind != "http" and launcher.precision.empty():
        issue = "精度设置无效，请在 AI 辅助设置中重新选择。"
    if issue != "":
        _fail(issue)
        return
    auto_play = true
    run.hint_tooltip = "正在连接本机模型…"
    _sync_strip()
    _request()


func _schedule():
    var duration = delay
    # 预览可能被动画或输入阻塞中断。仅已核验整盘后的开战可免去重复等待。
    if phase == "layout" or (phase == "combat" and layout_round != current.round):
        duration = max(3.0, delay)
    next_step = OS.get_ticks_msec() + int(duration * 1000)


func _stop():
    auto_play = false
    run.hint_tooltip = ""
    p3_ready = false
    arrangement = null
    layout_round = -1
    settle = 0
    next_step = 0
    cycle.waiting = false
    _sync_strip()


func _execute():
    if not auto_play:
        return
    if choices.empty() or not _unchanged():
        _stale()
        return
    var choice = choices[0]
    if choice.type == "arrange":
        _execute_arrangement(choice)
        return
    if choice.type == "store_all" and get_node("/root/CustomRules").getCannotPickBags():
        _fail("当前规则禁止移动背包。")
        return
    if is_instance_valid(game.gridStorage) and game.gridStorage.visible:
        game.gridStorage.close()
    var item = _node(choice)
    # 入库时可能有两段移动动画，等游戏允许拾取同一件物品。
    if choice.has("index") and is_instance_valid(item) and not item.isPickingPossible():
        var now = OS.get_ticks_msec()
        if pending_since == 0:
            pending_since = now
        if now - pending_since < 4000:
            next_step = now + 100
            return
        _fail("物品暂时无法拿起。")
        return
    var receiver = _node({"index":choice.host}) if choice.type == "socket" else null
    _cancel()
    if not steps.apply(game, shop, choice, item, util, receiver):
        _fail("游戏拒绝操作，请手动检查盘面。")
        return
    next_step = 0
    if choice.type == "combat":
        cycle.enter(self)
        return
    var pause_ms = 100 if choice.type in ["place", "lock", "freeze"] else 550
    if choice.type in ["reroll", "store_all"]:
        pause_ms = 800
    settle = OS.get_ticks_msec() + pause_ms


func _execute_arrangement(choice):
    if is_instance_valid(game.gridStorage) and game.gridStorage.visible:
        game.gridStorage.close()
        _stale()
        return
    var prepared = arranger.prepare(self, choice)
    if prepared.status == "wait":
        var now = OS.get_ticks_msec()
        if pending_since == 0:
            pending_since = now
        if now - pending_since < 4000:
            next_step = now + 100
            return
        _fail("整盘装备尚未全部可拾取。")
        return
    if prepared.status == "stale":
        _stale()
        return
    if prepared.status != "ready":
        _fail("整盘预检未通过，未开始摆放。")
        return
    var before = current.duplicate(true)
    var plan = choice.plan
    _cancel()
    next_step = 0
    if not arranger.apply(self, choice, prepared.nodes):
        _stop_arrangement(before, plan)
        return
    var now = OS.get_ticks_msec()
    arrangement = {"before": before, "plan": plan, "mode": "verify", "earliest": now + 100, "deadline": now + 4000}


func _stop_arrangement(before, plan):
    # Hard failure never continues to combat. Only a known unchanged asset
    # set can use native return-to-storage; hidden engine state is not rolled back.
    var returned = arranger.return_to_storage(self, before)
    _close()
    if not returned:
        run.hint_tooltip = "整盘摆放未通过，已停止自动；请检查实际盘面。"
        push_warning("AI 辅助：整盘摆放失败，不能确认安全退回。")
        return
    var now = OS.get_ticks_msec()
    arrangement = {"before": before, "plan": plan, "mode": "rollback", "earliest": now + 100, "deadline": now + 4000}
    _sync_strip()


func _verify_arrangement(now):
    if now < arrangement.earliest:
        return
    var after = _snapshot()
    var witness = arrangement
    if witness.mode == "rollback":
        if arranger.recovered(witness.before, after):
            arrangement = null
            run.hint_tooltip = "整盘摆放未完成，物品已核对退回仓库；自动已停止。"
            push_warning("AI 辅助：已核对物品退回，未承诺原版事件或随机状态回滚。")
            return
        if now >= witness.deadline:
            _fail("退回后仍不能确认完整物品状态，已停止自动。")
        return
    if arranger.verified(policy, witness.before, witness.plan, after):
        layout_round = after.round
        arrangement = null
        if auto_play:
            _request()
        return
    if now >= witness.deadline:
        _stop_arrangement(witness.before, witness.plan)


func _stale():
    if auto_play and current.get("round", game.curRound) == game.curRound:
        _cancel()
        next_step = 0
        settle = OS.get_ticks_msec() + 300
    else:
        _fail(STALE)


func _request():
    if not auto_play or not _read():
        return
    if launcher.kind == "http":
        provider.send(self, "shop", current)
        return
    counter += 1
    ticket = "%d-%d" % [OS.get_ticks_msec(), counter]
    http = HTTPRequest.new()
    http.max_redirects = 0
    http.body_size_limit = 16384
    http.timeout = 90 if p3_ready else 3
    add_child(http)
    http.connect("request_completed", self, "_received", [ticket])
    var error
    if p3_ready:
        var payload = {"schema": "bpb.decision.v1", "layout_schema": LAYOUT_SCHEMA, "request_id": ticket, "mode": "assist", "state": current}
        error = http.request(LOCAL + "/decide", ["Content-Type: application/json"], true, HTTPClient.METHOD_POST, JSON.print(payload))
    else:
        error = launcher.probe(http, LOCAL)
    if error != OK:
        _fail("无法连接本机模型。")


func _health(result, code, body):
    launcher.health(self, result, code, body)


func _valid(reply):
    return typeof(reply) == TYPE_DICTIONARY and reply.get("schema") == "bpb.action.v1" and reply.get("layout_schema") == LAYOUT_SCHEMA and reply.get("request_id") == ticket and typeof(reply.get("actions")) == TYPE_ARRAY and typeof(reply.get("advice")) == TYPE_STRING and reply.advice.length() <= 800 and not reply.advice.strip_edges().empty()


func _received(result, code, _headers, body, expected):
    if expected != ticket or not active or not auto_play:
        return
    http.queue_free()
    http = null
    if not p3_ready:
        ticket = ""
        _health(result, code, body)
        return
    if not _unchanged():
        _stale()
    elif result != HTTPRequest.RESULT_SUCCESS or code != 200:
        _fail("本机模型未返回建议。")
    else:
        var reply = JSON.parse(body.get_string_from_utf8())
        if reply.error != OK or not _valid(reply.result):
            _fail("本机模型回复格式错误。")
        elif not launcher.matches(reply.result):
            _fail("A2A P3 权重或精度不符。")
        else:
            _offer(reply.result.actions, reply.result)
    ticket = ""


func _cancel():
    retry_at = 0
    pending_since = 0
    ticket = ""
    signature = ""
    choices = []
    frames.clear()
    if is_instance_valid(http):
        http.cancel_request()
        http.queue_free()
        http = null


func _fail(message):
    _close()
    run.hint_tooltip = message
    push_warning("AI 辅助：" + message)


func _close():
    if not is_instance_valid(popup):
        return
    _stop()
    _cancel()
    _sync_strip()


func bpb_configure():
    if not active or not _install():
        return false
    _close()
    if not is_instance_valid(weight_panel):
        weight_panel = preload("res://mods/ai_assist/weight_panel.gd").new()
        add_child(weight_panel)
        weight_panel.setup(self)
    weight_panel.open()
    return true


func bpb_can_unload():
    return not is_instance_valid(weight_panel) or not weight_panel.store.busy


func bpb_unload():
    if not bpb_can_unload():
        return false
    if is_instance_valid(weight_panel):
        weight_panel.modal.hide()
        weight_panel.queue_free()
    active = false
    set_process(false)
    set_process_input(false)
    game.disconnect("menu_close", self, "_close")
    _close()
    return true
