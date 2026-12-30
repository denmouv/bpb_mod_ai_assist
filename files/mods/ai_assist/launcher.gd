extends Reference
# 启动和身份校验只使用本次制包绑定的本机核心。冷启动期间停止后重试也共享期限。
const WEIGHTS = "86ec9cda4a4a71d4898994084ea04458597dd5f87a86c2632c1e1753413a45ad"
const CONFIG = "user://bpb_ai_provider.json"
const PRECISION_FILE = "user://bpb_ai_precision.txt"
const PRECISIONS = ["fp32","int8","bf16","fp16"]
var precision = "fp32"
var kind = "builtin"
var expected = WEIGHTS
var root
var sha
var deadline = 0
var connected = false


func _init(location, manifest_sha):
    root = location
    sha = manifest_sha


func configure():
    precision = read_precision()
    var file = File.new()
    if not file.file_exists(CONFIG):
        if Directory.new().dir_exists(CONFIG):
            return "AI 配置不是文件。"
        return select({"kind":"builtin"})
    if file.open(CONFIG, File.READ) != OK or file.get_len() > 1024:
        return "无法读取 AI 配置。"
    var parsed = JSON.parse(file.get_as_text())
    file.close()
    if parsed.error != OK:
        return "AI 配置 JSON 错误。"
    return select(parsed.result)


func select(config):
    var invalid = "AI 配置无效，请重新选择模型。"
    if typeof(config) != TYPE_DICTIONARY or not config.get("kind") in ["builtin","npz","http"]:
        return invalid
    if config.size() != (2 if config.kind == "npz" else 1):
        return invalid
    if config.kind == "npz":
        var digest = config.get("sha256")
        if typeof(digest) != TYPE_STRING or digest.length() != 64:
            return invalid
        for c in digest:
            if not c in "0123456789abcdef":
                return invalid
    kind = config.kind
    expected = config.sha256 if kind == "npz" else WEIGHTS
    return "" if kind == "http" else check_install()


func check_install():
    var file = File.new()
    var manifest = root.plus_file("core/release.json")
    if not file.file_exists(manifest) or file.get_sha256(manifest) != sha:
        return "模型清单缺失或与插件不匹配，请在 Mod 管理器的 AI 辅助设置中安装运行环境。"
    return ""


func matches(reply):
    if typeof(reply) != TYPE_DICTIONARY or reply.get("sha256") != expected or precision.empty() or reply.get("precision") != precision:
        return false
    if kind == "npz":
        return reply.get("model") == "A2A-P3-custom" and reply.get("generation") == 0
    return kind == "builtin" and reply.get("model") == "A2A-P3" and reply.get("generation") == 332


func probe(http, address):
    connected = false
    return http.request(address + "/health")


func observe(http):
    # Windows 上未监听的端口可能一直处于 CONNECTING 直至超时。
    # 记录已建立的连接，以区分未启动和服务忙。请求完成时状态已被引擎清空。
    if http.get_http_client_status() in [HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_REQUESTING, HTTPClient.STATUS_BODY]:
        connected = true


func absent(result):
    return not connected and result in [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_TIMEOUT]


func start_once(now):
    if kind == "http":
        return "请自行启动本机 AI 服务。"
    if deadline > now:
        return ""
    if deadline != 0:
        deadline = 0
        return "本机模型启动超时，请检查安装后重试。"
    var issue = check_install()
    if issue != "":
        return issue
    var python = root.plus_file("core/python/pythonw.exe")
    var script = root.plus_file("core/api/launch.py")
    var file = File.new()
    if not file.file_exists(python) or not file.file_exists(script):
        return "模型启动文件缺失，请重新安装。"
    var args = ["-I", "-B", script, "--manifest-sha", sha, "--parent-pid", str(OS.get_process_id())]
    if OS.execute(python, args, false) <= 0:
        return "无法启动本机模型，请检查安装。"
    deadline = now + 90000
    return ""


func health(host, result, code, body):
    if absent(result):
        var now = OS.get_ticks_msec()
        var issue = start_once(now)
        if issue != "":
            host._fail(issue)
        else:
            host.run.hint_tooltip = "正在加载本机模型…"
            host.retry_at = now + 500
        return
    if result != HTTPRequest.RESULT_SUCCESS or code != 200:
        host._fail("模型服务未就绪，请稍后重试或检查本机 8766 端口。")
        return
    var reply = JSON.parse(body.get_string_from_utf8())
    if reply.error != OK or not matches(reply.result) or reply.result.get("layout_schema") != host.LAYOUT_SCHEMA or reply.result.get("manifest_sha") != sha:
        host._fail("本机模型版本或精度不符，请重启游戏后重试。")
        return
    deadline = 0
    host.p3_ready = true
    host.run.hint_tooltip = ""
    host._request()


# 同目录写入再替换。仅允许设置页选择公开模式，不从服务回复读取路径或保存内容。
func _save_setting(target, body):
    var dir = Directory.new()
    var file = File.new()
    var nonce = Crypto.new().generate_random_bytes(16).hex_encode()
    var path = target + "." + nonce + ".tmp"
    if nonce.length() != 32 or file.file_exists(path) or dir.dir_exists(target) or file.open(path, File.WRITE) != OK:
        return false
    file.store_string(body)
    file.close()
    if file.get_sha256(path) != body.sha256_text() or dir.rename(path,target) != OK:
        dir.remove(path)
        return false
    return true


func choose_http():
    return _save_setting(CONFIG, JSON.print({"kind":"http"})) and configure() == "" and kind == "http"


func read_precision():
    var file = File.new()
    if not file.file_exists(PRECISION_FILE):
        return "" if Directory.new().dir_exists(PRECISION_FILE) else "fp32"
    if file.open(PRECISION_FILE,File.READ) != OK or file.get_len() > 16:
        return ""
    var value = file.get_as_text()
    file.close()
    return value if value in PRECISIONS else ""


func change_precision():
    if kind == "http":
        return "本机 HTTP 的精度由独立服务设置。"
    var index = PRECISIONS.find(read_precision())
    var value = PRECISIONS[(index+1) % PRECISIONS.size()]
    if not _save_setting(PRECISION_FILE,value) or read_precision() != value:
        return "无法保存推理精度，请检查本机文件权限。"
    precision = value
    return "已选择 " + value.to_upper() + "。重启游戏后生效。"
