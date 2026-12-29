# Plan: pop-ups in fewer, plainer words (ID-1326)

Where it stands is ID-1326's own lines in BACKLOG.md or CHANGELOG.md, not here.

Andrew asked on 2026-12-29 for every pop-up to be read, and which are long, unclear or not factual. The English of each was read: the 38 that `test/widgets/popups_fit_test.dart` lists, DISABLE's and DELETE's, SETTINGS' own, and every string of 20 words or more with the place it is shown. One was untrue, eleven too long and four unclear.

## Root cause

FORGET ROUTER IP said "nothing else is removed". That was written when the button deleted the address only. It has deleted the router's SSH key since ID-308 and unapplied DEVICES changes since ID-1181, and neither change touched the text. The home screen widget's key also came later, so "no credentials are stored" stopped being true too.

## Where else

Andrew's answer: "implement the fix for FORGET ROUTER IP." The same claim was looked for in the app's strings and README: the button's own note on SETTINGS had it and is fixed with it. README 5.9 already says what is deleted. UNINSTALL's pop-up has the same kind of gap: it doesn't say that the widget's keys go, and the text proposed below does.

## Andrew's edits, 2026-12-29

He approved the texts below, with his changes to 2, 5, 10, 11, 12, 15 and 16 in them, and UNINSTALL on Merlin, shortened the same way. He approved all the translations in advance.

## The texts

Each warning about losing the internet, losing the VPN's protection or the router not booting stays.

### FORGET ROUTER IP (done)

It also deletes the SSH key and unapplied DEVICES changes, and a widget key can be stored.

Now, 28 words:

> Deletes {address} from this phone. The next connect screen starts from the factory default instead. No router credentials are stored on this device, so nothing else is removed.

Proposed, 28 words:

> Deletes {address} and the router's saved SSH key from this phone, and any DEVICES changes you haven't applied.
>
> The next connect screen starts from the factory default address.

### DEVICES: APPLY, the note on fixed addresses

Now, 39 words:

> {names} will also be given a fixed address, because an assignment follows the address rather than the device. That reservation stays on your router afterwards; when you move the device off its tunnel, the app offers to remove it.

Proposed, 33 words:

> {names} will also get a fixed IP address on your router, as every device on a tunnel requires this. The app offers to remove it when you move the device off its tunnel.

### DEVICES: APPLY, the note on tunnels

Now, 31 words:

> Changing the default connection stops and restarts your VPN tunnels, so anything using them loses its connection for about a minute. Assigning a device on its own does not do this.

Proposed, 16 words:

> Changing the default connection restarts your VPN tunnels. Anything using them drops for about a minute.

### DEVICES: APPLY, the note on deleting

Now, 60 words:

> Deleting a record stops and restarts the router's network scanner when the router holds it, which leaves the router's own network map empty for about 30 seconds while this app waits. The device comes back by itself if it connects again. Entries it may have in the router's QoS, wake-on-LAN and wireless MAC filter lists are left as they are.

Proposed, 28 words:

> Your router's network map may be empty for about 30 seconds. A deleted device comes back if it reconnects. Its QoS, wake-on-LAN and wireless MAC filter entries stay.

### UNINSTALL (stock)

The old text doesn't mention the widget keys, which are removed.

Now, 116 words:

> This will remove your watchdog reconfigure history, every setting the app wrote to your router, and any watchdog schedules. Restores the two boot scripts the app replaced, deletes {path} along with everything in it - the watchdog scripts, the cached PIA certificate and server list, and the helper binaries.
>
> Your VPN tunnels are NOT touched. They keep working, and you can manage them from your router's own web interface.
>
> Devices pinned to a tunnel keep their pin but lose the fail-closed guard: whenever their tunnel is down, they reach the internet through the default connection, which may be your internet connection with no VPN.
>
> The app itself keeps working. Deploying a watchdog again puts everything back.

Proposed, 69 words:

> Removes everything the app put on your router: watchdogs, schedules, settings, helper programs and widget keys. The boot scripts it replaced are restored.
>
> Your VPN tunnels are NOT touched. Manage them from your router's web page.
>
> Pinned devices lose the fail-closed guard: while their tunnel is down, they use the default connection, which may have no VPN.
>
> The app keeps working. Deploy a watchdog again to put everything back.

### UNINSTALL (Merlin)

Merlin has no helper programs from the app, and no boot scripts to restore.

Now, 136 words:

> This will remove your watchdog reconfigure history, every setting the app wrote to your router, and any watchdog schedules. Deletes {path} along with everything in it - the watchdog scripts, the cached PIA certificate and server list, and the helper binaries.
>
> Your VPN tunnels are NOT touched. They keep working, and you can manage them from your router's own web interface.
>
> Devices pinned to a tunnel keep their pin but lose the app's guard. Whenever their tunnel is down, they can reach the internet another way: through the default connection, or your internet connection with no VPN. Merlin's own kill switch prevents that only while it's on, the tunnel hasn't been switched off, and no tunnel in a higher-numbered slot is the default connection.
>
> The app itself keeps working. Deploying a watchdog again puts everything back.

Proposed, 87 words:

> Removes everything the app put on your router: watchdogs, schedules, settings and widget keys.
>
> Your VPN tunnels are NOT touched. Manage them from your router's web page.
>
> Pinned devices lose the app's guard: while their tunnel is down, they can use the default connection or your internet connection, with no VPN. Merlin's own kill switch prevents that only while it's on, the tunnel hasn't been switched off, and no higher-numbered slot is the default connection.
>
> The app keeps working. Deploy a watchdog again to put everything back.

### DNS: use your ISP

Now, 77 words:

> The router will ask your internet provider for every name, plain, over the internet. Your provider can see every name your router looks up.
>
> The tunnel that carries the router's lookups is released.
>
> When a tunnel is the default connection, the router sends your devices' lookups to that tunnel's DNS servers, and not to your provider. They leave through the highest-numbered tunnel that lists those servers, which is the default tunnel unless a higher one shares them.

Proposed, 47 words:

> Your router will ask your internet provider for every name, unencrypted. Your provider can see every name it looks up.
>
> The router's lookups no longer use a tunnel.
>
> If a tunnel is your default connection, your devices' lookups still go through a tunnel, not to your provider.

### SECURE STARTUP

The words in bold are bold and red.

Now, 78 words:

> Allow: every device can ping the internet. But briefly while the router starts, or for about half a minute after it resets its network, devices on a VPN can ping outside their tunnel, showing your real internet address.
>
> Block: closes that gap, but devices not on a VPN can never ping anything on the internet, which makes troubleshooting harder. Devices on a VPN still ping through their tunnels.
>
> Stock ASUS firmware can't block pings for just some devices.

Proposed, 49 words:

> Allow: devices on a VPN can ping outside their tunnel, showing your real internet address, for a few seconds while the router starts and about half a minute after its network resets.
>
> Block: closes that gap, but **devices not on a VPN can never ping anything on the internet.**

### The router's SSH key has changed (error)

Now, 69 words:

> The router at {target} presented a different SSH key ({presented}) from the one recorded when you first connected ({recorded}). No password was sent. If you reset, reflashed or replaced the router, that is expected: tap FORGET ROUTER IP on the SETTINGS screen, then connect again. If you did none of those, something on your network may be posing as the router - do not connect until you know which.

Proposed, 55 words:

> {target} has a different SSH key from the one saved when you first connected. No password was sent.
>
> If you reset, reflashed or replaced the router, that's expected: tap FORGET ROUTER IP in SETTINGS, then connect again.
>
> If not, don't connect: something on your network may be posing as your router.
>
> Saved: {recorded}
>
> Now: {presented}

### PIA is down, empty slot

Now, 59 words:

> {what}. This is at PIA's end. Until it answers, the watchdog can't get the login it needs to build the tunnel.
>
> DEPLOY ANYWAY tries once now, which takes about a minute and will fail while PIA is down. Then it takes back out everything it added, and wgc{slot} is empty again. Or CANCEL, and SAVE & DEPLOY again later.

Proposed, 37 words:

> {what}. This is at PIA's end, and the watchdog can't build the tunnel until it answers.
>
> DEPLOY ANYWAY tries once, which will fail while PIA is down, and leaves wgc{slot} empty again. Or CANCEL, and try later.

### PIA is down, slot in use

Now, 63 words:

> {what}. This is at PIA's end. Until it answers, the watchdog can't get the login it needs to build the tunnel.
>
> DEPLOY ANYWAY saves the watchdog, and the router tries once now, which takes about a minute and fails. After that it keeps trying on its schedule and builds the tunnel when PIA is back. Or CANCEL, and SAVE & DEPLOY again later.

Proposed, 36 words:

> {what}. This is at PIA's end, and the watchdog can't build the tunnel until it answers.
>
> DEPLOY ANYWAY saves the watchdog, which keeps trying on its schedule until PIA is back. Or CANCEL, and try later.

### Restarted, but no answer (error)

Now, 59 words:

> {slot} restarted with the new settings, but its server has not answered (no WireGuard handshake). Anything pinned to it has no internet until it does. Check what you changed in EDIT, or DISABLE it and assign its devices elsewhere.
>
> PIA configurations expire on PIA's own rotation interval, so one that was created and then left unused can go stale.

Proposed, 41 words:

> {slot} restarted with the new settings, but its server hasn't answered. Devices pinned to it have no internet until it does.
>
> Check what you changed in EDIT, or DISABLE it and move its devices.
>
> A PIA configuration left unused can expire.

### DELETE PIA SERVER LISTS

Now, 57 words:

> Removes {path} from the router, and this phone's copy. Each is the last PIA server list that passed PIA's signature check, kept so a list that fails can be refused without stopping a rebuild or CREATE.
>
> The next list that passes is kept again. Until then, a list that fails is refused outright. Nothing else is changed.

Proposed, 27 words:

> Removes PIA's last verified server list from your router and this phone.
>
> Until a new list passes PIA's check, there's no earlier one to fall back on.

### Router commands stuck (error)

The words in bold are bold and red. Andrew asked for "No changes have been written to your router.", which isn't so: the error is raised only by awaitIdle in lib/router_service_queue.dart, after a setting has been saved and the router asked to apply it. The old text was wrong in the same way. He then chose "All changes may not have been written to your router."

Now, 55 words:

> The router has stopped accepting service commands. It is still waiting on "{service}", which has not finished, so everything sent to it is being discarded after a 15 second wait - including a reboot request. Power cycle the router to recover it. Nothing on the router has been changed by this app in the meantime.

Proposed, 32 words:

> The router is stuck on "{service}" and is ignoring every command, even a reboot.
>
> **Turn it off and on at the power.** All changes may not have been written to your router.

### PIA server list failed its check (warning)

Now, 52 words:

> PIA's server list failed its signature check, so it isn't used: a list that fails PIA's check might have been tampered with.
>
> The regions and servers offered are from the last list that passed, verified on {day}. PIA servers added or moved since then are not seen until a new list passes.

Proposed, 31 words:

> PIA's server list failed its signature check: it might have been tampered with.
>
> You're seeing the last list that passed, from {day}. Servers PIA has added or moved since are missing.

### DEVICES: remove fixed addresses

Now, 43 words:

> These devices are leaving a VPN tunnel. A tunnel needs a fixed address (a DHCP reservation) on your router, and the default connection and Internet do not. Ticked ones are removed when you apply; a device keeps its address until its lease renews.

Proposed, 27 words:

> Only devices on a VPN tunnel require a fixed IP address.
>
> Ticked ones are removed when you apply. A device keeps its address until its lease renews.

### Installing helper programs, the checksum line

Broken English.

Now, 30 words:

> Each downloaded file is checksum verified before installation, and discarded if the value differs. You are welcome to compare the above checksums match what the projects publish with their releases.

Proposed, 25 words:

> The app checks each download against its checksum above, and discards it if they differ. You can compare it with the one the project publishes.

### WATCHDOG: overwrite

Doesn't say what happens.

Now, 11 words:

> This will reset both this watchdog and any underlying VPN region.

Proposed, 23 words:

> Replaces this watchdog's settings with the ones on this form. The VPN keeps its region. If you changed its DNS servers, it restarts.

### VPN created

Says ENABLE twice.

Now, 22 words:

> wgc{slot} has been created. Its old tunnel was stopped, so the slot is disabled. Remember to ENABLE it via the ENABLE button.

Proposed, 15 words:

> wgc{slot} created. Its old tunnel was stopped, so it's off: tap ENABLE to start it.

### MAX ACTIVE VPNS

The last sentence adds nothing.

Now, 44 words:

> Unsupported by ASUS, whose default is 2. This changes the limit for every VPN on the router - WireGuard and OpenVPN alike, not only the slots this app manages - and a value above 2 may stop the router booting. It is your decision.

Proposed, 28 words:

> The ASUS supported default is 2, changing this may stop your router from booting.
>
> It changes the limit for every VPN on the router, WireGuard and OpenVPN alike.
