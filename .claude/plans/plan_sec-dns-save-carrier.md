# Plan: a DNS save keeps the router's lookups in their tunnel (ID-918)

Where the item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. This is finding F-01 of the security review of December 2026. Stock only. Merlin runs its guard from its own service hook after `restart_wan_dns`, so by reading it isn't affected; that hasn't been run.

## Why

DNS > DNS SETTINGS lets the user pick a tunnel to carry the router's own lookups. README 5.6 says that if that tunnel is down they are refused and not sent over the internet. On stock the guard does this with two rules for each of the router's DNS servers, at priorities 1010 and 1011 (ID-753). It takes the list of servers from `wan0_dns`, and only `restart_wan_dns` updates that.

So what happens when a save changes the server?

- **The carrier is left as it was.** `_stockGuardRun` in `lib/dns_options.dart` returns nothing unless a carrier was chosen in the same save, so the guard isn't run. There is no rule for the new server.
- **The carrier is chosen in the same save.** The guard runs, but on the line before the services, so it reads the old servers and makes the rules for those.

Either way the save reports success and lookups to the new server leave by the internet connection until something else runs the guard.

## Measured (stock 3.0.0.4.388, 2026-12-19)

- Carrier unchanged: one lookup sent three packets to the new server on the internet connection, and none to the control address.
- Carrier chosen in the same save, with the app's own command: the guard ran, its rules named the old pair, and again three packets left.
- The same command with the guard's line moved to straight after `service "restart_wan_dns 0"`: the rules named the new server and its route was the tunnel, within the second. One run, on an idle router.

Inferred, not counted: lookups from devices that aren't pinned take the same route, because the router's resolver sends them to the same address.

## Design

1. In `dnsApplyCommand`, on stock, run the guard straight after `restart_wan_dns` on every save that runs it, and after the carrier file is written on a save that doesn't. Drop the `carrier != null` condition. Removing that alone isn't enough; the order matters too.
2. `service` hands work to a queue (CONTEXT.md section 1), so wait for `wan0_dns` to change before running the guard, for at most 10 seconds. With "your ISP's DNS" the new value isn't known in advance, so wait for any change, then run the guard whatever happened.
3. Read the result back. For each address in `wan0_dns`, look for its 1010 and 1011 rules, and print `@@CARRIER ok` or `@@CARRIER missing N`. The app must not report a saved carrier from the command having run.
4. `dnsRestoreCommand` already runs the guard after the services. Give it the same wait and the same read-back, from one shared piece of shell.

There is still up to a second between the new server taking effect and the guard running. To close it, the guard could be run first with the old and new addresses together through `GUARD_CARRIER_ADDRS`, which it already accepts, then again after the service. Not tried yet. Try it, and keep it only if the packet count is zero through the whole save.

## The two log lines

- App log: `DNS SETTINGS: the router's lookups to <n> server(s) are kept in <tunnel>`, or a red `DNS SETTINGS: <n> of the router's DNS servers have no rule keeping them in <tunnel>`.
- Router log: the same words, after the existing `saving ...` line.

## Tests

- `test/unit/dns_options_test.dart` asserts today's gap (`reason: 'no carrier, no guard run'`). Change it to assert that the guard follows `restart_wan_dns` on stock, with and without a carrier, and that Merlin's command is unchanged.
- A behaviour test runs the command's shell against stand-ins for `nvram` and `service`, where `wan0_dns` changes a second late, and expects the guard to see the new value.
- `scripts/check-claims.sh` gains `DNS-save` and `DNS-save-carrier`: save a spare server both ways, count packets to it on the internet connection around one lookup, and put the settings back. Use a counting rule for a control address too, so that a zero is known to mean something. **It has to be seen to fail**, with the new guard run taken out of the command.

## Not covered

- Pinned devices: their lookups are redirected into their own tunnel and weren't affected. Known: ARCHITECTURE 6.8 and the `VPN_FUSION` checks in `check-claims.sh`.

## Not known yet

- Whether a busy router can keep `wan0_dns` unchanged for longer than 10 seconds.
- Whether an unpinned device's lookup is seen to leave the same way. Count it while building the check.

## Log

- 2026-12-19: plan written from the review's measurements. Nothing built.
