# NOURA food catalog tooling

This isolated Dart package validates the repository's catalog manifest. Its
dependencies never enter the Flutter application's dependency graph.

Run from this directory:

```text
dart run bin/validate_food_catalog.dart ../../data/food_catalog/manifest.v1.json
dart test
```

JSON Schema Draft 2020-12 owns structural validation. The Dart semantic layer
owns database compatibility, exact-decimal conversion, PostgreSQL-equivalent
identity normalization, provenance, recipe graph, release readiness, waivers,
and defense-in-depth sensitive-data checks.

Pinned dependencies:

- `mcp_dart 2.4.1` (MIT): offline Draft 2020-12 engine; same-document `$ref`,
  object closure, composition and numeric/string constraints are exercised by
  this package. Draft 2020-12 `format` remains annotation behavior, so the
  semantic layer explicitly validates calendar dates and UTC timestamps.
- `unorm_dart 0.3.2` (MIT): Unicode 17 NFC.
- `crypto 3.0.7` (BSD-3-Clause): SHA-256 integrity and nutrition digests.

`mcp_dart` is broader than this tool requires, but it is isolated here and was
selected because the smaller reviewed Dart validators were Draft 7, omitted
required `$ref`/composition behavior, ignored unknown keywords, or lacked a
clear license. Its resolved footprint is recorded in `pubspec.lock`.

The exact-number lexical pass reads the original JSON before binary floating
point can affect validation. It rejects exponent notation and negative zero;
semantic calculations use `BigInt`-backed exact decimals. PostgreSQL provenance
and artifact hashes are under `vendor/postgresql`.
