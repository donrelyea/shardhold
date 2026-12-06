# Music

Don is writing the real soundtrack. Until those files are here, the game plays a short synthesized loop from `scripts/render/audio_director.gd`.

Drop replacements in this folder:

- `menu.ogg` plays on the front menu, the lobby, and the options screen
- `match.ogg` plays once a match has started

WAV works too (`menu.wav`, `match.wav`). Ogg is preferred. The file is loaded as Godot `AudioStream`, so keep it as one looping piece. The Music bus slider in Options controls it, separate from SFX, Voice, and UI.

Delete a file to fall back to the placeholder.
