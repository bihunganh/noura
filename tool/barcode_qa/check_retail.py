"""Offline scanner QA with independent python-barcode generation and ZXing control.

Run from repository root: python -B tool/barcode_qa/check_retail.py
Optional --sample is a fixture test, never evidence for the real catalog.
Requires python-barcode, Pillow, zxing-cpp and JDK 17+.
"""
import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "build/barcode8071/libs"))
from barcode.ean import EuropeanArticleNumber13 as EAN
from PIL import Image, ImageFilter
import zxingcpp

SOURCE = ROOT / "android/app/src/main/java/com/example/noura/RetailCode.java"
INPUT = ROOT / "data/food_catalog/m6/retail_vn.json"
HERE = Path(__file__).resolve().parent
JBR = Path("C:/Program Files/Android/Android Studio/jbr")


def frame(bits, width, angle=0, blur=0, height=160):
    # 11 quiet modules on both sides. Sample at fractional module widths too.
    line = Image.frombytes("L", (len(bits), 1), bytes(28 if b == "1" else 225 for b in bits))
    line = line.resize((len(bits) * 8, 1), Image.Resampling.NEAREST)
    line = line.resize((width, 1), Image.Resampling.LANCZOS)
    symbol = line.resize((width, height), Image.Resampling.NEAREST)
    margin = round(width * 11 / 95)
    image = Image.new("L", (width + 2 * margin, height + 24), 225)
    image.paste(symbol, (margin, 12))
    if angle:
        image = image.rotate(angle, Image.Resampling.BICUBIC, expand=True, fillcolor=225)
    if blur:
        image = image.filter(ImageFilter.GaussianBlur(blur))
    return image


def preview(symbol, size):
    # Use a neutral background beyond the white margins of the package.
    full = Image.new("L", size, 148)
    x, y = (size[0] - symbol.width) // 2, (size[1] - symbol.height) // 2
    if min(x, y) < 0:
        raise ValueError("Specimen must fit the simulated camera geometry")
    full.paste(symbol, (x, y))
    return full


def cases(code):
    bits = EAN(code).build()[0]
    wrong = code[:-1] + str((int(code[-1]) + 1) % 10)
    invalid = EAN(wrong, no_checksum=True).build()[0]
    for width in (190, 285, 380, 475):
        yield f"width{width}", frame(bits, width), code
    for angle in (90, 180, 270, 10, -10):
        yield f"rotate{angle}", frame(bits, 380, angle), code
    for width in (221, 237, 241, 256, 280, 303, 336, 356):
        yield f"fractional{width}", frame(bits, width), code
    yield "softFocus", frame(bits, 304, blur=1.2), code
    yield "blur", frame(bits, 380, blur=1.0), code
    yield "tiltBlur", frame(bits, 380, angle=7, blur=.8), code
    yield "offAngle", frame(bits, 320, angle=17, blur=.75), code
    yield "tiltShort", frame(bits, 380, angle=12, height=70), code
    yield "tiltShortReverse", frame(bits, 380, angle=-12, height=70), code
    yield "tiltTall", frame(bits, 380, angle=102, height=70), code
    yield "narrowVertical", frame(bits, 285, angle=90, height=104), code
    yield "narrowHorizontal", frame(bits, 285, height=104), code
    yield "narrowWrong", frame(invalid, 285, angle=90, height=104), None
    yield "tiltWrong", frame(invalid, 380, angle=12, height=70), None
    yield "preview640", preview(frame(bits, 237, blur=.7), (640, 480)), code
    yield "preview1280", preview(frame(bits, 380, angle=90, blur=1), (1280, 720)), code
    yield "previewTilt", preview(frame(bits, 380, angle=102, height=70), (1280, 720)), code
    yield "previewWrong", preview(frame(invalid, 380, angle=90, blur=1), (1280, 720)), None
    yield "wrongCheck", frame(invalid, 380), None
    yield "wrongBlur", frame(invalid, 356, angle=90, blur=.8), None
    yield "clipped", frame(bits[6:], 356), None


def read_catalog(path, sample):
    if sample:
        return ["8936036023633"]
    entries = json.loads(path.read_text(encoding="utf-8-sig"))["products"]
    codes = [row["code"] for row in entries]
    if not codes or len(set(codes)) != len(codes):
        raise ValueError("Empty catalog or duplicate codes")
    for code in codes:
        if not isinstance(code, str) or not re.fullmatch(r"[0-9]{13}", code):
            raise ValueError(f"Expected EAN-13, got {code!r}")
        if code == "0" * 13 or EAN(code).get_fullcode() != code:
            raise ValueError(f"Bad check digit for {code}")
    return codes


def run(options):
    codes = read_catalog(options.catalog, options.sample)
    jdk = Path(os.environ.get("JAVA_HOME", "")) / "bin"
    if (JBR / "bin").exists():
        jdk = JBR / "bin"

    def executable(name):
        return str(jdk / name) if jdk.is_dir() and any(jdk.glob(name + "*")) else name

    counts = Counter()
    controls = Counter()
    rejected = 0
    failures = []
    with tempfile.TemporaryDirectory(prefix="noura-scanner-") as folder:
        subprocess.run([executable("javac"), "-encoding", "UTF-8", "-d", folder, str(SOURCE),
                        str(HERE / "RetailCodeProbe.java"), str(ROOT / "test/runtime/RetailCodeTest.java")], check=True)
        java = [executable("java"), "-cp", folder]
        subprocess.run(java + ["com.example.noura.RetailCodeTest"], check=True)
        with subprocess.Popen(java + ["com.example.noura.RetailCodeProbe"], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as reader:
            try:
                for code in codes:
                    for name, image, expected in cases(code):
                        counts[name] += 1
                        if expected is None:
                            rejected += 1
                        reader.stdin.write(struct.pack(">ii", *image.size))
                        reader.stdin.write(image.tobytes())
                        reader.stdin.flush()
                        value = reader.stdout.readline().decode("ascii").strip()
                        if not value:
                            raise RuntimeError("Java reader stopped")
                        actual = None if value == "-" else value
                        # ZXing is an independent control for the standard specimen
                        # and its checksum mutation. For other transformations,
                        # record what it sees if Java fails, as a diagnostic only.
                        control_case = name in ("width380", "wrongCheck")
                        if control_case or actual != expected:
                            if control_case:
                                controls[name] += 1
                            control = zxingcpp.read_barcode(image, formats=zxingcpp.BarcodeFormat.EAN13)
                            observed = control.text if control else None
                            if actual != expected or (control_case and observed != expected):
                                failures.append(dict(code=code, case=name, expected=expected, actual=actual,
                                                     zxing=observed, control=control_case))
            finally:
                reader.stdin.write(struct.pack(">i", 0))
                reader.stdin.close()
                if reader.wait(timeout=15):
                    raise RuntimeError("Java probe failed")
    report = dict(sample=options.sample, codes=len(codes), cases=dict(counts), total=sum(counts.values()),
                  valid=sum(counts.values())-rejected, invalid=rejected, zxingChecks=dict(controls),
                  readerSha256=hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
                  catalogSha256=None if options.sample else hashlib.sha256(options.catalog.read_bytes()).hexdigest(),
                  failed=len(failures), javaErrors=dict(Counter(f["case"] for f in failures if f['actual'] != f['expected'])),
                  falseReads=sum(f['actual'] not in (None,f['expected']) for f in failures),
                  controlErrors=dict(Counter(f["case"] for f in failures if f['control'] and f['zxing'] != f['expected'])),
                  failureExamples=failures[:5])
    print(json.dumps(report, indent=2))
    if options.report:
        options.report.parent.mkdir(parents=True, exist_ok=True)
        options.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
    return 1 if failures else 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog", type=Path, default=INPUT)
    parser.add_argument("--sample", action="store_true")
    parser.add_argument("--report", type=Path)
    raise SystemExit(run(parser.parse_args()))
