"""Verify the stored offline lab, without opening an app, emulator or database."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
NAME = "docs/m5/M5_FOOD_RECOVERY_LAB_20261214"


def require(value, label):
    if not value:
        raise ValueError(label)


def evidence(suffix=""):
    return json.loads((ROOT / (NAME + suffix + ".json")).read_text(encoding="utf8"))


def digest(path):
    resolved = (ROOT / path).resolve()
    require(resolved.is_relative_to(ROOT), "outside workspace")
    with resolved.open("rb") as src:
        return hashlib.file_digest(src, "sha256").hexdigest()


def main():
    manifest = evidence("_INDEX")
    for p, h in manifest["files"].items():
        require(digest(p) == h, p)
    lab, back = evidence(), evidence("_RETURN")
    require(lab["synthetic_only"] and lab["dev_requests"] == 0 and lab["stopped"]
            and lab["complete"] and lab["ui_receipt_verified"] and len(set(lab["checks"])) == 7,
            "receipt")
    require(lab["tested_apk"] == digest("build/m5-receipt-lab/local-only.apk"), "lab APK")
    require(lab["dev_apk_preserved"] == back["dev_sha"] ==
            digest("build/m5-qa-7015/NOURA-M1-M5-7015-DEV.apk"), "7015")
    require(back["test_package_removed"] and back["no_forward"] and
            back["review_visible"] and lab["forward_removed"], "return")
    for p, h in lab["inputs"].items():
        require(digest(p) == h, p)
    workout = evidence("_WORKOUT")
    require(workout["synthetic_only"] and workout["dev_calls"] == 0 and
            workout["complete"] and workout["stopped"] and len(set(workout["checks"])) == 28,
            "workout")
    photo = evidence("_MEDIA")
    require(photo["stopped"] and photo["checks"] == 24 and photo["hosted_calls"] == 0
            and photo["source"] == digest(photo["script"]), "photo")
    for file, count in (("edge-photo", 29), ("node-photo", 145)):
        data = (ROOT / ("build/m5-receipt-lab/" + file + ".tap")).read_text(encoding="utf8")
        for check in [f"# pass {count}", f"# tests {count}", "# fail 0", "# skipped 0",
                      "# cancelled 0"]:
            require(check in data.splitlines(), file)
    require(set(manifest["qa"]) == {"format", "analyze", "test", "web"}, "QA stages")
    for name, stage in manifest["qa"].items():
        require(stage["name"] == name and stage["exit_code"] == 0 and
                stage["sha256"] == digest("build/m5-lab-7015-qa/" + name + ".log"), name)
    print("Android receipt, local deletion, media and Flutter QA evidence matched.")


if __name__ == "__main__":
    main()
