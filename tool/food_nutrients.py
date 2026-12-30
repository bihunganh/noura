"""Rebuild the offline M6 FDC supplement from two pinned USDA archives.

Place the sources below in build/m6-food03, then run
python tool/food_nutrients.py [--check] from the repository root.
"""
import argparse
import csv
import hashlib
import io
import json
import zipfile
from decimal import Decimal
from pathlib import Path

CATALOG = Path("data/food_catalog/m6")
OUT = Path("lib/features/nutrition_diary/domain/detailed_nutrients_data.dart")
SR = "SR Legacy, April 2018"
FOUNDATION = "Foundation Foods, April 2026"
URL = "https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_"
ARCHIVES = {
    SR: {
        "file": "usda.zip",
        "url": URL + "sr_legacy_food_csv_2018-04.zip",
        "sha256": "b80817294b8850530aaedf2e515c02593b1824f763a0ff356e5c2081643e6fd0",
    },
    FOUNDATION: {
        "file": "foundation_04.zip",
        "url": URL + "foundation_food_json_2026-04-30.zip",
        "sha256": "186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a",
    },
}
# Always use NOURA's four saved values, including historical source rounding.
MACROS = {1008: "calories", 1003: "protein", 1004: "fat", 1005: "carbohydrate"}
# Exclude alternative energy calculations and kcal-to-kJ representation.
SKIP = set(MACROS) | {1062, 2047, 2048}
LABELS = {
    1002: "Nitơ", 1007: "Tro", 1009: "Tinh bột", 1018: "Cồn",
    1032: "Axit citric", 1039: "Axit malic", 1041: "Axit oxalic",
    1043: "Axit pyruvic", 1044: "Axit quinic", 1050: "Bột đường (cộng thành phần)",
    1051: "Nước", 1079: "Chất xơ", 1085: "Chất béo (NLEA)",
    1087: "Canxi", 1089: "Sắt", 1090: "Magiê", 1091: "Phốt pho",
    1092: "Kali", 1093: "Natri", 1095: "Kẽm", 1098: "Đồng", 1099: "Florua",
    1100: "Iốt", 1101: "Mangan", 1102: "Molypden", 1103: "Selen",
    1104: "Vitamin A (IU)", 1106: "Vitamin A (RAE)", 1107: "Beta-carotene",
    1108: "Alpha-carotene", 1109: "Vitamin E (alpha-tocopherol)",
    1110: "Vitamin D (IU)", 1111: "Vitamin D2", 1112: "Vitamin D3",
    1114: "Vitamin D (D2 + D3)", 1120: "Beta-cryptoxanthin",
    1162: "Vitamin C", 1165: "Vitamin B1 (thiamin)", 1166: "Vitamin B2 (riboflavin)",
    1167: "Vitamin B3 (niacin)", 1170: "Vitamin B5", 1175: "Vitamin B6",
    1176: "Vitamin B7 (biotin)", 1177: "Vitamin B9 (folate)", 1178: "Vitamin B12",
    1180: "Choline", 1185: "Vitamin K1", 1186: "Axit folic",
    1187: "Folate tự nhiên", 1190: "Folate (DFE)", 1194: "Choline tự do",
    1195: "Choline từ phosphocholine", 1196: "Choline từ phosphatidylcholine",
    1197: "Choline từ glycerophosphocholine", 1199: "Choline từ sphingomyelin",
    1223: "Axit aspartic", 1224: "Axit glutamic", 1242: "Vitamin E bổ sung",
    1246: "Vitamin B12 bổ sung", 1257: "Chất béo chuyển hóa",
    1258: "Chất béo bão hòa", 1292: "Chất béo không bão hòa đơn",
    1293: "Chất béo không bão hòa đa", 1306: "TFA 18:2 t (chưa phân loại)",
    1329: "Axit béo trans monoenoic", 1330: "Axit béo trans dienoic",
    1331: "Axit béo trans polyenoic", 2000: "Tổng đường",
    2032: "Alpha-cryptoxanthin", 2033: "Chất xơ (AOAC 2011.25)",
    2038: "Chất xơ phân tử lượng cao", 2065: "Chất xơ phân tử lượng thấp",
}
SUMMARY = [1079, 2000, 1051, 1258, 1257, 1292, 1293, 1253]
MINERALS = [1093, 1092, 1087, 1089, 1090, 1091, 1095, 1098, 1101, 1103]
VITAMINS = [1106, 1165, 1166, 1167, 1170, 1175, 1176, 1177, 1178, 1162, 1114, 1109, 1185, 1180]


def groups(ids):
    remaining = set(ids) - SKIP
    for group, order in [
        ("Thành phần chính", SUMMARY),
        ("Khoáng chất", MINERALS + list(range(1087, 1104))),
        ("Vitamin và hợp chất liên quan", VITAMINS + list(range(1104, 1200)) + [1242, 1246, 2028, 2029, 2032]),
        ("Bột đường và chất xơ", list(range(1009, 1015)) + [1075, 1050, 2033, 2038, 2065, 2058]),
        ("Axit amin", list(range(1210, 1233))),
        ("Axit béo và sterol", [1272, 1278, 1280, 1404, 1085] + list(range(1253, 1415)) + list(range(2003, 2027))),
        ("Thành phần khác", sorted(remaining)),
    ]:
        for n in order:
            if n in remaining:
                remaining.remove(n)
                yield group, n


def require(valid, reason):
    if not valid:
        raise ValueError(reason)


def manifest():
    foods = {}
    for batch in range(1, 4):
        doc = json.loads((CATALOG / f"batch_0{batch}.json").read_text("utf8"))
        for row in doc.get("retained", []) + doc["additions"]:
            key = int(row["source_reference"].removeprefix("fdc:"))
            require(row["source_reference"] == f"fdc:{key}" and row["source_type"] == "usda_fdc", key)
            if key in foods:
                require(row == foods[key], f"Inconsistent duplicate {key}")
            foods[key] = row
    require(len(foods) == 250, "Expected 250 distinct USDA references")
    return foods


def archive(version):
    info = ARCHIVES[version]
    path = Path("build/m6-food03") / info["file"]
    require(hashlib.sha256(path.read_bytes()).hexdigest() == info["sha256"], path)
    return zipfile.ZipFile(path)


def csv_rows(z, stem):
    name, = [p for p in z.namelist() if p.endswith(f"/{stem}.csv")]
    with z.open(name) as stream:
        yield from csv.DictReader(io.TextIOWrapper(stream, encoding="utf-8-sig"))


def extract(foods):
    meta, values = {}, {}

    def add(key, version, n, name, unit, amount):
        require(foods[key]["source_version"] == version, f"Version mismatch {key}")
        # FDC publishes 'Sugars, Total' under distinct IDs in these releases.
        if n == 1063:
            require(name == "Sugars, Total", name)
            n = 2000
        unit = {"g": "g", "mg": "mg", "ug": "µg", "µg": "µg",
                "iu": "IU", "kj": "kJ", "kcal": "kcal"}[unit.lower()]
        require(meta.setdefault(n, (name, unit))[1] == unit, f"Unit mismatch {n}")
        row = values.setdefault(key, {})
        require(n not in row, f"Duplicate {key}/{n}")
        amount = Decimal(str(amount)) * 1000
        require(amount >= 0 and amount == int(amount), f"Unexpected precision {key}/{n}")
        row[n] = int(amount)

    with archive(SR) as z:
        names = {int(r["id"]): (r["name"], r["unit_name"]) for r in csv_rows(z, "nutrient")}
        for row in csv_rows(z, "food_nutrient"):
            key = int(row["fdc_id"])
            if key in foods:
                n = int(row["nutrient_id"])
                add(key, SR, n, *names[n], row["amount"])

    with archive(FOUNDATION) as z:
        path, = [p for p in z.namelist() if p.endswith(".json")]
        for item in json.loads(z.read(path), parse_float=Decimal)["FoundationFoods"]:
            if item and item["fdcId"] in foods:
                for row in item["foodNutrients"]:
                    n = row["nutrient"]
                    add(item["fdcId"], FOUNDATION, n["id"], n["name"], n["unitName"], row["amount"])

    require(values.keys() == foods.keys(), "Missing USDA references")
    for key, row in values.items():
        for n, field in MACROS.items():
            source = row.get(1008, row.get(2048)) if n == 1008 else row[n]
            target = Decimal(str(foods[key][f"{field}_per_100g"])) * 1000
            require(abs(target - source) <= (0 if n == 1008 else 50), f"Macro mismatch {key}/{n}")
    return meta, values


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--check", action="store_true")
    check = args.parse_args().check
    foods = manifest()
    meta, values = extract(foods)
    fields = list(groups(meta))
    lines = [
        "// GENERATED by tool/food_nutrients.py from USDA FoodData Central (CC0).",
        "// See data/food_catalog/m6/nutrients.json for sources and precision.",
        "// dart format off",
        "const nutrientFields = <(int, String, String, String)>[",
    ]
    for group, n in fields:
        name, unit = meta[n]
        label = LABELS.get(n, name)
        require("'" not in label and "$" not in label, name)
        lines.append(f"  ({n}, '{group}', '{label}', '{unit}'),")
    lines.extend(["];", "", "// Thousandths per 100 g. null means unreported.",
                  "const nutrientValues = <(String, String), List<int?>>{"])
    count = 0
    for key, row in sorted(values.items()):
        count += sum(n in row for _, n in fields)
        version = foods[key]["source_version"]
        amounts = ", ".join(str(row.get(n, "null")) for _, n in fields)
        lines.append(f"  ('fdc:{key}', '{version}'): [{amounts}],")
    lines.extend(["};", "// dart format on", ""])
    document = {
        "source": "U.S. Department of Agriculture, Agricultural Research Service, FoodData Central",
        "license": "CC0 1.0",
        "archives": ARCHIVES,
        "generator": "python tool/food_nutrients.py",
        "verification": "python tool/food_nutrients.py --check",
        "foods": len(values),
        "supplemental_fields": len(fields),
        "supplemental_values": count,
        "reported_zeros": sum(row.get(n) == 0 for row in values.values() for _, n in fields),
        "coverage": [
            {"fdc_id": n, "label": LABELS.get(n, meta[n][0]), "unit": meta[n][1],
             "foods": sum(n in row for row in values.values())}
            for _, n in fields
        ],
        "basis": "Exact thousandths of each listed unit per 100 g. Null means unreported.",
        "mapping": "FDC 1063 and 2000 are both Sugars, Total. Duplicate values fail generation. Distinct fiber methods 1079 and 2033 are shown separately.",
        "macros": "Use catalog or stored NOURA totals. Energy equals USDA 1008 or 2048. Original catalog macros may round to 0.1 g. Omit alternate energy calculations and kJ.",
    }
    for file, body in [(OUT, "\n".join(lines)),
                       (CATALOG / "nutrients.json", json.dumps(document, ensure_ascii=False, indent=2) + "\n")]:
        if check:
            require(file.read_text("utf8") == body, f"Outdated {file}")
        else:
            if not file.exists() or file.read_text("utf8") != body:
                file.write_bytes(body.encode("utf8"))
    print(f"{len(foods)} foods, {len(fields)} supplemental fields, {count} values")


if __name__ == "__main__":
    main()
