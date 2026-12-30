"""Single-attempt fixed-DEV transport; enum-only failure diagnostics."""
import errno
import http.client
import queue
import socket
import ssl
import threading

import r0_runner as common
import w1_protocol as frozen

STAGES = {"DNS","CONNECT","TLS","SEND","HEADERS","READ"}
FAMILIES = {"DNS_FAILURE","TLS_CERTIFICATE_REJECTED","TLS_FAILURE","SOCKET_TIMEOUT",
            "CONNECTION_RESET","CONNECTION_REFUSED","CONNECTION_BROKEN",
            "NETWORK_UNREACHABLE","NETWORK_OS_ERROR","HTTP_PROTOCOL_FAILURE","BODY_LIMIT","UNEXPECTED"}
SCOPE = common.REPO / "docs/m3/PROGRESS_M3_W1_RECOVERY_MANIFEST_20261207.json"
SCOPE_SHA = "aaf6913aab7729f81b2e070f53cc482c711002e707cce9935a784a25da0cdfb4"


def scope():
    frozen.check(common.sha(SCOPE)==SCOPE_SHA,frozen.Reason.SCOPE)
    return common.read(SCOPE)


def family(error):
    if isinstance(error,socket.gaierror): return "DNS_FAILURE"
    if isinstance(error,ssl.SSLCertVerificationError): return "TLS_CERTIFICATE_REJECTED"
    if isinstance(error,ssl.SSLError): return "TLS_FAILURE"
    if isinstance(error,(TimeoutError,socket.timeout)): return "SOCKET_TIMEOUT"
    if isinstance(error,ConnectionResetError): return "CONNECTION_RESET"
    if isinstance(error,ConnectionRefusedError): return "CONNECTION_REFUSED"
    if isinstance(error,BrokenPipeError): return "CONNECTION_BROKEN"
    if isinstance(error,OSError):
        if getattr(error,"errno",None) in {errno.ENETUNREACH,errno.EHOSTUNREACH,10051,10065} or getattr(error,"winerror",None) in {10051,10065}:
            return "NETWORK_UNREACHABLE"
        return "NETWORK_OS_ERROR"
    if isinstance(error,http.client.HTTPException): return "HTTP_PROTOCOL_FAILURE"
    return "UNEXPECTED"


class TransportFailure(frozen.Stop):
    def __init__(self,stage,category,wall_timeout=False):
        self.stage = stage if stage in STAGES else "DNS"
        self.category = category if category in FAMILIES else "UNEXPECTED"
        super().__init__(frozen.Reason.TIMEOUT if wall_timeout else frozen.Reason.TRANSPORT)


class HttpTransport:
    synthetic=False

    def __init__(self):
        self.host,self.port,self.tls,self.timeout=frozen.HOST,443,True,15

    @classmethod
    def for_testing(cls,port,timeout=15):
        frozen.check(type(port) is int and 0<port<65536 and 0<timeout<=15)
        obj=cls();obj.host,obj.port,obj.tls,obj.synthetic,obj.timeout="127.0.0.1",port,False,True,timeout
        return obj

    def send(self,q,headers,payload,discard=False):
        frozen.check((self.synthetic is True and self.host=="127.0.0.1" and not self.tls and 0<self.timeout<=15) or
                     (self.synthetic is False and self.host==frozen.HOST and self.port==443 and self.tls and self.timeout==15))
        plan={r["id"]:r for r in scope()["request_schedule"]}
        frozen.check(q.get("id") in plan and frozen.same(q,plan[q["id"]]))
        result=queue.Queue(maxsize=1);cancel=threading.Event();gate=threading.Lock()
        state={"stage":"DNS","sock":None,"conn":None}
        body=None if payload is None else common.canonical(payload).encode("utf-8")
        captured=dict(headers)
        method,path=q["method"],q["path"]
        def worker():
            try:
                # DNS once; address fallback only before reserving HTTP send.
                addresses=socket.getaddrinfo(self.host,self.port,type=socket.SOCK_STREAM)
                if cancel.is_set(): return
                last_error=None
                for af,kind,proto,_,address in addresses:
                    if cancel.is_set(): return
                    state["stage"]="CONNECT";sock=socket.socket(af,kind,proto)
                    state["sock"]=sock;sock.settimeout(self.timeout)
                    try:sock.connect(address)
                    except OSError as error:
                        sock.close();last_error=error;continue
                    break
                else:
                    if last_error is not None:raise last_error
                    raise socket.gaierror("No address")
                if cancel.is_set(): return
                if self.tls:
                    state["stage"]="TLS"
                    sock=ssl.create_default_context().wrap_socket(sock,server_hostname=self.host)
                    state["sock"]=sock
                if cancel.is_set(): return
                conn=http.client.HTTPConnection(self.host,self.port,timeout=self.timeout)
                conn.auto_open=0  # Closing a timed-out socket can never auto-connect.
                conn.sock=sock;state["conn"]=conn
                with gate:
                    if cancel.is_set(): return
                    state["stage"]="SEND"  # Reserved sends can still arrive late.
                conn.request(method,path,body=body,headers=captured)
                state["stage"]="HEADERS";response=conn.getresponse()
                state["stage"]="READ";raw=response.read(frozen.MAX_BODY+1)
                if len(raw)>frozen.MAX_BODY:
                    result.put(TransportFailure("READ","BODY_LIMIT"));return
                result.put(frozen.Response(response.status,None if discard else raw))
            except Exception as error:
                if not cancel.is_set():result.put(TransportFailure(state["stage"],family(error)))
            finally:
                if state["conn"] is not None:state["conn"].close()
                elif state["sock"] is not None:state["sock"].close()
        threading.Thread(target=worker,daemon=True).start()
        try:
            outcome=result.get(timeout=self.timeout)
        except queue.Empty:
            with gate:cancel.set();stage=state["stage"]
            if state["conn"] is not None:state["conn"].close()
            elif state["sock"] is not None:state["sock"].close()
            raise TransportFailure(stage,"SOCKET_TIMEOUT",True) from None
        if isinstance(outcome,TransportFailure):raise outcome from None
        return outcome

