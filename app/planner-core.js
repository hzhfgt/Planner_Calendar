'use strict';

var PlannerCore = (() => {
  const LS_KEY = 'planner.data.v1';
  const LOCK_KEY = 'planner.data.lock.v1';
  const uid = () => globalThis.crypto?.randomUUID?.() || Date.now().toString(36) + Math.random().toString(36).slice(2);
  const pad2 = n => String(n).padStart(2, '0');
  const dkey = d => `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
  const addDays = (d, n) => new Date(d.getFullYear(), d.getMonth(), d.getDate() + n);
  const mondayOf = d => addDays(d, -((d.getDay() + 6) % 7));
  function isoWeek(date) {
    const thursday = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
    thursday.setUTCDate(thursday.getUTCDate() - ((thursday.getUTCDay() + 6) % 7) + 3);
    const first = new Date(Date.UTC(thursday.getUTCFullYear(), 0, 4));
    first.setUTCDate(first.getUTCDate() - ((first.getUTCDay() + 6) % 7) + 3);
    return { year: thursday.getUTCFullYear(), week: 1 + Math.round((thursday - first) / 6048e5) };
  }
  const weekKeyOf = date => { const w = isoWeek(date); return `${w.year}-W${pad2(w.week)}`; };
  function mondayOfWeekKey(key) {
    const [year, week] = key.split('-W').map(Number);
    return addDays(mondayOf(new Date(year, 0, 4)), (week - 1) * 7);
  }
  function elapsedProgress(start, end, now = new Date()) {
    const fraction = Math.max(0, Math.min(1, (now - start) / (end - start)));
    return { fraction, percent: Math.floor(fraction * 100) };
  }
  const halfGoalDone = goal => (goal?.progress ?? 0) >= 100;
  // Keep legacy partial values in backups until completion is explicitly changed.
  const goalProgressForCompletion = (goal, done) =>
    goal && halfGoalDone(goal) === done ? goal.progress : done ? 100 : 0;
  const emptyData = () => ({ goals: [], weeks: {}, days: {}, todosWeek: {}, todosLong: [], todosDay: {}, recurringTodos: [] });
  const repeatFrequencies = ['daily', 'weekdays', 'weekly', 'monthly', 'interval'];
  const validInterval = n => Number.isSafeInteger(n) && n > 0;
  const todoDay = (data, key) => (data.todosDay[key] ||= { items: [], issued: [] });
  const clone = value => JSON.parse(JSON.stringify(value));
  const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
  const composing = event => event.isComposing || event.keyCode === 229;
  const inputValueAfterSave = (current, submitted, success) => success && current === submitted ? '' : current;
  const resolveWeekTarget = (inputWeek, previousSelected, wasFollowingNow, currentSelected) =>
    !inputWeek || (wasFollowingNow && inputWeek === previousSelected) ? currentSelected : inputWeek;
  const record = value => value !== null && typeof value === 'object' && !Array.isArray(value);
  const text = value => typeof value === 'string' && value.length <= 100000;
  const validId = value => typeof value === 'string' && value.length > 0 && value.length <= 200;
  const validWeek = key => /^\d{4}-W\d{2}$/.test(key) && +key.slice(0, 4) >= 1000 && weekKeyOf(mondayOfWeekKey(key)) === key;
  function validDay(key) {
    if (typeof key !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(key) || +key.slice(0, 4) < 1000) return false;
    const [year, month, day] = key.split('-').map(Number);
    return dkey(new Date(year, month - 1, day)) === key;
  }
  function requireValue(condition) {
    if (!condition) throw new Error('INVALID_DATA');
  }

  // Build a fresh, allowlisted object; never retain unvalidated imported records.
  function normalize(input) {
    requireValue(record(input));
    const output = emptyData();
    const keys = Object.keys(output);
    requireValue(['goals', 'weeks', 'days', 'todosWeek', 'todosLong'].every(key => Object.hasOwn(input, key)) &&
      Object.keys(input).every(key => keys.includes(key)));
    const taskIds = new Set();
    function tasks(items, ids = new Set()) {
      requireValue(Array.isArray(items));
      return items.map(item => {
        requireValue(record(item) && validId(item.id) && !ids.has(item.id) && text(item.text) && typeof item.done === 'boolean');
        ids.add(item.id);
        return { id: item.id, text: item.text, done: item.done };
      });
    }
    requireValue(Array.isArray(input.goals));
    const goalIds = new Set();
    output.goals = input.goals.map(goal => {
      requireValue(record(goal) && validId(goal.id) && !goalIds.has(goal.id) && text(goal.title) && text(goal.note ?? '') &&
        Number.isFinite(goal.progress) && goal.progress >= 0 && goal.progress <= 100 &&
        Number.isInteger(goal.hy) && goal.hy >= 1000 && goal.hy <= 9999 && (goal.hh === 0 || goal.hh === 1));
      goalIds.add(goal.id);
      return { id: goal.id, title: goal.title, note: goal.note ?? '', progress: goal.progress, hy: goal.hy, hh: goal.hh };
    });
    requireValue(record(input.weeks) && record(input.days) && record(input.todosWeek));
    for (const [key, week] of Object.entries(input.weeks)) {
      requireValue(validWeek(key) && record(week));
      output.weeks[key] = { goals: tasks(week.goals) };
    }
    for (const [key, day] of Object.entries(input.days)) {
      requireValue(validDay(key) && record(day) && text(day.mit));
      output.days[key] = { mit: day.mit };
    }
    for (const [key, items] of Object.entries(input.todosWeek)) {
      requireValue(validWeek(key));
      output.todosWeek[key] = tasks(items, taskIds);
    }
    output.todosLong = tasks(input.todosLong, taskIds);
    if (Object.hasOwn(input, 'todosDay')) {
      requireValue(record(input.todosDay));
      for (const [key, day] of Object.entries(input.todosDay)) {
        requireValue(validDay(key) && record(day) && Array.isArray(day.issued) &&
          day.issued.every(validId) && new Set(day.issued).size === day.issued.length);
        output.todosDay[key] = { items: tasks(day.items, taskIds), issued: [...day.issued] };
      }
    }
    if (Object.hasOwn(input, 'recurringTodos')) {
      requireValue(Array.isArray(input.recurringTodos));
      const ids = new Set();
      output.recurringTodos = input.recurringTodos.map(rule => {
        requireValue(record(rule) && validId(rule.id) && !ids.has(rule.id) && text(rule.text) &&
          rule.text.trim() && repeatFrequencies.includes(rule.frequency) && validDay(rule.start));
        ids.add(rule.id);
        const result = { id: rule.id, text: rule.text, frequency: rule.frequency, start: rule.start };
        if (rule.frequency === 'interval') {
          requireValue(validInterval(rule.intervalDays));
          result.intervalDays = rule.intervalDays;
          if (Object.hasOwn(rule, 'phases')) {
            requireValue(Array.isArray(rule.phases));
            let previous = rule.start;
            result.phases = rule.phases.map(phase => {
              requireValue(record(phase) && validDay(phase.start) && phase.start > previous && validInterval(phase.intervalDays));
              previous = phase.start;
              return { start: phase.start, intervalDays: phase.intervalDays };
            });
          }
        }
        return result;
      });
    }
    return output;
  }

  function dueOn(rule, now, key) {
    if (key < rule.start) return false;
    if (rule.frequency === 'daily') return true;
    if (rule.frequency === 'interval') {
      let active = rule;
      for (const phase of rule.phases || []) {
        if (phase.start > key) break;
        active = phase;
      }
      // ISO date-only strings parse at UTC midnight: local DST changes cannot shift the cadence.
      return ((Date.parse(key) - Date.parse(active.start)) / 86400000) % active.intervalDays === 0;
    }
    if (rule.frequency === 'weekdays') return now.getDay() >= 1 && now.getDay() <= 5;
    if (rule.frequency === 'weekly') return now.getDay() === new Date(rule.start + 'T12:00:00').getDay();
    const last = new Date(now.getFullYear(), now.getMonth() + 1, 0).getDate();
    return now.getDate() === Math.min(+rule.start.slice(-2), last);
  }

  function issueRecurringTodos(data, now) {
    const key = dkey(now);
    // Keep the receipt even if the user deletes or renames today's occurrence.
    const issued = new Set(data.todosDay[key]?.issued);
    for (const rule of data.recurringTodos) {
      if (issued.has(rule.id) || !dueOn(rule, now, key)) continue;
      const day = todoDay(data, key);
      day.issued.push(rule.id);
      day.items.push({ id: uid(), text: rule.text, done: false });
    }
  }

  function rolloverTodos(data, now) {
    const current = weekKeyOf(now);
    for (const key of Object.keys(data.todosWeek).sort()) {
      if (key >= current) continue;
      const pending = data.todosWeek[key].filter(item => !item.done);
      if (!pending.length) continue;
      (data.todosWeek[current] ||= []).push(...pending);
      data.todosWeek[key] = data.todosWeek[key].filter(item => item.done);
    }
  }

  function assertUnchanged(actual, expected) {
    if (!same(actual, expected)) throw new Error('CONFLICT');
  }

  function moveItemById(items, id, toIndex, expectedIds) {
    assertUnchanged(items.map(item => item.id), expectedIds);
    const fromIndex = items.findIndex(item => item.id === id);
    if (fromIndex < 0 || !Number.isInteger(toIndex) || toIndex < 0 || toIndex >= items.length) {
      throw new Error('CONFLICT');
    }
    const [item] = items.splice(fromIndex, 1);
    items.splice(toIndex, 0, item);
    return items;
  }

  function syncDateState(state, now) {
    const today = dkey(now);
    if (today === state.today) return false;
    const oldDate = new Date(state.today + 'T12:00:00');
    const oldHalf = oldDate.getFullYear() * 2 + (oldDate.getMonth() >= 6 ? 1 : 0);
    const newHalf = now.getFullYear() * 2 + (now.getMonth() >= 6 ? 1 : 0);
    if (state.halfOffset !== 0) state.halfOffset += oldHalf - newHalf;
    state.today = today;
    if (state.followNow) { state.selWeek = weekKeyOf(now); state.calendarFocus = today; }
    return true;
  }

  class Store {
    constructor(storage, locks, now = () => new Date()) {
      this.storage = storage;
      this.locks = locks;
      this.now = now;
      this.raw = null;
    }
    async read() {
      const raw = await this.storage.getItem(LS_KEY);
      this.raw = raw;
      const data = raw === null ? emptyData() : normalize(JSON.parse(raw));
      return data;
    }
    async change(mutator, options = {}) {
      // Cross-tab read/modify/write must share a lock, including imports and rollovers.
      const transaction = async () => {
        const raw = await this.storage.getItem(LS_KEY);
        const now = this.now();
        let next;
        if (options.replace) {
          assertUnchanged(raw, options.expectedRaw);
          next = normalize(options.replace);
        } else {
          next = raw === null ? emptyData() : normalize(JSON.parse(raw));
        }
        rolloverTodos(next, now);
        mutator(next, now);
        next = normalize(next);
        issueRecurringTodos(next, now);
        const serialized = JSON.stringify(next);
        if (serialized !== raw) {
          await this.storage.setItem(LS_KEY, serialized);
        }
        this.raw = serialized;
        return next;
      };
      return this.locks?.request ? this.locks.request(LS_KEY, transaction) : this.withLease(transaction);
    }
    async withLease(callback) {
      const token = `${Date.now().toString(36)}.${Math.random().toString(36).slice(2)}`;
      const deadline = Date.now() + 5000;
      while (Date.now() < deadline) {
        let lease = null;
        try { lease = JSON.parse(this.storage.getItem(LOCK_KEY)); } catch {}
        if (!lease || !lease.token || !Number.isFinite(lease.expires) || lease.expires <= Date.now()) {
          this.storage.setItem(LOCK_KEY, JSON.stringify({ token, expires: Date.now() + 2000 }));
          await new Promise(resolve => setTimeout(resolve, 12 + Math.random() * 12));
          try { lease = JSON.parse(this.storage.getItem(LOCK_KEY)); } catch { lease = null; }
          if (lease?.token === token) {
            try { return await callback(); }
            finally {
              try {
                const current = JSON.parse(this.storage.getItem(LOCK_KEY));
                if (current?.token === token) this.storage.removeItem(LOCK_KEY);
              } catch {}
            }
          }
        }
        await new Promise(resolve => setTimeout(resolve, 20 + Math.random() * 20));
      }
      throw new Error('LOCK_TIMEOUT');
    }
  }

  // The iPhone app owns one web view. Serialize edits until the native file write replies.
  function createPhoneStore(bridge) {
    let tail = Promise.resolve();
    const store = new Store({
      getItem: async () => (await bridge.postMessage({ action: 'read' })) ?? null,
      setItem: (_key, json) => bridge.postMessage({ action: 'write', json }),
    }, {
      request(_key, work) {
        const result = tail.then(work);
        tail = result.catch(() => {});
        return result;
      },
    });
    store.whenIdle = async () => {
      // Include writes queued while the previous native reply was in flight.
      let pending;
      do { pending = tail; await pending; } while (pending !== tail);
    };
    return store;
  }

  return { LS_KEY, LOCK_KEY, uid, pad2, dkey, addDays, mondayOf, isoWeek, weekKeyOf, mondayOfWeekKey,
    elapsedProgress, halfGoalDone, goalProgressForCompletion,
    emptyData, normalize, rolloverTodos, todoDay, clone, same, composing, inputValueAfterSave,
    resolveWeekTarget, assertUnchanged, moveItemById, syncDateState, Store, createPhoneStore };
})();

if (typeof module !== 'undefined') module.exports = PlannerCore;
