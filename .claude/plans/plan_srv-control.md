# Plan: the router check's own control always asks about an unassigned address (ID-1336)

Where it stands is in its own lines in BACKLOG.md or CHANGELOG.md, not here.

Found on 2026-12-30, in the router check that a release asks for: 88 passed and `SRV-broken` failed with "it saw nothing wrong". `SRV-1` and `SRV-back`, which test what the app claims, passed.

## Root cause

`SRV-broken` takes out the guard's rule for the VPN servers' clients and the client routes in the default connection's table, and must then see a LAN device's reply go the wrong way. It asked about the first device in the router's neighbour list. When that device is assigned to a tunnel, its traffic goes by the guard's own table for that tunnel, which the control doesn't break and which can hold the client routes too.

Shown on the test router the same day, stock firmware, wgc5 the default connection (table 5), the device assigned to it (the guard's table 205), one run, everything put back:

| State | Assigned device's reply | Unassigned address's reply |
| --- | --- | --- |
| before | wgs1 | wgs1 |
| the rule out, table 5 without the client routes | wgs1 | wgc5 |
| table 205 without them as well | wgc5 | not asked |

The runs of builds 633 and 634 passed. Whether another device came first then, or table 205 lacked the routes, was not recorded.

## Where else

Can't apply elsewhere: the script's other controls break the path of the device they then ask about, and each was seen to fail in the same run (`GUARD-wiped`, `ENABLE-broken`, `ERRREPORT-off`).

## The fix

The control asks about a LAN address that no rule names. `SRV-1` and `SRV-back` still ask about the first device, as they did.
