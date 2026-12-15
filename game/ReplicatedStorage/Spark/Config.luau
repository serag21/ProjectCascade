-- All authored content is original. Colors are RGB bytes; this module is engine-independent.
local Config = {
	RoundSeconds = 110,
	IntermissionSeconds = 8,
	MaxCarry = 8,
	CaptureRadius = 10,
	CaptureCooldown = 0.65,
	DashCooldown = 3,
	WalkSpeed = 22,
	-- Round medal thresholds, calibrated with tools/economy_model.luau against the
	-- live scoring rules (chain tiers every 5 catches, heat multiplier).
	Medals = {Bronze=300, Silver=1000, Gold=2500, Radiant=5000},
	-- Golden finale variant (any species of the arena, server RNG; this list is the
	-- fallback). A golden catch is worth triple glow and marks the species Gilded.
	GoldenSpecies = {"flutter", "dunefin", "antlume"},
	GoldenValueMultiplier = 3,
	-- Species Signatures (D21): each behaviour family has one signature technique.
	-- DASH = dash catch or dash-through; PRECISE = precision catch; TOGETHER = multi-dash
	-- or herded; RHYTHM = caught while the chain multiplier is already x2+.
	SignatureStars = {10, 25, 50},
	Signatures = {
		DASH = {label="DASH IT!", hint="Dash into it or dash through it"},
		PRECISE = {label="PRECISE!", hint="Get close and face it"},
		TOGETHER = {label="TOGETHER!", hint="Catch it in a multi-dash or herd it"},
		RHYTHM = {label="ON RHYTHM!", hint="Catch it while your chain is x2 or higher"},
	},
	Creatures = {
		{id="pip", name="Pip Pop", shape="orb", color={255,210,65}, value=3, speed=8, behavior="wander", signature="RHYTHM", biome=1, rarity="Common", trait="Wobbles toward the herd"},
		{id="bunvolt", name="Bunvolt", shape="ears", color={255,132,177}, value=4, speed=11, behavior="flee", signature="DASH", biome=1, rarity="Common", trait="Bounds away when approached"},
		{id="cubloom", name="Cubloom", shape="cube", color={114,232,164}, value=5, speed=7, behavior="herd", signature="TOGETHER", biome=1, rarity="Uncommon", trait="Sticks close to friends"},
		{id="flutter", name="Flutterwink", shape="moth", color={179,146,255}, value=7, speed=13, behavior="zigzag", signature="PRECISE", biome=1, rarity="Rare", trait="Zigzags around the chase"},
		{id="sunshell", name="Sunshell", shape="shell", color={255,185,88}, value=6, speed=7, behavior="herd", signature="TOGETHER", biome=2, rarity="Common", trait="Patient turns reward flanking"},
		{id="ziptail", name="Zip Tail", shape="comet", color={255,110,93}, value=8, speed=15, behavior="flee", signature="DASH", biome=2, rarity="Uncommon", trait="Quick in a straight line"},
		{id="prickle", name="Prism Prickle", shape="prism", color={98,223,224}, value=9, speed=10, behavior="zigzag", signature="PRECISE", biome=2, rarity="Uncommon", trait="Makes sharp playful turns"},
		{id="dunefin", name="Dune Fin", shape="fin", color={126,172,255}, value=12, speed=14, behavior="wander", signature="RHYTHM", biome=2, rarity="Rare", trait="Cruises the canyon lanes"},
		{id="crownlet", name="Crownlet", shape="crown", color={255,224,131}, value=9, speed=10, behavior="herd", signature="TOGETHER", biome=3, rarity="Common", trait="Leads a luminous parade"},
		{id="ribbubble", name="Ribbubble", shape="ribbon", color={242,137,238}, value=11, speed=13, behavior="zigzag", signature="PRECISE", biome=3, rarity="Uncommon", trait="Loops through the aurora"},
		{id="starwhirl", name="Starwhirl", shape="star", color={155,243,255}, value=14, speed=16, behavior="flee", signature="DASH", biome=3, rarity="Rare", trait="A fast dash-timing challenge"},
		{id="antlume", name="Antlume", shape="antler", color={193,176,255}, value=16, speed=12, behavior="wander", signature="RHYTHM", biome=3, rarity="Rare", trait="Wide turns reveal an opening"},
	},
	Biomes = {
		{id="meadow", name="Pop Meadow", color={89,211,156}, accent={255,214,72}, unlock=0, description="Soft hills, friendly herds, golden goal."},
		{id="canyon", name="Fizz Canyon", color={242,155,109}, accent={94,234,239}, unlock=30, description="Flank faster sparks between candy mesas."},
		{id="aurora", name="Aurora Arcade", color={126,118,220}, accent={244,146,226}, unlock=90, description="Read the turns of the brightest stampede."},
	},
	Upgrades = {
		-- Build 2 (decision B2-11): re-keyed to the loop. rechargePerLevel / snapPerLevel /
		-- carryPerLevel apply on top of Design.Tuning; the older fields stay for Loadout.
		boots={name="Dash Boots", costs={40,160,450}, description="Dash charges refill 0.3 s faster per level.", cooldownReduction=0.35, rechargePerLevel=0.3},
		magnet={name="Herd Halo", costs={50,180,500}, description="Your ribbon snaps shut from 0.5 studs farther per level.", radiusPerLevel=1.5, snapPerLevel=0.5},
		basket={name="Parade Pack", costs={40,150,420}, description="Carry 3 more Sparks in your parade per level.", capacityPerLevel=2, carryPerLevel=3},
	},
	-- Hype release: redeemable codes (case-insensitive, once per player). Rewards are
	-- minutes of current income with a floor; add new codes with each update.
	Codes = {
		LASSO = {minutes = 3, min = 500},
		SPARKS = {minutes = 3, min = 500},
		STAMPEDE = {minutes = 5, min = 1000},
	},
	-- Hype release (H3): Spark Storm (schedule in Storm.luau). burst = extra
	-- storm-rolled Sparks per occupied zone at the start of each storm.
	Storm = {enabled = true, burst = 4, megaBurst = 6},
	-- Zone events (2026-12-14): each zone's signature event (Fizz Geysers in the
	-- Canyon, Starfall in the Aurora), the shared co-op Legends and the hourly First
	-- Spark contest. Schedules: ZoneEvents.luau. Turn one off here to remove it.
	ZoneEvents = {geysers = true, starfall = true, legends = true, firstSpark = true},
	Quests = {
		{id="first_haul", name="A parade begins", metric="totalBanked", target=3, reward=10},
		{id="first_round", name="Take a victory lap", metric="rounds", target=1, reward=15},
		{id="precision_path", name="Precision path", description="Close 6 TIGHT loops (a snug ring with nothing wasted).", metric="precision", target=6, reward=20},
		{id="dash_rhythm", name="Dash rhythm", description="Snap 3 loops shut with a dash (SNAP).", metric="dashCatches", target=3, reward=20},
		{id="chain_artist", name="Chain artist", description="Keep a 6-link chain: loop again before the chain timer runs out.", metric="bestChain", target=6, reward=30},
		{id="challenge_trio", name="Challenge trio", description="Bank the goal in 3 completed rounds.", metric="challenges", target=3, reward=35},
		{id="arena_medalist", name="Arena medalist", description="Earn Bronze (300 skill) in each arena.", metric="bronzeArenas", target=3, reward=50},
		{id="meadow_album", name="Meet the meadow", metric="species", target=4, reward=30},
		{id="herd_helper", name="Herd helper", metric="totalBanked", target=30, reward=40},
		{id="three_laps", name="Encore explorer", metric="rounds", target=3, reward=45},
		{id="spark_scout", name="Spark scout", metric="species", target=8, reward=65},
		{id="parade_master", name="Parade master", metric="totalBanked", target=100, reward=90},
		{id="complete_album", name="The whole bright bunch", metric="species", target=12, reward=150},
	},
	-- Earned from repeat catches. No random roll, purchase, or consumed creature.
	Mutations = {
		{id="glow", name="Glow", threshold=5, description="Bank five of a species to unlock its glow."},
		{id="prism", name="Prism", threshold=15, description="Bank fifteen of a species to unlock its prism trail."},
		{id="radiant", name="Radiant", threshold=50, description="Bank fifty of a species to make it radiant."},
	},
}
return Config
