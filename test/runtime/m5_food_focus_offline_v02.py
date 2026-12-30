"""Classify only synthetic or caller-supplied public foreground metadata.

No ADB, device access, logging of input or automatic actions. The caller checks
AVD, selected user, APK, keyguard and clean install independently.
"""
import re

APP = "com.example.noura.assistantm5dev"
HOME = frozenset({"com.google.android.apps.nexuslauncher", "com.android.launcher3",
                  "com.android.launcher"})
COMPONENT = r"([A-Za-z_][A-Za-z0-9_.]*)/[A-Za-z0-9_.$]+"


def classify(power, window, activities, target, unlocked):
    """Return a non-sensitive reason code. Missing or conflicting data blocks."""
    if target not in HOME and target != APP:
        return "BAD_TARGET"
    states = set(re.findall(r"(?m)^\s*mWakefulness\s*=\s*(\w+)\s*$", power))
    if states == {"Asleep"}:
        return "ASLEEP"
    if states != {"Awake"}:
        return "POWER_UNKNOWN"
    if unlocked is not True:
        return "LOCKED_OR_UNKNOWN"
    lines = re.findall(r"(?m)^\s*mCurrentFocus\s*=\s*([^\r\n]*)", window)
    if not lines:
        return "FOCUS_ABSENT"
    if len(lines) != 1:
        return "FOCUS_MULTIPLE"
    if lines[0].strip() == "null":
        return "FOCUS_NULL"
    item = re.fullmatch(r"Window\{[0-9a-fA-F]+\s+u0\s+" + COMPONENT +
                        r"(?:\s+[^}]*)?\}", lines[0].strip())
    if not item:
        return "FOCUS_UNRECOGNIZED"
    if item[1] != target:
        return "BUSY"
    resumed = re.findall(
        r"(?m)^\s*(?:topResumedActivity|mResumedActivity|ResumedActivity)"
        r"\s*[:=]\s*([^\r\n]+)", activities)
    if not resumed:
        return "RESUMED_ABSENT"
    for row in resumed:
        match = re.match(r"ActivityRecord\{[0-9a-fA-F]+\s+u0\s+" +
                         COMPONENT + r"(?=[\s}])", row)
        if not match or match[1] != target:
            return "RESUMED_MISMATCH"
    return "READY"


def self_test():
    home = "com.android.launcher3"
    window = "  mCurrentFocus=Window{abcd u0 " + home + "/.Launcher}"
    resumed = "  topResumedActivity=ActivityRecord{123 u0 " + home + "/.Launcher t2}"
    awake = "mWakefulness=Awake"
    asleep = "mWakefulness=Asleep"
    base = dict(power=awake, window=window, activities=resumed, target=home, unlocked=True)
    cases = [
        ("READY", {}),
        ("READY", dict(window=window.replace("=", " =  "),
                       activities=resumed.replace("topResumedActivity=", "mResumedActivity: "))),
        ("READY", dict(window=window.replace(home, APP),
                       activities=resumed.replace(home, APP), target=APP)),
        ("ASLEEP", dict(power=asleep)),
        ("POWER_UNKNOWN", dict(power=asleep + "\n" + awake)),
        ("POWER_UNKNOWN", dict(power="")),
        ("LOCKED_OR_UNKNOWN", dict(unlocked=False)),
        ("LOCKED_OR_UNKNOWN", dict(unlocked=None)),
        ("BAD_TARGET", dict(target="other.app")),
        ("FOCUS_NULL", dict(window="mCurrentFocus=null")),
        ("FOCUS_ABSENT", dict(window="")),
        ("FOCUS_MULTIPLE", dict(window=window + "\n" + window)),
        ("FOCUS_UNRECOGNIZED", dict(window=window.replace("u0", "u10"))),
        ("FOCUS_UNRECOGNIZED", dict(window="mCurrentFocus=Window{123 u0 StatusBar}")),
        ("BUSY", dict(window=window.replace(home, home + ".other"))),
        ("RESUMED_ABSENT", dict(activities="")),
        ("RESUMED_MISMATCH", dict(activities=resumed.replace(home, APP))),
        ("RESUMED_MISMATCH", dict(activities=resumed.replace("u0", "u10"))),
        ("RESUMED_MISMATCH", dict(activities=resumed + "\n" + resumed.replace(home, APP))),
    ]
    for i, (expected, changes) in enumerate(cases, 1):
        if classify(**{**base, **changes}) != expected:
            raise ValueError("Synthetic case %d failed" % i)
    print("PASS %d synthetic focus cases. No device operations." % len(cases))


if __name__ == "__main__":
    self_test()
