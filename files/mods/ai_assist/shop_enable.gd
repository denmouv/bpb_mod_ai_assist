extends Reference
# A shop-enable proposal is an existing general solver output, not a new solver.
# Independently validate the full final board and derive only necessary native
# store/place steps. Pure placement actions without this marker are unchanged.


func entry(row, pose):
    return {"uid":row.uid,"index":row.index,"gid":row.gid,
        "x":pose.x,"y":pose.y,"rot":pose.rot}


func valid_pose(policy, pose):
    return (policy._int_in(pose.get("x"),9) and policy._int_in(pose.get("y"),7)
        and policy._int_in(pose.get("rot"),271) and pose.rot in [0,90,180,270])


func old_cells(policy, row):
    if not valid_pose(policy,row):
        return null
    var expected = {}
    for pos in policy.cells(row.shape,row.x,row.y,row.rot):
        expected[pos] = true
    var actual = {}
    for pair in row.cells:
        var square = Vector2(pair[0],pair[1])
        if actual.has(square) or not expected.has(square):
            return null
        actual[square] = true
    return actual if actual.size() == expected.size() and not actual.empty() else null


func plan(policy, state, action):
    if typeof(action.get("enable")) != TYPE_ARRAY or action.enable.size() > 96 or not valid_pose(policy,action):
        return null
    var owned = state.board + state.storage
    var target = policy.target(state,action)
    if target.empty() or target.has("cells") or not target.can_place or policy._replaced(target.gid):
        return null
    if target.bag and not state.get("can_move_bags",false):
        return null
    var changes = {}
    var seen = {}
    var moved_bag_cells = {}
    var originals = {}
    for row in state.board:
        var actual = old_cells(policy,row)
        if actual == null or originals.has(row.uid):
            return null
        originals[row.uid] = actual
    if state.layer!=0:
        var covered = {}
        for row in state.board:
            if row.bag:
                for cell in originals[row.uid]:
                    covered[cell] = true
        for row in state.board:
            if not row.bag:
                for cell in originals[row.uid]:
                    if not covered.has(cell):
                        return null
    for pose in action.enable:
        if (typeof(pose) != TYPE_DICTIONARY or pose.size()!=6 or not policy._int_in(pose.get("index"),owned.size())
            or not valid_pose(policy,pose)):
            return null
        var row = owned[int(pose.index)]
        if not policy._same_arrange_root(row,pose,seen) or row.uid == target.uid or policy._replaced(row.gid):
            return null
        if row.bag and not state.get("can_move_bags",false):
            return null
        if row.has("cells"):
            if not row.can_store or (row.x == pose.x and row.y == pose.y and row.rot == pose.rot):
                return null
            if row.bag:
                for cell in originals[row.uid]:
                    moved_bag_cells[cell] = true
        elif not row.bag or not row.can_place:
            # Supporting bags are already owned, never another shop offer.
            return null
        changes[row.uid] = pose

    var final_rows = []
    for row in state.board:
        final_rows.append({"row":row,"pose":changes.get(row.uid,row)})
    for row in state.storage:
        if changes.has(row.uid):
            final_rows.append({"row":row,"pose":changes[row.uid]})
    final_rows.append({"row":target,"pose":action})
    var simulation = state.duplicate(false)
    simulation.board = []
    for bags in [true,false]:
        for item in final_rows:
            var row = item.row
            var pose = item.pose
            if row.bag != bags or (target.bag and row.uid==target.uid):
                continue
            if not policy._fits(row,policy._room(simulation,row),pose.x,pose.y,pose.rot):
                return null
            var placed = row.duplicate(false)
            placed.cells = []
            for cell in policy.cells(row.shape,pose.x,pose.y,pose.rot):
                placed.cells.append([int(cell.x),int(cell.y)])
            simulation.board.append(placed)
    # A target bag is deployed last (including an actual shop purchase).
    # All existing/support gear must fit before relying on that bag.
    if target.bag and not policy._fits(target,policy._room(simulation,target),action.x,action.y,action.rot):
        return null

    # If a moved bag supports unchanged gear, remove that gear temporarily
    # before the bag and put it back at its exact old pose afterwards.
    var stores = []
    var places = []
    var touched = {}
    for bags in [false,true]:
        for row in state.board:
            if row.bag != bags:
                continue
            var move = changes.has(row.uid)
            if not row.bag:
                for cell in originals[row.uid]:
                    move = move or moved_bag_cells.has(cell)
            if move:
                if not row.can_store or policy._replaced(row.gid):
                    return null
                touched[row.uid] = true
                stores.append(entry(row,row))
    for bags in [true,false]:
        for item in final_rows:
            var row = item.row
            if row.uid != target.uid and row.bag == bags and (changes.has(row.uid) or touched.has(row.uid)):
                places.append(entry(row,item.pose))
    return {"stores":stores,"places":places}
