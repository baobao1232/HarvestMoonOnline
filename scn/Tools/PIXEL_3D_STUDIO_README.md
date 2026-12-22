# Pixel 3D Preview Studio

Standalone preview scene. It does not replace or modify the live player character, character controller, animation state machine, or main scene.

## Open

1. Open the HVM Online project in Godot 4.6.1.
2. In FileSystem, open `scn/Tools/Pixel3DStudio.tscn`.
3. Press **F6** (Run Current Scene).

The scene loads `res://Assest/Character/character.glb` directly.

## Controls

- Select and play/pause imported animations.
- Render resolution: 64, 96, 128, 160, 192, or 256 square pixels.
- Camera yaw, pitch, and zoom.
- Key light intensity and automatic rotation.
- Transparent 3D viewport background; the preview texture is enlarged with nearest-neighbor filtering.
- Save preview settings to `user://pixel_3d_studio.cfg`, separate from game saves.

## Scope

Only these files are added:
- `scripts/Tools/pixel_3d_studio.gd`
- `scn/Tools/Pixel3DStudio.tscn`

No project settings, autoloads, main scene, PHP API, or existing character gameplay files are changed.

Not runtime-tested in Godot in this commit; please run the scene once in the editor and report any parser/import errors.
