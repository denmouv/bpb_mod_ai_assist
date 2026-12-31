extends Reference
class GemSlot:
    var owner
    var gem
    var open = true
    var global_position = Vector2(150,500)
    func is_visible_in_tree():
        return open
    func getItem():
        return owner.get_ref()
    func isEmpty():
        return gem == null
    func getGem():
        return gem
    func isAvailable():
        return open


var descriptor = {"recipes":[]}
var curRecipe
var bondedIngredients = []
var bondedBaseItem
var adjacent = []
var bags = []
var contents = []
var outline = []
var area = []
var cached = null
func getItemsInAffectedCells():
    return area
func getItemsInAffectedCells_cached():
    return area.duplicate() if cached==null else cached

func getNeighborItemsAndGems():
    if socket!=null:
        var owner = socket.getItem()
        var result = [owner]+owner.getNeighborItemsAndGems()
        result.erase(self)
        return result
    var result = adjacent.duplicate()
    result.append_array(self.getGemsNoNull())
    for item in adjacent:
        result.append_array(item.getGemsNoNull())
    return result
func getTouchedBags():
    return bags
func getItemsInside():
    return contents
func isBoundAsIngredient():
    return bondedBaseItem != null
func isRecipeFinished():
    return bondedIngredients.size()==curRecipe.getNumIngredients()



var socket
var hoveredSocket
var detect = true


func getItem():
    return socket.getItem() if socket!=null else null


func _process(_delta):
    hoveredSocket = null
    if not detect:
        return
    for item in self.game.PLAYER.INVENTORY.items+self.game.STORAGEBOX.items:
        for slot in item.sockets:
            if slot.isAvailable() and self.global_position==slot.global_position:
                hoveredSocket = slot
                return


var game
var bag = false
var gid = 123
var sockets = []
var fusing = false
var draggingParent = null
var affordable = true setget , get_affordable
var restrict_purchase_layer = false
func get_affordable():
    return affordable and not (restrict_purchase_layer and bag and offer != null and game.inventoryEditMode == 2)
var focus = false
var moving = false
var allowed = true
var can_sell = true
var lockable = false
var locked = false
var gem = false
var floating = false
var global_position = Vector2.ZERO
var events = []
var direction = 3
var pickup_frame = 0
var offer
var forbid_drop = false

func _init():
    var slot = GemSlot.new()
    slot.owner = weakref(self)
    sockets.append(slot)

func is_visible_in_tree():
    return visible
func isMovingBack():
    return moving
func canGainFocus():
    return not focus and allowed
func gainFocus():
    focus = canGainFocus()
func loseFocus():
    focus = false
func canBePicked():
    return focus and isPickingPossible() and not (bag and placed and game.restricted)
func canBeDropped():
    return not forbid_drop and Engine.get_frames_drawn() > pickup_frame
func canBeLocked():
    return canBePicked() and (not bag or lockable)
func canBeSold():
    return can_sell
func canLockBag():
    return lockable
func unlockCombining():
    locked = false
func lockCombining():
    locked = true
func pickup():
    if not canBePicked():
        return
    if socket != null:
        hoveredSocket = socket
        socket.gem = null
        socket = null
    game.PLAYER.INVENTORY.items.erase(self)
    game.STORAGEBOX.items.erase(self)
    placed = false
    pickup_frame = Engine.get_frames_drawn()
    game.draggedItem = self
    events.append("picked")
func cancelDrag():
    events.append("cancelled")
    if offer == null and not self in game.STORAGEBOX.items:
        game.STORAGEBOX.items.append(self)
    game.draggedItem = null
    focus = false
func rotateRight():
    direction = (direction+1)%4
func drop():
    events.append("drop")
    if hoveredSocket != null:
        socket = hoveredSocket
        socket.gem = self
        hoveredSocket = null
        return 6
    if game.STORAGEBOX.isHovered():
        game.STORAGEBOX.items.append(self)
        return 4
    if game.SELLBOX.hovered and game.SELLBOX.rect.has_point(global_position):
        var trade = game.SELLBOX.tradeNode
        if trade.isTradable(self):
            trade.active = false
            game.STORAGEBOX.items.append(trade.giveItem)
        else:
            game.gold += getSellPrice()
        return 5
    if global_position == Vector2(600,500):
        game.PLAYER.INVENTORY.place(self)
        return 0
    return 2
func reactToDropResult(result):
    events.append(result)
    game.draggedItem = null
    focus = false
    if offer != null and result in [4,0]:
        offer.bought = true
        game.gold -= int(offer.salePriceLabel.text if offer.onSale else offer.priceLabel.text)
        offer = null
var occupiedCells = [Vector2(2, 1), Vector2(2, 2)]
var rotation_degrees = -90.0
var visible = true
var placed = false
var sprite = Sprite.new()

func isPickingPossible():
    return allowed and not moving and game.draggedItem == null and game.inventoryEditMode in [0,1 if bag else 2]

func getCollisionCells():
    return [Vector2.ZERO, Vector2.RIGHT] if outline.empty() else outline

func getExtensionCells():
    return getCollisionCells()

func isLocked():
    return locked

func getSellPrice():
    return 2

func getFaceDirection():
    return direction
var weapon = false

func getName():
    return {86:"Chipped Ruby",87:"Flawed Ruby",123:"Obsidian Dragon",254:"Portable Altar",0:"Stone",68:"Storage Coffin",3:"Broom",10:"Whetstone",1:"Wooden Sword"}.get(gid,"Sample")

func getTranslatedName(_one_line):
    return "样品"

func getIndex():
    return gid

func isGem():
    return gem

func isBag():
    return bag

func isWeapon():
    return weapon

func getPrice():
    return 6

func getSalePrice():
    return 3

func getGems():
    var items = []
    for slot in sockets:
        items.append(slot.gem)
    return items

func getGemsNoNull():
    var items = []
    for slot in sockets:
        if slot.gem!=null:
            items.append(slot.gem)
    return items

func getTopLeftCell():
    return occupiedCells[0]
