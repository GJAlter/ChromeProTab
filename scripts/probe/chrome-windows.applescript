set sep to (ASCII character 9)
set nl to (ASCII character 10)
with timeout of 15 seconds
	tell application "Google Chrome"
		set out to ""
		repeat with w in windows
			set b to bounds of w
			set bs to ((item 1 of b) as text) & "," & ((item 2 of b) as text) & "," & ((item 3 of b) as text) & "," & ((item 4 of b) as text)
			set out to out & (id of w) & sep & (mode of w) & sep & (count of tabs of w) & sep & (active tab index of w) & sep & (id of active tab of w) & sep & (minimized of w) & sep & bs & sep & (title of w) & sep & (title of active tab of w) & sep & (URL of active tab of w) & sep & (index of w) & nl
		end repeat
		return out
	end tell
end timeout
