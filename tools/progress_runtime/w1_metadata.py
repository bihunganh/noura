"""Render/validate owner-scoped READ-ONLY W1 metadata; no network or credentials."""
from datetime import timedelta
from pathlib import Path

import r0_runner as common
from w1_protocol import check, same, Reason, scope


def sql(phase):
    check(phase in {"pre", "post"})
    m = scope()
    wanted = {"owners": {a: x["owner_id"] for a, x in m["accounts"].items()},
              "ids": list(m["entity_ids"].values()),
              "keys": [x["key"] for x in m["commands"].values()]}
    literal = "'" + common.canonical(wanted).replace("'", "''") + "'::jsonb"
    base = (common.REPO / "tools/progress_runtime/r0_metadata.READONLY.sql").read_text(encoding="utf-8").strip().rstrip(";")
    values = "true" if phase == "post" else "false"
    return ("-- READ-ONLY W1 " + phase + "; no Auth sessions, secrets or unrelated row bodies.\n"
        "WITH base AS (\n" + base + "\n), wanted AS (SELECT " + literal + " AS j),\n"
        "owners AS (SELECT key AS actor,value::uuid AS owner_id FROM wanted,jsonb_each_text(j->'owners')),\n"
        "ids AS (SELECT jsonb_array_elements_text(j->'ids')::uuid AS id FROM wanted),\n"
        "command_keys AS (SELECT jsonb_array_elements_text(j->'keys')::uuid AS key FROM wanted)\n"
        "SELECT jsonb_build_object('observed_at',clock_timestamp(),'phase','" + phase + "',\n"
        "'base',(SELECT r0_runtime_metadata FROM base), 'namespace',jsonb_build_object(\n"
        "'global_entity_hits',jsonb_build_object(\n"
        " 'goal_phases',(SELECT count(*) FROM noura_progress_private.goal_phases WHERE id IN(SELECT id FROM ids)),\n"
        " 'daily_metrics',(SELECT count(*) FROM noura_progress_private.daily_metrics WHERE id IN(SELECT id FROM ids)),\n"
        " 'photos',(SELECT count(*) FROM noura_progress_private.photos WHERE id IN(SELECT id FROM ids))),\n"
        "'preferences',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'timezone',p.timezone_iana,'version',p.version) ORDER BY o.actor),'[]')\n"
        " FROM owners o JOIN noura_progress_private.account_preferences p ON p.owner_id=o.owner_id WHERE " + values + "),\n"
        "'phases',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'row',noura_progress_api.phase_json(p)) ORDER BY o.actor,p.id),'[]')\n"
        " FROM owners o JOIN noura_progress_private.goal_phases p ON p.owner_id=o.owner_id WHERE " + values + " AND p.id IN(SELECT id FROM ids)),\n"
        "'metrics',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'row',noura_progress_api.metric_json(p)) ORDER BY o.actor,p.id),'[]')\n"
        " FROM owners o JOIN noura_progress_private.daily_metrics p ON p.owner_id=o.owner_id WHERE " + values + " AND p.id IN(SELECT id FROM ids)),\n"
        "'previews',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'key',p.command_key,\n"
        " 'envelope_sha256',encode(sha256(convert_to(p.canonical_envelope,'UTF8')),'hex'),'operation',p.operation,\n"
        " 'expected_version',p.expected_version,'warnings',p.warning_set,'expired',p.expires_at<=clock_timestamp(),\n"
        " 'ttl_seconds',extract(epoch FROM p.expires_at-p.issued_at)::integer) ORDER BY o.actor,p.command_key),'[]')\n"
        " FROM owners o JOIN noura_progress_private.previews p ON p.owner_id=o.owner_id WHERE p.command_key IN(SELECT key FROM command_keys)),\n"
        "'receipts',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'key',p.command_key,\n"
        " 'envelope_sha256',encode(sha256(convert_to(p.canonical_envelope,'UTF8')),'hex'),'operation',p.operation,\n"
        " 'saved',CASE WHEN " + values + " THEN p.result_snapshot->'saved' ELSE NULL END) ORDER BY o.actor,p.command_key),'[]')\n"
        " FROM owners o JOIN noura_progress_private.mutation_receipts p ON p.owner_id=o.owner_id WHERE p.command_key IN(SELECT key FROM command_keys))\n"
        ")) AS w1_runtime_metadata;\n")


def _set_equal(actual, expected):
    check(isinstance(actual, list) and same(sorted(actual, key=common.canonical),
          sorted(expected, key=common.canonical)), Reason.BINDING)


def validate(meta, phase, *, fresh=True, now=None, local_test=False):
    m = scope()
    check(meta.get("evidence_kind") == ("SYNTHETIC_W1_METADATA" if local_test else "MCP_READONLY_W1_METADATA"))
    check(same(meta["project"], {"id": common.PROJECT, "name": "noura-dev", "region": "ap-southeast-1", "status": "ACTIVE_HEALTHY"}))
    db = meta["database"]
    check(set(db) == {"observed_at", "phase", "base", "namespace"})
    check(db["phase"] == phase and phase in {"pre", "post"})
    base = db["base"]
    check(set(base) == {"observed_at", "current_user", "server_version", "schema", "migrations",
                        "storage_bucket_count", "accounts"})
    check(base["current_user"] == "postgres")
    check(base["server_version"] == "17.11" or (local_test and base["server_version"].startswith("17.")))
    check(type(base["storage_bucket_count"]) is int and base["storage_bucket_count"] == 0)
    actual_schema = {k: v for k, v in base["schema"].items() if k not in {"observed_at", "postgres_version"}}
    check(same(actual_schema, m["preflight"]["expected_schema"]), Reason.SCOPE)
    check(same(base["migrations"], m["preflight"]["expected_migrations"]), Reason.SCOPE)
    check(len(base["accounts"]) == 2 and {a["role"]: a["owner_id"] for a in base["accounts"]} == common.OWNERS)
    for account in base["accounts"]:
        check(set(account) == {"role", "owner_id", "user_exists", "email_confirmed", "user_flags_eligible", "profile_guard_eligible", "progress_counts"})
        check(all(account[k] is True for k in ["user_exists", "email_confirmed", "user_flags_eligible", "profile_guard_eligible"]))
        expected = ({k: 0 for k in common.TABLES} if phase == "pre" else
                    m["disposition"]["expected_final_counts_per_owner"][account["role"]])
        check(same(account["progress_counts"], expected), Reason.BINDING)
    observed = common.stamp(db["observed_at"])
    check(abs((observed - common.stamp(base["observed_at"])).total_seconds()) <= 30)
    if fresh:
        age = (now or common.utcnow()) - observed
        check(-timedelta(seconds=30) <= age <= timedelta(minutes=5), Reason.TIMEBOX)
    ns = db["namespace"]
    check(set(ns) == {"global_entity_hits", "preferences", "phases", "metrics", "previews", "receipts"})
    check(same(ns["global_entity_hits"], {"goal_phases": 0 if phase == "pre" else 2,
          "daily_metrics": 0 if phase == "pre" else 2, "photos": 0}), Reason.BINDING)
    if phase == "pre":
        check(all(ns[k] == [] for k in ns if k != "global_entity_hits"), Reason.BINDING)
        return observed
    state = m["disposition"]["expected_final_state"]
    _set_equal(ns["preferences"], [{"actor": a, **s["preference"]} for a, s in state.items()])
    for label, group in [("phases", "phases"), ("metrics", "metrics")]:
        _set_equal(ns[label], [{"actor": a, "row": row} for a, s in state.items() for row in s[group].values()])
    previews, receipts = [], []
    expired = m["commands"]["A_EXPIRED"]["key"]
    for c in m["commands"].values():
        if c["kind"] in {"apply", "expired"}:
            previews.append({"actor": c["actor"], "key": c["key"], "envelope_sha256": c["envelope_sha256"],
                             "operation": c["envelope"]["operation"], "expected_version": c["envelope"]["expected_version"],
                             "warnings": [], "ttl_seconds": 300})
        if c["kind"] == "apply":
            receipts.append({"actor": c["actor"], "key": c["key"], "envelope_sha256": c["envelope_sha256"],
                             "operation": c["envelope"]["operation"], "saved": c["expected_saved"]})
    check(all(type(p.get("expired")) is bool for p in ns["previews"]))
    check(any(p["key"] == expired and p["expired"] is True for p in ns["previews"]), Reason.EXPIRY)
    _set_equal([{k: v for k, v in p.items() if k != "expired"} for p in ns["previews"]], previews)
    _set_equal(ns["receipts"], receipts)
    return observed


def pack(project_file, sql_file, output, phase):
    project = common.unwrap(common.read(project_file))
    rows = common.unwrap(common.read(sql_file))
    check(isinstance(rows, list) and len(rows) == 1)
    meta = {"evidence_kind": "MCP_READONLY_W1_METADATA",
            "project": {k: project[k] for k in ["id", "name", "region", "status"]},
            "database": rows[0]["w1_runtime_metadata"],
            "raw_input_sha256": {"project": common.sha(project_file), "sql": common.sha(sql_file)}}
    validate(meta, phase)
    common.write_new(output, meta)
    return meta
