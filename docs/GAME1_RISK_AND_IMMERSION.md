# Risk, camera and immersion (owner feedback, 2026-12-18)

The owner played build `1342c41` in Studio and asked for:
- More risk: obstacles, places to fall through, and respawning somewhere else having lost what you carried.
- A camera that isn't so zoomed out and can tilt as well as turn.
- Ideas for what would really grab players' attention and pull them in.

Everything here is built and tested offline. Nothing in this document has been seen in Studio yet. The look, feel and fairness are checked in an owner-approved Studio session, using the steps at the end.

## 1. Camera (done offline)

| Before | Now |
| --- | --- |
| Pitch fixed at 46° (38–54 only via debug keys) | The player tilts from −25° (looking up past the shoulder) to 80° (nearly top-down): right-drag, one-finger drag or right stick |
| Distance fixed at 38 studs | Default 26; zoom 10–60 with the mouse wheel, pinch, I/O or R3 (close / normal / far) |
| Right-drag turned left/right only | Right-drag turns **and** tilts; mouse up looks up, like the Roblox camera |
| Not saved | The chosen view is saved in the profile (`camSaved`, `camTilt`, `camZoom` as fractions of the ranges); Settings has **RESET CAMERA VIEW** |
| — | The camera stays above the ground map, so a low angle slides along the grass. Looking up aims a little higher, so the sky shows |
| — | One hint per session, 25 s after the camera takes over, only for players who never adjusted it |

The values live in `design/fable/data/tuning.json` (`camera`), generated into `Design/Tuning.luau`. Tests are in `tests/SparkMovement.spec.luau` (tilt, zoom, pinch, presets, floor, saved-view round trip, and profile defaults equal to the tuning).

## 2. Risk (this batch)

Design rules:
- **Readable.** Every drop has a glowing striped rim and rising mist; nothing is hidden or invisible.
- **Recoverable.** A fall costs only what you are carrying. Banked cash, the pen, the album and upgrades are never touched.
- **Solo-safe.** Every arena keeps a safe route between spawn, the herd and the bank. Risk buys a shortcut or a bonus; it is never required.

Details follow in the sections below as each piece lands.

## 3. Ideas to grab attention and pull players in

Ranked by how much I think each adds, honestly:

1. **Sound.** The game has no music or real sound effects in Studio yet: the original audio exists but is not uploaded (SS-05). Music, creature chirps, the lasso whoosh, the catch pop and the rumble of a stampede are a large share of what makes a game feel alive. This is the biggest single gap, and it is blocked on uploads (owner permission or ID verification).
2. **Make the Stampede a spectacle.** A stampede already runs every round (t=55: 12–18 Sparks charge along a route for 14 s), but it is modest and harmless: they swerve around you. It should be the title moment: a much bigger thundering herd with a ground rumble, a dust wall and the music swelling. Ring into it for a huge haul, but stand in its path and you get trampled and your parade spills. That is the moment people clip and come back for.
3. **Risk with recovery** (section 2): pits, crumbling bridges, rolling obstacles, and ledges with better Sparks.
4. **Creatures with personality.** Curious Sparks sidle up, shy ones bolt, caught ones squeak and celebrate in your pen. Players bond with creatures, and that bond is the strongest retention driver in the genre.
5. **Ride your best Spark.** A mount with a speed burst and a hop, so you can show off what you caught.
6. **A living world.** Day and night, weather per zone (Meadow fireflies at dusk, a Canyon dust storm, Aurora lights), and Sparks that only come out at night.
7. **A mystery on the horizon.** Something huge visible from spawn, such as a sleeping Titan Spark on the mountain. The whole server wakes it by catching together (a shared meter), which starts a server-wide Legend event. It gives a "what is that?!" first impression and a long-term goal.
8. **A dramatic arrival.** Drop in from the sky into the meadow, with Sparks scattering, instead of standing still at spawn.
