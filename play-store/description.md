PIA's WireGuard keys expire, often in the small hours, and the tunnel can look connected while passing nothing. On stock ASUS firmware, a tunnel that's down sends its devices out through your ISP, showing your real IP.

cfg-pia-wg keeps PIA's WireGuard tunnels up on your ASUS router, stock or Merlin firmware, from your phone. A watchdog on the router renews a dead tunnel with a fresh key from PIA, and a kill switch holds while it does: Merlin's own, or on stock, one the app builds.

Set up once, then forget it

The watchdog lives on your router, checks each tunnel at your chosen interval, and when a key rotates it fetches a new one, rebuilds the connection, and can email you to say it did. The VPN never missed a beat.

Devices, not slots

Router VPN clients are organised by slot. This app is organised by device, which is how you actually think about your network. Tap the TV, put it on a UK server. Tap the work laptop, send it straight to the internet. Tap the kids' tablet, put it on the local exit. See at a glance which device is on which VPN without touching a running tunnel. Rename a device while you're there, or take it off the internet altogether.

Pinned means pinned

A device pinned to a tunnel uses that tunnel or nothing. If the tunnel drops, expires or is being rebuilt, the device waits offline instead of slipping out unprotected. Stock ASUS firmware has no VPN kill switch, so this app builds one for IPv4. On Merlin, it also holds the device when you switch a tunnel off. IPv4 only, so turn IPv6 off; SECURE STARTUP covers boot pings.

Your DNS, set and seen

Choose the router's resolver, encryption and malware protection, and whether its own lookups use a tunnel. Then see where each device's lookups go, and who can read them: the resolver, PIA or your ISP.

Faster than what you have now

If you're on OpenVPN, your router's CPU is the bottleneck. On a 500 Mbps plan, the same mid-range hardware went from 136 Mbps under OpenVPN to 499 Mbps under WireGuard. That's the speed you're already paying your ISP for.

And a VPN on the router covers the whole network, including TVs and consoles that can't run a VPN app.

Everything else

▶ Fresh PIA config written straight into a router slot, fastest server in your region picked for you
▶ Tunnels verified with real traffic, not assumed
▶ Run more than the ASUS default of two VPNs at once
▶ Standalone .conf files for any WireGuard client, any router, free forever

No desktop. No laptop. No scripts. Tap a region, enter your PIA login, deploy.

What it costs

Looking is free. Slots, devices, DNS, status, logs: always visible, no unlock. Standalone config generation is free for everyone, forever.

Writing to your router is a one-time US$6.99. Less than a month of your VPN, and it never renews. No subscription. No tracking, no advertising ID, no in-app adverts. Works offline once bought and keeps working.

Built for people who read the privacy policy

Credentials and private keys stay in memory and are never logged; the app deletes its own copy of a config you share when you leave its screen. Screenshots blocked, app blanked in Recent Apps, keyboard learning off in every field. Router writes take a snapshot first and roll back if verification fails. The app keeps its router files in a folder of its own, and uninstall removes only what the app created.

Open source under GPL v3. Pinned dependencies, verifiable build provenance, automated security scanning on every release. Architecture and build steps are on GitHub. Audit it yourself.

You'll need

An active PIA subscription. An ASUS router with WireGuard client support and SSH enabled, stock or Merlin firmware. Standalone config generation works for any WireGuard-compatible router.

Not affiliated with, endorsed by or associated with Private Internet Access, WireGuard or ASUS. WireGuard® is a registered trademark of Jason A. Donenfeld. PIA and ASUS are trademarks of their respective owners.

© 2026 Andrew Newbury, Exponentially Digital