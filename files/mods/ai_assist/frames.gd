extends Node2D
# 不接收输入。矩形用当前画布坐标定位，滚动和动画中跟随物品。
var rows = []
var font
var pulse = true


func _process(_delta):
    if not rows.empty():
        update()


func clear():
    rows.clear()
    update()


func _rect(row):
    var node = row.node
    if row.has("cell"):
        var pos = node.get_global_transform_with_canvas().xform(node.map_to_world(row.cell))
        return Rect2(pos, node.cell_size)
    var transform = node.get_global_transform_with_canvas()
    if node is Control:
        return Rect2(transform.origin, node.rect_size * transform.get_scale())
    if node is Sprite:
        var box = node.get_rect()
        var area = Rect2(transform.xform(box.position), Vector2.ZERO)
        for point in [box.end, box.position + Vector2(box.size.x, 0), box.position + Vector2(0, box.size.y)]:
            area = area.expand(transform.xform(point))
        return area
    return Rect2(transform.origin - Vector2(50, 45), Vector2(100, 90))


func _draw():
    var wave = (1.0 + sin(float(OS.get_ticks_msec()) * 0.005)) / 2.0 if pulse else 1.0
    for row in rows:
        if not is_instance_valid(row.node) or not row.node.is_visible_in_tree():
            continue
        var rect = _rect(row).grow(5)
        var weight = sqrt(row.p)
        var opacity = 0.22 + (0.35 + wave * 0.43) * weight
        var width = 1.5 + weight * 5
        draw_rect(rect, Color(0.13, 0.09, 0.03, 0.4), false, width + 3)
        draw_rect(rect, Color(1, 1, 1, opacity), false, width)
        if row.label != "":
            var offset = rect.position + Vector2(0, row.line * 31)
            draw_rect(Rect2(offset, Vector2(font.get_string_size(row.label).x + 16, 31)), Color(0.13, 0.09, 0.03, 0.9))
            draw_string(font, offset + Vector2(8, 23), row.label, Color.white)
