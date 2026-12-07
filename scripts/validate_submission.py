"""Kiểm tra nhanh repository theo GPRS v1.0 (cấu trúc + schema YAML). LMS vẫn kiểm tra lại khi nộp.

Dùng: python scripts/validate_submission.py [--structure] [--reports]
"""
import json
import pathlib
import sys

try:
    import yaml
    import jsonschema
except ImportError:
    sys.exit("Cần cài: pip install pyyaml jsonschema")

ROOT = pathlib.Path(__file__).resolve().parent.parent
REQUIRED = ["README.md", "project.yaml", "src", "docs", "reports", "evidence", "ai-logs", "tests"]


def load_schema(name):
    return json.loads((ROOT / "schemas" / f"{name}.schema.json").read_text(encoding="utf-8"))


def check(path, schema_name, errors):
    try:
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
        jsonschema.validate(data, load_schema(schema_name))
    except Exception as exc:  # noqa: BLE001
        errors.append(f"{path.relative_to(ROOT)}: {exc}")


def main():
    args = set(sys.argv[1:]) or {"--structure", "--reports"}
    errors = []
    if "--structure" in args:
        for item in REQUIRED:
            if not (ROOT / item).exists():
                errors.append(f"Thiếu {item}")
        if (ROOT / "project.yaml").exists():
            check(ROOT / "project.yaml", "project", errors)
    if "--reports" in args:
        for p in sorted(ROOT.glob("reports/week-*/report.yaml")):
            check(p, "report", errors)
        for p in sorted(ROOT.glob("evidence/week-*/manifest.yaml")):
            check(p, "manifest", errors)
        for p in sorted(ROOT.glob("ai-logs/week-*.yaml")):
            check(p, "ai-log", errors)
    for e in errors:
        print("LỖI:", e)
    print("OK" if not errors else f"{len(errors)} lỗi")
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()