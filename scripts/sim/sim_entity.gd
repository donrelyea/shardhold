class_name SimEntity
extends RefCounted

enum Kind { UNIT = 1, BUILDING = 2, RESOURCE = 3, PROJECTILE = 4 }
enum Order { IDLE = 0, MOVE = 1, ATTACK_MOVE = 2, ATTACK = 3, GATHER = 4, RETURN = 5, BUILD = 6, REPAIR = 7 }

var id: int = 0
var kind: int = Kind.UNIT
var type_id: String = ""
var owner: int = -1
var alive: bool = true

var x: int = 0
var y: int = 0
var prev_x: int = 0
var prev_y: int = 0

var hp: int = 1
var hp_max: int = 1
var armor: int = 0
var armor_type: String = "unarmored"
var supply: int = 0
var speed: int = 0
var damage: int = 0
var attack_type: String = "melee"
var attack_range: int = 0
var attack_cooldown: int = 1
var attack_cd: int = 0
var acquire_range: int = 0
var auto_acquire: bool = false
var role: String = ""
## Where this unit can be fought. ground, sea, or air. Buildings leave this as ground.
var domain: String = "ground"
## Which domains a tower's shot may strike. all, surface (ground and sea), or one domain.
var target_domain: String = "all"

var order: int = Order.IDLE
var target_id: int = 0
var resume_id: int = 0
var resume_attack_move: bool = false
## Plain move interrupted by a fight. Resume the slot after combat.
var resume_move: bool = false
var dest_tx: int = 0
var dest_ty: int = 0
var path: Array = []
var path_i: int = 0
var repath_cd: int = 0
var arrive_r: int = 0
var repath_tries: int = 0
var block_wait: int = 0
var stuck_for: int = 0
var best_dist: int = 0
var form_index: int = -1
var form_lanes: int = 0
var depart_tick: int = 0

var cargo_type: int = 0
var cargo: int = 0
var gather_timer: int = 0
var last_res: int = 0
var carry_gold: int = 0
var carry_timber: int = 0
var carry_stone: int = 0

var tile_x: int = 0
var tile_y: int = 0
var fw: int = 0
var fh: int = 0
var build_time: int = 0
var progress: int = 0
var complete: bool = true
var dropoff: bool = false
var queue: Array = []
var train_progress: int = 0

var resource_type: int = 0
var resource_left: int = 0
var sight: int = 7
var tier: int = 1
var min_range: int = 0
var splash: int = 0
var line_attack: bool = false
var ability: String = ""
var buff: String = ""
var buff_until: int = 0
var tiles_moved: int = 0
var was_hit: bool = false
var gate_open: bool = true
var supply_provided: int = 0
var drop_gold: bool = false
var drop_timber: bool = false
var drop_stone: bool = false
var rally_set: bool = false
var rally_tx: int = 0
var rally_ty: int = 0
## Elf groves. True after Uproot until the building roots again. Hashed only while set.
var uprooted: bool = false
## Sub-tile progress toward the next walk origin, 0..WALK_TICKS. Hashed only while uprooted.
var walk_acc: int = 0
var upgrade_to: String = ""
var upgrade_time: int = 0
var upgrade_progress: int = 0
var research_id: String = ""
var research_time: int = 0
var research_progress: int = 0
var proj_x: int = 0
var proj_y: int = 0
var proj_life: int = 0
## Where the shot was fired from. The renderer uses this for the arc. It is not hashed.
var proj_sx: int = 0
var proj_sy: int = 0
## Underground in the owner's tunnel network. Hidden from the map and from fog.
var in_tunnel: bool = false
## Entrance this unit walked into. Waiting units eject here if that mouth dies.
var tunnel_home_id: int = 0
## Destination mouth. 0 means the unit is waiting inside.
var tunnel_dest_id: int = 0
## Mouth this unit is walking toward in order to enter.
var tunnel_enter_id: int = 0
## Tick when a traveler may emerge. 0 while waiting.
var tunnel_arrive_tick: int = 0
## After an automatic tunnel ride, resume this order. 0 means stay idle.
var tunnel_resume_order: int = 0
var tunnel_resume_tx: int = -1
var tunnel_resume_ty: int = -1
var tunnel_resume_target: int = 0
