const EXPECTED_ID = 'pcabhefllchadbcpaehdmgkjfnbpalgl';
const HOST = 'local.chromeprotab.check';
const MARK = { ok: '✓', fail: '✗', info: '·' };

const results = [];
const add = (required, name, status, detail) => results.push({ required, name, status, detail });

async function attempt(required, name, fn) {
  try {
    const [status, detail] = await fn();
    add(required, name, status, detail);
  } catch (e) {
    add(required, name, 'fail', String(e?.message ?? e));
  }
}

const tail = (s) => (s ? `있음(끝 4자리 ${s.slice(-4)})` : '없음');

function nativeRoundTrip() {
  return new Promise((resolve) => {
    let port;
    let done = false;
    const finish = (status, detail) => {
      if (done) return;
      done = true;
      try { port?.disconnect(); } catch {}
      resolve([status, detail]);
    };
    try {
      port = chrome.runtime.connectNative(HOST);
    } catch (e) {
      finish('fail', String(e?.message ?? e));
      return;
    }
    port.onMessage.addListener((m) => {
      if (m?.type !== 'pong') return finish('fail', `예상 밖 응답: ${JSON.stringify(m).slice(0, 200)}`);
      finish('ok', `왕복 성공, 호스트가 받은 origin 일치: ${m.origin === `chrome-extension://${chrome.runtime.id}/`}`);
    });
    port.onDisconnect.addListener(() => {
      const message = chrome.runtime.lastError?.message ?? '연결 종료';
      const hint = /not found/i.test(message) ? ' → 정책 차단은 아님. scripts/check-host/install.sh 를 실행했는지 확인' : /administrator|policy|forbidden/i.test(message) ? ' → 정책 또는 allowed_origins 로 차단됨' : '';
      finish('fail', message + hint);
    });
    port.postMessage({ type: 'ping' });
    setTimeout(() => finish('fail', '3초 안에 응답 없음'), 3000);
  });
}

async function run() {
  results.length = 0;
  document.getElementById('verdict').textContent = '검사 중…';

  await attempt(true, '확장 로드', async () => {
    const self = await chrome.management.getSelf();
    const same = chrome.runtime.id === EXPECTED_ID;
    return [same ? 'ok' : 'fail', `ID ${same ? '일치' : `불일치(${chrome.runtime.id})`}, 설치 유형 ${self.installType}, Chrome ${navigator.userAgent.match(/Chrome\/([\d.]+)/)?.[1] ?? '?'}`];
  });

  await attempt(true, '서비스 워커', async () => {
    const r = await chrome.runtime.sendMessage({ type: 'swPing' });
    return ['ok', `응답함, 가동 ${Math.round((Date.now() - r.startedAt) / 1000)}초, 받은 탭 이벤트 ${r.tabEvents}건`];
  });

  await attempt(true, 'tabs 권한', async () => {
    const tabs = await chrome.tabs.query({});
    const readable = tabs.filter((t) => typeof t.url === 'string' && typeof t.title === 'string').length;
    return [readable > 0 ? 'ok' : 'fail', `탭 ${tabs.length}개 중 ${readable}개의 제목·URL 필드에 접근 가능`];
  });

  await attempt(true, 'windows API', async () => {
    const wins = await chrome.windows.getAll({ windowTypes: ['normal'] });
    const cur = await chrome.windows.getCurrent();
    const tab = await chrome.tabs.getCurrent();
    return ['ok', `일반 창 ${wins.length}개 / 이 창 windowId=${cur.id}, tabId=${tab?.id}, state=${cur.state}, 프레임=${cur.left},${cur.top},${cur.width},${cur.height}`];
  });

  await attempt(false, '프로필 식별(gaia id)', async () => {
    const any = await chrome.identity.getProfileUserInfo({ accountStatus: 'ANY' });
    const sync = await chrome.identity.getProfileUserInfo({ accountStatus: 'SYNC' });
    const domain = any.email?.includes('@') ? any.email.split('@')[1] : '없음';
    return [any.id ? 'ok' : 'fail', `ANY: id ${tail(any.id)}, 이메일 도메인 ${domain} / SYNC: id ${tail(sync.id)}`];
  });

  await attempt(true, 'storage.local', async () => {
    const value = String(Date.now());
    await chrome.storage.local.set({ check: value });
    const got = await chrome.storage.local.get('check');
    await chrome.storage.local.remove('check');
    return [got.check === value ? 'ok' : 'fail', got.check === value ? '쓰기·읽기 성공' : '값 불일치'];
  });

  await attempt(true, '네이티브 메시징', nativeRoundTrip);

  await attempt(false, '시크릿 모드 허용', async () => {
    const allowed = await chrome.extension.isAllowedIncognitoAccess();
    return ['info', allowed ? '켜져 있음(꺼 두는 것을 권장)' : '꺼져 있음(권장 상태)'];
  });

  render();
}

function render() {
  const failedRequired = results.filter((r) => r.required && r.status === 'fail');
  const verdict = failedRequired.length === 0 ? '사용 가능: 이 프로필은 확장 경로를 쓸 수 있습니다.' : `사용 불가 항목 ${failedRequired.length}건: ${failedRequired.map((r) => r.name).join(', ')}`;
  document.getElementById('verdict').textContent = verdict;

  const rows = document.getElementById('rows');
  rows.replaceChildren(...results.map((r) => {
    const tr = document.createElement('tr');
    tr.className = r.status;
    for (const text of [MARK[r.status], r.name + (r.required ? '' : ' (선택)'), r.detail]) {
      const td = document.createElement('td');
      td.textContent = text;
      tr.append(td);
    }
    return tr;
  }));

  document.getElementById('summary').value = [verdict, ...results.map((r) => `${MARK[r.status]} ${r.name}: ${r.detail}`)].join('\n');
}

document.getElementById('rerun').addEventListener('click', run);
document.getElementById('copy').addEventListener('click', async () => {
  const summary = document.getElementById('summary');
  try {
    await navigator.clipboard.writeText(summary.value);
  } catch {
    summary.select();
  }
});

run();
