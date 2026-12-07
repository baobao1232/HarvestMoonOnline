HVM Character Editor V0.2
Save your open project JSON before closing the old editor. Close its CMD window.
Extract this ZIP into the HVM project folder (contains project.godot), overwrite index.html, run OPEN_CHARACTER_EDITOR.bat.
Only tools/character_editor/index.html is replaced. Python 3 still required.
Missing direction: preview uses an imported sprite temporarily (warning shown); actual export still requires correct directional sprites. Right can auto-flip left.
Xoa removes an imported direction; Xoa toan bo removes all imported sprites from current editor project, not game files. Undo restores.
Pixel Editor: select direction, pen/eraser/color picker, add transparent 1px border. Changes update shared direction in all frames, and saved JSON. Original PNG files are not overwritten. Save JSON before closing.
Existing base hat and hair remain unchanged. No per-frame pixel override in this version.
Validation: JavaScript syntax checked; source metadata reads 26 animations. Browser runtime test blocked by environment browser policy; not tested in Godot.
