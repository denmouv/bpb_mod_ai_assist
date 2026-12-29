extends Reference


func verify(test, mod):
    var native = load("res://Interface/PopupMessage.tscn").instance()
    var source = native.get_node("Label/Sheet")
    var x = native.get_node("CloseButton")
    test._check(mod.paper is NinePatchRect and mod.paper.texture == source.texture and mod.paper.patch_margin_left == source.patch_margin_left, "native nine patch")
    test._check(mod.close_button.texture_normal == x.texture_normal and mod.close_button.texture_hover == x.texture_hover, "native close")
    test._check(mod.title.get_font("font").font_data == mod.util.chineseFont2, "title")
    test._check(mod.frames.font.outline_size > 0 and mod.frames.ink == mod.credits.get_color("font_color"), "frame caption")
    test._check(mod.entry.flat and mod.entry.get_stylebox("hover") == mod.credits.get_stylebox("focus"), "flat button")
    test._check(not mod.entry.localized and mod.entry.translationKey == "", "custom caption")
    test._check(mod.entry.get_font("font").outline_size == mod.credits.get_font("font").outline_size, "outline")
    test._check(mod.entry.get_color("font_color_hover") == mod.credits.get_color("font_color_hover"), "hover color")
    test._check(mod.note.get_parent().theme == load("res://Interface/ScrollbarTheme.tres"), "scroll theme")
    mod.entry.emit_signal("mouse_entered")
    test._check(mod.entry.hovers == 1, "native hover handler")
    mod.close_button.emit_signal("pressed")
    test._check(mod.close_button.clicks == 1 and not mod.popup.visible, "native close handler")
    native.free()
