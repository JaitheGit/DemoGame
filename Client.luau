UIS = game:GetService("UserInputService")


UIS.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.Z then
		print("1")
		script.Parent.RemoteEvent:FireServer("1")
	elseif input.KeyCode == Enum.KeyCode.X then
		script.Parent.RemoteEvent:FireServer("2")
	elseif input.KeyCode == Enum.KeyCode.C then
		script.Parent.RemoteEvent:FireServer("3")
	end
end)