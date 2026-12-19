"""Offline Kotlin and vocabulary checks. Run from repo root. No app or mic."""
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile

SOURCE = Path(__file__).resolve().parent
CACHE = Path("build/m5-vosk-checked-7102")
MODEL = "vosk-model-small-vn-0.4"
ARTIFACTS = {
    "jna-5.18.1.aar": "7f053e3ec99e14dd71259c82c1c8a02738d64a13c31226b2acc170f3060951e0",
    "vosk-android-0.3.75.aar": "ab2f8b91ac8051561aa325546b35fed9a68b36b8121bac5c6fb927525c4adfad",
    MODEL + ".zip": "efe5c8494212110471a79befc48c79da679e5b1fc52a4ffb500222ff86d622e5",
}


def vocabulary():
    # This offset layout only applies to the pinned Gr.fst symbol table.
    with zipfile.ZipFile(CACHE / (MODEL + ".zip")) as model:
        data = model.read(MODEL + "/graph/Gr.fst")
    marker = b"exp/chain/tdnn/lgraph/words.txt"
    offset = data.index(marker) + len(marker)
    count = struct.unpack_from("<Q", data, offset + 8)[0]
    offset += 16
    result = set()
    for _ in range(count):
        size = struct.unpack_from("<I", data, offset)[0]
        result.add(data[offset + 4:offset + 4 + size].decode())
        offset += 12 + size
    if len(result) != 19529:
        raise ValueError("Unexpected symbol table")
    return result


def main():
    for name, digest in ARTIFACTS.items():
        if hashlib.sha256((CACHE / name).read_bytes()).hexdigest() != digest:
            raise ValueError("Unexpected offline input " + name)
    studio = Path(os.getenv("ANDROID_STUDIO_HOME", "C:/Program Files/Android/Android Studio"))
    kotlin = studio / "plugins/Kotlin/kotlinc"
    java = studio / "jbr/bin/java.exe"
    sdk = Path(os.getenv("ANDROID_HOME", "C:/Android/Sdk"))
    flutter = Path(os.getenv("FLUTTER_ROOT", "C:/flutter"))
    out = Path(tempfile.mkdtemp(prefix="m5-food-phrases-", dir="build"))
    classpath = [sdk / "platforms/android-36/android.jar",
                 flutter / "bin/cache/artifacts/engine/android-arm64/flutter.jar"]
    for name in ARTIFACTS:
        if name.endswith(".aar"):
            jar = out / (Path(name).stem + ".jar")
            with zipfile.ZipFile(CACHE / name) as archive:
                jar.write_bytes(archive.read("classes.jar"))
            classpath.append(jar)
    decoder = out / "decoder.jar"
    subprocess.run([
        java, "-Xmx512m", f"-Dkotlin.home={kotlin}", "-cp", kotlin / "lib/*",
        "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler", "-cp", os.pathsep.join(map(str, classpath)),
        SOURCE / "FoodPhrases.kt", SOURCE / "FoodPhrasesCheck.kt", SOURCE / "NouraSpeechBridge.kt",
        "-d", decoder,
    ], check=True)
    lines = subprocess.check_output([
        java, "-Dfile.encoding=UTF-8", "-Dstdout.encoding=UTF-8", "-Dsun.stdout.encoding=UTF-8", "-cp",
        os.pathsep.join(map(str, [decoder, kotlin / "lib/kotlin-stdlib.jar"])),
        "com.example.noura.FoodPhrasesCheckKt",
    ]).decode("utf-8").splitlines()
    words = {word for line in lines for word in line.split()}
    missing = words - vocabulary()
    if missing or not lines or len(lines) != len(set(lines)):
        raise ValueError(f"Check phrases, missing symbols {sorted(missing)}")
    print(f"PASS {len(lines)} phrases, {len(words)} symbols, 0 missing. Output {out}")


if __name__ == "__main__":
    main()
