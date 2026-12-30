extends CanvasLayer
const PAGE = 5
const WIDTH = 960
const HEIGHT = 638
var store = preload("res://mods/ai_assist/weight_store.gd").new()
var host
var modal
var picker
var content
var status
var bar_fill
var progress_text
var page = 0
var online = false
var confirm = ""
var selected = ""


func setup(owner_mod):
    host = owner_mod
    layer = 110
    store.launcher = host.launcher
    add_child(store)
    store.connect("changed", self, "refresh")
    store.connect("progress", self, "progress")
    var dim = ColorRect.new()
    dim.color = Color(0.08, 0.04, 0.02, 0.65)
    dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(dim)
    dim.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    dim.hide()
    modal = Popup.new()
    modal.popup_exclusive = true
    modal.connect("popup_hide", dim, "hide")
    modal.connect("about_to_show", dim, "show")
    add_child(modal)
    var paper = host.paper.duplicate(0)
    modal.add_child(paper)
    paper.rect_scale = Vector2.ONE
    paper.show_behind_parent = false
    paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
    paper.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    paper.margin_left = -23
    paper.margin_right = 23
    paper.margin_top = -25
    paper.margin_bottom = 25
    host.game.connect("menu_close", modal, "hide")


func open():
    if not store.busy:
        store.scan()
        page = 0
        online = false
        confirm = ""
        refresh("切换后请重启游戏。选择「刷新天梯」查看可下载的已审核权重。" if store.installed else "安装运行环境后可选择内置模型、导入 NPZ 或下载天梯权重。")
    if not modal.visible:
        modal.popup_centered(Vector2(WIDTH,HEIGHT))


func label(text, x, y, w, size = 21, height = 36):
    var item = Label.new()
    content.add_child(item)
    item.rect_position = Vector2(x,y)
    item.rect_size = Vector2(w,height)
    item.valign = Label.VALIGN_CENTER
    item.clip_text = true
    item.add_font_override("font",host._font(size))
    item.add_color_override("font_color",host.credits.get_color("font_color"))
    item.text = text
    item.hint_tooltip = text
    item.mouse_filter = Control.MOUSE_FILTER_PASS
    return item


func button(text, x, y, w, operation, sha = "", disabled = false):
    var item = Button.new()
    item.flat = false
    item.text = text
    item.rect_position = Vector2(x,y)
    item.rect_size = Vector2(w,44)
    item.add_font_override("font",host._font(22))
    var color = Color(0.31,0.16,0.08)
    if operation in ["refresh","download","use","confirm","runtime"]:
        color = Color(0.15,0.33,0.24)
    if operation == "delete" or (operation == "confirm" and confirm == "delete"):
        color = Color(0.52,0.17,0.10)
    for key in ["normal","hover","pressed","disabled"]:
        var box = StyleBoxFlat.new()
        var opacity = {"normal":0.64,"hover":0.82,"pressed":0.95,"disabled":0.18}[key]
        if key == "disabled" and operation in ["online","local"]:
            opacity = 0.92
        box.bg_color = Color(color.r,color.g,color.b,opacity)
        box.set_corner_radius_all(6)
        box.set_border_width_all(1)
        box.border_color = Color(0.24,0.12,0.06,0.72)
        item.add_stylebox_override(key,box)
    item.add_stylebox_override("focus",host.credits.get_stylebox("focus"))
    for key in ["font_color","font_color_hover","font_color_pressed","font_color_disabled"]:
        item.add_color_override(key,host.credits.get_color(key))
    item.disabled = disabled or (store.busy and operation != "cancel_install") or (confirm != "" and not operation in ["confirm","back","close"])
    if not item.disabled:
        item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    item.connect("pressed",self,"clicked",[operation,sha])
    content.add_child(item)
    return item


func line(y):
    var bar = ColorRect.new()
    bar.rect_position = Vector2(46,y)
    bar.rect_size = Vector2(WIDTH-92,2)
    bar.color = Color(0.36,0.19,0.09,0.36)
    content.add_child(bar)


func title(sha):
    if sha == "builtin":
        return "内置 A2A P3"
    if sha == "http":
        return "本机 HTTP · 8765"
    if sha == "":
        return "配置不可用"
    if store.catalog.has(sha):
        var info = store.catalog[sha]
        return info.name + "  ·  " + info.version
    return "本机 NPZ  ·  " + sha.left(12)


func refresh(message):
    if is_instance_valid(content):
        modal.remove_child(content)
        content.queue_free()
    content = Control.new()
    modal.add_child(content)
    content.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    label("AI 辅助  /  模型与权重",48,32,298,28,48)
    button("关闭",820,34,94,"close")
    if not store.installed:
        setup_runtime(message)
        return
    if store.current != "http":
        var value = store.launcher.precision.to_upper()
        var caption = "推理精度：" + value if value != "" else "重置推理精度"
        button(caption,350,34,205,"precision").hint_tooltip = "点击切换精度。重启游戏后生效。"
    button("导入本地 NPZ",572,34,222,"import")
    label("当前选择    " + title(store.current),49,90,510,22,44).hint_tooltip = store.current
    button("使用内置",572,90,142,"builtin","",store.current == "builtin")
    button("本机 HTTP",732,90,180,"http","",store.current == "http")
    line(149)
    button("本机  %d" % store.local.size(),48,161,162,"local","",not online)
    button("天梯  %d" % store.catalog.size(),218,161,162,"online","",online)
    button("卸载运行环境",546,161,198,"uninstall")
    button("刷新天梯",758,161,154,"refresh")
    if confirm == "uninstall":
        label("卸载 C++ 运行环境？",53,248,850,27,46)
        label("移除内置模型、固定对手库与模拟器，保留个人权重、设置和游戏存档。",53,320,850)
        label("如本局已启动 AI，请重启游戏，再从标题页打开设置卸载。",53,372,850)
        button("取消",460,468,182,"back")
        button("确认卸载",660,468,225,"confirm")
    elif confirm != "":
        confirmation()
    else:
        rows()
    line(547)
    status = label(message,49,553,862,20,52)
    status.autowrap = true
    if store.problem != "":
        status.text = store.problem + "  " + message
    status.hint_tooltip = status.text


func size_text(bytes):
    if bytes < 0:
        return "无法读取大小"
    var digits = str(int(bytes))
    var groups = ""
    while digits.length() > 3:
        var split = digits.length() - 3
        groups = "," + digits.substr(split) + groups
        digits = digits.left(split)
    if bytes >= 1048576:
        return "%.1f MiB（%s 字节）" % [bytes/1048576.0, digits + groups]
    return "%d KiB（%s 字节）" % [round(bytes / 1024.0), digits + groups]


func rows():
    var keys = store.catalog.keys() if online else store.local.keys()
    var pages = max(1, int((keys.size()+PAGE-1)/PAGE))
    page = int(clamp(page,0,pages-1))
    button("上页",411,161,90,"previous","",page == 0)
    label("%d / %d" % [page+1,pages],528,163,90,20,40)
    button("下页",619,161,90,"next","",page+1 == pages)
    if keys.empty():
        label("选择「刷新天梯」查看已审核权重。" if online else "暂无本机权重。可导入本地 NPZ，或刷新天梯后从 GitHub 下载。",84,330,795,23)
    for i in range(page*PAGE, min(keys.size(), (page+1)*PAGE)):
        var sha = keys[i]
        var y = 211 + (i%PAGE)*66
        var size = int(store.local.get(sha,store.SIZE))
        var item = label(title(sha),50,y,540,22,33)
        item.hint_tooltip = title(sha) + "  " + sha
        var source = "GitHub" if online else "本机"
        label("%s    %s    SHA256 %s…" % [source,size_text(size),sha.left(14)],50,y+31,540,17,28).hint_tooltip = sha
        if not store.local.has(sha):
            button("下载",774,y+10,138,"download",sha)
        elif sha == store.current:
            label("当前选择",784,y+13,129)
        else:
            button("使用",622,y+10,132,"use",sha,size != store.SIZE or store.current.empty())
            button("删除",772,y+10,140,"delete",sha,store.current.empty())


func confirmation():
    var downloading = confirm == "download"
    label("从 GitHub 下载权重" if downloading else "删除本机权重？",54,228,850,26,46)
    label(title(selected),54,276,850,23)
    if downloading:
        var info = store.catalog[selected]
        label(info.url,54,319,850,18)
        label("大小  %s。下载后将核验 SHA256 和模型结构，保存后需手动选择。" % size_text(info.bytes),54,362,856,20)
    else:
        label("只删除下方摘要对应的本机文件。",54,339,845)
    label("SHA256  " + selected,54,409,852,18)
    button("返回",522,472,158,"back")
    button("确认下载" if downloading else "确认删除",701,472,194,"confirm",selected)


func clicked(operation, sha):
    if store.busy:
        if operation == "cancel_install" and store.action == "runtime" and (store.download.client != null or store.runtime.verifying):
            store.finish("已取消下载，未启动安装程序。")
        return
    if confirm != "" and not operation in ["confirm","back","close"]:
        return
    var was = confirm
    confirm = ""
    match operation:
        "close":
            modal.hide()
        "uninstall":
            confirm = "uninstall"
            refresh("若要移除整个插件，卸载运行环境后再从管理器里卸载 AI 辅助。")
        "runtime":
            confirm = "runtime"
            refresh("请核对来源和文件大小，确认后才会下载并运行安装程序。")
        "precision":
            if store.installed and store.current != "http":
                refresh(store.launcher.change_precision())
        "import":
            pick_file()
        "refresh":
            online = true
            page = 0
            store.fetch()
        "online","local":
            online = operation == "online"
            page = 0
            refresh("仅展示审核目录中的天梯权重。下载来源为 GitHub。" if online else "选择本机权重后，请重启游戏。")
        "previous","next":
            page += 1 if operation == "next" else -1
            refresh("切换后请重启游戏。")
        "download","delete":
            selected = sha
            confirm = operation
            refresh("请核对权重名称及摘要。")
        "confirm":
            if was == "uninstall":
                store.runtime.remove_environment(store)
            elif was == "runtime":
                store.runtime.start(store)
            elif selected != sha:
                refresh("选择已变化，请重试。")
            elif was == "download":
                store.fetch(sha)
            elif was == "delete":
                store.choose("delete",sha)
        "back":
            refresh("已取消操作。")
        "builtin","http":
            store.choose(operation)
        "use":
            store.choose("use",sha)


func pick_file():
    if not is_instance_valid(picker):
        picker = FileDialog.new()
        picker.access = FileDialog.ACCESS_FILESYSTEM
        picker.mode = FileDialog.MODE_OPEN_FILE
        picker.add_filter("*.npz ; A2A P3")
        picker.theme = Theme.new()
        picker.theme.default_font = host._font(18)
        picker.window_title = "导入本地 NPZ · 455,612 字节"
        picker.popup_exclusive = true
        picker.connect("file_selected",self,"import_selected")
        modal.add_child(picker)
        picker.get_ok().text = "导入"
        picker.get_cancel().text = "取消"
    picker.popup_centered(Vector2(840,520))


func import_selected(path):
    if not host.active or not modal.visible or store.busy:
        return
    online = false
    page = 0
    store.import_local(path)


func setup_runtime(message):
    line(99)
    label("安装 C++ 运行环境",51,124,820,27,46)
    label("来源    GitHub · denmouv/bpb_mod_ai_assist · v1.1.3",51,188,844).hint_tooltip = store.runtime.URL
    label("文件    BPB-AI-P3-1.1.3-Runtime.exe",51,231,840)
    label("大小    " + size_text(store.runtime.size) + "    需 AVX2，FP16 另需 F16C。预留 1.5 GB。",51,274,855)
    label("安装程序未签名。下载后将核对发行版 SHA256，通过才会在后台运行。",51,318,860)
    label("SHA256  " + store.runtime.SHA,51,358,862,18)
    if store.busy:
        progress_text = label(message,51,411,660,21)
        var preparing = store.runtime.output.is_open()
        if preparing:
            button("取消下载",724,404,180,"cancel_install")
        var track = ColorRect.new()
        track.visible = preparing
        track.color = Color(0.32,0.17,0.08,0.35)
        track.rect_position = Vector2(51,465)
        track.rect_size = Vector2(853,16)
        content.add_child(track)
        bar_fill = ColorRect.new()
        bar_fill.color = Color(0.16,0.38,0.24)
        bar_fill.rect_size = Vector2(0,16)
        track.add_child(bar_fill)
        message = "请保持游戏开启。安装期间不能停用插件。"
    elif confirm == "runtime":
        button("返回",382,436,166,"back")
        button("确认下载并安装",564,436,336,"confirm")
    else:
        button("安装运行环境",51,419,264,"runtime")
        button("已选择本机 HTTP" if store.current == "http" else "使用本机 HTTP",569,419,332,"http","",store.current == "http")
        label("已有独立服务时可直接使用本机 HTTP，无需安装运行环境。",51,482,858,19)
    line(532)
    status = label(message,49,543,862,20,64)
    status.autowrap = true


func progress(text,value,total):
    if is_instance_valid(bar_fill):
        var ratio = float(value)/total
        bar_fill.rect_size.x = 853*ratio
        progress_text.text = "%s    %.1f%%    %.1f / %.1f MiB" % [text,100*ratio,value/1048576.0,total/1048576.0]
