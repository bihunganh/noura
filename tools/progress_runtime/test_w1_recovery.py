"""Recovery contract/integration tests; append-only synthetic preview backend."""
from copy import deepcopy
from datetime import timedelta
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import io,json,os,socket,ssl,tempfile,threading,time,unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch,Mock

import r0_runner as common
import w1_protocol as frozen
import w1_recovery_transport as net
import w1_recovery_protocol as protocol
import w1_recovery_metadata as metadata
import w1_recovery_runner as runner
from test_w1_protocol import Backend,FakeClock
from test_w1_runner import meta_fixture


class AppendBackend(Backend):
    def __init__(self,clock):
        super().__init__(clock)
        m=net.scope();ns=m["baseline"]["namespace"];original=frozen.scope()
        for item in ns["preferences"]:self.state[item["actor"]]["preference"]={"timezone":item["timezone"],"version":item["version"]}
        for group in ("phases","metrics"):
            for item in ns[group]:self.state[item["actor"]][group][item["row"]["id"]]=deepcopy(item["row"])
        self.rows=deepcopy(ns["previews"])
        for row in ns["receipts"]:
            cmd=next(c for c in original["commands"].values() if c["key"]==row["key"])
            self.receipts[(row["actor"],row["key"])]={"envelope":cmd["canonical_envelope"],"proof":None,"saved":deepcopy(row["saved"])}
        self.old_rows=deepcopy(self.rows);self.old_receipts=deepcopy(self.receipts)
    def _rpc(self,actor,action,params):
        key=(actor,params.get("p_command_key"))
        old=self.previews.get(key)
        body=super()._rpc(actor,action,params)
        if action=="preview" and body.get("outcome")=="preview" and self.previews.get(key) is not old:
            cmd=next(c for c in net.scope()["commands"].values() if c["key"]==params["p_command_key"])
            self.rows.append({"actor":actor,"key":cmd["key"],"envelope_sha256":cmd["envelope_sha256"],
                "operation":cmd["envelope"]["operation"],"expected_version":cmd["envelope"]["expected_version"],
                "warnings":[],"ttl_seconds":300,"expired":False})
        return body


def recovery_meta(phase,now=None,synthetic=False):
    m=net.scope();x=meta_fixture("pre",now);x["evidence_kind"]="SYNTHETIC_W1_RECOVERY_METADATA" if synthetic else "MCP_READONLY_W1_RECOVERY_METADATA"
    db=x["database"];db["phase"]=phase
    db["namespace"]=deepcopy(m["baseline"]["namespace"] if phase=="pre" else m["postflight"]["expected_namespace"])
    if phase=="post":
        for row in db["namespace"]["previews"]:
            if row["expired"]=="BOOLEAN_AT_OBSERVATION":row["expired"]=False
    counts=m["baseline"]["owner_counts"] if phase=="pre" else m["postflight"]["owner_counts"]
    for a in db["base"]["accounts"]:a["progress_counts"]=deepcopy(counts[a["role"]])
    return x


class RecoveryTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix="noura-recovery-synthetic-");self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name).resolve();self.clock=FakeClock();self.backend=AppendBackend(self.clock)
        self.creds={"A":protocol.Credential("a@example.invalid","PRIVATE-A"),"B":protocol.Credential("b@example.invalid","PRIVATE-B")}
    def engine(self,backend=None,path=None):
        backend=backend or self.backend
        return protocol.Engine.for_testing(backend,path or self.root/"engine",clock=backend.clock)
    def put(self,name,value):
        p=self.root/name;common.write_new(p,value);return p
    def test_full31_append_only34_preserves_old_rows_receipts_keys_and_journals(self):
        result=self.engine().run(self.creds)
        self.assertEqual(result["status"],"AWAITING_ADMIN_POSTFLIGHT")
        self.assertEqual(result["evidence_scope"],"SYNTHETIC_NOT_LIVE_W1_RECOVERY")
        self.assertEqual(len(self.backend.calls),31);self.assertEqual(len(set(self.backend.calls)),31)
        self.assertEqual(set(result["checks"].values()),{"PASS"})
        self.assertEqual(len(self.backend.rows),15);self.assertEqual(len(self.backend.receipts),13)
        self.assertEqual(self.backend.rows[:10],self.backend.old_rows)
        for k,v in self.backend.old_receipts.items():self.assertEqual(self.backend.receipts[k],v)
        key=net.scope()["commands"]["A_EXPIRED"]["key"]
        self.assertEqual(sum(r["key"]==key for r in self.backend.rows),2)
        self.assertNotIn(("A",key),self.backend.receipts)
        self.assertEqual(result["journals"]["A_EXPIRED"],"RESOLVED_EXPECTED_EXPIRY_REJECTION")
        self.assertEqual(len(result["verified_receipt_commands"]),4)
        self.assertFalse(result["old_expired_attempt_retired"])
        self.assertGreaterEqual(result["expiry_wait_seconds"],302)
        exported=json.dumps(result)+"".join(p.read_text() for p in (self.root/"engine").glob("*.json"))
        for secret in self.backend.secrets+["PRIVATE-A","PRIVATE-B","private-refresh","a@example.invalid","b@example.invalid"]:
            self.assertNotIn(secret,exported)
    def test_old_expired_receipt_or_unknown_stops_before_new_preview_and_D(self):
        old=self.backend._rpc
        def rpc(a,action,p):
            if action=="lookup":return {"outcome":"unknown","known_not_applied":False}
            return old(a,action,p)
        self.backend._rpc=rpc
        result=self.engine().run(self.creds)
        self.assertEqual(result["checks"]["RECONCILE_OLD_EXPIRY"],"FAIL")
        self.assertNotIn("RC010",self.backend.calls)
        self.assertEqual(len(self.backend.rows),10);self.assertEqual(len(self.backend.receipts),9)
    def test_expiry_wrong_stale_or_applied_blocks_all_D(self):
        old=self.backend._rpc
        def rpc(a,action,p):
            if action=="execute":return {"outcome":"rejected","known_not_applied":True,"stale":True}
            return old(a,action,p)
        self.backend._rpc=rpc
        result=self.engine().run(self.creds)
        self.assertEqual(result["checks"]["W16_RECHECK"],"FAIL")
        self.assertNotIn("RC014",self.backend.calls)
        self.assertEqual(result["journals"]["A_EXPIRED"],"PENDING")
    def test_preview_or_execute_transport_error_one_preallocated_lookup_then_stop(self):
        for qid in ("RC010","RC011","RC015","RC018","RC021","RC024"):
            clock=FakeClock();b=AppendBackend(clock);send=b.send
            def fail(q,h,p,discard=False):
                if q["id"]==qid:
                    b.calls.append(q["id"]);raise net.TransportFailure("CONNECT","NETWORK_UNREACHABLE")
                return send(q,h,p,discard)
            b.send=fail
            result=self.engine(b,self.root/qid).run(self.creds)
            slot=net.scope()["failure_policy"]["recovery_slots"][qid]
            self.assertEqual(result["recovery"]["request_id"],slot)
            self.assertEqual(b.calls.count(slot),1);self.assertEqual(len(b.calls),len(set(b.calls)))
            self.assertEqual(b.calls[-2:],["RC030","RC031"])
            self.assertEqual(result["transport_diagnostics"][0],{"request_id":qid,"stage":"CONNECT","family":"NETWORK_UNREACHABLE"})
            self.assertNotEqual(result["status"],"AWAITING_ADMIN_POSTFLIGHT")
    def test_timeout_after_D_commit_lookup_resolves_current_pending_but_no_resume(self):
        send=self.backend.send
        def fail(q,h,p,discard=False):
            r=send(q,h,p,discard)
            if q["id"]=="RC015":raise net.TransportFailure("READ","CONNECTION_RESET")
            return r
        self.backend.send=fail;result=self.engine().run(self.creds)
        self.assertEqual(result["journals"]["A_PHASE1_DELETE"],"RESOLVED_APPLIED")
        self.assertEqual(result["recovery"]["outcome"],"applied")
        self.assertNotIn("RC017",self.backend.calls);self.assertNotIn("RC020",self.backend.calls)
    def test_lookup_failure_cannot_use_another_slot(self):
        send=self.backend.send
        def fail(q,h,p,discard=False):
            if q["id"]=="RC009":
                self.backend.calls.append(q["id"]);raise net.TransportFailure("DNS","DNS_FAILURE")
            return send(q,h,p,discard)
        self.backend.send=fail;result=self.engine().run(self.creds)
        self.assertEqual(result["recovery"],{"status":"NOT_NEEDED"})
        self.assertNotIn("RC012",self.backend.calls)
    def test_D02_needs_both_phase_deletes(self):
        send=self.backend.send
        def fail(q,h,p,discard=False):
            if q["id"]=="RC019":
                self.backend.calls.append(q["id"]);return frozen.Response(503,b"PRIVATE")
            return send(q,h,p,discard)
        self.backend.send=fail;result=self.engine().run(self.creds)
        self.assertEqual(result["checks"]["D01"],"FAIL")
        self.assertEqual(result["checks"]["D02"],"NOT_RUN");self.assertNotIn("RC020",self.backend.calls)
    def test_guard_nonce_bearer_proof_and_order_tamper(self):
        e=self.engine()
        for q in e.plan[:10]:e._request(q,self.creds)
        q=e.by_id["RC011"]
        with self.assertRaises(protocol.Stop):e._request(q,self.creds) # No natural wait.
        e.clock.tick+=302;e.waited=302
        h,p=e._wire(q,self.creds);bad=dict(p);bad["p_request_nonce"]="changed"
        with self.assertRaises(protocol.Stop):e.guard(q,h,bad)
        bad=dict(p);bad["p_confirmation"]={"preview_id":"changed","secret":"changed"}
        with self.assertRaises(protocol.Stop):e.guard(q,h,bad)
        with self.assertRaises(protocol.Stop):e.guard(e.by_id["RC014"],h,p)
    def test_wait_guard_uses_unspent_wire_and_cleanup_budget(self):
        e=self.engine()
        for q in e.plan[:10]:e._request(q,self.creds)
        e.clock.tick=1000
        with self.assertRaises(protocol.Stop):e._wait_expiry()
        self.assertNotIn("RC011",self.backend.calls)
    def test_old_data_or_context_drift_blocks_before_repreview(self):
        self.backend.state["A"]["preference"]["version"]=2
        result=self.engine().run(self.creds)
        self.assertEqual(result["checks"]["VERIFY_RETAINED25"],"FAIL")
        self.assertNotIn("RC009",self.backend.calls)
    def test_auth_error_code_integrated_and_identity_swap_not_logout_unknown(self):
        self.backend.fault="credentials";result=self.engine().run(self.creds)
        self.assertEqual(len(self.backend.calls),1)
        self.assertEqual(result["auth_error_diagnostics"][0]["error_code"],"INVALID_CREDENTIALS")
        protocol.validate_diagnostics(result)
    def test_synthetic_factory_rejects_live_real_transport_nonempty(self):
        for name in ("m3-w1-live","m3-r0-live","m3-w1-recovery-live"):
            with self.assertRaises(protocol.Stop):self.engine(path=self.root/name)
        with self.assertRaises(protocol.Stop):protocol.Engine.for_testing(net.HttpTransport(),self.root/"real")
        with self.assertRaises(protocol.Stop):protocol.Engine._make(self.backend,self.root/"live","sb_publishable_synthetic",self.clock,True)
    def test_real_loopback31_wire_full_flow(self):
        b=self.backend;plan=net.scope()["request_schedule"];by_nonce={q["parameters"]["p_request_nonce"]:q for q in plan if q["channel"]=="postgrest"}
        class Handler(BaseHTTPRequestHandler):
            def log_message(self,*_):pass
            def handle_req(self):
                n=int(self.headers.get("content-length",0));p=json.loads(self.rfile.read(n)) if n else None
                h={k.lower():v for k,v in self.headers.items()}
                if self.path.startswith("/rest/"):q=by_nonce[p["p_request_nonce"]]
                else:
                    actor=("A" if p["email"]=="a@example.invalid" else "B") if p else b.role(h)
                    op="password" if "/token?" in self.path else "getUser" if self.command=="GET" else "logout_local"
                    q=next(q for q in plan if q["channel"]=="auth" and q["actor"]==actor and q["operation"]==op)
                r=b.send(q,h,p);self.send_response(r.status);self.end_headers()
                if r.body:self.wfile.write(r.body)
            do_POST=do_GET=handle_req
        server=ThreadingHTTPServer(("127.0.0.1",0),Handler);thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        try:
            e=protocol.Engine.for_testing(net.HttpTransport.for_testing(server.server_port),self.root/"wire",clock=self.clock)
            result=e.run(self.creds)
            self.assertEqual(result["status"],"AWAITING_ADMIN_POSTFLIGHT");self.assertEqual(len(b.calls),31)
        finally:server.shutdown();server.server_close();thread.join(5)
    def test_metadata_exact25_34_duplicate_multiplicity_and_no_secret(self):
        for phase in ("pre","post"):metadata.validate(recovery_meta(phase),phase)
        good=recovery_meta("post")
        for mode in ("collapse","oldvalue","receipt","flags","storage","schema","clock","synthetic"):
            bad=deepcopy(good)
            if mode=="collapse":bad["database"]["namespace"]["previews"].pop()
            elif mode=="oldvalue":bad["database"]["namespace"]["receipts"][0]["saved"]={}
            elif mode=="receipt":bad["database"]["namespace"]["receipts"].pop()
            elif mode=="flags":bad["database"]["base"]["accounts"][0]["email_confirmed"]=False
            elif mode=="storage":bad["database"]["base"]["storage_bucket_count"]=1
            elif mode=="schema":bad["database"]["base"]["migrations"]=[]
            elif mode=="clock":bad["database"]["observed_at"]=(common.utcnow()-timedelta(minutes=6)).isoformat()
            else:bad["evidence_kind"]="SYNTHETIC_W1_RECOVERY_METADATA"
            with self.subTest(mode=mode),self.assertRaises(protocol.Stop):metadata.validate(bad,"post")
    def test_metadata_pre_requires_actual_partial_values_not_zero_or_tombstones(self):
        for mode in ("zero","version","oldpreview"):
            bad=recovery_meta("pre")
            if mode=="zero":bad["database"]["base"]["accounts"][0]["progress_counts"]["previews"]=0
            elif mode=="version":bad["database"]["namespace"]["metrics"][0]["row"]["version"]=5
            else:bad["database"]["namespace"]["previews"].pop()
            with self.subTest(mode=mode),self.assertRaises(protocol.Stop):metadata.validate(bad,"pre")
    def test_sql_render_is_readonly_and_phase_correct(self):
        for phase in ("pre","post"):
            q=metadata.sql(phase)
            self.assertIn("'phase','"+phase+"'",q);self.assertIn("AS recovery_runtime_metadata",q)
            self.assertNotIn("confirmation_secret",q);self.assertNotIn("auth.sessions",q)
    def test_package_pins_locked_all_entry_points_before_input(self):
        m,w=runner.validate_package();self.assertFalse(w["live_permitted"]);self.assertFalse(w["auth_start_approved"])
        with patch("getpass.getpass") as prompt,patch.object(protocol,"HttpTransport") as transport:
            for method in ("live","child"):
                with self.assertRaises(protocol.Stop):getattr(runner,method)(SimpleNamespace(),m,w)
            with self.assertRaises(protocol.Stop):protocol.Engine._live(self.root,"sb_publishable_synthetic",runner.WRAPPER)
            with self.assertRaises(protocol.Stop):runner.finalize(None,None,None,None,runner.WRAPPER)
            prompt.assert_not_called();transport.assert_not_called()
        runner.bootstrap(runner.WRAPPER)
    def test_package_tamper_and_old_authorization_cannot_open_recovery(self):
        for mode in ("scope","source","oldstart","null","parent"):
            w=common.read(runner.WRAPPER)
            if mode=="scope":w["scope_sha256"]="0"*64
            elif mode=="source":w["source_sha256"]["tools/progress_runtime/w1_recovery_protocol.py"]="0"*64
            elif mode=="parent":w["parent_run_id"]=protocol.ORIGINAL_RUN_ID
            else:
                w.update(live_permitted=True,auth_start_approved=True,runner_review="SELF_REVIEW_PASS_OFFLINE")
                w["start_authorization_file"]="docs/m3/PROGRESS_M3_W1_RETRY1_START_20261207.json" if mode=="oldstart" else None
            with self.subTest(mode=mode),self.assertRaises(protocol.Stop):runner.validate_package(self.put(mode+".json",w))
    def test_claim_exclusive_and_preflight_hash_and_parent(self):
        pre=self.put("pre.json",recovery_meta("pre"));directory=self.root/"claim"
        runner._claim(directory,runner.WRAPPER,pre)
        x=common.read(directory/"claim.json");self.assertEqual(x["parent_run_id"],protocol.PARENT_RUN_ID)
        self.assertEqual(x["scope_sha256"],net.SCOPE_SHA)
        with self.assertRaises(FileExistsError):runner._claim(directory,runner.WRAPPER,pre)
        for old in (protocol.PARENT_RUN_ID,protocol.ORIGINAL_RUN_ID):
            with self.assertRaises(protocol.Stop):runner.run_directory(old)
    def test_success_verifier_rejects_synthetic_missing_journal_or_old_scope(self):
        result=self.engine().run(self.creds);result["wrapper_sha256"]="unit"
        with self.assertRaises(protocol.Stop):runner.verify_result(result,"unit")
        unit={**result,"evidence_scope":"LIVE_JWT_POSTGREST_W1_RECOVERY_RAW_HTTP"}
        runner.verify_result(unit,"unit")
        for mode in ("raw","scope","history","wait","trace","journal"):
            bad=deepcopy(unit)
            if mode=="raw":bad["secret"]="PRIVATE"
            elif mode=="scope":bad["scope_sha256"]=frozen.SCOPE_SHA
            elif mode=="history":bad["old_expired_attempt_retired"]=True
            elif mode=="wait":bad["expiry_wait_seconds"]=float("nan")
            elif mode=="trace":bad["request_trace"][1]["actor"]="B"
            else:bad["journals"]["A_EXPIRED"]="PENDING"
            with self.subTest(mode=mode),self.assertRaises(protocol.Stop):runner.verify_result(bad,"unit")
    def test_finalizer_unit34_binding_raw_preservation_and_exclusive(self):
        result=self.engine().run(self.creds);directory=self.root/"engine"
        result.update(wrapper_sha256=common.sha(runner.WRAPPER),evidence_scope="LIVE_JWT_POSTGREST_W1_RECOVERY_RAW_HTTP")
        raw=directory/"result.json";common.write_new(raw,result)
        pre=self.put("unitpre.json",recovery_meta("pre",common.stamp(result["started_at"])-timedelta(seconds=20)))
        now=common.stamp(result["finished_at"])+timedelta(seconds=10)
        post=self.put("unitpost.json",recovery_meta("post",now))
        runner._claim(directory,runner.WRAPPER,pre)
        common.write_new(directory/"started.json",{"run_id":protocol.RUN_ID})
        common.write_new(directory/"launcher-status.json",{"run_id":protocol.RUN_ID,"child_exit":0})
        digest=common.sha(raw);m,w=runner.validate_package()
        with patch.object(runner,"validate_package",return_value=(m,{**w,"live_permitted":True,"auth_start_approved":True})),patch.object(runner,"run_directory",return_value=directory),patch.object(common,"utcnow",return_value=now):
            final=runner.finalize(raw,pre,post,directory/"finalized.json",runner.WRAPPER)
            self.assertEqual(final["status"],"PASS_W1_RECOVERY_W16_DISPOSITION_BOUND_EVIDENCE")
            self.assertEqual(common.sha(raw),digest)
            with self.assertRaises(FileExistsError):runner.finalize(raw,pre,post,directory/"finalized.json",runner.WRAPPER)
    def test_transport_fixed_enum_families_and_redaction(self):
        for error,expected in ((socket.gaierror(-2,"PRIVATE"),"DNS_FAILURE"),(ssl.SSLCertVerificationError("PRIVATE"),"TLS_CERTIFICATE_REJECTED"),
            (ConnectionResetError("PRIVATE"),"CONNECTION_RESET"),(TimeoutError("PRIVATE"),"SOCKET_TIMEOUT"),
            (OSError(10065,"PRIVATE"),"NETWORK_UNREACHABLE"),(RuntimeError("PRIVATE"),"UNEXPECTED")):
            self.assertEqual(net.family(error),expected)
            self.assertNotIn("PRIVATE",str(net.TransportFailure("DNS",net.family(error))))
    def test_actual_DNS_failure_is_sanitized_and_no_connect(self):
        q=net.scope()["request_schedule"][0]
        with patch.object(net.socket,"getaddrinfo",side_effect=socket.gaierror(-2,"PRIVATE")),patch.object(net.socket,"socket") as sock:
            with self.assertRaises(net.TransportFailure) as error:net.HttpTransport.for_testing(12345).send(q,{}, {})
            self.assertEqual((error.exception.stage,error.exception.category),("DNS","DNS_FAILURE"));sock.assert_not_called()
    def test_late_DNS_after_wall_timeout_cannot_connect_or_send(self):
        release=threading.Event();done=threading.Event()
        actual_thread=threading.Thread;workers=[]
        def thread(*a,**k):
            value=actual_thread(*a,**k);workers.append(value);return value
        def dns(*a,**k):
            release.wait(2);done.set();return [(socket.AF_INET,socket.SOCK_STREAM,6,"",("127.0.0.1",12345))]
        with patch.object(net.socket,"getaddrinfo",side_effect=dns),patch.object(net.socket,"socket") as sock,patch.object(net.threading,"Thread",side_effect=thread):
            with self.assertRaises(net.TransportFailure) as error:net.HttpTransport.for_testing(12345,.03).send(net.scope()["request_schedule"][0],{}, {})
            self.assertEqual(error.exception.reason,protocol.Reason.TIMEOUT)
            release.set();workers[0].join(2);self.assertFalse(workers[0].is_alive());self.assertTrue(done.is_set());sock.assert_not_called()
    def test_diagnostic_schema_rejects_raw_unknown_or_unbound(self):
        r=self.engine().run(self.creds)
        r["transport_diagnostics"]=[{"request_id":"RC010","stage":"DNS","family":"PRIVATE"}]
        with self.assertRaises(protocol.Stop):protocol.validate_diagnostics(r)
        r["transport_diagnostics"]=[]
        r["auth_error_diagnostics"]=[{"message":"PRIVATE"}]
        with self.assertRaises(protocol.Stop):protocol.validate_diagnostics(r)
    def test_default_cli_quiet_unknown_args_and_no_live_input(self):
        with patch("getpass.getpass") as prompt,patch("sys.stdout",new=io.StringIO()):
            self.assertEqual(runner.main([]),0);prompt.assert_not_called()
        err=io.StringIO()
        with patch("sys.stderr",new=err),self.assertRaises(SystemExit):runner.main(["--credentials=PRIVATE"])
        self.assertNotIn("PRIVATE",err.getvalue())


    def test_journal_IO_failure_prevents_execute_and_no_recovery_lookup(self):
        e=self.engine()
        (self.root/"engine/pending-A_EXPIRED.json").write_text("existing synthetic marker")
        result=e.run(self.creds)
        self.assertEqual(result["diagnostic"]["reason"],"JOURNAL")
        self.assertNotIn("RC011",self.backend.calls);self.assertNotIn("RC012",self.backend.calls)
        self.assertNotIn("RC014",self.backend.calls)
    def test_transport_stage_matrix_TLS_SEND_HEADERS_READ_has_fixed_details(self):
        addresses=[(socket.AF_INET,socket.SOCK_STREAM,6,"",("127.0.0.1",12345))]
        for stage in ("TLS","SEND","HEADERS","READ"):
            sock=Mock();ctx=Mock();ctx.wrap_socket.return_value=sock
            conn=Mock();response=Mock();response.status=200;response.read.return_value=b"{}";conn.getresponse.return_value=response
            if stage=="TLS":ctx.wrap_socket.side_effect=ssl.SSLError("PRIVATE")
            elif stage=="SEND":conn.request.side_effect=BrokenPipeError("PRIVATE")
            elif stage=="HEADERS":conn.getresponse.side_effect=ConnectionResetError("PRIVATE")
            else:response.read.side_effect=ConnectionResetError("PRIVATE")
            with patch.object(net.socket,"getaddrinfo",return_value=addresses),patch.object(net.socket,"socket",return_value=sock),\
                 patch.object(net.ssl,"create_default_context",return_value=ctx),patch.object(net.http.client,"HTTPConnection",return_value=conn):
                with self.subTest(stage=stage),self.assertRaises(net.TransportFailure) as error:
                    net.HttpTransport().send(net.scope()["request_schedule"][0],{}, {})
                self.assertEqual(error.exception.stage,stage);self.assertNotIn("PRIVATE",str(error.exception))
    def test_factory_checks_age_hash_PID_before_client(self):
        for mode in ("age","hash","pid"):
            directory=self.root/mode;pre=self.put(mode+".json",recovery_meta("pre",common.utcnow()-timedelta(minutes=6) if mode=="age" else None))
            runner._claim(directory,runner.WRAPPER,pre)
            common.write_new(directory/"started.json",{"run_id":protocol.RUN_ID,"pid":os.getpid()+(1 if mode=="pid" else 0)})
            if mode=="hash":pre.write_text(pre.read_text()+" ")
            m,w=runner.validate_package()
            with patch.dict(os.environ,{"NOURA_W1_RECOVERY_PREFLIGHT":str(pre)}),\
                 patch.object(runner,"validate_package",return_value=(m,{**w,"live_permitted":True,"auth_start_approved":True})),\
                 patch.object(runner,"run_directory",return_value=directory),patch.object(protocol,"HttpTransport") as transport:
                with self.subTest(mode=mode),self.assertRaises(protocol.Stop):
                    protocol.Engine._live(directory,"sb_publishable_synthetic",runner.WRAPPER)
                transport.assert_not_called()
    def test_child_integration_synthetic_result_and_original_claim_immutable(self):
        pre=self.put("childpre.json",recovery_meta("pre"));directory=self.root/"child"
        runner._claim(directory,runner.WRAPPER,pre);digest=common.sha(directory/"claim.json")
        engine=self.engine()
        env={"NOURA_PROGRESS_W1_RECOVERY_LIVE":"approved","NOURA_W1_RECOVERY_RUN_ID":protocol.RUN_ID,
            "NOURA_W1_RECOVERY_M2_IDLE":"confirmed","NOURA_W1_RECOVERY_WRAPPER":str(runner.WRAPPER),
            "NOURA_W1_RECOVERY_PREFLIGHT":str(pre),"NOURA_W1_RECOVERY_PUBLIC_KEY":"sb_publishable_synthetic",
            **{"NOURA_W1_RECOVERY_"+a+"_"+k:v for a,c in self.creds.items() for k,v in (("EMAIL",c.email),("PASSWORD",c.password))}}
        m,w=runner.validate_package()
        with patch.dict(os.environ,env),patch.object(runner,"run_directory",return_value=directory),patch.object(protocol.Engine,"_live",return_value=engine):
            code=runner.child(SimpleNamespace(wrapper=runner.WRAPPER),m,{**w,"live_permitted":True,"auth_start_approved":True})
        self.assertEqual(code,0);result=common.read(directory/"result.json")
        self.assertEqual(result["evidence_scope"],"SYNTHETIC_NOT_LIVE_W1_RECOVERY")
        self.assertEqual(common.sha(directory/"claim.json"),digest);self.assertNotIn("PRIVATE",json.dumps(result))
    def test_transport_address_fallback_occurs_before_one_HTTP_send(self):
        addresses=[(socket.AF_INET,socket.SOCK_STREAM,6,"",("127.0.0.1",1)),(socket.AF_INET,socket.SOCK_STREAM,6,"",("127.0.0.1",2))]
        first,second=Mock(),Mock();first.connect.side_effect=ConnectionRefusedError("PRIVATE")
        conn=Mock();response=Mock();response.status=400;response.read.return_value=b'{"code":400}';conn.getresponse.return_value=response
        with patch.object(net.socket,"getaddrinfo",return_value=addresses),patch.object(net.socket,"socket",side_effect=[first,second]),\
             patch.object(net.http.client,"HTTPConnection",return_value=conn):
            r=net.HttpTransport.for_testing(12345).send(net.scope()["request_schedule"][0],{}, {})
        self.assertEqual(r.status,400);conn.request.assert_called_once()
        first.close.assert_called();second.connect.assert_called_once()


if __name__=="__main__":unittest.main()

