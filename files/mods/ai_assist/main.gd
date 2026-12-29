extends "res://mods/ai_assist/ui.gd"
const Policy = preload("res://mods/ai_assist/policy.gd")
const Steps = preload("res://mods/ai_assist/steps.gd")
const ENDPOINT = "http://127.0.0.1:8765/decide"
var policy = Policy.new()
var steps = Steps.new()
var http
var counter = 0
var ticket = ""
var signature = ""
var next_check = 0
var from_menu = false
var choices = []
var objects = []
var current = {}
var auto_play = false
var next_step = 0
var settle = 0
var remaining = 0
var use_service = false


func _available():
    return active and game.isShopActive() and not combat.visible and game.draggedItem == null and not game.isMenuOpen() and not game.canCancelSwitch and not blocker.isActive() and not game.replacementPending and game.inventoryEditMode == 0 and not steps.pulling(game.rerollRope)


func _input(event):
    if auto_play and event.is_pressed() and not event.is_echo():
        _stop()
        _cancel()
        _show("已接管", "自动操作已停止。需要时可以重新分析。")


func _notification(what):
    if what == NOTIFICATION_WM_FOCUS_OUT and active and is_instance_valid(popup):
        _close()


func _process(_delta):
    if not _install():
        return
    entry.visible = not popup.visible and _available()
    if not popup.visible or from_menu:
        return
    if not _available():
        _close()
        return
    for row in frames.rows:
        if row.get("refresh", false):
            row.node = steps.rope_tag(game.rerollRope)
    var now = OS.get_ticks_msec()
    if settle > 0:
        if now >= settle:
            settle = 0
            if use_service:
                _ask()
            else:
                _offline()
        return
    if signature != "" and now >= next_check:
        next_check = now + 250
        if not _unchanged():
            _fail(STALE)
            return
    if auto_play and next_step > 0:
        run.text = "接管  %.1f 秒" % [max(0, next_step - now) / 1000.0]
        if now >= next_step:
            _execute()


func _item(item):
    var result = {"gid": item.getIndex(), "name": item.getName(), "label": item.getTranslatedName(true),
        "bag": item.isBag(), "weapon": item.isWeapon(), "shape": []}
    var shape = item.getExtensionCells() if item.isBag() else item.getCollisionCells()
    if not shape.empty():
        var box = Rect2(shape[0], Vector2.ZERO)
        for cell in shape:
            box = box.expand(cell)
        for y in range(int(box.size.y) + 1):
            var line = []
            for x in range(int(box.size.x) + 1):
                line.append(1 if box.position + Vector2(x, y) in shape else 0)
            result.shape.append(line)
    return result

func _pairs(cells):
    var pairs = []
    for cell in cells:
        pairs.append([int(cell.x), int(cell.y)])
    return pairs

func _snapshot():
    if not _available() or steps.has_grid_items(game):
        return {}
    var state = {"round": game.curRound, "gold": game.getGold(), "class_id": game.curClass,
        "reroll_cost": shop.getRerollCost(), "choose_one": shop.chooseOneShop,
        "can_combat": game.isSwitchToCombatPossible(), "trade_active": game.SELLBOX.tradeNode.isTradeActive(),
        "shop": [], "board": [], "storage": []}
    state.can_reroll = steps.can_pull(game, shop, util)
    var owned = []
    for item in game.PLAYER.INVENTORY.getItems() + game.STORAGEBOX.getItems():
        if not is_instance_valid(item):
            return {}
        if not item.placed and not item.visible:
            continue
        var row = _item(item)
        row.index = owned.size()
        owned.append(item)
        row.locked = item.isLocked()
        row.sell_price = item.getSellPrice()
        row.gems = []
        for gem in item.getGemsNoNull():
            row.gems.append(gem.getName())
        if item.placed:
            if item.occupiedCells.empty():
                return {}
            var pos = item.getTopLeftCell()
            row.x = int(pos.x)
            row.y = int(pos.y)
            row.rot = item.getFaceDirection() * 90
            row.cells = _pairs(item.occupiedCells)
            state.board.append(row)
        else:
            state.storage.append(row)
    for slot in range(shop.slots.size()):
        var offer = shop.slots[slot]
        if offer.bought or not is_instance_valid(offer.item) or offer.item in owned:
            continue
        var row = _item(offer.item)
        row.slot = slot
        row.price = offer.item.getSalePrice() if offer.onSale else offer.item.getPrice()
        if offer.free:
            row.price = 0
        row.buyable = row.price <= state.gold and offer.item.isPickingPossible()
        row.sale = offer.onSale
        row.reserved = offer.reserved
        state.shop.append(row)
    return state


func _identity():
    # 不外发实例号。本地防止两件同款在等待时换位。
    var ids = []
    for item in game.PLAYER.INVENTORY.getItems() + game.STORAGEBOX.getItems():
        if is_instance_valid(item) and (item.placed or item.visible):
            ids.append(item.get_instance_id())
    for offer in shop.slots:
        if not offer.bought and is_instance_valid(offer.item):
            ids.append(offer.item.get_instance_id())
    return ids


func _unchanged():
    return signature != "" and signature == JSON.print(_snapshot()) and objects == _identity()


func _node(action):
    if action.has("slot"):
        return shop.slots[int(action.slot)].item
    if action.has("index"):
        var items = game.PLAYER.INVENTORY.getItems() + game.STORAGEBOX.getItems()
        for item in items:
            if is_instance_valid(item) and item.get_instance_id() == objects[int(action.index)]:
                return item
    return null


func _highlight():
    frames.clear()
    var lines = {}
    for choice in choices:
        var node
        var text = {"buy":"买","freeze":"保留","sell":"卖","place":"放","store":"收","lock":"锁","combat":"开战","reroll":"刷新"}[choice.type]
        if choice.type == "reroll":
            node = steps.rope_tag(game.rerollRope)
        elif choice.type == "combat":
            node = game.startCombatButton
        else:
            node = _node(choice).sprite
            var row = policy.target(current, choice)
            if choice.type == "lock" and row.locked:
                text = "解锁"
            if choice.type == "freeze" and row.reserved:
                text = "解冻"
            if choice.has("x"):
                for cell in policy.cells(row.shape, choice.x, choice.y, choice.rot):
                    frames.rows.append({"node": game.PLAYER.INVENTORY.tilemap, "p": choice.probability, "cell": cell, "label": ""})
        var line = lines.get(node, 0)
        frames.rows.append({"node": node, "p": choice.probability, "line": line, "refresh": choice.type == "reroll",
            "label": "%s %.1f%%" % [text, choice.probability * 100]})
        lines[node] = line + 1


func _show(source, message):
    status.text = source
    note.get_parent().scroll_vertical = 0
    note.text = message


func _open():
    if _available():
        _present(false)
        _offline()


func _present(menu):
    from_menu = menu
    popup.rect_position = (get_viewport().get_visible_rect().size - popup.rect_size) / 2
    popup.show()
    entry.hide()
    offline.disabled = menu
    ask.disabled = menu


func _read():
    _cancel()
    if steps.has_grid_items(game):
        _fail("请先切回普通储物箱，以免选错堆叠中的同款物品。")
        return false
    current = _snapshot()
    if current.empty():
        _fail(STALE)
        return false
    signature = JSON.print(current)
    objects = _identity()
    return true


func _offline():
    use_service = false
    if _read():
        var actions = policy.offline(current)
        if actions.empty():
            _fail("没有可推荐的操作。请自行检查摆放与商店。")
            return
        _offer("离线规则", actions, "按可用空间、武器短缺、扩容与折扣分配权重。百分比是规则偏好，不代表胜率。")


func _offer(source, actions, advice):
    var visible = policy.visible_choices(current, actions)
    if visible == null:
        _fail("动作或概率不符合当前盘面和协议，请核对本机服务。")
        return
    if visible.empty():
        _fail("没有概率超过 5% 的操作。")
        return
    choices = visible
    var message = ""
    for choice in choices:
        message += "%.1f%%   %s\n" % [choice.probability * 100, policy.describe(current, choice)]
    _show("%s  /  第 %d 回合  /  %d 金" % [source, current.round, current.gold], message + "\n" + advice)
    _highlight()
    single.disabled = false
    single.text = {"sell":"确认卖出", "combat":"确认开战"}.get(choices[0].type, "确认首选")
    run.disabled = choices[0].type in ["sell", "combat"]
    if run.disabled:
        _stop()
    elif auto_play:
        next_step = OS.get_ticks_msec() + int(delay * 1000)


func _start():
    if choices.empty() or run.disabled or not _unchanged():
        return
    remaining = 10
    auto_play = true
    next_step = OS.get_ticks_msec() + int(delay * 1000)


func _stop():
    auto_play = false
    settle = 0
    next_step = 0
    run.text = "本轮自动 · 可花金"


func _confirm():
    _stop()
    _execute()


func _execute():
    if choices.empty() or not _unchanged():
        _fail(STALE)
        return
    var choice = choices[0]
    if auto_play and choice.type in ["sell", "combat"]:
        _stop()
        return
    var item = _node(choice)
    var caption = policy.describe(current, choice)
    _cancel()
    if not steps.apply(game, shop, choice, item, util):
        _fail("游戏拒绝了这一步，请检查盘面后手动操作。")
        return
    remaining -= 1
    if remaining <= 0 or choice.type == "combat":
        _stop()
    next_step = 0
    if auto_play:
        settle = OS.get_ticks_msec() + 950
    _show("已交给游戏处理", caption + ("\n等待下一次分析…" if auto_play else "\n继续前请重新分析。"))


func _ask():
    use_service = true
    if not _read():
        return
    counter += 1
    ticket = "%d-%d" % [OS.get_ticks_msec(), counter]
    var payload = {"schema": "bpb.decision.v1", "request_id": ticket, "mode": "assist", "state": current}
    http = HTTPRequest.new()
    http.max_redirects = 0
    http.body_size_limit = 16384
    http.timeout = 45
    add_child(http)
    http.connect("request_completed", self, "_received", [ticket])
    ask.disabled = true
    _show("正在询问本机 AI", "等待本机服务，最多 45 秒。关闭窗口或切回离线规则可取消等待。")
    var error = http.request(ENDPOINT, ["Content-Type: application/json"], true, HTTPClient.METHOD_POST, JSON.print(payload))
    if error != OK:
        _fail("无法发送请求。请确认本机策略服务已启动。")


func _valid(reply):
    return typeof(reply) == TYPE_DICTIONARY and reply.get("schema") == "bpb.action.v1" and reply.get("request_id") == ticket and typeof(reply.get("actions")) == TYPE_ARRAY and typeof(reply.get("advice")) == TYPE_STRING and reply.advice.length() <= 800 and not reply.advice.strip_edges().empty()


func _received(result, code, _headers, body, expected):
    if expected != ticket or not active:
        return
    http.queue_free()
    http = null
    ask.disabled = false
    if not _unchanged():
        _fail(STALE)
    elif result != HTTPRequest.RESULT_SUCCESS or code != 200:
        _fail("本机 AI 未返回建议。请运行 python advisor.py 并检查终端输出。也可点击「离线规则」。")
    else:
        var reply = JSON.parse(body.get_string_from_utf8())
        if reply.error != OK or not _valid(reply.result):
            _fail("回复格式有误。请检查协议版本、请求编号和建议文本。")
        else:
            _offer("本机 AI", reply.result.actions, reply.result.advice.strip_edges())
    ticket = ""


func _cancel():
    ticket = ""
    signature = ""
    choices = []
    frames.clear()
    run.disabled = true
    single.disabled = true
    if is_instance_valid(http):
        http.cancel_request()
        http.queue_free()
        http = null
    ask.disabled = false


func _fail(message):
    _stop()
    _cancel()
    _show("已停止", message)


func _close():
    if not is_instance_valid(popup):
        return
    dragging = false
    _stop()
    _cancel()
    popup.hide()


func bpb_configure():
    if not active or not _install():
        return false
    _close()
    _present(true)
    _show("游戏内使用说明", GUIDE + "\n等待间隔是每次自动执行前的倒计时。可切换常亮白框。默认使用离线规则。")
    return true


func bpb_can_unload():
    return true


func bpb_unload():
    active = false
    set_process(false)
    set_process_input(false)
    game.disconnect("menu_close", self, "_close")
    _close()
    if is_instance_valid(entry):
        entry.hide()
    return true
