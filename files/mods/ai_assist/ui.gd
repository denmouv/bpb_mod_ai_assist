extends Node
# Local P3 strip. Its visibility never grants permission to execute a game action.
const Frames = preload("res://mods/ai_assist/frames.gd")
const CFG = "user://ai_assist.cfg"
const STALE = "盘面已变化，请重试。"
var credits
var heading
var paper
var fonts = {}
onready var game = get_node("/root/Game")
onready var shop = get_node("/root/Main/Shop")
onready var combat = get_node("/root/Main/Combat")
onready var util = get_node("/root/Util")
onready var blocker = get_node("/root/InputBlocker")
var active = true
var popup
var frames
var run
var less_button
var more_button
var installed_notice
var wait_text
var delay = 1.0


func _ready():
    pause_mode = Node.PAUSE_MODE_PROCESS
    game.connect("menu_close", self, "_menu_closed")
    _install()


func _install():
    if is_instance_valid(popup):
        return true
    if not is_instance_valid(game.options):
        return false
    var sheet = game.options.get_node("Sheet")
    credits = sheet.get_node("CreditsButton")
    heading = sheet.get_node("Header")
    var layer = CanvasLayer.new()
    layer.layer = 96
    add_child(layer)
    frames = Frames.new()
    frames.font = _font(21)
    frames.ink = credits.get_color("font_color")
    layer.add_child(frames)
    popup = Control.new()
    layer.add_child(popup)
    popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
    popup.rect_size = Vector2(286, 56)
    popup.hide()
    var native = load("res://Interface/PopupMessage.tscn").instance()
    paper = native.get_node("Label/Sheet").duplicate(0)
    popup.add_child(paper)
    paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
    paper.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    # 原版上下九切边合计 96 像素，保留纹理和切边，仅把纸张缩到单行高度。
    paper.rect_pivot_offset = Vector2.ZERO
    paper.rect_scale.y = popup.rect_size.y / max(popup.rect_size.y, paper.get_combined_minimum_size().y)
    native.free()
    run = _button("自动", 8, 4, 98, "_toggle_auto", 24)
    less_button = _button("-", 108, 4, 39, "_less", 26)
    wait_text = Label.new()
    popup.add_child(wait_text)
    wait_text.rect_position = Vector2(147, 4)
    wait_text.rect_size = Vector2(88, 47)
    wait_text.align = Label.ALIGN_CENTER
    wait_text.valign = Label.VALIGN_CENTER
    wait_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
    wait_text.add_font_override("font", _font(21))
    wait_text.add_color_override("font_color", credits.get_color("font_color"))
    more_button = _button("+", 236, 4, 42, "_more", 26)
    var config = ConfigFile.new()
    if File.new().file_exists(CFG):
        if config.load(CFG) == OK:
            delay = clamp(float(config.get_value("ui", "delay", 1.0)), 0.1, 10.0)
            frames.pulse = bool(config.get_value("ui", "pulse", true))
        else:
            push_warning("AI 辅助配置读取失败，使用默认值")
    _settings(false)
    return true


func _settings(save = true):
    wait_text.text = "%.1f 秒" % delay
    if save:
        var config = ConfigFile.new()
        config.set_value("ui", "delay", delay)
        # Preserve the existing outline appearance; no extra player control.
        config.set_value("ui", "pulse", frames.pulse)
        if config.save(CFG) != OK:
            push_warning("AI 辅助设置保存失败，本次仍有效")


func _less():
    delay = max(0.1, delay - (0.1 if delay <= 0.5 else 0.5))
    _settings()


func _more():
    delay = min(10.0, delay + (0.1 if delay < 0.5 else 0.5))
    _settings()


func _font(size):
    var key = str(size)
    if not fonts.has(key):
        var font = credits.get_font("font").duplicate()
        font.font_data = util.chineseFont1
        font.size = size
        font.extra_spacing_top = 0
        font.extra_spacing_bottom = 0
        if size <= 21:
            font.outline_size = 2
        fonts[key] = font
    return fonts[key]


func _button(text, x, y, w, method, size):
    # Same native FocusGrabbingControl as the original mod, without unrelated signals.
    var button = credits.duplicate(Node.DUPLICATE_SCRIPTS)
    button.name = "Assist" + method
    button.localized = false
    button.translationKey = ""
    button.text = text
    button.rect_pivot_offset = Vector2.ZERO
    button.rect_position = Vector2(x, y)
    button.rect_size = Vector2(w, 47)
    for state in ["normal", "hover", "pressed", "focus", "disabled"]:
        button.add_stylebox_override(state, credits.get_stylebox("focus"))
    button.connect("pressed", self, method)
    popup.add_child(button)
    button.add_font_override("font", _font(size))
    return button


func _strip_event(event):
    if not is_instance_valid(popup) or not popup.visible:
        return false
    if event is InputEventMouseButton:
        for button in [run, less_button, more_button]:
            if button.get_global_rect().has_point(event.position):
                return true
    elif event is InputEventKey and event.scancode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
        return popup.get_focus_owner() in [run, less_button, more_button]
    return false


func _position_strip():
    var bounds = get_viewport().get_visible_rect().size - popup.rect_size
    popup.rect_position = Vector2(min(18, max(0, bounds.x)), min(28, max(0, bounds.y)))


func show_installed(message):
    if is_instance_valid(installed_notice):
        installed_notice.queue_free()
    installed_notice = Label.new()
    installed_notice.text = message
    installed_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
    installed_notice.align = Label.ALIGN_CENTER
    installed_notice.valign = Label.VALIGN_CENTER
    installed_notice.add_font_override("font",_font(21))
    installed_notice.add_color_override("font_color",Color.white)
    var box = StyleBoxFlat.new()
    box.bg_color = Color(0.12,0.08,0.04,0.94)
    box.set_corner_radius_all(7)
    installed_notice.add_stylebox_override("normal",box)
    popup.get_parent().add_child(installed_notice)
    installed_notice.rect_size = Vector2(560,48)
    installed_notice.rect_position = Vector2(max(0,(get_viewport().get_visible_rect().size.x-560)/2),96)
    get_tree().create_timer(4.5).connect("timeout",installed_notice,"queue_free")
