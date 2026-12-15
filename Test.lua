local core, tab = ...

tab:CreateModule({
	Name = "Private Test",
	Description = "Whitelisted",
	Callback = function(enabled)
		core:Notify("Private", "Whitelisted", "Success")
	end,
})
