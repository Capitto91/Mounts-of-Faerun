---@meta
-- Mounts of Faerûn: the types the annotations of the mod use, for lua-language-server. The game never loads this file.
-- Field names in Spanish belong to tables that are written into saved games, so they cannot be renamed.

---@alias MNT.MountKey string key of a mount ("Rothe", "Lobo"…)
---@alias MNT.BodyKey string key of a rider body ("HUM_M", "ELF_F"…)
---@alias MNT.BodyGroup string bodies that share animations ("HUM_M", "DWR_F"…)
---@alias MNT.Piece "sella"|"petate"|"armadura" piece of equipment: saddle, bedroll or armour (saved, so in Spanish)

-- Script Extender --------------------------------------------------------------------------------------------------------

---@class MNT.OsirisSymbol what `Osi[name]` gives for a symbol the game's story has; its own type definitions leave this out
---@field InputArities integer[] the numbers of arguments it can be called with (columns, for a fact database)

-- Generated data: mounts and bodies (Data/MountData.lua) ---------------------------------------------------------------

---@class MNT.Seat
---@field Status string status that turns the character into the mount with that body on it
---@field Template GUIDSTRING template of the transformation
---@field Visual GUIDSTRING character visual of the seat, where the rider's appearance is copied

---@class MNT.MountBody
---@field Seats MNT.Seat[]

---@class MNT.Mount
---@field Name string
---@field Button string? spell of its "Mount" button
---@field RequestStatus string status that asks to ride it
---@field Bodies table<MNT.BodyKey, MNT.MountBody>

---@class MNT.Body
---@field Name string
---@field Skeleton GUIDSTRING skeleton resource of the game by which the body is recognised
---@field BodyShape integer? nil: any; 1: strong body
---@field Alias GUIDSTRING? normal skeleton that uses this variant when its body shape is 1
---@field Group MNT.BodyGroup

---@class MNT.MountData
---@field MarkerStatus string status that every rider carries, whatever the seat
---@field DismountRequestStatus string status that asks to dismount
---@field Hair table<GUIDSTRING, table<MNT.MountKey, GUIDSTRING>> hair visual of the game → the mount's own copy
---@field Abilities table<MNT.MountKey, string[]> spells of each mount
---@field Bodies table<MNT.BodyKey, MNT.Body>
---@field Mounts table<MNT.MountKey, MNT.Mount>

-- Generated data: raising, story and flight (Data/RaisingData.lua) -----------------------------------------------------------

---@class MNT.Ability
---@field level integer level of the mount from which it is available
---@field status string status that gives it to the rider
---@field spells string[]
---@field needsArmour boolean?
---@field flies boolean
---@field flySpell string? nil: the usual flight spell

---@class MNT.RaisingMount
---@field adult boolean dragons: they arrive at the top level and take no equipment
---@field abilities MNT.Ability[]
---@field appearances table<string, string>? pieces worn ("S", "SP", "SPA") → status with that look
---@field diet "herbivore"|"carnivore"|"omnivore"
---@field egg GUIDSTRING? template of its egg
---@field horn GUIDSTRING template of its horn
---@field hornStatus string
---@field looseTemplate GUIDSTRING template of the creature that walks around
---@field openEggStatus string?
---@field startLevel integer? level at which the first call of the horn brings it; nil: 1

---@class MNT.Stage
---@field level integer
---@field upTo integer
---@field status string

---@class MNT.FlightVariant
---@field GroundedStatus string
---@field FlyingStatus string
---@field FlySpell string
---@field LandSpell string
---@field FlyToPointSpell string? the dragons have none: they fly with their own spell
---@field label string? what is added to the log ("" or " (dragon)")

---@class MNT.FlightData: MNT.FlightVariant
---@field FlyToPointSpell string
---@field Dragon MNT.FlightVariant

---@class MNT.StoryMoment moment of the game's story at which a mount is obtained
---@field key string
---@field kind "gift"|"loot"|"cage"|"dialogue"
---@field mount MNT.MountKey
---@field item GUIDSTRING horn or egg that is given
---@field gameLevel string
---@field where string
---@field x number
---@field y number
---@field z number
---@field goX number where the test button takes the party
---@field goY number
---@field goZ number
---@field goTo string?
---@field flag string? flag of the game that marks the moment
---@field flagOwner GUIDSTRING? who carries the flag; nil: the host
---@field endFlag string? flag whose clearing marks the moment
---@field journal string? journal quest that marks the moment
---@field journalStep string?
---@field dialogue string? dialogue whose end marks the moment
---@field alive GUIDSTRING? character that has to be alive
---@field requiredFlag string? flag of the game that has to be set as well (for example, she sided with the party)
---@field alternateItem GUIDSTRING? item given instead when alternateFlag is set
---@field alternateFlag string?
---@field alternateMount MNT.MountKey?
---@field lootOf GUIDSTRING? whose loot receives the item, instead of the party
---@field npc GUIDSTRING? kind "loot": character that carries the item
---@field cageBody GUIDSTRING? kind "cage": template of the bars
---@field cageDoor GUIDSTRING? kind "cage": template of the door
---@field cub GUIDSTRING? kind "cage": template of the cub
---@field cubStatus string?
---@field faction GUIDSTRING?
---@field evidence string[]?

---@class MNT.RaisingData
---@field Mounts table<MNT.MountKey, MNT.RaisingMount>
---@field LevelStatuses string[] status of each level (size)
---@field XpThresholds integer[] experience at which each level starts
---@field LevelUpStatus string
---@field LevelUpEffect GUIDSTRING
---@field Stages MNT.Stage[]
---@field ArmourStatus string
---@field Resource string name of the action resource "Mount action"
---@field Saddle GUIDSTRING
---@field Bedroll GUIDSTRING
---@field Armour GUIDSTRING
---@field Saddlebags GUIDSTRING
---@field Flight MNT.FlightData
---@field Moments MNT.StoryMoment[]

-- Generated data: animations and texts --------------------------------------------------------------------------------

---@class MNT.ClimbStep
---@field ms integer length of the animation
---@field ground number[] x, z, forwardX, forwardZ of the standing character, in the space of the mount

---@class MNT.ClimbAnimation
---@field style "on foot"|"lies down"
---@field climbOn MNT.ClimbStep
---@field climbOff MNT.ClimbStep

---@class MNT.MountDismountData
---@field ClimbOn string
---@field ClimbOff string
---@field EndMargin integer
---@field Mounts table<MNT.MountKey, table<MNT.BodyGroup, MNT.ClimbAnimation>>

---@class MNT.RecoveryAnimation
---@field Key GUIDSTRING
---@field Resource GUIDSTRING

---@class MNT.RecoveryData
---@field Key GUIDSTRING key of the game's gesture
---@field Groups table<MNT.BodyGroup, MNT.RecoveryAnimation>
---@field AnimationSets GUIDSTRING[]

---@class MNT.BodyAnimation
---@field key GUIDSTRING
---@field resource GUIDSTRING
---@field name string name for Osi.PlayAnimation
---@field ms integer

---@class MNT.BodyAnimations
---@field animationSet GUIDSTRING
---@field animations table<string, MNT.BodyAnimation>

---@class MNT.TextData
---@field handles table<string, string> text key → handle of the localisation file

-- Saved games ---------------------------------------------------------------------------------------------------------

---@class MNT.SavedMount raised mount, as it is written into the saved game (MNTCria.monturas)
---@field guid GUIDSTRING the creature
---@field nivel integer level
---@field xp integer experience
---@field dueno GUIDSTRING? owner
---@field acariciado boolean? already petted since the last long rest
---@field equipo table<MNT.Piece, GUIDSTRING>? pieces it wears
---@field montado GUIDSTRING? who is riding it
---@field fuera boolean? stored, off stage
---@field campamento boolean? it is in the camp
---@field bolsa GUIDSTRING? bag of its saddlebags
---@field bolsaLimite integer? slots of that bag
---@field recurso number? mount action left when the rider got off

---@class MNT.SavedEgg
---@field listo boolean it can be opened

-- While playing -------------------------------------------------------------------------------------------------------

---@class MNT.OccupiedSeat
---@field mount MNT.MountKey
---@field body MNT.BodyKey
---@field seat integer
---@field status string

---@class MNT.SeatEntry
---@field mount MNT.MountKey
---@field body MNT.BodyKey
---@field seat integer

---@class MNT.DialogRider: MNT.SeatEntry rider who is on foot while a dialogue lasts
---@field dialog string
---@field instance integer?
---@field returning boolean?

---@class MNT.DismountingRider: MNT.OccupiedSeat rider who gets off before a conversation starts
---@field dialog string
---@field startTime integer
---@field waiting boolean

---@class MNT.DialogFade
---@field id string
---@field actor GUIDSTRING
---@field pending table<GUIDSTRING, boolean>
---@field startTime integer

---@class MNT.Facing a place and the (horizontal) direction it faces
---@field x number
---@field y number
---@field z number
---@field forwardX number
---@field forwardZ number

---@class MNT.Placement: MNT.Facing where something stands and where it faces
---@field rotation quat

---@class MNT.Climb character in the middle of climbing on or off
---@field action "climbOn"|"climbOff"
---@field mountKey MNT.MountKey
---@field looseMount GUIDSTRING?
---@field mountPlacement MNT.Placement
---@field standingPlacement MNT.Placement? where the character ends up, when climbing off
---@field group MNT.BodyGroup?
---@field animation MNT.ClimbAnimation?
---@field mounted boolean?
---@field seen boolean? the client already sees the new model
---@field started boolean?
---@field statusRemoved boolean?
---@field onFoot boolean?

---@class MNT.ClimbMessage server → client, and back with ms (the client: when it saw the new model)
---@field character GUIDSTRING?
---@field action "climbOn"|"climbOff"|nil
---@field position vec3?
---@field rotation quat?
---@field group MNT.BodyGroup?
---@field place GUIDSTRING?
---@field show GUIDSTRING?
---@field scale number?
---@field ms integer?
---@field check GUIDSTRING?
---@field onStage string?
---@field stillVisible boolean?
---@field looseMount GUIDSTRING?

---@class MNT.AppearanceRequest server → client
---@field character GUIDSTRING
---@field template GUIDSTRING?
---@field mount MNT.MountKey
---@field seats table<MNT.BodyKey, integer>
---@field bodyShape integer?
---@field hiddenPieces string[]?
---@field visual GUIDSTRING? added by the client: visual of the chosen seat

---@class MNT.VisualSlot
---@field Slot string
---@field Bone string
---@field VisualResource GUIDSTRING

---@class MNT.MaterialRow
---@field Parameter string
---@field Value any number or vector
---@field Enabled boolean
---@field Color boolean
---@field Custom boolean

---@alias MNT.MaterialOverrides table<string, MNT.MaterialRow[]> kind of parameter → rows

---@class MNT.OriginalVisual
---@field Slots MNT.VisualSlot[]
---@field Overrides MNT.MaterialOverrides

---@class MNT.MenuMountState
---@field title string
---@field equipment table<MNT.Piece, boolean>

---@class MNT.MenuMessage client → server: option clicked in the menu
---@field option string
---@field mount GUIDSTRING?
---@field piece MNT.Piece?
---@field text string?

---@class MNT.MenuOption: NoesisBaseComponent
---@field Label string
---@field OptionKey string
---@field Press any command

---@class MNT.MenuContext: NoesisBaseComponent
---@field Options MNT.MenuOption[]
---@field Title string
---@field EquipmentOptions MNT.MenuOption[]
---@field HasEquipment boolean
---@field EquipLabel string

---@class MNT.AnimationSetEntry
---@field Resource FixedString
---@field Slot any
---@field Type any
---@field Dynamic boolean

---@alias MNT.AnimationStep { [1]: string, [2]: integer } animation and its length in ms

-- Public API (README.md) ----------------------------------------------------------------------------------------------

---@class MNT.MountRow
---@field key MNT.MountKey
---@field name string
---@field requestStatus string

---@class MNT.Api what other mods see in Mods.MNT_MonturasDeFaerun
---@field Mount fun(guid: GUIDSTRING, mountKey: MNT.MountKey, hiddenPieces: string[]?): boolean
---@field Dismount fun(guid: GUIDSTRING?): boolean
---@field SeatOf fun(guid: GUIDSTRING?): MNT.OccupiedSeat?
---@field Mounts fun(): MNT.MountRow[]
---@field BodiesOf fun(mountKey: MNT.MountKey): MNT.BodyKey[]
---@field Subscribe fun(event: "Mounted"|"Dismounted", callback: fun(character: GUIDSTRING, mount: MNT.MountKey, body: MNT.BodyKey)): boolean
---@field RegisterBody fun(key: MNT.BodyKey, body: MNT.Body): boolean
---@field RegisterMount fun(key: MNT.MountKey, mount: MNT.Mount): boolean
---@field GiveAllMaxed fun(character: GUIDSTRING)
---@field AddToHotbar fun(character: GUIDSTRING, spells: string[])
---@field GiveHorns fun(character: GUIDSTRING): integer
---@field MaxOutMounts fun(character: GUIDSTRING): integer
---@field MNTMountData MNT.MountData
---@field MNTRaisingData MNT.RaisingData
---@field MNTMountDismountData MNT.MountDismountData

-- Script Extender v32 or later: network channels (the Script Extender IDE definitions of 2026-12-14 do not have them yet) ----

---@class NetChannel
---@field SetHandler fun(self: NetChannel, callback: fun(data: table, user: integer))
---@field SendToServer fun(self: NetChannel, data: table)
---@field Broadcast fun(self: NetChannel, data: table)
---@field SendToClient fun(self: NetChannel, data: table, user: integer|Guid)

---@class Ext_ClientNet
---@field CreateChannel fun(moduleUuid: Guid, name: string): NetChannel

---@class Ext_ServerNet
---@field CreateChannel fun(moduleUuid: Guid, name: string): NetChannel
