"""Read-only recovery metadata: exact25 baseline -> multiset34 final."""
from collections import Counter
from datetime import timedelta
from pathlib import Path

import r0_runner as common
import w1_protocol as frozen
from w1_recovery_transport import scope

check,same,Reason=frozen.check,frozen.same,frozen.Reason


def sql(phase):
    check(phase in {"pre","post"})
    text=(common.REPO/"tools/progress_runtime/w1_postflight.READONLY.sql").read_text(encoding="utf-8")
    check(text.count("'phase','post'")==1)
    return text.replace("-- READ-ONLY W1 post;","-- READ-ONLY RECOVERY "+phase+";").replace(
        "'phase','post'","'phase','"+phase+"'").replace("AS w1_runtime_metadata;","AS recovery_runtime_metadata;")


def multiset(rows):
    return Counter(common.canonical(row) for row in rows)


def validate(meta,phase,*,fresh=True,now=None,local_test=False):
    m=scope();db=meta["database"];base=db["base"]
    check(meta["evidence_kind"]==("SYNTHETIC_W1_RECOVERY_METADATA" if local_test else "MCP_READONLY_W1_RECOVERY_METADATA"),Reason.SCOPE)
    check(same(meta["project"],{"id":common.PROJECT,"name":"noura-dev","region":"ap-southeast-1","status":"ACTIVE_HEALTHY"}),Reason.SCOPE)
    check(set(db)=={"phase","observed_at","base","namespace"} and phase in {"pre","post"} and db["phase"]==phase)
    check(set(base)=={"observed_at","current_user","server_version","schema","migrations","storage_bucket_count","accounts"})
    check(base["current_user"]=="postgres" and (base["server_version"]=="17.11" or
          (local_test and base["server_version"].startswith("17."))))
    check(type(base["storage_bucket_count"]) is int and base["storage_bucket_count"]==0)
    schema={k:v for k,v in base["schema"].items() if k not in {"observed_at","postgres_version"}}
    check(same(schema,m["baseline"]["expected_schema"]) and same(base["migrations"],m["baseline"]["expected_migrations"]),Reason.SCOPE)
    check(len(base["accounts"])==2 and {a["role"]:a["owner_id"] for a in base["accounts"]}==common.OWNERS)
    counts=m["baseline"]["owner_counts"] if phase=="pre" else m["postflight"]["owner_counts"]
    for a in base["accounts"]:
        check(set(a)=={"role","owner_id","user_exists","email_confirmed","user_flags_eligible","profile_guard_eligible","progress_counts"})
        check(all(a[k] is True for k in ("user_exists","email_confirmed","user_flags_eligible","profile_guard_eligible")))
        check(same(a["progress_counts"],counts[a["role"]]),Reason.BINDING)
    observed=common.stamp(db["observed_at"])
    check(abs((observed-common.stamp(base["observed_at"])).total_seconds())<=30)
    if fresh:check(-timedelta(seconds=30)<=(now or common.utcnow())-observed<=timedelta(minutes=5),Reason.TIMEBOX)
    ns=db["namespace"];expected=m["baseline"]["namespace"] if phase=="pre" else m["postflight"]["expected_namespace"]
    check(set(ns)==set(expected),Reason.BINDING)
    check(same(ns["global_entity_hits"],expected["global_entity_hits"]),Reason.BINDING)
    for name in ("preferences","phases","metrics","receipts"):
        check(multiset(ns[name])==multiset(expected[name]),Reason.BINDING)
    if phase=="pre":
        check(multiset(ns["previews"])==multiset(expected["previews"]),Reason.BINDING)
    else:
        check(all(type(p.get("expired")) is bool for p in ns["previews"]),Reason.FORMAT)
        strip=lambda rows:[{k:v for k,v in p.items() if k!="expired"} for p in rows]
        check(multiset(strip(ns["previews"]))==multiset(strip(expected["previews"])),Reason.BINDING)
        oldkeys={(p["actor"],p["key"]) for p in m["baseline"]["namespace"]["previews"]}
        check(all(p["expired"] is True for p in ns["previews"] if (p["actor"],p["key"]) in oldkeys),Reason.EXPIRY)
    return observed


def pack(project_file,sql_file,output,phase):
    p=common.unwrap(common.read(project_file));rows=common.unwrap(common.read(sql_file))
    check(isinstance(rows,list) and len(rows)==1)
    value={"evidence_kind":"MCP_READONLY_W1_RECOVERY_METADATA",
           "project":{k:p[k] for k in ("id","name","region","status")},
           "database":rows[0]["recovery_runtime_metadata"],
           "raw_input_sha256":{"project":common.sha(project_file),"sql":common.sha(sql_file)}}
    validate(value,phase);common.write_new(output,value);return value

