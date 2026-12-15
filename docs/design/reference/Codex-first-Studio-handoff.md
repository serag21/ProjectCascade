# Spark Stampede showroom and art handoff

Open `SparkShowroom.rbxlx` in Roblox Studio and press Play. Walk through twelve species rows and seven rarity columns ordered Common through Secret. Approach an exhibit and use its prompt to preview pose, flee, dart and caught in sequence. The source and boards are in `builder/` and `boards/`. The JSON in the builder, the design archive and the attachment had identical SHA-256 hashes.

The local showroom is separate from Project Cascade [DEV]. Original production ownership stays with the Claude Code session. Review and adopt the art independently of gameplay, progression, remotes and persistence.

## Render review

Studio produced seven actual renders per species. The three hero boards illustrate every rarity. For the other nine species, the boards illustrate Common, Rare, Legendary and Secret. The remaining stages were compared with the JSON records and the shared rarity ladder. [Pip Pop, Bunvolt and Cubloom](qa/renders/comparison-1.jpg) · [Flutterwink, Sunshell and Zip Tail](qa/renders/comparison-2.jpg) · [Prism Prickle, Dune Fin and Crownlet](qa/renders/comparison-3.jpg) · [Ribbubble, Starwhirl and Antlume](qa/renders/comparison-4.jpg)

| Species | What to watch during integration |
| --- | --- |
| Pip Pop | Scarf now reads at Uncommon. The crest and straight leaf ears still differ from the board. |
| Bunvolt | The long ears and flame palette read. The zigzag shape of the ears needs a shaped mesh. |
| Cubloom | The face sits outside the flat body. The flower remains a plate with a round center. |
| Flutterwink | Wing markings and wing motion read. Check the two overlapping sets of wings at high rarity when placing the creature in the arena. |
| Sunshell | Shell, face and rarity accents read. The spiral is clearer from the side. |
| Zip Tail | Use a side view for the segmented tail. The fins retain the exported plate approximation. |
| Prism Prickle | Eyes are visible on the flat body. The body and spines retain the block approximation of the faceted crystal. |
| Dune Fin | Fins and rarity layers stay visible. Sail plates are broader and straighter than the artwork. |
| Crownlet | Ruff and cape read. The crown silhouette remains rectangular. |
| Ribbubble | Bow, dotted accents, and glow read. Ribbon curves and facial expressions remain simplified. |
| Starwhirl | The ring and rod arrangement read. Pinwheel tips need tapered meshes. |
| Antlume | The shoulder wings sit closer to the body. Antlers and leg shape remain straighter than the board. |

## Changes to adopt

- `SparkBuilder.build(Spec, speciesId, rarityId, options)` returns the model and its animation data. Keep all 12 IDs and 7 rarity keys mapped explicitly to the production registry. Start with an opt-in renderer in the main game. Support `details = false` and `outline = false` for distant or dense crowds. The showroom uses occluded Highlights for 12 Secret models and small world-space face and decal marks that do not consume BasePart slots.
- Wider scarf and stronger rarity wings fix accessories that were buried or disappearing. The flat-front eye fix exposes Cubloom's and Prickle's faces. Model records already include rarity height. Removing the duplicate animator lift keeps Mythic and Secret heights closer to the boards.
- `Animator.new(info)` supports explicit `Step(dt)` and the existing `Start()` API. Use a single distance-capped client update loop as the showroom does. The animation now restores the model after caught, resets repeated darts, and includes individual preview poses and Flutterwink's four base wings.
- `Showroom.server.luau` and `Showroom.client.luau` are demonstration scripts. Keep them in the isolated place. Keep server-authoritative movement and captures in the main game and drive the art and effects on the client.
- The primitive builder still uses straight cylinders for tapered tubes and blocks for several polygon plates and gems. Mouth animation, illustrated expressions, fitted texture decals, and exact starfield contours remain art work. Existing trail strips and particle sprite exports are references for a production asset pass. The showroom did not upload them. Check performance on a representative mobile device before expanding effects or nearby animation counts.

## Reproduce

Run `python builder/tools/lua_mock_test.py` and compile the package with `luau-compile --null`. Build the local place with `.tools/rojo/rojo.exe build builder/sparkart.project.json -o SparkShowroom.rbxlx`. See [supervisor runbook](SUPERVISOR.md) for the independent native MCP worker and proof scope.

## Final evidence

- The independent supervisor survived deliberate launcher interruption in disposable solo Play and verified Edit on two installed Studio versions. The second proof used Studio 0.750, the same version as the final showroom run. The proof scope is responsive, isolated solo sessions. [Current proof](qa/proof-current/report.json) · [Fault probes](qa/fault-probes/report.json)
- Studio evaluated all 84 builds and five animation states per variant, for 420 checks. The pose checks also verify that the ground aura stays level and at the exported height. The largest variant used 12 base and 20 effect parts. [Animation results](qa/animation-checks.json)
- The solo run loaded 84 models and 84 preview prompts. The client created 1,539 BaseParts and 7,943 total exhibit descendants. Over 120 local animation updates, it animated up to 19 nearby creatures, averaging 0.80 ms with a 1.46 ms peak. The solo server had the floor and spawn but no replicated exhibit models. These are desktop Studio script timings. [Run measurements](qa/review-final/showroom-runtime.json) · [Normal stop and Edit readback](qa/review-final/report.json)
