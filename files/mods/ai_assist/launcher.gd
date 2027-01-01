extends Reference
# 只与本次启动的进程交换文件。会话名不可复用，盘面和回执各最多一份。
const MANIFEST_SHA = "__BPB_MANIFEST_SHA__"
const ENGINE_SHA = "__BPB_ENGINE_SHA__"
const DEFAULT_SHA = "6b3a21b39f85bc9aaf7e77c84272b7d4784bcb4b5fa3ff9125c45fb12ffc20ca"
const CONFIG = "user://bpb_ai_provider.json"
const IPC = "user://bpb_ai_ipc"
var root = OS.get_executable_path().get_base_dir().plus_file("bpb_ai")
var expected = ""
var legacy = false
var disabled = false
var session = ""
var ready = false
var waiting = false
var sent = false
var deadline = 0
var next_poll = 0
var lifetime=preload("res://mods/ai_assist/worker_lifetime.gd").new()
var closing=lifetime.closing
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
    journal.clear()
    journal_bytes = 0
    paused_at = ""
    paused_model = ""
    replay = -1
    over_limit = false
    recovering = false
    paused_objects.clear()
    paused_revision=-1
    journal_context=""
func epoch(host):
    return [host.game.curRound,host.game.curClass,host.game.curLoadout,host.game.curMode,host.game.PLAYER.get_instance_id()]
func observe(host):
    checkpoint.observe_launcher(host,self)
func known_shop(host):
    return not merchant_epoch.empty() and merchant_epoch==epoch(host) and host.game.state==host.game.State.Shop
func complete(host,before):
    preview_pending=false
    var completed_ticket=last_ticket
    checkpoint.completed(host,before,last_action,completed_ticket)
    last_ticket=""
    last_action=[]
    if journal.empty() or over_limit:return
    if completed_ticket=="" or journal.back().get("ticket")!=completed_ticket or journal.back().complete or host.cycle.progress_key(JSON.parse(journal.back().state).result)!=host.cycle.progress_key(before):
        forget()
    else:
        journal.back().complete=true
func seal_after(state):
    if not journal.empty() and journal.back().complete and journal.back().after=="":
        journal.back().after=JSON.print(state).sha256_text()
func interrupt(host,pause_shop):
    var idle=host.sequence.queue.empty() and host.sequence.hand==null and host.mounts.pending==null and host.recipes.pending==null and host.arrangement==null
    if known_shop(host):
        if not idle:
            checkpoint.interrupt_partial()
        elif host.auto_play:
            if not checkpoint.save(host,host._snapshot(),"pause"):
                checkpoint.mark_gap()
    if idle and pause_shop and host.auto_play and not journal.empty() and not over_limit and host.layout_round==-1 and not host.cycle.waiting:
        var state=host._snapshot()
        var stable=not state.empty() and not host.capture_pending and state.round==journal[0].round
        var finished=journal.back().complete and host.cycle.progress_pending!=""
        if stable and (host._unchanged() or finished):
            if finished:
                seal_after(state)
            paused_at=JSON.print(state).sha256_text()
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
        if state.empty() or host.capture_pending or paused_revision!=checkpoint.revision or paused_at!=JSON.print(state).sha256_text() or paused_objects!=host._identity():
            forget()
func stale(host):
    if known_shop(host) or recovering:
        host._fail("本轮商店快照无法安全恢复，已停止自动，避免重复收包或交易。")
        return
    waiting=false
    host._stale()
func remember(host,response):
    if response.phase!="shop" or response.actions[0].type=="store_all":
        if response.phase!="layout":
            forget()
        return
    merchant_epoch=epoch(host)
    checkpoint.save(host,host.current,"ai")
    var state=host.signature
    if over_limit:return
    if not journal.empty() and journal.back().state==state and not journal.back().complete and journal.back().action==JSON.print(response.actions):
        journal.back().ticket=last_ticket
        return
    if not journal.empty() and (not journal.back().complete or journal.back().after!=state.sha256_text()):
        forget()
        over_limit=true # no truncated history replays
    journal_bytes+=state.to_utf8().size()
    if over_limit or journal.size()>=128 or journal_bytes>4194304:
        forget()
        over_limit=true
        host.run.hint_tooltip="本轮记录不可完整重放，恢复时不重复入店。"
        return
    journal.append({"state":state,"round":host.current.round,"action":JSON.print(response.actions),"complete":false,"after":"","ticket":last_ticket})
func begin_request(host):
    context=""
    previous_id=""
    last_ticket=""
    if known_shop(host):
        checkpoint.save(host,host.current,"manual")
    if paused_at!="" and paused_revision==checkpoint.revision and paused_model==expected and paused_at==host.signature.sha256_text() and paused_objects==host.objects and not journal.empty():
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
func snapshot_status(host):
    return checkpoint.snapshot_status(host,recovering)
func expired(host,now):
    return checkpoint.expired(host,now,waiting,preview_pending,deadline)
func retire_preview(host):
    if not known_shop(host):
        return false
    var status=snapshot_status(host)
    if status=="pending":
        preview_pending=true
        host.next_step=OS.get_ticks_msec()+150
        return true
    preview_pending=false
    if status=="same":return true
    if recovering or host.phase!="shop" or host.choices.empty() or last_ticket=="" or status=="changed":
        host._fail("盘面实际变化或操作未确认，已停止自动，不重复入店。")
        return true
    if host.choices[0].type!="store_all":
        context="merchant_refresh.v1"
        previous_id=last_ticket
        forget() # retired proposal cannot be replayed as if executed
        over_limit=true
    host._request()
    return true
func engine():
    return root.plus_file("core/p3.exe")
func check_install():
    var file = File.new()
    var manifest = root.plus_file("core/release.json")
    if not file.file_exists(manifest) or file.get_sha256(manifest) != MANIFEST_SHA:
        return "需要准备运行组件。"
    if not file.file_exists(engine()) or file.get_sha256(engine()) != ENGINE_SHA:
        return "运行程序缺失或校验失败。"
    return ""
func configure():
    expected = ""
    legacy = false
    disabled = false
    var file = File.new()
    if not file.file_exists(CONFIG):
        legacy = not Directory.new().dir_exists(CONFIG)
        return "请选择本地权重。"
    if file.open(CONFIG, File.READ) != OK or file.get_len() > 1024:
        return "无法读取当前权重设置。"
    var parsed = JSON.parse(file.get_as_text())
    file.close()
    if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
        return "权重设置格式错误。"
    var config = parsed.result
    if config.size() == 1 and config.get("kind") == "disabled":
        disabled = true
        return "AI 已停用，请明确选择本地权重。"
    if config.size() == 1 and config.get("kind") in ["http","builtin"]:
        legacy = true
        return "请选择本地权重。"
    if config.get("kind") != "npz" or config.size() != 2 or typeof(config.get("sha256")) != TYPE_STRING or config.sha256.length() != 64:
        return "请重新选择本地权重。"
    for c in config.sha256:
        if not c in "0123456789abcdef":
            return "权重摘要格式无效。"
    expected = config.sha256
    return ""
func matches(reply):
    if typeof(reply) != TYPE_DICTIONARY or typeof(reply.get("ok")) != TYPE_BOOL or not reply.ok or reply.get("sha256") != expected:
        return false
    if expected == DEFAULT_SHA:
        return reply.get("model") == "A2A-P3" and reply.get("generation") == 432
    return reply.get("model") == "A2A-P3-custom" and reply.get("generation") == 0
func start():
    var problem = check_install()
    if problem!="":return problem
    problem = configure()
    if problem!="":return problem
    var token = Crypto.new().generate_random_bytes(16).hex_encode()
    var folder = IPC.plus_file(token)
    if token.length() != 32 or Directory.new().dir_exists(folder) or File.new().file_exists(folder):
        return "无法生成独立会话。"
    var args = ["--manifest-sha", MANIFEST_SHA, "--parent-pid", str(OS.get_process_id()), "--session", token]
    if lifetime.launch(engine(),args)<=0:
        return "无法启动本机模型。"
    session = folder
    ready = false
    return ""
func end():
    waiting=false
    preview_pending=false
    lifetime.retire(session,ready,OS.get_ticks_msec())
    session=""
    ready=false
func maintain(now,host=null):
    lifetime.poll(now)
    if host!=null and session!="" and not lifetime.live():
        host._fail("本机模型进程意外退出，已停止自动。")
        return true
    return false
func begin_worker(host):
    var status=snapshot_status(host)
    if status=="pending":return false
    if status=="changed":
        host._fail("等待旧进程期间盘面实际变化，已停止自动。")
        return false
    var issue=start()
    if issue!="":
        host._fail(issue)
        return false
    if not begin_request(host):return false
    if not journal.empty() and journal[0].round!=host.current.round:forget()
    return true
func request(host):
    preview_pending=false
    waiting=true
    sent=false
    next_poll=0
    deadline=OS.get_ticks_msec()+90000
    if session=="":
        if closing.empty():
            if not begin_worker(host):return
        else:
            host.run.hint_tooltip="正在等待上一个模型进程退出…"
            return
    elif context!="merchant_refresh.v1":
        seal_after(host.current)
        if known_shop(host):checkpoint.save(host,host.current,"ai")
    if not journal.empty() and journal[0].round!=host.current.round:forget()
func _read(path, limit):
    var file = File.new()
    # Windows 刚完成原子替换时可能暂不可读，沿用本次请求的总期限。
    if file.open(path,File.READ) != OK:
        return null
    if file.get_len() > limit:
        return {}
    var reply = JSON.parse(file.get_as_text())
    file.close()
    if reply.error != OK or typeof(reply.result) != TYPE_DICTIONARY:
        return {}
    return reply.result
func _send(host):
    var payload = {"schema":"bpb.decision.v1","layout_schema":host.LAYOUT_SCHEMA,
        "request_id":host.ticket,"mode":"assist","state":host.current}
    if replay >= 0:
        payload.state = JSON.parse(journal[replay].state).result
    if context!="":
        payload.context=context
        if context=="merchant_refresh.v1":
            payload.previous_id=previous_id
    var raw = JSON.print(payload).to_utf8()
    var tmp = session.plus_file("request.tmp")
    var dest = session.plus_file("request.json")
    var file = File.new()
    if raw.size() > 262144 or file.file_exists(dest) or file.file_exists(tmp) or file.file_exists(session.plus_file("response.json")):
        return false
    if file.open(tmp,File.WRITE) != OK:
        return false
    file.store_buffer(raw)
    var written = file.get_position() == raw.size() and file.get_error() == OK
    file.close()
    return written and Directory.new().rename(ProjectSettings.globalize_path(tmp),ProjectSettings.globalize_path(dest)) == OK
func tick(host,now):
    if not waiting or now < next_poll:return
    next_poll = now + 20
    if expired(host,now):return
    if session=="":
        if not closing.empty():
            if lifetime.timed_out():host._fail("旧模型进程未确认退出，已停止自动。")
            return
        if not begin_worker(host):return
    if not lifetime.live():
        host._fail("本机模型进程意外退出，已停止自动。")
        return
    var file = File.new()
    if not ready:
        var health = session.plus_file("health.json")
        if not file.file_exists(health):return
        var identity = _read(health,8192)
        if identity == null:return
        if not matches(identity) or identity.get("layout_schema") != host.LAYOUT_SCHEMA or identity.get("manifest_sha") != MANIFEST_SHA:
            host._fail("模型启动失败，请检查当前权重和组件版本。")
            return
        ready = true
        host.run.hint_tooltip = ""
    if not sent:
        var status=snapshot_status(host)
        if status=="pending" or (recovering and status=="permissions"):
            return
        if status=="changed":
            stale(host)
            return
        if not _send(host):
            host._fail("无法向本机模型提交盘面。")
            return
        sent = true
        context=""
        previous_id=""
        return
    var path = session.plus_file("response.json")
    if not file.file_exists(path):return
    var response = _read(path,32768)
    if response == null:return
    if not matches(response) or not host._valid(response):
        host._fail("模型回复未通过校验，已停止自动。")
        return
    var status=snapshot_status(host)
    # Retain the actual validated response file and ticket until readback is
    # stable. Worker cannot accept another request while this response exists.
    if status=="pending" or (recovering and status=="permissions"):
        return
    waiting=false
    if Directory.new().remove(path)!=OK:
        host._fail("读取本机决策后清理失败。")
        return
    if status=="changed":
        stale(host)
        return
    if replay >= 0:
        if response.get("phase") != "shop" or JSON.print(response.actions) != journal[replay].action:
            host._fail("购物记录与模型决策不一致，已停止自动。")
            return
        replay += 1
        if replay == journal.size():
            replay = -1
        host.counter += 1
        host.ticket = "%d-%d" % [now,host.counter]
        sent = false
        waiting = true
        next_poll = 0
        return
    if status=="permissions":
        var finishing=response.get("phase")=="wait" or (response.get("phase")=="shop" and not response.actions.empty() and response.actions[0].type=="store_all")
        if recovering or (not finishing and (response.get("phase")!="shop" or response.actions.empty())):
            stale(host)
            return
        if not finishing:
            merchant_epoch=epoch(host)
            context="merchant_refresh.v1"
            previous_id=host.ticket
            forget()
            over_limit=true
        host.counter+=1
        host.ticket="%d-%d"%[now,host.counter]
        sent=false
        waiting=true
        next_poll=0
        return
    last_ticket=host.ticket
    last_action=response.actions.duplicate(true)
    host.ticket = ""
    recovering = false
    host._offer(response.actions,response)
    if host.auto_play:
        remember(host,response)
