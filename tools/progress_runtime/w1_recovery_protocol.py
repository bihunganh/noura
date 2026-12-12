"""Approved recovery scope, no original source mutation or runtime monkeypatch."""
import os
from pathlib import Path

import r0_runner as common
import w1_protocol as frozen
import w1_auth_diagnostics as auth
from w1_recovery_transport import HttpTransport,TransportFailure,scope,SCOPE,SCOPE_SHA,STAGES,FAMILIES

Credential,Stop,Reason=frozen.Credential,frozen.Stop,frozen.Reason
check,same=frozen.check,frozen.same
PARENT_RUN_ID="6e4a8306-5fba-447a-bd8a-87cf374cd286"
ORIGINAL_RUN_ID="80347497-532d-49e0-990d-f627a16c1424"
RUN_ID="20b17311-ce0a-41fd-a191-d0cf317d15ce"
_LIVE_CONSTRUCTION=object()
CHECKS=("VERIFY_RETAINED25","RECONCILE_OLD_EXPIRY","W16_RECHECK","D01","D02","FINAL_VERIFY")


class Observer:
    def __init__(self,transport):
        self.transport=transport;self.synthetic=transport.synthetic;self.auth_errors=[];self.transport_errors=[]
    def send(self,q,headers,payload,discard=False):
        try:response=self.transport.send(q,headers,payload,discard=discard)
        except TransportFailure as error:
            self.transport_errors.append({"request_id":q["id"],"stage":error.stage,"family":error.category})
            raise
        if q["channel"]=="auth" and type(response.status) is int and 400<=response.status<=599:
            self.auth_errors.append({"request_id":q["id"],"actor":q["actor"],"operation":q["operation"],
                                     **auth.classify_auth_failure(response.status,response.body)})
        return response


class Engine(frozen.Engine):
    @classmethod
    def _make(cls,transport,directory,key,clock,live,*,_permit_token=None):
        path=Path(directory).resolve()
        if live:check(_permit_token is _LIVE_CONSTRUCTION)
        else:
            check(transport.synthetic is True)
            check(not {"m3-w1-live","m3-r0-live","m3-w1-recovery-live"}.intersection(p.casefold() for p in path.parts))
            check(not path.exists() or (path.is_dir() and not any(path.iterdir())),Reason.JOURNAL)
            if isinstance(transport,HttpTransport):check(transport.host=="127.0.0.1" and not transport.tls)
        observer=Observer(transport)
        obj=super()._make(observer,path,key,clock,live)
        obj.m=scope();obj.plan=obj.m["request_schedule"];obj.by_id={q["id"]:q for q in obj.plan}
        obj.commands=obj.m["commands"];obj.context={"A":"UTC","B":"UTC"}
        obj.cases={s:"NOT_RUN" for s in CHECKS}
        obj.m["date_selection"]=frozen.scope()["date_selection"]
        obj.case_last={s:max(i for i,q in enumerate(obj.plan) if q["stage"]==s) for s in CHECKS}
        obj.observer=observer;obj.journals={}
        return obj

    @classmethod
    def _live(cls,directory,key,wrapper_path):
        from w1_recovery_runner import validate_package,_permit,run_directory
        import w1_recovery_metadata as metadata
        m,w=validate_package(wrapper_path);_permit(w)
        path=Path(directory).resolve();check(path==run_directory(m["run_id"]),Reason.JOURNAL)
        claim,marker=common.read(path/"claim.json"),common.read(path/"started.json")
        check(claim["wrapper_sha256"]==common.sha(wrapper_path) and claim["scope_sha256"]==SCOPE_SHA and
              claim["run_id"]==marker["run_id"]==RUN_ID and claim["parent_run_id"]==PARENT_RUN_ID and
              marker["pid"]==os.getpid() and not (path/"result.json").exists())
        pre=Path(os.environ["NOURA_W1_RECOVERY_PREFLIGHT"])
        check(claim["preflight_sha256"]==common.sha(pre),Reason.SCOPE)
        observed=metadata.validate(common.read(pre),"pre")
        obj=cls._make(HttpTransport(),path,key,frozen.Clock(),True,_permit_token=_LIVE_CONSTRUCTION)
        obj.preflight_observed=observed
        return obj

    def guard(self,q,headers,payload,recovery=False,cleanup=False):
        auth_count=sum(t["channel"]=="auth" for t in self.trace)
        check(len(self.trace)<31 and (auth_count<6 if q["channel"]=="auth" else len(self.trace)-auth_count<25))
        super().guard(q,headers,payload,recovery,cleanup)

    def _journal_value_for(self,alias):
        c=self.commands[alias]
        return {"run_id":RUN_ID,"command":alias,"key":c["key"],"canonical_envelope":c["canonical_envelope"],"envelope_sha256":c["envelope_sha256"]}

    def _request(self,q,credentials,recovery=False,cleanup=False):
        self.active=q["id"]
        if q.get("action")=="execute":
            headers,payload=self._wire(q,credentials)
            self.guard(q,headers,payload,recovery,cleanup)
            # Before transport; proof/credentials never journaled.
            try:common.write_new(self.directory/("pending-"+q["command"]+".json"),self._journal_value_for(q["command"]))
            except Exception:raise Stop(Reason.JOURNAL) from None
            self.journals[q["command"]]="PENDING"
        return super()._request(q,credentials,recovery,cleanup)

    def _rpc(self,q,value,recovery=False):
        outcome=super()._rpc(q,value,recovery)
        alias=q.get("command")
        state=("RESOLVED_APPLIED" if outcome=="applied" else
               "RESOLVED_EXPECTED_EXPIRY_REJECTION" if q["id"]=="RC011" and outcome=="rejected" else None)
        if state and self.journals.get(alias)=="PENDING":
            source=self.directory/("pending-"+alias+".json")
            check(same(common.read(source),self._journal_value_for(alias)),Reason.JOURNAL)
            target=self.directory/("resolved-"+alias+".json")
            check(not target.exists(),Reason.JOURNAL);source.rename(target);self.journals[alias]=state
        return outcome

    def _wait_expiry(self):
        proof=self.proofs["A_EXPIRED"];remaining=302-(self.clock.monotonic()-proof.received)
        reserve=sum(q["id"] not in self.used for q in self.plan)*15+60
        check(remaining>0 and self.elapsed()+remaining+reserve<1140,Reason.TIMEBOX)
        check(all(self._session(a).remaining(self.clock)>remaining+reserve for a in common.OWNERS),Reason.TOKEN_TIME)
        while self.clock.monotonic()-proof.received<302:
            self._progress("WAITING_EXPIRY");self.clock.sleep(min(30,302-(self.clock.monotonic()-proof.received)))
        self.waited=self.clock.monotonic()-proof.received

    def _recover(self,q,credentials):
        slot=self.m["failure_policy"]["recovery_slots"].get(q["id"])
        if slot is None or slot in self.used or q["id"] not in self.used:return
        if q["actor"] not in self.sessions or not self.sessions[q["actor"]].verified:return
        self.recovery_slot=slot
        try:
            outcome=self._request(self.by_id[slot],credentials,recovery=True)
            self.recovery={"status":"BOUND_LOOKUP","request_id":slot,"outcome":outcome}
        except Exception:self.recovery={"status":"NOT_CONFIRMED","request_id":slot}

    def run(self,credentials):
        check(set(credentials)=={"A","B"})
        normal_done=False;q=None
        try:
            for i,q in enumerate(self.plan):
                if q.get("operation")=="logout_local":continue
                stage=q["stage"]
                if stage=="D01":check(all(self.cases[s]=="PASS" for s in CHECKS[:3]))
                if stage=="D02":check(self.cases["D01"]=="PASS")
                if q.get("action") in {"preview","execute"}:
                    check(all(self._session(a).remaining(self.clock)>30 for a in common.OWNERS),Reason.TOKEN_TIME)
                    if q["id"]=="RC010":check(all(self._session(a).remaining(self.clock)>=1260 for a in common.OWNERS),Reason.TOKEN_TIME)
                self._request(q,credentials)
                if stage in self.case_last and i==self.case_last[stage]:self.cases[stage]="PASS"
                self._progress("RUNNING")
                if q["id"]=="RC010":self._wait_expiry()
            normal_done=all(v=="PASS" for v in self.cases.values())
        except Exception as error:
            self.reason=error.reason if isinstance(error,Stop) else Reason.UNEXPECTED
            failed=self.active;self.stopped=True
            if q is not None:
                if q["stage"] in self.cases:self.cases[q["stage"]]="FAIL"
                self._recover(q,credentials)
            self.active=failed
        finally:
            failed=self.active;self.stopped=True;self._cleanup(credentials)
            if normal_done and not self.cleanup_exact:self.reason=Reason.CLEANUP;self.active=self.cleanup_failure_at
            else:self.active="COMPLETE" if normal_done else failed
        passed=normal_done and self.cleanup_exact and all(v=="LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF" for v in self.cleanup.values())
        result={"status":"AWAITING_ADMIN_POSTFLIGHT" if passed else "STOPPED_NOT_PASS_RECOVERY",
          "evidence_scope":"LIVE_JWT_POSTGREST_W1_RECOVERY_RAW_HTTP" if self.live else "SYNTHETIC_NOT_LIVE_W1_RECOVERY",
          "run_id":RUN_ID,"parent_run_id":PARENT_RUN_ID,"scope_sha256":SCOPE_SHA,
          "checks":self.cases,"cleanup":self.cleanup,"request_trace":self.trace,
          "diagnostic":{"request_id":self.active,"reason":self.reason.value},
          "auth_error_diagnostics":self.observer.auth_errors,"transport_diagnostics":self.observer.transport_errors,
          "recovery":self.recovery,"journals":self.journals,"verified_receipt_commands":sorted(self.receipts),
          "expiry_wait_seconds":self.waited,"old_expired_attempt_retired":False,"old_W16_failed_record_immutable":True,
          "flutter_write_gate":False,"storage_operations":0,"session_revocation_proven":False,"sdk_writer_e2e_proven":False,
          "started_at":self.started,"finished_at":self.clock.now().isoformat()}
        self.sessions.clear();self.proofs.clear()
        return result


def validate_diagnostics(result):
    plan={q["id"]:q for q in scope()["request_schedule"]}
    trace={t["request_id"]:t for t in result["request_trace"]}
    errors=result["auth_error_diagnostics"];network=result["transport_diagnostics"]
    check(isinstance(errors,list) and len(errors)<=6 and isinstance(network,list) and len(network)<=31,Reason.FORMAT)
    seen=set()
    for item in errors:
        check(set(item)=={"request_id","actor","operation","version","http_status","body_state","code_source","error_code","classification"},Reason.FORMAT)
        q=plan.get(item["request_id"]);t=trace.get(item["request_id"])
        check(q is not None and t is not None and q["channel"]=="auth" and item["request_id"] not in seen and
              item["actor"]==q["actor"] and item["operation"]==q["operation"] and type(item["http_status"]) is int and
              400<=item["http_status"]<=599 and item["http_status"]==t["http_status"],Reason.BINDING)
        seen.add(item["request_id"])
        check(item["version"]==auth.VERSION and item["body_state"] in {"ABSENT","INVALID_TYPE","EMPTY","TOO_LARGE","INVALID_UTF8","INVALID_JSON_OBJECT","JSON_OBJECT"} and
              item["code_source"] in {"NONE","ERROR_CODE","CODE","OAUTH_ERROR","CONFLICT","MULTIPLE_MATCHING"} and
              item["error_code"] in {c.upper() for c in auth._CODES|auth._OAUTH}|{"ABSENT","UNKNOWN"} and
              item["classification"] in {"UNCLASSIFIED_HTTP_ERROR","STATUS_CONFLICT","INVALID_CODE_FIELD","CONFLICTING_CODES","UNKNOWN_CODE","AUTH_ERROR_CODE","OAUTH_ERROR_CODE"},Reason.FORMAT)
    check(seen=={t["request_id"] for t in result["request_trace"] if t["channel"]=="auth" and type(t["http_status"]) is int and 400<=t["http_status"]<=599},Reason.BINDING)
    seen=set()
    for item in network:
        check(set(item)=={"request_id","stage","family"} and item["request_id"] in plan and item["request_id"] in trace and
              item["request_id"] not in seen and trace[item["request_id"]]["http_status"] is None and
              item["stage"] in STAGES and item["family"] in FAMILIES,Reason.FORMAT)
        seen.add(item["request_id"])

