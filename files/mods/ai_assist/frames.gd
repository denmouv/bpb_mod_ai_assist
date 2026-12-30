extends Node2D
# 不接收输入。矩形用当前画布坐标定位，滚动和动画中跟随物品。
var rows = []
var font
var ink
var pulse = true


func _process(_delta):
    if not rows.empty():
        update()


func clear():
    rows.clear()
    update()


func _rect(row):
    var node = row.node
    var transform = node.get_global_transform_with_canvas()
    if row.has("bounds"):
        var bounds = row.bounds
        var area = Rect2(transform.xform(node.map_to_world(bounds.position)), Vector2.ZERO)
        for point in [bounds.end, bounds.position + Vector2(bounds.size.x, 0), bounds.position + Vector2(0, bounds.size.y)]:
            area = area.expand(transform.xform(node.map_to_world(point)))
        return area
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
        var rect = _rect(row).grow(-2 if row.has("bounds") else 5)
        var weight = sqrt(row.p)
        var opacity = 0.22 + (0.35 + wave * 0.43) * weight
        var width = 1.5 + weight * 5
        var color = Color(1, 0.83, 0.37, opacity) if row.get("planned", false) else Color(1, 1, 1, opacity)
        draw_rect(rect, color, false, width)
        if row.label != "":
            var offset = rect.position + Vector2(0, row.line * 31)
            draw_string(font, offset + Vector2(8, 23), row.label, ink)


# 按旋转后的实际占格取单个外接矩形。绘制时再转画布坐标，跟随棋盘缩放。
func destination(host, action):
    var target = host.policy.target(host.current, action)
    var cells = host.policy.cells(target.shape, action.x, action.y, action.rot)
    var box = Rect2(cells[0], Vector2.ONE)
    for cell in cells:
        box = box.merge(Rect2(cell, Vector2.ONE))
    rows.append({"node": host.game.PLAYER.INVENTORY.tilemap, "bounds": box,
        "planned": true, "p": 1.0, "label": ""})


# 白框和概率跟随动作目标。浅金框只显示已选中动作的落位，每件一个外接矩形。
func highlight(host, choices, planned = null):
    clear()
    if planned != null and planned.type == "arrange":
        for pose in planned.plan.placements:
            destination(host, pose)
    elif planned != null and planned.has("x"):
        destination(host, planned)
    var lines = {}
    for choice in choices:
        if choice.type == "store_all" or choice.probability < 0.10:
            continue
        var node
        var text = {"buy":"买","freeze":"保留","sell":"卖","trade":"换","socket":"镶","unsocket":"摘","place":"放","store":"收","lock":"锁","combat":"开战","reroll":"刷新"}[choice.type]
        if choice.type == "reroll":
            node = host.steps.rope_tag(host.game.rerollRope)
        elif choice.type == "combat":
            node = host.game.startCombatButton
        else:
            node = host._node(choice).sprite
            var row = host.policy.target(host.current, choice)
            if choice.type == "lock" and row.locked:
                text = "解锁"
            if choice.type == "freeze" and row.reserved:
                text = "解冻"
        var line = lines.get(node, 0)
        rows.append({"node": node, "p": choice.probability, "line": line, "refresh": choice.type == "reroll",
            "label": "%s %.1f%%" % [text, choice.probability * 100]})
        lines[node] = line + 1
