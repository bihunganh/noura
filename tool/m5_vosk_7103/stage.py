"""Stage a disposable 7103 source tree without modifying app flags or the pinned APKs."""
from pathlib import Path
import hashlib
import json
import shutil
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / "tool/m5_vosk_7103"
DEPS = ROOT / "build/m5-vosk-checked-7102"
HASHES = {
    "vosk-android-0.3.75.aar": "ab2f8b91ac8051561aa325546b35fed9a68b36b8121bac5c6fb927525c4adfad",
    "jna-5.18.1.aar": "7f053e3ec99e14dd71259c82c1c8a02738d64a13c31226b2acc170f3060951e0",
    "vosk-model-small-vn-0.4.zip": "efe5c8494212110471a79befc48c79da679e5b1fc52a4ffb500222ff86d622e5",
}


def sha(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def require(ok):
    if not ok:
        raise RuntimeError("Probe input or variant mismatch")


def stage():
    require(len(sys.argv) == 2 and sys.argv[1].isdigit() and len(sys.argv[1]) <= 3)
    out = ROOT / "build" / ("v7103_" + sys.argv[1])
    require(out.resolve().parent == ROOT / "build" and not out.exists())
    for file, pin in HASHES.items():
        require(sha(DEPS / file) == pin)
    require(sha(ROOT / "android/app/build.gradle.kts") in {
        "d96b3956cda9110d78397cfdba0ece42c8b7152cddeac98ff7a9ae2660f3a570",
        "6b0abe242df4d6f0f281a9c78bde55c478fc825e7d8fbe2fee5ab0a696901236",
        "8281a6c921f64606089b46d82424a6f435c31a88147bc420b21c2909eb5d2f1b",
    })
    out.mkdir()
    for name in ("pubspec.yaml", "pubspec.lock", "android/settings.gradle.kts",
                 "android/gradle.properties", "android/build.gradle.kts",
                 "android/gradle/wrapper/gradle-wrapper.properties"):
        (out / name).parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(ROOT / name, out / name)
    for folder in ("lib", "assets", "android/app/src"):
        shutil.copytree(ROOT / folder, out / folder, ignore=shutil.ignore_patterns(
            ".env*", "*.jks", "*.keystore", "GeneratedPluginRegistrant.java"))
    sdk = [s for s in (ROOT / "android/local.properties").read_text().splitlines()
           if s.startswith(("sdk.dir=", "flutter.sdk="))]
    require(len(sdk) == 2)
    (out / "android/local.properties").write_text("\n".join(sdk) + "\n")
    app = out / "android/app"
    native = app / "src/main/kotlin/com/example/noura/NouraSpeechBridge.kt"
    shutil.copyfile(TOOL / native.name, native)
    script = (ROOT / "android/app/build.gradle.kts").read_text(encoding="utf8")
    for before, after in [
        ('if (voiceCheck) 7101', 'if (voiceCheck) 7103'),
        ('".m5speechcheck"', '".m5voskfood"'),
        ('"NOURA Mic Check"', '"NOURA Vosk Food"'),
        ('minSdk = if (progressCandidate) 28 else flutter.minSdkVersion', 'minSdk = 33'),
    ]:
        require(script.count(before) == 1)
        script = script.replace(before, after)
    script += """
require(voiceCheck && assistantDevelopment && !foodPilotEntry)
android.defaultConfig.ndk.abiFilters.add("arm64-v8a")
dependencies {
    add("debugImplementation", files("libs/vosk-android-0.3.75.aar", "libs/jna-5.18.1.aar"))
}
"""
    (app / "build.gradle.kts").write_text(script, encoding="utf8")
    (app / "libs").mkdir()
    for file in HASHES:
        if file.endswith(".aar"):
            shutil.copyfile(DEPS / file, app / "libs" / file)
    model = app / "src/main/assets/vn04"
    with zipfile.ZipFile(DEPS / "vosk-model-small-vn-0.4.zip") as archive:
        for info in archive.infolist():
            if info.is_dir():
                continue
            require(info.filename.startswith("vosk-model-small-vn-0.4/"))
            dest = model / info.filename.split("/", 1)[1]
            require(dest.resolve().is_relative_to(model.resolve()))
            dest.parent.mkdir(exist_ok=True, parents=True)
            with dest.open("xb") as f:
                f.write(archive.read(info))
    require(any(model.rglob("final.mdl")))
    entry = out / "lib/main_m5_voice_check.dart"
    code = entry.read_text(encoding="utf8")
    code = code.replace("NOURA · Kiểm tra giọng nói", "NOURA · Vosk 7103")
    code = code.replace("Kiểm tra tiếng Việt trên máy", "Thử giọng nói · Một món")
    code = code.replace("Chỉ dùng câu thử. Không đăng nhập, không gửi dữ liệu và không ghi nhật ký.",
                        "Bấm lại sau khi cấp quyền. Đợi dấu mic rồi nói liền câu trong 10 giây. Kiểm tra kỹ vì từ vựng giới hạn có thể nhận sai. Không ghi nhật ký.")
    code = code.replace("Thêm 150 gram cơm gạo trắng vào bữa 2 hôm nay",
                        "Thêm 150 gram cơm gạo trắng nấu chín vào bữa 2 hôm nay")
    entry.write_text(code, encoding="utf8")
    files = {p.relative_to(out).as_posix(): sha(p) for p in out.rglob("*") if p.is_file()}
    (out / "inputs.json").write_text(json.dumps(files, indent=2), encoding="utf8")
    print(out.name, len(files), sha(out / "inputs.json"))


if __name__ == "__main__":
    stage()
