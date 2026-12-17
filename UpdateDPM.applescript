-- Update DPM: safely updates the Mac version of DPM (see update-dpm-mac.sh).
on run
	set tool to quoted form of (POSIX path of (path to library folder from user domain) & "Application Support/DPM Mac Port/update-dpm-mac.sh")
	try
		set chk to do shell script tool & " --check 2>&1"
	on error e
		display dialog "Couldn't check for DPM updates." & return & return & e buttons {"OK"} default button "OK" with title "Update DPM" with icon caution
		return
	end try
	if chk contains "Update available" then
		display dialog chk & return & return & "Update now? Takes about a minute. DPM restarts if it's open. Your current version is kept unless the new one passes its tests." buttons {"Cancel", "Update"} default button "Update" with title "Update DPM"
		set flag to ""
	else
		set r to button returned of (display dialog chk & return & return & "DPM is up to date." buttons {"Roll back", "Reinstall", "OK"} default button "OK" with title "Update DPM")
		if r is "OK" then return
		if r is "Reinstall" then set flag to " --force"
		if r is "Roll back" then set flag to " --rollback"
	end if
	display notification "Working on it… this takes about a minute." with title "Update DPM"
	try
		set out to do shell script tool & flag & " 2>&1"
		display dialog out buttons {"OK"} default button "OK" with title "Update DPM"
	on error e
		display dialog "The update didn't finish, so your current DPM was kept." & return & return & e buttons {"OK"} default button "OK" with title "Update DPM" with icon caution
	end try
end run

