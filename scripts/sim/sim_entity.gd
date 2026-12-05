class_name SimEntity
extends RefCounted

enum Kind { UNIT = 1, BUILDING = 2, RESOURCE = 3 }
enum Order { IDLE = 0, MOVE = 1, ATTACK_MOVE = 2, ATTACK = 3, GATHER = 4, RETURN = 5, BUILD = 6 }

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

var order: int = Order.IDLE
var target_id: int = 0
var resume_id: int = 0
var resume_attack_move: bool = false
var dest_tx: int = 0
var dest_ty: int = 0
var path: Array = []
var path_i: int = 0
var repath_cd: int = 0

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
