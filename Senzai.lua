if not isfile("Senzai.rbxmx") then
writefile("Senzai.rbxmx", game:HttpGet("https://github.com/ian49972/RBXMS/raw/refs/heads/main/Senzai.rbxmx"))
end

writefile("SenzaiJ.mp3", game:HttpGet("https://github.com/ian49972/smth/raw/refs/heads/main/SenzaiJ.mp3"))


writefile("SenzaiTheme.mp3", game:HttpGet("https://github.com/ian49972/smth/raw/refs/heads/main/SenzaiTheme.mp3"))


local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TS = game:GetService("TweenService")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local character = player.Character or player.CharacterAdded:Wait()
local rootPart = character:WaitForChild("HumanoidRootPart")
local humanoid = character:WaitForChild("Humanoid")

local camConn = nil
local originalCameraType = camera.CameraType
local originalCameraSubject = nil

local SIGHT_RANGE = 60
local senzai = nil
local senzaiRoot = nil
local senzaiHumanoid = nil
local hitbox = nil

local currentWalkAnim = nil
local currentRunAnim = nil
local currentShineAnim = nil
local wanderThread = nil
local chaseThread = nil
local clone = nil
local cloneAnim = nil
local hitboxTriggered = false
local isChasing = false

local chaseGui = nil
local chaseImage = nil
local themeSound = nil
local sightConn = nil
local wanderSimplePath = nil

local rbxmx = game:GetObjects(getcustomasset("Senzai.rbxmx"))[1]
if not rbxmx then
    warn("Failed to load Senzai.rbxmx")
    return
end

rbxmx.Parent = ReplicatedStorage

local senzaiTemplate = rbxmx:FindFirstChild("Senzai", true)
local animFolder = rbxmx:FindFirstChild("SenzaiAnims")

local walkKF         = animFolder and animFolder:FindFirstChild("Walk")
local runKF          = animFolder and animFolder:FindFirstChild("Run")
local shineKF        = animFolder and animFolder:FindFirstChild("Shine")
local shinePlayerKF  = animFolder and animFolder:FindFirstChild("ShinePlayer")

local EasingStyleMap = {
	[Enum.PoseEasingStyle.Linear]   = Enum.EasingStyle.Linear,
	[Enum.PoseEasingStyle.Bounce]   = Enum.EasingStyle.Bounce,
	[Enum.PoseEasingStyle.Cubic]    = Enum.EasingStyle.Cubic,
	[Enum.PoseEasingStyle.Elastic]  = Enum.EasingStyle.Elastic,
	[Enum.PoseEasingStyle.Constant] = Enum.EasingStyle.Linear,
}

local EasingDirectionMap = {
	[Enum.PoseEasingDirection.In]    = Enum.EasingDirection.In,
	[Enum.PoseEasingDirection.Out]   = Enum.EasingDirection.Out,
	[Enum.PoseEasingDirection.InOut] = Enum.EasingDirection.InOut,
}

local function PlayKeyframeSequence(Model, KeyframeSequence, SpeedMult)
	SpeedMult = SpeedMult or 1.4
	if not KeyframeSequence then return {Stop = function() end} end

	local keyframes = {}
	for _, kf in ipairs(KeyframeSequence:GetKeyframes()) do
		table.insert(keyframes, {Time = kf.Time, KF = kf})
	end
	table.sort(keyframes, function(a,b) return a.Time < b.Time end)

	if #keyframes == 0 then return {Stop = function() end} end

	local motorMap, boneMap, valueMap, tweenList = {}, {}, {}, {}

	local function ResolveInstance(pose)
		local name = pose.Name
		if motorMap[name] then return motorMap[name], "Motor6D" end
		if boneMap[name] then return boneMap[name], "Bone" end

		for _, motor in ipairs(Model:GetDescendants()) do
			if motor:IsA("Motor6D") and motor.Part1 and motor.Part0 and motor.Part1.Name == name and motor.Part0.Name == pose.Parent.Name then
				motorMap[name] = motor
				return motor, "Motor6D"
			end
		end
		for _, bone in ipairs(Model:GetDescendants()) do
			if bone:IsA("Bone") and bone.Name == name and bone.Parent and bone.Parent.Name == pose.Parent.Name then
				boneMap[name] = bone
				return bone, "Bone"
			end
		end
		return nil, nil
	end

	local poseTables = {}
	for i, entry in ipairs(keyframes) do
		local tab = {Time = entry.Time, Poses = {}}
		for _, pose in ipairs(entry.KF:GetDescendants()) do
			if pose:IsA("Pose") and pose.Weight > 0 then
				local instance, typ = ResolveInstance(pose)
				if instance then
					if not valueMap[pose.Name] then
						local val = Instance.new("CFrameValue")
						val.Name = "AnimValue"
						val.Parent = instance
						valueMap[pose.Name] = val
					end
					tab.Poses[pose.Name] = {
						Instance = instance,
						Type = typ,
						CFrame = pose.CFrame,
						Style = pose.EasingStyle,
						Dir = pose.EasingDirection,
					}
				end
			end
		end
		poseTables[i] = tab
	end

	for i = 1, #poseTables-1 do
		local kf1 = poseTables[i]
		local kf2 = poseTables[i+1]
		local duration = (kf2.Time - kf1.Time) / SpeedMult
		local group = {Duration = duration, Tweens = {}}

		for name, data2 in pairs(kf2.Poses) do
			local data1 = kf1.Poses[name] or poseTables[1].Poses[name]
			if data1 then
				local ti = TweenInfo.new(duration,
					EasingStyleMap[data2.Style] or Enum.EasingStyle.Linear,
					EasingDirectionMap[data2.Dir] or Enum.EasingDirection.InOut)
				local tween = TS:Create(valueMap[name], ti, {Value = data2.CFrame})
				group.Tweens[name] = tween
			end
		end
		table.insert(tweenList, group)
	end

	local heartbeatConn = RunService.Heartbeat:Connect(function()
		for name, valObj in pairs(valueMap) do
			local cf = valObj.Value
			local entry = poseTables[1].Poses[name]
			if entry then
				if entry.Type == "Motor6D" then
					entry.Instance.Transform = cf
				else
					entry.Instance.Transform = cf
				end
			end
		end
	end)

	local playing = true
	local function PlayOnce()
		for _, group in ipairs(tweenList) do
			for _, tween in pairs(group.Tweens) do tween:Play() end
			task.wait(group.Duration)
		end
	end

	task.spawn(function()
		while playing and Model and Model.Parent do
			PlayOnce()
			task.wait()
		end
	end)

	return {
		Stop = function()
			playing = false
			if heartbeatConn then heartbeatConn:Disconnect() end
			for _, group in ipairs(tweenList) do
				for _, tween in pairs(group.Tweens) do tween:Cancel() end
			end
			for _, v in pairs(valueMap) do v:Destroy() end
		end
	}
end

local function SetCinematicCamera(cloneHead)
	if camConn then camConn:Disconnect() end
	originalCameraType = camera.CameraType
	originalCameraSubject = camera.CameraSubject

	camera.CameraType = Enum.CameraType.Scriptable
	camera.CameraSubject = nil
	camera.FieldOfView = 70

	if cloneHead then
		camConn = RunService.RenderStepped:Connect(function()
			camera.CFrame = cloneHead.CFrame
		end)
	end
end

local function RestoreCamera()
	if camConn then camConn:Disconnect() camConn = nil end
	camera.CameraType = originalCameraType or Enum.CameraType.Custom
	camera.CameraSubject = originalCameraSubject or humanoid
	camera.FieldOfView = 70
	humanoid.CameraOffset = Vector3.new(0, 0, 0)
end

local function StartChaseTheme()
	if themeSound then 
		themeSound:Stop()
		themeSound:Destroy() 
	end

	themeSound = Instance.new("Sound")
	themeSound.SoundId = getcustomasset("SenzaiTheme.mp3")
	themeSound.Volume = 1
	themeSound.Looped = true
	themeSound.Parent = workspace
	themeSound:Play()
end

local function StopChaseTheme()
	if themeSound then
		themeSound:Stop()
		themeSound:Destroy()
		themeSound = nil
	end
end

local function ShowChaseOverlay()
	if chaseGui then return end

	chaseGui = Instance.new("ScreenGui")
	chaseGui.Name = "SenzaiChaseGui"
	chaseGui.IgnoreGuiInset = true
	chaseGui.ResetOnSpawn = false
	chaseGui.Parent = player.PlayerGui

	chaseImage = Instance.new("ImageLabel")
	chaseImage.Name = "ChaseImage"
	chaseImage.Size = UDim2.fromScale(1, 1)
	chaseImage.BackgroundTransparency = 1
	chaseImage.Image = "rbxassetid://137646933524982"
	chaseImage.ImageTransparency = 0.4
	chaseImage.Parent = chaseGui
end

local function HideChaseOverlay()
	if chaseGui then
		chaseGui:Destroy()
		chaseGui = nil
		chaseImage = nil
	end
end

local function ShowCatchText()
	local dialogueGui = Instance.new("ScreenGui")
	dialogueGui.Name = "SenzaiCatchText"
	dialogueGui.IgnoreGuiInset = true
	dialogueGui.ResetOnSpawn = false
	dialogueGui.Parent = player.PlayerGui

	local textLabel = Instance.new("TextLabel")
	textLabel.Name = "CatchLabel"
	textLabel.Size = UDim2.new(0.6, 0, 0, 80)
	textLabel.Position = UDim2.new(0.5, 0, 0.85, 0)
	textLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	textLabel.BackgroundTransparency = 1
	textLabel.Text = ""
	textLabel.TextColor3 = Color3.fromRGB(255, 0, 0)
	textLabel.TextScaled = true
	textLabel.Font = Enum.Font.SourceSans
	textLabel.TextStrokeTransparency = 0.5
	textLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
	textLabel.TextWrapped = true
	textLabel.Parent = dialogueGui

	local fullText = "Senzai: DIE! DIE! DIE! JUST DIE ALREADY!!!"

	task.spawn(function()
		for i = 1, #fullText do
			if not textLabel or not textLabel.Parent then return end
			textLabel.Text = fullText:sub(1, i)
			task.wait(0.04)
		end

		task.delay(2, function()
			if textLabel and textLabel.Parent then
				local fadeTween = TS:Create(textLabel, TweenInfo.new(1.2, Enum.EasingStyle.Quart, Enum.EasingDirection.In), {
					TextTransparency = 1
				})
				fadeTween:Play()
				fadeTween.Completed:Connect(function()
					if dialogueGui then
						dialogueGui:Destroy()
					end
				end)
			end
		end)
	end)
end

local function IsPathBlocked(startPos, endPos)
	local direction = (endPos - startPos).Unit
	local distance = (endPos - startPos).Magnitude + 4
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = {senzai}
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true

	local result = workspace:Raycast(startPos + Vector3.new(0, 3, 0), direction * distance, params)
	return result ~= nil
end

local SimplePath = {}
SimplePath.__index = SimplePath

SimplePath.StatusType = { Idle = "Idle"; Active = "Active"; }
SimplePath.ErrorType = { LimitReached = "LimitReached"; TargetUnreachable = "TargetUnreachable"; ComputationError = "ComputationError"; AgentStuck = "AgentStuck"; }

function SimplePath.new(agent)
	local self = setmetatable({
		_settings = {TIME_VARIANCE = 0.07; COMPARISON_CHECKS = 1; JUMP_WHEN_STUCK = true},
		_events = {
			Reached = Instance.new("BindableEvent"),
			WaypointReached = Instance.new("BindableEvent"),
			Blocked = Instance.new("BindableEvent"),
			Error = Instance.new("BindableEvent"),
			Stopped = Instance.new("BindableEvent"),
		},
		_agent = agent,
		_humanoid = agent:FindFirstChildOfClass("Humanoid"),
		_path = PathfindingService:CreatePath(),
		_status = SimplePath.StatusType.Idle,
		_t = 0,
	}, SimplePath)
	return self
end

function SimplePath:Stop()
	if self._status == SimplePath.StatusType.Idle then return end
	if self._moveConnection then self._moveConnection:Disconnect() end
	self._status = SimplePath.StatusType.Idle
	self._events.Stopped:Fire(self._agent)
end

function SimplePath:Run(target)
	if not (target and (typeof(target) == "Vector3" or target:IsA("BasePart"))) then return false end

	if os.clock() - self._t <= self._settings.TIME_VARIANCE and self._humanoid then
		task.wait(os.clock() - self._t)
		self._events.Error:Fire(SimplePath.ErrorType.LimitReached)
		return false
	end
	self._t = os.clock()

	local success = pcall(function()
		self._path:ComputeAsync(self._agent.PrimaryPart.Position, typeof(target) == "Vector3" and target or target.Position)
	end)

	if not success or self._path.Status == Enum.PathStatus.NoPath or #self._path:GetWaypoints() < 2 then
		self._events.Error:Fire(SimplePath.ErrorType.ComputationError)
		return false
	end

	self._status = SimplePath.StatusType.Active
	self._waypoints = self._path:GetWaypoints()
	self._currentWaypoint = 2

	if self._humanoid then
		if self._moveConnection then self._moveConnection:Disconnect() end
		self._moveConnection = self._humanoid.MoveToFinished:Connect(function(reached)
			if reached and self._currentWaypoint + 1 <= #self._waypoints then
				self._currentWaypoint += 1
				self._humanoid:MoveTo(self._waypoints[self._currentWaypoint].Position)
			elseif reached then
				if self._moveConnection then self._moveConnection:Disconnect() end
				self._status = SimplePath.StatusType.Idle
				self._events.Reached:Fire(self._agent, self._waypoints[self._currentWaypoint])
			else
				if self._moveConnection then self._moveConnection:Disconnect() end
				self._status = SimplePath.StatusType.Idle
				self._events.Error:Fire(SimplePath.ErrorType.TargetUnreachable)
			end
		end)
		self._humanoid:MoveTo(self._waypoints[self._currentWaypoint].Position)
	end
	return true
end

local function getSafeWanderPos()
	if not senzaiRoot then return Vector3.new(0,0,0) end
	local rayOrigin = senzaiRoot.Position + Vector3.new(0, 50, 0)
	local rayDirection = Vector3.new(0, -100, 0)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = {senzai}
	params.FilterType = Enum.RaycastFilterType.Exclude

	local result = workspace:Raycast(rayOrigin, rayDirection, params)
	local y = result and result.Position.Y + 5 or senzaiRoot.Position.Y + 5

	return Vector3.new(
		senzaiRoot.Position.X + math.random(-45, 45),
		y,
		senzaiRoot.Position.Z + math.random(-45, 45)
	)
end

local function startWandering()
	if wanderThread then task.cancel(wanderThread) end
	if wanderSimplePath then 
		wanderSimplePath:Stop() 
		wanderSimplePath = nil 
	end

	if currentWalkAnim then currentWalkAnim.Stop() currentWalkAnim = nil end
	if currentRunAnim then currentRunAnim.Stop() currentRunAnim = nil end

	if walkKF then
		currentWalkAnim = PlayKeyframeSequence(senzai, walkKF, 1.4)
	end

	if senzaiHumanoid then senzaiHumanoid.WalkSpeed = 18 end

	HideChaseOverlay()
	StopChaseTheme()

	wanderThread = task.spawn(function()
		wanderSimplePath = SimplePath.new(senzai)

		while not isChasing and not hitboxTriggered and senzaiRoot and senzaiHumanoid do
			local targetPos = getSafeWanderPos()
			wanderSimplePath:Run(targetPos)

			task.wait(math.random(1, 2))
		end

		if wanderSimplePath then 
			wanderSimplePath:Stop() 
			wanderSimplePath = nil 
		end
	end)
end

local function startChasing()
	isChasing = true
	if currentWalkAnim then currentWalkAnim.Stop() currentWalkAnim = nil end
	if currentRunAnim then currentRunAnim.Stop() currentRunAnim = nil end

	if runKF then
		currentRunAnim = PlayKeyframeSequence(senzai, runKF, 1.4)
	end

	if senzaiHumanoid then senzaiHumanoid.WalkSpeed = 32 end

	ShowChaseOverlay()
	StartChaseTheme()

	local chaseTweenInfo = TweenInfo.new(0.6, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
	TS:Create(camera, chaseTweenInfo, {FieldOfView = 80}):Play()

	if chaseThread then task.cancel(chaseThread) end

	local simplePath = SimplePath.new(senzai)

	chaseThread = task.spawn(function()
		while isChasing and not hitboxTriggered and senzaiRoot and senzaiHumanoid do
			local targetHRP = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if targetHRP then
				local blocked = IsPathBlocked(senzaiRoot.Position, targetHRP.Position)

				if blocked then
					simplePath:Run(targetHRP.Position)
				else
					if simplePath.Status == SimplePath.StatusType.Active then
						simplePath:Stop()
					end
					senzaiHumanoid:MoveTo(targetHRP.Position)
				end
			end
			task.wait(0.01)
		end
		if simplePath then simplePath:Stop() end
	end)
end

local function StartSightCheck()
	if sightConn then sightConn:Disconnect() end

	sightConn = RunService.Heartbeat:Connect(function()
		if hitboxTriggered or not senzaiRoot then return end

		local targetHRP = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if not targetHRP then return end

		local dist = (targetHRP.Position - senzaiRoot.Position).Magnitude

		if dist <= SIGHT_RANGE then
			if not isChasing then
				isChasing = true
				if wanderThread then task.cancel(wanderThread) end
				startChasing()
			end
		else
			if isChasing then
				isChasing = false

				local stopChaseTweenInfo = TweenInfo.new(0.6, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
				TS:Create(camera, stopChaseTweenInfo, {FieldOfView = 70}):Play()
				startWandering()
			end
		end
	end)
end

local function SetupHitbox()
	if not hitbox then return end

	local hitboxCheckConn = RunService.Heartbeat:Connect(function()
		if hitboxTriggered or not hitbox or not hitbox.Parent then return end

		local partsInHitbox = workspace:GetPartsInPart(hitbox)

		for _, part in ipairs(partsInHitbox) do
			local hum = part.Parent:FindFirstChildOfClass("Humanoid")
			if hum and hum == humanoid and part.Name == "HumanoidRootPart" then
				hitboxTriggered = true
				isChasing = false

				if hitboxCheckConn then hitboxCheckConn:Disconnect() end
				if wanderThread then task.cancel(wanderThread) end
				if chaseThread then task.cancel(chaseThread) end

				if currentWalkAnim then currentWalkAnim.Stop() end
				if currentRunAnim then currentRunAnim.Stop() end

				HideChaseOverlay()
				StopChaseTheme()

				for _, p in ipairs(character:GetDescendants()) do
					if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
						p.Transparency = 1
					end
				end
				if character:FindFirstChild("Head") then character.Head.Transparency = 1 end

				if senzaiRoot then senzaiRoot.Anchored = true end

				if shineKF then
					currentShineAnim = PlayKeyframeSequence(senzai, shineKF, 1.4)
				end

				local sound = Instance.new("Sound")
				sound.SoundId = getcustomasset("SenzaiJ.mp3")
				sound.Volume = 1
				sound.Parent = workspace

				local pitchShift = Instance.new("PitchShiftSoundEffect")
				pitchShift.Octave = 0.75
				pitchShift.Parent = sound

				sound:Play()

				ShowCatchText()

				local desc = Players:GetHumanoidDescriptionFromUserId(player.CharacterAppearanceId or player.UserId)
				clone = Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
				clone.Name = player.Name .. "_Clone"

				local cloneHum = clone:FindFirstChildOfClass("Humanoid")
				if cloneHum then
					cloneHum.PlatformStand = true
					cloneHum.AutoRotate = false
				end
				if clone:FindFirstChild("Animate") then clone.Animate:Destroy() end

				clone.Parent = workspace

				local cloneHRP = clone:FindFirstChild("HumanoidRootPart")
				local weldPart = senzai:FindFirstChild("WeldPlayer")
				if cloneHRP and weldPart then
					cloneHRP.CFrame = weldPart.CFrame
					local weld = Instance.new("WeldConstraint")
					weld.Part0 = weldPart
					weld.Part1 = cloneHRP
					weld.Parent = cloneHRP
				end

				local cloneHead = clone:FindFirstChild("Head")
				if cloneHead then SetCinematicCamera(cloneHead) end

				if shinePlayerKF then
					cloneAnim = PlayKeyframeSequence(clone, shinePlayerKF, 1.4)
				end

				task.delay(6, function()
					if clone then
						if cloneAnim then cloneAnim.Stop() end
						clone:Destroy()
						clone = nil
						cloneAnim = nil
					end

					RestoreCamera()
          --[[
					local deathGui = Instance.new("ScreenGui")
					deathGui.Name = "SenzaiDeathScreen"
					deathGui.IgnoreGuiInset = true
					deathGui.ResetOnSpawn = false
					deathGui.Parent = player.PlayerGui

					local black = Instance.new("Frame")
					black.Name = "Black"
					black.Size = UDim2.fromScale(1, 1)
					black.BackgroundColor3 = Color3.new(0, 0, 0)
					black.BackgroundTransparency = 0
					black.Parent = deathGui
          ]]
              
					if character and character:FindFirstChildOfClass("Humanoid") then
						character.Humanoid.Health = 0
					end
				end)

				break
			end
		end
	end)
end

local function SpawnSenzai(sightValue)
	SIGHT_RANGE = sightValue or 80

	if senzai then
		senzai:Destroy()
	end

	senzai = senzaiTemplate:Clone()
	senzai.Parent = workspace

	senzaiRoot = senzai:FindFirstChild("HumanoidRootPart")
	if senzaiRoot then
		senzaiRoot.Anchored = true
		senzaiRoot.CanCollide = true
		senzai:PivotTo(rootPart.CFrame * CFrame.new(12, 5, -8))
		task.wait(0.2)
		senzaiRoot.Anchored = false
	end

	for _, part in ipairs(senzai:GetDescendants()) do
		if part:IsA("BasePart") and (part.Name == "HumanoidRootPart" or part.Name:find("Torso") or part.Name:find("Head") or part.Name:find("Leg")) then
			part.CanCollide = true
		end
	end

	senzaiHumanoid = senzai:FindFirstChildOfClass("Humanoid")
	hitbox = senzai:FindFirstChild("Hitbox", true)

	if hitbox then
		hitbox.Size = Vector3.new(10, 10, 10)
	end

	if senzaiHumanoid then
		senzaiHumanoid.WalkSpeed = 18
		senzaiHumanoid.JumpPower = 0
	end

	hitboxTriggered = false
	isChasing = false

	SetupHitbox()
	startWandering()
	StartSightCheck()
end

local function CreateSettingsGui()
	--[[
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "SenzaiSettings"
	screenGui.ResetOnSpawn = false
	screenGui.Parent = player.PlayerGui

	local mainFrame = Instance.new("Frame")
	mainFrame.Size = UDim2.new(0, 300, 0, 200)
	mainFrame.Position = UDim2.new(0.5, -150, 0.5, -100)
	mainFrame.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	mainFrame.BorderColor3 = Color3.fromRGB(255, 0, 0)
	mainFrame.BorderSizePixel = 3
	mainFrame.Parent = screenGui

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 40)
	title.BackgroundTransparency = 1
	title.Text = "Senzai"
	title.TextColor3 = Color3.fromRGB(255, 0, 0)
	title.TextScaled = true
	title.Font = Enum.Font.GothamBold
	title.Parent = mainFrame

	local sightLabel = Instance.new("TextLabel")
	sightLabel.Size = UDim2.new(0.9, 0, 0, 30)
	sightLabel.Position = UDim2.new(0.05, 0, 0, 50)
	sightLabel.BackgroundTransparency = 1
	sightLabel.Text = "Sight Range"
	sightLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	sightLabel.TextScaled = true
	sightLabel.Font = Enum.Font.Gotham
	sightLabel.Parent = mainFrame

	local sightBox = Instance.new("TextBox")
	sightBox.Size = UDim2.new(0.9, 0, 0, 40)
	sightBox.Position = UDim2.new(0.05, 0, 0, 85)
	sightBox.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	sightBox.BorderColor3 = Color3.fromRGB(255, 0, 0)
	sightBox.BorderSizePixel = 2
	sightBox.Text = tostring(SIGHT_RANGE)
	sightBox.TextColor3 = Color3.fromRGB(255, 255, 255)
	sightBox.TextScaled = true
	sightBox.Font = Enum.Font.Gotham
	sightBox.Parent = mainFrame

	local applyBtn = Instance.new("TextButton")
	applyBtn.Size = UDim2.new(0.9, 0, 0, 40)
	applyBtn.Position = UDim2.new(0.05, 0, 0, 135)
	applyBtn.BackgroundColor3 = Color3.fromRGB(40, 0, 0)
	applyBtn.BorderColor3 = Color3.fromRGB(255, 0, 0)
	applyBtn.BorderSizePixel = 2
	applyBtn.Text = "Spawn"
	applyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	applyBtn.TextScaled = true
	applyBtn.Font = Enum.Font.GothamBold
	applyBtn.Parent = mainFrame

	applyBtn.MouseButton1Click:Connect(function()
		local newSight = tonumber(sightBox.Text)
		if newSight and newSight > 0 then
			SpawnSenzai(newSight)
			screenGui:Destroy()
		end
	end)
	]]

	SpawnSenzai(100)
end

player.CharacterAdded:Connect(function(newChar)
	character = newChar
	rootPart = newChar:WaitForChild("HumanoidRootPart")
	humanoid = newChar:WaitForChild("Humanoid")

	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			part.Transparency = 0
		end
	end
	if character:FindFirstChild("Head") then character.Head.Transparency = 0 end

	hitboxTriggered = false
	isChasing = false

	HideChaseOverlay()
	StopChaseTheme()

	if player.PlayerGui:FindFirstChild("SenzaiDeathScreen") then
		player.PlayerGui.SenzaiDeathScreen:Destroy()
	end

	if senzaiRoot then 
        senzaiRoot.Anchored = false
        senzaiRoot.CanCollide = true 
    end

	task.wait(0.5)
	if senzai then
		StartSightCheck()
		if not isChasing and not hitboxTriggered then
			startWandering()
		end
	end
end)

CreateSettingsGui()

player.CharacterRemoving:Connect(function()
	if wanderThread then task.cancel(wanderThread) end
	if chaseThread then task.cancel(chaseThread) end
	if currentWalkAnim then currentWalkAnim.Stop() end
	if currentRunAnim then currentRunAnim.Stop() end
	if currentShineAnim then currentShineAnim.Stop() end
	if clone then clone:Destroy() end
	if camConn then camConn:Disconnect() end
	if wanderSimplePath then 
		wanderSimplePath:Stop() 
		wanderSimplePath = nil 
	end
	HideChaseOverlay()
	StopChaseTheme()
end)
