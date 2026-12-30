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
        test._check(not "精度" in child.text and not "内置" in child.text and not "HTTP" in child.text,"weight controls only")
        if child is Button and child.get_meta("action") in ["previous","next"]:
            pages += 1
            test._check(child.rect_position.y > 550,"pagination at bottom")
    test._check(pages == (2 if multi else 0), "pagination only when required")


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
    var original = store.launcher.DEFAULT_SHA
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
        records.append(info)
        if i%2 == 0:
            store.local[info.sha256] = store.SIZE
    store.catalog = store.decode({"schema":"bpb.weights.v1","weights":records})
    test._check(store.catalog.size() == names.size()+1 and panel.title(original)=="A2A P3 · G432","one entry for same digest")
    store.fetch(original)
    test._check(not store.busy,"never downloads a cached G432")
    for tab in ["local","online"]:
        panel.clicked(tab,"")
        for direction in ["next","previous"]:
            yield(test,"idle_frame")
            for screen in [Vector2(854,480),Vector2(1280,720),Vector2(1920,1080),Vector2(2560,1440)]:
                geometry(test,panel,true,screen)
            panel.fit(Vector2(1920,1080))
            if output != "" and panel.page == 0:
                yield(VisualServer,"frame_post_draw")
                capture(test,output.get_basename()+"-"+tab+".png")
            panel.clicked(direction,"")
        test._check(panel.page == 0,"return to first page")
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
