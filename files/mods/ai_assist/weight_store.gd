extends Node
signal changed(message)
signal progress(title, value, total)
const Download = preload("res://mods/ai_assist/weight_download.gd")
const SIZE = 455612
const LIBRARY = "user://bpb_ai_weights"
const INBOX = "user://bpb_ai_inbox"
const ZERO = "0000000000000000000000000000000000000000000000000000000000000000"
var launcher
var installed = false
var runtime = preload("res://mods/ai_assist/runtime_install.gd").new()
var catalog = {}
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


func decode(doc):
    if typeof(doc) != TYPE_DICTIONARY or doc.size() != 2 or doc.get("schema") != "bpb.weights.v1":
        return null
    if typeof(doc.get("weights")) != TYPE_ARRAY or doc.weights.size() > 1024:
        return null
    var entries = {}
    for row in doc.weights:
        if typeof(row) != TYPE_DICTIONARY or row.size() != 6:
            return null
        var id = row.get("bot_id")
        if not typeof(id) in [TYPE_INT,TYPE_REAL] or not (id > 0 and id <= 9007199254740991 and int(id) == id):
            return null
        if not clean(row.get("name"), 96) or not clean(row.get("version"), 64):
            return null
        if row.get("bytes") != SIZE or not hexadecimal(row.get("sha256")) or not download.release(row.get("url")):
            return null
        if not entries.has(row.sha256):
            entries[row.sha256] = row
    return entries


func scan():
    local.clear()
    installed = launcher.check_install() == ""
    problem = launcher.configure()
    current = "" if problem != "" else (launcher.expected if launcher.kind == "npz" else launcher.kind)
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


func fetch(sha = ""):
    if busy:
        return
    if sha != "" and (not hexadecimal(sha) or not catalog.has(sha) or local.has(sha)):
        emit_signal("changed", "只允许下载已审核的未安装权重。")
        return
    digest = sha
    if sha == "":
        catalog.clear()
    busy = true
    emit_signal("changed", "正在获取已审核的天梯权重…" if sha == "" else "正在从 GitHub 下载权重…")
    download.begin(self, "" if sha == "" else catalog[sha].url)


func received(body):
    if digest == "":
        var parsed = JSON.parse(body.get_string_from_utf8())
        var entries = decode(parsed.result) if parsed.error == OK else null
        if entries == null:
            finish("权重目录格式错误，未载入。")
            return
        catalog = entries
        finish("天梯已审核权重共 %d 份。" % entries.size())
        return
    if body.size() != SIZE or not catalog.has(digest) or body.size() != catalog[digest].bytes:
        finish("下载大小与审核目录不符。")
        return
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
        emit_signal("changed", "权重大小应为 455,612 字节。")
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
        emit_signal("changed", "该权重已在本机列表中。SHA256 " + sha.left(14) + "…")
        return
    busy = true
    launch("save",sha,data)


func choose(operation, sha = ZERO):
    if busy:
        return
    scan()
    if not installed and operation == "http" and sha == ZERO:
        finish("已选择本机 HTTP。请先启动本机服务，再点击自动。" if launcher.choose_http() else "无法保存本机 HTTP 配置。")
        return
    if operation in ["use", "delete"]:
        if not hexadecimal(sha) or not local.has(sha) or sha == current or current == "":
            emit_signal("changed", "本机权重不存在、正在使用或当前配置未知。")
            return
        if operation == "use" and local[sha] != SIZE:
            emit_signal("changed", "权重大小异常，不能使用。")
            return
    elif not operation in ["builtin","http"] or sha != ZERO:
        emit_signal("changed", "未知的权重操作。")
        return
    busy = true
    launch(operation, sha)


func launch(operation, sha, body = null):
    if not busy or not hexadecimal(sha) or not operation in ["use","save","delete","http","builtin"]:
        finish("无效的本机工具请求。")
        return
    action = operation
    digest = sha
    var issue = launcher.check_install()
    if issue != "":
        finish(issue)
        return
    var native = launcher.root.plus_file("core/p3.exe")
    var file = File.new()
    if not file.file_exists(native) or file.get_sha256(native) != "b4a2ade8a3ecae7743fd50221db9f072307147f111fbbbc745b35499aa32e8d6":
        finish("权重工具缺失，请重新安装 AI 辅助。")
        return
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
    var args = ["--manifest-sha", launcher.sha, "--action", operation, "--digest", sha, "--request", nonce]
    if OS.execute(native, args, false) <= 0:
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
    if runtime.verifying:
        runtime.verify_next(self)
        return
    if now < poll_at:
        return
    poll_at = now + 150
    var path = INBOX.plus_file(("runtime-" if action in ["runtime","uninstall"] else "") + token + ".json")
    var file = File.new()
    if not file.file_exists(path):
        if now >= deadline:
            finish("工具回执超时，结果未知。请重新打开设置确认。")
        return
    if file.open(path, File.READ) != OK:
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
        finish("操作失败。"+doc.message.left(160))
        return
    scan()
    if action == "runtime":
        finish("运行环境安装完成。可选择模型，重启游戏后生效。" if installed else "安装回执已收到，但清单校验未通过，请重新安装。")
    elif action == "uninstall":
        finish(doc.message if not installed else "仍检测到运行环境，请重启游戏后检查。")
    elif action == "save":
        if local.get(digest) != SIZE or file.get_sha256(LIBRARY.plus_file(digest+".npz")) != digest:
            finish("无法核实保存结果，请检查文件。")
            return
        finish("权重已保存。请在本机列表点击「使用」。SHA256 " + digest.left(14) + "…")
    elif action == "delete":
        finish("删除完成。" if not local.has(digest) else "无法核实删除结果。")
    elif current != (digest if action == "use" else action):
        finish("工具已返回，当前选择不符，请重新检查。")
    else:
        finish("已更新选择。请重启游戏后使用新设置。")


func finish(message):
    download.close()
    if action in ["runtime","uninstall"]:
        message = runtime.cleanup(self, message)
        if message == "":
            return
    elif hexadecimal(token, 32):
        var dir = Directory.new()
        for ext in [".npz",".json"]:
            var path = INBOX.plus_file(token + ext)
            if dir.file_exists(path) and dir.remove(path) != OK:
                message += " 暂存文件清理失败。"
    token = ""
    busy = false
    action = ""
    digest = ""
    scan()
    emit_signal("changed", message)
