'use strict';

const byId = id => document.getElementById(id);
const node = (tag, value, className) => {
  const element = document.createElement(tag);
  if (value !== undefined) element.textContent = value;
  if (className) element.className = className;
  return element;
};
const tabs = [...document.querySelectorAll('[data-view]')];
const picker = byId('run-picker');
const openRounds = new Map();
const drawn = new Map();
let selected = '';
let state = null;
let detail = null;
let connectionError = false;
let selectionPending = false;
let detailError = '';
let refreshing = false;

function view(name, focus = false) {
  for (const tab of tabs) {
    const active = tab.dataset.view === name;
    byId(tab.dataset.view).hidden = !active;
    if (active) tab.setAttribute('aria-current', 'page');
    else tab.removeAttribute('aria-current');
  }
  if (focus) byId(`${name}-title`).focus();
}
for (const tab of tabs) tab.addEventListener('click', () => view(tab.dataset.view));

function badge(value, style) {
  const tone = style || ({ACCEPTED: 'good', PASS: 'good', BLOCKED: 'bad', FAIL: 'bad', NEEDS_FIX: 'bad',
    IN_PROGRESS: 'caution', READY_FOR_CHECKS: 'caution', UNVERIFIED: 'caution', PARTIAL: 'caution'})[value] || '';
  const labels = {ACCEPTED:'Đã nghiệm thu', PASS:'Đạt', BLOCKED:'Bị chặn', FAIL:'Không đạt',
    NEEDS_FIX:'Cần sửa', IMPLEMENTED:'Đã triển khai', LOCALLY_VERIFIED:'Đã kiểm cục bộ', DEV_VERIFIED:'Đã kiểm DEV', IN_PROGRESS:'Đang làm', READY_FOR_CHECKS:'Chờ kiểm tra',
    UNVERIFIED:'Chưa xác minh', PARTIAL:'Đang dở', PLANNED:'Chưa triển khai', READY:'Sẵn sàng'};
  return node('span', labels[value] ? `${labels[value]} · ${value}` : value || 'Chưa xác minh', `badge ${tone}`);
}

function workflowState(run) {
  const phase = run.phase || '';
  const retry = run.status === 'NEEDS_FIX' && /^round-\d+-(developer|checks|reviewer)$/.test(phase);
  const stopped = run.status === 'BLOCKED' || (run.status === 'NEEDS_FIX' && !retry);
  const ended = stopped || run.status === 'ACCEPTED';
  let step = 0;
  if (ended) step = 4;
  else if (/reviewer/.test(phase)) step = 3;
  else if (/check|validat/.test(phase)) step = 2;
  else if (/developer|apply|edit/.test(phase)) step = 1;
  else if (!run.status) step = -1;
  const labels = ['Chờ giao việc', 'AI thực hiện', 'Máy chạy kiểm tra', 'AI kiểm tra chéo',
    stopped ? 'Cần xử lý' : 'Đã kết thúc'];
  return {step, stopped, ended, retry, label: labels[step] || 'Chưa xác minh'};
}

function latestTaskView(run) {
  if (!run) return null;
  const {id, task_id, status, recorded_status, phase, source, unavailable, warnings, reason} = run;
  return {id, task_id, status, recorded_status, phase, source, unavailable, warnings, reason};
}

function pickerView(runs, selected, registryReady, connectionError) {
  if (!registryReady || connectionError) return {
    options:[{id:'',label:'Nguồn đang lỗi · chờ cập nhật'}], value:'', disabled:true
  };
  const options = runs.map(run => ({id:run.id,label:run.task_id ? `${run.task_id} · ${run.id}` : run.id}));
  if (selected && !runs.some(run => run.id === selected)) options.unshift({id:selected,label:`${selected} · ngoài danh sách hiện tại`});
  return {options:options.length ? options : [{id:'',label:'Chưa có lượt chạy'}],
    value:selected, disabled:!options.length};
}

function notices(messages) {
  const block = node('div');
  for (const message of messages) block.append(node('p', message, 'notice'));
  return block;
}

function list(items, render, empty) {
  if (!items.length) return node('p', empty || 'Chưa có mục ghi nhận.', 'muted');
  const result = node('ul');
  for (const item of items) {
    const row = node('li');
    row.append(render(item));
    result.append(row);
  }
  return result;
}

function card(title) {
  const result = node('article', undefined, 'card');
  result.append(node('h3', title));
  return result;
}

function update(id, data, render) {
  const key = JSON.stringify(data);
  if (drawn.get(id) === key) return;
  const container = byId(id);
  const active = document.activeElement;
  const focusKey = container.contains(active) ? active.dataset.focusKey : undefined;
  container.replaceChildren(render());
  if (focusKey) {
    const candidate = [...container.querySelectorAll('[data-focus-key]')].find(item => item.dataset.focusKey === focusKey);
    if (candidate) candidate.focus({preventScroll: true});
    else if (id === 'detail') picker.focus({preventScroll: true});
  }
  drawn.set(id, key);
}

function boardCards(items) {
  const group = node('div', undefined, 'cards');
  for (const item of items) {
    const entry = card(item.title);
    if (item.status) entry.append(badge(item.status));
    entry.append(node('p', item.note));
    if (item.task_id) entry.append(node('code', item.task_id));
    if (item.evidence) entry.append(node('p', item.evidence, 'evidence'));
    group.append(entry);
  }
  return items.length ? group : node('p', 'Chưa có mục ghi nhận.', 'muted');
}

function renderState() {
  if (!state) return;
  update('warnings', state.warnings, () => notices(state.warnings));
  const latest = latestTaskView(state.runs.find(run => run.source === 'scoped') || state.runs[0]);
  update('latest-task', [latest, connectionError, state.registry_ready, state.board?.next_steps.find(item => item.task_id === latest?.task_id)?.title], () => {
    if (connectionError || !state.registry_ready) return node('p', 'Chưa đọc được công việc mới nhất; dữ liệu đang chờ cập nhật.', 'notice');
    if (!latest) return node('p', 'Chưa đọc được lượt chạy mới nhất.', 'notice');
    const entry = card('Công việc mới nhất');
    const named = state.board?.next_steps.find(item => item.task_id === latest.task_id);
    const progress = workflowState(latest);
    entry.append(node('p', named?.title || latest.task_id || latest.id),
      node('p', `Giai đoạn ghi nhận: ${progress.label}`));
    entry.append(latest.unavailable ? badge('Chưa đọc được', 'caution')
      : progress.retry ? badge('Vòng sửa đang được ghi nhận', 'caution') : badge(latest.status));
    if (latest.source === 'fallback') entry.append(node('p', 'Bản chứng cứ lưu trữ · trạng thái theo bản lưu, thiếu phiếu task hoặc thời điểm hoạt động.', 'notice'));
    if (latest.recorded_status) entry.append(node('p', `Bản lưu ghi: ${latest.recorded_status} · chưa xác minh lại.`, 'evidence'));
    entry.append(notices(latest.warnings));
    if (latest.reason) entry.append(node('p', latest.reason, 'notice'));
    const button = node('button', 'Xem diễn biến và phản hồi');
    button.type = 'button';
    button.dataset.focusKey = 'latest-task-open';
    button.addEventListener('click', () => { selectRun(latest.id); view('workflow', true); });
    entry.append(button);
    return entry;
  });
  update('board', state.board, () => {
    const board = state.board;
    if (!board) return node('p', 'Bảng mốc dự án hiện chưa đọc được.', 'notice');
    const content = node('div');
    content.append(node('p', `Bảng dự án cập nhật ngày ${board.updated_on} · Hạn dự kiến ${board.deadline}`, 'muted'),
      node('p', `Phạm vi dự án · ${board.scope_source}`, 'evidence'), node('p', board.manager),
      boardCards(board.milestones), node('h2', 'Việc tiếp theo'), boardCards(board.next_steps));
    return content;
  });
  const runs = state.runs.map(({id, task_id, status, recorded_status, phase, source, unavailable, warnings, reason}) => ({id, task_id, status, recorded_status, phase, source, unavailable, warnings, reason}));
  const pickerModel = pickerView(runs, selected, state.registry_ready, connectionError);
  const pickerKey = JSON.stringify(pickerModel);
  if (drawn.get('picker') !== pickerKey) {
    picker.replaceChildren(...pickerModel.options.map(item => new Option(item.label,item.id)));
    picker.value = pickerModel.value;
    picker.disabled = pickerModel.disabled;
    drawn.set('picker', pickerKey);
  }
  update('runs', [runs, state.registry_ready, connectionError], () => {
    if (!state.registry_ready) return node('p', 'Danh sách tạm ẩn trong khi đăng ký lịch sử chưa đọc được.');
    if (!runs.length) return node('p', 'Chưa tìm thấy lượt chạy trong các nguồn đã cấu hình.');
    const history = node('div', undefined, 'stack');
    for (const run of runs) {
      const item = card(run.task_id || 'Lượt chạy');
      const row = node('div', undefined, 'run-row');
      const button = node('button', run.id);
      button.type = 'button';
      button.dataset.focusKey = run.id;
      button.setAttribute('aria-label', `Xem lượt chạy ${run.id}`);
      button.addEventListener('click', () => { selectRun(run.id); view('workflow', true); });
      row.append(button, connectionError ? badge('Dữ liệu cũ', 'caution')
        : run.unavailable ? badge('Chưa đọc được', 'caution')
        : workflowState(run).retry ? badge('Vòng sửa đang được ghi nhận', 'caution') : badge(run.status));
      item.append(row, notices(run.warnings));
      if (run.source === 'fallback') item.append(node('p', 'Bản chứng cứ lưu trữ · trạng thái theo bản lưu.', 'notice'));
      if (run.recorded_status) item.append(node('p', `Bản lưu ghi: ${run.recorded_status} · chưa xác minh lại.`, 'evidence'));
      if (run.reason) item.append(node('p', run.reason, 'notice'));
      history.append(item);
    }
    return history;
  });
  const attention = state.board?.attention;
  update('attention', attention, () => attention ? boardCards(attention) : node('p', 'Chưa đọc được lưu ý của dự án.'));
}

function stageRail(run) {
  const progress = workflowState(run);
  const stopped = progress.stopped;
  const steps = ['Chờ', 'Triển khai', 'Kiểm tra', 'Đánh giá', stopped ? 'Dừng' : 'Kết thúc'];
  const current = progress.step;
  const rail = node('ol', undefined, 'rail');
  rail.setAttribute('aria-label', 'Các bước của lượt chạy');
  steps.forEach((step, index) => {
    const item = node('li', step);
    if (current === index) {
      item.setAttribute('aria-current', 'step');
      item.textContent += ' · Hiện tại';
      if (stopped) item.classList.add('blocked');
    }
    rail.append(item);
  });
  return rail;
}

function checkList(checks, expected = []) {
  const all = [...checks, ...expected.filter(id => !checks.some(check => check.id === id)).map(id => ({id}))];
  return list(all, check => {
    const line = node('span');
    line.append(node('code', check.id), document.createTextNode(' · '));
    if (check.exit_code === undefined) line.append(badge('Chưa có kết quả', 'caution'));
    else line.append(badge(`Mã thoát ${check.exit_code}`, check.exit_code === 0 ? 'good' : 'bad'));
    return line;
  }, 'Chưa ghi nhận kết quả kiểm tra.');
}

function sessionPanel(title, session, provenance, archived = false) {
  const panel = card(title);
  if (!session) {
    panel.append(node('p', 'Chưa có báo cáo hoàn tất.', 'muted'));
    return panel;
  }
  const report = session.report;
  panel.append(badge(report.status, archived ? 'caution' : undefined), node('p', `Phiên CLI · ${session.thread_id}`, 'evidence'),
    node('p', provenance, 'muted'), node('p', report.summary, 'keep-lines'), node('h3', 'Nhận xét'),
    list(report.findings, finding => node('span', finding, 'keep-lines')), node('h3', 'Tiêu chí'));
  panel.append(list(report.criteria, criterion => {
    const entry = node('div');
    entry.append(node('code', criterion.id), document.createTextNode(' '), badge(criterion.result, archived ? 'caution' : undefined),
      node('p', criterion.evidence, 'keep-lines'));
    return entry;
  }));
  return panel;
}

function showRun(run) {
  const root = node('div', undefined, 'stack');
  const header = card(run.task_id);
  const source = {scoped: 'Thư mục NOURA', legacy: 'Lịch sử đã đăng ký', fallback: 'Bản chứng cứ lưu trữ'}[run.source];
  const progress = workflowState(run);
  header.append(progress.retry ? badge('Vòng sửa đang được ghi nhận', 'caution') : badge(run.status),
    node('p', `Giai đoạn ghi nhận: ${progress.label}`), node('p', `Lượt chạy ${run.id} · ${source}`),
    node('p', `Chế độ ${run.mode} · Pha ${run.phase || 'chưa ghi nhận'}`, 'evidence'));
  if (run.baseline_sha) header.append(node('p', `SHA gốc · ${run.baseline_sha}`, 'evidence'));
  if (run.continued_from) header.append(node('p', `Tiếp nối lượt ${run.continued_from}`));
  if (run.evidence_path) header.append(node('p', run.evidence_path, 'evidence'));
  if (run.recorded_status) header.append(node('p', `Bản lưu ghi: ${run.recorded_status} · chưa xác minh lại với phiếu task gốc.`, 'notice'));
  if (run.age_seconds !== null) {
    const age = run.age_seconds;
    const displayAge = age < 60 ? `${age} giây` : age < 3600 ? `${Math.floor(age / 60)} phút` : `${Math.floor(age / 3600)} giờ`;
    header.append(node('p', `Cập nhật hồ sơ gần nhất cách đây khoảng ${displayAge}.`, 'evidence'));
  }
  if (run.reason) header.append(node('p', run.reason, 'notice'));
  if (run.status === 'IN_PROGRESS' || progress.retry) {
    const recent = run.age_seconds !== null && run.age_seconds < 120;
    header.append(node('p', recent ? 'Hồ sơ vừa có cập nhật.' : 'Hồ sơ chưa kết thúc · chưa xác nhận còn chạy.', recent ? 'muted' : 'notice'));
  }
  header.append(stageRail(run), notices(run.warnings));
  root.append(header);
  const task = run.task;
  const packet = card('Gói công việc của phiên quản lý');
  if (task) {
    const named = state?.board?.next_steps.find(item => item.task_id === run.task_id);
    if (named) packet.append(node('p', named.title), node('p', named.note));
    packet.append(node('p', `${task.criteria.length} tiêu chí nghiệm thu · ${task.allowed_paths.length} tệp được phép sửa · ${task.check_ids.length} phép kiểm tra`));
    const original = node('details');
    const packetKey = `packet:${run.id}`;
    original.open = openRounds.get(packetKey) ?? false;
    const summary = node('summary', 'Mở nội dung giao việc gốc và phạm vi chi tiết');
    summary.dataset.focusKey = packetKey;
    summary.addEventListener('click', () => openRounds.set(packetKey, !original.open));
    original.append(summary, node('p', task.objective, 'keep-lines'), node('h3', 'Tiêu chí công việc'),
      list(task.criteria, criterion => node('span', `${criterion.id} · ${criterion.description}`)),
      node('h3', 'Đường dẫn được phép sửa'), list(task.allowed_paths, path => node('code', path)),
      node('h3', 'Kiểm tra dự kiến'), list(task.check_ids, id => node('code', id)));
    packet.append(original);
  } else packet.append(node('p', 'Nguồn hiện tại thiếu gói công việc.'));
  root.append(packet);
  const changes = card('Đường dẫn thay đổi ghi trong checkpoint');
  const paths = [...new Set([...run.changed_paths, ...run.rounds.flatMap(round => round.changed_paths)])];
  changes.append(list(paths, path => node('code', path)));
  root.append(changes);
  const initial = card('Kiểm tra đầu lượt');
  initial.append(checkList(run.initial_checks, run.mode === 'Audit' ? task?.check_ids : []));
  if (run.mode === 'Audit' || run.initial_checks.length) root.append(initial);
  if (!run.rounds.length) root.append(node('p', 'Chưa có vòng được ghi vào checkpoint.', 'muted'));
  for (const round of run.rounds) {
    const details = node('details');
    const key = `${run.id}/${round.round}`;
    details.open = openRounds.get(key) ?? (round === run.rounds.at(-1));
    const heading = node('summary', `Vòng ${round.round}${round.reviewer ? ` · ${round.reviewer.report.status}` : ''}`);
    heading.dataset.focusKey = key;
    heading.addEventListener('click', () => openRounds.set(key, !details.open));
    const panels = node('div', undefined, 'round-grid');
    const checks = card('Kết quả kiểm tra');
    checks.append(checkList(round.checks, task?.check_ids), node('h3', 'Đường dẫn thực tế'),
      list(round.changed_paths, path => node('code', path)));
    panels.append(sessionPanel('AI thực hiện', round.developer, run.continued_from ? 'Báo cáo được giữ trong lượt tiếp nối.' : 'Báo cáo của phiên triển khai.', run.source === 'fallback'),
      checks, sessionPanel('AI kiểm tra chéo', round.reviewer, run.continued_from && round === run.rounds.at(-1) ? 'Phiên đánh giá của lượt tiếp nối.' : 'Báo cáo của phiên đánh giá.', run.source === 'fallback'));
    details.append(heading, panels);
    root.append(details);
  }
  return root;
}

function renderDetail() {
  const shown = detail && {...detail, age_seconds: detail.age_seconds === null ? null : Math.floor(detail.age_seconds / 15) * 15};
  update('detail', [shown, selected, connectionError, detailError, selectionPending], () => {
    if (connectionError) return notices(['Chi tiết lượt chạy đã cũ vì lần làm mới thất bại.']);
    if (detailError) return notices([detailError]);
    if (selectionPending) return node('p', 'Đang đọc lượt chạy…');
    if (!shown) return node('p', 'Chọn một lượt chạy để xem chi tiết.');
    return showRun(shown);
  });
}

function selectRun(id) {
  if (id === selected) return;
  selected = id;
  detail = null;
  detailError = '';
  selectionPending = Boolean(id);
  renderState();
  renderDetail();
  refresh();
}
picker.addEventListener('change', () => selectRun(picker.value));

async function get(path) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8000);
  try {
    const response = await fetch(path, {cache: 'no-store', signal: controller.signal});
    return {ok: response.ok, data: await response.json()};
  } finally {
    clearTimeout(timeout);
  }
}

function invalidateDetail(messages) {
  detail = null;
  selectionPending = false;
  detailError = `Chi tiết lượt chạy cần tải lại. ${messages?.join(' ') || 'Sẽ thử lại khi làm mới.'}`;
  renderDetail();
}

async function refresh() {
  if (refreshing) return;
  refreshing = true;
  const indicator = byId('connection');
  try {
    const response = await get('/api/state');
    if (!response.ok || !Array.isArray(response.data.runs)) throw new Error('state');
    state = response.data;
    connectionError = false;
    indicator.textContent = 'Đã tải dữ liệu dashboard';
    indicator.className = 'badge good';
    byId('last-refresh').textContent = `Lần tải thành công · ${new Date().toLocaleTimeString('vi-VN')}`;
    if (!selected) selected = state.runs.find(run => run.source === 'scoped' && !run.unavailable)?.id
      || state.runs.find(run => !run.unavailable)?.id || state.runs[0]?.id || '';
    renderState();
    const requested = selected;
    if (!requested) return;
    const listed = state.runs.find(run => run.id === requested);
    if (!state.registry_ready || listed?.unavailable) {
      invalidateDetail(state.registry_ready ? listed?.warnings : state.warnings);
      return;
    }
    // The catalog can invalidate the previous detail before the next request finishes.
    if (!listed || detail && (listed.status !== detail.status || listed.source !== detail.source)) {
      invalidateDetail(listed?.warnings);
    }
    let result;
    try {
      result = await get(`/api/runs/${encodeURIComponent(requested)}`);
    } catch {
      result = {ok: false, data: {}};
    }
    if (selected === requested) {
      if (result.ok && result.data.id === requested) {
        detail = result.data;
        selectionPending = false;
        detailError = '';
      } else invalidateDetail(result.data.warnings);
    }
  } catch {
    connectionError = true;
    detail = null;
    indicator.textContent = 'Làm mới thất bại · dữ liệu cũ';
    indicator.className = 'badge bad';
    renderState();
  } finally {
    refreshing = false;
    renderDetail();
  }
}
refresh();
setInterval(refresh, 3000);
