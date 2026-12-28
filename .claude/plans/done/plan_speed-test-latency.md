# Plan: is the speed test's latency and jitter valid (ID-737)

Moved word for word from BACKLOG.md on 2026-11-28, where the item was longer than the two sentences a work item line may have (CHANGE-PROCESS.md section 3):

measure and decide if the test speed function is correctly calculating latency and jitter. Should it also use a 90 percentile calculation, like up and download use? On 2026-11-28, speed test within the app reported 429 Mbps down, 54 Mbps up, Latency: 79 ms, Jitter: 124 ms. From a browser speed.cloudflare.com reported 256/36, and Latency 71.1 ms (60.6 ms down, 61.9 ms up) with Jitter 64.1 ms (22.6 ms down, 21 ms up). Ookla speed test reported 305/41.5 with 3 ms jitter and 52 ms ping latency. Understandably speed testing is affected by conditions outside the control of the app, but we need to confirm the numbers it calculates are valid. All measurements for this work item were taken from Tablet using PIA NZ as the exit node (Auckland).

## Result, 2026-11-28 (ID-737)

What was measured, with no request sent to Cloudflare's speed service, whose limit had been reached:

- The app's calculation is as Cloudflare's own test works it out: the median of the probes' time to the first byte after the one that opens the connection, and the mean difference between consecutive probes. Checked against the code and by tests.
- Two WAN runs on the router over the NBN, 20 probes' worth of data each (first dropped): every third probe took 1.3 to 5.3 seconds and the others about 50 ms. Run 1, in ms: 53, 1863, 50, 47, 1279, 48, 47, 2188, 44, 50. The median came out right at about 50 ms; the jitter, the mean difference between neighbours, came out about 1.5 seconds. Run 2 had the same pattern.
- The same curl pattern against another Cloudflare endpoint (`1.1.1.1/cdn-cgi/trace`), 12 requests in one curl: one connection opened, 11 reused, each 12 to 19 ms, jitter about 1 ms. So curl on the router does not reconnect or stall by itself, and the spikes belong to the probes to the speed service. Whether they are a reconnection, with its handshake on a slow CPU, or the service itself could not be told apart without probing the speed service.

Decision:

- Latency stays a median. A high percentile suits a speed, where it reports the best second; for a latency it would report the worst request.
- Jitter stays the mean difference between consecutive probes, as Cloudflare's test reports it, now from 20 probes and not 10 so one odd probe counts for less.
- Each probe's time is its time to the first byte less the time curl spent before sending (`time_pretransfer`), which is the connection set-up when curl had to open one and nothing when it reused one. The first probe line is dropped whatever it reads as.
- If the spikes survive that on a real test, they are the service's and not set-up, and the next step is to decide what to do about a probe that is an outlier; that needs a real test, which waits for Cloudflare's limit to clear.
- The browser and Ookla figures in the item are not comparable like for like: Cloudflare's page reports loaded and unloaded latency and jitter separately, and Ookla's server is nearer and its jitter is worked out differently.

## The real test, 2026-11-28 (ID-746)

One real test, run by the app's own command on the router. The router's own internet connection was refused (HTTP 429, from my earlier runs), wgc5 was accepted. Output kept in `.claude/testing/measurements/2026-11-28_speed-tests/2026-11-28_speed-test_wgc5.txt`.

- Result: 525 Mbps down, 56 Mbps up, median latency 51 ms.
- The set-up time of every probe after the first was 0.0001 s. So the probes of 4.3 and 5.3 seconds, and the two of 0.21 and 0.32 seconds, were not connections being opened: ID-737's guess that taking the set-up time off would remove the spikes was wrong. They are requests that stalled, whatever the cause, in the path or in the service.
- With the stalls in, the jitter was 827 ms. 16 of the 20 probes were steady, at 40 to 75 ms.

Decision, which replaces the last item of the 2026-11-28 decision above:

- A probe that takes over three times the median is a stall. It is counted and shown ("Stalled probes: 4 of 20 took over 3x the median") and left out of the jitter, which is the mean difference between consecutive steady probes. The same test now reads latency 51 ms, jitter 10.6 ms and 4 stalled.
- Why three times the median, and not a fixed number of milliseconds: it follows the path, so a 300 ms satellite link and a 12 ms fibre link are each judged against themselves.
- Why show the count, and not drop the probes silently: a path whose requests stall for seconds is something a person running this test would want to know, and the figure would otherwise look better than the line is.
- What is still not known is why they stall. The router's own connection and a tunnel both showed it (the WAN runs of ID-737 stalled every third probe), so it is not only the PIA path. A test of the same probes from a device at a different place would say whether it is the service.

## ID-749: a baseline from pings, planned 2026-11-29

Andrew's plan, with five tunnels (wgc5 Melbourne, wgc4 Silicon Valley, wgc3 London, wgc2 Perth, wgc1 Auckland): measure latency and jitter from the router's command line to each tunnel's end point, and use that as the baseline for the Cloudflare results.

1. Per tunnel, three layers: ping to the end point over the WAN, ping to the tunnel's inside gateway with `ping -I wgcN`, and the Cloudflare probes through the tunnel. Cloudflare's median should be at least the tunnel ping plus a few ms; below it, the Cloudflare figure is wrong. Pings never touch Cloudflare, so there is no 90 minute limit: 100 pings at 0.2 s spacing each. If a server drops ICMP, that tunnel has no end point layer.
2. Compare, and decide the rule from the data (a low percentile or the minimum for latency, jitter over steady probes only).
3. Build: the change in `tunnel_status.dart`, tests on the captured data, and a tunnel ping line on each NETWORK tunnel card (Andrew, 2026-11-29), with README, TESTING and the screenshot of NETWORK updated.
4. One real Cloudflare run per tunnel afterwards, spaced for the limit.

## ID-749: the cause found and fixed, 2026-11-29

Measured on the router through all five tunnels (`.claude/testing/measurements/2026-11-28_speed-tests/2026-11-29_tunnel-ping-baseline.txt`, `2026-11-29_cloudflare-probe-server-timing.txt` and `2026-11-29_speed-test_wgc1.txt`).

- The pings, 50 each, on the end point over the WAN and on the tunnel's inside gateway through the tunnel, had jitter of 1.3 to 2.4 ms and no stalls on any of the five. wgc1 Auckland 45 ms, wgc2 Perth 54, wgc3 London 262, wgc4 Silicon Valley 223, wgc5 Melbourne 10 to 12.
- Cloudflare's probes read 77, 84, 296, 262 and 41 ms, with a jitter of 281, 94, 14, 13 and 24 ms. Every response carries `Server-Timing: cfSpeedEdge;dur=3, cfSpeedWorker;dur=19`, the time Cloudflare spent on the request, and that time is inside the request's own. It was 13 to 30 ms on a good probe and 200 to 800 ms on the stalls: the stalls ID-737 and ID-746 looked for were Cloudflare's worker, not the path and not the connection.
- Less that time the probes read 48, 56, 268, 229 and 14 ms with a jitter of 1.8, 1.7, 3.9, 1.7 and 1.0 ms, within 2 to 6 ms of the pings. Cloudflare's own test takes the same time off.
- So the router's 53 ms against wgc5's 43 ms was not a path difference, and wgc3's 3.6 ms against wgc1's 26 ms jitter was how often Cloudflare's worker stalled, not how steady each path was.

Decision: the latency is each probe's time less its `Server-Timing`; the stall rule stays for a response with no timing. The tunnel ping, eight pings through the tunnel to the first address of its own /16 (answered on all five), is printed as a line on each tunnel's card as the baseline. Andrew asked for it on 2026-11-29.

