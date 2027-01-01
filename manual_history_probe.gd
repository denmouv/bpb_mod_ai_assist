extends Reference

func run(test,mod):
    var observer=preload("res://mods/ai_assist/manual_history.gd").new()
    var cp=mod.launcher.checkpoint
    var old=mod._snapshot()
    old.shop[0].reserved=true
    var offer=old.shop[0]
    var buy={"kind":"buy","uid":offer.uid,"gid":offer.gid}
    var drop={"kind":"drop","result":4,"uid":offer.uid,"gid":offer.gid}
    var pick={"kind":"pick","uid":offer.uid,"gid":offer.gid}
    var state=old.duplicate(true)
    state.shop.clear()
    state.gold-=offer.price
    state.storage.append(offer.duplicate(true))
    var action=observer.classify(mod,cp,old,state)
    observer.batch=[pick,drop,buy]
    test._check(action.type=="buy" and observer.coherent(action,old,state),"ordered item purchase")
    for group in [[buy,drop],[drop,drop,buy],[buy],[pick,pick,drop,buy]]:
        observer.batch=group
        test._check(not observer.coherent(action,old,state),"reject incomplete/duplicate/reversed purchase")
    observer.batch=[drop,buy]
    drop.result=0
    test._check(not observer.coherent(action,old,state),"reject wrong inventory destination")
    drop.result=4
    if offer.reserved:
        observer.batch=[drop,{"kind":"reserve","uid":offer.uid,"gid":offer.gid,"slot":offer.slot,"reserved":false},buy]
        test._check(observer.coherent(action,old,state),"attached unreserve is not another trade")
    var moved=old.duplicate(true)
    moved.storage.append(moved.board.pop_back())
    moved.storage.back().erase("x")
    moved.storage.back().erase("y")
    moved.storage.back().erase("rot")
    test._check(observer.classify(mod,cp,old,moved).type=="store","verified store delta")
    var locked=old.duplicate(true)
    locked.board[0].locked=not locked.board[0].locked
    test._check(observer.classify(mod,cp,old,locked).type=="lock","observed recipe lock")
    var fresh=old.duplicate(true)
    fresh.rerolls+=1
    fresh.gold-=old.reroll_cost
    var roll={"kind":"refresh","rerolls":fresh.rerolls,"gold":fresh.gold}
    observer.batch=[roll]
    test._check(observer.coherent({"type":"reroll"},old,fresh),"verified refresh receipt")
    roll.rerolls+=1
    test._check(not observer.coherent({"type":"reroll"},old,fresh),"changed reroll count")
    roll.rerolls-=1
    roll.gold+=1
    test._check(not observer.coherent({"type":"reroll"},old,fresh),"changed reroll price")
    var report=mod.bpb_action_history()
    report.actions.clear()
    test._check(mod.bpb_action_history().actions.size()==mod.launcher.history.recent.size(),"history is a copy")
