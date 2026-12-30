extends Reference
# 每次操作只展开随插件核验的一个组件，不从网络取得可执行程序。
const SOURCE = "res://mods/ai_assist/p3-runtime.bin"
const SHA = "__BPB_RUNTIME_SHA__"
var size = int("__BPB_RUNTIME_BYTES__")
var source = File.new()
var output = File.new()
var file_path = ""
var copying = false
var cleanup_at = 0
var cleanup_until = 0
var cleanup_message = ""


func start(store, operation):
    if store.busy or not operation in ["install","remove"]:
        return
    store.prepared = false
    if not store.hexadecimal(SHA) or size <= 0 or size > 16777216 or source.open(SOURCE, File.READ) != OK:
        store.finish("组件缺失，请重新安装 AI 辅助。")
        return
    if source.get_len() != size or source.get_sha256(SOURCE) != SHA:
        source.close()
        store.finish("组件大小或摘要不符，已停止。")
        return
    var dir = Directory.new()
    if not dir.dir_exists(store.INBOX) and dir.make_dir_recursive(store.INBOX) != OK:
        source.close()
        store.finish("无法建立组件暂存目录。")
        return
    var token = Crypto.new().generate_random_bytes(16).hex_encode()
    var prefix = store.INBOX.plus_file("runtime-" + token)
    if not store.hexadecimal(token,32) or output.file_exists(prefix+".exe") or output.file_exists(prefix+".json"):
        source.close()
        store.finish("无法创建组件请求。")
        return
    if output.open(prefix+".exe",File.WRITE) != OK:
        source.close()
        store.finish("无法写入组件文件。")
        return
    file_path = prefix+".exe"
    store.action = operation
    store.token = token
    store.busy = true
    copying = true
    store.deadline = OS.get_ticks_msec()+120000
    store.emit_signal("changed","正在准备组件…" if operation == "install" else "正在开始清理…")


func next_chunk(store):
    var length = min(524288,size - output.get_position())
    var data = source.get_buffer(length)
    if data.size() != length or OS.get_ticks_msec() > store.deadline:
        store.finish("读取组件失败或超时。")
        return
    output.store_buffer(data)
    if output.get_error() != OK or output.get_position() != source.get_position():
        store.finish("无法写入组件，请检查磁盘空间。")
        return
    store.emit_signal("progress","正在核验组件",output.get_position(),size)
    if output.get_position() < size:
        return
    copying = false
    source.close()
    output.close()
    if output.get_sha256(file_path) != SHA:
        store.finish("展开后组件校验失败，已拒绝启动。")
        return
    var path = ProjectSettings.globalize_path(file_path)
    var args = ["--game",OS.get_executable_path().get_base_dir(),"--request",store.token,"--action",store.action]
    if OS.execute(path,args,false) <= 0:
        store.finish("未能启动组件，请检查系统提示。")
        return
    store.poll_at = OS.get_ticks_msec() + 300
    store.deadline = store.poll_at + 600000
    store.emit_signal("changed","正在准备模型，请保持游戏开启。" if store.action == "install" else "正在清理组件，请保持游戏开启。")


func cleanup(store, message):
    if source.is_open():
        source.close()
    if output.is_open():
        output.close()
    copying = false
    var now = OS.get_ticks_msec()
    if cleanup_until == 0:
        cleanup_until = now + 6000
    var dir = Directory.new()
    # Windows 在收到回执时仍可能短暂锁定进程文件。
    for path in [file_path, file_path.get_basename()+".json"]:
        if dir.file_exists(path) and dir.remove(path) != OK:
            if now < cleanup_until:
                cleanup_at = now + 250
                cleanup_message = message
                return ""
            message += " 暂存文件未能清理。"
    file_path = ""
    cleanup_at = 0
    cleanup_until = 0
    cleanup_message = ""
    return message
