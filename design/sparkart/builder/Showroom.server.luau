--!nonstrict
-- Shared floor and spawn. Each visitor builds their display locally.

local ground = Instance.new("Part")
ground.Name = "ShowroomFloor"
ground.Anchored = true
ground.Size = Vector3.new(120, 1, 190)
ground.Position = Vector3.new(36, -0.5, 80)
ground.Color = Color3.fromHex("#DCD6F5")
ground.Material = Enum.Material.SmoothPlastic
ground.TopSurface = Enum.SurfaceType.Smooth
ground.BottomSurface = Enum.SurfaceType.Smooth
ground.Parent = workspace

local spawn = Instance.new("SpawnLocation")
spawn.Name = "ShowroomSpawn"
spawn.Anchored = true
spawn.Size = Vector3.new(8, 1, 8)
spawn.Position = Vector3.new(36, 0.5, -12)
spawn.Neutral = true
spawn.Parent = workspace
