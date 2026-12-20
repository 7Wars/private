local core, tab = ...

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Volt = core.Volt
local Window = core.Window

local Quint = Enum.EasingStyle.Quint
local Sine = Enum.EasingStyle.Sine
local Quad = Enum.EasingStyle.Quad
local EaseOut = Enum.EasingDirection.Out
local EaseInOut = Enum.EasingDirection.InOut

local White = Color3.new(1, 1, 1)
local Black = Color3.new(0, 0, 0)

local showOff
local sessionToken = 0
local overlay
local zoomState
local hubOpened = false
local savedNotificationsEnabled
local restoreActions = {}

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

local function applyCamera()
	if not zoomState then
		return
	end
	Volt._scaleObj.Scale = zoomState.Scale
	Volt._root.Size = UDim2.fromScale(1 / zoomState.Scale, 1 / zoomState.Scale)
	Volt._root.Position = UDim2.fromOffset(zoomState.X, zoomState.Y)
end

local function restoreCamera()
	zoomState = nil
	Volt._root.Position = UDim2.new()
	Volt:_applyScale()
end

local function zoomTo(token, focusX, focusY, targetScale, seconds, style, direction)
	local viewport = getViewport()
	local startScale, startX, startY = zoomState.Scale, zoomState.X, zoomState.Y
	local targetX = viewport.X / 2 - focusX * targetScale
	local targetY = viewport.Y / 2 - focusY * targetScale
	return animate(token, seconds, style or Quint, direction or EaseInOut, function(alpha)
		if not zoomState then
			return
		end
		zoomState.Scale = startScale + (targetScale - startScale) * alpha
		zoomState.X = startX + (targetX - startX) * alpha
		zoomState.Y = startY + (targetY - startY) * alpha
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

local function createBar(anchorY)
	local bar = Instance.new("Frame")
	bar.BackgroundColor3 = Black
	bar.BorderSizePixel = 0
	bar.AnchorPoint = Vector2.new(0, anchorY)
	bar.Position = UDim2.fromScale(0, anchorY)
	bar.Size = UDim2.new(1, 0, 0, 0)
	bar.ZIndex = 1002
	return bar
end

local function createOverlay()
	local accent = Volt.Accent
	local logoAsset = resolveAsset(Volt.LogoFile)

	local container = Instance.new("Frame")
	container.Name = "ShowOffLayer"
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Size = UDim2.fromScale(1, 1)
	container.ZIndex = 1000
	container.Parent = Volt._root.Parent

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.BackgroundColor3 = Black
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.ZIndex = 1001
	backdrop.Parent = container

	local barTop = createBar(0)
	barTop.Parent = container
	local barBottom = createBar(1)
	barBottom.Parent = container

	local title = makeLabel(container, {
		Name = "Title",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.1, 0),
		Size = UDim2.new(0.8, 0, 0, 56),
		Text = "",
		TextSize = 48,
		TextTransparency = 1,
		ZIndex = 1003,
	})
	local titleStroke = makeStroke(title, 2, 1)

	local counterNumber = makeLabel(container, {
		Name = "CounterNumber",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.9, -26),
		Size = UDim2.new(0.6, 0, 0, 72),
		Text = "0",
		TextSize = 64,
		TextTransparency = 1,
		ZIndex = 1003,
	})
	local counterStroke = makeStroke(counterNumber, 2, 1)
	local counterCaption = makeLabel(container, {
		Name = "CounterCaption",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.9, 0),
		Size = UDim2.new(0.6, 0, 0, 22),
		Text = spacedText("MODULES"),
		TextSize = 16,
		TextColor3 = accent:Lerp(White, 0.4),
		TextTransparency = 1,
		ZIndex = 1003,
	})

	local introGroup = Instance.new("CanvasGroup")
	introGroup.Name = "IntroGroup"
	introGroup.BackgroundTransparency = 1
	introGroup.BorderSizePixel = 0
	introGroup.Size = UDim2.fromScale(1, 1)
	introGroup.GroupTransparency = 1
	introGroup.ZIndex = 1004
	introGroup.Parent = container

	local introContent = Instance.new("Frame")
	introContent.AnchorPoint = Vector2.new(0.5, 0.5)
	introContent.Position = UDim2.fromScale(0.5, 0.5)
	introContent.Size = UDim2.fromScale(1, 1)
	introContent.BackgroundTransparency = 1
	introContent.BorderSizePixel = 0
	introContent.ZIndex = 1005
	introContent.Parent = introGroup

	local introScale = Instance.new("UIScale")
	introScale.Parent = introContent

	local glow = Instance.new("ImageLabel")
	glow.Name = "Glow"
	glow.BackgroundTransparency = 1
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.3)
	glow.Size = UDim2.fromOffset(190, 190)
	glow.Image = logoAsset or ""
	glow.ImageColor3 = accent
	glow.ImageTransparency = 0.62
	glow.ScaleType = Enum.ScaleType.Fit
	glow.ZIndex = 1005
	glow.Parent = introContent

	local logo = Instance.new("ImageLabel")
	logo.Name = "Logo"
	logo.BackgroundTransparency = 1
	logo.AnchorPoint = Vector2.new(0.5, 0.5)
	logo.Position = UDim2.fromScale(0.5, 0.3)
	logo.Size = UDim2.fromOffset(140, 140)
	logo.Image = logoAsset or ""
	logo.ImageColor3 = accent
	logo.ScaleType = Enum.ScaleType.Fit
	logo.ZIndex = 1006
	logo.Parent = introContent

	local headline = makeLabel(introContent, {
		Name = "Headline",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.49),
		Size = UDim2.new(0.9, 0, 0, 100),
		Text = "0",
		TextSize = 96,
		TextColor3 = accent,
		ZIndex = 1006,
	})
	local caption = makeLabel(introContent, {
		Name = "Caption",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.61),
		Size = UDim2.new(0.9, 0, 0, 56),
		Text = "",
		TextSize = 44,
		ZIndex = 1006,
	})

	local pill = Instance.new("Frame")
	pill.Name = "Pill"
	pill.AnchorPoint = Vector2.new(0.5, 0.5)
	pill.Position = UDim2.fromScale(0.5, 0.72)
	pill.AutomaticSize = Enum.AutomaticSize.X
	pill.Size = UDim2.fromOffset(0, 34)
	pill.BackgroundTransparency = 1
	pill.BorderSizePixel = 0
	pill.ZIndex = 1006
	pill.Parent = introContent
	local pillCorner = Instance.new("UICorner")
	pillCorner.CornerRadius = UDim.new(0, 17)
	pillCorner.Parent = pill
	local pillPadding = Instance.new("UIPadding")
	pillPadding.PaddingLeft = UDim.new(0, 18)
	pillPadding.PaddingRight = UDim.new(0, 18)
	pillPadding.Parent = pill
	makeStroke(pill, 1.5, 0.25, accent)
	local pillLabel = makeLabel(pill, {
		Name = "PillLabel",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 1, 0),
		Text = "",
		TextSize = 16,
		Font = Volt.Theme.FontMed,
		ZIndex = 1007,
	})

	local connections = {}
	table.insert(connections, RunService.RenderStepped:Connect(function()
		applyCamera()
		local pulse = math.sin(os.clock() * 2.4)
		glow.ImageTransparency = 0.62 + pulse * 0.1
		glow.Size = UDim2.fromOffset(190 + pulse * 10, 190 + pulse * 10)
	end))

	overlay = {
		Container = container,
		Backdrop = backdrop,
		BarTop = barTop,
		BarBottom = barBottom,
		Title = title,
		TitleStroke = titleStroke,
		CounterNumber = counterNumber,
		CounterStroke = counterStroke,
		CounterCaption = counterCaption,
		IntroGroup = introGroup,
		IntroScale = introScale,
		IntroLogo = logo,
		IntroHeadline = headline,
		IntroCaption = caption,
		IntroPill = pill,
		IntroPillLabel = pillLabel,
		Connections = connections,
	}
end

local function setBars(visible)
	local info = TweenInfo.new(0.6, Quint, EaseOut)
	local size = UDim2.new(1, 0, visible and 0.075 or 0, 0)
	TweenService:Create(overlay.BarTop, info, {Size = size}):Play()
	TweenService:Create(overlay.BarBottom, info, {Size = size}):Play()
end

local function setTitle(text)
	local label = overlay.Title
	label.Text = text
	label.TextTransparency = 1
	overlay.TitleStroke.Transparency = 1
	label.Position = UDim2.new(0.5, 0, 0.1, 18)
	local info = TweenInfo.new(0.45, Quint, EaseOut)
	TweenService:Create(label, info, {TextTransparency = 0, Position = UDim2.new(0.5, 0, 0.1, 0)}):Play()
	TweenService:Create(overlay.TitleStroke, info, {Transparency = 0.55}):Play()
end

local function hideTitle()
	local info = TweenInfo.new(0.3, Quint, EaseOut)
	TweenService:Create(overlay.Title, info, {TextTransparency = 1}):Play()
	TweenService:Create(overlay.TitleStroke, info, {Transparency = 1}):Play()
end

local function setCounterVisible(visible)
	local info = TweenInfo.new(0.5, Quint, EaseOut)
	TweenService:Create(overlay.CounterNumber, info, {TextTransparency = visible and 0 or 1}):Play()
	TweenService:Create(overlay.CounterCaption, info, {TextTransparency = visible and 0 or 1}):Play()
	TweenService:Create(overlay.CounterStroke, info, {Transparency = visible and 0.55 or 1}):Play()
end

local function setIntroContent(headline, headlineColor, caption, pillText)
	overlay.IntroHeadline.Text = headline
	overlay.IntroHeadline.TextColor3 = headlineColor
	overlay.IntroCaption.Text = caption
	overlay.IntroPillLabel.Text = pillText
	overlay.IntroPill.Visible = pillText ~= ""
end

local function fadeIntro(token, visible, seconds)
	local startTransparency = visible and 1 or overlay.IntroGroup.GroupTransparency
	local targetTransparency = visible and 0 or 1
	local startScale = visible and 0.86 or overlay.IntroScale.Scale
	local targetScale = visible and 1 or 1.06
	return animate(token, seconds, Quint, EaseOut, function(alpha)
		if not overlay then
			return
		end
		overlay.IntroGroup.GroupTransparency = startTransparency + (targetTransparency - startTransparency) * alpha
		overlay.IntroScale.Scale = startScale + (targetScale - startScale) * alpha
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

local function countLabel(token, label, fromValue, toValue, seconds)
	return animate(token, seconds, Quad, EaseOut, function(alpha)
		label.Text = tostring(math.floor(fromValue + (toValue - fromValue) * alpha + 0.5))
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
	if overlay then
		for _, connection in ipairs(overlay.Connections) do
			connection:Disconnect()
		end
		overlay.Container:Destroy()
		overlay = nil
	end
	if zoomState then
		pcall(restoreCamera)
	end
	if savedNotificationsEnabled ~= nil then
		Volt.NotificationsEnabled = savedNotificationsEnabled
		savedNotificationsEnabled = nil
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

	zoomState = {Scale = Volt:_effectiveScale(), X = 0, Y = 0}
	createOverlay()

	if not fadeBackdrop(token, 0, 0.3) then
		return
	end

	if getOption("Intro") then
		setIntroContent("0", Volt.Accent, "modules.", getOption("Tagline"))
		if not fadeIntro(token, true, 0.8) then
			return
		end
		pcall(function()
			Volt:Shine(overlay.IntroLogo, {Duration = 1.1})
		end)
		if not countLabel(token, overlay.IntroHeadline, 0, totalModules, 1.6) then
			return
		end
		if not pause(token, 1.1) then
			return
		end
		if not fadeIntro(token, false, 0.5) then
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
	overlay.CounterNumber.Text = "0"
	setCounterVisible(true)
	if not pause(token, 0.9) then
		return
	end

	local zoomScale = getOption("Zoom Strength")
	local runningCount = 0

	for _, tabObject in ipairs(tabs) do
		local focusX, focusY = getPanelFocus(tabObject, zoomScale)
		local previousCount = runningCount
		runningCount = runningCount + countModules(tabObject)
		setTitle(string.upper(tabObject.Name))
		task.spawn(countLabel, token, overlay.CounterNumber, previousCount, runningCount, 1.1)
		if not zoomTo(token, focusX, focusY, zoomScale, 1.1, Quint, EaseInOut) then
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
	local baseScale = Volt:_effectiveScale()
	local viewport = getViewport()
	local centerX = viewport.X / (2 * baseScale)
	local centerY = viewport.Y / (2 * baseScale)
	if not zoomTo(token, centerX, centerY, baseScale, 1.0, Quint, EaseInOut) then
		return
	end

	if getOption("Show Settings") then
		setTitle("SETTINGS")
		Window:OpenHub("Settings")
		hubOpened = true
		if not zoomTo(token, centerX, centerY, baseScale * 1.25, 1.4, Sine, EaseInOut) then
			return
		end
		if not pause(token, 0.9) then
			return
		end
		setTitle("PROFILES")
		Window:OpenHub("Account")
		if not pause(token, 1.6) then
			return
		end
		hideTitle()
		Window:CloseHub()
		hubOpened = false
		if not zoomTo(token, centerX, centerY, baseScale, 1.0, Quint, EaseInOut) then
			return
		end
	end

	if not pause(token, 0.6) then
		return
	end

	setBars(false)
	setCounterVisible(false)

	if getOption("Outro") then
		if not fadeBackdrop(token, 0, 0.8) then
			return
		end
		Volt:Toggle(false)
		setIntroContent(getOption("Title"), White, spacedText(string.upper(getOption("Outro Text"))), getOption("Tagline"))
		if not fadeIntro(token, true, 0.8) then
			return
		end
		pcall(function()
			Volt:Shine(overlay.IntroLogo, {Duration = 1.1})
		end)
		if not pause(token, 2.6) then
			return
		end
		if not fadeIntro(token, false, 0.6) then
			return
		end
		fadeBackdrop(token, 1, 0.5)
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
	Name = "ShowOff",
	Description = "Cinematic showcase of the whole client",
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
	Description = "Logo and module counter before the menu opens",
	Default = true,
})

showOff:AddToggle({
	Name = "Outro",
	Description = "Logo end card after the tour",
	Default = true,
})

showOff:AddToggle({
	Name = "Cinematic Bars",
	Description = "Black bars at the top and bottom of the screen",
	Default = true,
})

showOff:AddToggle({
	Name = "Show Settings",
	Description = "Also tours the Settings and Profiles pages",
	Default = true,
})

showOff:AddToggle({
	Name = "Mute Notifications",
	Description = "Hides notifications while the show runs",
	Default = true,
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

showOff:AddHeader({Name = "Text"})

showOff:AddTextBox({
	Name = "Title",
	Description = "Big name on the end card",
	Default = "VOLT",
	Placeholder = "Title...",
})

showOff:AddTextBox({
	Name = "Tagline",
	Description = "Small text inside the pill",
	Default = "private client",
	Placeholder = "Tagline...",
})

showOff:AddTextBox({
	Name = "Outro Text",
	Description = "Line under the title on the end card",
	Default = "Whitelisted access",
	Placeholder = "Outro text...",
})

Volt:OnUnload(function()
	sessionToken = sessionToken + 1
	cleanup()
end)
