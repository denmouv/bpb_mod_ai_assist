extends Reference
# 运行环境与游戏端一同制包。仅安装固定发行文件，每次请求有独立文件名。
const URL = "https://github.com/denmouv/bpb_mod_ai_assist/releases/download/v1.1.3/BPB-AI-P3-1.1.3-Runtime.exe"
const SHA = "86e82fdd06bf0078ed5f2a9ec83731813f086db760c196e0ca4dd52d733fd08d"
var size = int("14012928")
const CLEAN_SHA = "c009b60e20abf1468752bc7b7afd00c1cab194dc7cb3bde63ae6998adc6b7b6c"
var output = File.new()
var hash_state
var file_path = ""
var verifying = false
var cleanup_at = 0
var cleanup_until = 0
var cleanup_message = ""


func start(store):
    if store.busy or store.installed:
        return
    if size <= 0 or not store.hexadecimal(SHA):
        store.finish("安装程序信息无效，请重新安装插件。")
        return
    var dir = Directory.new()
    if not dir.dir_exists(store.INBOX) and dir.make_dir_recursive(store.INBOX) != OK:
        store.finish("无法建立安装暂存目录。")
        return
    var nonce = Crypto.new().generate_random_bytes(16).hex_encode()
    var prefix = store.INBOX.plus_file("runtime-" + nonce)
    if not store.hexadecimal(nonce,32) or output.file_exists(prefix+".exe") or output.file_exists(prefix+".json"):
        store.finish("无法创建独立的运行环境安装请求。")
        return
    if output.open(prefix+".exe",File.WRITE) != OK:
        store.finish("无法写入运行环境暂存文件。")
        return
    file_path = prefix+".exe"
    store.action = "runtime"
    store.token = nonce
    store.busy = true
    store.emit_signal("changed","正在连接 GitHub…")
    store.download.begin(store, URL)


func append(store, chunk, count):
    output.store_buffer(chunk)
    if output.get_error() != OK or output.get_position() != count:
        store.finish("写入安装文件失败，请检查磁盘空间。")
        return false
    store.emit_signal("progress","正在下载运行环境",count,size)
    return true


func verify(store):
    # 从磁盘分帧复读校验，避免将安装包整体加载至内存。
    output.close()
    hash_state = HashingContext.new()
    if output.open(file_path, File.READ) != OK or output.get_len() != size or hash_state.start(HashingContext.HASH_SHA256) != OK:
        store.finish("运行环境文件长度或可读性异常，请重新下载。")
        return
    verifying = true
    store.deadline = OS.get_ticks_msec() + 180000


func verify_next(store):
    var length = min(1048576, size - output.get_position())
    var block = output.get_buffer(length)
    if block.size() != length or hash_state.update(block) != OK or OS.get_ticks_msec() > store.deadline:
        store.finish("读取安装文件失败或校验超时。")
        return
    store.emit_signal("progress","正在核验 SHA256",output.get_position(),size)
    if output.get_position() < size:
        return
    verifying = false
    if output.get_len() != size or hash_state.finish().hex_encode() != SHA:
        store.finish("运行环境 SHA256 与发行版不符，已拒绝启动。")
        return
    output.close()
    var path = ProjectSettings.globalize_path(file_path)
    var args = ["--game",OS.get_executable_path().get_base_dir(),"--request",store.token]
    if OS.execute(path, args, false) <= 0:
        store.finish("未能启动安装程序，请检查系统提示后重试。")
        return
    store.poll_at = OS.get_ticks_msec() + 500
    store.deadline = store.poll_at + 600000
    store.emit_signal("changed","正在后台安装运行环境，请保持游戏开启。")


func cleanup(store, message):
    if output.is_open():
        output.close()
    verifying = false
    hash_state = null
    var now = OS.get_ticks_msec()
    if cleanup_until == 0:
        cleanup_until = now + 6000
    var dir = Directory.new()
    # Windows 可能在收到回执后短时间内仍锁定正在退出的安装程序。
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

func remove_environment(store):
    if store.busy or not store.installed:
        return
    var dir = Directory.new()
    var file = File.new()
    var source = store.launcher.root.plus_file("core/remove.exe")
    if not store.hexadecimal(CLEAN_SHA) or not file.file_exists(source) or file.get_sha256(source) != CLEAN_SHA:
        store.finish("无法验证卸载工具，已取消。")
        return
    if not dir.dir_exists(store.INBOX) and dir.make_dir_recursive(store.INBOX) != OK:
        store.finish("无法打开工具暂存目录。")
        return
    var nonce = Crypto.new().generate_random_bytes(16).hex_encode()
    var prefix = store.INBOX.plus_file("runtime-" + nonce)
    if not store.hexadecimal(nonce,32) or file.file_exists(prefix+".exe") or file.file_exists(prefix+".json"):
        store.finish("无法建立卸载请求。")
        return
    file_path = prefix+".exe"
    store.busy = true
    store.action = "uninstall"
    store.token = nonce
    if dir.copy(source,file_path) != OK or file.get_sha256(file_path) != CLEAN_SHA:
        store.finish("无法核验卸载程序副本。")
        return
    var args = ["--game",OS.get_executable_path().get_base_dir(),"--request",store.token]
    if OS.execute(ProjectSettings.globalize_path(file_path),args,false) <= 0:
        store.finish("卸载程序未启动。")
        return
    store.poll_at = OS.get_ticks_msec() + 300
    store.deadline = store.poll_at + 120000
    store.emit_signal("changed","正在卸载，请保持游戏开启。")
