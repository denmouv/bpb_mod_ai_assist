extends "res://mods/ai_assist/board.gd"
const Cycle = preload("res://mods/ai_assist/cycle.gd")
const Arrange = preload("res://mods/ai_assist/arrange.gd")
const LAYOUT_SCHEMA = "bpb.arrange.v1"
var policy = Policy.new()
var cycle = Cycle.new()
var arranger = Arrange.new()
var arrangement = null
var sequence = preload("res://mods/ai_assist/interactions.gd").new()
var manual_layer = -1
var snapshot_since = 0
var layout_assets = {}
var preparing = false
var weight_panel
var counter = 0
var ticket = ""
var next_check = 0
var choices = []
var current = {}
var auto_play = false
# Only a live, explicitly enabled room run may retain this intent.
var room_auto_requested = false
var next_step = 0
var pending_since = 0
var settle = 0
var launcher = preload("res://mods/ai_assist/launcher.gd").new()
var layout_round = -1
var phase = ""
func _input(event):
    if (auto_play or room_auto_requested) and event.is_pressed() and not event.is_echo() and not _strip_event(event):
        _close(true)
func _notification(what):
    if what == NOTIFICATION_WM_FOCUS_OUT and (auto_play or room_auto_requested) and active and is_instance_valid(popup):
        _close(true)
func _sync_strip():
    # Shop visibility is independent of temporary native action blockers.
    # A cancelled switch or a lingering combat scene must never erase the entry.
    if not is_instance_valid(popup):
        return
    popup.visible = active and game.state == game.State.Shop and not game.isMenuOpen()
    if popup.visible:
        _position_strip()
    var desired = auto_play or room_auto_requested
    run.text = "停止" if desired else "自动"
    run.disabled = not desired and (arrangement != null or not _available())
func _process(_delta):
    if not _install():
        return
    _sync_strip()
    var now = OS.get_ticks_msec()
    if launcher.maintain(now,self):return
    launcher.observe(self)
    if launcher.expired(self,now) or cycle.clear_timed_out(self,now):
        return
    # The native room timer may end a shop even before our own Ready.
    # Observe that boundary before processing any pending shop action.
    if room_auto_requested and cycle.room_tick(self,now):
        _sync_strip()
        return
    if recipes.pending != null:
        recipes.tick(self,now)
        return
    if not sequence.queue.empty():
        sequence.process(self,now)
        return
    if mounts.pending!=null:
        mounts.tick(self,now)
        return
    if arrangement != null:
        _verify_arrangement(now)
        return
    if not auto_play:
        return
    if preparing:
        if weight_panel.store.busy:
            return
        preparing = false
        if not weight_panel.store.prepared:
            _fail(weight_panel.store.last_message)
            return
        settle = now
    if cycle.waiting:
        cycle.tick(self, now)
        _sync_strip()
        return
    if not _available():
        if layout_round != -1:
            _fail("战前核验被打断，已停止自动。")
            return
        if cycle.transient(self):
            if launcher.known_shop(self):
                launcher.preview_pending=not launcher.waiting and not choices.empty()
                return # keep the verified live merchant session through animation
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
    if launcher.waiting:
        launcher.tick(self,now)
        return
    if settle > 0:
        if now >= settle:
            settle = 0
            _request()
        return
    if signature != "" and now >= next_check:
        next_check = now + 250
        if not _unchanged():
            _stale()
            return
    if next_step > 0 and now >= next_step:
        _execute()
func _read():
    _cancel()
    current = _snapshot()
    if current.empty() or capture_pending:
        var now = OS.get_ticks_msec()
        if snapshot_since == 0:
            snapshot_since = now
        if now-snapshot_since >= 5000:
            _fail("物品、报价或编辑层尚未就绪，请检查商店。")
        else:
            settle = now+150
        return false
    snapshot_since = 0
    signature = JSON.print(current)
    objects = _identity()
    return true
func _offer(actions, decision):
    policy.review(self,actions,decision)
func _toggle_auto():
    if auto_play or room_auto_requested:
        _close(true)
        return
    if not _available() or arrangement != null or (is_instance_valid(weight_panel) and weight_panel.store.busy):
        return
    var room = steps.room_state(self)
    if room!="normal":
        if room!="eligible" or not cycle.arm_room(self):
            return
        room_auto_requested = true
    manual_layer = game.inventoryEditMode
    auto_play = true
    launcher.user_resume=true
    _sync_strip()
    _panel()
    weight_panel.store.prepare()
    preparing = true
    run.hint_tooltip = "正在准备模型…"
func _schedule():
    var duration = delay
    # 预览可能被动画或输入阻塞中断。仅已核验整盘后的开战可免去重复等待。
    if phase == "layout" or (phase == "combat" and layout_round != current.round):
        duration = max(3.0, delay)
    next_step = OS.get_ticks_msec() + int(duration * 1000)
func _ready_to_fight():
    return mounts.pending==null and recipes.verified(self,current) and mounts.complete(current)
func _stop(pause_shop):
    launcher.interrupt(self,pause_shop and not preparing)
    mounts.pending = null
    recipes.clear()
    sequence.cancel(game)
    if auto_play and manual_layer >= 0 and game.inventoryEditMode != manual_layer:
        # 不在阻塞、玩家拖拽或已离开本店后排队执行切层。
        if not steps.change_layer(self,manual_layer):
            push_warning("AI 辅助：当前无法交还原编辑层，请手动切层。")
    launcher.check_pause(self)
    manual_layer = -1
    room_auto_requested = false
    snapshot_since = 0
    layout_assets = {}
    auto_play = false
    run.hint_tooltip = ""
    preparing = false
    launcher.end()
    arrangement = null
    layout_round = -1
    settle = 0
    next_step = 0
    cycle.waiting = false
    cycle.reset_room(pause_shop and launcher.known_shop(self))
    _sync_strip()

func _execute():
    if not auto_play:
        return
    if choices.empty() or not _unchanged():
        _stale()
        return
    launcher.preview_pending=false
    var choice = choices[0]
    if choice.type == "arrange":
        _execute_arrangement(choice)
        return
    if choice.type == "combat" and (phase != "combat" or not _ready_to_fight()):
        _fail("整盘状态已变化，未开战。")
        return
    _cancel()
    next_step = 0
    if phase == "recipe":
        if not recipes.apply(self,choice):
            _fail("游戏未允许本次配方调整，已停止自动。")
        return
    if choice.type in ["combat","reroll","freeze"]:
        if cycle.handle_room_combat(self,choice):
            return
        if not steps.button(game,shop,choice,util):
            _fail("游戏拒绝操作，请手动检查盘面。")
            return
        if choice.type == "combat":
            manual_layer = 0
            layout_round = -1
            layout_assets = {}
            cycle.enter(self)
            return
        cycle.shop_button_done(self,choice)
        return
    if phase == "mount" and not mounts.begin(self,choice):
        _fail("当前宝石或孔位已变化，未镶嵌。")
        return
    if not sequence.begin(self,choice):
        _fail("操作目标已改变，请重新检查。")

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
    arrangement = null
    var returned = arranger.return_to_storage(self, before)
    if returned and not sequence.queue.empty():
        return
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
    if not recipes.stable(self,witness,after,now):
        if now >= witness.deadline:
            _fail("摆放后配方或实物未稳定，未开战。")
        return
    if arranger.verified(policy, witness.before, witness.plan, after):
        witness.stamp = recipes.stamp(after)
        witness.erase("sample")
        layout_round = after.round
        layout_assets = witness
        arrangement = null
        if auto_play:
            _request()
        return
    if now >= witness.deadline:
        _stop_arrangement(witness.before, witness.plan)

func _stale():
    if layout_round != -1:
        _fail("战前盘面或配方已改变，已停止自动。")
        return
    if auto_play and current.get("round", game.curRound) == game.curRound:
        if launcher.retire_preview(self):
            return
        _cancel()
        next_step = 0
        settle = OS.get_ticks_msec() + 300
    else:
        _fail(STALE)

func _request():
    if auto_play and is_instance_valid(game.gridStorage) and game.gridStorage.visible:
        game.gridStorage.close()
        settle = OS.get_ticks_msec()+200
        return
    if not auto_play or not _read() or not cycle.shop_progress(self,current):
        return
    if room_auto_requested:
        cycle.finish_room_handoff(self)
    if layout_round != -1 and not recipes.verified(self,current):
        _fail("战前盘面或配方复核失败。")
        return
    counter += 1
    ticket = "%d-%d" % [OS.get_ticks_msec(),counter]
    launcher.request(self)

func _valid(reply):
    return typeof(reply) == TYPE_DICTIONARY and reply.get("schema") == "bpb.action.v1" and reply.get("layout_schema") == LAYOUT_SCHEMA and reply.get("request_id") == ticket and typeof(reply.get("actions")) == TYPE_ARRAY and typeof(reply.get("advice")) == TYPE_STRING and reply.advice.length() <= 800 and not reply.advice.strip_edges().empty()

func _cancel():
    if launcher.waiting:
        launcher.end()
    pending_since = 0
    ticket = ""
    signature = ""
    choices = []
    frames.clear()

func _fail(message):
    _close()
    run.hint_tooltip = message
    push_warning("AI 辅助：" + message)

func _menu_closed():
    # Only an observed same-room native boundary may close transient UI
    # without erasing explicit Auto. Normal mode unchanged.
    if room_auto_requested and cycle.room_boundary(self):
        cycle.pause_room(self)
        _sync_strip()
        return
    _close()

func _close(pause_shop = false):
    room_auto_requested = false
    if not is_instance_valid(popup):
        return
    _stop(pause_shop)
    _cancel()
    _sync_strip()

func _panel():
    if not is_instance_valid(weight_panel):
        weight_panel = preload("res://mods/ai_assist/weight_panel.gd").new()
        add_child(weight_panel)
        weight_panel.setup(self)

func bpb_configure():
    if not active or not _install():
        return false
    _close()
    _panel()
    weight_panel.open()
    return true


func bpb_can_unload():
    return not auto_play and not room_auto_requested and launcher.closing.empty() and (not is_instance_valid(weight_panel) or not weight_panel.store.busy)


func bpb_unload():
    if not bpb_can_unload():
        return false
    if is_instance_valid(weight_panel):
        weight_panel.modal.hide()
        weight_panel.queue_free()
    active = false
    set_process(false)
    set_process_input(false)
    game.disconnect("menu_close", self, "_menu_closed")
    _close()
    return true
