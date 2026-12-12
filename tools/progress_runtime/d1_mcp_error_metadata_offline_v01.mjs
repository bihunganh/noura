// Pure response/error projection. No fetch, server, credentials or side effects.
const slots = new Set(['PROJECT_PRE','PROJECT_POST','NAMESPACE_PRE','NAMESPACE_READY',
  'NAMESPACE_POST','AUDIT_PRE','AUDIT_READY','AUDIT_DENY','AUDIT_RPC','AUDIT_POST',
  'APPLY_DENY','APPLY_RPC']);
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const ray = /^[0-9a-f]{16}-[A-Z]{3}$/;
const correlationHeaders = ['sb-request-id','x-request-id','cf-ray'];
const need = value => { if (!value) throw new TypeError('MCP_METADATA_REJECTED'); };

function contextCopy(value) {
  need(value && typeof value === 'object' && !Array.isArray(value));
  need(Object.keys(value).sort().join(',') === 'request_sha256,run_id,slot');
  need(typeof value.run_id === 'string' && uuid.test(value.run_id));
  need(typeof value.slot === 'string' && slots.has(value.slot));
  need(typeof value.request_sha256 === 'string' && /^[0-9a-f]{64}$/.test(value.request_sha256));
  return {run_id:value.run_id,slot:value.slot,request_sha256:value.request_sha256};
}

function validCorrelation(header, value) {
  return typeof value === 'string' && value.length <= 64 &&
    (header === 'cf-ray' ? ray.test(value) : uuid.test(value));
}

export function captureResponseMetadata(response, context) {
  const binding = contextCopy(context);
  let status;
  try { status = response?.status; } catch { /* No getter error text retained. */ }
  const httpStatus = Number.isInteger(status) && status >= 100 && status <= 599 ? status : null;
  let correlation = null, correlationDropped = false;
  for (const header of correlationHeaders) {
    let value;
    try { value = response?.headers?.get(header); }
    catch { correlationDropped = true; continue; }
    if (value == null || value === '') continue;
    if (validCorrelation(header,value)) {
      correlation = Object.freeze({header,value});
      break;
    }
    correlationDropped = true;
  }
  return Object.freeze({kind:'NOURA_MCP_RESPONSE_METADATA_V01',...binding,
    http_status:httpStatus,correlation,correlation_dropped:correlationDropped});
}

function snapshotCopy(value, binding) {
  if (value === null) return null;
  need(value && typeof value === 'object' && !Array.isArray(value));
  need(Object.keys(value).sort().join(',') ===
    'correlation,correlation_dropped,http_status,kind,request_sha256,run_id,slot');
  need(value.kind === 'NOURA_MCP_RESPONSE_METADATA_V01');
  for (const key of ['run_id','slot','request_sha256']) need(value[key] === binding[key]);
  need(value.http_status === null || Number.isInteger(value.http_status) && value.http_status >= 100 && value.http_status <= 599);
  need(typeof value.correlation_dropped === 'boolean');
  let correlation = null;
  if (value.correlation !== null) {
    const c = value.correlation;
    need(c && typeof c === 'object' && Object.keys(c).sort().join(',') === 'header,value');
    need(correlationHeaders.includes(c.header) && validCorrelation(c.header,c.value));
    correlation = {header:c.header,value:c.value};
  }
  return {...binding,http_status:value.http_status,correlation,
    correlation_dropped:value.correlation_dropped};
}

export function errorResult(error, context, captured = null) {
  const binding = contextCopy(context);
  const metadata = snapshotCopy(captured,binding);
  let knownMessage = false;
  try { knownMessage = error?.message === 'Failed to check user auth status'; }
  catch { /* No arbitrary error text/getter output is retained. */ }
  const status = metadata?.http_status ?? null;
  const code = knownMessage ? 'AUTH_STATUS_CHECK_FAILED' :
    status === 401 || status === 403 ? 'HTTP_AUTH_REJECTED' : 'UNKNOWN_MCP_ERROR';
  const safe = {
    kind:'NOURA_MCP_ERROR_METADATA_V01',...binding,code,http_status:status,
    correlation:metadata?.correlation ?? null,
    correlation_dropped:metadata?.correlation_dropped ?? false,
    response_metadata_captured:metadata !== null,
    phase:metadata === null ? 'STATUS_UNKNOWN' : 'AFTER_RESPONSE_OBJECT',
    // Diagnostic context, not proof of request delivery or execution authority.
    project_management_delivery_proven:false,
    live_allowed:false,mutation_allowed:false,retry_allowed:false,
    reauth_allowed:false,runtime_gate:false,raw_retained:false,
  };
  // Return an explicit CallToolResult. Throwing Error again loses metadata in
  // the frozen SDK's enumerateError(name,message) path.
  return {isError:true,content:[{type:'text',text:JSON.stringify({error:safe})}]};
}

export async function retainFailure(invoke, context, metadataProvider) {
  const binding = contextCopy(context);
  need(typeof invoke === 'function' && typeof metadataProvider === 'function');
  try { return await invoke(); }
  catch (error) {
    try { return errorResult(error,binding,metadataProvider()); }
    catch { return errorResult(error,binding,null); }
  }
}
