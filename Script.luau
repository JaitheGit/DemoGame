local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")

local RemoteEvent = script:WaitForChild("RemoteEvent")

--[[
	========================================================================
		SPIRAL GROUND CONSTRUCTOR
	========================================================================

	This script listens to a RemoteEvent and procedurally creates a forward-
	traveling spiral made of ground spikes/segments that rise from the floor.

	Design goals:
	- Single script solution
	- Good structure and readability
	- Demonstrates broad Roblox API understanding
	- Uses raycasting, CFrame math, TweenService, Debris, and metatables
	- Efficient enough to be practical in an actual game

	How it works:
	1. The player fires the remote.
	2. The server validates the character and finds the player’s root part.
	3. A forward origin point is chosen in front of the player.
	4. Multiple sample points are generated along a spiral path:
		- The spiral advances along LookVector
		- It swings side to side using RightVector
		- Each point is projected down to the ground using a raycast
	5. At each valid point, a new part rises from the ground
	6. Each part copies the detected floor’s color/material so the effect feels
	   embedded into the environment instead of randomly spawned

	Variant meanings:
	"1" = tight spiral
	"2" = medium spiral
	"3" = wide spiral

	Optional third argument:
		part
	If the caller passes a BasePart, the script will try to use that part as a
	reference for starting placement when sensible, but it is not required.

	========================================================================
]]

-- Folder used to keep generated pieces organized in Workspace
local effectsfoldername = "GeneratedSpiralEffects"

local effectsFolder = workspace:FindFirstChild(effectsfoldername)
if not effectsFolder then
	effectsFolder = Instance.new("Folder")
	effectsFolder.Name = effectsfoldername
	effectsFolder.Parent = workspace
end

--[[
	Configuration for each variant.
	The goal here is to keep the main generation code generic and let the
	variant dictate the “personality” of the spiral.
]]
local variantconfig = {
	["1"] = {
		segments = 28,
		forwardStep = 3.2,
		sideAmplitude = 2.25,
		angleStep = math.rad(42),
		partSize = Vector3.new(2.1, 4.2, 2.1),
		riseTime = 0.18,
		lifetime = 4,
		startDistance = 5,
		heightOffset = 2.1,
		randomYaw = 10,
		randomSize = 0.2,
	},
	["2"] = {
		segments = 32,
		forwardStep = 3.6,
		sideAmplitude = 3.8,
		angleStep = math.rad(36),
		partSize = Vector3.new(2.5, 4.8, 2.5),
		riseTime = 0.2,
		lifetime = 4.5,
		startDistance = 5.5,
		heightOffset = 2.4,
		randomYaw = 16,
		randomSize = 0.3,
	},
	["3"] = {
		segments = 36,
		forwardStep = 4.1,
		sideAmplitude = 5.75,
		angleStep = math.rad(30),
		partSize = Vector3.new(3.1, 5.3, 3.1),
		riseTime = 0.22,
		lifetime = 5,
		startDistance = 6,
		heightOffset = 2.65,
		randomYaw = 22,
		randomSize = 0.4,
	},
}

-- default settings
local basesettings = {
	castHeight = 18,
	castDepth = 80,
	maxSlopeDot = 0.25,
	transparency = 0,
	canCollide = true,
	anchored = true,
	topMaterialFallback = Enum.Material.Slate,
	topColorFallback = Color3.fromRGB(99, 95, 98),
	tweenStyle = Enum.EasingStyle.Back,
	tweenDirection = Enum.EasingDirection.Out,
	fadeTime = 0.18,
	fadeBuffer = 0.2,
}

-- spiralbuilder metatable to organize functions
local SpiralBuilder = {}
SpiralBuilder.__index = SpiralBuilder

function SpiralBuilder.new(player, character, humanoid, rootPart, variant, referencePart)
	local self = setmetatable({}, SpiralBuilder)

	self.Player = player
	self.Character = character
	self.Humanoid = humanoid
	self.RootPart = rootPart
	self.ReferencePart = referencePart

	self.Config = variantconfig[tostring(variant)] or variantconfig["2"]
	self.Alive = true

	self.RaycastParams = RaycastParams.new()
	self.RaycastParams.FilterType = Enum.RaycastFilterType.Exclude
	self.RaycastParams.FilterDescendantsInstances = {
		character,
		effectsFolder,
	}

	return self
end

 -- verify character
function SpiralBuilder:IsCharacterUsable()
	if not self.Character or not self.Character.Parent then
		return false
	end

	if not self.Humanoid or self.Humanoid.Health <= 0 then
		return false
	end

	if not self.RootPart or not self.RootPart.Parent then
		return false
	end

	return true
end

 
function SpiralBuilder:GetFlatBasis()
	local look = self.RootPart.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)

	if flatLook.Magnitude < 0.001 then
		flatLook = Vector3.new(0, 0, -1)
	else
		flatLook = flatLook.Unit
	end

	local flatRight = flatLook:Cross(Vector3.yAxis).Unit * -1
	return flatLook, flatRight
end

 
function SpiralBuilder:GetStartPosition()
	local flatLook = self:GetFlatBasis()
	local startDistance = self.Config.startDistance

	if self.ReferencePart and self.ReferencePart:IsA("BasePart") and self.ReferencePart.Parent then
		local refPos = self.ReferencePart.Position
		local rootPos = self.RootPart.Position
		local offset = refPos - rootPos

		-- Use reference part only if it is reasonably near the player,
		-- so a malicious or accidental faraway part does not create nonsense.
		if offset.Magnitude <= 40 then
			local blended = rootPos + offset * 0.4 + flatLook * 2
			return blended
		end
	end

	return self.RootPart.Position + flatLook * startDistance
end


function SpiralBuilder:groundcast(worldPosition)
	local origin = worldPosition + Vector3.new(0, basesettings.castHeight, 0)
	local direction = Vector3.new(0, -(basesettings.castHeight + basesettings.castDepth), 0)

	local result = workspace:Raycast(origin, direction, self.RaycastParams)
	if not result then
		return nil
	end

	return result
end

-- usable
function SpiralBuilder:isgroundnormalacceptable(normal)
	return normal:Dot(Vector3.yAxis) >= basesettings.maxSlopeDot
end

-- floor data
function SpiralBuilder:getsurfaceappearance(rayResult)
	if not rayResult then
		return basesettings.topMaterialFallback, basesettings.topColorFallback
	end

	local hitInstance = rayResult.Instance
	local material = rayResult.Material
	local color = basesettings.topColorFallback

	if hitInstance and hitInstance:IsA("BasePart") then
		color = hitInstance.Color
	elseif hitInstance and hitInstance:IsA("Terrain") then
		color = workspace.Terrain:GetMaterialColor(material)
	end

	return material, color
end

-- spiralish math

function SpiralBuilder:getsamplepoint(index)
	local flatLook, flatRight = self:GetFlatBasis()
	local cfg = self.Config

	local startPosition = self:GetStartPosition()
	local angle = index * cfg.angleStep

	local forwardOffset = flatLook * (index * cfg.forwardStep)
	local sideOffset = flatRight * (math.cos(angle) * cfg.sideAmplitude)
	local verticalWave = math.sin(angle * 1.35) * 0.35

	return startPosition + forwardOffset + sideOffset + Vector3.new(0, verticalWave, 0)
end

-- size randomizing
function SpiralBuilder:GetSegmentSize()
	local baseSize = self.Config.partSize
	local variance = self.Config.randomSize

	local dx = (math.random() * 2 - 1) * variance
	local dy = (math.random() * 2 - 1) * variance
	local dz = (math.random() * 2 - 1) * variance

	return Vector3.new(
		math.max(1, baseSize.X + dx),
		math.max(1.5, baseSize.Y + dy),
		math.max(1, baseSize.Z + dz)
	)
end


function SpiralBuilder:buildsegcframe(position, normal, yawDegrees)
	local flatLook = select(1, self:GetFlatBasis())
	local lookTarget = position + flatLook

	local baseCF = CFrame.lookAt(position, lookTarget, normal)
	local yaw = math.rad(yawDegrees)

	return baseCF * CFrame.Angles(0, yaw, 0)
end

-- segments
function SpiralBuilder:createsegment(index, groundResult)
	local cfg = self.Config
	local material, color = self:GetSurfaceAppearance(groundResult)
	local size = self:GetSegmentSize()

	local groundPosition = groundResult.Position
	local normal = groundResult.Normal

	local yawDegrees = (math.random() * 2 - 1) * cfg.randomYaw
	local targetPosition = groundPosition + normal * (size.Y * 0.5)
	local targetCF = self:buildsegcframe(targetPosition, normal, yawDegrees)

	local buriedPosition = groundPosition - normal * (size.Y * 0.6)
	local startCF = self:buildsegcframe(buriedPosition, normal, yawDegrees)

	local segment = Instance.new("Part")
	segment.Name = "SpiralSegment"
	segment.Size = Vector3.new(size.X, 0.1, size.Z)
	segment.Material = material
	segment.Color = color
	segment.Anchored = basesettings.anchored
	segment.CanCollide = basesettings.canCollide
	segment.CastShadow = true
	segment.Transparency = basesettings.transparency
	segment.TopSurface = Enum.SurfaceType.Smooth
	segment.BottomSurface = Enum.SurfaceType.Smooth
	segment.CFrame = startCF
	segment.Parent = effectsFolder

	
	local growTween = TweenService:Create(
		segment,
		TweenInfo.new(
			cfg.riseTime,
			basesettings.tweenStyle,
			basesettings.tweenDirection
		),
		{
			Size = size,
			CFrame = targetCF,
		}
	)

	growTween:Play()

	-- fade out
	task.delay(cfg.lifetime - basesettings.fadeTime - basesettings.fadeBuffer, function()
		if segment and segment.Parent then
			local fadeTween = TweenService:Create(
				segment,
				TweenInfo.new(basesettings.fadeTime, Enum.EasingStyle.Linear, Enum.EasingDirection.Out),
				{
					Transparency = 1,
				}
			)
			fadeTween:Play()
		end
	end)

	Debris:AddItem(segment, cfg.lifetime)
	return segment
end

-- generation code
function SpiralBuilder:Generate()
	if not self:ischaracterusable() then
		return
	end

	local createdCount = 0

	for i = 1, self.Config.segments do
		if not self:ischaracterusable() then
			break
		end

		local samplePoint = self:getsamplepoint(i)
		local groundResult = self:groundcast(samplePoint)

		if groundResult and self:isgroundnormalacceptable(groundResult.Normal) then
			self:CreateSegment(i, groundResult)
			createdCount += 1
		end

		
		task.wait(0.05)
	end

	return createdCount
end

-- cd tracking
local playerCooldowns = {}

local function isOnCooldown(player)
	local lastTime = playerCooldowns[player]
	if not lastTime then
		return false
	end

	return (os.clock() - lastTime) < 1.25
end

local function setCooldown(player)
	playerCooldowns[player] = os.clock()
end

local function validateVariant(variant)
	variant = tostring(variant)
	if variantconfig[variant] then
		return variant
	end
	return "2"
end

-- player cleanup
game.Players.PlayerRemoving:Connect(function(player)
	playerCooldowns[player] = nil
end)


RemoteEvent.OnServerEvent:Connect(function(plr, variant, part)
	if typeof(plr) ~= "Instance" or not plr:IsA("Player") then
		return
	end

	if isOnCooldown(plr) then
		return
	end

	local char = plr.Character
	if not char then
		warn("Spiral cast rejected: missing character for", plr.Name)
		return
	end

	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")

	if not hum or not hrp then
		warn("Spiral cast rejected: missing humanoid or root part for", plr.Name)
		return
	end

	if hum.Health <= 0 then
		return
	end

	variant = validateVariant(variant)

	if part ~= nil and not (typeof(part) == "Instance" and part:IsA("BasePart")) then
		part = nil
	end

	setCooldown(plr)

	local builder = SpiralBuilder.new(plr, char, hum, hrp, variant, part)
	local createdCount = builder:Generate()

	if not createdCount or createdCount <= 0 then
		return
	end
end)
 