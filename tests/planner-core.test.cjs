'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
  LS_KEY, addDays, dkey, emptyData, isoWeek, mondayOf, mondayOfWeekKey,
  normalize, rolloverTodos, same, composing, inputValueAfterSave,
  resolveWeekTarget, assertUnchanged, moveItemById, syncDateState, Store, weekKeyOf, createPhoneStore,
  elapsedProgress, halfGoalDone, goalProgressForCompletion,
} = require('../app/planner-core.js');

const validData = () => ({
  goals: [{ id: 'half-1', title: 'Ship safely', note: '', progress: 25, hy: 2026, hh: 1 }],
  weeks: { '2026-W36': { goals: [{ id: 'goal-1', text: 'Review', done: false }] } },
  days: { '2026-09-03': { mit: 'Test planner' } },
  todosWeek: { '2026-W36': [{ id: 'todo-1', text: 'Weekly task', done: false }] },
  todosLong: [{ id: 'todo-2', text: 'Long task', done: false }],
});

class MemoryStorage {
  constructor(initial = null) { this.values = new Map(); if (initial !== null) this.values.set(LS_KEY, initial); }
  getItem(key) { return this.values.has(key) ? this.values.get(key) : null; }
  setItem(key, value) { this.values.set(key, value); }
  removeItem(key) { this.values.delete(key); }
}
class Locks {
  constructor() { this.tail = Promise.resolve(); }
  request(_name, callback) {
    const result = this.tail.then(callback, callback);
    this.tail = result.catch(() => {});
    return result;
  }
}

test('ISO week helpers round-trip calendar dates and year boundaries', () => {
  const examples = [
    ['2021-01-01', '2020-W53'], ['2021-01-04', '2021-W01'],
    ['2026-12-31', '2026-W53'], ['2027-01-01', '2026-W53'], ['2027-01-04', '2027-W01'],
  ];
  for (const [date, expected] of examples) assert.equal(weekKeyOf(new Date(date + 'T12:00:00')), expected);
  let count = 0;
  for (let date = new Date(2000, 0, 1); date < new Date(2041, 0, 1); date = addDays(date, 1)) {
    count++;
    assert.equal(dkey(mondayOfWeekKey(weekKeyOf(date))), dkey(mondayOf(date)));
  }
  assert.equal(count, 14976);
  assert.deepEqual(isoWeek(new Date('2026-09-03T12:00:00')), { year: 2026, week: 36 });
});

test('strict normalization rejects incomplete, nested-malformed, and executable values', () => {
  assert.throws(() => normalize({ unrelated: true }), /INVALID_DATA/);
  assert.throws(() => normalize({ ...emptyData(), weeks: { '2026-W36': {} } }), /INVALID_DATA/);
  assert.throws(() => normalize({ ...validData(), goals: [{ ...validData().goals[0], progress: '<svg onload=alert(1)>' }] }), /INVALID_DATA/);
  assert.throws(() => normalize({ ...validData(), todosLong: [{ id: 'todo-1', text: 'Duplicate id', done: false }] }), /INVALID_DATA/);
  assert.deepEqual(normalize(validData()), { ...validData(), todosDay: {}, recurringTodos: [] });
});

test('recurring todos use local daily, weekday, weekly and month-end schedules', async () => {
  let now;
  const store = new Store(new MemoryStorage(), new Locks(), () => now);
  const readOn = async date => {
    now = new Date(date + 'T00:01:00');
    const data = await store.change(() => {});
    return (data.todosDay[date]?.items || []).map(t => t.text);
  };
  now = new Date('2028-01-29T23:59:00');
  await store.change(data => {
    data.recurringTodos = ['daily', 'weekdays', 'weekly', 'monthly'].map(frequency =>
      ({ id: frequency, text: frequency, frequency, start: '2028-01-31' }));
  });
  assert.deepEqual(await readOn('2028-01-30'), []);
  assert.deepEqual(await readOn('2028-01-31'), ['daily', 'weekdays', 'weekly', 'monthly']);
  assert.deepEqual(await readOn('2028-02-05'), ['daily']);
  assert.deepEqual(await readOn('2028-02-07'), ['daily', 'weekdays', 'weekly']);
  assert.deepEqual(await readOn('2028-02-29'), ['daily', 'weekdays', 'monthly']);
  assert.deepEqual(await readOn('2028-03-12'), ['daily']); // DST starts locally
  assert.deepEqual(await readOn('2028-03-31'), ['daily', 'weekdays', 'monthly']);
  assert.deepEqual(await readOn('2029-02-28'), ['daily', 'weekdays', 'monthly']);
  assert.equal((await store.read()).todosDay['2028-02-06'], undefined, 'no backlog for unopened days');
});

test('each rule has its own calendar-day interval, re-anchored on each phase start', async () => {
  const rules = [
    { id: 'a', text: 'A', frequency: 'interval', start: '2026-03-06', intervalDays: 2,
      phases: [{ start: '2026-03-11', intervalDays: 3 }, { start: '2026-03-16', intervalDays: 1 }] },
    { id: 'b', text: 'B', frequency: 'interval', start: '2026-03-07', intervalDays: 4 },
  ];
  const storage = new MemoryStorage(), locks = new Locks();
  let now = new Date('2026-03-04T23:59:00');
  const store = new Store(storage, locks, () => now);
  await store.change(data => { data.recurringTodos = rules; });
  for (const [date, expected] of [
    ['05', ''], ['06', 'A'], ['07', 'B'], ['08', 'A'], ['09', ''], ['10', 'A'], ['11', 'AB'],
    ['12', ''], ['13', ''], ['14', 'A'], ['15', 'B'], ['16', 'A'], ['17', 'A'],
  ]) {
    const key = '2026-03-' + date;
    for (const time of ['00:01', '23:59']) {
      now = new Date(key + 'T' + time + ':00');
      const data = await store.change(() => {});
      assert.equal((data.todosDay[key]?.items || []).map(t => t.text).join(''), expected, key);
    }
  }
  assert.deepEqual((await new Store(storage, locks).read()).recurringTodos, rules);
});

test('daily occurrences are independent; retries, imports and other windows cannot resurrect deleted items', async () => {
  let now = new Date('2026-12-31T23:59:00');
  const storage = new MemoryStorage(JSON.stringify(validData())), locks = new Locks();
  const a = new Store(storage, locks, () => now), b = new Store(storage, locks, () => now);
  const rule = { id: 'r1', text: 'Review', start: '2026-01-01', frequency: 'daily' };
  await a.change(data => data.recurringTodos.push(rule));
  const day = '2026-12-31';
  await Promise.all([a.change(data => { data.todosDay[day].items[0].done = true; }), b.change(() => {})]);
  assert.deepEqual((await b.read()).todosDay[day].items.map(t => t.done), [true]);
  await a.change(data => { data.todosDay[day].items.pop(); });
  const backup = JSON.parse(storage.getItem(LS_KEY));
  await b.change(() => {}, { replace: backup, expectedRaw: storage.getItem(LS_KEY) });
  assert.deepEqual((await b.read()).todosDay[day], { items: [], issued: ['r1'] });
  now = new Date('2027-01-01T00:01:00');
  const next = await a.change(data => { data.recurringTodos[0].text = 'Updated'; });
  assert.deepEqual(next.todosDay['2027-01-01'].items.map(t => [t.text, t.done]), [['Updated', false]]);
  await a.change(data => data.recurringTodos.pop());
  now = new Date('2027-01-02T00:01:00');
  const stopped = await b.change(() => {});
  assert.equal(stopped.todosDay['2027-01-02'], undefined);
  assert.equal(stopped.todosDay['2027-01-01'].items[0].text, 'Updated');
});

test('malformed recurrence schedules and day records cannot overwrite a backup', async () => {
  const json = JSON.stringify(validData()), storage = new MemoryStorage(json);
  const store = new Store(storage, new Locks());
  const rule = { id: 'r', text: 'event', start: '2026-09-03', frequency: 'daily' };
  const intervalRule = { ...rule, frequency: 'interval', intervalDays: 3 };
  for (const extra of [
    { recurringTodos: [rule, rule] }, { recurringTodos: [{ ...rule, start: '2026-02-29' }] },
    { recurringTodos: [{ ...rule, frequency: 'unknown' }] }, { recurringTodos: null },
    ...[undefined, '2', 0, -1, 1.5, 1e20].map(n => ({ recurringTodos: [{ ...intervalRule, intervalDays: n }] })),
    ...[null, [{ start: rule.start, intervalDays: 1 }], [{ start: '2026-09-04', intervalDays: 0 }],
      [{ start: '2026-09-06', intervalDays: 2 }, { start: '2026-09-05', intervalDays: 2 }],
    ].map(phases => ({ recurringTodos: [{ ...intervalRule, phases }] })),
    { todosDay: { 'not-a-date': { issued: [], items: [] } } },
    { todosDay: { '2026-09-03': { issued: 'r', items: [] } } },
  ]) {
    await assert.rejects(store.change(() => {}, { replace: { ...validData(), ...extra }, expectedRaw: json }), /INVALID_DATA/);
    assert.equal(storage.getItem(LS_KEY), json);
  }
});

test('time progress uses real local calendar intervals and clamps outside the period', () => {
  const start = new Date(2026, 10, 2), end = addDays(start, 7);
  assert.equal(elapsedProgress(start, end, start).percent, 0);
  assert.equal(elapsedProgress(start, end, new Date(+start + (+end - +start) / 2)).percent, 50);
  assert.equal(elapsedProgress(start, end, new Date(+end - 1)).percent, 99);
  assert.equal(elapsedProgress(start, end, addDays(end, 1)).percent, 100);
  assert.equal(elapsedProgress(start, end, addDays(start, -1)).percent, 0);
  const leapStart = new Date(2028, 0, 1), leapEnd = new Date(2028, 6, 1);
  assert.equal(elapsedProgress(leapStart, leapEnd, new Date(+leapStart + (+leapEnd - +leapStart) / 2)).percent, 50);
  for (const day of [new Date(2026, 2, 8), new Date(2026, 10, 1)]) {
    const mon = mondayOf(day), next = addDays(mon, 7);
    assert.equal(elapsedProgress(mon, next, new Date(+mon + (+next - +mon) / 2)).fraction, 0.5);
    if (process.env.TZ === 'America/Los_Angeles') assert.equal((next - mon) / 3600000, day.getMonth() === 2 ? 167 : 169);
  }
});

test('half goal checklists preserve legacy progress until toggled, including backup round trips', () => {
  const partial = validData().goals[0];
  assert.equal(halfGoalDone(partial), false);
  assert.equal(goalProgressForCompletion(partial, false), 25);
  assert.equal(goalProgressForCompletion(partial, true), 100);
  assert.equal(goalProgressForCompletion({ ...partial, progress: 100 }, false), 0);
  assert.equal(goalProgressForCompletion(null, false), 0);
  assert.equal(goalProgressForCompletion(null, true), 100);
  assert.equal(halfGoalDone({ ...partial, progress: 99.9 }), false);
  assert.equal(halfGoalDone({ ...partial, progress: 100 }), true);
  assert.equal(normalize(JSON.parse(JSON.stringify(validData()))).goals[0].progress, 25);
});

test('invalid replacement is atomic and does not overwrite the previous planner', async () => {
  const original = JSON.stringify(validData()), storage = new MemoryStorage(original);
  const store = new Store(storage, new Locks(), () => new Date('2026-09-03T12:00:00'));
  await store.read();
  await assert.rejects(store.change(() => {}, { replace: { ...emptyData(), weeks: { '2026-W36': {} } }, expectedRaw: original }), /INVALID_DATA/);
  assert.equal(storage.getItem(LS_KEY), original);
});

test('a valid replacement refuses stale imports', async () => {
  const original = JSON.stringify(validData()), storage = new MemoryStorage(original), locks = new Locks();
  const a = new Store(storage, locks, () => new Date('2026-09-03T12:00:00'));
  const b = new Store(storage, locks, () => new Date('2026-09-03T12:00:00'));
  await a.read(); await b.read();
  await b.change(data => data.todosLong.push({ id: 'newer', text: 'Newer record', done: false }));
  await assert.rejects(a.change(() => {}, { replace: emptyData(), expectedRaw: a.raw }), /CONFLICT/);
  assert.equal(normalize(JSON.parse(storage.getItem(LS_KEY))).todosLong.at(-1).id, 'newer');
  const expectedRaw = storage.getItem(LS_KEY), replacement = emptyData();
  await a.change(() => {}, { replace: replacement, expectedRaw });
  assert.deepEqual(JSON.parse(storage.getItem(LS_KEY)), replacement);
});

test('rollover preserves completed history and moves pending work once', () => {
  const data = emptyData();
  data.todosWeek['2026-W35'] = [
    { id: 'done', text: 'Completed history', done: true },
    { id: 'pending', text: 'Carry forward', done: false },
  ];
  rolloverTodos(data, new Date('2026-09-03T12:00:00'));
  rolloverTodos(data, new Date('2026-09-03T12:00:00'));
  assert.deepEqual(data.todosWeek['2026-W35'].map(item => item.id), ['done']);
  assert.deepEqual(data.todosWeek['2026-W36'].map(item => item.id), ['pending']);
});

test('a page left open follows the new day and week without disturbing manual history views', () => {
  const following = { today: '2026-09-06', selWeek: '2026-W36', calendarFocus: '2026-09-06', halfOffset: 0, followNow: true };
  assert.equal(syncDateState(following, new Date('2026-09-07T08:00:00')), true);
  assert.deepEqual(following, { today: '2026-09-07', selWeek: '2026-W37', calendarFocus: '2026-09-07', halfOffset: 0, followNow: true });
  const manual = { today: '2026-12-31', selWeek: '2026-W35', calendarFocus: '2026-08-24', halfOffset: 1, followNow: false };
  syncDateState(manual, new Date('2027-01-01T08:00:00'));
  assert.equal(manual.selWeek, '2026-W35');
  assert.equal(manual.calendarFocus, '2026-08-24');
  assert.equal(manual.halfOffset, 0);
  assert.equal(resolveWeekTarget('2026-W36', '2026-W36', true, '2026-W37'), '2026-W37');
  assert.equal(resolveWeekTarget('2026-W40', '2026-W36', true, '2026-W37'), '2026-W40');
  assert.equal(resolveWeekTarget('2026-W36', '2026-W36', false, '2026-W37'), '2026-W36');
  assert.equal(resolveWeekTarget(undefined, '2026-W36', true, '2026-W37'), '2026-W37');
});

test('serialized changes merge additions from concurrent tabs', async () => {
  const storage = new MemoryStorage(JSON.stringify(emptyData())), locks = new Locks();
  const a = new Store(storage, locks, () => new Date('2026-09-03T12:00:00'));
  const b = new Store(storage, locks, () => new Date('2026-09-03T12:00:00'));
  await Promise.all([
    a.change(data => data.todosLong.push({ id: 'a', text: 'Tab A', done: false })),
    b.change(data => data.todosLong.push({ id: 'b', text: 'Tab B', done: false })),
  ]);
  assert.deepEqual(normalize(JSON.parse(storage.getItem(LS_KEY))).todosLong.map(item => item.id).sort(), ['a', 'b']);
});

test('field preconditions detect conflicting edits instead of losing one', async () => {
  const storage = new MemoryStorage(JSON.stringify(validData())), locks = new Locks();
  const a = new Store(storage, locks, () => new Date('2026-09-03T12:00:00'));
  const b = new Store(storage, locks, () => new Date('2026-09-03T12:00:00'));
  const expectedA = (await a.read()).goals[0], expectedB = (await b.read()).goals[0];
  await a.change(data => { assertUnchanged(data.goals[0], expectedA); data.goals[0].title = 'Tab A edit'; });
  await assert.rejects(b.change(data => { assertUnchanged(data.goals[0], expectedB); data.goals[0].title = 'Tab B edit'; }), /CONFLICT/);
  assert.equal(normalize(JSON.parse(storage.getItem(LS_KEY))).goals[0].title, 'Tab A edit');
});

test('weekly goals can be reordered while preserving their records', () => {
  const items = [
    { id: 'a', text: 'First', done: false },
    { id: 'b', text: 'Second', done: true },
    { id: 'c', text: 'Third', done: false },
  ];
  const moved = items[2];
  moveItemById(items, 'c', 0, ['a', 'b', 'c']);
  assert.deepEqual(items.map(item => item.id), ['c', 'a', 'b']);
  assert.equal(items[0], moved);
  assert.throws(() => moveItemById(items, 'b', 0, ['a', 'b', 'c']), /CONFLICT/);
});

test('storage failures leave the persisted value untouched', async () => {
  const original = JSON.stringify(validData());
  class FailingStorage extends MemoryStorage { setItem() { throw new Error('QuotaExceededError'); } }
  const storage = new FailingStorage(original), store = new Store(storage, new Locks(), () => new Date('2026-09-03T12:00:00'));
  await assert.rejects(store.change(data => data.todosLong.push({ id: 'new', text: 'Not saved', done: false })), /QuotaExceededError/);
  assert.equal(storage.getItem(LS_KEY), original);
});

test('the storage lease fallback also merges concurrent additions', async () => {
  const storage = new MemoryStorage(JSON.stringify(emptyData()));
  const a = new Store(storage, null, () => new Date('2026-09-03T12:00:00'));
  const b = new Store(storage, null, () => new Date('2026-09-03T12:00:00'));
  await Promise.all([
    a.change(data => data.todosLong.push({ id: 'lease-a', text: 'A', done: false })),
    b.change(data => data.todosLong.push({ id: 'lease-b', text: 'B', done: false })),
  ]);
  assert.deepEqual(normalize(JSON.parse(storage.getItem(LS_KEY))).todosLong.map(item => item.id).sort(), ['lease-a', 'lease-b']);
});

test('input method composition is recognized', () => {
  assert.equal(composing({ isComposing: true, keyCode: 13 }), true);
  assert.equal(composing({ isComposing: false, keyCode: 229 }), true);
  assert.equal(composing({ isComposing: false, keyCode: 13 }), false);
});

test('phone file bridge serializes writes, survives relaunch, and retries after a failed save', async () => {
  let json, fail = false;
  const bridge = { async postMessage(message) {
    await new Promise(resolve => setTimeout(resolve, 2));
    if (message.action === 'read') return json;
    assert.equal(message.action, 'write');
    if (fail) throw new Error('FILE_ERROR');
    json = message.json;
  } };
  const phone = createPhoneStore(bridge);
  assert.deepEqual(await phone.read(), emptyData());
  const add = id => data => data.todosLong.push({ id, text: id, done: false });
  await Promise.all([phone.change(add('first')), phone.change(add('second'))]);
  fail = true;
  await assert.rejects(phone.change(add('third')), /FILE_ERROR/);
  assert.equal(phone.raw, json);
  fail = false;
  await phone.change(add('third'));
  const relaunched = createPhoneStore(bridge);
  assert.deepEqual((await relaunched.read()).todosLong.map(item => item.id), ['first', 'second', 'third']);
});

test('input text is cleared only after its exact value is saved', () => {
  assert.equal(inputValueAfterSave('Important draft', 'Important draft', false), 'Important draft');
  assert.equal(inputValueAfterSave('Changed while saving', 'Old draft', true), 'Changed while saving');
  assert.equal(inputValueAfterSave('Saved draft', 'Saved draft', true), '');
});

test('phone todo order survives queued additions, manual sorting, rollover and relaunch', async () => {
  let json = null;
  const bridge = { async postMessage(message) {
    await new Promise(resolve => setTimeout(resolve, 1));
    if (message.action === 'read') return json;
    json = message.json;
  } };
  const phone = createPhoneStore(bridge);
  phone.now = () => new Date('2026-09-03T12:00:00');
  const key = '2026-W36';
  await Promise.all(['a', 'b', 'c'].map(id => phone.change(data => {
    (data.todosWeek[key] ||= []).unshift({ id, text: id, done: id === 'b' });
    data.todosLong.push({ id: 'long-' + id, text: id, done: false });
  })));
  assert.deepEqual((await phone.read()).todosWeek[key].map(t => t.id), ['c', 'b', 'a']);
  await phone.change(data => {
    moveItemById(data.todosWeek[key], 'a', 0, ['c', 'b', 'a']);
    moveItemById(data.todosLong, 'long-c', 0, ['long-a', 'long-b', 'long-c']);
  });
  await assert.rejects(phone.change(data => moveItemById(data.todosWeek[key], 'a', 1, ['c', 'b', 'a'])), /CONFLICT/);
  const restored = await createPhoneStore(bridge).read();
  assert.deepEqual(restored.todosWeek[key].map(t => t.id), ['a', 'c', 'b']);
  assert.equal(restored.todosWeek[key][2].done, true);
  assert.deepEqual(restored.todosLong.map(t => t.id), ['long-c', 'long-a', 'long-b']);
  restored.todosWeek['2026-W37'] = [{ id: 'new-week', text: 'Next', done: false }];
  rolloverTodos(restored, new Date('2026-09-07T00:00:00'));
  assert.deepEqual(restored.todosWeek['2026-W37'].map(t => t.id), ['new-week', 'a', 'c']);
  assert.deepEqual(restored.todosWeek[key].map(t => t.id), ['b']);
});

test('phone background flush waits for queued native writes, including a later edit', async () => {
  let json, release;
  const gate = new Promise(resolve => { release = resolve; });
  const phone = createPhoneStore({ async postMessage(message) {
    if (message.action === 'read') return json;
    await gate;
    json = message.json;
  } });
  const add = id => data => data.todosLong.push({ id, text: id, done: false });
  const first = phone.change(add('first'));
  let drained = false;
  const flush = phone.whenIdle().then(() => { drained = true; });
  const second = phone.change(add('second'));
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(drained, false);
  release();
  await flush;
  assert.deepEqual(JSON.parse(json).todosLong.map(item => item.id), ['first', 'second']);
  await Promise.all([first, second]);
});

test('UI source contains responsive, persistence, timing, focus, and escaping guards', () => {
  const html = fs.readFileSync(path.join(__dirname, '../app/index.html'), 'utf8');
  assert.match(html, /@media \(max-width: 1180px\)/);
  assert.match(html, /@media \(max-width: 900px\)/);
  assert.match(html, /setInterval\(synchronize, 30000\)/);
  assert.match(html, /window\.addEventListener\('storage'/);
  assert.match(html, /data-id="\$\{esc\(/);
  assert.match(html, /role="checkbox" aria-checked/);
  assert.match(html, /pointerDown = true/);
  assert.match(html, /HOLD_TO_DRAG_MS/);
  assert.match(html, /setPointerCapture\(drag\.pointerId\)/);
  assert.match(html, /suppressedGoalClick/);
  assert.doesNotMatch(html, /class="drag"/);
  assert.match(html, /saveGoalPosition/);
  assert.match(html, /plannerFlushPendingEdits/);
});
