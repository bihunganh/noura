"""Offline, side-effect-free decision over sanitized Android dialog observations.

The caller verifies the AVD and application pins, keyguard, user, resumed
home, Android window ownership and current focused window separately. Never
infer a dialog from punctuation or a button label alone.
"""


def decide(*, ready, active_home, unlocked, single_window, same_window,
           focus, system_dialog, wait_actions, already_waited):
    if not all(v is True for v in (active_home, unlocked, single_window, same_window)):
        return "HOLD_STATE"
    if ready is True and focus == "HOME" and system_dialog is False and wait_actions == ():
        return "HOME"
    if ready is not False or focus != "ANDROID_ANR" or system_dialog is not True:
        return "HOLD_WINDOW"
    if already_waited is not False:
        return "HOLD_REPEATED_ANR"
    if len(wait_actions) != 1:
        return "HOLD_COUNT"
    resource, label, enabled, clickable = wait_actions[0]
    if resource != "android:id/aerr_wait" or label not in {"Wait", "Chờ", "Đợi"}:
        return "HOLD_ACTION"
    if enabled is not True or clickable is not True:
        return "HOLD_DISABLED"
    return "WAIT_ONCE"


def self_test():
    button = ("android:id/aerr_wait", "Wait", True, True)
    sample = dict(ready=False, active_home=True, unlocked=True,
                  single_window=True, same_window=True, focus="ANDROID_ANR",
                  system_dialog=True, wait_actions=(button,), already_waited=False)
    tests = [
        ("WAIT_ONCE", {}),
        ("HOME", dict(ready=True, focus="HOME", system_dialog=False, wait_actions=())),
        ("HOLD_WINDOW", dict(focus="UNKNOWN")),
        ("HOLD_WINDOW", dict(focus="CRASH")),
        ("HOLD_WINDOW", dict(focus="PERMISSION")),
        ("HOLD_WINDOW", dict(ready=True)),
        ("HOLD_WINDOW", dict(system_dialog=False)),
        ("HOLD_REPEATED_ANR", dict(already_waited=True)),
        ("HOLD_COUNT", dict(wait_actions=())),
        ("HOLD_COUNT", dict(wait_actions=(button, button))),
        ("HOLD_ACTION", dict(wait_actions=(("android:id/aerr_close", "Wait", True, True),))),
        ("HOLD_ACTION", dict(wait_actions=((button[0], "Close app", True, True),))),
        ("HOLD_DISABLED", dict(wait_actions=((button[0], "Wait", False, True),))),
        ("HOLD_DISABLED", dict(wait_actions=((button[0], "Wait", True, False),))),
    ]
    for k in ("active_home", "unlocked", "single_window", "same_window"):
        tests.append(("HOLD_STATE", {k: False}))
    for i, (expected, change) in enumerate(tests, 1):
        if decide(**{**sample, **change}) != expected:
            raise ValueError("Synthetic case %d failed" % i)
    print("PASS %d synthetic dialog cases; no device actions." % len(tests))


if __name__ == "__main__":
    self_test()
