# VPN Director rules in DEVICES, on Merlin (ID-596, ID-755)

**Scope, decided 2026-11-29 by Andrew:** this is a Merlin-only feature and few users run Merlin, so ID-596 is cut to what the problem needs, which is to see the rules the app does not own and switch or delete them, with a warning where one may override a pin. Everything else this plan designed, the BY RULE view, grouping, OpenVPN, adding and editing, is ID-755, a future item at the bottom of the backlog that starts only if users ask. The sections from "Why" down to "Not changed" are ID-755's design, kept for then; the sections after them are marked.

## ID-596: what is built

The mock-up Andrew was shown on 2026-11-29 has two screens: DEVICES with the new section and the warning on a pinned device's row, and APPLY's confirmation. It is not kept in the repository.

### What it does

- **Merlin only.** On stock DEVICES is as it is; there is no VPN Director there.
- **A section at the bottom of DEVICES**, "Other VPN Director rules (n)": every rule in `/jffs/openvpn/vpndirector_rulelist` that is not DEVICES' own (`isDeviceRule`) and not the default connection's whole-network rule. Each is a tile like DEVICES': the description, from and to in words with known devices named as DEVICES names them, a switch for a WireGuard or WAN rule, and a delete. An OpenVPN rule is listed, dashed, with no switch, because the app does not write them.
- **The amber flag.** A rule that is switched on, covers a pinned device's address, and acts before that device's pin may override it. The tile says which device and what it does ("sends RoboVacuum to the internet, ahead of its pin"), and the device's own row says "A rule you didn't make (wanpin) may override this pin" and opens the section. A rule that covers the address but provably acts after the pin is listed and not flagged.
- **Switched-off rules** DEVICES left behind sit in the same section, greyed, with one "Delete switched-off rules (n)" action.
- **Staging as DEVICES does it:** a change is marked on its tile in the DEVICES violet, counted in APPLY n CHANGES, undone by DISCARD CHANGES, listed in APPLY's confirmation in plain words, and written in the same APPLY. Deletes say they cannot be undone. The paywall stays on APPLY.

### How a rule is found to override a pin

- **Priority.** The kernel's order is WAN from 10010, then OpenVPN, then each tunnel in blocks of 200 (wgc1 11210, wgc2 11410, wgc3 11610, wgc4 11810, wgc5 12010), and within one interface the file's order. Measured on the router 2026-11-29: WGC5's rules at 12010 upward in file order, and `merlinGuardPriority` already holds the slot arithmetic. A lower number acts first.
- **Coverage.** The rule's local address is an exact address or a CIDR range, and covers a device when its address is the same or inside the range; a whole-network rule covers every device.
- **OpenVPN.** Its range, 10210 to 11209, is unconfirmed, so an enabled OpenVPN rule that covers a pinned device is flagged as "may", never as certain.

### Steps, in order

1. **Pure functions in `merlin_vpn_director.dart`:** `foreignRules(rules, subnet)`, the kernel priority of a rule from its interface and index, `coversAddress(local, ip)`, and `overridesPin(rule, pin)`. Unit tests first, with the real file's shape (device rules to one tunnel, a whole-network default, a switched-off WAN rule) as the fixture.
2. **Staging:** in DEVICES' state a map from a rule's index in the file to switch on, switch off or delete, applied to the rule list before DEVICES' own changes (`applyMerlinChanges`), counted in the pending number, cleared by DISCARD CHANGES. Rules are found by index, which is stable until APPLY, after which DEVICES re-reads the file.
3. **The section and the row flag** in `device_assignment_screen.dart`, Merlin only.
4. **APPLY's confirmation lines,** and DEVICES' refusal of a pin above the default's slot applied to a rule switched on. The write is `writeVpnDirectorRules`, read back, `service restart_vpnrouting0`, then the guard, as now, and each change is written to the app log and the router's log (CONTEXT.md section 1, ID-616).
5. **Documents:** README's DEVICES section and its image (redrawn with invented names), both stores' screenshots checked and retaken where they show DEVICES, ARCHITECTURE 6.10's "Not covered" reworded (a change made in the app now runs the guard; one made in the web page still does not), a TESTING entry, and the README testing figures.

### Tests

- **Unit:** the four functions against the real file's shape; the staging (switch, delete, a mix with a DEVICES change, DISCARD); the file byte for byte as the web page writes it; OpenVPN and unknown fields passed through untouched; priorities after a delete.
- **Screen:** the section and the flag on a pinned device's row with the router's answer faked; stock shows nothing; a golden through the README screenshot test.
- **By hand on Merlin, through a reboot:** each action, and the flag against a real foreign rule. No `check-claims.sh` check, because this makes no promise about protection: the guard and its checks are unchanged.

### Out of ID-596 on purpose

BY RULE and its groups, OpenVPN ordering, the working copy shared by two views, adding and editing rules, ranges and remote addresses, and the guard's `prohibit` for a range: all ID-755.

Reasoning and design only; status lives in BACKLOG and CHANGELOG. Written 2026-11-15. The UI below is the initial concept Andrew liked, still to be discussed further before anything is built. Addresses in the mockups are invented; devices are named by type.

## ID-755's design, kept (not planned)

## Why

On Merlin, DEVICES already writes VPN Director rules: one per pinned device, and the whole-network rule for the default. What's missing is everything else. You can't see rules as rules, and the app can't touch the ones it doesn't own. On 2026-11-15 Andrew had to switch off two rules, "wanpin" and "vd2", in the web UI, because DEVICES had no way to show or change them. A change in the web UI also runs no custom script, so the guard doesn't catch up until the next tunnel start, boot or app action (ARCHITECTURE 6.10, "Not covered").

## What the app handles today

From `lib/merlin_vpn_director.dart` and `lib/merlin_guard.dart`:

- **What DEVICES owns:** rules for one device's address, with no remote address, to a WireGuard slot or WAN (`isDeviceRule`). Everything else passes through untouched and isn't shown anywhere in the app.
- **A device set to "default":** DEVICES switches its rule off rather than deleting it. Switched-off rules build up, and only the web UI shows them.
- **What the guard holds:** an enabled single-device rule to a tunnel gets the guard's `prohibit` at the top of its slot's range (11409 for wgc1), so the device fails closed. A range gets only the router's exemption at 9990, and only for a whole-network rule. A rule with a remote address gets nothing. Neither fails closed.

## Scope, Andrew's decisions 2026-11-15

- **Both stages, WireGuard only.** Rules can be made and changed for WGC1 to WGC5 and WAN, never OpenVPN.
- **OpenVPN rules are still listed, read-only.** By VPN Director's numbering (WAN from 10010, wgc1 from 11210, blocks of 200 per slot), the range between, 10210 to 11209, appears to be OpenVPN's, so its rules would act before any WireGuard rule. Hiding them would make the screen wrong about which rule wins. To be confirmed against Merlin's source or the router before the list's order is built.
- **Merlin only.** Stock's VPN Fusion has only per-device assignments, which DEVICES already covers; stock's web UI to be checked to confirm. Stock doesn't show the BY RULE switch.
- **Two items**, so stage 1 can ship without waiting on the guard work stage 2 needs.

## Where it goes

Inside DEVICES, as a second view, with BY DEVICE and BY RULE at the top. A separate menu entry would mean two screens each holding unapplied changes to the same file. One screen keeps one set of pending changes, one APPLY and one confirmation.

## Stage 1 (ID-755): the BY RULE view, to see, switch on and off, and delete any rule

### The BY RULE view

Grouped in the order VPN Director acts on them, with each group showing its tunnel's state:

```text
  [ BY DEVICE ]  [ BY RULE ]

  Internet
  ┌──────────────────────────────────────┐
  │ wanpin                          off  │
  │ PHONE (192.168.1.20), everything     │
  └──────────────────────────────────────┘
  OpenVPN                    (left alone)
  └ none
  wgc1:pia-nz                         up
  ┌──────────────────────────────────────┐
  │ TABLET                               │
  │ TABLET (192.168.1.30), everything    │
  │ held: its tunnel or nothing          │
  └──────────────────────────────────────┘
  wgc5:pia-aus_melbourne              up
  ┌──────────────────────────────────────┐
  │ default (cfg-pia-wg)                 │
  │ the whole network, everything        │
  └──────────────────────────────────────┘
  Show switched-off rules (2)

        [ ADD RULE ]      [ APPLY ]
```

ADD RULE arrives with stage 2.

- **Each rule is a tile like DEVICES' tiles:**
  - the description first;
  - then from and to, with known devices named as DEVICES names them;
  - then a line saying whether the guard holds it to its tunnel, so you can see which rules fail closed.
- **Switched-off rules** sit behind a "Show switched-off rules" line at the end, so they don't crowd the list.
- **The whole-network rule** opens DEVICES' default picker when tapped, so the default is changed in one place only.
- **Actions:** switch any WireGuard or WAN rule on or off, delete it, and clear out the rules DEVICES has switched off.

### The write path

DEVICES' own, unchanged: write beside the live file with `printf`, rename it over, read it back, `service restart_vpnrouting0`, then run the guard. ARCHITECTURE 6.10's "Not covered" then applies only to changes made in the web UI.

- **Pending changes:** a change marks the tile changed; nothing is written until APPLY. DISCARD CHANGES works as it does in DEVICES.
- **APPLY's confirmation** lists every change in plain words, for example "Switch off wanpin: PHONE to the internet", then shows the applying panel. Anything the read-back or the guard reports goes to the app log.
- **The refusals:** DEVICES' refusal of a pin above the default's slot applies here too. Switching a rule on can't leave a pin that VPN Director would silently ignore (ARCHITECTURE 6.10, "A lower slot always wins").

## Stage 2 (ID-755): add and edit WireGuard rules, ranges and remote addresses included

### The rule editor

A dialog like MANAGE, EDIT, opened by tapping a rule or by ADD RULE:

```text
  Description   [ wanpin                ]  6/32
  From          ( ) a device   [ PHONE         v ]
                ( ) an address or range [            ]
  To            ( ) everything
                ( ) an address or range [            ]
  Send through  [ Internet              v ]
                  Internet, wgc1:pia-nz … wgc5 (WireGuard only)
  On            [x]

      [ DELETE ]   [ CANCEL ]   [ OK ]
```

- **Checked as you type:** the 32-character limit, the four characters the web page refuses (`<>'%`), and addresses and ranges inside the LAN.
- **Refused in the editor:** a pin above the default's slot, with DEVICES' wording.
- **Warned in the editor:** changing a device's own rule so it has a range or a remote address. The warning says DEVICES will stop showing it as that device's pin.
- **OK** stages the change, as in stage 1.

### What the guard needs first

Before range rules can be made in the app, the guard needs a `prohibit` for a range sent to a tunnel, so its devices fail closed as single devices do. That's a measurement on the router first, as the 11409 priority was: where the rule sits, that it holds through DISABLE, a tunnel's restart and a reboot, and that it doesn't catch the router's own address.

### Open decision, Andrew's

A rule that sends one remote address of a device pinned to a tunnel out the internet connection is a deliberate exception to "its tunnel or nothing". The app either refuses it, or allows it with a warning that names the device and the address.

## Not changed

- **The widget.** It names devices pinned to each tunnel, and a range or remote rule isn't a pin. It stays that way unless Andrew wants ranges counted.

## Screenshots

DEVICES gets a new view, so README's DEVICES images and both stores' screenshots need checking, and retaking where they show it.

## Tests, for either stage

- **Unit tests:** the file kept byte for byte as the web page writes it, OpenVPN rules passed through untouched, the screen's goldens, and the refusals.
- **A check in `check-claims.sh`:** a rule switched off in the app is gone from `ip rule` and the guard's `prohibit` goes with it; deleting it by hand makes the check fail. For stage 2, a range sent to a tunnel is held, and fails closed with the tunnel stopped.
- **A hand test in TESTING**, on Merlin, through a reboot.

## Still to discuss

The UI further, per Andrew, 2026-11-15: the concept above is agreed, the details aren't.

## Work item detail, moved from BACKLOG.md (2026-11-22)

Moved verbatim on 2026-11-22: a work item line is at most two sentences (CHANGE-PROCESS.md section 3, `test/unit/work_item_length_test.dart`), and this item's first line was longer. Nothing was cut.

### ID-596

```text
- ID-596 ADD: on Merlin, a BY RULE view in DEVICES that lists every VPN Director rule in the order VPN Director acts on them, and can switch any WireGuard or WAN rule on or off, rename or delete it, through DEVICES' apply path so the guard runs after every change. OpenVPN rules are listed, read-only. Raised 2026-11-15, after "wanpin" and "vd2" could only be switched off in the web UI. The UI is an agreed concept but implementation of the UI must be agreed first via mock ups.
```

## Work item detail, moved from BACKLOG.md (2026-11-24)

Moved verbatim on 2026-11-24: a work item line is at most two sentences (CHANGE-PROCESS.md section 3, `test/unit/work_item_length_test.dart`), and these items' lines were longer. Nothing was cut.

### ID-597

```text
- ID-597 ADD: on Merlin, add and edit WireGuard and WAN rules in DEVICES' BY RULE view, ranges and remote addresses included; never OpenVPN. After ID-596. First, the guard's hold for a range sent to a tunnel is measured on the router, and Andrew decides whether a pinned device's remote address to the internet is refused or warned.
  - DoD: a range sent to a tunnel fails closed with the tunnel stopped, through a reboot, and `check-claims.sh` fails with the guard's rule for it deleted by hand.
  - Plan: [plan_vpn-director-rules.md](.claude/plans/plan_vpn-director-rules.md)
```

## ID-755's implementation plan, kept for if it is wanted (2026-11-29, nothing built)

The first mock-up Andrew was shown on 2026-11-29 had three screens: BY RULE, the rule editor and APPLY's confirmation. It is not kept in the repository, and the work it drew was cut to ID-596's section above.

### What the router shows today (read only, 2026-11-29, Merlin 388.13, addresses and names not recorded)

- `/jffs/openvpn/vpndirector_rulelist` holds 17 rules: fifteen single-device rules to WGC5, a whole-network rule to WGC5 (the default), and one switched-off whole-network rule to WAN. The format is `<enable>description>local>remote>interface`, as `VpnDirectorRule` reads it.
- The kernel puts WGC5's rules at 12010 upward, one priority for each rule in file order, so **within a slot the file's order is the priority**. The guard's `prohibit` rules are at 12209 and 12219 (WGC5's base is 12009, so they are the guard's). Slots are 200 apart (wgc1 11210, wgc2 11410, wgc3 11610, wgc4 11810, wgc5 12010), which `merlinGuardPriority` already says.
- Nothing here is OpenVPN, so the range 10210 to 11209 is still unconfirmed against a router with an OpenVPN client. The list's order for OpenVPN rules stays a Merlin source question for stage 1's first step.

### ID-755 stage 1, in order

1. **A reader of the rules as rules** in `merlin_vpn_director.dart`: for each rule its index in the file, the kernel priority it will get, its group (WAN, OpenVPN, wgc1 to wgc5, by VPN Director's numbering), whether it is DEVICES' (`isDeviceRule`) or the default (`defaultRuleFor`), and whether the guard holds it (an enabled single-device rule to a tunnel). Pure functions, unit tests first, with the real file's shape as the fixture.
2. **A working copy of the rules** in DEVICES' state, which both views read and write: BY RULE stages "switch on", "switch off" and "delete" by the rule's index; BY DEVICE keeps staging by MAC as now and is applied to this copy through `applyMerlinChanges`. One APPLY writes the result once, so the two views never hold two sets of changes. Switching view keeps what is staged. DISCARD CHANGES clears both.
3. **The view:** BY DEVICE and BY RULE at the top of `device_assignment_screen.dart` (Merlin only, stock has no switch), then the groups in VPN Director's order, each group headed by its tunnel's name in its slot colour and its state, each rule a tile like DEVICES': description, from and to with devices named as DEVICES names them, a line saying whether the guard holds it, and a switch. OpenVPN tiles are dashed and read-only. The whole-network rule says it is the default and sends the user to BY DEVICE's picker. Switched-off rules sit behind "Show switched-off rules (n)". A staged change is marked on its tile in the DEVICES violet.
4. **APPLY:** DEVICES' own write path, unchanged (`writeVpnDirectorRules`, read back, `service restart_vpnrouting0`, the guard), with a confirmation that lists every change in plain words, and DEVICES' refusal of a pin above the default's slot applied to a rule switched on. The paywall stays on APPLY.
5. **Switched-off rules DEVICES left behind:** a "Delete switched-off rules" action in the same confirmation, since DEVICES switches a device's rule off and does not delete it.
6. **Documents:** README's DEVICES section and its images (the new view, redrawn with invented names), both stores' screenshots checked, ARCHITECTURE 6.10's "Not covered" reworded (a change in the app now runs the guard), the TESTING entries, the README testing figures.

### Tests for ID-755 stage 1

- **Unit:** the reader (priorities, groups, held or not) against the real file's shape; the working copy (BY RULE and BY DEVICE staged together, then one write); the file byte for byte as the web page writes it; OpenVPN and unknown rules passed through untouched; the refusal; deleting a rule moves the priorities after it, so the guard's rules are rebuilt by its own run.
- **Screen:** goldens through the README screenshot test; BY DEVICE and BY RULE keep each other's staged changes; stock shows no switch.
- **`check-claims.sh`:** a rule switched off in the app is gone from `ip rule` and the guard's `prohibit` for it goes with it, and deleting it by hand makes the check fail. Built with a stand-in rule and its own copy of the file, as the CARRIER checks are, so no real rule is touched.
- **TESTING, by hand, Merlin:** each action, through a reboot.

### ID-755 stage 2, in order, after stage 1

1. **Measure on the router** what the guard needs for a range sent to a tunnel: where its `prohibit` sits, that it holds through DISABLE, a tunnel's restart and a reboot, and that it does not catch the router's own address (the plan's "What the guard needs first"). This decides whether stage 2 can promise fail-closed for ranges.
2. **The guard:** the `prohibit` for a range, with `merlin_guard_test.dart` cases and a `check-claims.sh` check seen to fail with the rule removed.
3. **The editor:** MANAGE, EDIT's dialog style, as in the mock-up: description (32 characters, none of `<>'%`), from (a device, or an address or range inside the LAN), to (everything, or an address or range), send through (WAN or wgc1 to wgc5, never OpenVPN), on. DELETE, CANCEL, OK; OK stages the change. The warning for a rule that has a remote address is amber and names what stops being held.
4. **Documents and tests** as stage 1.

### Decisions for Andrew, before ID-755 stage 2 only

- A rule that sends one remote address of a pinned device out by the internet: refuse it, or allow it with the amber warning the mock-up shows. The mock-up shows the warning. The choice also decides whether the guard has to refuse it.
- Whether the widget counts ranges and remote rules as pins. The plan says no.
