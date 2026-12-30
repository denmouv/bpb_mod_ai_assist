extends Node
var replies = []
var urls = []
const SOURCE = "https://github.com/abc-user/bpb_test/releases/download/v1.2.3/Weights.npz"
const CDN = "https://release-assets.githubusercontent.com/github-production-release-asset/1/a?sig=AbC%2F%2B%3D&se=123"


func await_done(test, store):
    for i in range(500):
        yield(test.create_timer(0.01),"timeout")
        if not store.busy:
            return
    test._check(false, "settings request timeout")
    store.finish("timeout")


func run(test, mod):
    var client = HTTPClient.new()
    client.blocking_mode_enabled = false
    client.read_chunk_size = 32768
    test._check(client.has_method("get_response_body_length") and client.has_method("get_response_headers"), "native HTTPClient API")
    var file = File.new()
    file.open("res://user_root.txt", File.WRITE)
    file.store_string(ProjectSettings.globalize_path("user://"))
    file.close()
    file.open("res://candidate.npz", File.READ)
    var data = file.get_buffer(file.get_len())
    file.close()
    var sha = file.get_sha256("res://candidate.npz")
    mod.launcher.sha = mod.MANIFEST_SHA
    test._check(mod.bpb_configure(), "manager settings entry")
    var panel = mod.weight_panel
    var store = panel.store
    test._check(panel.size_text(store.SIZE) == "445 KiB（455,612 字节）", "human readable size")
    test._check(panel.modal.visible and store.current == "http" and urls.empty(), "only explicit refresh goes online")
    var row = {"bot_id":1, "name":"霜火", "version":"2026.12.30", "url":SOURCE, "bytes":455612, "sha256":sha}
    var doc = {"schema":"bpb.weights.v1","weights":[row]}
    test._check(store.decode(doc).has(sha), "approved public record")
    for key in ["status","bytes","bot_id","url","sha256","version"]:
        var invalid = doc.duplicate(true)
        invalid.weights[0][key] = {"status":"pending","bytes":455613,"bot_id":1.5,"url":"http://github.com/owner/app","sha256":sha.to_upper(),"version":3}[key]
        test._check(store.decode(invalid) == null, "malformed or pending " + key)
    var download = store.download
    for url in [SOURCE+"?s=1",SOURCE+"#bad",SOURCE.replace(".npz",".exe"),SOURCE.replace("abc-user","a@b"),SOURCE.replace("bpb_test",".."),SOURCE.replace("Weights","%2f")]:
        test._check(not download.release(url), "release allowlist")
    for url in [CDN.replace("https:","http:"),CDN.replace(".com/",".com.bad/"),CDN.replace(".com/",".com@bad/"),CDN+"#bad","https://github.com/login","https://localhost/a.npz"]:
        test._check(not download.redirect(url), "untrusted redirect refused")
    test._check(download.redirect(CDN.replace("release-assets","github-releases")), "github-releases CDN")
    test._check(download.redirect(CDN) and download.redirect(CDN.replace("release-assets","objects")), "github asset allowlist")
    test._check(download.redirect(CDN.replace("release-assets","RELEASE-ASSETS")), "host case does not affect signature")
    test._check(not download.redirect(CDN + "x".repeat(16384)), "oversized location")
    test._check(download.location(["location: "+CDN,"Location: "+SOURCE]) == "", "ambiguous redirect")
    var redir = {"code":302,"headers":["Location: "+CDN]}
    replies = [redir]
    panel.clicked("refresh","")
    test._check(not mod.bpb_can_unload() and not mod.bpb_unload(), "download prevents unload")
    yield(await_done(test, store), "completed")
    test._check(store.catalog.empty() and urls.size() == 1, "no catalog redirect")
    replies = [{"body":data}]
    store.fetch()
    yield(await_done(test, store), "completed")
    test._check(store.catalog.empty() and "大小限制" in panel.status.text, "chunked catalog size limit")
    replies = [{"body":JSON.print(doc).to_utf8()}]
    panel.clicked("refresh","")
    yield(await_done(test, store), "completed")
    test._check(store.catalog.has(sha) and urls.back() == "https://bpb.iotun.com/api/ai-weights", "catalog request")
    panel.clicked("download",sha)
    test._check(panel.confirm == "download" and not store.busy, "download confirmation")
    replies = [{"body":data,"size":data.size()+1}]
    panel.clicked("confirm",sha)
    yield(await_done(test, store), "completed")
    test._check(store.local.empty() and "长度" in panel.status.text, "wrong content length")
    var corrupt = data.subarray(0,data.size()-1)
    corrupt[0] = 6
    replies = [{"body":corrupt}]
    store.fetch(sha)
    yield(await_done(test, store), "completed")
    test._check(store.local.empty() and "摘要" in panel.status.text, "wrong hash")
    replies = [redir,{"body":data,"size":data.size()}]
    store.fetch(sha)
    yield(await_done(test, store), "completed")
    test._check(urls.back() == CDN and urls[urls.size()-2] == SOURCE, "redirect retains signed request")
    test._check(store.local.get(sha) == store.SIZE and store.current == "http", "download without activation")
    panel.clicked("use",sha)
    yield(await_done(test, store), "completed")
    test._check(store.current == sha and mod.bpb_can_unload(), "verified selection")
    store.choose("delete",sha)
    test._check(not store.busy and store.local.has(sha), "active file protected")
    test._check(mod.launcher.precision == "fp32", "default precision")
    for value in mod.launcher.PRECISIONS:
        test._check(mod.launcher.precision == value, "precision order")
        panel.clicked("precision","")
        test._check(mod.launcher.read_precision() == mod.launcher.precision and value != mod.launcher.precision, "saved precision")
    test._check(mod.launcher.precision == "fp32", "precision wraps around")
    test._check(not mod.launcher.matches({"model":"A2A-P3-custom","generation":0,"precision":"int8","sha256":sha}), "stale service precision")
    panel.refresh("已更新选择。请重启游戏后使用新设置。")
    var capture = OS.get_environment("BPB_WEIGHT_SCREEN")
    if capture != "":
        yield(VisualServer,"frame_post_draw")
        var screenshot = test.root.get_texture().get_data()
        screenshot.flip_y()
        test._check(screenshot.save_png(capture) == OK,"settings screenshot")
    panel.clicked("builtin","")
    yield(await_done(test, store), "completed")
    test._check(store.current == "builtin", "switch back to builtin")
    panel.clicked("delete",sha)
    panel.clicked("confirm",sha)
    yield(await_done(test, store), "completed")
    test._check(store.local.empty(), "remove non-current weights")
    var requests = urls.size()
    panel.clicked("import","")
    yield(test, "idle_frame")
    test._check(panel.picker.visible and panel.picker.mode == FileDialog.MODE_OPEN_FILE and panel.picker.access == FileDialog.ACCESS_FILESYSTEM, "native single file dialog")
    var path = ProjectSettings.globalize_path("res://自选 模型.npz")
    file.open(path, File.WRITE)
    file.store_string("bad")
    file.close()
    panel.import_selected(path + ".exe")
    test._check(not store.busy and "单个" in panel.status.text, "non npz rejected")
    panel.import_selected(path)
    test._check(not store.busy and "455,612" in panel.status.text, "import size limit")
    file.open(path, File.WRITE)
    file.store_buffer(corrupt)
    file.close()
    panel.import_selected(path)
    yield(await_done(test, store), "completed")
    test._check(store.current == "builtin" and store.local.empty() and "invalid model" in panel.status.text, "tool rejects invalid structure")
    file.open(path, File.WRITE)
    file.store_buffer(data)
    file.close()
    panel.picker.emit_signal("file_selected",path.replace("/","\\"))
    panel.picker.hide()
    test._check(store.busy and not mod.bpb_can_unload(), "cannot unload during import")
    yield(await_done(test, store), "completed")
    test._check(store.local.has(sha) and store.current == "builtin" and not panel.online and file.get_sha256(path) == sha, "import without activation or source mutation")
    panel.import_selected(path)
    test._check(not store.busy and "已在" in panel.status.text and urls.size() == requests, "duplicate import local only")
    panel.clicked("use",sha)
    yield(await_done(test, store), "completed")
    test._check(store.current == sha, "explicit activation after import")
    panel.clicked("http","")
    yield(await_done(test, store), "completed")
    test._check(store.current == "http", "select independent service")
    panel.clicked("precision","")
    test._check(mod.launcher.read_precision() == "fp32", "external precision untouched")
    store.token = sha.left(32)
    store.busy = true
    store.deadline = 1
    store.poll_at = 0
    store._process(0)
    test._check(not store.busy and "超时" in panel.status.text,"explicit tool timeout")
    store.token = sha.left(32)
    store.busy = true
    store.poll_at = 0
    file.open(store.INBOX.plus_file(store.token+".json"),File.WRITE)
    file.store_string(JSON.print({"ok":"yes","message":"fake"}))
    file.close()
    store._process(0)
    test._check(not store.busy and "格式异常" in panel.status.text,"malformed receipt")
    var dir = Directory.new()
    dir.open(store.INBOX)
    dir.list_dir_begin(true, true)
    test._check(dir.get_next().empty(), "all request files cleaned")
    dir.list_dir_end()
    yield(runtime_checks(test,mod),"completed")
    panel.clicked("close","")
    test._check(not panel.modal.visible, "settings closed")


var starts = 0
var tool_result = false
var restore_version = false
var runtime_manifest = ""
var backup_manifest = ""
var observed_stream = false


func mock_execute(path, args, blocking):
    var nonce = args[3]
    var expected = ProjectSettings.globalize_path("user://bpb_ai_inbox/runtime-" + nonce + ".exe")
    if blocking or path != expected or nonce.length() != 32 or args != ["--game",OS.get_executable_path().get_base_dir(),"--request",nonce]:
        return -1
    starts += 1
    var file = File.new()
    if restore_version:
        var dir = Directory.new()
        dir.rename(backup_manifest,runtime_manifest)
    file.open(path.get_basename()+".json",File.WRITE)
    file.store_string(JSON.print({"ok":tool_result,"message":"fixture"}))
    file.close()
    return 500


func runtime_response(data):
    var chunks = []
    for start in range(0,data.size(),65536):
        chunks.append(data.subarray(start,min(start+65535,data.size()-1)))
    return [{"code":302,"headers":["Location: "+CDN]}, {"size":data.size(),"chunks":chunks}]


func watch_progress(text,value,total,store):
    if value > 0 and value < total and "下载" in text and store.download.body.empty():
        observed_stream = true


func runtime_checks(test,mod):
    var panel = mod.weight_panel
    var store = panel.store
    var dir = Directory.new()
    var file = File.new()
    runtime_manifest = mod.launcher.root.plus_file("core/release.json")
    backup_manifest = runtime_manifest+".test"
    test._check(dir.rename(runtime_manifest,backup_manifest) == OK, "simulate bare installation")
    dir.remove(store.launcher.CONFIG)
    panel.open()
    test._check(not store.installed and panel.modal.visible,"bootstrap page without runtime")
    panel.clicked("http","")
    test._check(store.current == "http" and not store.installed, "external provider without runtime")
    panel.clicked("runtime","")
    test._check(panel.confirm == "runtime" and not store.busy,"explicit install consent")
    var capture = OS.get_environment("BPB_RUNTIME_SCREEN")
    if capture != "":
        yield(VisualServer,"frame_post_draw")
        var screenshot = test.root.get_texture().get_data()
        screenshot.flip_y()
        test._check(screenshot.save_png(capture) == OK,"bootstrap screenshot")
    file.open("res://mock_runtime.dat", File.READ)
    var data = file.get_buffer(file.get_len())
    file.close()
    var corrupt = data.subarray(0,data.size()-1)
    corrupt[0] = 0
    replies = [{"code":302,"headers":["Location: "+SOURCE]}]
    panel.clicked("confirm","")
    panel.clicked("runtime","")
    test._check(store.busy and not mod.bpb_can_unload() and panel.confirm == "", "bootstrap serialized")
    yield(await_done(test,store),"completed")
    test._check(urls.back() == store.runtime.URL and starts == 0, "runtime cannot redirect to unrelated github artifact")
    store.runtime.start(store)
    panel.clicked("cancel_install","")
    test._check(not store.busy and store.download.client == null and starts == 0 and not store.installed, "cancel before execute")
    replies = [{"size":data.size()+1,"body":data}]
    store.runtime.start(store)
    yield(await_done(test,store),"completed")
    test._check(starts == 0 and "长度" in panel.status.text, "runtime over limit")
    store.connect("progress",self,"watch_progress",[store])
    replies = runtime_response(corrupt)
    store.runtime.start(store)
    yield(await_done(test,store),"completed")
    test._check(starts == 0 and "SHA256" in panel.status.text and observed_stream, "streaming and fail closed on hash")
    replies = runtime_response(data)
    store.runtime.start(store)
    yield(await_done(test,store),"completed")
    test._check(starts == 1 and not store.installed and "失败" in panel.status.text, "runtime error receipt")
    tool_result = true
    replies = runtime_response(data)
    store.runtime.start(store)
    yield(await_done(test,store),"completed")
    test._check(starts == 2 and not store.installed and "清单" in panel.status.text, "receipt alone insufficient")
    restore_version = true
    replies = runtime_response(data)
    store.runtime.start(store)
    yield(await_done(test,store),"completed")
    test._check(starts == 3 and store.installed and store.current == "http" and mod.bpb_can_unload(), "runtime retry, manifest pinned")
    dir.open(store.INBOX)
    dir.list_dir_begin(true,true)
    test._check(dir.get_next().empty(), "bootstrap receipt and executable cleaned")
    dir.list_dir_end()
