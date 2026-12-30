extends CanvasLayer
const PAGE = 5
const WIDTH = 960
const HEIGHT = 702
var store = preload("res://mods/ai_assist/weight_store.gd").new()
var host
var modal
var picker
var content
var status
var page = 0
var online = false
var confirm = ""
var selected = ""
var sheet
var last_size = Vector2.ZERO
var displayed = []
var controls = []


func setup(owner_mod):
    host = owner_mod
    layer = 110
    store.launcher = host.launcher
    add_child(store)
    store.connect("changed", self, "refresh")
    store.connect("progress", self, "progress")
    var dim = ColorRect.new()
    dim.color = Color(0.08,0.04,0.02,0.65)
    dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(dim)
    dim.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    dim.hide()
    modal = Popup.new()
    modal.popup_exclusive = true
    modal.connect("popup_hide", dim, "hide")
    modal.connect("about_to_show", dim, "show")
    add_child(modal)
    sheet = Control.new()
    modal.add_child(sheet)
    sheet.rect_size = Vector2(WIDTH,HEIGHT)
    var paper = host.paper.duplicate(0)
    sheet.add_child(paper)
    paper.rect_scale = Vector2.ONE
    paper.show_behind_parent = false
    paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
    paper.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    paper.margin_left = -23
    paper.margin_right = 23
    paper.margin_top = -25
    paper.margin_bottom = 25
    host.game.connect("menu_close", modal, "hide")


func fit(screen):
    last_size = screen
    var ratio = min(1.0,min(screen.x/(WIDTH+60.0),screen.y/(HEIGHT+60.0)))
    sheet.rect_scale = Vector2(ratio,ratio)
    modal.rect_size = sheet.rect_size * ratio
    modal.rect_position = ((screen-modal.rect_size)*0.5).floor()


func _process(_delta):
    if modal.visible:
        var screen = get_viewport().get_visible_rect().size
        if screen != last_size:
            fit(screen)


func open():
    if not store.busy:
        page = 0
        online = false
        confirm = ""
        store.prepare()
    if not modal.visible:
        var screen = get_viewport().get_visible_rect().size
        fit(screen)
        modal.popup_centered(modal.rect_size)
        fit(screen)


func label(text,x,y,w,size=21,height=36):
    var item = Label.new()
    content.add_child(item)
    item.rect_position = Vector2(x,y)
    item.rect_size = Vector2(w,height)
    item.valign = Label.VALIGN_CENTER
    item.clip_text = true
    var font = host._font(size)
    item.add_font_override("font",font)
    item.add_color_override("font_color",host.credits.get_color("font_color"))
    var shown = text
    if font.get_string_size(text).x > w-8:
        while shown.length() and font.get_string_size(shown + "…").x > w-8:
            shown = shown.left(shown.length()-1)
        shown += "…"
    item.text = shown
    item.hint_tooltip = text
    item.mouse_filter = Control.MOUSE_FILTER_PASS
    controls.append(item)
    return item


func button(text,x,y,w,operation,sha="",disabled=false):
    var item = Button.new()
    item.text = text
    item.name = operation+"_"+str(controls.size())
    item.set_meta("action",operation)
    item.rect_position = Vector2(x,y)
    item.rect_size = Vector2(w,44)
    item.add_font_override("font",host._font(22))
    var color = Color(0.31,0.16,0.08)
    if operation in ["refresh","download","use","restore","confirm","prepare"]:
        color = Color(0.15,0.33,0.24)
    if operation == "delete" or (operation == "confirm" and confirm in ["delete","remove"]):
        color = Color(0.52,0.17,0.10)
    for key in ["normal","hover","pressed","disabled"]:
        var box = StyleBoxFlat.new()
        var opacity = {"normal":0.64,"hover":0.82,"pressed":0.95,"disabled":0.18}[key]
        if key == "disabled" and operation in ["online","local"] and disabled:
            opacity = 0.92
        box.bg_color = Color(color.r,color.g,color.b,opacity)
        box.set_corner_radius_all(6)
        box.set_border_width_all(1)
        box.border_color = Color(0.24,0.12,0.06,0.72)
        item.add_stylebox_override(key,box)
    item.add_stylebox_override("focus",host.credits.get_stylebox("focus"))
    for key in ["font_color","font_color_hover","font_color_pressed","font_color_disabled"]:
        item.add_color_override(key,host.credits.get_color(key))
    item.disabled = disabled or (store.busy and operation != "close")
    if not item.disabled:
        item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    item.connect("pressed",self,"clicked",[operation,sha])
    content.add_child(item)
    controls.append(item)
    return item


func line(y):
    var bar = ColorRect.new()
    bar.rect_position = Vector2(46,y)
    bar.rect_size = Vector2(WIDTH-92,2)
    bar.color = Color(0.36,0.19,0.09,0.36)
    content.add_child(bar)


func title(sha):
    if sha == store.launcher.DEFAULT_SHA:
        return "A2A P3 · G432"
    if sha == "86ec9cda4a4a71d4898994084ea04458597dd5f87a86c2632c1e1753413a45ad":
        return "A2A P3 · G332"
    if sha == "":
        return "未选择权重"
    if store.catalog.has(sha):
        var info = store.catalog[sha]
        return info.name + " · " + info.version
    var saved = store.labels.get_value("labels",sha,"")
    if store.clean(saved,164):
        return saved
    return "本地权重 · " + sha.left(12)

func refresh(message):
    if is_instance_valid(content):
        sheet.remove_child(content)
        content.queue_free()
    displayed.clear()
    controls.clear()
    content = Control.new()
    sheet.add_child(content)
    content.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    label("AI 辅助",48,31,180,31,50)
    button("关闭",814,34,98,"close")
    if not store.installed:
        label("准备模型",360,232,240,29,54).align = Label.ALIGN_CENTER
        if not store.busy:
            button("重新准备",354,372,252,"prepare")
        status = label(message,54,303,852,21,42)
        status.align = Label.ALIGN_CENTER
        return
    label("当前使用    " + title(store.current),238,36,558,22,45)
    line(94)
    if confirm != "":
        confirmation()
        return
    button("本地权重",48,112,165,"local","",not online)
    button("天梯权重",225,112,165,"online","",online)
    button("导入权重",568,112,166,"import")
    button("刷新天梯",746,112,166,"refresh")
    rows()
    line(557)
    var note = message if message != "" else store.problem
    if note.empty() and store.current == store.launcher.DEFAULT_SHA:
        note = "适用开局    收割者 · 惊喜袋（随机开局）"
    if note.empty() and title(store.current) == "A2A P3 · G332":
        note = "适用开局    收割者 · 遗物箱"
    status = label(note,48,565,862,19,40)
    button("清理组件",48,620,146,"remove")


func rows():
    var keys = store.catalog.keys() if online else store.local.keys()
    if not online:
        keys.sort()
        if store.current in keys:
            keys.erase(store.current)
            keys.push_front(store.current)
        if not store.launcher.DEFAULT_SHA in keys:
            keys.append(store.launcher.DEFAULT_SHA)
    var pages = max(1, int((keys.size()+PAGE-1)/PAGE))
    page = int(clamp(page,0,pages-1))
    if pages > 1:
        button("上一页",270,620,142,"previous","",page == 0)
        label("%d / %d" % [page+1,pages],425,620,110,21,44).align = Label.ALIGN_CENTER
        button("下一页",548,620,142,"next","",page+1 == pages)
    if keys.empty():
        label("点击「刷新天梯」查看可下载的权重。",90,321,780,23,52).align = Label.ALIGN_CENTER
    for i in range(page*PAGE, min(keys.size(), (page+1)*PAGE)):
        var sha = keys[i]
        displayed.append(sha)
        var y = 172 + (i%PAGE)*76
        if i%PAGE != 0:
            line(y-4)
        label(title(sha),50,y,535,22,36).hint_tooltip = title(sha) + "  " + sha
        var size = "445 KiB（455,612 字节）" if store.local.get(sha,store.SIZE) == store.SIZE else "大小异常"
        label(size + "     SHA256  "+sha.left(14)+"…",50,y+37,535,17,30).hint_tooltip = sha
        if not store.local.has(sha):
            if sha == store.launcher.DEFAULT_SHA:
                button("恢复",770,y+12,142,"restore",sha)
            else:
                button("下载",770,y+12,142,"download",sha)
        elif sha == store.current:
            label("正在使用",750,y+12,162,21,44).align = Label.ALIGN_CENTER
        else:
            button("使用",612,y+12,142,"use",sha,store.local[sha] != store.SIZE)
            button("删除",770,y+12,142,"delete",sha,store.current.empty())


func confirmation():
    if confirm == "remove":
        label("清理组件？",52,161,828,28,48)
        label("仅移除已核验的运行文件，保留本地权重、设置和游戏存档。",52,246,853)
        label("如本局已使用 AI，请重启游戏后再清理。",52,304,853)
        label("如需移除整个插件，清理后请回到 Mod 管理器卸载 AI 辅助。",52,362,853)
    else:
        var download = confirm == "download"
        label("从 GitHub 下载权重？" if download else "删除本地权重？",52,140,853,27,46)
        label(title(selected),52,212,853,23)
        if download:
            label(store.catalog[selected].url,52,270,853,18)
            label("445 KiB（455,612 字节）。下载后将校验文件摘要和模型结构。",52,330,853)
        else:
            label("只删除下方摘要对应的本地文件。",52,318,853)
        label("SHA256  " + selected,52,399,855,18)
    button("取消",522,562,158,"back")
    var action = {"download":"确认下载","remove":"确认清理","delete":"确认删除"}
    button(action[confirm],701,562,194,"confirm",selected)


func clicked(operation, sha):
    if operation == "close":
        modal.hide()
        return
    if store.busy or (confirm != "" and not operation in ["confirm","back"]):
        return
    var was = confirm
    confirm = ""
    match operation:
        "prepare":
            store.prepare(true)
        "import":
            pick_file()
        "refresh":
            online = true
            page = 0
            store.fetch()
        "online","local":
            online = operation == "online"
            page = 0
            refresh("")
        "previous","next":
            page += 1 if operation == "next" else -1
            refresh("")
        "download","delete","remove":
            selected = sha
            confirm = operation
            refresh("")
        "confirm":
            if was == "remove":
                store.runtime.start(store,"remove")
            elif selected != sha:
                refresh("选择已变化，请重试。")
            elif was == "download":
                store.fetch(sha)
            elif was == "delete":
                store.choose("delete",sha)
        "back":
            refresh("")
        "use","restore":
            store.choose(operation,sha)


func progress(text,value,total):
    if host.preparing:
        host.run.hint_tooltip = "%s  %d%%" % [text,100.0*value/total]
    if is_instance_valid(status):
        status.text = "%s    %d%%" % [text,100.0*value/total]


func pick_file():
    if not is_instance_valid(picker):
        picker = FileDialog.new()
        picker.access = FileDialog.ACCESS_FILESYSTEM
        picker.mode = FileDialog.MODE_OPEN_FILE
        picker.add_filter("*.npz ; A2A P3")
        picker.theme = Theme.new()
        picker.theme.default_font = host._font(18)
        picker.window_title = "导入权重 · 455,612 字节"
        picker.popup_exclusive = true
        picker.connect("file_selected",self,"import_selected")
        modal.add_child(picker)
        picker.get_ok().text = "导入"
        picker.get_cancel().text = "取消"
    picker.popup_centered_ratio(0.72)


func import_selected(path):
    if not host.active or not modal.visible or store.busy:
        return
    online = false
    page = 0
    store.import_local(path)
