extends Reference
# 目录仅来自本站。逐跳重新建立 HTTPS 连接，不发送账户、游戏数据或来源页。
const LIST_URL = "https://bpb.iotun.com/api/ai-weights"
const ASSETS = ["release-assets.githubusercontent.com","objects.githubusercontent.com","github-releases.githubusercontent.com"]
const LIMIT = 262144
var client
var path
var listing
var retries
var sent
var checked
var deadline
var expected
var body
var runtime = false
var count = 0
var idle_until = 0


func safe_part(part, size, owner = false):
    if part.empty() or part.length() > size or part in [".",".."]:
        return false
    var allowed = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"
    if not owner:
        allowed += "_."
    for c in part:
        if not c in allowed:
            return false
    return true


func release(url):
    if typeof(url) != TYPE_STRING or not url.begins_with("https://github.com/") or url.length() > 512:
        return false
    var parts = url.split("/", true)
    return (parts.size() == 9 and parts[5] == "releases" and parts[6] == "download"
        and safe_part(parts[3],39,true) and safe_part(parts[4],100) and safe_part(parts[7],128)
        and safe_part(parts[8],128) and parts[8].ends_with(".npz") and parts[8].length() > 4)


func redirect(url):
    if typeof(url) != TYPE_STRING or url.length() > 16384 or url.left(8).to_lower() != "https://":
        return false
    if release(url) and not runtime:
        return true
    var split_at = url.find("/",8)
    if split_at <= 8 or not url.substr(8,split_at-8).to_lower() in ASSETS:
        return false
    if url.substr(split_at,2) == "//" or url.length() == split_at+1:
        return false
    for i in range(split_at,url.length()):
        var c = url.ord_at(i)
        if c < 33 or c > 126 or c in [35,92]:
            return false
    return true


func begin(store, url):
    listing = url == ""
    retries = 0
    runtime = store.action == "runtime"
    count = 0
    idle_until = OS.get_ticks_msec() + 45000
    deadline = OS.get_ticks_msec() + (1800000 if runtime else 45000)
    if runtime and url != store.runtime.URL:
        store.finish("运行环境地址不符。")
        return
    if not listing and not runtime and not release(url):
        store.finish("只允许 GitHub 发行版的权重文件。")
        return
    connect_url(store, LIST_URL if listing else url)


func close():
    if client != null:
        client.close()
    client = null
    path = ""
    body = PoolByteArray()


func connect_url(store, url):
    close()
    var split_at = url.find("/",8)
    var domain = url.substr(8,split_at-8).to_lower()
    path = url.substr(split_at)
    client = HTTPClient.new()
    client.blocking_mode_enabled = false
    client.read_chunk_size = 262144 if runtime else 32768
    sent = false
    checked = false
    expected = -1
    if client.connect_to_host(domain, 443, true, true) != OK:
        store.finish("无法连接 HTTPS 服务。")


func location(headers):
    var url = ""
    for line in headers:
        if line.to_lower().begins_with("location:"):
            if not url.empty():
                return ""
            url = line.substr(9).strip_edges()
    return url


func poll(store):
    if OS.get_ticks_msec() > deadline or OS.get_ticks_msec() > idle_until:
        store.finish("下载超时，请检查网络后重试。")
        return
    if client.poll() != OK:
        store.finish("HTTPS 请求失败，请检查连接与证书。")
        return
    var status = client.get_status()
    if status in [HTTPClient.STATUS_RESOLVING,HTTPClient.STATUS_CONNECTING,HTTPClient.STATUS_REQUESTING]:
        return
    if status == HTTPClient.STATUS_CONNECTED and not sent:
        sent = true
        if client.request(HTTPClient.METHOD_GET, path, ["Accept-Encoding: identity","User-Agent: BPB-AI-Assist/1.1.2"]) != OK:
            store.finish("无法发送下载请求。")
        return
    if status != HTTPClient.STATUS_BODY and status != HTTPClient.STATUS_CONNECTED:
        store.finish("下载连接失败，请检查网络与证书。")
        return
    var limit = store.runtime.size if runtime else (LIMIT if listing else store.SIZE)
    if not checked:
        if not client.has_response():
            return
        var code = client.get_response_code()
        var headers = client.get_response_headers()
        if code in [301,302,303,307,308]:
            var destination = location(headers)
            var allowed = (runtime and destination == store.runtime.URL) or redirect(destination)
            if listing or retries >= 3 or not allowed:
                store.finish("下载地址重定向不符合要求。")
                return
            retries += 1
            connect_url(store, destination)
            return
        if code != 200:
            store.finish("下载服务返回 HTTP %d。" % code)
            return
        expected = client.get_response_body_length()
        if expected == 0 or expected > limit or (not listing and expected > 0 and expected != limit):
            store.finish("下载长度异常，已拒绝。")
            return
        checked = true
    if status == HTTPClient.STATUS_BODY:
        var until = OS.get_ticks_msec() + 4
        for _i in range(16):
            var chunk = client.read_response_body_chunk()
            if chunk.empty():
                return
            count += chunk.size()
            idle_until = OS.get_ticks_msec() + 45000
            if count > limit or (expected > 0 and count > expected):
                store.finish("下载超过大小限制，已停止。")
                return
            if runtime:
                if not store.runtime.append(store, chunk, count):
                    return
            else:
                body.append_array(chunk)
            if expected > 0 and count == expected:
                break
            if not runtime or OS.get_ticks_msec() >= until or client.get_status() != HTTPClient.STATUS_BODY:
                return
        if expected <= 0 or count < expected:
            return
    if count == 0 or (expected > 0 and count != expected) or (runtime and count != limit):
        store.finish("下载内容不完整。")
        return
    var data = body
    close()
    if runtime:
        store.runtime.verify(store)
    else:
        store.received(data)
