"""Validate and archive 7102 only. Uses local Android build tools. No ADB."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile
from stage import ROOT, DEPS, HASHES, sha, require

require(len(sys.argv) == 2 and sys.argv[1].isdigit())
base = ROOT / "build" / ("v7102_" + sys.argv[1])
app = base / "build/app/outputs/apk/debug/app-debug.apk"
sdk = Path("C:/Android/Sdk/build-tools/36.0.0")
os.environ["JAVA_HOME"] = "C:/Program Files/Android/Android Studio/jbr"
sig = subprocess.check_output([str(sdk / "apksigner.bat"), "verify", "--verbose", str(app)])
require(b"Verified using v2 scheme (APK Signature Scheme v2): true" in sig)
badging = subprocess.check_output([str(sdk / "aapt.exe"), "dump", "badging", str(app)])
package = "com.example.noura.m5voskcheck"
require(("package: name='" + package + "' versionCode='7102'").encode() in badging)
permissions = set(re.findall(rb"uses-permission[^:]*: name='([^']+)'", badging))
require(b'android.permission.RECORD_AUDIO' in permissions)
require(permissions <= {b'android.permission.RECORD_AUDIO',
                        (package + '.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION').encode()})
require(b"sdkVersion:'33'" in badging)
with zipfile.ZipFile(app) as bundle:
    require(not bundle.testzip())
    names = set(bundle.namelist())
    for lib in ("libflutter.so", "libvosk.so", "libjnidispatch.so"):
        require("lib/arm64-v8a/" + lib in names)
    # Flutter determines where the application can run. AGP also packages
    # secondary ABI libraries from the Android dependencies. Inventory them
    # explicitly and do not advertise those ABIs as supported.
    native = {s for s in names if s.startswith("lib/")}
    secondary = native - {s for s in native if s.startswith("lib/arm64-v8a/")}
    expected = {"lib/" + abi + "/" + lib for abi in ("x86_64", "armeabi-v7a")
                for lib in ("libjnidispatch.so", "libvosk.so", "libdatastore_shared_counter.so")}
    require(secondary <= expected)
    require({s for s in native if s.endswith("/libflutter.so")} ==
            {"lib/arm64-v8a/libflutter.so"})
    model = "vosk-model-small-vn-0.4.zip"
    require(sha(DEPS / model) == HASHES[model])
    with zipfile.ZipFile(DEPS / model) as z:
        files = [f for f in z.namelist() if not f.endswith("/")]
        for f in files:
            require(bundle.read("assets/vn04/" + f.split("/",1)[1]) == z.read(f))
    require("NOURA · Vosk 7102".encode() in bundle.read("assets/flutter_assets/kernel_blob.bin"))
result = dict(version=7102, package=package, abi="arm64-v8a", record_audio=True,
              internet=False, v2=True, min_sdk=33, source_sha256=sha(base / "inputs.json"),
              sha256=sha(app), bytes=app.stat().st_size, model_files_verified=len(files),
              secondary_library_files=sorted(secondary),
              dependencies=HASHES, runtime="NOT_INSTALLED")
out = ROOT / "build/m5-check-gate/vosk-7102.apk"
out.parent.mkdir(exist_ok=True)
with out.open("xb") as dst:
    dst.write(app.read_bytes())
require(sha(out) == result["sha256"])
with (base/"verified.json").open("x", encoding="utf8") as fd:
    json.dump(result, fd, indent=2)
print(result)
