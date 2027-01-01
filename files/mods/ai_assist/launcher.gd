extends "res://mods/ai_assist/merchant_journal.gd"
# 只与本次启动的进程交换文件。会话名不可复用，盘面和回执各最多一份。
const MANIFEST_SHA = "__BPB_MANIFEST_SHA__"
const ENGINE_SHA = "__BPB_ENGINE_SHA__"
const DEFAULT_SHA = "6b3a21b39f85bc9aaf7e77c84272b7d4784bcb4b5fa3ff9125c45fb12ffc20ca"
const CONFIG = "user://bpb_ai_provider.json"
const IPC = "user://bpb_ai_ipc"
var root = OS.get_executable_path().get_base_dir().plus_file("bpb_ai")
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
func stale(host):
    if known_shop(host) or recovering:
        host._fail("本轮商店快照无法安全恢复，已停止自动，避免重复收包或交易。")
        return
    waiting=false
    host._stale()
func snapshot_status(host):
    return checkpoint.snapshot_status(host,false)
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
        retire_unexecuted(host)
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
        verified_stage(host)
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
        if status=="pending":
            return
        if status=="changed":
            stale(host)
            return
        # A cooldown may expire after the last replayed preview. Retire
        # that ticket explicitly, keeping the completed prefix in the worker.
        if recovering and replay<0 and not journal.empty() and not journal.back().complete and journal.back().state!=host.signature:
            context="merchant_refresh.v1"
            previous_id=last_ticket
            retire_unexecuted(host)
        # request() can precede this send by multiple frames. snapshot_status
        # verified unchanged inventory and offers, but the masks may now differ.
        if replay<0 and not journal.empty() and journal.back().complete:
            journal.back().after=host.signature.sha256_text()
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
    if status=="pending":
        return
    waiting=false
    if Directory.new().remove(path)!=OK:
        host._fail("读取本机决策后清理失败。")
        return
    if status=="changed":
        stale(host)
        return
    if replay >= 0:
        if not replay_matches(response):
            host._fail("购物记录与模型决策不一致，已停止自动。")
            return
        last_ticket=host.ticket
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
        if not finishing and (response.get("phase")!="shop" or response.actions.empty()):
            stale(host)
            return
        if not finishing:
            merchant_epoch=epoch(host)
            context="merchant_refresh.v1"
            previous_id=host.ticket
            retire_unexecuted(host)
        host.counter+=1
        host.ticket="%d-%d"%[now,host.counter]
        sent=false
        waiting=true
        next_poll=0
        return
    if recovering and response.get("phase")=="shop" and response.has("merchant"):
        if typeof(response.merchant)!=TYPE_DICTIONARY or response.merchant.get("verified_actions")!=confirmed:
            host._fail("已确认的购物步数不一致，未执行新操作。")
            return
    last_ticket=host.ticket
    last_action=response.actions.duplicate(true)
    host.ticket = ""
    recovering = false
    host._offer(response.actions,response)
    if host.auto_play:
        remember(host,response)
