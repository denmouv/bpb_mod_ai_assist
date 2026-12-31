extends CanvasLayer
const PAGE = 5
const WIDTH = 960
const HEIGHT = 702
var paper
var ink
var footer
var fonts = {}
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
    var native = load("res://Interface/PatchNotes.tscn").instance()
    ink = native.get_node("Label4").get_color("font_color")
    paper = native.get_node("Sheet").duplicate(0)
    sheet.add_child(paper)
    native.free()
    resize(HEIGHT)
    host.game.connect("menu_close", modal, "hide")


func resize(height):
    footer = height - 145
    sheet.rect_size = Vector2(WIDTH,height)
    paper.position = sheet.rect_size / 2 - Vector2(6,0)
    var texture_size = paper.texture.get_size()
    paper.scale = Vector2(height * 1.06 / texture_size.x, WIDTH * 1.08 / texture_size.y)
    if modal.visible:
        fit(get_viewport().get_visible_rect().size)


func fit(screen):
    last_size = screen
    var ratio = min(1.0,min(screen.x/(WIDTH+94.0),screen.y/(sheet.rect_size.y+46.0)))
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
    if not fonts.has(size):
        var face = host._font(size).duplicate()
        face.outline_size = 0
        fonts[size] = face
    var font = fonts[size]
    item.add_font_override("font",font)
    item.add_color_override("font_color",ink)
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
    var item = host.credits.duplicate(Node.DUPLICATE_SCRIPTS)
    item.localized = false
    item.translationKey = ""
    item.text = text
    item.name = operation+"_"+str(controls.size())
    item.set_meta("action",operation)
    item.rect_pivot_offset = Vector2.ZERO
    item.rect_position = Vector2(x,y)
    item.rect_size = Vector2(w,44)
    item.add_font_override("font",host._font(25 if operation == "close" else 22))
    for state in ["normal","hover","pressed","focus","disabled"]:
        item.add_stylebox_override(state,host.credits.get_stylebox("focus"))
    item.disabled = disabled or (store.busy and operation != "close")
    if disabled and operation in ["local","online"]:
        item.add_color_override("font_color_disabled",host.credits.get_color("font_color_hover"))
    elif item.disabled:
        item.modulate.a = 0.52
    item.mouse_default_cursor_shape = Control.CURSOR_ARROW if item.disabled else Control.CURSOR_POINTING_HAND
    item.connect("pressed",self,"clicked",[operation,sha])
    content.add_child(item)
    controls.append(item)
    return item


func line(y):
    var bar = TextureRect.new()
    bar.texture = host.credits.get_parent().get_node("Divider1").texture
    bar.expand = true
    bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
    bar.rect_position = Vector2(46,y)
    bar.rect_size = Vector2(WIDTH-92,3)
    content.add_child(bar)


func refresh(message):
    if message==store.UPGRADED and not modal.visible and store.prepared and store.selected_valid():
        host.show_installed(message)
    if is_instance_valid(content):
        sheet.remove_child(content)
        content.queue_free()
    displayed.clear()
    controls.clear()
    content = Control.new()
    sheet.add_child(content)
    content.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    var count = store.catalog.size() if online else store.local.size()
    if not online and not store.local.has(store.launcher.DEFAULT_SHA):
        count += 1
    var rows_needed = clamp(count,2,PAGE) if store.installed and confirm.empty() else PAGE
    resize(HEIGHT - (PAGE-rows_needed)*76)
    label("AI 辅助",57,31,180,34,50)
    button("关闭",780,footer+59,126,"close")
    line(94)
    if not store.installed:
        label("准备模型",360,232,240,29,54).align = Label.ALIGN_CENTER
        if not store.busy:
            button("重新准备",354,372,252,"prepare")
        status = label(message,54,303,852,21,42)
        status.align = Label.ALIGN_CENTER
        return
    label("AI 已停用" if store.launcher.disabled else "当前使用    " + store.display_name(store.current),274,36,624,22,45)
    if confirm != "":
        confirmation()
        return
    button("本地权重",48,112,165,"local","",not online)
    button("天梯权重",225,112,165,"online","",online)
    button("导入权重",568,112,166,"import")
    button("刷新天梯",746,112,166,"refresh")
    rows()
    line(footer)
    var note = message if message != "" else store.problem
    if note.empty() and store.current == store.launcher.DEFAULT_SHA:
        note = "适用开局    收割者 · 惊喜袋（随机开局）"
    if note.empty() and store.current == store.RELIC_SHA:
        note = "适用开局    收割者 · 遗物箱"
    status = label(note,55,footer+8,862,19,40)
    button("清理组件",48,footer+59,146,"remove").hint_tooltip = "仅清理运行组件；个人权重请在本地列表逐项删除。"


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
        button("上一页",270,footer+59,142,"previous","",page == 0)
        label("%d / %d" % [page+1,pages],425,footer+59,110,21,44).align = Label.ALIGN_CENTER
        button("下一页",548,footer+59,142,"next","",page+1 == pages)
    if keys.empty():
        label("点击「刷新天梯」查看可下载的权重。",90,218,780,23,52).align = Label.ALIGN_CENTER
    for i in range(page*PAGE, min(keys.size(), (page+1)*PAGE)):
        var sha = keys[i]
        displayed.append(sha)
        var y = 172 + (i%PAGE)*76
        if i%PAGE != 0:
            line(y-4)
        label(store.display_name(sha),56,y,535,22,36).hint_tooltip = store.display_name(sha) + "  " + sha
        var detail = "本地已保存" if store.local.has(sha) else "随包默认，可恢复"
        if store.catalog.has(sha):
            var info = store.catalog[sha]
            detail = ("官方发布" if info.get("origin") == "official" else "已审核天梯") + " · " + info.version
        if store.local.get(sha,store.SIZE) != store.SIZE:
            detail = "大小异常"
        label(detail,56,y+37,535,17,30).hint_tooltip = sha
        if not store.local.has(sha):
            if sha == store.launcher.DEFAULT_SHA:
                button("恢复",770,y+12,142,"restore",sha)
            else:
                button("下载",770,y+12,142,"download",sha,not store.catalog_fresh)
        elif online:
            label("正在使用" if sha == store.current else "已下载",612,y+12,142,21,44).align = Label.ALIGN_CENTER
            button("本地管理",770,y+12,142,"local")
        else:
            if sha == store.current:
                label("正在使用",612,y+12,142,21,44).align = Label.ALIGN_CENTER
            else:
                button("使用",612,y+12,142,"use",sha,store.local[sha] != store.SIZE)
            button("删除",770,y+12,142,"delete",sha,store.current.empty() and not store.launcher.disabled)


func confirmation():
    if confirm == "disable-and-delete":
        label("停用 AI 并删除当前权重？",52,140,853,27,46)
        label(store.display_name(selected),52,212,853,23)
        label("确认后停止自动，清除当前选择，并仅删除这份本地权重。",52,270,853)
        label("AI 保持停用；恢复、下载或导入后，须明确点击「使用」。",52,330,853)
        label("SHA256  " + selected,52,399,855,18)
        button("取消",472,485,158,"back")
        button("停用并删除",661,485,194,"confirm",selected)
        return
    if confirm == "remove":
        label("清理组件？",52,161,828,28,48)
        label("仅移除已核验的运行文件，保留本地权重、设置和游戏存档。",52,246,853)
        label("如本局已使用 AI，请重启游戏后再清理。",52,304,853)
        label("如需移除整个插件，清理后请回到 Mod 管理器卸载 AI 辅助。",52,362,853)
    else:
        var download = confirm == "download"
        label("从 GitHub 下载权重？" if download else "删除本地权重？",52,140,853,27,46)
        label(store.display_name(selected),52,212,853,23)
        if download:
            label(store.catalog[selected].url,52,270,853,18)
            label("下载后将校验文件摘要和模型结构。",52,330,853)
        else:
            label("只删除下方摘要对应的本地权重及其名称记录，不影响远程发行。",52,318,853)
        label("SHA256  " + selected,52,399,855,18)
    button("取消",472,485,158,"back")
    var action = {"download":"确认下载","remove":"确认清理","delete":"确认删除"}
    button(action[confirm],661,485,194,"confirm",selected)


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
            if operation == "delete":
                if not store.local.has(sha):
                    refresh("所选本地权重不存在。")
                    return
                online = false
                page = 0
            if operation == "download" and not store.catalog.has(sha):
                refresh("目录已变化，请刷新后再试。")
                return
            selected = sha
            confirm = "disable-and-delete" if operation == "delete" and sha == store.current else operation
            refresh("")
        "confirm":
            if was == "remove":
                store.runtime.start(store,"remove")
            elif selected != sha:
                refresh("选择已变化，请重试。")
            elif was == "download":
                store.fetch(sha)
            elif was == "disable-and-delete":
                host._close()
                if host.auto_play or not host.launcher.closing.empty() or host.launcher.session != "":
                    refresh("正在停止自动，请会话退出后再次确认。")
                    return
                store.choose("disable-and-delete",sha)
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
        picker.window_title = "导入权重"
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
