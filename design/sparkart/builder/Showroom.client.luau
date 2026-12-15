--!nonstrict
local RunService = game:GetService("RunService")
local art = game:GetService("ReplicatedStorage"):WaitForChild("SparkArt")
local Spec = require(art:WaitForChild("CreatureSpec"))
local Builder = require(art:WaitForChild("SparkBuilder"))
local Animator = require(art:WaitForChild("SparkAnimator"))

local ok, failures = Builder.audit(Spec)
assert(ok, table.concat(failures, "\n"))
local folder = Instance.new("Folder")
folder.Name = "SparkShowroom"
folder.Parent = workspace
local exhibits = {}
local previews = {"pose", "flee", "dart", "caught"}

local function addLabel(info)
	local label = Instance.new("BillboardGui")
	label.Size = UDim2.fromOffset(142, 35)
	label.StudsOffsetWorldSpace = Vector3.new(0, 4.5, 0)
	label.MaxDistance = 37
	label.Parent = info.root
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextScaled = true
	text.Font = Enum.Font.FredokaOne
	text.TextColor3 = Color3.fromHex("#2B2140")
	text.TextStrokeColor3 = Color3.fromHex("#FFFCF5")
	text.TextStrokeTransparency = 0.45
	text.Text = info.species.name .. "\n" .. info.rarity.rarity
	text.Parent = label
end

for row, speciesId in ipairs(Spec.SpeciesIds) do
	for column, rarityId in ipairs(Spec.RarityIds) do
		local origin = CFrame.new((7 - column) * 12, 0, (row - 1) * 14)
		local _, info = Builder.build(Spec, speciesId, rarityId, {origin = origin, parent = folder})
		addLabel(info)
		local animator = Animator.new(info)
		table.insert(exhibits, {animator = animator, position = origin.Position})
		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = info.species.name
		prompt.ActionText = "Preview pose"
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = info.root
		local index = 1
		prompt.Triggered:Connect(function()
			prompt.Enabled = false
			local mode = previews[index]
			animator:SetOrigin(origin)
			animator:Play(mode)
			local beat = info.species.animation
			local duration = if mode == "pose" then beat.pose.holdSeconds
				elseif mode == "dart" then beat.dart.seconds
				elseif mode == "caught" then beat.caught.seconds + 0.45 else 1.15
			task.delay(duration + 0.10, function()
				if not prompt.Parent then return end
				animator:SetOrigin(origin)
				animator:Play("idle")
				index = index % #previews + 1
				prompt.ActionText = "Preview " .. previews[index]
				prompt.Enabled = true
			end)
		end)
	end
	task.wait()
end

local elapsed = 0
local ticks = 0
local tickMs = 0
local peakTickMs = 0
local peakActive = 0
folder:SetAttribute("VariantCount", #exhibits)
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed < 1 / 30 then return end
	local frameDt = math.min(elapsed, 0.10)
	elapsed = 0
	local camera = workspace.CurrentCamera
	if not camera then return end
	local start = os.clock()
	local active = 0
	for _, exhibit in ipairs(exhibits) do
		local delta = camera.CFrame.Position - exhibit.position
		if delta:Dot(delta) <= 42 * 42 then
			exhibit.animator:Step(frameDt)
			active += 1
		end
	end
	local duration = (os.clock() - start) * 1000
	ticks += 1
	tickMs += duration
	peakTickMs = math.max(peakTickMs, duration)
	peakActive = math.max(peakActive, active)
	if ticks % 30 == 0 then
		folder:SetAttribute("AnimationSteps", ticks)
		folder:SetAttribute("AnimationMeanMs", tickMs / ticks)
		folder:SetAttribute("AnimationPeakMs", peakTickMs)
		folder:SetAttribute("PeakAnimatedCreatures", peakActive)
	end
end)
