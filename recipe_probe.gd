extends Reference
# 隔离商店只在替身中模拟原版延迟重绑，不把脚本写入玩家工程。
const Fixture = preload("res://assist_fixture.gd")

class Product:
    var gid
    func getIndex():
        return gid


class Formula:
    var fusedItem = Product.new()
    var required = 1
    func getNumIngredients():
        return required


func uid(item):
    return str(item.get_instance_id())


func piece(game,gid,x,y,w,h,products):
    var item = Fixture.TestItem.new()
    item.game = game
    item.bag = gid==68
    item.gid = gid
    item.placed = true
    item.direction = 0
    if gid in [10,68]:
        item.sockets = []
    item.occupiedCells = []
    for j in range(h):
        for i in range(w):
            item.outline.append(Vector2(i,j))
            item.occupiedCells.append(Vector2(x+i,y+j))
    for n in products:
        var formula = Formula.new()
        formula.fusedItem.gid = n
        item.descriptor.recipes.append(formula)
    return item


func bind(base,index,material):
    base.curRecipe = base.descriptor.recipes[index]
    base.bondedIngredients = [material]
    material.bondedBaseItem = base


func unbind(base):
    for material in base.bondedIngredients:
        material.bondedBaseItem = null
    base.bondedIngredients.clear()
    base.curRecipe = null


func prime(test,mod):
    mod.auto_play = true
    mod.settle = 0
    test._check(mod._read(),"stable recipe snapshot")
    var placements = []
    for r in mod.current.board:
        placements.append({"index":r.index,"uid":r.uid,"gid":r.gid,"x":r.x,"y":r.y,"rot":r.rot})
    mod.layout_round = mod.current.round
    mod.layout_assets = {"before":mod.current.duplicate(true),"stamp":mod.recipes.stamp(mod.current),
        "plan":{"placements":placements,"storage":[]}}
    test._check(mod._ready_to_fight(),"initial geometry and bindings checked")


func order(mod,item,locked,expected):
    var action = {"type":"lock","uid":uid(item),"locked":locked,"probability":1}
    for row in mod.current.board:
        if row.uid == action.uid:
            action.index = row.index
    var reply = {"expected_special_bindings":mod.current.special_bindings,"phase":"recipe","highlights":[],"expected_bindings":expected}
    mod._offer(JSON.parse(JSON.print([action])).result,JSON.parse(JSON.print(reply)).result)


func finish(mod,expected):
    var reply = {"expected_special_bindings":mod.current.special_bindings,"phase":"combat","highlights":[],"expected_bindings":expected,"count":1000,"wins":500,"candidates":10}
    mod._offer([{"type":"combat","probability":1}],reply)


func verify(test,mod):
    var now = OS.get_ticks_msec()
    mod.recipes.tick(mod,now+100)
    test._check(mod.recipes.pending!=null and not mod._ready_to_fight(),"do not fight on a single read")
    mod.recipes.tick(mod,now+200)


func special(test,mod,board,broom,stone,sword,wanted):
    var actor = piece(mod.game,254,2,0,2,2,[])
    var material = piece(mod.game,0,2,0,1,1,[])
    material.sockets = []
    actor.sockets = []
    board.append(actor)
    board.append(material)
    bind(broom,2,stone)
    var link = [{"base":uid(actor),"inputs":[uid(material)]}]
    for gid in [279,280,342,254]:
        actor.gid = gid
        actor.bag = gid==254
        actor.lockable = actor.bag
        actor.contents = [material]
        actor.area = [material]
        material.bags = [actor] if actor.bag else []
        actor.bondedIngredients = [material]
        material.bondedBaseItem = actor
        var sample = mod._snapshot()
        test._check(not sample.empty() and sample.can_store_all,"special ownership does not block entry "+str(gid))
        test._check(JSON.print(sample.special_bindings)==JSON.print(link) and sample.bindings.size()==1,"separate special and normal "+str(gid))
        test._check(not sample.board[4].can_lock and not sample.board[5].can_lock and sample.board[1].can_lock,"isolated special protection "+str(gid))
        prime(test,mod)
        finish(mod,mod.current.bindings)
        test._check(mod.auto_play and mod.choices[0].type=="combat","natural binding can continue")
        mod._close()
        if not actor.bag:
            actor.cached = []
            sample = mod._snapshot()
            test._check(sample.board[4].special_zone==null and not sample.board[1].can_lock,"unstable coverage preserves original")
            actor.cached = null
            actor.area = [material,stone]
            sample = mod._snapshot()
            test._check(not sample.board[1].can_lock and not sample.board[2].can_lock,"covered ordinary group protected")
            unbind(actor)
            sample = mod._snapshot()
            test._check(sample.special_bindings.empty() and not sample.board[1].can_lock,"empty star still protects potential occupants")
    prime(test,mod)
    var pair = [mod.current.duplicate(true)]
    order(mod,broom,true,wanted)
    test._check(mod.auto_play and mod.choices[0].type=="lock","disjoint lock still allowed")
    mod._execute()
    unbind(broom)
    bind(sword,0,stone)
    verify(test,mod)
    test._check(mod.auto_play and mod._read() and mod._ready_to_fight(),"independent solution keeps occupied zone")
    pair.append(mod.current.duplicate(true))
    var output = File.new()
    test._check(output.open("res://special-pair.json",File.WRITE)==OK,"fixture replay frames")
    output.store_string(JSON.print(pair))
    output.close()
    finish(mod,wanted)
    test._check(not mod.choices.empty(),"verified ordinary and special")
    unbind(actor)
    mod._execute()
    test._check(not mod.auto_play and mod.game.startCombatButton.starts==0,"special binding drift cancels combat")
    unbind(sword)
    broom.locked = false
    actor.contents.clear()
    actor.area.clear()
    material.bags.clear()
    board.erase(actor)
    board.erase(material)
    actor.sprite.free()
    material.sprite.free()


func run(test,mod):
    var game = mod.game
    var inv = game.PLAYER.INVENTORY
    var storage = game.STORAGEBOX
    var old = [inv.items,storage.items,game.curRound,game.curClass,game.curLoadout,mod.shop.slots]
    var pack = piece(game,68,0,0,2,4,[])
    var broom = piece(game,3,1,0,1,4,[32,183,351,366])
    var stone = piece(game,10,0,0,1,1,[501,501])
    var sword = piece(game,1,0,1,1,2,[29,208,276,257])
    var twin = piece(game,10,0,3,1,1,[501,501])
    var board = [pack,broom,stone,sword]
    inv.items = board
    storage.items = []
    game.curRound = 7
    game.curClass = 1
    game.curLoadout = 2
    mod.shop.slots = []
    pack.contents = [stone,broom,sword]
    stone.adjacent = [broom,sword]
    broom.adjacent = [stone,sword]
    sword.adjacent = [broom,stone]
    for item in [broom,stone,sword,twin]:
        item.bags = [pack]
    bind(broom,2,stone)
    var wanted = [{"base":uid(sword),"product":29,"recipe":0,"inputs":[uid(stone)],"ready":true}]
    var initial = [{"base":uid(broom),"product":351,"recipe":2,"inputs":[uid(stone)],"ready":true}]
    var manager = mod.crafting
    manager.updatePending = true
    test._check(mod._snapshot().empty(),"deferred binding queue")
    manager.updatePending = false
    manager.itemsAvailablePending = [sword]
    test._check(mod._snapshot().empty(),"pending additions")
    manager.itemsAvailablePending = []
    manager.itemsRemovedPending = [stone]
    test._check(mod._snapshot().empty(),"pending removals")
    manager.itemsRemovedPending = []
    prime(test,mod)
    test._check(JSON.print(mod.current.bindings)==JSON.print(initial),"capture actual broom recipe")
    test._check(mod.current.board[2].recipe_products==[501,501],"duplicate recipe products keep local order")
    test._check(mod.current.board[0].neighbors==[uid(stone),uid(broom),uid(sword)],"bag contains, not adjacent")
    test._check(mod.current.board[2].neighbors==[uid(broom),uid(sword),uid(pack)],"adjacency includes occupied competitors")
    var sample = mod.current.duplicate(true)
    var teaching = game.locks
    game.layers.clear()
    order(mod,broom,true,wanted)
    test._check(mod.choices.size()==1 and not broom.locked,"review before applying")
    mod._execute()
    test._check(broom.locked and game.locks==teaching+1 and game.layers==[2,0],"single native lock and tutorial")
    manager.updatePending = true
    mod.recipes.tick(mod,OS.get_ticks_msec()+90)
    test._check(mod.recipes.pending!=null,"wait for native rebind")
    unbind(broom)
    bind(sword,0,stone)
    manager.updatePending = false
    verify(test,mod)
    test._check(mod.auto_play and mod.recipes.pending==null and mod._read() and mod._ready_to_fight(),"verified new lock replaces only authorized bit")
    var frames = File.new()
    test._check(frames.open("res://recipe-pair.json",File.WRITE)==OK,"open synthetic recipe frames")
    frames.store_string(JSON.print([sample,mod.current]))
    frames.close()
    finish(mod,wanted)
    test._check(mod.choices.size()==1 and mod.choices[0].type=="combat","verified sword binding may advance")
    mod._close()

    # 同 UID 在后一步解除临时锁，新的绑定必须保留。
    prime(test,mod)
    order(mod,broom,false,wanted)
    mod._execute()
    verify(test,mod)
    test._check(not broom.locked and game.locks==teaching+1 and mod._read() and mod._ready_to_fight(),"release checks same UID, no duplicate tutorial")
    mod._close()
    prime(test,mod)
    order(mod,broom,true,wanted)
    test._check(not mod.auto_play and not broom.locked,"no unbound lock")
    unbind(sword)
    bind(broom,2,stone)
    prime(test,mod)
    var foreign = {"type":"lock","index":1,"uid":uid(sword),"locked":true,"probability":1}
    test._check(not mod.policy._legal(mod.current,foreign),"index cannot replace actual UID")
    var wrong_state = {"type":"lock","index":1,"uid":uid(broom),"locked":false,"probability":1}
    test._check(not mod.policy._legal(mod.current,wrong_state),"already unlocked cannot be toggled")
    var malformed = wanted.duplicate(true)
    malformed[0].inputs = []
    order(mod,broom,true,malformed)
    test._check(not mod.auto_play and not broom.locked,"empty materials rejected before mutation")
    prime(test,mod)
    finish(mod,wanted)
    test._check(not mod.auto_play,"wrong combat expectation rejected")
    prime(test,mod)
    order(mod,broom,true,wanted)
    mod._close()
    mod._execute()
    test._check(not broom.locked and mod.recipes.pending==null,"takeover cancels unexecuted lock")
    game.curRound = 18
    prime(test,mod)
    order(mod,broom,true,wanted)
    test._check(not broom.locked and not mod.auto_play,"no final-round intervention")
    game.curRound = 7
    prime(test,mod)
    order(mod,broom,true,wanted)
    unbind(broom)
    bind(broom,2,twin)
    board[2] = twin
    mod._execute()
    test._check(not broom.locked and not mod.auto_play,"same-gid replacement before lock")
    unbind(broom)
    board[2] = stone
    bind(broom,2,stone)

    prime(test,mod)
    order(mod,broom,true,wanted)
    mod._execute()
    var event = InputEventKey.new()
    event.pressed = true
    event.scancode = KEY_SPACE
    mod._input(event)
    test._check(broom.locked and not mod.auto_play and mod.recipes.pending==null,"takeover after lock cancels further steps")
    broom.locked = false
    # 重名材料具备相同类型与合法邻接，但回读为另一件时必须停止。
    board.append(twin)
    pack.contents.append(twin)
    sword.adjacent.append(twin)
    twin.adjacent = [broom,sword]
    prime(test,mod)
    order(mod,broom,true,wanted)
    mod._execute()
    unbind(broom)
    bind(sword,0,twin)
    verify(test,mod)
    test._check(not mod.auto_play and broom.locked and sword.bondedIngredients[0]==twin,"wrong material stops without trial undo")
    test._check(game.startCombatButton.starts==0,"no premature combat")
    unbind(sword)
    broom.locked = false
    bind(stone,1,broom)
    stone.curRecipe.required = 2
    var partial = mod._snapshot().bindings[0]
    test._check(not partial.ready and partial.recipe==1 and partial.product==501,"partial binding preserves local index")
    unbind(stone)
    prime(test,mod)
    finish(mod,[])
    test._check(mod.auto_play and not mod.choices.empty() and mod.choices[0].type=="combat","no bindings no extra lock")
    mod._close()
    board.erase(twin)
    pack.contents.erase(twin)
    sword.adjacent.erase(twin)
    special(test,mod,board,broom,stone,sword,wanted)
    for item in board+[twin]:
        item.contents.clear()
        item.adjacent.clear()
        item.bags.clear()
        item.sprite.free()
    inv.items = old[0]
    storage.items = old[1]
    game.curRound = old[2]
    game.curClass = old[3]
    game.curLoadout = old[4]
    mod.shop.slots = old[5]
