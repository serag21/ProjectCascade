# Build 2 asset kit: what to upload to make the audio real

The game runs with **zero uploads**: cues play a built-in Roblox placeholder or stay silent, and music is silent. Uploading is an **owner account action** (Roblox moderates audio and applies quotas), so no upload was performed. This kit lists exactly what to upload, in priority order, and how to wire it in one command.

All WAVs are original procedural audio from `tools/generate_audio.py`. Provenance, loudness and spectral checks are in [GAME1_AUDIO.md](GAME1_AUDIO.md); re-verify with:

```bash
python3 tools/generate_audio.py --verify
```

The waveform checks pass. **No file has been heard in Studio or approved by a listener.**

## Priority 1: the Meadow slice (19 files)

Upload these to hear everything Build 2 plays. "Silent now" means the cue makes no sound until uploaded.

| File in `assets/audio/` | Catalog key | Plays as | Without upload |
| --- | --- | --- | --- |
| `loop_close.wav` | `loop_close` | ring closes | built-in ping |
| `loop_cinch.wav` | `loop_cinch` | ring cinches the Sparks | **silent now** |
| `loop_whiff.wav` | `loop_whiff` | empty ring | built-in button |
| `ribbon_tick.wav` | `ribbon_tick` | near-close snap tick | built-in click |
| `catch.wav` | `catch` | each pop into the parade (pentatonic ladder) | built-in |
| `chain_tier.wav` | `chain_tier` | CHAIN ×2/×3, FEVER ×4 | built-in |
| `signature.wav` | `signature` | technique stinger (TIGHT, SNAP, MEDLEY) | **silent now** |
| `golden_catch.wav` | `golden_catch` | Stampede stinger, golden bank | built-in |
| `golden_spawn.wav` | `golden_spawn` | Bloom Burst opens, golden pillar | **silent now** |
| `gate_open.wav` | `gate_open` | Bloom Burst chime | **silent now** |
| `stampede_rumble.wav` | `stampede_rumble` | Stampede approach | **silent now** |
| `start_whistle.wav` | `start_whistle` | round GO, Stampede horn | **silent now** |
| `buzzer.wav` | `buzzer` | round end | **silent now** |
| `countdown.wav` | `countdown` | 3-2-1 | built-in |
| `dash.wav` | `dash` | dash | built-in |
| `bank.wav` | `bank` | run-through bank | built-in |
| `pop.wav` | `pop` | boop, bounce cap | built-in |
| `ui_click.wav` | `ui_click` (also fills `ui`) | dash ready/empty, menu | built-in |
| `music_meadow.wav` + `music_meadow_finale.wav` | `music_meadow`, `music_meadow_finale` | round music; the finale layer fades in at 85 s or at FEVER | **silent now** |

## Priority 2: creature voices (4 files, new in Build 2)

| File | Catalog key | Plays as | Without upload |
| --- | --- | --- | --- |
| `voice_pip.wav` | `voice_pip` | "pi-ip!" when a Pip notices you, huddles or pops | pitched built-in placeholder |
| `voice_bunvolt.wav` | `voice_bunvolt` | springy boing | pitched built-in placeholder |
| `voice_cubloom.wav` | `voice_cubloom` | low mrrp | pitched built-in placeholder |
| `voice_flutter.wav` | `voice_flutter` | twinkle trill | pitched built-in placeholder |

Voices fall off with distance and are capped at 5 per second (B2-08).

## Later (not used by the slice)

`upgrade.wav`, `round_reward.wav`, `rank_up.wav`, `ui_claim.wav`, `zap.wav`, `starstruck.wav`, `pop_meadow_loop.wav`, and the canyon and aurora music pairs. Uploading them now does no harm. The menu's upgrade and claim sounds use `upgrade`, `ui_claim` and `rank_up` where they already exist.

## Steps (about 15 minutes)

1. In Studio, open the dev place, then **View → Asset Manager → Bulk Import**. Select the Priority 1 and 2 WAVs. Upload under the account or group that owns the experience.
2. When moderation finishes, copy each asset ID (right-click → Copy Asset ID).
3. Save a JSON file mapping catalog keys to IDs. Keep it out of the repository, for example in `build/audio-ids.json`, which is git-ignored with the rest of `build/`:
   ```json
   {"loop_close": 1234567, "loop_cinch": 1234568, "voice_pip": 1234569}
   ```
4. Preview the change, then apply it:
   ```bash
   python tools/set_audio_ids.py build/audio-ids.json --dry-run
   ```
   ```bash
   python tools/set_audio_ids.py build/audio-ids.json
   ```
   It refuses unknown keys, a duplicate ID across files, and overwriting an existing ID without `--replace`.
5. Rebuild and reinstall:
   ```bash
   python tools/build_studio_install.py
   ```
   Uploaded originals play at their authored speed; the placeholder re-pitching applies only to built-ins.
6. Play a round and listen for: the cinch, each tier-up, the bud chime at 0:25, the Stampede rumble at 0:49, the buzzer, and the finale music layer.

## Textures

None are needed. The ribbon, snap preview, catch glow, pillar and card are solid-colour Beams, Highlights and GUI frames. Texture art (a ribbon sheen, a sparkle sheet) is optional polish for a later build. The design list is in `design/fable/data/asset_manifest.json`.
