extends Node
signal changed(message)
signal progress(title, value, total)
const Download = preload("res://mods/ai_assist/weight_download.gd")
const UPGRADED = "旧组件已替换，新版已生效。个人权重已保留。"
const SIZE = 455612
const RELIC_SHA = "86ec9cda4a4a71d4898994084ea04458597dd5f87a86c2632c1e1753413a45ad"
const LIBRARY = "user://bpb_ai_weights"
const INBOX = "user://bpb_ai_inbox"
const REMOVED = "user://bpb_ai_removed_114"
const NAMES = "user://bpb_ai_weight_names.cfg"
var prepared = false
var last_message = ""
var migrating = false
var labels = ConfigFile.new()
var pending_name = ""
var launcher
var installed = false
var runtime = preload("res://mods/ai_assist/runtime_install.gd").new()
var catalog = {}
var catalog_fresh = false
var local = {}
var current = ""
var problem = ""
var busy = false
var download = Download.new()
var action = ""
var digest = ""
var token = ""
var deadline = 0
var poll_at = 0
func hexadecimal(value, length = 64):
    if typeof(value) != TYPE_STRING or value.length() != length:
        return false
    for c in value:
        if not c in "0123456789abcdef":
            return false
    return true
func clean(value, length):
    if typeof(value) != TYPE_STRING or value.strip_edges().empty() or value.length() > length:
        return false
    for i in range(value.length()):
        var code = value.ord_at(i)
        if code < 32 or code == 127 or (code >= 0x2028 and code <= 0x202e) or (code >= 0x2066 and code <= 0x2069):
            return false
    return true


# 官方发布名来自同一目录；旧两份随包/天梯权重仍按真实摘要识别。
func display_name(sha, imported = ""):
    if catalog.has(sha) and catalog[sha].get("origin") == "official":
        return catalog[sha].name
    if sha == launcher.DEFAULT_SHA:
        return "3w局收割者随机开"
    if sha == RELIC_SHA:
        return "收割者遗物箱开"
    if sha == "":
        return "未选择权重"
    if imported != "":
        return imported
    if catalog.has(sha):
        var info = catalog[sha]
        return info.name + " · " + info.version
    var saved = labels.get_value("labels",sha,"")
    if clean(saved,164):
        return saved
    return "本地权重 · " + sha.left(12)
func decode(doc):
    if typeof(doc) != TYPE_DICTIONARY or doc.size() != 2 or not doc.get("schema") in ["bpb.weights.v1","bpb.weights.v2"]:
        return null
    if typeof(doc.get("weights")) != TYPE_ARRAY or doc.weights.size() > 1024:
        return null
    var v2 = doc.schema == "bpb.weights.v2"
    var entries = {}
    for row in doc.weights:
        if typeof(row) != TYPE_DICTIONARY or row.size() != (7 if v2 else 6) or not row.has("bot_id"):
            return null
        if not clean(row.get("name"), 96) or not clean(row.get("version"), 64):
            return null
        if row.get("bytes") != SIZE or not hexadecimal(row.get("sha256")) or not download.release(row.get("url")):
            return null
        var origin = row.get("origin") if v2 else "ladder"
        var id = row.bot_id
        if origin == "official":
            var prefix = "https://github.com/denmouv/bpb_ai_weights/releases/download/v" + row.version + "/"
            if id != null or not row.url.begins_with(prefix):
                return null
        elif origin == "ladder":
            if not typeof(id) in [TYPE_INT,TYPE_REAL] or not (id > 0 and id <= 9007199254740991 and int(id) == id):
                return null
        else:
            return null
        if entries.has(row.sha256):
            if v2 and entries[row.sha256] != row:
                return null
        else:
            entries[row.sha256] = row
    return entries
func scan():
    local.clear()
    installed = launcher.check_install() == ""
    problem = launcher.configure()
    current = launcher.expected
    if File.new().file_exists(NAMES) and labels.load(NAMES) != OK:
        push_warning("AI 辅助：无法读取权重名称。")
    var dir = Directory.new()
    if not dir.dir_exists(LIBRARY):
        return
    if dir.open(LIBRARY) != OK or dir.list_dir_begin(true, true) != OK:
        problem = "无法读取本机权重目录。"
        return
    var name = dir.get_next()
    while name != "":
        var sha = name.get_basename()
        if not dir.current_is_dir() and hexadecimal(sha) and name == sha + ".npz":
            var file = File.new()
            var size = -1
            if file.open(LIBRARY.plus_file(name), File.READ) == OK:
                size = file.get_len()
                file.close()
            local[sha] = size
        name = dir.get_next()
    dir.list_dir_end()

func prepare(force = false):
    if busy:
        return
    scan()
    last_message = ""
    prepared = false
    if launcher.disabled and not force:
        finish("AI 已停用，请明确选择本地权重。")
        return
    if not installed:
        if not force and File.new().file_exists(REMOVED):
            finish("组件已清理。")
            return
        runtime.start(self,"install")
    elif launcher.legacy:
        busy = true
        migrating = true
        launch("use" if local.has(launcher.DEFAULT_SHA) else "restore",launcher.DEFAULT_SHA)
    elif not selected_valid():
        finish("请在本地列表选择可用的权重。")
    else:
        prepared = true
        emit_signal("changed","")

func selected_valid():
    return installed and current != "" and local.get(current) == SIZE and File.new().get_sha256(LIBRARY.plus_file(current+".npz")) == current
func fetch(sha = ""):
    if busy:
        return
    if sha != "" and (not hexadecimal(sha) or not catalog_fresh or not catalog.has(sha) or local.has(sha)):
        emit_signal("changed", "请先成功刷新目录，再下载未安装的权重。")
        return
    if sha == launcher.DEFAULT_SHA:
        choose("restore",sha)
        return
    digest = sha
    if sha == "":
        catalog_fresh = false
    busy = true
    emit_signal("changed", "正在刷新权重目录…" if sha == "" else "正在从 GitHub 下载「%s」…" % display_name(sha))
    download.begin(self, "" if sha == "" else catalog[sha].url)
func received(body):
    if digest == "":
        var parsed = JSON.parse(body.get_string_from_utf8())
        var entries = decode(parsed.result) if parsed.error == OK else null
        if entries == null:
            finish("权重目录格式错误，未载入。")
            return
        catalog = entries
        catalog_fresh = true
        var note = "（官方发行暂未更新）" if download.official_state in ["stale","unavailable"] else ""
        finish("权重目录共 %d 份。%s" % [entries.size(),note])
        return
    if body.size() != SIZE or not catalog.has(digest) or body.size() != catalog[digest].bytes:
        finish("下载文件与权重目录不符。")
        return
    pending_name = display_name(digest)
    launch("save", digest, body)

func import_local(path):
    if busy:
        return
    # 原生单选框返回本机绝对路径。仅把限长读取的内容交给工具，不传源路径。
    path = path.replace("\\","/") if typeof(path) == TYPE_STRING else ""
    if (path.length() < 8 or not path.left(1).to_lower() in "abcdefghijklmnopqrstuvwxyz"
        or path.substr(1,2) != ":/" or path.find(":",2) != -1 or path.get_extension().to_lower() != "npz"):
        emit_signal("changed", "请选择本机磁盘上的单个 .npz 文件。")
        return
    var source = File.new()
    if source.open(path, File.READ) != OK:
        emit_signal("changed", "无法打开所选权重，请检查文件权限。")
        return
    if source.get_len() != SIZE:
        source.close()
        emit_signal("changed", "权重大小与当前模型格式不符。")
        return
    var data = source.get_buffer(SIZE)
    source.close()
    var hash_state = HashingContext.new()
    if data.size() != SIZE or hash_state.start(HashingContext.HASH_SHA256) != OK or hash_state.update(data) != OK:
        emit_signal("changed", "无法读取权重或计算 SHA256。")
        return
    var sha = hash_state.finish().hex_encode()
    scan()
    if local.has(sha):
        emit_signal("changed", "「%s」已在本机列表中。SHA256 %s…" % [display_name(sha),sha.left(14)])
        return
    busy = true
    pending_name = display_name(sha,path.get_file().get_basename())
    launch("save",sha,data)
func choose(operation,sha):
    if busy:
        return
    scan()
    if operation in ["use","delete","disable-and-delete"]:
        if not hexadecimal(sha) or not local.has(sha):
            emit_signal("changed", "所选本地权重不存在。")
            return
        if operation == "disable-and-delete" and sha != current:
            emit_signal("changed", "当前选择已变，请重新确认。")
            return
        if sha == current and operation != "disable-and-delete":
            emit_signal("changed", "所选权重正在使用，请确认停用并删除。")
            return
        if operation == "delete" and current == "" and not launcher.disabled:
            emit_signal("changed", "当前选择未知，请先使用一份有效权重。")
            return
        if operation == "use" and local[sha] != SIZE:
            emit_signal("changed", "权重大小异常，不能使用。")
            return
    elif operation != "restore" or sha != launcher.DEFAULT_SHA or local.has(sha):
        emit_signal("changed", "无效的权重操作。")
        return
    busy = true
    launch(operation, sha)
func launch(operation, sha, body = null):
    if not busy or not hexadecimal(sha) or not operation in ["use","save","delete","restore","disable-and-delete"]:
        finish("无效的本机工具请求。")
        return
    action = operation
    digest = sha
    var issue = launcher.check_install()
    if issue != "":
        finish(issue)
        return
    var file = File.new()
    var folder = Directory.new()
    if not folder.dir_exists(INBOX) and folder.make_dir_recursive(INBOX) != OK:
        finish("无法建立权重暂存目录。")
        return
    var nonce = Crypto.new().generate_random_bytes(16).hex_encode()
    var path = INBOX.plus_file(nonce)
    if not hexadecimal(nonce, 32) or file.file_exists(path+".npz") or file.file_exists(path+".json"):
        finish("无法创建独立请求。")
        return
    token = nonce
    if operation == "save":
        if file.open(path+".npz", File.WRITE) != OK:
            finish("无法写入权重暂存文件。")
            return
        file.store_buffer(body)
        file.close()
        if file.get_sha256(path+".npz") != sha:
            finish("权重摘要不符，已拒绝保存。")
            return
    var args = ["--manifest-sha", launcher.MANIFEST_SHA, "--action", operation, "--digest", sha, "--request", nonce]
    if OS.execute(launcher.engine(), args, false) <= 0:
        finish("无法启动本机权重校验工具。")
        return
    poll_at = OS.get_ticks_msec() + 120
    deadline = poll_at + 120000
    emit_signal("changed", "本机工具正在处理，请稍候…")

func _process(_delta):
    if download.client != null:
        download.poll(self)
        return
    if token.empty():
        return
    var now = OS.get_ticks_msec()
    if runtime.cleanup_at > 0:
        if now >= runtime.cleanup_at:
            finish(runtime.cleanup_message)
        return
    if runtime.copying:
        runtime.next_chunk(self)
        return
    if now < poll_at:
        return
    poll_at = now + 150
    var path = INBOX.plus_file(("runtime-" if action in ["install","remove"] else "") + token + ".json")
    var file = File.new()
    if not file.file_exists(path):
        if now >= deadline:
            finish("工具回执超时，结果未知。请重新打开设置确认。")
        return
    if file.open(path, File.READ) != OK:
        if now >= deadline:
            finish("无法读取本次工具回执。")
        return
    if file.get_len() > 8192:
        file.close()
        finish("无法读取本次工具回执。")
        return
    var data = file.get_as_text()
    file.close()
    var parsed = JSON.parse(data)
    var doc = parsed.result
    if parsed.error != OK or typeof(doc) != TYPE_DICTIONARY or doc.size() != 2 or typeof(doc.get("ok")) != TYPE_BOOL or typeof(doc.get("message")) != TYPE_STRING:
        finish("工具回执格式异常，请检查当前选择。")
        return
    if not doc.ok:
        scan()
        var note = "AI 已停用；删除未完成，可在本地重试。" if action == "disable-and-delete" and launcher.disabled else ""
        finish(note+"操作失败。"+doc.message.left(160))
        return
    scan()
    if action == "install":
        prepared = selected_valid()
        if installed and (prepared or launcher.disabled) and file.file_exists(REMOVED):
            Directory.new().remove(REMOVED)
        if installed and launcher.disabled:
            finish("组件已准备，AI 保持停用，请明确选择本地权重。")
            return
        var ready = UPGRADED if doc.message==UPGRADED else "模型已就绪。"
        finish(ready if prepared else "准备失败，请检查权重或重试。")
    elif action == "remove":
        if installed:
            finish("组件仍在使用，请重启游戏再清理。")
            return
        if file.open(REMOVED, File.WRITE) != OK:
            finish("已清理，但无法记录状态。")
            return
        file.close()
        prepared = false
        finish("组件已清理，保留个人权重和设置。")
    elif action in ["save","restore"]:
        if local.get(digest) != SIZE or file.get_sha256(LIBRARY.plus_file(digest+".npz")) != digest:
            finish("权重校验失败。")
            return
        if migrating:
            discard_receipt()
            launch("use",launcher.DEFAULT_SHA)
            return
        if clean(pending_name,164):
            labels.set_value("labels",digest,pending_name)
            if labels.save(NAMES) != OK:
                push_warning("AI 辅助：无法保存权重名称。")
        finish("已保存「%s」，点击「使用」即可切换。" % display_name(digest))
    elif action in ["delete","disable-and-delete"]:
        if local.has(digest) or (action == "disable-and-delete" and not launcher.disabled):
            finish("无法核实删除结果。")
            return
        if labels.has_section_key("labels",digest):
            labels.erase_section_key("labels",digest)
            if labels.save(NAMES) != OK:
                finish("本地权重已删除，但名称记录更新失败。")
                return
        finish("AI 已停用，已删除本地权重。" if action == "disable-and-delete" else "已删除本地权重。")
    else:
        prepared = current == digest and selected_valid()
        finish("已更新当前权重。" if prepared else "当前权重与选择不符。")

func discard_receipt():
    var dir = Directory.new()
    for ext in [".npz",".json"]:
        var path = INBOX.plus_file(token + ext)
        if dir.file_exists(path) and dir.remove(path) != OK:
            push_warning("AI 辅助：暂存文件清理失败。")
    token = ""

func finish(message):
    download.close()
    if action in ["install","remove"]:
        message = runtime.cleanup(self, message)
        if message == "":
            return
    elif hexadecimal(token, 32):
        discard_receipt()
    if message.begins_with(UPGRADED) and message!=UPGRADED:
        message = "组件已就绪，但暂存文件未能清理。"
    migrating = false
    pending_name = ""
    last_message = message
    token = ""
    busy = false
    action = ""
    digest = ""
    scan()
    if launcher.disabled:
        prepared = false
    emit_signal("changed", message)
