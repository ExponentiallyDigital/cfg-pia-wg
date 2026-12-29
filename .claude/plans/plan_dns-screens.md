# Plan: the three DNS screens, wording and consistency (ID-786 to ID-791)

What the three DNS screens say, how they say it, and why. Written 2026-11-30 from a day of mock-ups with Andrew. The design is in the mock-up file [dns-screens/dns-screens-mockup.html](dns-screens/dns-screens-mockup.html), which holds both a read of his stock router and an invented scenario. Status lives in each item's `Now:` line in BACKLOG.md, not here.

## 1. Why

Andrew's outcome is DNS that is encrypted, so that nobody except the resolvers sees his lookups. Reading his router, he found two screens saying different things about the same lookups: ROUTER DNS OPTIONS said "not encrypted" and ROUTER DNS ROUTING said "encrypted to PIA". Both were true in different senses, and neither said who could read the names. The work makes the screens say the same thing, in plain words, and shows only what each screen is for: DNS SETTINGS is where you set things, DNS PATHS and DNS STATUS report.

## 2. What was measured, on stock, 2026-11-30

- The router's own programs ask the first nameserver in `/etc/resolv.conf`, which is the DNS Server setting, with plain DNS. Stubby, which does DNS-over-TLS, is last. A direct `nslookup` on the router answered from 1.1.1.2, not 127.0.1.1 (ID-774 measured the same on 2026-11-29). Devices use DNS-over-TLS through dnsmasq and stubby.
- Traffic the router makes itself to an address no rule covers leaves by the internet connection, not the default tunnel: `ip route get 94.140.14.14` was `via ... dev eth0`.
- The carrier rules (1010 and 1011, `iif lo`) send the router's own traffic to the DNS Server addresses into the chosen tunnel's guard table, or refuse it when that tunnel is down. Stubby's connections to 1.1.1.2 and 1.0.0.2 on port 853 all left from wgc5's address. Because uncovered router traffic goes by eth0, that can only be the carrier rule. So the carrier setting carries the DNS-over-TLS the router makes for devices, as well as the router's own lookups. The carrier was not switched during this measurement.
- The wgc5 watchdog's DoH server (94.140.14.14) is reached by the internet connection, because no tunnel lists that address. The wgc1 watchdog's DoH server is 1.1.1.2, which the carrier rule sends through wgc5.
- A device assigned to the plain internet still sends its lookups to the router, so a leak test on it shows the router's resolver, not its provider's. DNS ROUTING lists a line only for devices with a redirect, which are those assigned to a tunnel, so a device assigned to the internet appears nowhere on the screen today.
- The slots note on DNS ROUTING said each watchdog's test lookup goes through its own slot. That came from ID-610 and is now wrong.

## 3. Decisions (Andrew, 2026-11-30)

- The names: ROUTER DNS OPTIONS is DNS SETTINGS, ROUTER DNS ROUTING is DNS PATHS, ROUTER RESOLVER STATUS is DNS STATUS (ID-788).
- Three tags say who can see the names: **encrypted** (only the resolver), **plain, inside the tunnel** (PIA and the resolver) and **plain, over the internet** (your internet provider and the resolver). "encrypted to PIA" becomes "plain, inside the tunnel", in the existing grey neutral tag and not amber, because it is how the firmware works and not something to fix. "not encrypted" becomes "plain, over the internet", amber as now, because choosing a tunnel fixes it. "encrypted (DoT)" and "encrypted (DoH)" stay.
- Devices are "assigned", not "pinned", and a slot is a "tunnel", on DNS PATHS.
- The card "where your router's lookups go" is removed from DNS SETTINGS. A lead sentence points to DNS PATHS, and its name is a tappable link.
- DNS PATHS runs: YOUR DEVICES' LOOKUPS, THE TUNNELS' DNS SERVERS, THE WATCHDOGS' LOOKUPS, THE ROUTER'S OWN LOOKUPS, then the evidence. Users care about their devices first and the router last.
- Explanation text is the house teal at 12 on DNS PATHS and DNS STATUS, which only report. DNS SETTINGS keeps grey help text at 12, as the rest of the app does. The config and log boxes stay at 11.
- A resolver is always its hostname with the address in parentheses. When no hostname is known it is the address alone, with no parentheses.
- The two programs have one name everywhere, with the program in parentheses: "the router's DNS (dnsmasq)" and "the router's encrypted forwarder (stubby, 127.0.1.1)".
- The key's two-line note ("First tag: the path a lookup takes." and "Second tag: who can read it.") may be removed if Andrew doesn't like it on the real screen.
- Reviewing the screens at phone width is left until after the build.

## 4. DNS SETTINGS

- Opens with a lead sentence in DNS PATHS's lead style (white 13, with the teal rule): "To see where DNS lookups go, and who can see them, open DNS PATHS." DNS PATHS is a teal underlined link that opens it on the same router connection, and back returns here. Unsaved edits stay.
- Cards, in order: RESOLVER, PROTECTION (was PROTECTIONS), ENCRYPTION, then WHAT CARRIES THE ROUTER'S LOOKUPS (was WHO CARRIES THE ROUTER'S LOOKUPS), then CANCEL and SAVE.
- RESOLVER gains a boxed teal line under its note, the hostname with the addresses in parentheses.
- The ENCRYPTION card's hostname help reads "The router checks this to ensure that it is talking to the real resolver." Your internet provider's DNS is called "plain, over the internet" in the drop-down, its note and its confirmation, in the words of the key.
- ENCRYPTION's help reads "Encrypts your devices' lookups to the resolver. The router's own lookups use plain DNS on this router." This is true of stock. On Merlin the router's own lookups go through dnsmasq and stubby, so it shows "Encrypts lookups to the resolver." (section 10).
- WHAT CARRIES THE ROUTER'S LOOKUPS (decided 2026-11-30; "own" is dropped because the setting carries more than the router's own) is explained by "Lookups the router sends to the resolver: its own, eg. set the clock or check for firmware updates, and your devices' DNS-over-TLS." "The firmware's choice" is "Let the router choose", and the amber note reads "If the chosen tunnel is down, DNS lookups through it are refused. The tunnel itself can still be rebuilt."
- The heading stays fixed when the screen scrolls (ID-787).
- The DNS menu's description of this screen no longer says it shows where lookups go: it says it sets the resolver, the encryption, the protection and what carries the router's own lookups, and that saving is paid and looking is free.

### The carrier card's wording

The measurement in section 2 says the carrier setting also carries the DNS-over-TLS the router makes for devices, so the card could not say only "the router's own lookups". Andrew chose the wording in section 4 on 2026-11-30: one sentence for both, and the heading without "own". The other options were a second sentence under the old heading, and a vaguer heading.

The first measurement never switched the carrier, so it was repeated with it switched. On 2026-11-30 (build 602), with the carrier moved from wgc5 to wgc3 and back, the rules at 1010 followed it, `ip route get 1.1.1.2` followed it, and the new DNS-over-TLS connections left from the new tunnel's address: the claim holds. It is TESTING.md's DNS-7. The rest of this paragraph is how it was done. Claude runs it, with the emulator or over SSH, as Andrew asked on 2026-11-30: set the carrier to a different tunnel in the app, read where `ip route get 1.1.1.2` goes and which address stubby's connections to port 853 leave from (they should be that tunnel's address), then put the carrier back. TESTING.md gets a hand test for it, and `router_dns_screen_test.dart` a test that the devices' line carries the same tunnel tag as the carrier, so the two screens cannot disagree.

## 5. DNS PATHS

- First line, a lead sentence built from the three groups: "Your devices' and the router's own lookups go through a tunnel. Some watchdogs' lookups use a tunnel, and some use your internet connection." The other cases are "All lookups go through a tunnel.", "No lookups go through a tunnel." and the assigned-only line as now.
- Then "read hh:mm:ss", then a key headed WHO CAN SEE THE NAMES: a box in the style of the lookup lines, each row the real tag and who sees the names, then the two-line note.
- YOUR DEVICES' LOOKUPS: a line for each tunnel with devices assigned, naming them (for example "Devices assigned to wgc1:pia-uk → the router's DNS (dnsmasq) → dns.quad9.net (9.9.9.9)", "Devices: invented-dev-3"); a new line for devices assigned to the plain internet, naming them, with the note "Their other traffic leaves by your internet connection." and tagged with the path their lookups really take, which is the carrier tunnel today; and "All other devices". The old head "Everything else" is gone, and "→ dnsmasq → stubby" is "→ the router's DNS (dnsmasq)".
- THE TUNNELS' DNS SERVERS: one line for each set of addresses, the hostname first, the tunnels that use it, and the tag "shared by N" or "1 tunnel". The out-of-date sentence about watchdogs is removed.
- THE WATCHDOGS' LOOKUPS opens "A watchdog with its own DNS server reaches it via your internet connection unless a tunnel carries that address, so it can rebuild a down tunnel."
- THE ROUTER'S OWN LOOKUPS opens "Lookups made by the router itself eg. set the clock or check for firmware updates." Its lines name the resolver, the hostname first. Its notes say "DNS Server setting" with no "ordinary DNS".

## 6. DNS STATUS

- Opens with a lead sentence in the same style, "The router is answering DNS lookups." (the existing advice text when it is not), then "read hh:mm:ss" in the same place as on DNS PATHS.
- The live check is a box: "Live check: looks up example.com through the router's own resolvers, security.cloudflare-dns.com (1.1.1.2, 1.0.0.2), the way your devices do." in teal, with the names and addresses in white; a row each for "The router's DNS (dnsmasq)" and "The router's encrypted forwarder (stubby)".
- The files follow under FILES BEHIND YOUR DEVICES' LOOKUPS, so the heading no longer repeats DNS PATHS's. Their notes use the same two names.

## 7. Where the work reaches

- Code: `lib/dns_options.dart` (`describeDnsPath` and its eight test uses go), `lib/screens/dns_options_screen.dart`, `lib/screens/dns_screen.dart` (the menu), `lib/screens/router_dns_screen.dart`, `lib/router_dns.dart` (the tags, the first sentence, the new line, the names), `lib/dns_wording.dart`, `lib/app_colors.dart`.
- Tests: `test/screens/dns_options_screen_test.dart`, `test/screens/router_dns_screen_test.dart`, `test/unit/dns_options_test.dart`, `test/unit/router_dns_golden_test.dart`, `test/release/readme_screenshots_test.dart`.
- The old names are in about thirty tracked files, among them README.md, ROUTER-DNS.md, ARCHITECTURE.md, CONTEXT.md, SECURITY-REPORT.md, the paywall text and the public posts. CHANGELOG.md and the plans' dated logs keep them, as history.
- "The firmware's choice" is only in the DNS SETTINGS screen, README.md and TESTING.md.
- ARCHITECTURE.md section 13 and CONTEXT.md section 4.1 need to say DNS PATHS and DNS STATUS take teal explanations.

## 8. Order of work

1. ID-788, the names: the others use them.
2. ID-787, the heading that scrolls away: small, and in the screen ID-786 rewrites.
3. ID-789, the consistency: colour, size, hostnames, the two program names and DNS STATUS's shape, which ID-786's lines build on.
4. ID-786, the wording, the removed card, the link and the new line: the largest.
5. ID-783, the uninstall limit.
6. ID-791 and ID-782 in one pass, once the screens are final: the images of the three DNS screens, and the Play screenshots that disagree about tunnels and device names. They are drawn from one set of data, so the README, the Play Store and the App Store show the same thing, and none is drawn twice (Andrew, 2026-11-30).

ID-790 was the check on Merlin. It was done from the records on 2026-12-29 (section 10), and ID-1306 fixes what it found.

## 9. Mock-up

[dns-screens/dns-screens-mockup.html](dns-screens/dns-screens-mockup.html) is version 29 of the page shown to Andrew. It has the three screens side by side and a button for the invented scenario (a device assigned to the plain internet, with the carrier set to the internet connection). Device names in it are invented. Every colour and size was read from `lib/`, and its spacing, switches and top bar are approximate.

## 10. The wording on Merlin, read 2026-12-29 (ID-790, ID-1306)

The English strings of the three screens were read against what was measured on Merlin 388.13_0 in November 2026 (ARCHITECTURE 6.10, ROUTER-DNS.md) and Merlin's source. No Merlin router was loaded. ENCRYPTION's help holds: Merlin already shows its own line, "Encrypts lookups to the resolver." Four lines don't hold:

1. **DNS STATUS, the live check** (`dnsAsDevices`): "the way your devices do." With a tunnel as the default connection, a device's lookup is rewritten to that tunnel's DNS server and never reaches the router's resolver (2026-11-20). It holds for devices that aren't assigned when the default is the internet. `router_dns_screen.dart` shows it on both firmwares.
2. **DNS STATUS, `/etc/resolv.conf`** (`dnsRoleResolvConf`): "your DNS Server setting, then the router's encrypted forwarder (stubby) when DNS-over-TLS is on." On the router measured, the file named `127.0.0.1`, so the router's programs ask dnsmasq. `_role` in `router_dns.dart` has no Merlin branch for it. Merlin's setting "Use local caching DNS server as system resolver" (`dns_local_cache`) decides that, as `_localCacheLine` in the same file already allows for, so the line follows what was read rather than the firmware alone.
3. **DNS PATHS, the redirects** (`dnsRedirectsRoleMerlin`): "Lookups to the router from each device..." The rewrite has no destination, so a device's port 53 lookups to any server are redirected (2026-11-22, ID-661).
4. **DNS SETTINGS, WHAT CARRIES** (`dnsCarrierNote`): "and your devices' DNS-over-TLS." With a tunnel as the default, devices don't use the router's resolver, so this holds only when the default is the internet.

Also seen, and included in ID-1306 by Andrew on 2026-12-29:

- The line for assigned devices on DNS PATHS goes "the router's DNS (dnsmasq)" on both firmwares, though the lookup is redirected before dnsmasq sees it. It is the wording agreed on 2026-11-30 (section 5).
- On Merlin the "All other devices" line names its server by address alone (`_everyoneLine`), where section 3 says a resolver is its hostname with the address in parentheses.

### The approved wording (Andrew, 2026-12-29)

One version of each line for Merlin, true whether the default connection is a tunnel or the internet. Stock keeps its wording for lines 1 to 4.

1. **DNS STATUS, the live check:** "Live check: looks up example.com through the router's own resolvers, dns.quad9.net (9.9.9.9). Devices that use a tunnel ask that tunnel's DNS server instead." The resolvers are the ones read, as now.
2. **DNS STATUS, `/etc/resolv.conf`:** "Where the router's own lookups go: to the router's DNS (dnsmasq), set up by the files above." when the file holds `127.0.0.1`, and "Where the router's own lookups go: to these servers." when it holds others.
3. **DNS PATHS, the redirects:** "Plain DNS lookups from each device VPN Director sends to a tunnel. Whichever server the device asks, they go to that tunnel's first DNS server."
4. **DNS SETTINGS, WHAT CARRIES:** "Lookups the router sends to the resolver: its own, eg. set the clock or check for firmware updates, and those of devices that don't use a tunnel."
5. **DNS PATHS, assigned devices, both firmwares:** "Devices assigned to wgc1:pia-uk → dns.quad9.net (9.9.9.9)", without "the router's DNS (dnsmasq)". This replaces the form agreed on 2026-11-30 (section 5).
6. **DNS PATHS, all other devices, Merlin with a tunnel as the default:** "All other devices → dns.quad9.net (9.9.9.9)", the server's name first, as on the other lines.

Lines 1 to 4 need translating into the other 11 languages. Andrew approved those in advance on 2026-12-29, so they are read back against the English and go in without another question. Changes 5 and 6 need none.

### Where else (ID-1306)

- Andrew's answer: yes, search the app's other screens and the README, and fix what is found in this build (2026-12-29). New wording is shown to him before the commit.

The cause is a sentence written from what stock does and shown on both firmwares. Every English string that names the firmware, a restart, the guard, a schedule or the web interface was read, and where each is used. Three didn't hold on Merlin, by ARCHITECTURE 6.10:

| Where | It said | On Merlin |
| --- | --- | --- |
| README 5.4.3 | Changing the default connection restarts every tunnel | VPN Director's rules are applied without restarting a tunnel. The app's own warning is shown on stock only already |
| SETTINGS, UNINSTALL's question | A pinned device reaches the internet whenever its tunnel is down | Merlin's own kill switch, when it is on, holds it while the tunnel is down, though not once it is switched off, nor behind a whole-network rule on a higher slot (6.10, KS-wgc1-stopped). The new line names all three conditions |
| README, the UNINSTALL paragraph | The same | The same |

DEVICES' note "fail-closed guard missing" is left as it is: it says a device can get out while its tunnel is down, which on Merlin is so in the cases above.

**The new wording, approved by Andrew on 2026-12-29.** It is in the build, in every language.

1. README 5.4.3, the box: "On stock, changing it restarts **every** tunnel on the router, so anything using a VPN drops for up to a minute. On Merlin it restarts none. Assigning _individual_ devices restarts nothing on either."
2. SETTINGS, UNINSTALL's question, on Merlin only: "Devices pinned to a tunnel keep their pin but lose the app's guard. Whenever their tunnel is down, they can reach the internet another way: through the default connection, or your internet connection with no VPN. Merlin's own kill switch prevents that only while it's on, the tunnel hasn't been switched off, and no tunnel in a higher-numbered slot is the default connection."
3. README, the UNINSTALL paragraph, one sentence added: "On Merlin, its own kill switch prevents that only while it's on, the tunnel hasn't been switched off, and no tunnel in a higher-numbered slot is the default connection."
4. DNS STATUS on Merlin, only when the router's DNS servers couldn't be read: approved line 1 without the servers. "Live check: looks up example.com through the router's own resolvers. Devices that use a tunnel ask that tunnel's DNS server instead."

**The translations** of this item, ID-1273 and ID-1283 were read back row by row against the English on 2026-12-29, by Claude, who also wrote them. Two faults were found and put right: ten languages had a word for "slot" that the app doesn't use, and the Japanese live check broke when no server was read, which is why line 4 is a sentence of its own. An earlier draft of line 2 named only the switched-off case.

### How it is built (ID-1306)

1. **Strings.** New ones for Merlin beside stock's in `lib/l10n/app_en.arb` and the 11 other languages, five in all since line 2 has two forms. Stock's strings aren't touched.
2. **Line 1:** `DnsCheck` in `lib/router_dns.dart` carries which ending to use, from the `DnsWording` that `loadResolverStatus` already has, and `_check` in `lib/screens/router_dns_screen.dart` shows it. The sentence is on the screen only: COPY leaves it out today, and still does.
3. **Line 2:** `_role` in `lib/router_dns.dart` is given the file's contents, not only its path.
4. **Line 3:** `dnsRedirectsRoleMerlin` is used on Merlin alone, so its own text changes.
5. **Line 4:** `_carrierCard` in `lib/screens/dns_options_screen.dart`, by firmware, as the line under it already is.
6. **Change 5:** `_pinnedLines`, on both firmwares. **Change 6:** `_everyoneLine`, through `resolverText`.
7. **Tests.** The routing examples in `test/fixtures/dns_golden/` that name an assigned device are written again (`UPDATE_DNS_GOLDENS=1`) and their differences read line by line: nothing but these changes may differ. `router_dns_test.dart` and `router_dns_screen_test.dart` hold the old assigned-device line too. New tests cover each line on Merlin and stock's unchanged one, and line 2 with `127.0.0.1` and with other servers. `dns_options_screen_test.dart` still says Merlin isn't measured (ID-790), which is put right.
8. **Documents.** README's DNS SETTINGS bullet says the carrier takes "the DNS-over-TLS it sends for your devices", which has the same fault as line 4 on Merlin. Andrew approved a second sentence after it on 2026-12-29, with its translations in advance, for all 12 READMEs: "On Merlin, that means only devices that don't use a tunnel, because the others ask their tunnel's DNS server." The first sentence stays, as it is right for stock. ARCHITECTURE and ROUTER-DNS.md already say what Merlin does.
9. **Pictures.** `06.05-router-dns-routing.png` shows the assigned-device line and will be out of date. It is named in the report and not redrawn unless Andrew says so.
