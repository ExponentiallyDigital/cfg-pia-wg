# plan_devices-reservation-removal.md - offering to remove a reservation when a device leaves a tunnel (ID-811)

## The item as raised (Andrew, 2026-12-01, word for word)

ID-811 FIX: when a device is moved to the default connection, check for and prompt the user via a popup if they also want its manual DHCP IP address assignment removed, offer `HELP CANCEL OK` as button choices using house style (see ARCHITECTURE.md). Currently devices which were pinned to a tunnel, and then moved to the default connection, leave behind their static DHCP assignment.

## Decided with Andrew, 2026-12-03

- One popup listing every device the APPLY moves off a tunnel; CANCEL cancels the whole APPLY (Andrew).
- Claude's suggestion, agreed by Andrew: the popup comes whenever a device leaves a pin to a tunnel for anywhere that is not a tunnel pin, the default connection or Internet, since a reservation matters only to a pin (stock binds the pin to the address, ARCHITECTURE 6.8.9). A move from one tunnel to another keeps it.
- Each device has a tick box. Pre-ticked only for a reservation in exactly the form the app creates, `<MAC>IP>>` with no DNS and no name; one made in the router's web page usually has a name and starts unticked.
- OK applies the whole change and removes the ticked reservations; CANCEL cancels the APPLY; HELP opens README's DEVICES section. No popup when none of the devices leaving a tunnel holds a reservation.
- Removing a reservation is a change to the router, so it is logged to the app log and the router log, with the count and the devices.

## Reverses an earlier decision

`DeviceAssignmentService.apply` said reservations were never removed on unassign: removing one is as disruptive as adding one, and the device keeps the address until its lease renews. The removal now rides on the service calls a device move already makes (`restart_dnsmasq` and `restart_vpnc_dev_policy` on stock; `restart_dnsmasq` on Merlin when reservations change), and the device keeps its address until then, which is what the user asked for.
