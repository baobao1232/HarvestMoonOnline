HVM CHARACTER STUDIO — PHASE 05 / 3D MOTION EDITOR
Godot 4.6.1 Compatibility. Run OPEN_STUDIO.bat.

IMPORTANT: Save the previous version with Ctrl+S before closing it.
This project keeps the exact previous Godot application name, all 40 PNGs,
asset override directory, assembly JSON and legacy keyframe JSON. A first-run
backup of the old JSON files (.pre05.bak) is attempted. New animation keys and
clip settings use separate phase05 files. No changes to HVM Online.

RAP: enable assembly mode, select part, drag or edit coordinates. SAVE ALL.
ANIMATION: disable assembly mode, choose clip, pause, select bone and frame.
Use Move XYZ, Rotate XYZ, or IK (terminal arm/leg sprites). Right drag orbits,
middle drag pans, wheel zooms. Numeric XYZ fields remain available. Skeleton-only
view makes all joints selectable and reveals real depth. Fixed export camera
is independent from the orbit camera. + Key records pose; changing values or
dragging also records key; Copy/Paste and Delete Key affect selected part/frame.
FPS, frame count and Loop are editable. New clips can be added/renamed, and the
last custom clip can be removed (keeps old key indices stable). Ctrl+S saves.

3D motion uses per-view conversion of canonical rotation poses, quaternion
interpolation and virtual-tip two-segment CCD IK. The display uses projected
bone orientation rather than forcing bone motion into the sprite plane.
Native Godot AnimationLibrary (position + rotation tracks) can be baked for
current direction. Studio playback itself uses the custom quaternion sampler.
Export writes 64x64 PNG sprite sheets and SpriteFrames for every clip/direction.

LIMITS: 2.5D flat PNGs, not volumetric mesh; orbiting can reveal flat edges.
IK is approximate without anatomical joint limits or foot locking. Mouse rotation
is screen-axis based, not full Blender-style axis handles. No external animation
import/retargeting yet. Direction-specific assembly and keyframes are retained;
new edits are not automatically mirrored to other views. Motion templates are
untested visually and may need adjustment. No Godot binary in build environment:
no runtime test or actual render validation was possible.

PHASE 05.1:
- Animation mode: click yellow joint dots (selected joint cyan), drag using Move/Rotate/IK. Assembly mode still permits sprite picking. Skeleton-only view remains available.
- Separate pixel render layer; optional pixel-grid snap of projected texture corner, without changing the skeleton or assembly. 64/128/256 output choices affect both preview and PNG/SpriteFrames export. Rotation may still lose pixels at 64px.
- Autosave after 0.7 seconds of inactivity (after drag release), Ctrl+S, save indicator and save-on-close. JSON writes use temporary files and previous-version backups. Existing user:// paths and application name unchanged. First launch attempts backup_pre051 including asset overrides.
- Godot runtime not tested; save backup success depends on local file permissions. Save old Studio before opening this build; do not run both versions simultaneously.

Phase 05.2: Anatomical left/right display labels corrected for down view. Legacy bone IDs, asset paths, saved assemblies and keys remain unchanged. No automatic geometry migration. Runtime untested.

Phase 05.3: hold Alt in Preview 3D after selecting a joint, drag a colored X/Y/Z handle for world-axis-only translation (no rotation or IK). End-on axis uses diagonal depth handle. Existing save paths unchanged. Runtime not tested.
