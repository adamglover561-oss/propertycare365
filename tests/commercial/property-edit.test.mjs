// Run: node --test tests/commercial/property-edit.test.mjs
// Exercises the property helper and photo panel in the production portal source.
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { test } from 'node:test';

const portal = readFileSync(new URL('../../public/commercial-production-admin/index.html', import.meta.url), 'utf8');
const marker = 'function propertyDetailsPanel(property,org){';
const start = portal.indexOf(marker);
assert.ok(start >= 0, 'Property editor is present in the deployed portal');
const helper = portal.slice(start, portal.indexOf('function appliancePanel(property,org){', start));

function node(tag = 'div', text = '') {
  return {
    tag, textContent: text, value: '', children: [], listeners: {}, isConnected: true, hidden: false,
    append(...children) { this.children.push(...children); }, setAttribute() {},
    replaceChildren(...children) { this.children = children; },
    addEventListener(name, callback) { this.listeners[name] = callback; }, reportValidity() { return true; },
  };
}
function setup(overrides = {}) {
  const property = { id: 'property1', name: 'Rose Cottage', postcode: 'PL25 1AA', ...overrides };
  const org = { value: 'orgA' }, account = { hidden: false };
  const state = { updates: [], filters: [], refreshes: 0, messages: [], pending: null, result: { data: { id: property.id }, error: null } };
  const context = vm.createContext({
    busy: false, viewRevision: 1, verifiedUserId: 'userA', currentRole: 'manager',
    make: node, $: id => id === '#org' ? org : account, role: () => context.currentRole,
    run: action => { state.pending = action(); return state.pending; },
    portfolio: async () => { state.refreshes++; }, message: value => state.messages.push(value),
    client: { from(table) {
      assert.equal(table, 'pc360_business_properties');
      return {
        update(values) { state.updates.push(JSON.parse(JSON.stringify(values))); return this; },
        eq(column, value) { state.filters.push(['eq', column, value]); return this; },
        is(column, value) { state.filters.push(['is', column, value]); return this; },
        select(columns) { assert.equal(columns, 'id'); return this; },
        async maybeSingle() { return state.result; },
      };
    } },
  });
  vm.runInContext(helper, context);
  const panel = context.propertyDetailsPanel(property, 'orgA');
  const form = panel.children[1], status = panel.children[2], name = form.children[0].children[0], postcode = form.children[1].children[0], cancel = form.children[3];
  const submit = async () => { form.listeners.submit({ preventDefault() {} }); if (state.pending) await state.pending; };
  return { context, property, org, account, state, panel, form, status, name, postcode, cancel, submit };
}

test('manager changes only name and postcode with organisation/property filters', async () => {
  const { state, name, postcode, submit } = setup(); name.value = '  Rose Cottage Annex  '; postcode.value = ' pl26 1ab ';
  await submit();
  assert.deepEqual(state.updates, [{ name: 'Rose Cottage Annex', postcode: 'PL26 1AB' }]);
  assert.deepEqual(state.filters, [['eq', 'org_id', 'orgA'], ['eq', 'id', 'property1'], ['eq', 'name', 'Rose Cottage'], ['eq', 'postcode', 'PL25 1AA']]);
  assert.equal(state.refreshes, 1); assert.deepEqual(state.messages, ['Property details saved.']);
});
test('blank postcode saves null and an existing null uses an IS NULL comparison', async () => {
  const { state, name, postcode, submit } = setup({ postcode: null }); name.value = 'Renamed property'; postcode.value = '   ';
  await submit(); assert.equal(state.updates[0].postcode, null); assert.deepEqual(state.filters.at(-1), ['is', 'postcode', null]);
});
test('unchanged details do not write', async () => {
  const { state, status, submit } = setup(); await submit(); assert.equal(state.updates.length, 0); assert.equal(status.textContent, 'No changes to save.');
});
for (const [field, value] of [['name', '   '], ['name', 'x'.repeat(151)], ['postcode', 'x'.repeat(11)]]) test(`invalid ${field} is rejected before database call (${value.length} characters)`, async () => {
  const fixture = setup(); fixture[field].value = value; await fixture.submit();
  assert.equal(fixture.state.updates.length, 0); assert.match(fixture.status.textContent, /Enter a property name/);
});
for (const reason of ['staff', 'busy', 'detached', 'different org', 'different user', 'revised view', 'hidden account']) test(`${reason} cannot save stale property form`, async () => {
  const f = setup(); f.name.value = 'Updated';
  if (reason === 'staff') f.context.currentRole = 'staff';
  if (reason === 'busy') f.context.busy = true;
  if (reason === 'detached') f.panel.isConnected = false;
  if (reason === 'different org') f.org.value = 'orgB';
  if (reason === 'different user') f.context.verifiedUserId = 'userB';
  if (reason === 'revised view') f.context.viewRevision++;
  if (reason === 'hidden account') f.account.hidden = true;
  await f.submit(); assert.equal(f.state.updates.length, 0);
});
test('zero-row update is not reported as success', async () => {
  const f = setup(); f.name.value = 'Updated'; f.state.result = { data: null, error: null }; await f.submit();
  assert.equal(f.state.refreshes, 0); assert.deepEqual(f.state.messages, []); assert.match(f.status.textContent, /not confirmed/);
});
test('database error preserves inputs and gives a clear unconfirmed outcome', async () => {
  const f = setup(); f.name.value = 'Updated'; f.state.result = { data: null, error: { code: '42501' } }; await f.submit();
  assert.equal(f.name.value, 'Updated'); assert.equal(f.state.refreshes, 0); assert.match(f.status.textContent, /not confirmed/);
});
for (const changed of ['org', 'user']) test(`pending save response does not refresh a new ${changed} context`, async () => {
  const f = setup(); f.name.value = 'Updated'; let resolve;
  f.state.result = new Promise(r => { resolve = r; });
  const pending = f.submit();
  if (changed === 'org') f.org.value = 'orgB'; else f.context.verifiedUserId = 'userB';
  resolve({ data: { id: 'property1' }, error: null }); await pending;
  assert.equal(f.state.refreshes, 0); assert.deepEqual(f.state.messages, []); assert.equal(f.status.textContent, '');
});
test('refresh failure after save retains a truthful saved outcome', async () => {
  const f = setup(); f.name.value = 'Updated'; f.context.portfolio = async () => { throw Error('offline'); }; await f.submit();
  assert.match(f.state.messages[0], /^Property details saved\./); assert.match(f.state.messages[0], /do not submit again/);
});
test('Cancel restores original details without a database action', () => {
  const f = setup(); f.panel.open = true; f.name.value = 'Unsaved'; f.postcode.value = 'PL1'; f.status.textContent = 'Earlier result';
  f.cancel.listeners.click(); assert.equal(f.name.value, 'Rose Cottage'); assert.equal(f.postcode.value, 'PL25 1AA');
  assert.equal(f.panel.open, false); assert.equal(f.status.textContent, ''); assert.equal(f.state.updates.length, 0);
});

// Read-only photo option from the isolated patch; after integration the same tests read it in place.
let photoSource = portal.slice(portal.indexOf('function photoPanel('), portal.indexOf('async function cleanPhoto('));
if (start >= 0) assert.ok(photoSource.includes('{readOnly=false}'), 'Integrated portal retains the explicit read-only photo option');
if (!photoSource.includes('{readOnly=false}')) {
  photoSource = photoSource.replace('function photoPanel(job,operatorView){', 'function photoPanel(job,operatorView,{readOnly=false}={}){')
    .replace("if(!['Completed','Cancelled'].includes(job.status)&&((operatorView", "if(!readOnly&&!['Completed','Cancelled'].includes(job.status)&&((operatorView");
}
async function photoFixture(operator, readOnly, names = []) {
  const state = { pending: null };
  const context = vm.createContext({
    photoBucket: 'pc360-commercial-photos', make: node, isOperator: operator,
    role: () => 'manager', run: action => { state.pending = action(); },
    client: { storage: { from(bucket) { assert.equal(bucket, 'pc360-commercial-photos'); return { list: async () => ({ data: names.map(name => ({ name })), error: null }) }; } } },
  });
  vm.runInContext(photoSource, context);
  const panel = context.photoPanel({ id: 'job1', status: 'Planned' }, operator, { readOnly });
  panel.children[1].listeners.click(); await state.pending;
  const descend = root => [root, ...root.children.flatMap(descend)];
  return descend(panel);
}
test('read-only engineer photos show available image actions without upload forms', async () => {
  const nodes = await photoFixture(false, true, ['before.jpg']);
  assert.equal(nodes.filter(n => n.tag === 'form').length, 0);
  assert.ok(nodes.some(n => n.tag === 'button' && n.textContent === 'View photo'));
});
test('read-only mode suppresses uploads even for an operator or manager', async () => {
  for (const operator of [false, true]) {
    const nodes = await photoFixture(operator, true); assert.equal(nodes.filter(n => n.tag === 'form').length, 0);
  }
});
test('existing customer and operator photo upload controls are unchanged outside read-only mode', async () => {
  const customer = await photoFixture(false, false), operator = await photoFixture(true, false);
  assert.equal(customer.filter(n => n.tag === 'form').length, 1);
  assert.equal(operator.filter(n => n.tag === 'form').length, 2);
});
