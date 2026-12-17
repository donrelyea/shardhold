class_name TutorialTest
extends RefCounted

## Loads every tutorial lesson and finishes its objective with the scripted drill.
## Progress is written to a throwaway file, not the player's save.

const PROGRESS := "user://tutorial_test.json"

var failures: Array = []


func run() -> int:
	failures = []
	if FileAccess.file_exists(PROGRESS):
		DirAccess.remove_absolute(PROGRESS)
	print("Shardhold tutorial test")
	_check(TutorialLesson.PROGRESS_PATH == "user://tutorial.json", "progress path")
	_check(TutorialLesson.count() == 6, "six lessons")
	_check(TutorialLesson.is_open(0, PROGRESS), "first lesson is open")
	_check(not TutorialLesson.is_open(1, PROGRESS), "second lesson starts locked")
	TutorialLesson.mark_cleared("march", PROGRESS)
	TutorialLesson.mark_cleared("march", PROGRESS)
	var saved = TutorialLesson.cleared_ids(PROGRESS)
	_check(saved.size() == 1 and saved.has("march"), "progress saves once")
	_check(TutorialLesson.is_open(1, PROGRESS), "clearing a lesson unlocks the next")
	_check(not TutorialLesson.is_open(2, PROGRESS), "the lesson after that stays locked")
	var seen := {}
	for lesson in TutorialLesson.all():
		_check(not seen.has(lesson.id), "duplicate id " + lesson.id)
		seen[lesson.id] = true
		_play(lesson)
	if FileAccess.file_exists(PROGRESS):
		DirAccess.remove_absolute(PROGRESS)
	if failures.is_empty():
		print("TUTORIAL PASS")
		return 0
	for row in failures:
		print("TUTORIAL FAIL ", row)
	return 1


func _play(lesson: TutorialLesson) -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), lesson.seed)
	sim.ai_enabled = false
	sim.faction_override[0] = "human"
	sim.faction_override[1] = "orc"
	sim.setup(lesson.map_path)
	_check(sim.map_id == lesson.map_id, lesson.id + " map id " + sim.map_id)
	_check(sim.players.size() == lesson.player_count, lesson.id + " players %d" % sim.players.size())
	_check(sim.work_pace == 1, lesson.id + " pace before prepare")
	lesson.prepare(sim)
	_check(sim.work_pace == TutorialLesson.PACE, lesson.id + " tutorial pace")
	_check(sim.ai_enabled == false, lesson.id + " ai off")
	while sim.tick < lesson.tick_limit and not lesson.done(sim):
		lesson.drill(sim)
		lesson.coach(sim)
		sim.step()
	if lesson.done(sim):
		print("  %s complete at tick %d" % [lesson.id, sim.tick])
		return
	failures.append("%s not complete at tick %d" % [lesson.id, sim.tick])
	print(sim.state_digest())


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
