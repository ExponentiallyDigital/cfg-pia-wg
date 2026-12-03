# plan_devices-stock-list.md - DEVICES on stock: which devices are on, and the mesh node (ID-807)

## The item as raised (Andrew, 2026-12-01, word for word)

ID-807 BUG: on stock the DEVICE list is incorrect, on Merlin it is correct. On stock, devices are not sorted by status with online devices shown first then offline devices shown second, instead several devices are shown which are offline. Several devices which had been connected are showing "connect this device once to assign it". This is a regression bug from when this function was last altered on Merlin - it previously worked correctly on stock but now doesn't on Merlin. Occasionally an AI Mesh node can briefly appear in the device list showing as DHCP (see `./claude/testing/screenshots/Screenshot_20261201-184830.png` which shows the AI Mesh node "RT-EFGH" in the DEVICES list). On stock, after some time and when devices have been active on the LAN, then they do correctly show their status but some online devices are showing as offline and many offline devices show "connect this device once to assign it" when they had previously been showing their IP address - all devices that show "connect this device once to assign it" do not show an IP address (in the ASUS Android app, all devices are correctly displayed as offline or online, unfortunately the ASUS WebUI only shows online devices and does not show offline devices). This bug was caused by the Merlin change to which router cache files are read, how, and in what sequence; review recent changes to this function from CHANGELOG and make sure that you retain the current method as Merlin specific and implement this fix as stock specific: the two firmwares manage reporting of devices differently. See untracked files `./claude/testing/screenshots/Screenshot_20261201-131332.png` (app screenshot) and `Screenshot_20261201-132128.png` (ASUS app screenshot) and `Screenshot_20261201-132151.png` (ASUS app screenshot).

Andrew's clarification, 2026-12-03: the device list works on Merlin and not on stock; "now doesn't on Merlin" was meant as "now doesn't on stock".

## Measured on stock 3.0.0.4.388_24386, 2026-12-03, about 1.5 hours after a reboot

Device names and addresses below are invented; the counts and shapes are as read.

- `/tmp/nmp_cache.js`: 8 devices, all `isOnline: "1"`, all from `networkmapd`. It left out the tablet and a phone, both on: the tablet's neighbour entry REACHABLE and the phone's STALE, both with a DHCP lease, both on 5 GHz.
- `/jffs/nmp_cl_json.js`: 21 devices, 10 with `online: 1`, the tablet and the phone among them. Its records carry no address (`ip: null`; its keys are `conn_ts, is_wireless, mac, name, online, os_type, sdn_idx, type, vendor, vendorclass, wireless`).
- `/tmp/clientlist.json`, the AiMesh client list: `{<router MAC>: {"2G": {<MAC>: {"ip", "rssi"}}, "5G": {...}, "wired_mac": {<MAC>: {"ip"}}}}`, rewritten as clients change. It held exactly the 10 devices the inventory counted as on, each with its address, and the count held over 25 seconds of samples.
- The ASUS app (Andrew's screenshots of 2026-12-01 13:21) lists the same online devices with addresses, the AiMesh node apart as a node, and every offline device by MAC with no address.
- The AiMesh node: in `cfg_relist` (`<MAC>MAC>MAC>time`, paired nodes, kept while the node is off), and in the inventory as type 24, `online: 0`; not in `cfg_device_list`, which then held only the router.

## The cause

ID-715 (build 592) made a device the cache doesn't list read as off, whenever the cache lists any device. On Merlin the cache lists every device. On stock it leaves out devices that are on, so they read as off. And with no address in the inventory, an offline device without a reservation has only the cache's last-seen address, which stock's cache doesn't keep after a reboot: that matches the ASUS app, which shows no address either.

## The fix, stock only

- `buildDeviceList` takes stock's AiMesh client list and `cfg_relist`. When the list names devices, a device is on when it is in the list or the cache says it is on, at the list's address, and off otherwise, so ID-715's departed device stays off. Paired nodes are left out, on or off.
- Merlin's callers pass neither, so its list is built exactly as before. `kDeviceSourcesCommand` reads `3rd-party` and uses the two reads on stock only.
- The callers: DEVICES on stock (`DeviceAssignmentService.read`), the widget (`WidgetStatusService.read`, reads appended last so an older key still reads), and `parseDeviceSources` (names for DNS PATHS, DELETE and DISABLE).

Not covered: how quickly `clientlist.json` drops a device that leaves was not watched; the cache's `isOnline` still counts.
