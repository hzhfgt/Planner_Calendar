'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
  LS_KEY, addDays, dkey, emptyData, isoWeek, mondayOf, mondayOfWeekKey,
  normalize, rolloverTodos, same, composing, inputValueAfterSave,
  resolveWeekTarget, assertUnchanged, moveItemById, syncDateState, Store, weekKeyOf,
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
  assert.deepEqual(normalize(validData()), validData());
});

test('invalid replacement is atomic and does not overwrite the previous planner', async () => {
  const original = JSON.stringify(validData()), storage = new MemoryStorage(original);
  const store = new Store(storage, new Locks(), () => new Date('2026-09-03T12:00:00'));
  store.read();
  await assert.rejects(store.change(() => {}, { replace: { ...emptyData(), weeks: { '2026-W36': {} } }, expectedRaw: original }), /INVALID_DATA/);
  assert.equal(storage.getItem(LS_KEY), original);
});

test('a valid replacement refuses stale imports', async () => {
  const original = JSON.stringify(validData()), storage = new MemoryStorage(original), locks = new Locks();
  const a = new Store(storage, locks, () => new Date('2026-09-03T12:00:00'));
  const b = new Store(storage, locks, () => new Date('2026-09-03T12:00:00'));
  a.read(); b.read();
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
  const expectedA = a.read().goals[0], expectedB = b.read().goals[0];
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

test('input text is cleared only after its exact value is saved', () => {
  assert.equal(inputValueAfterSave('Important draft', 'Important draft', false), 'Important draft');
  assert.equal(inputValueAfterSave('Changed while saving', 'Old draft', true), 'Changed while saving');
  assert.equal(inputValueAfterSave('Saved draft', 'Saved draft', true), '');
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
  assert.match(html, /inputValueAfterSave\(input\.value, raw, success\)/);
});
