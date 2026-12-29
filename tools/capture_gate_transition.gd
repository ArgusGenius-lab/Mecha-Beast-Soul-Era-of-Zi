extends Node
## Mech gate transition mid-state capture (Chen 2026-12-29).
## Poses the super-alloy doors half open, then fully closed, over
## the title screen. Saves /tmp/cap_gate_half.png and /tmp/cap_gate.png

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	for i in 8:
		await get_tree().process_frame
	main.call("debug_pose_gate_half")
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_gate_half.png")
	main.call("debug_pose_gate_closed")
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_gate.png")
	print("GATE CAPTURE DONE secs=", main.call("gate_transition_seconds"))
	get_tree().quit()
