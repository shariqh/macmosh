-- CI only: reads MacMosh's menu through System Events (accessibility). GitHub's macOS runners let
-- osascript do this; on your own Mac, don't run it. Cut down from the trial's ax.applescript (branch
-- trial-submenus). It never presses anything: the driver clicks with posted pointer events.
--
--   osascript menu-ax.applescript barpos                   position and size of the menu-bar item, then
--                                                          chosen=<index>: the menu bar mBar() picked
--   osascript menu-ax.applescript bars                     each menu bar's item count, in System Events' order:
--                                                          bars <n1> <n2> …
--   osascript menu-ax.applescript appbar <title>           centre x and y of the top-level item named <title> in
--                                                          MacMosh's own menu bar: appbar <x> <y>, or notfound
--   osascript menu-ax.applescript appitem <title> <prefix> centre x and y, and name, of the first row whose name
--                                                          starts with <prefix> in that item's (open) menu:
--                                                          found <x> <y> <name>, or notfound
--   osascript menu-ax.applescript barinfo                  position and size of the menu-bar item, and its
--                                                          AXDescription, AXTitle, AXHelp and AXRoleDescription, each
--                                                          read as that attribute's value (empty when missing); never
--                                                          System Events' description property, which falls back to
--                                                          the role description (look step 6)
--   osascript menu-ax.applescript dump <place>             every row of a menu, one per line
--   osascript menu-ax.applescript names <place>            only the rows' names, one per line
--   osascript menu-ax.applescript attrs <place> <n>        every attribute of row n of a menu, name=value, one per
--                                                          line, and the same for each element inside the row
--   osascript menu-ax.applescript selected <place>         the highlighted (AXSelected) row of a menu
--   osascript menu-ax.applescript find <place> <prefix>    index, centre x and y, and name of the first
--                                                          row whose name starts with <prefix>
--
-- <place> is "top" for the menu itself, or the start of the name of the top-level row whose submenu
-- is meant (desk rows start with three spaces before look step 7's marks, with the desk's name since).
--
-- MacMosh is a regular app with menus of its own, so System Events is expected to show two menu bars for
-- its process: its own (MacMosh, File, Edit, Window) and the one that holds the M. Apple's pages do not
-- say so, nor how System Events numbers them (regular-app design, risk 20), so the M's bar is the last menu
-- bar that holds exactly one item, else the last bar (mBar(), as scripts/ci-open-menu.applescript picks
-- it), and MacMosh's own menu bar is the first bar that is not the M's (appBar()). `bars` and barpos's
-- chosen=<index> show what was found.

on run argv
	set cmd to item 1 of argv
	with timeout of 15 seconds
		if cmd is "barpos" then
			set k to my mBar()
			tell application "System Events" to tell process "MacMosh"
				set b to menu bar item 1 of menu bar k
				return "bar menus=" & (count of menu bars) & " pos=" & my pair(position of b) & " size=" & my pair(size of b) & " chosen=" & k
			end tell
		else if cmd is "bars" then
			set nums to my barCounts()
			set out to "bars"
			repeat with i from 1 to (count of nums)
				set out to out & " " & (item i of nums)
			end repeat
			return out
		else if cmd is "appbar" then
			set a to my appBar()
			set i to my appTop(a, item 2 of argv)
			if i is 0 then return "notfound"
			tell application "System Events" to tell process "MacMosh"
				set mi to menu bar item i of menu bar a
				return "appbar " & my centre(position of mi, size of mi)
			end tell
		else if cmd is "appitem" then
			set a to my appBar()
			set i to my appTop(a, item 2 of argv)
			if i is 0 then return "notfound"
			set wanted to item 3 of argv
			tell application "System Events" to tell process "MacMosh"
				set m to menu 1 of menu bar item i of menu bar a
				set n to count of menu items of m
				repeat with j from 1 to n
					set mi to menu item j of m
					set label to my nm(mi)
					if label starts with wanted then return "found " & my centre(position of mi, size of mi) & " " & label
				end repeat
			end tell
			return "notfound"
		else if cmd is "barinfo" then
			set k to my mBar()
			tell application "System Events" to tell process "MacMosh"
				set b to menu bar item 1 of menu bar k
				set d to ""
				set t to ""
				set h to ""
				set r to ""
				try
					set d to my txt(value of attribute "AXDescription" of b)
				end try
				try
					set t to my txt(value of attribute "AXTitle" of b)
				end try
				try
					set h to my txt(value of attribute "AXHelp" of b)
				end try
				try
					set r to my txt(value of attribute "AXRoleDescription" of b)
				end try
				return "barinfo pos=" & my pair(position of b) & " size=" & my pair(size of b) & " axdescription=[" & d & "] axtitle=[" & t & "] axhelp=[" & h & "] axroledescription=[" & r & "]"
			end tell
		else if cmd is "dump" then
			return my dumpMenu(my menuAt(item 2 of argv), item 2 of argv, false)
		else if cmd is "names" then
			return my dumpMenu(my menuAt(item 2 of argv), item 2 of argv, true)
		else if cmd is "attrs" then
			set m to my menuAt(item 2 of argv)
			set out to ""
			tell application "System Events"
				set mi to menu item ((item 3 of argv) as integer) of m
				set out to out & my attrLines(mi, "")
				try
					repeat with e in (UI elements of mi)
						set out to out & my attrLines(e, "  ")
					end repeat
				end try
			end tell
			return out
		else if cmd is "selected" then
			set m to my menuAt(item 2 of argv)
			tell application "System Events"
				set n to count of menu items of m
				repeat with i from 1 to n
					set mi to menu item i of m
					try
						if (value of attribute "AXSelected" of mi) is true then return "selected [" & (item 2 of argv) & "] " & i & " " & my nm(mi)
					end try
				end repeat
			end tell
			return "selected [" & (item 2 of argv) & "] none"
		else if cmd is "find" then
			set m to my menuAt(item 2 of argv)
			set wanted to item 3 of argv
			tell application "System Events"
				set n to count of menu items of m
				repeat with i from 1 to n
					set mi to menu item i of m
					set label to my nm(mi)
					if label starts with wanted then
						set p to position of mi
						set s to size of mi
						set cx to ((item 1 of p) + (item 1 of s) / 2) as integer
						set cy to ((item 2 of p) + (item 2 of s) / 2) as integer
						return "found " & i & " " & cx & " " & cy & " " & label
					end if
				end repeat
			end tell
			return "notfound"
		end if
	end timeout
	return "unknown command " & cmd
end run

-- barCounts(): each menu bar's item count, in System Events' order.
on barCounts()
	set nums to {}
	tell application "System Events" to tell process "MacMosh"
		repeat with i from 1 to (count of menu bars)
			set end of nums to (count of menu bar items of menu bar i)
		end repeat
	end tell
	return nums
end barCounts

-- mBar(): the index of the menu bar that holds the M: the last bar with exactly one item, else the last bar
-- (regular-app design, risk 20). Everything that reads the M goes through it.
on mBar()
	set nums to my barCounts()
	set n to count of nums
	if n is 0 then error "MacMosh has no menu bar"
	repeat with i from n to 1 by -1
		if (item i of nums) is 1 then return i
	end repeat
	return n
end mBar

-- appBar(): the index of MacMosh's own menu bar: the first bar that is not the M's. With one bar, that bar unless
-- it holds exactly one item (then it is the M's alone); with none, 0.
on appBar()
	set nums to my barCounts()
	set n to count of nums
	if n is 0 then return 0
	if n is 1 then
		if (item 1 of nums) is 1 then return 0
		return 1
	end if
	set k to my mBar()
	repeat with i from 1 to n
		if i is not k then return i
	end repeat
	return 0
end appBar

-- appTop(a, wantedTitle): the index of the top-level item named exactly wantedTitle in menu bar a, or 0 (also
-- for a = 0). Not called `title`, which inside the tell would be System Events' property of that name.
on appTop(a, wantedTitle)
	if a is 0 then return 0
	tell application "System Events" to tell process "MacMosh"
		set n to count of menu bar items of menu bar a
		repeat with i from 1 to n
			if my nm(menu bar item i of menu bar a) is wantedTitle then return i
		end repeat
	end tell
	return 0
end appTop

-- centre(p, s): "x y", the centre of an element at position p with size s, in whole points.
on centre(p, s)
	set cx to ((item 1 of p) + (item 1 of s) / 2) as integer
	set cy to ((item 2 of p) + (item 2 of s) / 2) as integer
	return (cx as text) & " " & (cy as text)
end centre

on menuAt(place)
	set k to my mBar()
	tell application "System Events" to tell process "MacMosh"
		set top to menu 1 of menu bar item 1 of menu bar k
		if place is "top" then return top
		set n to count of menu items of top
		repeat with i from 1 to n
			set mi to menu item i of top
			if my nm(mi) starts with place then return menu 1 of mi
		end repeat
		error "no top-level row starts with [" & place & "]"
	end tell
end menuAt

on nm(mi)
	tell application "System Events"
		try
			set t to name of mi
			if t is missing value then return "<no name>"
			return t
		on error
			return "<no name>"
		end try
	end tell
end nm

on attrLines(el, pad)
	set out to ""
	tell application "System Events"
		try
			repeat with a in (attributes of el)
				set v to ""
				try
					set v to my txt(value of a)
				on error
					set v to "?"
				end try
				set out to out & pad & (name of a) & "=" & v & linefeed
			end repeat
		on error e
			set out to out & pad & "attributes unreadable: " & e & linefeed
		end try
	end tell
	return out
end attrLines

on txt(v)
	if v is missing value then return ""
	return v as text
end txt

on pair(p)
	try
		return ((item 1 of p) as integer as text) & "," & ((item 2 of p) as integer as text)
	on error
		return "?"
	end try
end pair

on dumpMenu(m, place, namesOnly)
	set out to ""
	tell application "System Events"
		if not namesOnly then
			try
				set out to "menu [" & place & "] pos=" & my pair(position of m) & " size=" & my pair(size of m) & linefeed
			on error e
				set out to "menu [" & place & "] pos/size unreadable: " & e & linefeed
			end try
		end if
		set n to count of menu items of m
		repeat with i from 1 to n
			set mi to menu item i of m
			if namesOnly then
				set out to out & my nm(mi) & linefeed
			else
				set line_ to "  item " & i & " name=\"" & my nm(mi) & "\""
				try
					set line_ to line_ & " enabled=" & (enabled of mi)
				end try
				try
					set line_ to line_ & " selected=" & (value of attribute "AXSelected" of mi)
				end try
				try
					set line_ to line_ & " pos=" & my pair(position of mi) & " size=" & my pair(size of mi)
				end try
				try
					set line_ to line_ & " submenus=" & (count of menus of mi)
				end try
				set out to out & line_ & linefeed
			end if
		end repeat
	end tell
	return out
end dumpMenu
