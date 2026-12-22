extends Control

const BACKGROUND := Color("#101522")
const PRIMARY_TEXT := Color("#F2EBDD")
const MUTED_TEXT := Color("#A8ADBA")
const ACCENT := Color("#C6A56A")


func _ready() -> void:
	_build_foundation_screen()


func _build_foundation_screen() -> void:
	var background := ColorRect.new()
	background.color = BACKGROUND
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	content.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	center.add_child(content)

	var title := Label.new()
	title.text = "STILLHOLLOW"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", PRIMARY_TEXT)
	content.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "THE STUDY RPG"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", ACCENT)
	content.add_child(subtitle)

	var divider := ColorRect.new()
	divider.color = Color(ACCENT, 0.7)
	divider.custom_minimum_size = Vector2(160, 1)
	content.add_child(divider)

	var status := Label.new()
	status.text = "FOUNDATION READY  •  GAMEPLAY IN DEVELOPMENT"
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size", 10)
	status.add_theme_color_override("font_color", MUTED_TEXT)
	content.add_child(status)
