local core, tab = ...

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local Volt = core.Volt
local Window = core.Window

local Quint = Enum.EasingStyle.Quint
local Sine = Enum.EasingStyle.Sine
local Quad = Enum.EasingStyle.Quad
local EaseOut = Enum.EasingDirection.Out
local EaseInOut = Enum.EasingDirection.InOut

local White = Color3.new(1, 1, 1)
local Black = Color3.new(0, 0, 0)

local BlockActionName = "VoltShowOffBlock"
local HubPageOrder = {"Account", "Profiles", "Friends", "Blacklist", "Legit", "Overlays", "Settings"}
local ParticleCount = 28
local LineWidth = 380

local showOff
local sessionToken = 0
local overlay
local zoomState
local hubOpened = false
local savedNotificationsEnabled
local savedMenuKey
local gameDisplayName
local restoreActions = {}

local constraintOriginals = {}
local constraintList = {}
local constraintLastScan = 0
local constraintLastRatio = 1

local function getOption(name)
	return showOff.Options[name]:Get()
end

local function isActive(token)
	return sessionToken == token and showOff.Enabled
end

local function pause(token, seconds)
	local deadline = os.clock() + seconds / getOption("Speed")
	while os.clock() < deadline do
		if not isActive(token) then
			return false
		end
		task.wait()
	end
	return isActive(token)
end

local function animate(token, seconds, style, direction, onStep)
	local value = Instance.new("NumberValue")
	local finished = false
	local changedConnection = value.Changed:Connect(onStep)
	local tween = TweenService:Create(value, TweenInfo.new(seconds / getOption("Speed"), style, direction), {Value = 1})
	local completedConnection = tween.Completed:Connect(function()
		finished = true
	end)
	tween:Play()
	while not finished and isActive(token) do
		task.wait()
	end
	if not finished then
		tween:Cancel()
	end
	changedConnection:Disconnect()
	completedConnection:Disconnect()
	value:Destroy()
	return isActive(token)
end

local function resolveAsset(path)
	local environment = (getgenv and getgenv()) or _G
	local source = environment.VoltSource
	if source and source.Asset then
		local success, asset = pcall(source.Asset, path)
		return success and asset or nil
	end
	if type(getcustomasset) == "function" and type(isfile) == "function" then
		local success, asset = pcall(function()
			if isfile(path) then
				return getcustomasset(path)
			end
		end)
		if success and asset then
			return asset
		end
	end
	return nil
end

local function getViewport()
	local camera = workspace.CurrentCamera
	return camera and camera.ViewportSize or Vector2.new(1280, 720)
end

local function spacedText(text)
	return (string.gsub(text, "(.)", "%1 ")):sub(1, -2)
end

local function escapeRichText(text)
	text = text:gsub("&", "&amp;")
	text = text:gsub("<", "&lt;")
	text = text:gsub(">", "&gt;")
	return text
end

local function cleanName(raw)
	local name = tostring(raw or "")
	name = name:gsub("%b[]", "")
	name = name:gsub("[\240-\247][\128-\191]*", "")
	name = name:gsub("%s+", " ")
	name = name:gsub("^%s+", "")
	name = name:gsub("%s+$", "")
	return name
end

local function getGameName()
	if gameDisplayName then
		return gameDisplayName
	end
	local name = ""
	if core.Supported and core.GameRoot then
		local leaf = tostring(core.GameRoot):match("([^/\\]+)$") or ""
		leaf = leaf:gsub("%s*%(.-%)%s*$", "")
		name = cleanName(leaf)
	end
	if name == "" then
		name = cleanName(core.GameName or game.Name)
	end
	if name == "" then
		name = "this game"
	end
	gameDisplayName = name
	return name
end

local function getThemeColors()
	local primary = Volt.Accent
	if Volt.Rainbow then
		primary = Color3.fromHSV((os.clock() / math.max(Volt.RainbowSpeed or 3, 0.1)) % 1, 0.7, 1)
	end
	local secondary
	if Volt.Gradient and Volt.GradientColor then
		secondary = Volt.GradientColor
	else
		secondary = primary:Lerp(White, 0.5)
	end
	return primary, secondary
end

local function makeLabel(parent, properties)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = Volt.Theme.FontBold
	label.TextColor3 = White
	label.TextWrapped = false
	for name, value in pairs(properties) do
		label[name] = value
	end
	label.Parent = parent
	return label
end

local function makeStroke(parent, thickness, transparency, color)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Black
	stroke.Thickness = thickness
	stroke.Transparency = transparency
	stroke.Parent = parent
	return stroke
end

local function makeFrame(parent, properties)
	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	for name, value in pairs(properties) do
		frame[name] = value
	end
	frame.Parent = parent
	return frame
end

local function makeGradient(parent, rotation, keypoints)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation
	local sequence = {}
	for _, keypoint in ipairs(keypoints) do
		table.insert(sequence, NumberSequenceKeypoint.new(keypoint[1], keypoint[2]))
	end
	gradient.Transparency = NumberSequence.new(sequence)
	gradient.Parent = parent
	return gradient
end

local function setLayerColor(object, color)
	if object:IsA("ImageLabel") then
		object.ImageColor3 = color
	else
		object.TextColor3 = color
	end
end

local function setLayerTransparency(object, transparency)
	if object:IsA("ImageLabel") then
		object.ImageTransparency = transparency
	else
		object.TextTransparency = transparency
	end
end

local function createOdometer(parent, digitCount, textSize, properties)
	local cellWidth = math.floor(textSize * 0.64)
	local cellHeight = math.floor(textSize * 1.1)
	local group = Instance.new("CanvasGroup")
	group.BackgroundTransparency = 1
	group.BorderSizePixel = 0
	group.AnchorPoint = Vector2.new(0.5, 0.5)
	group.Size = UDim2.fromOffset(digitCount * cellWidth, cellHeight)
	for name, value in pairs(properties) do
		group[name] = value
	end
	group.Parent = parent
	makeGradient(group, 90, {{0, 1}, {0.1, 0}, {0.9, 0}, {1, 1}})

	local odometer = {
		Group = group,
		Columns = {},
		Labels = {},
		CellHeight = cellHeight,
	}

	for placeIndex = 1, digitCount do
		local column = makeFrame(group, {
			ClipsDescendants = true,
			Size = UDim2.fromOffset(cellWidth, cellHeight),
			Position = UDim2.fromOffset((digitCount - placeIndex) * cellWidth, 0),
		})
		local strip = makeFrame(column, {
			Size = UDim2.fromOffset(cellWidth, cellHeight * 11),
		})
		for digit = 0, 10 do
			local label = makeLabel(strip, {
				Position = UDim2.fromOffset(0, digit * cellHeight),
				Size = UDim2.fromOffset(cellWidth, cellHeight),
				Text = tostring(digit % 10),
				TextSize = textSize,
				ZIndex = properties.ZIndex or 1,
			})
			table.insert(odometer.Labels, label)
		end
		odometer.Columns[placeIndex] = {Frame = column, Strip = strip}
	end

	function odometer:Set(value)
		value = math.max(value, 0)
		for placeIndex, column in ipairs(self.Columns) do
			local unit = 10 ^ (placeIndex - 1)
			local shifted = value / unit
			local base = math.floor(shifted)
			local position
			if placeIndex == 1 then
				position = shifted % 10
			else
				local roll = math.clamp((shifted - base - 0.85) / 0.15, 0, 1)
				position = (base % 10) + roll
			end
			column.Strip.Position = UDim2.fromOffset(0, -position * self.CellHeight)
			column.Frame.Visible = placeIndex == 1 or value >= unit
		end
	end

	return odometer
end

local function createMark(parent, logoAsset, properties)
	local frame = makeFrame(parent, properties)
	frame.AnchorPoint = Vector2.new(0.5, 0.5)

	local function createLayer(scale, zIndex)
		local object
		if logoAsset then
			object = Instance.new("ImageLabel")
			object.Image = logoAsset
			object.ScaleType = Enum.ScaleType.Fit
		else
			object = Instance.new("TextLabel")
			object.Text = "VOLT"
			object.TextScaled = true
			object.Font = Volt.Theme.FontBold
		end
		object.BackgroundTransparency = 1
		object.BorderSizePixel = 0
		object.AnchorPoint = Vector2.new(0.5, 0.5)
		object.Position = UDim2.fromScale(0.5, 0.5)
		object.Size = UDim2.fromScale(scale, scale)
		object.ZIndex = zIndex
		object.Parent = frame
		return object
	end

	local glowOuter = createLayer(1.16, 1011)
	local glow = createLayer(1.07, 1012)
	local base = createLayer(1, 1013)
	local shine = createLayer(1, 1014)

	setLayerColor(base, White)
	setLayerColor(shine, White)

	local baseGradient = Instance.new("UIGradient")
	baseGradient.Rotation = 20
	baseGradient.Parent = base

	local shineGradient = makeGradient(shine, 18, {{0, 1}, {0.42, 1}, {0.5, 0}, {0.58, 1}, {1, 1}})
	shineGradient.Offset = Vector2.new(-1.3, 0)

	return {
		Frame = frame,
		GlowOuter = glowOuter,
		Glow = glow,
		Base = base,
		BaseGradient = baseGradient,
		ShineGradient = shineGradient,
	}
end

-- UITextSizeConstraint caps are measured in absolute pixels and ignore the
-- UIScale zoom, so TextScaled labels (module names) stayed at ~13px while the
-- rest of the panel was magnified. Scale the caps together with the camera.
local function setConstraint(constraint, original, ratio)
	local maxSize = math.clamp(original.Max * ratio, 1, 100)
	local minSize = math.clamp(original.Min * ratio, 1, maxSize)
	pcall(function()
		if ratio >= 1 then
			constraint.MaxTextSize = maxSize
			constraint.MinTextSize = minSize
		else
			constraint.MinTextSize = minSize
			constraint.MaxTextSize = maxSize
		end
	end)
end

local function syncTextConstraints(ratio)
	local rescanned = false
	if os.clock() - constraintLastScan > 0.4 then
		constraintLastScan = os.clock()
		for _, descendant in ipairs(Volt._root:GetDescendants()) do
			if descendant:IsA("UITextSizeConstraint") and not constraintOriginals[descendant] then
				constraintOriginals[descendant] = {Max = descendant.MaxTextSize, Min = descendant.MinTextSize}
				table.insert(constraintList, descendant)
				rescanned = true
			end
		end
	end
	if not rescanned and math.abs(ratio - constraintLastRatio) < 0.0005 then
		return
	end
	constraintLastRatio = ratio
	for index = #constraintList, 1, -1 do
		local constraint = constraintList[index]
		local original = constraintOriginals[constraint]
		if not constraint.Parent or not original then
			constraintOriginals[constraint] = nil
			table.remove(constraintList, index)
		else
			setConstraint(constraint, original, ratio)
		end
	end
end

local function resetTextConstraints()
	for _, constraint in ipairs(constraintList) do
		local original = constraintOriginals[constraint]
		if original and constraint.Parent then
			setConstraint(constraint, original, 1)
		end
	end
	table.clear(constraintOriginals)
	table.clear(constraintList)
	constraintLastRatio = 1
	constraintLastScan = 0
end

local function applyCamera()
	if not zoomState then
		return
	end
	local viewport = getViewport()
	Volt._scaleObj.Scale = zoomState.Scale
	Volt._root.Position = UDim2.fromOffset(
		viewport.X / 2 - zoomState.FocusX * zoomState.Scale,
		viewport.Y / 2 - zoomState.FocusY * zoomState.Scale
	)
	syncTextConstraints(zoomState.Scale / math.max(zoomState.Base or 1, 0.01))
end

local function restoreCamera()
	zoomState = nil
	resetTextConstraints()
	Volt._root.Position = UDim2.new()
	Volt:_applyScale()
end

local function zoomTo(token, focusX, focusY, targetScale, seconds, style, direction)
	local startScale, startX, startY = zoomState.Scale, zoomState.FocusX, zoomState.FocusY
	return animate(token, seconds, style or Quint, direction or EaseInOut, function(alpha)
		if not zoomState then
			return
		end
		zoomState.Scale = startScale + (targetScale - startScale) * alpha
		zoomState.FocusX = startX + (focusX - startX) * alpha
		zoomState.FocusY = startY + (focusY - startY) * alpha
	end)
end

local function getPanelFocus(tabObject, targetScale)
	local viewport = getViewport()
	local panel = tabObject.Panel
	local currentScale = math.max(zoomState.Scale, 0.01)
	local localPosition = (panel.AbsolutePosition - Volt._root.AbsolutePosition) / currentScale
	local localSize = panel.AbsoluteSize / currentScale
	local visibleHeight = viewport.Y / targetScale
	local focusX = localPosition.X + localSize.X / 2
	local focusY
	if localSize.Y <= visibleHeight * 0.7 then
		focusY = localPosition.Y + localSize.Y / 2
	else
		focusY = localPosition.Y + visibleHeight * 0.38
	end
	return focusX, focusY
end

local function getHubFocus()
	local viewport = getViewport()
	local scale = math.max(zoomState.Scale, 0.01)
	local hub = Volt._root:FindFirstChild("Hub")
	if hub then
		local center = hub.AbsolutePosition + hub.AbsoluteSize / 2
		local localCenter = (center - Volt._root.AbsolutePosition) / scale
		return localCenter.X, localCenter.Y
	end
	return zoomState.FocusX, zoomState.FocusY
end

local function blockInput(enabled)
	pcall(function()
		ContextActionService:UnbindAction(BlockActionName)
	end)
	if not enabled then
		return
	end
	pcall(function()
		ContextActionService:BindActionAtPriority(
			BlockActionName,
			function()
				return Enum.ContextActionResult.Sink
			end,
			false,
			Enum.ContextActionPriority.High.Value + 10,
			Enum.UserInputType.Keyboard,
			Enum.UserInputType.MouseButton1,
			Enum.UserInputType.MouseButton2,
			Enum.UserInputType.MouseButton3,
			Enum.UserInputType.MouseWheel,
			Enum.UserInputType.Touch,
			Enum.UserInputType.Gamepad1
		)
	end)
end

local function createOverlay(digitCount)
	local logoAsset = resolveAsset(Volt.LogoFile)
	local primary, secondary = getThemeColors()
	local primaryHex = primary:ToHex()

	local container = makeFrame(Volt._root.Parent, {
		Name = "ShowOffLayer",
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1000,
	})

	local blocker = Instance.new("TextButton")
	blocker.Name = "InputBlocker"
	blocker.BackgroundTransparency = 1
	blocker.BorderSizePixel = 0
	blocker.AutoButtonColor = false
	blocker.Active = true
	blocker.Text = ""
	blocker.Size = UDim2.fromScale(1, 1)
	blocker.ZIndex = 1001
	blocker.Parent = container

	local backdrop = makeFrame(container, {
		Name = "Backdrop",
		BackgroundColor3 = Black,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1002,
	})

	local topScrim = makeFrame(container, {
		Name = "TopScrim",
		BackgroundColor3 = Black,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 0.24),
		ZIndex = 1003,
	})
	makeGradient(topScrim, 90, {{0, 0.25}, {1, 1}})

	local bottomScrim = makeFrame(container, {
		Name = "BottomScrim",
		BackgroundColor3 = Black,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0.34),
		ZIndex = 1003,
	})
	makeGradient(bottomScrim, 90, {{0, 1}, {1, 0.12}})

	local barTop = makeFrame(container, {
		BackgroundColor3 = Black,
		BackgroundTransparency = 0,
		Size = UDim2.new(1, 0, 0, 0),
		ZIndex = 1004,
	})
	local barBottom = makeFrame(container, {
		BackgroundColor3 = Black,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 0),
		ZIndex = 1004,
	})

	local title = makeLabel(container, {
		Name = "Title",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.085, 0),
		Size = UDim2.new(0.8, 0, 0, 56),
		Text = "",
		TextSize = 44,
		TextTransparency = 1,
		ZIndex = 1006,
	})
	local titleStroke = makeStroke(title, 2, 1)
	local titleLine = makeFrame(container, {
		Name = "TitleLine",
		BackgroundColor3 = primary,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.085, 62),
		Size = UDim2.fromOffset(0, 3),
		ZIndex = 1006,
	})

	local hudOdometer = createOdometer(container, digitCount, 76, {
		Name = "HudCounter",
		Position = UDim2.new(0.5, 0, 0.86, -34),
		GroupTransparency = 1,
		ZIndex = 1006,
	})
	local hudCaption = makeLabel(container, {
		Name = "HudCaption",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.86, 34),
		Size = UDim2.new(0.6, 0, 0, 30),
		Text = spacedText("MODULES"),
		TextSize = 24,
		TextColor3 = secondary,
		TextTransparency = 1,
		ZIndex = 1006,
	})
	local hudCaptionStroke = makeStroke(hudCaption, 2, 1)

	local introGroup = Instance.new("CanvasGroup")
	introGroup.Name = "IntroGroup"
	introGroup.BackgroundTransparency = 1
	introGroup.BorderSizePixel = 0
	introGroup.Size = UDim2.fromScale(1, 1)
	introGroup.GroupTransparency = 1
	introGroup.ZIndex = 1010
	introGroup.Parent = container

	local introContent = makeFrame(introGroup, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1010,
	})
	local introScale = Instance.new("UIScale")
	introScale.Parent = introContent

	local particles = {}
	for index = 1, ParticleCount do
		local size = math.random(2, 4)
		local dot = makeFrame(introContent, {
			BackgroundColor3 = primary,
			BackgroundTransparency = 0.55 + math.random() * 0.35,
			Size = UDim2.fromOffset(size, size),
			ZIndex = 1010,
		})
		local dotCorner = Instance.new("UICorner")
		dotCorner.CornerRadius = UDim.new(1, 0)
		dotCorner.Parent = dot
		table.insert(particles, {
			Frame = dot,
			X = math.random(),
			Y = math.random(),
			Speed = 0.02 + math.random() * 0.05,
			Phase = math.random() * 6.28,
		})
	end

	local mark = createMark(introContent, logoAsset, {
		Name = "Mark",
		Position = UDim2.new(0.5, 0, 0.5, -150),
		Size = UDim2.fromOffset(600, 141),
		ZIndex = 1011,
	})

	local line = makeFrame(introContent, {
		Name = "Line",
		BackgroundColor3 = primary,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -52),
		Size = UDim2.fromOffset(0, 2),
		ZIndex = 1011,
	})
	makeGradient(line, 0, {{0, 1}, {0.25, 0}, {0.75, 0}, {1, 1}})

	local introDetails = Instance.new("CanvasGroup")
	introDetails.Name = "IntroDetails"
	introDetails.BackgroundTransparency = 1
	introDetails.BorderSizePixel = 0
	introDetails.Size = UDim2.fromScale(1, 1)
	introDetails.GroupTransparency = 1
	introDetails.ZIndex = 1011
	introDetails.Parent = introContent

	local introSubtitle = makeLabel(introDetails, {
		Name = "Subtitle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -12),
		Size = UDim2.new(0.9, 0, 0, 36),
		RichText = true,
		Text = string.format(
			'Volt for <font color="#%s">%s</font>',
			primaryHex,
			escapeRichText(getGameName())
		),
		TextSize = 28,
		Font = Volt.Theme.FontMed,
		TextColor3 = Color3.fromRGB(215, 218, 230),
		ZIndex = 1012,
	})
	local introOdometer = createOdometer(introDetails, digitCount, 92, {
		Name = "IntroCounter",
		Position = UDim2.new(0.5, 0, 0.5, 84),
		ZIndex = 1012,
	})
	local introCaption = makeLabel(introDetails, {
		Name = "Caption",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 158),
		Size = UDim2.new(0.9, 0, 0, 34),
		Text = spacedText("MODULES"),
		TextSize = 26,
		TextColor3 = secondary,
		ZIndex = 1012,
	})

	local outroDetails = Instance.new("CanvasGroup")
	outroDetails.Name = "OutroDetails"
	outroDetails.BackgroundTransparency = 1
	outroDetails.BorderSizePixel = 0
	outroDetails.Size = UDim2.fromScale(1, 1)
	outroDetails.GroupTransparency = 1
	outroDetails.Visible = false
	outroDetails.ZIndex = 1011
	outroDetails.Parent = introContent

	local outroCredit = makeLabel(outroDetails, {
		Name = "Credit",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -12),
		Size = UDim2.new(0.9, 0, 0, 36),
		RichText = true,
		Text = "",
		TextSize = 28,
		Font = Volt.Theme.FontMed,
		TextColor3 = Color3.fromRGB(215, 218, 230),
		ZIndex = 1012,
	})
	local outroPill = makeFrame(outroDetails, {
		Name = "Pill",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 78),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 46),
		ZIndex = 1012,
	})
	local pillCorner = Instance.new("UICorner")
	pillCorner.CornerRadius = UDim.new(0, 23)
	pillCorner.Parent = outroPill
	local pillPadding = Instance.new("UIPadding")
	pillPadding.PaddingLeft = UDim.new(0, 28)
	pillPadding.PaddingRight = UDim.new(0, 28)
	pillPadding.Parent = outroPill
	local pillStroke = makeStroke(outroPill, 2, 0.15, primary)
	local pillLabel = makeLabel(outroPill, {
		Name = "PillLabel",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 1, 0),
		Text = "",
		TextSize = 24,
		ZIndex = 1013,
	})

	local connections = {}

	table.insert(connections, RunService.RenderStepped:Connect(function(deltaTime)
		applyCamera()
		local currentPrimary, currentSecondary = getThemeColors()
		local pulse = math.sin(os.clock() * 2.2)
		mark.BaseGradient.Color = ColorSequence.new(currentPrimary, currentSecondary)
		setLayerColor(mark.Glow, currentPrimary)
		setLayerColor(mark.GlowOuter, currentPrimary)
		setLayerTransparency(mark.Glow, 0.8 + pulse * 0.05)
		setLayerTransparency(mark.GlowOuter, 0.9 + pulse * 0.04)
		line.BackgroundColor3 = currentPrimary
		titleLine.BackgroundColor3 = currentPrimary
		pillStroke.Color = currentPrimary
		introCaption.TextColor3 = currentSecondary
		hudCaption.TextColor3 = currentSecondary
		if introGroup.GroupTransparency < 1 then
			for _, particle in ipairs(particles) do
				particle.Y = particle.Y - particle.Speed * deltaTime
				if particle.Y < -0.02 then
					particle.Y = 1.02
					particle.X = math.random()
				end
				particle.Frame.BackgroundColor3 = currentPrimary
				particle.Frame.Position = UDim2.fromScale(
					particle.X + math.sin(os.clock() * 0.7 + particle.Phase) * 0.01,
					particle.Y
				)
			end
		end
	end))

	table.insert(connections, UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Backspace and showOff.Enabled then
			showOff:SetEnabled(false)
		end
	end))

	overlay = {
		Container = container,
		Backdrop = backdrop,
		TopScrim = topScrim,
		BottomScrim = bottomScrim,
		BarTop = barTop,
		BarBottom = barBottom,
		Title = title,
		TitleStroke = titleStroke,
		TitleLine = titleLine,
		HudOdometer = hudOdometer,
		HudCaption = hudCaption,
		HudCaptionStroke = hudCaptionStroke,
		IntroGroup = introGroup,
		IntroScale = introScale,
		Mark = mark,
		Line = line,
		IntroDetails = introDetails,
		IntroOdometer = introOdometer,
		OutroDetails = outroDetails,
		OutroCredit = outroCredit,
		OutroPillLabel = pillLabel,
		Connections = connections,
	}
end

local function setBars(visible)
	local info = TweenInfo.new(0.7, Quint, EaseOut)
	local size = UDim2.new(1, 0, visible and 0.07 or 0, 0)
	TweenService:Create(overlay.BarTop, info, {Size = size}):Play()
	TweenService:Create(overlay.BarBottom, info, {Size = size}):Play()
end

local function setHud(visible)
	local info = TweenInfo.new(0.6, Quint, EaseOut)
	local transparency = visible and 0 or 1
	TweenService:Create(overlay.TopScrim, info, {BackgroundTransparency = transparency}):Play()
	TweenService:Create(overlay.BottomScrim, info, {BackgroundTransparency = transparency}):Play()
	TweenService:Create(overlay.HudOdometer.Group, info, {GroupTransparency = transparency}):Play()
	TweenService:Create(overlay.HudCaption, info, {TextTransparency = transparency}):Play()
	TweenService:Create(overlay.HudCaptionStroke, info, {Transparency = visible and 0.6 or 1}):Play()
end

local function setTitle(text)
	local label = overlay.Title
	label.Text = text
	label.TextTransparency = 1
	overlay.TitleStroke.Transparency = 1
	label.Position = UDim2.new(0.5, 0, 0.085, 16)
	overlay.TitleLine.Size = UDim2.fromOffset(0, 3)
	local info = TweenInfo.new(0.5, Quint, EaseOut)
	TweenService:Create(label, info, {TextTransparency = 0, Position = UDim2.new(0.5, 0, 0.085, 0)}):Play()
	TweenService:Create(overlay.TitleStroke, info, {Transparency = 0.55}):Play()
	TweenService:Create(overlay.TitleLine, info, {Size = UDim2.fromOffset(150, 3)}):Play()
end

local function hideTitle()
	local info = TweenInfo.new(0.35, Quint, EaseOut)
	TweenService:Create(overlay.Title, info, {TextTransparency = 1}):Play()
	TweenService:Create(overlay.TitleStroke, info, {Transparency = 1}):Play()
	TweenService:Create(overlay.TitleLine, info, {Size = UDim2.fromOffset(0, 3)}):Play()
end

local function fadeIntro(token, visible, seconds)
	local startTransparency = visible and 1 or overlay.IntroGroup.GroupTransparency
	local targetTransparency = visible and 0 or 1
	local startScale = visible and 0.9 or overlay.IntroScale.Scale
	local targetScale = visible and 1 or 1.05
	return animate(token, seconds, Quint, EaseOut, function(alpha)
		if not overlay then
			return
		end
		overlay.IntroGroup.GroupTransparency = startTransparency + (targetTransparency - startTransparency) * alpha
		overlay.IntroScale.Scale = startScale + (targetScale - startScale) * alpha
	end)
end

local function fadeDetails(token, group, visible, seconds)
	return animate(token, seconds, Quint, EaseOut, function(alpha)
		if not overlay then
			return
		end
		group.GroupTransparency = visible and (1 - alpha) or alpha
		group.Position = UDim2.fromOffset(0, visible and 18 * (1 - alpha) or -10 * alpha)
	end)
end

local function fadeBackdrop(token, targetTransparency, seconds)
	local startTransparency = overlay.Backdrop.BackgroundTransparency
	return animate(token, seconds, Sine, EaseInOut, function(alpha)
		if not overlay then
			return
		end
		overlay.Backdrop.BackgroundTransparency = startTransparency + (targetTransparency - startTransparency) * alpha
	end)
end

local function growLine(token, seconds)
	return animate(token, seconds, Quint, EaseOut, function(alpha)
		if overlay then
			overlay.Line.Size = UDim2.fromOffset(LineWidth * alpha, 2)
		end
	end)
end

local function playShine(token)
	return animate(token, 1.2, Quint, EaseInOut, function(alpha)
		if overlay then
			overlay.Mark.ShineGradient.Offset = Vector2.new(-1.3 + 2.6 * alpha, 0)
		end
	end)
end

local function rollOdometer(token, odometer, fromValue, toValue, seconds)
	return animate(token, seconds, Quint, EaseOut, function(alpha)
		odometer:Set(fromValue + (toValue - fromValue) * alpha)
	end)
end

local function punchIntro(token)
	return animate(token, 0.45, Sine, EaseInOut, function(alpha)
		if overlay then
			overlay.IntroScale.Scale = 1 + 0.045 * math.sin(alpha * math.pi)
		end
	end)
end

local function countModules(tabObject)
	local total = 0
	for _, module in ipairs(tabObject.Modules) do
		if not module.AlwaysOn then
			total = total + 1
		end
	end
	return total
end

local function collectTabs()
	local collected = {}
	for _, tabObject in ipairs(Window.Panels) do
		if not tabObject.IsFavorites and tabObject.Panel and countModules(tabObject) > 0 then
			table.insert(collected, tabObject)
		end
	end
	return collected
end

local function findScroller(tabObject)
	for _, descendant in ipairs(tabObject.Panel:GetDescendants()) do
		if descendant:IsA("ScrollingFrame") and descendant.AbsoluteCanvasSize.Y > descendant.AbsoluteWindowSize.Y + 4 then
			return descendant
		end
	end
	return nil
end

local function sweepSlider(token, option)
	local original = option:Get()
	if type(original) ~= "number" or original ~= original or math.abs(original) == math.huge then
		return true
	end
	option:Set(1000000000, true)
	local maximum = option:Get()
	option:Set(-1000000000, true)
	local minimum = option:Get()
	option:Set(original, true)
	if maximum >= 100000000 or minimum <= -100000000 or maximum <= minimum then
		return true
	end
	table.insert(restoreActions, function()
		option:Set(original, true)
	end)
	local completed = animate(token, 1.1, Sine, EaseInOut, function(alpha)
		local wave = math.sin(alpha * math.pi * 2)
		local target
		if wave >= 0 then
			target = original + (maximum - original) * wave
		else
			target = original + (original - minimum) * wave
		end
		option:Set(target, true)
	end)
	option:Set(original, true)
	return completed
end

local function flipToggle(token, option)
	local original = option:Get()
	table.insert(restoreActions, function()
		option:Set(original, true)
	end)
	option:Set(not original, true)
	if not pause(token, 0.4) then
		return false
	end
	option:Set(original, true)
	return pause(token, 0.3)
end

local function demonstrateModule(token, module)
	table.insert(restoreActions, function()
		module:SetExpanded(false)
	end)
	module:SetExpanded(true)
	if not pause(token, 0.55) then
		return false
	end
	local demonstrated = 0
	for _, option in ipairs(module.OptionList) do
		if demonstrated >= 2 then
			break
		end
		if option.Type == "Slider" then
			if not sweepSlider(token, option) then
				return false
			end
			demonstrated = demonstrated + 1
		elseif option.Type == "Toggle" then
			if not flipToggle(token, option) then
				return false
			end
			demonstrated = demonstrated + 1
		end
	end
	module:SetExpanded(false)
	return pause(token, 0.45)
end

local function enableModules(token, tabObject)
	local limit = getOption("Modules To Enable")
	local enabledCount = 0
	for _, module in ipairs(tabObject.Modules) do
		if enabledCount >= limit then
			break
		end
		if not module.AlwaysOn and not module.Enabled and module ~= showOff then
			enabledCount = enabledCount + 1
			table.insert(restoreActions, function()
				module:SetEnabled(false)
			end)
			module:SetEnabled(true)
			if not pause(token, 0.25) then
				return false
			end
		end
	end
	return true
end

local function holdOnPanel(token, tabObject)
	local seconds = getOption("Hold Time")
	local scroller = findScroller(tabObject)
	if not scroller then
		return pause(token, seconds)
	end
	table.insert(restoreActions, function()
		scroller.CanvasPosition = Vector2.zero
	end)
	scroller.CanvasPosition = Vector2.zero
	local distance = math.max(scroller.AbsoluteCanvasSize.Y - scroller.AbsoluteWindowSize.Y, 0) / math.max(zoomState.Scale, 0.01)
	return animate(token, seconds, Sine, EaseInOut, function(alpha)
		scroller.CanvasPosition = Vector2.new(0, distance * alpha)
	end)
end

local function playIntro(token, totalModules)
	overlay.IntroDetails.Visible = true
	overlay.IntroOdometer:Set(0)
	if not fadeIntro(token, true, 0.9) then
		return false
	end
	task.spawn(growLine, token, 1.0)
	task.spawn(function()
		if pause(token, 0.4) then
			playShine(token)
		end
	end)
	if not pause(token, 0.5) then
		return false
	end
	task.spawn(fadeDetails, token, overlay.IntroDetails, true, 0.8)
	if not rollOdometer(token, overlay.IntroOdometer, 0, totalModules, 2.6) then
		return false
	end
	task.spawn(punchIntro, token)
	task.spawn(playShine, token)
	if not pause(token, 1.5) then
		return false
	end
	return fadeIntro(token, false, 0.6)
end

local function playOutro(token)
	local credit = tostring(getOption("Credit"))
	local website = tostring(getOption("Website"))
	local primary = getThemeColors()
	local lead, highlight = credit:match("^(.-%s)(%S+)$")
	if lead then
		overlay.OutroCredit.Text = string.format(
			'%s<font color="#%s"><b>%s</b></font>',
			escapeRichText(lead),
			primary:ToHex(),
			escapeRichText(highlight)
		)
	else
		overlay.OutroCredit.Text = escapeRichText(credit)
	end
	overlay.OutroPillLabel.Text = website
	overlay.IntroDetails.Visible = false
	overlay.OutroDetails.Visible = true
	overlay.OutroDetails.GroupTransparency = 1
	overlay.Line.Size = UDim2.fromOffset(0, 2)
	overlay.Mark.ShineGradient.Offset = Vector2.new(-1.3, 0)

	if not fadeIntro(token, true, 0.9) then
		return false
	end
	task.spawn(growLine, token, 1.0)
	task.spawn(function()
		if pause(token, 0.3) then
			playShine(token)
		end
	end)
	if not pause(token, 0.5) then
		return false
	end
	task.spawn(fadeDetails, token, overlay.OutroDetails, true, 0.8)
	if not pause(token, 1.7) then
		return false
	end
	task.spawn(playShine, token)
	if not pause(token, 1.6) then
		return false
	end
	return fadeIntro(token, false, 0.7)
end

local function cleanup()
	for index = #restoreActions, 1, -1 do
		pcall(restoreActions[index])
	end
	table.clear(restoreActions)
	if hubOpened then
		hubOpened = false
		pcall(function()
			Window:CloseHub()
		end)
	end
	blockInput(false)
	if overlay then
		for _, connection in ipairs(overlay.Connections) do
			connection:Disconnect()
		end
		overlay.Container:Destroy()
		overlay = nil
		if Volt.Visible then
			pcall(function()
				Volt:Toggle(false)
			end)
		end
	end
	if zoomState then
		pcall(restoreCamera)
	end
	if savedNotificationsEnabled ~= nil then
		Volt.NotificationsEnabled = savedNotificationsEnabled
		savedNotificationsEnabled = nil
	end
	if savedMenuKey ~= nil then
		Volt.MenuKey = savedMenuKey
		savedMenuKey = nil
	end
end

local function runShow(token)
	local tabs = collectTabs()
	if #tabs == 0 then
		core:Notify("ShowOff", "No modules to show", "Warning")
		return
	end

	local totalModules = 0
	for _, tabObject in ipairs(tabs) do
		totalModules = totalModules + countModules(tabObject)
	end

	savedNotificationsEnabled = Volt.NotificationsEnabled
	if getOption("Mute Notifications") then
		Volt.NotificationsEnabled = false
	end
	savedMenuKey = Volt.MenuKey
	Volt.MenuKey = Enum.KeyCode.Unknown

	local viewport = getViewport()
	local baseScale = Volt:_effectiveScale()
	local centerX = viewport.X / (2 * baseScale)
	local centerY = viewport.Y / (2 * baseScale)
	zoomState = {Scale = baseScale, Base = baseScale, FocusX = centerX, FocusY = centerY}

	createOverlay(#tostring(totalModules))
	blockInput(true)

	if not fadeBackdrop(token, 0, 0.35) then
		return
	end

	if getOption("Intro") then
		if not playIntro(token, totalModules) then
			return
		end
	end

	if Volt.Visible then
		Volt:Toggle(false)
		if not pause(token, 0.5) then
			return
		end
	end
	Volt:Toggle(true)
	if not fadeBackdrop(token, 1, 0.9) then
		return
	end
	if not pause(token, 0.3) then
		return
	end

	if getOption("Cinematic Bars") then
		setBars(true)
	end
	overlay.HudOdometer:Set(0)
	setHud(true)
	if not pause(token, 0.9) then
		return
	end

	local zoomScale = getOption("Zoom Strength")
	local runningCount = 0

	for _, tabObject in ipairs(tabs) do
		local focusX, focusY = getPanelFocus(tabObject, zoomScale)
		local previousCount = runningCount
		runningCount = runningCount + countModules(tabObject)
		setTitle(spacedText(string.upper(tabObject.Name)))
		task.spawn(rollOdometer, token, overlay.HudOdometer, previousCount, runningCount, 1.3)
		if not zoomTo(token, focusX, focusY, zoomScale, 1.2, Quint, EaseInOut) then
			return
		end

		if getOption("Enable Modules") then
			if not enableModules(token, tabObject) then
				return
			end
		end

		if getOption("Expand Modules") and tabObject.Style ~= "Grid" then
			local opened = 0
			for _, module in ipairs(tabObject.Modules) do
				if opened >= getOption("Modules To Open") then
					break
				end
				if not module.AlwaysOn and module ~= showOff and #module.OptionList > 0 then
					opened = opened + 1
					if not demonstrateModule(token, module) then
						return
					end
				end
			end
		end

		if not holdOnPanel(token, tabObject) then
			return
		end
	end

	hideTitle()
	if not zoomTo(token, centerX, centerY, baseScale, 1.1, Quint, EaseInOut) then
		return
	end

	if getOption("Show Hub Pages") then
		local selected = getOption("Hub Pages")
		local pages = {}
		for _, pageName in ipairs(HubPageOrder) do
			if table.find(selected, pageName) then
				table.insert(pages, pageName)
			end
		end
		if #pages > 0 then
			Window:OpenHub(pages[1])
			hubOpened = true
			setTitle(spacedText(string.upper(pages[1])))
			if not pause(token, 0.9) then
				return
			end
			local hubScale = math.max(baseScale, math.min(baseScale * 1.3, viewport.X * 0.82 / 760))
			local hubX, hubY = getHubFocus()
			if not zoomTo(token, hubX, hubY, hubScale, 1.2, Quint, EaseInOut) then
				return
			end
			if not pause(token, 1.4) then
				return
			end
			for index = 2, #pages do
				setTitle(spacedText(string.upper(pages[index])))
				Window:OpenHub(pages[index])
				if not pause(token, 1.7) then
					return
				end
			end
			hideTitle()
			Window:CloseHub()
			hubOpened = false
			if not zoomTo(token, centerX, centerY, baseScale, 1.1, Quint, EaseInOut) then
				return
			end
		end
	end

	if not pause(token, 0.6) then
		return
	end

	setBars(false)
	setHud(false)

	if getOption("Outro") then
		if not fadeBackdrop(token, 0, 0.8) then
			return
		end
		Volt:Toggle(false)
		if not playOutro(token) then
			return
		end
		fadeBackdrop(token, 1, 0.6)
	else
		Volt:Toggle(false)
		pause(token, 0.5)
	end
end

local function finish(token)
	local ownsSession = sessionToken == token
	cleanup()
	if ownsSession then
		sessionToken = sessionToken + 1
		showOff:SetEnabled(false, true)
	end
end

showOff = tab:CreateModule({
	Name = "ShowOff3",
	Description = "Cinematic VOLT showcase. Press Backspace to stop it",
	Default = false,
	HideFromArraylist = true,
	NoAlert = true,
	Save = false,
	Callback = function(enabled)
		sessionToken = sessionToken + 1
		if not enabled then
			cleanup()
			return
		end
		local token = sessionToken
		task.spawn(function()
			local success, errorMessage = pcall(runShow, token)
			if not success then
				warn("ShowOff: " .. tostring(errorMessage))
			end
			finish(token)
		end)
	end,
})

showOff:AddHeader({Name = "Show"})

showOff:AddToggle({
	Name = "Intro",
	Description = "VOLT logo, game name and animated module counter",
	Default = true,
})

showOff:AddToggle({
	Name = "Outro",
	Description = "Big VOLT end card with credit and website",
	Default = true,
})

showOff:AddToggle({
	Name = "Cinematic Bars",
	Description = "Black bars at the top and bottom of the screen",
	Default = true,
})

showOff:AddToggle({
	Name = "Mute Notifications",
	Description = "Hides notifications while the show runs",
	Default = true,
})

showOff:AddToggle({
	Name = "Show Hub Pages",
	Description = "Tours the pages of the side menu after the tabs",
	Default = true,
})

showOff:AddMultiDropdown({
	Name = "Hub Pages",
	Description = "Account shows your user ids, so it is off by default",
	Options = {"Account", "Profiles", "Friends", "Blacklist", "Legit", "Overlays", "Settings"},
	Default = {"Profiles", "Legit", "Overlays", "Settings"},
})

showOff:AddHeader({Name = "Modules"})

showOff:AddToggle({
	Name = "Expand Modules",
	Description = "Opens module cards and animates their sliders and toggles without changing them",
	Default = true,
})

showOff:AddSlider({
	Name = "Modules To Open",
	Description = "How many module cards are opened per tab",
	Min = 0,
	Max = 4,
	Default = 1,
	Step = 1,
})

showOff:AddToggle({
	Name = "Enable Modules",
	Description = "Really turns modules on during the tour so the arraylist fills up, then turns them off again",
	Default = false,
})

showOff:AddSlider({
	Name = "Modules To Enable",
	Description = "How many modules are turned on per tab",
	Min = 1,
	Max = 6,
	Default = 2,
	Step = 1,
})

showOff:AddHeader({Name = "Camera"})

showOff:AddSlider({
	Name = "Speed",
	Description = "Playback speed of the whole show",
	Min = 0.5,
	Max = 3,
	Default = 1,
	Step = 0.1,
	Suffix = "x",
})

showOff:AddSlider({
	Name = "Zoom Strength",
	Description = "How far the camera zooms into each tab",
	Min = 1.4,
	Max = 3,
	Default = 2,
	Step = 0.1,
	Suffix = "x",
})

showOff:AddSlider({
	Name = "Hold Time",
	Description = "How long the camera stays on each tab",
	Min = 0.5,
	Max = 4,
	Default = 1.2,
	Step = 0.1,
	Suffix = "s",
})

showOff:AddHeader({Name = "End Card"})

showOff:AddTextBox({
	Name = "Credit",
	Description = "The last word is highlighted in the theme color",
	Default = "Powered by vNico",
	Placeholder = "Credit...",
})

showOff:AddTextBox({
	Name = "Website",
	Description = "Shown in the pill on the end card",
	Default = "getvolt.cc",
	Placeholder = "Website...",
})

Volt:OnUnload(function()
	sessionToken = sessionToken + 1
	cleanup()
end)
