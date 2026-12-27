local UIBuilder = {}

local COLORS = {
	bg = Color3.fromRGB(30, 30, 30),
	panel = Color3.fromRGB(40, 40, 40),
	row = Color3.fromRGB(50, 50, 50),
	rowHover = Color3.fromRGB(65, 65, 65),
	rowSelected = Color3.fromRGB(0, 100, 180),
	text = Color3.fromRGB(220, 220, 220),
	textDim = Color3.fromRGB(150, 150, 150),
	pass = Color3.fromRGB(80, 200, 80),
	fail = Color3.fromRGB(220, 60, 60),
	warn = Color3.fromRGB(220, 180, 40),
	btn = Color3.fromRGB(0, 120, 215),
	btnHover = Color3.fromRGB(30, 145, 240),
	btnDisabled = Color3.fromRGB(80, 80, 80),
	border = Color3.fromRGB(60, 60, 60),
}

local FONT = Font.fromEnum(Enum.Font.SourceSans)
local FONT_BOLD = Font.fromEnum(Enum.Font.SourceSansBold)
local FONT_MONO = Font.fromEnum(Enum.Font.RobotoMono)

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------
local function label(props: { parent: GuiObject, text: string, pos: UDim2?, size: UDim2?, font: Font?, color: Color3?, textSize: number?, xAlign: Enum.TextXAlignment? }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = props.text
	l.FontFace = props.font or FONT
	l.TextColor3 = props.color or COLORS.text
	l.TextSize = props.textSize or 14
	l.TextXAlignment = props.xAlign or Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	if props.pos then l.Position = props.pos end
	if props.size then l.Size = props.size end
	l.Parent = props.parent
	return l
end

local function button(props: { parent: GuiObject, text: string, pos: UDim2?, size: UDim2?, callback: () -> () }): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = COLORS.btn
	b.BorderSizePixel = 0
	b.Text = props.text
	b.FontFace = FONT_BOLD
	b.TextColor3 = COLORS.text
	b.TextSize = 14
	if props.pos then b.Position = props.pos end
	if props.size then b.Size = props.size end
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = b
	b.MouseEnter:Connect(function() b.BackgroundColor3 = COLORS.btnHover end)
	b.MouseLeave:Connect(function() b.BackgroundColor3 = COLORS.btn end)
	b.MouseButton1Click:Connect(props.callback)
	b.Parent = props.parent
	return b
end

---------------------------------------------------------------------
-- Main build
---------------------------------------------------------------------
function UIBuilder.build(widget: DockWidgetPluginGui, callbacks: {
	onRefresh: () -> (),
	onRun: (string) -> (),
	onReset: () -> (),
	onExport: () -> (),
	onSelect: (string) -> (),
})
	-- Root frame
	local root = Instance.new("Frame")
	root.Size = UDim2.new(1, 0, 1, 0)
	root.BackgroundColor3 = COLORS.bg
	root.BorderSizePixel = 0
	root.Parent = widget

	---------------------------------------------------------------------
	-- Top bar: title + buttons
	---------------------------------------------------------------------
	local topBar = Instance.new("Frame")
	topBar.Size = UDim2.new(1, 0, 0, 36)
	topBar.BackgroundColor3 = COLORS.panel
	topBar.BorderSizePixel = 0
	topBar.Parent = root

	label({ parent = topBar, text = "Eval Runner", font = FONT_BOLD, textSize = 16, pos = UDim2.new(0, 8, 0, 0), size = UDim2.new(0, 100, 1, 0) })

	local btnReset = button({ parent = topBar, text = "Reset", pos = UDim2.new(1, -226, 0, 4), size = UDim2.new(0, 54, 0, 28), callback = callbacks.onReset })
	local btnRefresh = button({ parent = topBar, text = "Refresh", pos = UDim2.new(1, -166, 0, 4), size = UDim2.new(0, 64, 0, 28), callback = callbacks.onRefresh })
	local btnExport = button({ parent = topBar, text = "Export", pos = UDim2.new(1, -96, 0, 4), size = UDim2.new(0, 64, 0, 28), callback = callbacks.onExport })

	---------------------------------------------------------------------
	-- Status bar
	---------------------------------------------------------------------
	local statusBar = Instance.new("Frame")
	statusBar.Size = UDim2.new(1, 0, 0, 24)
	statusBar.Position = UDim2.new(0, 0, 0, 36)
	statusBar.BackgroundColor3 = COLORS.panel
	statusBar.BorderSizePixel = 0
	statusBar.Parent = root

	local statusLabel = label({ parent = statusBar, text = "Ready", color = COLORS.textDim, textSize = 12, pos = UDim2.new(0, 8, 0, 0), size = UDim2.new(1, -16, 1, 0) })

	---------------------------------------------------------------------
	-- Eval list (top half)
	---------------------------------------------------------------------
	local listFrame = Instance.new("ScrollingFrame")
	listFrame.Size = UDim2.new(1, 0, 0.5, -40)
	listFrame.Position = UDim2.new(0, 0, 0, 60)
	listFrame.BackgroundColor3 = COLORS.bg
	listFrame.BorderSizePixel = 0
	listFrame.ScrollBarThickness = 6
	listFrame.ScrollBarImageColor3 = COLORS.border
	listFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	listFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
	listFrame.Parent = root

	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 1)
	listLayout.Parent = listFrame

	---------------------------------------------------------------------
	-- Result detail (bottom half)
	---------------------------------------------------------------------
	local resultFrame = Instance.new("Frame")
	resultFrame.Size = UDim2.new(1, 0, 0.5, -20)
	resultFrame.Position = UDim2.new(0, 0, 0.5, 20)
	resultFrame.BackgroundColor3 = COLORS.panel
	resultFrame.BorderSizePixel = 0
	resultFrame.Parent = root

	local resultTitle = label({ parent = resultFrame, text = "Select an eval to see results", font = FONT_BOLD, textSize = 15, pos = UDim2.new(0, 8, 0, 4), size = UDim2.new(1, -16, 0, 24) })

	local resultSummary = label({ parent = resultFrame, text = "", color = COLORS.textDim, textSize = 13, pos = UDim2.new(0, 8, 0, 28), size = UDim2.new(1, -16, 0, 20) })

	local resultScroll = Instance.new("ScrollingFrame")
	resultScroll.Size = UDim2.new(1, -8, 1, -56)
	resultScroll.Position = UDim2.new(0, 4, 0, 52)
	resultScroll.BackgroundTransparency = 1
	resultScroll.BorderSizePixel = 0
	resultScroll.ScrollBarThickness = 6
	resultScroll.ScrollBarImageColor3 = COLORS.border
	resultScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	resultScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	resultScroll.Parent = resultFrame

	local resultLayout = Instance.new("UIListLayout")
	resultLayout.SortOrder = Enum.SortOrder.LayoutOrder
	resultLayout.Padding = UDim.new(0, 2)
	resultLayout.Parent = resultScroll

	---------------------------------------------------------------------
	-- Row tracking
	---------------------------------------------------------------------
	local rows: { [string]: { frame: Frame, statusLabel: TextLabel, nameLabel: TextLabel } } = {}
	local selectedName: string? = nil

	local function selectRow(name: string)
		if selectedName and rows[selectedName] then
			rows[selectedName].frame.BackgroundColor3 = COLORS.row
		end
		selectedName = name
		if rows[name] then
			rows[name].frame.BackgroundColor3 = COLORS.rowSelected
		end
	end

	local function createRow(evalInfo: { name: string, meta: any }, order: number)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -4, 0, 32)
		row.BackgroundColor3 = COLORS.row
		row.BorderSizePixel = 0
		row.LayoutOrder = order

		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0, 3)
		rc.Parent = row

		local nameL = label({ parent = row, text = evalInfo.name, font = FONT, textSize = 13, pos = UDim2.new(0, 8, 0, 0), size = UDim2.new(1, -120, 1, 0) })

		local tags = {}
		if not evalInfo.meta.hasReference then table.insert(tags, "no ref") end
		if not evalInfo.meta.hasCheckScene then table.insert(tags, "no checks") end
		local tagStr = if #tags > 0 then "(" .. table.concat(tags, ", ") .. ")" else ""
		local metaL = label({ parent = row, text = tagStr, color = COLORS.warn, textSize = 11, pos = UDim2.new(1, -180, 0, 0), size = UDim2.new(0, 70, 1, 0), xAlign = Enum.TextXAlignment.Right })

		local statusL = label({ parent = row, text = "--", color = COLORS.textDim, textSize = 12, font = FONT_MONO, pos = UDim2.new(1, -100, 0, 0), size = UDim2.new(0, 60, 1, 0), xAlign = Enum.TextXAlignment.Center })

		local runBtn = Instance.new("TextButton")
		runBtn.Size = UDim2.new(0, 36, 0, 22)
		runBtn.Position = UDim2.new(1, -40, 0, 5)
		runBtn.BackgroundColor3 = COLORS.btn
		runBtn.BorderSizePixel = 0
		runBtn.Text = "Run"
		runBtn.FontFace = FONT_BOLD
		runBtn.TextColor3 = COLORS.text
		runBtn.TextSize = 11
		local brc = Instance.new("UICorner")
		brc.CornerRadius = UDim.new(0, 3)
		brc.Parent = runBtn
		runBtn.MouseButton1Click:Connect(function()
			callbacks.onRun(evalInfo.name)
		end)
		runBtn.Parent = row

		-- Click row to select
		local clickDetector = Instance.new("TextButton")
		clickDetector.Size = UDim2.new(1, -44, 1, 0)
		clickDetector.BackgroundTransparency = 1
		clickDetector.Text = ""
		clickDetector.ZIndex = 0
		clickDetector.MouseButton1Click:Connect(function()
			selectRow(evalInfo.name)
			callbacks.onSelect(evalInfo.name)
		end)
		clickDetector.Parent = row

		-- Hover
		row.MouseEnter:Connect(function()
			if selectedName ~= evalInfo.name then
				row.BackgroundColor3 = COLORS.rowHover
			end
		end)
		row.MouseLeave:Connect(function()
			if selectedName ~= evalInfo.name then
				row.BackgroundColor3 = COLORS.row
			end
		end)

		row.Parent = listFrame
		rows[evalInfo.name] = { frame = row, statusLabel = statusL, nameLabel = nameL }
	end

	---------------------------------------------------------------------
	-- Public interface
	---------------------------------------------------------------------
	local ui = {}

	function ui.refresh(state: { evals: { any } })
		-- Clear rows
		for _, r in rows do
			r.frame:Destroy()
		end
		rows = {}
		selectedName = nil

		for i, evalInfo in state.evals do
			createRow(evalInfo, i)
		end

		statusLabel.Text = `{#state.evals} eval(s) found in ServerStorage.Evals`
		resultTitle.Text = "Select an eval to see results"
		resultSummary.Text = ""
		for _, c in resultScroll:GetChildren() do
			if not c:IsA("UIListLayout") then c:Destroy() end
		end
	end

	function ui.updateRow(evalName: string, result: any)
		local r = rows[evalName]
		if not r then return end

		if result.error and result.error ~= "" then
			r.statusLabel.Text = "ERR"
			r.statusLabel.TextColor3 = COLORS.fail
		elseif result.fails > 0 then
			r.statusLabel.Text = `{result.passes}/{result.checks}`
			r.statusLabel.TextColor3 = COLORS.fail
		else
			r.statusLabel.Text = `{result.passes}/{result.checks}`
			r.statusLabel.TextColor3 = COLORS.pass
		end
	end

	function ui.showResult(evalName: string, result: any)
		selectRow(evalName)

		resultTitle.Text = evalName
		local errStr = if result.error and result.error ~= "" then ` | Error` else ""
		local warnStr = if result.warning and result.warning ~= "" then ` | Warn` else ""
		resultSummary.Text = `Checks: {result.checks}  Pass: {result.passes}  Fail: {result.fails}{errStr}{warnStr}`
		resultSummary.TextColor3 = if result.fails > 0 or (result.error and result.error ~= "") then COLORS.fail else COLORS.pass

		-- Clear detail rows
		for _, c in resultScroll:GetChildren() do
			if not c:IsA("UIListLayout") then c:Destroy() end
		end

		-- Per-check detail rows
		if result.details then
			for i, d in result.details do
				local dr = Instance.new("Frame")
				dr.Size = UDim2.new(1, -4, 0, 22)
				dr.BackgroundColor3 = if d.passed then Color3.fromRGB(35, 55, 35) else Color3.fromRGB(60, 30, 30)
				dr.BorderSizePixel = 0
				dr.LayoutOrder = i

				local drc = Instance.new("UICorner")
				drc.CornerRadius = UDim.new(0, 2)
				drc.Parent = dr

				local icon = if d.passed then "+" else "-"
				local col = if d.passed then COLORS.pass else COLORS.fail
				label({ parent = dr, text = `{icon} Check {d.index}: {d.message}`, font = FONT_MONO, textSize = 12, color = col, pos = UDim2.new(0, 6, 0, 0), size = UDim2.new(1, -12, 1, 0) })

				dr.Parent = resultScroll
			end
		end

		-- Error block
		if result.error and result.error ~= "" then
			local ef = Instance.new("Frame")
			ef.Size = UDim2.new(1, -4, 0, 40)
			ef.BackgroundColor3 = Color3.fromRGB(60, 20, 20)
			ef.BorderSizePixel = 0
			ef.LayoutOrder = 9998

			local efc = Instance.new("UICorner")
			efc.CornerRadius = UDim.new(0, 2)
			efc.Parent = ef

			local errLabel = label({ parent = ef, text = "Error: " .. result.error, font = FONT_MONO, textSize = 11, color = COLORS.fail, pos = UDim2.new(0, 6, 0, 2), size = UDim2.new(1, -12, 1, -4) })
			errLabel.TextWrapped = true
			errLabel.TextYAlignment = Enum.TextYAlignment.Top

			ef.Parent = resultScroll
		end

		-- Warning block
		if result.warning and result.warning ~= "" then
			local wf = Instance.new("Frame")
			wf.Size = UDim2.new(1, -4, 0, 24)
			wf.BackgroundColor3 = Color3.fromRGB(50, 45, 20)
			wf.BorderSizePixel = 0
			wf.LayoutOrder = 9999

			local wfc = Instance.new("UICorner")
			wfc.CornerRadius = UDim.new(0, 2)
			wfc.Parent = wf

			label({ parent = wf, text = "Warning: " .. result.warning, font = FONT_MONO, textSize = 11, color = COLORS.warn, pos = UDim2.new(0, 6, 0, 0), size = UDim2.new(1, -12, 1, 0) })

			wf.Parent = resultScroll
		end
	end

	function ui.clearResult()
		resultTitle.Text = "Select an eval to see results"
		resultSummary.Text = ""
		resultSummary.TextColor3 = COLORS.textDim
		for _, c in resultScroll:GetChildren() do
			if not c:IsA("UIListLayout") then c:Destroy() end
		end
	end

	function ui.setRunning(running: boolean, evalName: string?)
		if running then
			statusLabel.Text = `Running: {evalName or "..."}  `
			statusLabel.TextColor3 = COLORS.warn
		else
			statusLabel.Text = "Ready"
			statusLabel.TextColor3 = COLORS.textDim
		end
	end

	function ui.setStatus(message: string)
		statusLabel.Text = message
		statusLabel.TextColor3 = COLORS.warn
	end

	return ui
end

return UIBuilder
