extends Node
# 默认离线、只提示。仅在玩家打开面板的当前商店读取自己的盘面。
const Frames = preload("res://mods/ai_assist/frames.gd")
const CFG = "user://ai_assist.cfg"
const STALE = "盘面已变化。请放下物品，再重新分析。"
const GUIDE = "在商店点左上角「AI 辅助」，默认仅提示。概率超过 5% 的选项会标白框，越亮越粗表示策略越倾向于它。点击或按键可接管。"
const PRIVACY = "仅「本机 AI」把盘面发往 127.0.0.1:8765。先确认本机服务可信。接云端模型会转发盘面并可能收费。"
var sheet
var credits
var heading
var close_button
var paper
var title
var fonts = {}
onready var game = get_node("/root/Game")
onready var shop = get_node("/root/Main/Shop")
onready var combat = get_node("/root/Main/Combat")
onready var util = get_node("/root/Util")
onready var blocker = get_node("/root/InputBlocker")
var active = true
var entry
var popup
var status
var note
var offline
var ask
var frames
var run
var single
var wait_text
var flashing
var dragging = false
var drag_offset
var delay = 3.0

func _ready():
    pause_mode = Node.PAUSE_MODE_PROCESS
    game.connect("menu_close", self, "_close")
    _install()


func _install():
    if is_instance_valid(entry):
        return true
    if not is_instance_valid(game.options):
        return false
    sheet = game.options.get_node("Sheet")
    credits = sheet.get_node("CreditsButton")
    heading = sheet.get_node("Header")
    var layer = CanvasLayer.new()
    layer.layer = 96
    add_child(layer)
    frames = Frames.new()
    frames.font = _font(21)
    frames.ink = credits.get_color("font_color")
    layer.add_child(frames)
    entry = _button(layer, "AI 辅助", 30, 36, 153, "_open", 27)
    entry.hide()
    popup = Control.new()
    layer.add_child(popup)
    popup.rect_size = Vector2(630, 774)
    popup.hide()
    popup.connect("gui_input", self, "_drag")
    _paper()
    title = _label("AI 辅助", 73, 42, 484, 60, 39, true, true)
    _divider(109)
    status = _label("", 60, 125, 510, 35, 23, true)
    var scroll = ScrollContainer.new()
    popup.add_child(scroll)
    scroll.rect_position = Vector2(64, 173)
    scroll.rect_size = Vector2(505, 198)
    scroll.scroll_horizontal_enabled = false
    scroll.theme = load("res://Interface/ScrollbarTheme.tres")
    note = _label("", 0, 0, 464, 192, 23, false, false, scroll)
    note.rect_min_size.x = 464
    _divider(385)
    offline = _button(popup, "离线规则", 60, 397, 240, "_offline")
    ask = _button(popup, "本机 AI", 323, 397, 245, "_ask")
    single = _button(popup, "确认首选", 60, 450, 240, "_confirm")
    run = _button(popup, "本轮自动 · 可花金", 323, 450, 245, "_start")
    _divider(507)
    _button(popup, "-", 60, 519, 48, "_less", 32)
    wait_text = _label("", 108, 523, 162, 41, 23, true)
    _button(popup, "+", 270, 519, 48, "_more", 32)
    flashing = _button(popup, "", 323, 519, 245, "_toggle")
    _label("自动仅本轮，花金无需再问。卖出、开战单独确认。点击或按键接管，按住标题可拖动。", 64, 584, 502, 64, 19)
    _label(PRIVACY, 64, 646, 502, 84, 18)
    popup.move_child(close_button, popup.get_child_count() - 1)
    var config = ConfigFile.new()
    if File.new().file_exists(CFG):
        if config.load(CFG) == OK:
            delay = clamp(float(config.get_value("ui", "delay", 3.0)), 0.5, 10.0)
            frames.pulse = bool(config.get_value("ui", "pulse", true))
        else:
            push_warning("AI 辅助配置读取失败，使用默认值")
    _settings(false)
    return true


func _settings(save = true):
    wait_text.text = "等待 %.1f 秒" % delay
    flashing.text = "白框呼吸" if frames.pulse else "白框常亮"
    if save:
        var config = ConfigFile.new()
        config.set_value("ui", "delay", delay)
        config.set_value("ui", "pulse", frames.pulse)
        if config.save(CFG) != OK:
            status.text = "设置保存失败，本次仍有效"


func _less():
    delay = max(0.5, delay - 0.5)
    _settings()


func _more():
    delay = min(10.0, delay + 0.5)
    _settings()


func _toggle():
    frames.pulse = not frames.pulse
    _settings()


func _paper():
    # 从提示窗取九宫格和关闭按钮。提示窗本身不入树，避免启动其计时器。
    var native = load("res://Interface/PopupMessage.tscn").instance()
    paper = native.get_node("Label/Sheet").duplicate(0)
    popup.add_child(paper)
    paper.show_behind_parent = false
    paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
    paper.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    close_button = native.get_node("CloseButton").duplicate(Node.DUPLICATE_SCRIPTS)
    popup.add_child(close_button)
    close_button.set_anchors_and_margins_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE)
    close_button.rect_position += Vector2(-49, 50)
    close_button.add_stylebox_override("focus", credits.get_stylebox("focus"))
    close_button.connect("pressed", self, "_close")
    native.free()


func _divider(y):
    var divider = TextureRect.new()
    divider.texture = sheet.get_node("Divider1").texture
    divider.expand = true
    divider.rect_position = Vector2(85, y)
    divider.rect_size = Vector2(460, 4)
    divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
    popup.add_child(divider)


func _font(size, header = false):
    var source = heading if header else credits
    var key = str(size) + str(header)
    if not fonts.has(key):
        var font = source.get_font("font").duplicate()
        font.font_data = util.chineseFont2 if header else util.chineseFont1
        font.size = size
        font.extra_spacing_top = 0
        font.extra_spacing_bottom = 0
        if not header and size <= 21:
            font.outline_size = 2
        fonts[key] = font
    return fonts[key]


func _label(text, x, y, w, h, size, center = false, header = false, parent = null):
    var source = heading if header else credits
    var label = Label.new()
    label.autowrap = true
    label.align = Label.ALIGN_CENTER if center else Label.ALIGN_LEFT
    label.valign = Label.VALIGN_CENTER if center else Label.VALIGN_TOP
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    label.add_font_override("font", _font(size, header))
    label.add_color_override("font_color", source.get_color("font_color"))
    if parent == null:
        parent = popup
    parent.add_child(label)
    label.rect_position = Vector2(x, y)
    label.rect_size = Vector2(w, h)
    label.text = text
    return label


func _button(parent, text, x, y, w, method, size = 24):
    # 保留原版 FocusGrabbingControl 的悬停、焦点与点击反应，不复制制作名单的信号连接。
    var button = credits.duplicate(Node.DUPLICATE_SCRIPTS)
    button.name = "Assist" + method
    button.localized = false
    button.translationKey = ""
    button.text = text
    button.rect_pivot_offset = Vector2.ZERO
    button.rect_position = Vector2(x, y)
    button.rect_size = Vector2(w, 51)
    for state in ["normal", "hover", "pressed", "focus", "disabled"]:
        button.add_stylebox_override(state, credits.get_stylebox("focus"))
    button.connect("pressed", self, method)
    parent.add_child(button)
    button.add_font_override("font", _font(size))
    return button


func _drag(event):
    if event is InputEventMouseButton and event.button_index == BUTTON_LEFT:
        dragging = event.pressed and event.position.y < 110
        drag_offset = event.position
    elif event is InputEventMouseMotion and dragging:
        var limit = get_viewport().get_visible_rect().size - popup.rect_size
        var point = popup.get_global_mouse_position() - drag_offset
        popup.rect_position = Vector2(clamp(point.x, 0, limit.x), clamp(point.y, 0, limit.y))
