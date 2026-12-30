extends Reference
# 独立模型只通过固定的本机端口交换 JSON，不接收可执行文件或资源路径。
const URL = "http://127.0.0.1:8765/decide"
const SCHEMA = "bpb.ai.v1"
const TYPES = preload("res://mods/ai_assist/policy.gd").TYPES


func send(host, event, state):
    if not host.auto_play or is_instance_valid(host.http) or host.launcher.kind != "http":
        return
    var nonce = Crypto.new().generate_random_bytes(16).hex_encode()
    if nonce.length() != 32:
        host._fail("无法创建请求编号。")
        return
    host.ticket = nonce
    var payload = {"schema":SCHEMA, "request_id":nonce, "event":event, "state":state}
    var http = HTTPRequest.new()
    http.max_redirects = 0
    http.body_size_limit = 32768
    http.timeout = 90
    host.http = http
    host.add_child(http)
    http.connect("request_completed", self, "receive", [host, nonce, event, JSON.print(state)])
    var error = http.request(URL, ["Content-Type: application/json"], true, HTTPClient.METHOD_POST, JSON.print(payload))
    if error != OK:
        host._fail("请检查本机 8765 端口的 AI 服务。")


func valid(reply, nonce, event):
    if typeof(reply) != TYPE_DICTIONARY or reply.get("schema") != SCHEMA or reply.get("request_id") != nonce:
        return false
    if typeof(reply.get("action")) != TYPE_DICTIONARY or typeof(reply.action.get("type")) != TYPE_STRING:
        return false
    var extra = event == "shop" and reply.has("highlights")
    if reply.size() != (4 if extra else 3) or reply.action.has("probability"):
        return false
    if reply.action.type == "stop":
        return reply.action.size() == 1 and not extra
    if event == "shop":
        return reply.action.type in TYPES and (not extra or typeof(reply.highlights) == TYPE_ARRAY)
    if reply.action.size() != 1:
        return false
    if event == "survival":
        return reply.action.type in ["survive","take_win"]
    return event in ["run_result","round_result"] and reply.action.type == "continue"


func receive(result, code, _headers, body, host, nonce, event, sent):
    if not is_instance_valid(host) or host.ticket != nonce or not host.active or not host.auto_play:
        return
    host.ticket = ""
    host.http.queue_free()
    host.http = null
    if result != HTTPRequest.RESULT_SUCCESS or code != 200:
        host._fail("请检查本机 8765 端口的 AI 服务和协议。")
        return
    var parsed = JSON.parse(body.get_string_from_utf8())
    if parsed.error != OK or not valid(parsed.result, nonce, event):
        host._fail("外部模型回复格式或请求编号不符。")
        return
    var action = parsed.result.action
    if action.type == "stop":
        host._close()
        return
    if event == "shop":
        if not host._unchanged():
            host._stale()
            return
        var phase = {"arrange":"layout","combat":"combat"}.get(action.type, "shop")
        action.probability = 1.0
        host._offer([action], {"phase":phase, "highlights":parsed.result.get("highlights",[])})
        return
    if not host.cycle.waiting or event != host.cycle.result_event(host) or sent != JSON.print(host.cycle.result_state(host.game)):
        host._fail("结算状态已变化，已停止。")
        return
    match action.type:
        "continue":
            host.cycle.advance(host, event)
        "survive":
            host.combat.startSurvivalMode()
        "take_win":
            host.combat.cancelSurvivalMode()
