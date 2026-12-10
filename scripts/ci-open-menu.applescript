-- CI only: opens MacMosh's menu the way a person does, by clicking its icon in the menu bar.
-- System Events does the click, so whoever runs this needs the Accessibility permission. GitHub's
-- macOS runners have it; on your own Mac, don't run this.
-- What it finds goes to stderr (`log`), so a failed run says where it stopped.
--
-- MacMosh is a regular app with menus of its own, so System Events is expected to show two menu bars for
-- its process: its own (MacMosh, File, Edit, Window) and the one that holds the M. Apple's pages do not
-- say so, nor how System Events numbers them (regular-app design, risk 20), so the M's bar is taken to be
-- the last menu bar that holds exactly one item, else the last bar. Every bar's item count is logged, so
-- a run shows the order it found.
-- scripts/ci/menu-ax.applescript picks the M's bar the same way, in its handler mBar().

with timeout of 30 seconds
	tell application "System Events"
		if not (exists process "MacMosh") then error "MacMosh is not running"
		tell process "MacMosh"
			set barCount to count of menu bars
			log "MacMosh has " & barCount & " menu bar(s)"
			if barCount is 0 then error "MacMosh has no menu bar to click"
			set chosen to 0
			repeat with i from 1 to barCount
				set itemCount to count of menu bar items of menu bar i
				log "menu bar " & i & " has " & itemCount & " item(s)"
				if itemCount is 1 then set chosen to i
			end repeat
			if chosen is 0 then
				set chosen to barCount
				log "no menu bar has exactly one item; clicking item 1 of the last, menu bar " & chosen
			else
				log "clicking item 1 of menu bar " & chosen & ", the last with exactly one item"
			end if
			if (count of menu bar items of menu bar chosen) is 0 then error "menu bar " & chosen & " has no item to click"
			click menu bar item 1 of menu bar chosen
		end tell
	end tell
end timeout
