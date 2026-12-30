extends Control

@onready var arena: ColorRect = $Arena
@onready var orb: ColorRect = $Arena/Orb
@onready var score_label: Label = $ScoreLabel
@onready var tap_button: Button = $TapButton

var speed: float = 175.0
var direction: float = 1.0
var taps: int = 0

var _ci_smoke: bool = false
var _ci_screenshot_path: String = ""
var _ci_elapsed: float = 0.0
var _ci_frames: int = 0
var _ci_distance: float = 0.0
var _ci_done: bool = false


func _ready() -> void:
	tap_button.pressed.connect(_on_tap_pressed)
	_center_orb_vertically()
	_parse_ci_args()


func _parse_ci_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--ci-smoke":
			_ci_smoke = true
		elif arg.begins_with("--ci-smoke="):
			_ci_smoke = true
			_ci_screenshot_path = arg.substr("--ci-smoke=".length())


func _center_orb_vertically() -> void:
	if arena.size.y > orb.size.y:
		orb.position.y = (arena.size.y - orb.size.y) * 0.5


func _on_tap_pressed() -> void:
	taps += 1
	direction *= -1.0
	score_label.text = "Taps: %d" % taps


func _process(delta: float) -> void:
	_center_orb_vertically()
	var margin: float = 24.0
	var max_x: float = maxf(margin + 120.0, arena.size.x - orb.size.x - margin)
	var prev_x: float = orb.position.x
	orb.position.x += speed * direction * delta
	if orb.position.x >= max_x:
		orb.position.x = max_x
		direction = -1.0
	elif orb.position.x <= margin:
		orb.position.x = margin
		direction = 1.0
	_ci_distance += absf(orb.position.x - prev_x)

	if not _ci_smoke or _ci_done:
		return

	_ci_frames += 1
	_ci_elapsed += delta
	if _ci_frames >= 20 and _ci_elapsed >= 2.0:
		_ci_done = true
		call_deferred("_finish_ci_smoke")


func _finish_ci_smoke() -> void:
	if _ci_distance < 50.0:
		push_error("CI smoke check failed: orb did not move (distance=%.1f)." % _ci_distance)
		get_tree().quit(1)
		return

	if _ci_screenshot_path != "":
		await RenderingServer.frame_post_draw
		var tex := get_viewport().get_texture()
		if tex != null:
			var img := tex.get_image()
			if img != null and not img.is_empty():
				var err := img.save_png(_ci_screenshot_path)
				if err == OK:
					print("CI_SCREENSHOT_SAVED=%s" % _ci_screenshot_path)
				else:
					print("CI_SCREENSHOT_SKIPPED=save_error_%d" % err)
			else:
				print("CI_SCREENSHOT_SKIPPED=empty_image")
		else:
			print("CI_SCREENSHOT_SKIPPED=no_texture")

	print("CI_SMOKE_OK frames=%d elapsed=%.2f orb_x=%.1f distance=%.1f" % [_ci_frames, _ci_elapsed, orb.position.x, _ci_distance])
	get_tree().quit(0)
