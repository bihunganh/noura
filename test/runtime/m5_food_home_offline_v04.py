"""No ADB or UI actions. Match resolved HOME to resumed activity, not a window title."""
import re

HOME_PACKAGES = {"com.google.android.apps.nexuslauncher", "com.android.launcher3",
                 "com.android.launcher"}


def component(name):
    m = re.fullmatch(r"([A-Za-z_][A-Za-z0-9_.]*)/([A-Za-z_.][A-Za-z0-9_.$]*)", name)
    if not m or m[1] not in HOME_PACKAGES:
        return None
    return m[1], m[1] + m[2] if m[2].startswith(".") else m[2]


def home_ready(classify, power, window, activities, resolved, unlocked):
    # Require a single normal focused component in the resolved launcher package
    # and an independently verified HOME activity. Never depend on equal titles.
    home = component(resolved)
    if not home or classify(power, window, activities, home[0], unlocked) != "READY":
        return False
    lines = re.findall(r"(?m)^\s*mCurrentFocus\s*=\s*([^\r\n]*)", window)
    if len(lines) != 1:
        return False
    focus = re.fullmatch(r"Window\{[a-fA-F0-9]+\s+u0\s+([^\s}]+)\}", lines[0].strip())
    if not focus or not component(focus[1]) or component(focus[1])[0] != home[0]:
        return False
    rows = re.findall(
        r"(?m)^\s*(?:topResumedActivity|mResumedActivity|ResumedActivity)"
        r"\s*[:=]\s*([^\r\n]+)", activities)
    if not rows:
        return False
    for row in rows:
        match = re.match(r"ActivityRecord\{[0-9a-fA-F]+\s+u0\s+([^\s}]+)", row)
        if not match or component(match[1]) != home:
            return False
    return True


def self_test(classify):
    pkg = "com.android.launcher3"
    home = pkg + "/.Launcher"
    full = pkg + "/" + pkg + ".Launcher"
    win = "mCurrentFocus=Window{abc u0 " + home + "}"
    act = "topResumedActivity=ActivityRecord{1 u0 " + full + " t1}"
    data = dict(power="mWakefulness=Awake", window=win, activities=act,
                resolved=home, unlocked=True)
    yes = [{}, dict(resolved=full), dict(window=win.replace(home, full)),
           dict(window=win.replace(".Launcher", "other.LauncherWindow"))]
    no = [dict(unlocked=False), dict(power="mWakefulness=Asleep"),
          dict(activities=act.replace(full, pkg + "/.Settings")),
          dict(activities=act.replace("u0", "u1")),
          dict(activities=""), dict(resolved="other.app/.Launcher"),
          dict(window=win.replace("u0", "u10")),
          dict(window=win.replace(home, "other.app/.Launcher")),
          dict(window=win.replace(home, "Application Not Responding: other")),
          dict(window=win.replace(home, "Application Error: other")),
          dict(window=win.replace(home, "NotificationShade")),
          dict(window=win.replace(home, home + " overlay")),
          dict(window=win + "\n" + win), dict(window="mCurrentFocus=null")]
    for expected, cases in [(True, yes), (False, no)]:
        for i, case in enumerate(cases):
            if home_ready(classify, **{**data, **case}) != expected:
                raise ValueError("Synthetic HOME case %d failed" % i)
    print("PASS %d synthetic HOME cases. No device operations." % (len(yes) + len(no)))


if __name__ == "__main__":
    import runpy
    from pathlib import Path

    helper = Path(__file__).with_name("m5_food_focus_offline_v02.py")
    self_test(runpy.run_path(str(helper))["classify"])
