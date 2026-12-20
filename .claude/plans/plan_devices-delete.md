# plan_devices-delete.md - DEVICES deletes a stale device record (ID-971)

Where it stands is the item's `Now:` line in CHANGELOG.md. Every device name, address and MAC of Andrew's is left out of this file; devices are named by type.

## The item as raised (Andrew, 2026-12-20)

DEVICES listed four records of devices that no longer matter: a retired device, a stale record and two addresses from a guest network. "It might be handy though to have a way to delete these types of entries in our app as they can only be deleted within the ASUS Android app, not in the webui."

## Decisions (Andrew, 2026-12-20)

- **SSH only.** The app never drives the router's web interface: ID-971's first plan, running the web server's delete page from the router with the admin login, was refused ("absolutely not"). CONTEXT.md section 1 carries the rule (ID-972).
- **Stock first, Merlin as its own item** (ID-973), filed with the other Merlin items. Merlin gets no DELETE button until it is measured there.
- **Offline rows only.** A device that is online is not offered DELETE, and one that comes back online between staging and APPLY is dropped from the apply and reported, since the scanner would add it again.
- **A device with a pin, a DHCP reservation or a Disabled setting** gets a confirmation when DELETE is tapped, saying the delete also removes them, with HELP and CANCEL (Andrew: "deleting should offer a confirmation popup (with a HELP link)"). CANCEL stages nothing. The APPLY confirmation then lists the delete, and says the router's network map is blank for about 30 seconds.
- **Staged like every other change** and written by APPLY, one scanner restart for all the deletes in it. DISCARD CHANGES puts the row back.
- **The lists the app does not manage** (`qos_bw_rulelist`, `wollist`, `wl_maclist`, `sta_binding_list`, which the web page's delete also clears) are left alone. A device found in one is named in the APPLY confirmation as left in place.
- **README's HELP anchor** gets a section for DELETE, and TESTING.md a hand test.
- **Open:** the DoD asks for the delete to be seen through a reboot. Andrew has not answered whether to change it to "seen after the next reboot he does anyway".

## What was measured (stock 3.0.0.4.388_24386, 2026-12-20; ARCHITECTURE 6.11)

- A name held only in `custom_clientlist` is deleted by removing that record with `nvram set` and a commit.
- A record the scanner (`networkmap`) holds is rewritten into `/jffs/nmp_cl_json.js` from its table within 30 seconds of an edit of the file alone. Killing the scanner, replacing the file by rename in the same command and letting the router start the scanner again (stock's watchdog did, within about 30 seconds) kept it gone through two database writes.
- `/tmp/nmp_cache.js`, which DEVICES reads, keeps the record until it is edited the same way.
- The program's `main` loads the database file at start (disassembly). SIGUSR2 sets a delete flag and needs the MAC in the scanner's shared memory, which a shell can't write; SIGALRM sets the state to 3, "clean share memory client list", which nothing in Merlin's source sends and which was not tried.
- Not run: SIGTERM (so the first try is SIGTERM, then SIGKILL after about 5 seconds, and the result is recorded), a reboot, Merlin.

## The method the app uses (the safer form of the measured one)

One bounded shell command on the router, built by `buildDeleteRecordsCommand` (`lib/device_delete.dart`):

1. Refuse, changing nothing, unless the inventory file exists, and unless the edited copy has exactly the right number fewer records (`"mac":"` counted before and after) and is not empty.
2. If the inventory holds any of the MACs, stop the scanner: SIGTERM, wait up to 6 seconds for it to go, then SIGKILL, and only then replace the file by rename (the same folder on `/jffs`, so atomic), mode 644. Swapping while it ran would let its exit write the record back.
3. Edit `/tmp/nmp_cache.js` the same way (its `maclist` too).
4. A name-only record (in neither file) restarts nothing.

The app then polls for the scanner for up to 90 seconds. If it has not come back it says so in the app log, the router log and on the screen, and tells Andrew to reboot the router or open its web interface; it starts nothing by hand, since that path is untested.

The edit is done by `sed` on the router, because the stop and the swap have to be one command: stock's watchdog had the scanner back about 26 seconds after a SIGKILL, and a second round trip could let the new scanner load the old file. Both files are flat (no nested object and no brace inside a value, checked on the real files), so a `[^}]*` match is safe. GNU and BusyBox `sed` differ: the test runs the command against fixture files under the project's shell harness, and only the router run proves BusyBox.

## Work, in order

1. `device_delete.dart`: the command, its parser, the exception.
2. The service: `ApplyRequest.deletions`, the order in `apply` (unpin, enable, reservation removal, name removal, then the scanner), the stale-write check on `custom_clientlist`, the failure path with both log lines, Merlin refused.
3. The screen: DELETE and KEEP on offline rows on stock, the popup, `stagedDeletes` on the session, the APPLY lines, the offline recheck at APPLY.
4. Tests (service paths over the fake client, the command against fixture files, the screen), and a mutation run.
5. Documents: README (DEVICES and the HELP anchor), TESTING.md, ARCHITECTURE 6.11, CONTEXT 4.14.
6. A hardware run on a record Andrew names, with the expected result written first.

## Log

- 2026-12-20: researched and two of Andrew's stale records deleted by hand as the test (their old values kept on his PC). Andrew's go to build it into build 620.
- 2026-12-21: built, with tests seen failing with ten old behaviours put back. Andrew moved DELETE to the right of the name and address (the placement in the README picture). DEV-29 run on the router on an offline phone with a random MAC, expected results written first: SIGTERM stopped the scanner, the record stayed gone through its next two writes and a reboot, the router restarted the scanner in 26 seconds. Found and fixed in the run: the name list was rewritten for a device not in it (ID-974), and five `pidof` lines logged as failures (ID-975, not yet seen on the router). Seen and not explained: two other offline records changed `type` and `wireless` across the scanner's restart; their icons in the router's web interface did not change. Offline devices have no address after a router restart, in the app and in the ASUS app (ARCHITECTURE 6.11). Remaining: Merlin, ID-973.
