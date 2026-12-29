# Plan: the helper programs are offered after an unlock (ID-1290)

Where it stands is ID-1290's own lines in BACKLOG.md or CHANGELOG.md, not here.

## The fault

On stock firmware the app needs two helper programs on the router: jq for MANAGE and WATCHDOG, and mailsend-go for the watchdog's emails. It checks for them once, when MANAGE or WATCHDOG connects, and offers to install what is missing. While the app is locked it skips that check on purpose, and it never goes back to it. So someone who buys from a button on that screen carries on without the helpers.

Someone who opens WATCHDOG, taps CREATE/EDIT, buys, and has neither helper is told straight after paying that jq isn't installed and the watchdog can't be configured. Going by the code, leaving WATCHDOG and opening it again brings the offer, but nothing says so.

## Seen on 2026-12-29

The fault was read from the code on 2026-12-28. On 2026-12-29 it was reproduced by a throwaway test, which opened the real screens against a stand-in stock router, starting locked. It has not been seen on a real router.

| Case | What happened |
| --- | --- |
| WATCHDOG, both helpers missing, CREATE/EDIT, buy | No offer. The form opens with the note "/jffs/cfg-pia-wg/jq is not installed on the router — install jq before enabling." |
| WATCHDOG, only mailsend-go missing, CREATE/EDIT, buy | No offer, and nothing on the form says that it is missing |
| MANAGE, jq missing, CREATE, buy | No offer. CREATE carries on |
| WATCHDOG, unlocked from outside this screen, then CREATE/EDIT | The purchase screen opens, though the app is already unlocked |

The second is worse than the one that was reported. `lib/watchdog_dialog.dart` checks for jq and never for mailsend-go, so, going by the code, a watchdog could be saved with email alerts that can't be sent. TEST EMAIL would fail and the watchdog's log would say "Email FAILED", but someone who looked at neither would wait for alerts that never come.

## Root cause

- `_checkFirmware` in `lib/widgets/router_slots_screen.dart` passes a locked user without looking for the helpers. That is right and stays: nobody is asked to install something for a feature they can't use (`plan_revenuecat-implementation.md`).
- `_gated` in `lib/widgets/slot_modal.dart` runs the button's action as soon as the purchase succeeds. The check that was skipped is never made.
- All five locked buttons go through `_gated`: CREATE, ENABLE and EDIT in MANAGE, and CREATE/EDIT and ENABLE in WATCHDOG. So the fix belongs there and not on CREATE/EDIT alone.
- `_gated` also decides whether the app is locked when the button is drawn, not when it is tapped. This screen isn't redrawn when an unlock or a refund arrives from the store, so until something else redraws it a button can behave as it did before.

## Where else

- Andrew's answer: yes, search the other screens with a locked button, and fix what is found in this build (2026-12-29).

The cause is a check skipped while the app is locked and not made after the unlock. Every place the app reads the unlock was opened: DNS SETTINGS, DEVICES, SETTINGS, ABOUT, the main menu, `lib/app_shell.dart` and `lib/session_controller.dart`. None of them has it:

- DNS SETTINGS, DEVICES, SETTINGS and ABOUT decide when the button is tapped, and skip nothing while locked.
- The update of the router's scripts is skipped while locked, but an unlock already closes the connection, so that the next action checks and updates them (`setUnlocked`, ID-1177).

## How I would build it

1. **Move the offer out of the connect screen.** `_offerInstall`, and the notice that follows an earlier NOT NOW, go from `router_slots_screen.dart` to one shared place, `lib/widgets/helper_offer.dart`. Connecting and unlocking then use the same code, and the connect screen behaves as it does now.
2. **The slot list is told whether the helpers were checked.** `RouterSlotsScreen` passes `helpersChecked` to `SlotModal`: true when the check ran and passed, or on Merlin, which needs none. It is a required parameter, so a new caller can't leave it out. Three tests that open `SlotModal` themselves give it too: `test/widgets/slot_modal_test.dart`, `test/widgets/confirm_popups_fit_test.dart` and `test/release/readme_screenshots_test.dart`.
3. **`_gated` decides when the button is tapped,** in this order: the purchase screen if the app is locked, then the helper check if it hasn't been made, then the action. Once the check has passed it isn't made again on that screen, so someone who was unlocked from the start waits for nothing extra.
4. **After an install the router is asked again,** as connecting does now, and only then does the action run.
5. **The slot list shows that it is busy,** since the connect screen's spinner isn't on view once the list is. The check is a read, so it shows the plain spinner. The install changes the router, so it shows the "Applying" panel, which also blocks the back button. Both turn the buttons off, so a second tap can't start the action twice.
6. **Logging needs nothing new.** The installer already writes each step, success and failure to the app log and the router's log (`BinaryInstaller._log`).

What the user sees after buying:

| Then | Result |
| --- | --- |
| Both helpers are there | The action carries on, as now |
| Either is missing or out of date | The install or update pop-up, the same one as on connecting |
| INSTALL works | The action they tapped carries on |
| INSTALL fails | The error, once, and the slot list. Tapping the button again offers the install again |
| NOT NOW | The slot list, with nothing opened. Tapping again shows the notice that names what is missing, with its INSTALL button |
| The router can't be reached for the check | The error, and the slot list |

On connecting, NOT NOW goes to the main menu, because it used to leave the login form on the screen, which read as being asked to log in again (ID-252). Here the slot list is still there and still useful, and the person has just paid, so they stay on it (agreed by Andrew, 2026-12-29).

No new wording is needed, so nothing needs translating and no picture changes.

### Rejected

- **Only the CREATE/EDIT button.** It leaves the other four with the same fault.
- **Reconnecting the whole screen after a purchase.** It would lose the slot they had selected and the action they tapped.
- **Offering the install from the watchdog form.** The form would need to handle both programs, and MANAGE would still have the fault.

## How it is shown to work

New tests, each first seen to fail on today's code where it covers the fault:

- each of the five buttons, starting locked with the helpers missing: buy, and the offer appears before the action does
- only mailsend-go missing: WATCHDOG offers it, and MANAGE doesn't, since it sends no email
- an older jq is offered as an update
- INSTALL works: the action runs, once. INSTALL fails: one error, and the action doesn't run
- NOT NOW: the slot list is still there, the action hasn't run, and a second tap shows the notice
- the router can't be read: an error, and the action doesn't run
- unlocked from outside the screen: no purchase screen, and the offer still appears. A refund while the screen is open: the purchase screen appears
- helpers present when the app is unlocked: one check, no question, and the action runs
- already unlocked on connecting, or Merlin: no extra question and no extra command to the router
- still locked: no offer and no check, as now (LCK-2)

The existing tests of connecting, in `test/screens/router_screens_test.dart` and `test/widgets/router_slots_screen_test.dart`, pass unchanged, which shows that moving the code changed nothing they cover. The pop-ups that move stay `AppAlert`s (ID-1304), which `test/unit/app_alert_used_test.dart` checks.

TESTING.md: BUY-1 gains a step with jq moved out of the way first, as LCK-2 does. It needs a store build and a test purchase, so Andrew does it the next time he runs that group. The item doesn't wait for it.

## Not changed

- A locked user is still never told about the helpers.
- DISABLE and DELETE are free and don't ask for them.
- DEVICES and DNS SETTINGS don't use the helpers.

## Log

- 2026-12-29: reproduced, and this plan written. The throwaway test was deleted. Nothing is built.
- 2026-12-29: checked again against the code: `_gated` and its five buttons are as described.
- 2026-12-29: built. `test/widgets/helpers_after_unlock_test.dart` has 20 tests, and 17 of them failed with the check taken out. The existing tests of connecting passed unchanged.
