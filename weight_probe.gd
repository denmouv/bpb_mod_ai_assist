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
    var file = File.new()
    file.open("res://candidate.npz", File.READ)
    var data = file.get_buffer(file.get_len())
    file.close()
    var sha = file.get_sha256("res://candidate.npz")
    test._check(mod.bpb_configure(), "manager settings entry")
    var panel = mod.weight_panel
    var store = panel.store
    var original = mod.launcher.DEFAULT_SHA
    test._check(store.installed and store.prepared and not store.busy, "reuse verified 1.5.0 components")
    test._check(panel.modal.visible and store.current == original and urls.empty(), "only explicit refresh goes online")
    var row = {"bot_id":1, "name":"霜火", "version":"2026.12.30", "url":SOURCE, "bytes":455612, "sha256":sha}
    var doc = {"schema":"bpb.weights.v1","weights":[row]}
    test._check(store.decode(doc).has(sha), "approved public record")
    for key in ["status","bytes","bot_id","url","sha256","version"]:
        var invalid = doc.duplicate(true)
        invalid.weights[0][key] = {"status":"pending","bytes":455613,"bot_id":1.5,"url":"http://github.com/owner/app","sha256":sha.to_upper(),"version":3}[key]
        test._check(store.decode(invalid) == null, "malformed or pending " + key)
    var official = {"bot_id":null,"name":"收割者随机开","version":"1132.0.0",
        "url":"https://github.com/denmouv/bpb_ai_weights/releases/download/v1132.0.0/a2a-p3-g1132.npz",
        "bytes":455612,"sha256":"cb005421c12c7c0c7a2f27bfb02a42f7ae9bf8b28e4b79c2f4e6f786ae8b817a","origin":"official"}
    var ladder = row.duplicate()
    ladder.origin = "ladder"
    var v2 = {"schema":"bpb.weights.v2","weights":[official,ladder]}
    test._check(store.decode(v2).size() == 2, "official and ladder typed separately")
    for key in ["bot_id","origin","url","version"]:
        var invalid = v2.duplicate(true)
        invalid.weights[0][key] = {"bot_id":5,"origin":"unknown","url":SOURCE,"version":"1133.0.0"}[key]
        test._check(store.decode(invalid) == null, "reject official mismatch " + key)
    var old_typed = {"schema":"bpb.weights.v1","weights":[official]}
    test._check(store.decode(old_typed) == null, "legacy row cannot pretend ranked id")
    var bad_ladder = v2.duplicate(true)
    bad_ladder.weights[1].bot_id = null
    test._check(store.decode(bad_ladder) == null, "ladder id must be real positive")
    var ambiguous = v2.duplicate(true)
    ambiguous.weights[1].sha256 = official.sha256
    test._check(store.decode(ambiguous) == null, "no ambiguous typed digest")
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
    replies = [{"body":JSON.print({"schema":"bpb.weights.v2","weights":[official]}).to_utf8()}]
    panel.clicked("refresh","")
    yield(await_done(test, store), "completed")
    test._check(store.catalog.size() == 1 and store.catalog.has(official.sha256) and not store.catalog.has(sha), "refresh replaces stale list")
    test._check(store.display_name(official.sha256,"旧名字") == "收割者随机开", "official display exact")
    replies = [{"code":503}]
    panel.clicked("refresh","")
    yield(await_done(test, store), "completed")
    test._check(store.catalog.size() == 1 and "503" in panel.status.text and not store.catalog_fresh, "refresh error retains previous catalogue")
    store.fetch(official.sha256)
    test._check(not store.busy, "failed refresh cannot authorize a new download")
    replies = [{"body":JSON.print({"schema":"bpb.weights.v2","weights":[official]}).to_utf8(),
        "headers":["X-BPB-Official-State: stale"]}]
    panel.clicked("refresh","")
    yield(await_done(test, store), "completed")
    test._check("暂未更新" in panel.status.text and store.catalog.has(official.sha256), "server stale version explicit")
    replies = [{"body":JSON.print(doc).to_utf8()}]
    panel.clicked("refresh","")
    yield(await_done(test, store), "completed")
    test._check(store.catalog.has(sha) and not store.catalog.has(official.sha256), "old server V1 fallback")
    panel.clicked("download",sha)
    test._check(panel.confirm == "download" and not store.busy, "download confirmation")
    replies = [{"body":data,"size":data.size()+1}]
    panel.clicked("confirm",sha)
    yield(await_done(test, store), "completed")
    test._check(store.local.size() == 1 and "长度" in panel.status.text, "wrong content length")
    var corrupt = data.subarray(0,data.size()-1)
    corrupt[0] = 6
    replies = [{"body":corrupt}]
    store.fetch(sha)
    yield(await_done(test, store), "completed")
    test._check(store.local.size() == 1 and "摘要" in panel.status.text, "wrong hash")
    replies = [redir,{"body":data,"size":data.size()}]
    store.fetch(sha)
    yield(await_done(test, store), "completed")
    test._check(urls.back() == CDN and urls[urls.size()-2] == SOURCE, "redirect retains signed request")
    test._check(store.local.get(sha) == store.SIZE and store.current == original, "download without activation")
    test._check("霜火 · 2026.12.30" in panel.status.text, "download preserves third-party name")
    panel.clicked("use",sha)
    yield(await_done(test, store), "completed")
    test._check(store.current == sha and mod.bpb_can_unload(), "verified selection")
    store.choose("delete",sha)
    test._check(not store.busy and store.local.has(sha), "active file protected")
    panel.clicked("local","")
    panel.clicked("delete",sha)
    var can_delete = false
    for item in panel.controls:
        if item is Button and item.get_meta("action") == "confirm":
            can_delete = true
    test._check(panel.confirm == "disable-and-delete" and can_delete and not store.busy, "explicit active disable/delete confirmation")
    panel.clicked("back","")
    panel.clicked("delete",original)
    panel.clicked("confirm",original)
    yield(await_done(test,store),"completed")
    test._check(not store.local.has(original), "not selected G432 can be removed")
    panel.clicked("restore",original)
    yield(await_done(test,store),"completed")
    test._check(store.local.has(original) and store.current == sha, "restore default snapshot without activation")
    panel.clicked("use",original)
    yield(await_done(test,store),"completed")
    test._check(store.current == original, "switch back to G432")
    panel.clicked("delete",sha)
    panel.clicked("confirm",sha)
    yield(await_done(test, store), "completed")
    test._check(store.local.size() == 1, "remove non-current weights")
    panel.clicked("delete",original)
    test._check(panel.confirm == "disable-and-delete" and not store.busy, "sole selected weight confirmation")
    # Negative path: after atomic disabled-state write, deletion failure retains exact file.
    file.open("res://deny-delete", File.WRITE)
    file.close()
    panel.clicked("confirm",original)
    yield(await_done(test,store),"completed")
    test._check(store.launcher.disabled and store.current == "" and store.local.has(original) and not store.prepared,
        "failed delete leaves AI disabled and file present")
    var fault_dir = Directory.new()
    test._check(fault_dir.open(ProjectSettings.globalize_path("res://"))==OK
        and fault_dir.remove("deny-delete")==OK,"clear injected fixture fault")
    panel.clicked("delete",original)
    test._check(panel.confirm == "delete", "disabled local retry")
    panel.clicked("confirm",original)
    yield(await_done(test,store),"completed")
    test._check(store.launcher.disabled and store.local.empty() and store.installed, "sole weight removed without components")
    panel.clicked("close","")
    panel.open()
    test._check(store.launcher.disabled and not store.busy and store.local.empty(), "disabled survives reopening without fallback")
    panel.clicked("restore",original)
    yield(await_done(test,store),"completed")
    test._check(store.launcher.disabled and store.current == "" and store.local.has(original), "explicit restore does not activate")
    panel.clicked("use",original)
    yield(await_done(test,store),"completed")
    test._check(store.current == original and not store.launcher.disabled and store.prepared, "explicit use re-enables AI")
    # Success path without an induced failure also supports deleting a sole active model.
    panel.clicked("delete",original)
    panel.clicked("confirm",original)
    yield(await_done(test,store),"completed")
    test._check(store.launcher.disabled and store.local.empty() and store.installed, "direct sole disable/delete succeeds")
    panel.clicked("remove","")
    panel.clicked("confirm","")
    yield(await_done(test,store),"completed")
    test._check(store.launcher.disabled and not store.installed and store.local.empty(), "component cleanup preserves explicit disabled")
    panel.clicked("prepare","")
    yield(await_done(test,store),"completed")
    test._check(store.launcher.disabled and store.installed and store.local.empty() and not store.prepared,
        "component reinstall stays disabled without restoring default")
    panel.clicked("restore",original)
    yield(await_done(test,store),"completed")
    panel.clicked("use",original)
    yield(await_done(test,store),"completed")
    test._check(store.current == original and store.prepared,"fixture restores old state")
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
    test._check(not store.busy and "大小" in panel.status.text, "import size limit")
    file.open(path, File.WRITE)
    file.store_buffer(corrupt)
    file.close()
    panel.import_selected(path)
    yield(await_done(test, store), "completed")
    test._check(store.current == original and store.local.size() == 1 and "invalid model" in panel.status.text, "tool rejects invalid structure")
    file.open(path, File.WRITE)
    file.store_buffer(data)
    file.close()
    panel.picker.emit_signal("file_selected",path.replace("/","\\"))
    panel.picker.hide()
    test._check(store.busy and not mod.bpb_can_unload(), "cannot unload during import")
    yield(await_done(test, store), "completed")
    test._check(store.local.has(sha) and store.current == original and not panel.online and file.get_sha256(path) == sha, "import without activation or source mutation")
    test._check(store.labels.get_value("labels",sha) == "自选 模型", "import stores original filename")
    panel.import_selected(path)
    test._check(not store.busy and "已在" in panel.status.text and urls.size() == requests, "duplicate import local only")
    panel.clicked("use",sha)
    yield(await_done(test, store), "completed")
    test._check(store.current == sha, "explicit activation after import")
    panel.clicked("use",original)
    yield(await_done(test,store),"completed")
    yield(load("res://layout_probe.gd").new().run(test,mod),"completed")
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
    panel.clicked("remove","")
    test._check(panel.confirm == "remove" and not store.busy, "cleanup confirmation")
    panel.clicked("confirm","")
    yield(await_done(test,store),"completed")
    test._check(not store.installed and store.current == original and store.local.size() == 2, "cleanup preserves preferences and weights")
    panel.clicked("close","")
    panel.open()
    test._check(not store.busy and not store.installed, "reopen never reinstalls after explicit removal")
    store.runtime.size -= 1
    panel.clicked("prepare","")
    test._check(not store.busy and "大小" in panel.status.text, "wrong embedded size refused")
    store.runtime.size += 1
    panel.clicked("prepare","")
    store.runtime.next_chunk(store)
    store.runtime.output.seek(0)
    store.runtime.output.store_8(0)
    store.runtime.output.seek_end()
    yield(await_done(test,store),"completed")
    test._check(not store.installed and "校验失败" in panel.status.text, "tampered staged executable refused")
    panel.clicked("prepare","")
    test._check(store.busy and not mod.bpb_can_unload(), "active deployment protected")
    yield(await_done(test,store),"completed")
    test._check(store.installed and store.prepared and store.current == original, "retry succeeds from settings")
    test._check(not "旧组件" in panel.status.text, "no replacement notice on clean install")
    dir.open(store.INBOX)
    dir.list_dir_begin(true,true)
    test._check(dir.get_next().empty(), "no temporary executables or receipts")
    dir.list_dir_end()
    panel.clicked("close","")


func seed_profile():
    var file = File.new()
    file.open("user://bpb_ai_provider.json",File.WRITE)
    file.store_string(JSON.print({"kind":"http"}))
    file.close()
    file.open("user://bpb_ai_precision.txt",File.WRITE)
    file.store_string("invalid")
    file.close()
    var core = OS.get_executable_path().get_base_dir().plus_file("bpb_ai/core")
    Directory.new().make_dir_recursive(core)
    file.open(core.plus_file("release.json"),File.WRITE)
    file.store_string("1.3.0")
    file.close()


# Synthetic worker IDs are unique to these fixture calls, not OS PIDs.
var fixture_children={}
var fixture_child_serial=1000
func process_running(pid):
    return fixture_children.has(pid) and not File.new().file_exists(fixture_children[pid].plus_file("fixture-exited"))

# Python 线程核对调用参数，只在临时目录响应，绝不执行包内文件。
func execute(path,args,blocking):
    var token = args.back() if args[0] != "--game" else args[3]
    var file = File.new()
    var src = ProjectSettings.globalize_path("res://calls/") + token
    if file.open(src+".tmp",File.WRITE) != OK:
        return -1
    file.store_string(JSON.print({"path":path,"args":args,"blocking":blocking,"pid":OS.get_process_id(),"home":ProjectSettings.globalize_path("user://")}))
    file.close()
    if Directory.new().rename(src+".tmp",src+".json")!=OK:return -1
    if "--session" in args:
        fixture_child_serial+=1
        fixture_children[fixture_child_serial]="user://bpb_ai_ipc/"+token
        return fixture_child_serial
    return 1
