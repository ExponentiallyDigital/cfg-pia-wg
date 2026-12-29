# Plan: a DNS diagram for the quick start's step 9 (ID-1317)

Where it stands is ID-1317's own lines in BACKLOG.md or CHANGELOG.md, not here.

Andrew asked on 2026-12-29 for a simple diagram that makes it obvious that several DNS settings and servers are involved: the router's DNS and the programs that do it, the devices' DNS and the tunnels' DNS. It uses the wgc5 and wgc1 example of the quick start's first diagram, and the names the app and the quick start use. He approves it before it goes into `QUICKSTART.md`, and then it is translated for the other eleven.

## Draft 17

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 124, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["DNS LOOKUP<br/>who is asking?"]
  Q --> AW5["YOUR DEVICES<br/>(pinned)"]
  Q --> AW1["TABLET<br/>(pinned)"]
  Q --> ADH["THE<br/>WATCHDOGS"]
  Q --> AS["NEW DEVICES,<br/>THE ROUTER"]
  AW5 --> W5["wgc5: Melbourne<br/>(default connection)<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["DoH<br/>server<br/>Cloudflare"]
  AS --> S["RESOLVER<br/>(encryption on)<br/>Cloudflare"]
  W5 -.-> WD(["set in<br/>WATCHDOG"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["set in<br/>DNS SETTINGS"])

  classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
  classDef wgc5 fill:#1A1D2E,stroke:#BBDC17,color:#BBDC17
  classDef wgc1 fill:#1A1D2E,stroke:#19D7F9,color:#19D7F9
  classDef resolver fill:#1A1D2E,stroke:#FD55AC,color:#C8C8C8
  classDef doh fill:#1A1D2E,stroke:#699CFC,color:#C8C8C8
  classDef watchdog fill:#1A1D2E,stroke:#699CFC,color:#699CFC
  classDef dns fill:#1A1D2E,stroke:#FD55AC,color:#FD55AC
  class Q step
  class S resolver
  class W5 wgc5
  class W1 wgc1
  class DH doh
  class WD watchdog
  class DS dns
  classDef askW5 fill:#BBDC17,stroke:#BBDC17,color:#1A1D2E
  class AW5 askW5
  classDef askW1 fill:#19D7F9,stroke:#19D7F9,color:#1A1D2E
  class AW1 askW1
  classDef askDH fill:#699CFC,stroke:#699CFC,color:#1A1D2E
  class ADH askDH
  classDef askS fill:#FD55AC,stroke:#FD55AC,color:#1A1D2E
  class AS askS
  linkStyle 0 stroke:#809710,stroke-width:2px
  linkStyle 1 stroke:#059CB7,stroke-width:2px
  linkStyle 2 stroke:#4A7FE0,stroke-width:2px
  linkStyle 3 stroke:#FD41A2,stroke-width:2px
  linkStyle 4 stroke:#809710,stroke-width:2px
  linkStyle 5 stroke:#059CB7,stroke-width:2px
  linkStyle 6 stroke:#4A7FE0,stroke-width:2px
  linkStyle 7 stroke:#FD41A2,stroke-width:2px
  linkStyle 8 stroke:#809710,stroke-width:2px
  linkStyle 9 stroke:#059CB7,stroke-width:2px
  linkStyle 10 stroke:#4A7FE0,stroke-width:2px
  linkStyle 11 stroke:#FD41A2,stroke-width:2px
```

*Who is asking decides which DNS servers answer (stock firmware: on Merlin, new devices use wgc5).*

## What it rests on

ROUTER-DNS.md, sections 2 and 3. It shows stock firmware with ENCRYPTION on, which is how the router ships:

- A pinned device's lookups go to its slot's DNS servers through its tunnel, on both firmwares.
- A device that isn't pinned asks the router. dnsmasq takes the lookup and stubby sends it on encrypted, to the DoT Server List, which RESOLVER sets.
- The router's own programs use the DNS Server setting, which RESOLVER also sets. On stock they go through neither dnsmasq nor stubby.
- A watchdog looks up PIA and the mail server itself, over encrypted DNS, using the DoH server chosen on the WATCHDOG form: Cloudflare unless another is picked (ROUTER-DNS.md section 3, `lib/router_watchdog.dart`). If that server doesn't answer, or none is set, it uses ordinary DNS, which the diagram leaves out.
- The names in the boxes: a VPN's DNS servers are Quad9 by default (`kDefaultDns`, `lib/session_controller.dart`), and the watchdog's DoH server is Cloudflare by default (`kDefaultDohResolver`, `lib/router_watchdog.dart`). RESOLVER has no default in the app, so its Cloudflare is an example, the one README's router DNS setup suggests.

It isn't so on Merlin when a tunnel is the default connection: a device that isn't pinned then uses that tunnel's DNS servers. With ENCRYPTION off, the same happens on stock. The caption says the first. The second is left out, since the app recommends ENCRYPTION on, and the RESOLVER box says it is on.

## Log

- 2026-12-29: three versions drawn and measured. The first had a box for the router's DNS and was too wide for a phone. The second sent the router's own lookups through dnsmasq and stubby, which is wrong on stock.
- 2026-12-29, Andrew on draft 1: it splits one idea into two diagrams, so think again; say in parentheses that it shows stock; and the region's name, WATCHDOG and DNS SETTINGS in the app's colours, with the rest of the text in the standard colour.
- 2026-12-29: draft 2 starts from one box. Text of two colours in one box needs HTML labels, which GitHub cut short on an Android tablet (ID-503) and `mermaid_svg_labels_test.dart` refuses, so each menu name has a box of its own. dnsmasq and stubby are left out.
- 2026-12-29, Andrew on draft 2: make it vertical, since a phone has more height than width. Draft 3 stacks the three rows in one frame, with a frame inside for each screen. At a phone's width its text is as large as in the first diagram.
- 2026-12-29: the arrows are given a light colour, since GitHub's light theme draws them dark and the frames are dark too.
- 2026-12-29, Andrew on draft 3: he doesn't like it. Draft 2 was perfect, except that it should be vertical.
- 2026-12-29: draft 4 is draft 2 word for word, with longer arrows so that the three branches step down the page: 360 wide and 513 tall, where draft 2 is 512 by 292. The PC's Mermaid is version 12, whose default layout ignores arrow length and spacing, so the diagram asks for the classic one (`"layout": "dagre"`). The sizes given for drafts 1 to 3 were measured without it.
- 2026-12-29, Andrew on draft 4: he likes it; make it easier to follow by how the boxes and lines are drawn, with no detail taken out.
- 2026-12-29: draft 5 has draft 4's words and arrows. 4,860 arrangements were drawn and scored for straight lines, crossings, space round each line and reading order. Each path has its own colour, dotted lines lead to the settings, and the two screens are rounded and level. The slots' own colours are too pale on GitHub's white page (1.6 and 1.7 to 1), so the lines are darker shades of them, 3.3 to 1 on white and 5.7 or more on the dark page.
- 2026-12-29, Andrew on draft 5: he likes it, with wgc5, wgc1 and RESOLVER stepping down the page and to the right. Draft 6 is that: only the arrow lengths differ, and it is 416 wide and 568 tall. Drafts 4 and 5 are taken out of this file.
- 2026-12-29, Andrew: does it account for the default connection, which changes things? Only for a device that isn't pinned. On stock with ENCRYPTION on it doesn't change who answers (measured 2026-11-29, ROUTER-DNS.md section 2). With ENCRYPTION off, or on Merlin, it does. The caption named only Merlin, and now names both.
- 2026-12-29, Andrew: the caption is too long and complex, so put it in the diagram without changing its look or losing any detail. Draft 7 marks wgc5 as the default connection and puts the exception in the RESOLVER box, with no new box or line. The caption is one sentence. It is 445 wide and 629 tall.
- 2026-12-29, Andrew: can the text in a box have different colours? Yes, by a style rule (`themeCSS`), since SVG text is drawn a line and a word at a time, so HTML labels aren't needed. Draft 8 has "(default connection)" in the standard grey and "wgc5" in the RESOLVER box in lime. Seen on this PC only: a page that ignores the rule shows draft 7. The rule picks the fourth word of the second line, so each translation needs its own number, and each is read back by colour.
- 2026-12-29, Andrew on draft 8: the text in each box was still one colour, so his viewer ignores the style rule. He wants "(default connection)" in white, and RESOLVER to show ENCRYPTION on, which we recommend. A frame's title can't be used either: Mermaid drew it black whatever colour it was given. Draft 9 draws the wgc5 box as a lime frame round two borderless boxes, one lime and one white, since a box's own colour is what his viewer has shown. The exception for ENCRYPTION off is taken out, and Merlin's is in the caption. 2,376 arrangements were drawn, and this one is 459 wide and 584 tall.
- 2026-12-29, Andrew on draft 9: it is badly shaped, so go back to the previous look; keep encryption on, in lower case; and the watchdog's own DNS is missing. Draft 10 has draft 8's single wgc5 box, all in lime, and "(encryption on)". A fourth path leads from THE WATCHDOGS to "DoH server (Cloudflare)", set in WATCHDOG, in WATCHDOG's blue. White inside the wgc5 box is dropped, since it needed the two boxes of draft 9. The fourth box fits between wgc1 and RESOLVER, and the diagram is 453 wide and 666 tall.
- 2026-12-29, Andrew on draft 10: the app's default is Quad9, not Cloudflare; if one box names its DNS service, the others should too, though it might be confusing; and "YOUR DEVICES" is too close to the boxes above and below it. The code has two defaults, Quad9 for a VPN and Cloudflare for the watchdog, so draft 11 names the service in all four boxes. The rows are further apart, which moves wgc5 down 12 and doubles the space above and below the tight labels, from 6 to 12. It is 453 wide and 808 tall, and without the names it would be 747 tall.
- 2026-12-29, Andrew on draft 11, with a picture of it in his viewer: still not enough space between DNS LOOKUP, "YOUR DEVICES" and wgc5; move wgc1 down slightly and the DoH box up slightly. Draft 12 has 27 above and below that label, where draft 11 had 12. wgc1 is 36 lower and DoH 12 higher; RESOLVER is 96 higher as a result. It is 481 wide and 761 tall. In a first search of 1,800 layouts with longer arrows, 1,545 drew WATCHDOG and DNS SETTINGS out of line; with every arrow 10 or shorter, all 1,155 drew them level.
- 2026-12-29, Andrew on draft 12, with a picture of it: it is too long and the boxes aren't consistently spaced; success is a visually appealing image. The length came from the four "set in" labels, which needed a band of their own, and earlier searches never asked for equal gaps between boxes. Draft 13 says "set in" inside the WATCHDOG and DNS SETTINGS boxes and has four labels fewer. Each box is 14 below the one before, and the sideways steps are 100, 98 and 100. It is 478 wide and 597 tall, where draft 12 was 481 by 761.
- 2026-12-29, Andrew on draft 13, with a picture of it: better, but there is too much gap after the four labels attached to DNS LOOKUP. Mermaid puts a label halfway along its arrow, so a longer arrow has a bigger gap. In draft 14 each label is a box of its own with no border or fill, one row above the box it leads to, in its path's colour. Its size is 454 by 681, where draft 13 was 478 by 597. Labels beside the boxes rather than between them came out 637 wide, too wide for a phone. Mermaid's newer text shape would be a little shorter, but whether GitHub draws it wasn't confirmed, so it isn't used.
- 2026-12-29, Andrew on draft 14: worse. Use four boxes in place of the four labels, in different colours that contrast well and stand out, all on the same horizontal plane. Draft 15 has them, each filled with its path's bright colour, with dark text. Two forms, since he asked only for those four to be level: A keeps the staircase below them (561 by 597), and B has the answers level too (587 by 361), with no long arrows. Both are wider than draft 13 (478), so their text is smaller on a phone. `minNodeWidth` lets a box shrink to its text; without it both are over 660 wide.
- 2026-12-29, Andrew on draft 15: he likes B, the level one; rotate it 90 degrees so that it fits better on a phone. Turned as it was, it is wider (683), as the boxes are wider than they are tall. Draft 16 runs left to right with its text on shorter lines and the same words: 518 by 390, where B was 587 by 361, so its text is 10.5px on a phone where B's was 9.3px. The two "set in" boxes have rounded corners in place of round ends, which saves width. A is dropped.
- 2026-12-29, Andrew on draft 16: he preferred draft 15's B, with its bottom four boxes the same size. Read as wgc5, wgc1, the DoH server and RESOLVER. Draft 17 is B with those four the same width and height, from the same words on three lines each and `minNodeWidth`, which also makes the four coloured boxes above them equal. It is 681 by 361, where B was 587 by 361, so its text is 8.0px on a phone where B's was 9.3px. Blank lines to fill a box don't work: `&nbsp;` is printed as text, and a real one is dropped. "(default)" in place of "(default connection)" would make it 617 wide.
- 2026-12-29, Andrew on draft 17: "Insert that between bullets 8 and 9". It is in `QUICKSTART.md` there, word for word, and in the other eleven quick starts, each with a `minNodeWidth` that fits its own words, so its lower four boxes are equal. No text falls outside a box in any of them. The translations wait for Andrew's approval.
- 2026-12-29, Andrew: add above the diagram "DNS traffic doesn't 'follow' your device traffic, it goes separately, and below is a recommended set up.", and analyse it critically, to introduce the idea that DNS isn't just traffic that follows your other traffic. Found: "goes separately" isn't true of a pinned device, whose lookups go through its slot's tunnel with the rest (ROUTER-DNS.md section 2), and DNS isn't explained. What is always true is that lookups have their own servers and settings; only some have their own route. The English quick start has: "**DNS doesn't just follow your other traffic.** Before a device can open a website, it looks up the site's address. That lookup has its own servers, its own settings and, sometimes, its own route. Below is a recommended setup." The other eleven wait for Andrew's yes to that wording.
- 2026-12-29, Andrew on that wording: "excellent, replace the full stop with a colon." Read as the last one, so it ends "Below is a recommended setup:". It is in the other eleven too, and those wait for his approval.
- 2026-12-29, Andrew: the first diagram now looks odd, so give it a similar colour scheme. YOUR DEVICES, NEW DEVICES and TABLET are filled in the colours they have in the second diagram (lime, pink, cyan) with dark text, and each line matches the box it starts from. Its words, size and layout are unchanged, in the twelve quick starts.

## Back-translations

In the order of the boxes, then the caption. Button and screen names are the app's own.

- Arabic: DNS query, who asks? Your devices (assigned). The tablet (assigned). Every watchdog. The new devices, the router. (the default connection). DoH server. DNS resolver (encryption on). Set in: the watchdog; DNS settings. "Who asks is what decides which DNS servers answer (the manufacturer's fixed firmware: on Merlin, new devices use wgc5)."
- German: DNS query, who is asking? Your devices (assigned). Tablet (assigned). The watchdogs. New devices, the router. (default connection). DoH server. DNS resolver (encryption on). Set in: WATCHDOG; DNS SETTINGS. "Who asks decides which DNS servers answer (factory firmware: under Merlin, new devices use wgc5)."
- Spanish: DNS query, who is asking? Your devices (assigned). Tablet (assigned). The watchdogs. New devices, the router. (default). DoH server. Name server (encrypted). Set in: WATCHDOG; DNS SETTINGS. "Who asks decides which DNS servers respond (factory firmware: with Merlin, new devices use wgc5)."
- French: DNS request, who is asking? Your devices (assigned). Tablet (assigned). The watchdogs. New devices, the router. (default). DoH server. DNS resolver (encryption enabled). Set in: WATCHDOG; DNS SETTINGS. "The one who asks determines which DNS servers respond (factory firmware: under Merlin, new devices use wgc5)."
- Italian: DNS request, who is making it? Your devices (assigned). Tablet (assigned). The watchdogs. New devices, the router. (default). DoH server. Resolver (encryption active). Set in: WATCHDOG; DNS SETTINGS. "Who makes the request decides which DNS servers respond (factory firmware: on Merlin new devices use wgc5)."
- Japanese: DNS query, who is the sender? Your devices (assigned). Tablet (assigned). Watchdog. New devices, router. (default connection). DoH server. Resolver (encryption on). Where it is set: watchdog; DNS settings. "Which DNS server responds depends on the sender of the query (for stock firmware; on Merlin, new devices use wgc5)."
- Dutch: DNS request, who is asking? Your devices (assigned). Tablet (assigned). The watchdogs. New devices, the router. (default connection). DoH server. DNS resolver (encryption on). Set in: WATCHDOG; DNS SETTINGS. "Who makes the request determines which DNS servers answer (factory firmware: on Merlin new devices use wgc5)."
- Portuguese: DNS query, who is asking? Your devices (assigned). Tablet (assigned). The watchdogs. New devices, the router. (default connection). DoH server. Resolver (encryption enabled). Set in: WATCHDOG; DNS SETTINGS. "Who asks decides which DNS servers respond (factory firmware: on Merlin, new devices use wgc5)."
- Russian: DNS request, who is asking? Your devices (assigned). Tablet (assigned). All watchdogs. New devices, router. (default). DoH server. Resolver (with encryption). Set in the section: WATCHDOG; DNS SETTINGS. "Which DNS servers answer depends on who is asking (factory firmware: on Merlin new devices use wgc5)."
- Simplified Chinese: DNS query, who is querying? Your devices (assigned). Tablet (assigned). Each watchdog. New devices, router. (default connection). DoH server. Resolver (encryption is on). Where it is set: watchdog; DNS settings. "Which DNS servers answer depends on who is querying (original firmware; on Merlin, new devices use wgc5)."
- Traditional Chinese: the same as Simplified Chinese, in Traditional characters and Taiwan's words for "default connection", "server", "settings" and "firmware".

The text above the diagram, from "DNS doesn't just follow your other traffic" on:

- Arabic: DNS doesn't simply follow the rest of your data traffic. Before any device can open a website, it queries the site's address. This query has its own servers, its own settings, and sometimes its own path. Below is a recommended setup:
- German: DNS doesn't simply follow your other data traffic. Before a device can open a website, it queries the website's address. This query has its own servers, its own settings and sometimes also its own path. Here is a recommended setup:
- Spanish: DNS doesn't just follow the rest of your traffic. Before a device can open a website, it queries the site's address. That query has its own servers, its own settings and, sometimes, its own route. A recommended configuration is shown below:
- French: DNS doesn't simply follow the rest of your traffic. Before it can open a website, a device asks for the site's address. This request has its own servers, its own settings and, sometimes, its own path. Here is a recommended configuration:
- Italian: DNS doesn't simply follow the rest of your traffic. Before it can open a website, a device asks for the site's address. This request has its own servers, its own settings and, sometimes, its own route. Here is a recommended configuration:
- Japanese: DNS doesn't necessarily take the same route as other traffic. Before opening a website, a device asks for that site's address. This inquiry (query) has dedicated servers and dedicated settings, and its route can also be separate. The recommended setup is as follows:
- Dutch: DNS doesn't just follow your other traffic. Before a device can open a website, it requests that website's address. That request has its own servers, its own settings and sometimes its own route. Below is a recommended setup:
- Portuguese: DNS doesn't simply follow the rest of your traffic. Before opening a site, the device queries that site's address. That query has its own servers, its own settings and, sometimes, its own path. See a recommended configuration below:
- Russian: DNS doesn't simply follow the rest of your traffic. Before opening a site, a device requests its address. This request has its own servers, its own settings and sometimes its own route. A recommended setup is shown below:
- Simplified Chinese: DNS doesn't just go along with your other traffic. Before opening a website, a device first queries that site's address. This query has its own servers, its own settings, and sometimes its own path. The following is the recommended setup:
- Traditional Chinese: the same as Simplified Chinese.

## ID-1322: "DNS" on the wrong side in the Arabic diagram

### Root cause

Mermaid draws each line of a label as left-to-right text. A line of Arabic followed by an English word is then set out in the wrong order: the reader, who starts from the right, meets "DNS" first. Seen on 2026-12-29 by drawing `QUICKSTART.ar.md` and looking at it.

### Where else

Andrew's answer: "Approved: search the Arabic guides for the same "DNS" fault." Every diagram in every Markdown file was read, 46 in all. Only the second diagram of `QUICKSTART.ar.md` has such labels, three of them: "DNS lookup", "DNS resolver" and "DNS settings". `README.ar.md` has no diagram, and the other languages read from left to right.

### Fix proposed

Put the invisible marks for right-to-left text (U+2067 and U+2069) round those three labels. Drawn and looked at on 2026-12-29: "DNS" is on the correct side, and nothing else moves. Writing the English word first looks the same, but the words are then in the wrong order for anyone who copies them or has them read aloud.
