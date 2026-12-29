extends Node
# 默认离线、只提示。仅在玩家打开面板的当前商店读取自己的盘面。
const Frames = preload("res://mods/ai_assist/frames.gd")
const CFG = "user://ai_assist.cfg"
const STALE = "盘面已变化。请放下物品，再重新分析。"
const GUIDE = "在商店点左上角「AI 辅助」，默认仅提示。概率超过 5% 的选项会标白框，越亮越粗表示策略越倾向于它。点击或按键可接管。"
const PRIVACY = "仅「本机 AI」把盘面发往 127.0.0.1:8765。先确认本机服务可信。接云端模型会转发盘面并可能收费。"
const CREAM = Color("#fff2d3")
const GOLD = Color("#ffd580")
const SOFT = Color("#d5c4b0")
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
    var layer = CanvasLayer.new()
    layer.layer = 96
    add_child(layer)
    frames = Frames.new()
    frames.font = _font(19)
    layer.add_child(frames)
    entry = _button(layer, "AI 辅助", 30, 36, 153, "_open")
    entry.hide()
    popup = Panel.new()
    popup.add_stylebox_override("panel", _frame("#32241f", "#d59c52"))
    layer.add_child(popup)
    popup.rect_size = Vector2(538, 708)
    popup.hide()
    popup.connect("gui_input", self, "_drag")
    _label("AI 辅助", 22, 16, 176, 49, 32, GOLD)
    _label("按住标题拖动", 182, 23, 197, 39, 19, SOFT)
    _button(popup, "关闭", 400, 15, 116, "_close")
    status = _label("", 22, 76, 494, 42, 21, SOFT)
    var scroll = ScrollContainer.new()
    popup.add_child(scroll)
    scroll.rect_position = Vector2(22, 122)
    scroll.rect_size = Vector2(494, 212)
    scroll.scroll_horizontal_enabled = false
    note = _label("", 0, 0, 450, 206, 23, CREAM, scroll)
    note.rect_min_size.x = 450
    offline = _button(popup, "离线规则", 22, 349, 236, "_offline")
    ask = _button(popup, "本机 AI", 277, 349, 239, "_ask")
    single = _button(popup, "确认首选", 22, 410, 236, "_confirm")
    run = _button(popup, "本轮自动 · 可花金", 277, 410, 239, "_start")
    _button(popup, "-", 22, 471, 52, "_less")
    wait_text = _label("", 90, 481, 162, 38, 21, GOLD)
    _button(popup, "+", 246, 471, 52, "_more")
    flashing = _button(popup, "", 318, 471, 198, "_toggle")
    _label("自动仅本轮，花金无需再问。卖出、开战单独确认。点击或按键接管。", 22, 537, 490, 70, 19, CREAM)
    _label(PRIVACY, 22, 607, 490, 95, 18, SOFT)
    game.connect("menu_close", self, "_close")
    var config = ConfigFile.new()
    if File.new().file_exists(CFG):
        if config.load(CFG) == OK:
            delay = clamp(float(config.get_value("ui", "delay", 3.0)), 0.5, 10.0)
            frames.pulse = bool(config.get_value("ui", "pulse", true))
        else:
            push_warning("AI 辅助配置读取失败，使用默认值")
    _settings(false)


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


func _frame(bg, border):
    var style = StyleBoxFlat.new()
    style.bg_color = Color(bg)
    style.border_color = Color(border)
    style.set_border_width_all(2)
    style.set_corner_radius_all(12)
    return style


func _font(size):
    var font = DynamicFont.new()
    font.font_data = util.chineseFont1
    font.size = size
    return font


func _label(text, x, y, w, h, size, color, parent = null):
    var label = Label.new()
    label.autowrap = true
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    label.add_font_override("font", _font(size))
    label.add_color_override("font_color", color)
    if parent == null:
        parent = popup
    parent.add_child(label)
    label.rect_position = Vector2(x, y)
    label.rect_size = Vector2(w, h)
    label.text = text
    return label


func _button(parent, text, x, y, w, method):
    var button = Button.new()
    button.text = text
    button.add_font_override("font", _font(22))
    button.add_stylebox_override("normal", _frame("#53382a", "#cf995e"))
    button.add_stylebox_override("hover", _frame("#70472c", "#ffdc86"))
    button.add_stylebox_override("pressed", _frame("#412921", "#ffdc86"))
    button.add_color_override("font_color", CREAM)
    button.add_stylebox_override("disabled", _frame("#3e312c", "#746151"))
    button.add_color_override("font_color_disabled", Color("#a99b89"))
    button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    button.focus_mode = Control.FOCUS_NONE
    button.connect("pressed", self, method)
    parent.add_child(button)
    button.rect_position = Vector2(x, y)
    button.rect_size = Vector2(w, 50)
    return button

func _drag(event):
    if event is InputEventMouseButton and event.button_index == BUTTON_LEFT:
        dragging = event.pressed and event.position.y < 72
        drag_offset = event.position
    elif event is InputEventMouseMotion and dragging:
        var limit = get_viewport().get_visible_rect().size - popup.rect_size
        var point = popup.get_global_mouse_position() - drag_offset
        popup.rect_position = Vector2(clamp(point.x, 0, limit.x), clamp(point.y, 0, limit.y))
