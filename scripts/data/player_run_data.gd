extends RefCounted
class_name PlayerRunData
## 单个玩家在本局中的独立数据容器：按 peer_id 隔离生命、构筑、属性倍率与保命状态

var peer_id: int = 1
var selected_character: String = "steve"

var max_hp: int = 20
var hp: int = 20
var absorption_hp: int = 0
var is_alive: bool = true

var weapons: Dictionary = {}
var passives: Dictionary = {}
var enchants: Dictionary = {}

var speed_mult: float = 1.0
var cooldown_mult: float = 1.0
var damage_mult: float = 1.0
var area_mult: float = 1.0
var pickup_radius_mult: float = 1.0
var xp_gain_mult: float = 1.0
var armor_reduction: int = 0

var poison_timer: float = 0.0
var poison_tick_timer: float = 0.0
var poison_dps: int = 1

var mending_xp_acc: int = 0
var consumed_totem: bool = false
var consumed_evos: Dictionary = {}
var rerolls_left: int = 1
var skips_left: int = 1
var first_upgrade_pending: bool = true

var equipped_ranged: String = "bow"
var meta_upgrades: Dictionary = {
	"weapon_t1_gold": false,
	"weapon_t2_copper": false,
	"armor_t1_copper": false,
	"armor_t2_gold": false,
	"unlock_crossbow": false,
}


func _init(p_peer_id: int = 1) -> void:
	peer_id = p_peer_id


func reset_run_state() -> void:
	max_hp = 20
	hp = 20
	absorption_hp = 0
	is_alive = true
	weapons = {}
	passives = {}
	enchants = {}
	speed_mult = 1.0
	cooldown_mult = 1.0
	damage_mult = 1.0
	area_mult = 1.0
	pickup_radius_mult = 1.0
	xp_gain_mult = 1.0
	armor_reduction = 0
	poison_timer = 0.0
	poison_tick_timer = 0.0
	poison_dps = 1
	mending_xp_acc = 0
	consumed_totem = false
	consumed_evos = {}
	rerolls_left = 1
	skips_left = 1
	first_upgrade_pending = true
