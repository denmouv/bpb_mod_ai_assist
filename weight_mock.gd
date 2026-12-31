extends Reference
# 由隔离制包夹具替换底层连接对象。没有外部请求。
var blocking_mode_enabled
var read_chunk_size
var domain
var response
var state = HTTPClient.STATUS_CONNECTED


func connect_to_host(address, port, ssl, verify):
    if port != 443 or not ssl or not verify:
        return FAILED
    domain = address
    return OK


func poll():
    return OK


func close():
    pass


func get_status():
    return state


func request(method, path, headers):
    var expected = ["Accept-Encoding: identity","User-Agent: BPB-AI-Assist/1.5.0"]
    if domain == "bpb.iotun.com" and path == "/api/ai-weights":
        expected += ["Accept: application/vnd.bpb.weights.v2+json, application/json","Cache-Control: no-cache","Pragma: no-cache"]
    if method != HTTPClient.METHOD_GET or headers != expected:
        return FAILED
    var fixture = Engine.get_main_loop().root.get_node("WeightFixture")
    fixture.urls.append("https://" + domain + path)
    if fixture.replies.empty():
        return FAILED
    response = fixture.replies.pop_front()
    state = HTTPClient.STATUS_BODY
    return OK


func has_response():
    return response != null


func get_response_code():
    return response.get("code",200)


func get_response_headers():
    return response.get("headers",[])


func get_response_body_length():
    return response.get("size",-1)


func read_response_body_chunk():
    if response.has("chunks"):
        var part = response.chunks.pop_front()
        if response.chunks.empty():
            state = HTTPClient.STATUS_CONNECTED
        return part
    state = HTTPClient.STATUS_CONNECTED
    return response.body
