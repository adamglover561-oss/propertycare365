// Run: node --test tests/commercial/portal.test.mjs
// Exercises production function bodies with a small DOM/auth stub. No network or writes.
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { test } from 'node:test';

const source = readFileSync(new URL('../../public/commercial-production-admin/index.html', import.meta.url), 'utf8');
const between = (start, end) => {
  const first = source.indexOf(start), last = source.indexOf(end, first);
  assert.ok(first >= 0 && last > first, `Production function markers: ${start}`);
  return source.slice(first, last);
};
const line = pattern => {
  const match = source.match(pattern);
  assert.ok(match, `Production function marker: ${pattern}`);
  return match[0];
};
const functions = between('function validateIncomingEstimate(', 'function discardEstimate(')
  + between('function canEditCurrentEstimate(', "for(const link of document.querySelectorAll('[data-estimate-link]'))link.addEventListener")
  + line(/^function openMembershipEditor.*$/m)
  + between('function isAuthenticationFailure(', "$('#retry-account').addEventListener")
  + line(/^async function loadMembershipDraft.*$/m)
  + line(/^async function saveMembershipSelection.*$/m);
const base = { v: 1, plan: 'custom', rows: [[1, 0, 1, 2], [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]], calls: 10, service: true, grouped: false, review: false };
const element = () => ({
  hidden: true, value: '', disabled: false, isConnected: true, textContent: '', children: [],
  elements: { service: {}, calls: {}, grouped: {}, review: {} },
  scrollIntoView() { this.scrolled = (this.scrolled || 0) + 1; },
  replaceChildren() { this.children = []; },
  closest() { return this.locked ? {} : null; },
});
function setup(manager = false) {
  const ids = ['account', 'owner-portfolio', 'login', 'incoming-estimate', 'membership-editor', 'org', 'message', 'retry-account', 'recovery', 'operator', 'engineer', 'membership-panel', 'membership-rows', 'membership-save', 'membership-estimate-status'];
  const elements = Object.fromEntries(ids.map(id => ['#' + id, element()]));
  const links = Array.from({ length: 3 }, () => ({ href: '', target: '', hasAttribute(name) { return name === 'download' && this.download; } }));
  const state = { controls: [], signouts: 0, checks: 0, clears: 0, activity: 0, billingSync: 0, editorError: false, editorValue: base, events: [], messages: [] };
  const context = vm.createContext({
    URL, URLSearchParams, Intl, JSON, Number, Array, Object, Error, console,
    adminMode: false, isOperator: false, recoveryLink: false, membershipSelection: null, savedEstimateOrg: null,
    incomingEstimateRaw: null, busy: false, viewRevision: 1, verifiedUserId: 'user1', recoveryReady: false, currentRole: 'manager',
    $: id => { assert.ok(elements[id], id); return elements[id]; },
    document: { querySelectorAll: selector => selector === '[data-estimate-link]' ? links : state.controls },
    role: () => context.currentRole,
    readMembershipEditor: () => { if (state.editorError) throw Error('invalid'); return state.editorValue; },
    customerView: (...args) => state.events.push(args), previewMembership: () => {},
    addMembershipRow: row => elements['#membership-rows'].children.push(row),
    message: text => state.messages.push(text),
    clear: () => {
      state.clears++; context.viewRevision++; context.verifiedUserId = null;
      elements['#account'].hidden = true; elements['#operator'].hidden = true;
      elements['#membership-editor'].hidden = true; context.savedEstimateOrg = null; context.membershipSelection = null;
    },
    refreshActivity: async () => { state.activity++; }, account: async () => {},
    // Billing has its own tests; the portal runner must refresh its control state after releasing busy.
    syncBillingControls: () => { assert.equal(context.busy, false); state.billingSync++; },
    refreshBillingStatus: async () => {}, resetBillingPanel: () => {},
    drawMembershipSummary: () => state.events.push(['draw']), discardEstimate: () => { context.incomingEstimateRaw = null; },
    client: { auth: {
      getUser: async () => { state.checks++; return { data: { user: { id: 'user1', email_confirmed_at: 'yes' } }, error: null }; },
      signOut: async () => { state.signouts++; },
    } },
  });
  vm.runInContext(functions, context);
  elements['#org'].value = 'orgA'; elements['#login'].hidden = false;
  if (manager) {
    elements['#account'].hidden = false; elements['#owner-portfolio'].hidden = false; elements['#login'].hidden = true;
    context.savedEstimateOrg = 'orgA'; context.membershipSelection = base;
  }
  const click = (extra = {}) => ({ currentTarget: links[0], button: 0, prevented: false, preventDefault() { this.prevented = true; }, ...extra });
  return { context, elements, links, state, click };
}
const payload = href => JSON.parse(new URLSearchParams(new URL(href).hash.slice(1)).get('estimate'));

test('signed-out estimate retains only validated selection fields', () => {
  const { context: c, elements: e, links } = setup(); e['#incoming-estimate'].hidden = false;
  c.incomingEstimateRaw = JSON.stringify({ ...base, token: 'private', org: 'old' }); c.refreshEstimateLinks();
  assert.deepEqual(payload(links[0].href), base); assert.equal(links[0].href, links[1].href);
});
test('invalid incoming payload produces plain pricing link', () => {
  const { context: c, elements: e, links } = setup(); e['#incoming-estimate'].hidden = false;
  c.incomingEstimateRaw = '{"v":1}'; c.refreshEstimateLinks(); assert.equal(new URL(links[0].href).hash, '');
});
test('ordinary manager click opens editor within Home', () => {
  const { context: c, elements: e, state, click } = setup(true); const event = click(); c.followEstimateLink(event);
  assert.equal(event.prevented, true); assert.deepEqual(state.events[0], ['home', false]); assert.equal(e['#membership-editor'].hidden, false);
});
test('open editor keeps unsaved selections on repeated navigation', () => {
  const { context: c, elements: e, links, state, click } = setup(true);
  e['#membership-editor'].hidden = false; e['#membership-editor'].elements.calls.value = 13; state.editorValue = { ...base, calls: 13 };
  c.followEstimateLink(click()); assert.equal(e['#membership-editor'].elements.calls.value, 13); assert.equal(payload(links[0].href).calls, 13); assert.equal(e['#membership-editor'].scrolled, 1);
});
for (const flag of ['ctrlKey', 'metaKey', 'shiftKey', 'altKey', 'defaultPrevented']) test(`${flag} preserves native navigation`, () => {
  const { context: c, state, click } = setup(true); const event = click({ [flag]: true }); c.followEstimateLink(event);
  assert.equal(event.prevented, false); assert.equal(state.events.length, 0);
});
test('middle click preserves native navigation', () => {
  const { context: c, click } = setup(true); const event = click({ button: 1 }); c.followEstimateLink(event); assert.equal(event.prevented, false);
});
test('target blank and download preserve native navigation', () => {
  for (const key of ['target', 'download']) {
    const { context: c, links, click } = setup(true); links[0][key] = key === 'target' ? '_blank' : true;
    const event = click(); c.followEstimateLink(event); assert.equal(event.prevented, false);
  }
});
test('staff, operator, admin and recovery do not export or intercept saved selection', () => {
  for (const change of [{ currentRole: 'staff' }, { isOperator: true }, { adminMode: true }, { recoveryLink: true }]) {
    const { context: c, links, click } = setup(true); Object.assign(c, change); const event = click(); c.followEstimateLink(event);
    assert.equal(event.prevented, false); assert.equal(new URL(links[0].href).hash, '');
  }
});
test('new organisation cannot export previous organisation estimate', () => {
  const { context: c, elements: e, links, click } = setup(true); e['#org'].value = 'orgB'; const event = click(); c.followEstimateLink(event);
  assert.equal(event.prevented, false); assert.equal(new URL(links[0].href).hash, '');
});
test('invalid open editor never falls back to older saved estimate', () => {
  const { context: c, elements: e, state, links } = setup(true); e['#membership-editor'].hidden = false; state.editorError = true;
  c.refreshEstimateLinks(); assert.equal(new URL(links[0].href).hash, '');
});
test('busy manager navigation does not discard editor or leave portal', () => {
  const { context: c, state, click } = setup(true); c.busy = true; const event = click(); c.followEstimateLink(event);
  assert.equal(event.prevented, true); assert.equal(state.events.length, 0);
});
test('network failure preserves valid session and current account', async () => {
  const { context: c, elements: e, state } = setup(true); await c.run(async () => { throw Error('network'); });
  assert.equal(state.signouts, 0); assert.equal(state.clears, 0); assert.equal(state.checks, 0); assert.equal(e['#account'].hidden, false); assert.equal(state.activity, 0);
});
test('permission failure does not sign out', async () => {
  const { context: c, state } = setup(true); await c.run(async () => { throw { status: 403, code: '42501' }; });
  assert.equal(state.signouts, 0); assert.equal(state.clears, 0);
});
test('401 with reverified valid user preserves session', async () => {
  const { context: c, state } = setup(true); await c.run(async () => { throw { status: 401 }; });
  assert.equal(state.checks, 1); assert.equal(state.signouts, 0); assert.equal(state.clears, 0);
});
test('verified missing session clears sensitive view and signs out locally', async () => {
  const { context: c, elements: e, state } = setup(true);
  c.client.auth.getUser = async () => ({ data: { user: null }, error: { status: 401, code: 'session_not_found' } });
  await c.run(async () => { throw { status: 401 }; });
  assert.equal(state.clears, 1); assert.equal(state.signouts, 1); assert.equal(e['#login'].hidden, false); assert.equal(e['#account'].hidden, true);
});
test('network failure while revalidating keeps session', async () => {
  const { context: c, state } = setup(true); c.client.auth.getUser = async () => { throw Error('offline'); };
  await c.run(async () => { throw { status: 401 }; }); assert.equal(state.signouts, 0); assert.equal(state.clears, 0);
});
test('changed user clears former account while keeping new sign-in for reload', async () => {
  const { context: c, elements: e, state } = setup(true);
  c.client.auth.getUser = async () => ({ data: { user: { id: 'user2', email_confirmed_at: 'yes' } }, error: null });
  await c.run(async () => { throw { status: 401 }; }); assert.equal(state.clears, 1); assert.equal(state.signouts, 0); assert.equal(e['#retry-account'].hidden, false);
});
test('busy duplicate submission executes no operation', async () => {
  const { context: c } = setup(true); c.busy = true; let count = 0; await c.run(async () => count++); assert.equal(count, 0);
});
test('run preserves disabled controls and explicitly enabled changes', async () => {
  const { context: c, state } = setup(true); const a = element(), b = element(), locked = element(); a.disabled = true; b.disabled = true; locked.locked = true;
  state.controls = [a, b, locked]; await c.run(async () => { b.disabled = false; state.controls.push(element()); });
  assert.equal(a.disabled, true); assert.equal(b.disabled, false); assert.equal(locked.disabled, true); assert.equal(state.controls[3].disabled, false); assert.equal(c.busy, false);
  assert.equal(state.billingSync, 1);
});
test('background refresh rejection cannot replace operation result', async () => {
  const { context: c, state } = setup(true); c.refreshActivity = async () => { throw Error('refresh'); };
  await c.run(async () => c.message('Saved')); await Promise.resolve(); assert.deepEqual(state.messages, ['Saved']);
});
test('account load failure offers retry without signing out', async () => {
  const { context: c, elements: e, state } = setup(true); c.account = async () => { throw Error('offline'); };
  await c.run(c.account); assert.equal(e['#retry-account'].hidden, false); assert.equal(state.signouts, 0);
});
test('wrapped login data-load failure offers Retry after credentials were verified', async () => {
  const { context: c, elements: e, state } = setup(); c.verifiedUserId = null;
  c.account = async () => {
    c.verifiedUserId = 'user1'; e['#login'].hidden = true;
    throw Error('Account data temporarily unavailable');
  };
  const loginWrapper = async () => { await c.account(); };
  assert.notEqual(loginWrapper, c.account);
  await c.run(loginWrapper);
  assert.equal(e['#retry-account'].hidden, false); assert.equal(e['#login'].hidden, true);
  assert.equal(state.signouts, 0); assert.equal(state.clears, 0);
  assert.match(state.messages.at(-1), /account could not finish loading/i);
});
for (const sameOrg of [false, true]) test(`stale membership read cannot render after ${sameOrg ? 'same-org session change' : 'org switch'}`, async () => {
  const { context: c, elements: e, state } = setup(true); c.membershipSelection = null; let resolve;
  c.client.from = () => ({ select() { return this; }, eq() { return this; }, maybeSingle() { return new Promise(r => resolve = r); } });
  const pending = c.loadMembershipDraft(false); c.viewRevision++;
  if (!sameOrg) { e['#org'].value = 'orgB'; c.savedEstimateOrg = 'orgB'; }
  resolve({ data: { selections: base }, error: null }); await pending; assert.equal(c.membershipSelection, null); assert.equal(state.events.length, 0);
});
test('stale membership save cannot update another active view', async () => {
  const { context: c, state } = setup(true); let resolve; c.client.rpc = () => new Promise(r => resolve = r);
  const before = c.membershipSelection, pending = c.saveMembershipSelection({ ...base, calls: 12 }); c.viewRevision++;
  resolve({ data: true, error: null }); await pending; assert.equal(c.membershipSelection, before); assert.equal(state.events.length, 0);
});
test('privacy links and original privileged guard remain present', () => {
  assert.equal((source.match(/href="https:\/\/propertycare360.co.uk\/privacy\/"/g) || []).length, 2);
  assert.ok(source.includes('persistSession:!adminMode&&!recoveryLink'));
  assert.ok(source.includes("if(!adminMode&&isOperator){await client.auth.signOut"));
  assert.ok(source.includes("if(adminMode&&!isOperator){await client.auth.signOut"));
  assert.ok(source.includes('if(!client||busy||!e.currentTarget.reportValidity())return;'));
});
test('failed or invalid estimate still refreshes existing billing status', async () => {
 for(const result of [{data:null,error:{message:'network'}},{data:{selections:{invalid:true}},error:null}]){
  const {context:c,elements:e,state}=setup(true);let refreshed=0;c.refreshBillingStatus=async()=>{refreshed++;};
  c.client.from=()=>({select(){return this;},eq(){return this;},maybeSingle:async()=>result});
  await c.loadMembershipDraft(false);assert.equal(refreshed,1);assert.match(e['#membership-estimate-status'].textContent,/unavailable/);assert.equal(state.signouts,0);
 }
});
