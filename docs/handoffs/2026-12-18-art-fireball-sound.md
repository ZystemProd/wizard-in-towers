# art: Fireball sounds with a distance model
Branch/worktree: worktree-agent-a3918b1209b342eb4
Status: done (not auditioned: I cannot listen)

## Changed
- scripts/world/FireballSound.gd (+.uid) — new, all synthesis + cache: impact(variant 0-2, band near/mid/far), cast(), flight_loop(); mono 22.05 kHz, tanh + normalised to 0.7 FS. Reference not used or embedded.
- scripts/world/FireballImpactFx.gd — old _make_boom/_make_whoosh removed; impact now picks band by camera distance (<150 m near, <600 mid, else far), pitch +-5%, AudioStreamPlayer3D with LOGARITHMIC falloff (unit 120 m: ~-18 dB at 1 km), speed-of-sound delay 343 m/s capped 0.8 s, slight air-absorption filter. Cast plays FireballSound.cast() non-positionally. Variants are rendered lazily and warmed one per frame outside headless (all 9 impacts + cast + loop render in ~0.25 s total).
- scripts/world/FireballVisual.gd — AudioStreamPlayer3D "Roar" on the ball (flight loop, doppler on, log falloff, unit 60 m), fades out when the ball lands. Enemy balls get it too.
- Exports changed in FireballImpactFx: boom_unit_size 700->120, sound_delay_per_metre -> speed_of_sound (343), max_sound_delay 0.4->0.8.

## Verified
- --import; fireball, fireball_feel, enemy_wizard, forest PASS; boot 900 frames no errors (one "2 ObjectDB instances leaked at exit" warning appeared after adding the static sound cache; harmless, not chased).
- Spectrograms (ffmpeg showspectrumpic) of near impact vs the analysed reference: both show a held low roar 20-250 Hz for ~2.3 s then fade, highs dying first, crackle as vertical ticks dense early and thinning. Ours is a little weaker in 500-3000 Hz mids than the reference and the 8 ms crack is barely visible at onset; tuned once (denser crackle, mid layer). Far render: only rumble below ~800 Hz, cutoff sliding down, long echo tail to ~5 s. Cast/flight spectrograms rendered, low-dominant as intended.

## Heads-up
- Needs a human listen: crack level, crackle density, flight-roar volume (-4 dB) are guesses from spectrograms.
- ball passing 400 m away uses doppler (idle step) so pitch will swoop; set doppler_tracking to disabled in FireballVisual._build_roar if it is too much.
