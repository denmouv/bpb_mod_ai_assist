extends Reference


func verify(test, mod):
    var native = load("res://Interface/PopupMessage.tscn").instance()
    var source = native.get_node("Label/Sheet")
    test._check(mod.paper is NinePatchRect and mod.paper.texture == source.texture, "native paper texture")
    test._check(mod.paper.patch_margin_left == source.patch_margin_left and mod.paper.patch_margin_right == source.patch_margin_right, "native paper margins")
    test._check(abs(mod.paper.rect_size.y * mod.paper.rect_scale.y - mod.popup.rect_size.y) < 1, "strip paper fits single row")
    test._check(mod.run.flat and mod.run.get_stylebox("hover") == mod.credits.get_stylebox("focus"), "flat button")
    test._check(not mod.run.localized and mod.run.translationKey == "", "custom caption")
    test._check(mod.run.get_font("font").outline_size == mod.credits.get_font("font").outline_size, "outline")
    test._check(mod.run.get_color("font_color_hover") == mod.credits.get_color("font_color_hover"), "hover color")
    mod.run.emit_signal("mouse_entered")
    test._check(mod.run.hovers == 1, "native hover handler")
    native.free()
