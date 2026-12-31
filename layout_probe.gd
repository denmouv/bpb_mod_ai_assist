extends Reference


func geometry(test,panel,multi,screen):
    panel.fit(screen)
    var boxes = []
    var pages = 0
    for child in panel.controls:
        # Godot 3 的 get_global_rect 只有原点随父级缩放。用两角的实际画布坐标检查。
        var canvas = child.get_global_transform_with_canvas()
        var rect = Rect2(canvas.origin,canvas.xform(child.rect_size)-canvas.origin)
        var viewport = Rect2(Vector2.ZERO, screen)
        test._check(viewport.encloses(rect), "visible control " + child.text + " " + str(rect))
        for old in boxes:
            if old[0].intersects(rect):
                test._check(false, "overlap " + old[1] + " / " + child.text + " " + str(rect))
        boxes.append([rect,child.text])
        test._check(not "字节" in child.text and not "KiB" in child.text, "no byte count on weight controls")
        if child is Button and panel.online and panel.confirm.empty():
            test._check(child.get_meta("action") != "delete", "no remote-list delete")
        test._check(not "精度" in child.text and not "内置" in child.text and not "HTTP" in child.text,"weight controls only")
        if child is Button and child.get_meta("action") in ["previous","next"]:
            pages += 1
            test._check(child.rect_position.y > 550,"pagination at bottom")
    test._check(pages == (2 if multi else 0), "pagination only when required")


func visible_text(panel,text):
    for control in panel.controls:
        if control.text == text:
            return true
    return false


func run(test,mod):
    var panel = mod.weight_panel
    var store = panel.store
    var local = store.local.duplicate()
    var catalog = store.catalog.duplicate(true)
    var output = OS.get_environment("BPB_WEIGHT_SCREEN")
    panel.clicked("local","")
    yield(test,"idle_frame")
    geometry(test,panel,false,Vector2(1920,1080))
    if output != "":
        yield(VisualServer, "frame_post_draw")
        capture(test,output)
    var notes = load("res://Interface/PatchNotes.tscn").instance()
    test._check(panel.paper.texture == notes.get_node("Sheet").texture, "settings paper")
    test._check(panel.sheet.rect_size.y < panel.HEIGHT, "compact local page")
    test._check(panel.ink == notes.get_node("Label4").get_color("font_color"), "native ink")
    for item in panel.controls:
        if item is Button:
            test._check(item.flat and not item.localized and item.translationKey.empty(), "native action")
            test._check(item.get_stylebox("hover") == mod.credits.get_stylebox("focus"), "no custom fill")
            if item.get_meta("action") == "local":
                test._check(item.get_color("font_color_disabled") == mod.credits.get_color("font_color_hover"), "selected")
        else:
            test._check(item.get_font("font").outline_size == 0 and item.get_color("font_color") == panel.ink, "plain text")
    notes.free()
    var original = store.launcher.DEFAULT_SHA
    var relic = "86ec9cda4a4a71d4898994084ea04458597dd5f87a86c2632c1e1753413a45ad"
    var random_name = "3w局收割者随机开"
    var relic_name = "收割者遗物箱开"
    test._check(visible_text(panel,random_name) and visible_text(panel,"当前使用    "+random_name),"default name and selection")
    test._check(store.display_name(original,"旧文件名") == random_name and store.display_name(relic,"改名") == relic_name,"import names follow digest")
    var demo = {"name":"测试","version":"G432","bytes":store.SIZE,"bot_id":2,"sha256":original,
        "url":"https://github.com/example/weights/releases/download/v1/test.npz"}
    var records = [demo,demo]
    var names = ["风铃","灰羽","旅人","一杯红茶","第七次旅行","月光下的森林","测试".repeat(40),"松果"]
    for i in range(names.size()):
        var info = demo.duplicate()
        info.name = names[i]
        info.version = "G%d" % (450+i)
        info.bot_id = 10+i
        info.sha256 = ("test-%d" % i).sha256_text()
        if i == 0:
            info.sha256 = relic
        elif i == 1:
            info.version = "G432"
        records.append(info)
        if i%2 == 0:
            store.local[info.sha256] = store.SIZE
    store.catalog = store.decode({"schema":"bpb.weights.v1","weights":records})
    test._check(store.catalog.size() == names.size()+1 and store.display_name(original)==random_name,"one entry for same digest")
    test._check(store.display_name(records[3].sha256)=="灰羽 · G432","third-party version is not an identity")
    store.fetch(original)
    test._check(not store.busy,"never downloads a cached G432")
    for tab in ["local","online"]:
        panel.clicked(tab,"")
        for direction in ["next","previous"]:
            yield(test,"idle_frame")
            for screen in [Vector2(854,480),Vector2(1280,720),Vector2(1920,1080),Vector2(2560,1440)]:
                geometry(test,panel,true,screen)
            panel.fit(Vector2(1920,1080))
            if panel.page == 0:
                test._check(visible_text(panel,random_name),"full default name on "+tab)
                if tab == "online":
                    test._check(visible_text(panel,relic_name),"full relic name on ladder")
            if output != "" and panel.page == 0:
                yield(VisualServer,"frame_post_draw")
                capture(test,output.get_basename()+"-"+tab+".png")
            panel.clicked(direction,"")
        test._check(panel.page == 0,"return to first page")
    store.current = relic
    panel.clicked("local","")
    yield(test,"idle_frame")
    test._check(visible_text(panel,relic_name) and visible_text(panel,"当前使用    "+relic_name),"relic selection and local name")
    test._check("遗物箱" in panel.status.text,"relic opening")
    geometry(test,panel,true,Vector2(854,480))
    store.current = original
    panel.clicked("delete",relic)
    yield(test,"idle_frame")
    test._check(visible_text(panel,relic_name),"relic name on delete confirmation")
    geometry(test,panel,false,Vector2(854,480))
    panel.clicked("back","")
    store.local.erase(relic)
    panel.clicked("online","")
    panel.clicked("download",relic)
    yield(test,"idle_frame")
    test._check(visible_text(panel,relic_name),"relic name on download confirmation")
    geometry(test,panel,false,Vector2(854,480))
    panel.clicked("back","")
    panel.clicked("download",records[3].sha256)
    yield(test,"idle_frame")
    geometry(test,panel,false,Vector2(1280,720))
    panel.clicked("back","")
    store.local = local
    store.catalog = catalog
    panel.clicked("local","")
    panel.fit(Vector2(1920,1080))


func capture(test,path):
    var img = test.root.get_texture().get_data()
    img.flip_y()
    test._check(img.save_png(path)==OK,"settings screenshot")
