'use strict';

const SAVE_PAUSE = 550;

// A pause, blur and background flush may overlap. Compare against the last
// successful write, not the value from when the editor first opened.
function serialSaver(initial, persist) {
  let saved = initial, tail = Promise.resolve();
  return value => {
    const result = tail.then(async () => {
      if (same(saved, value)) return true;
      if (!await persist(value, saved)) return false;
      saved = value;
      return true;
    });
    tail = result.catch(() => {});
    return result;
  };
}

function setupQuickEntries() {
  const selector = '.bare-input, .gadd-input, .nadd-input';
  const active = new Map(), finishing = new Set(), latest = new WeakMap(), indicators = new Map();
  function show(input, open) {
    if (!input.matches('.bare-input')) return;
    input.hidden = !open;
    indicators.get(input).textContent = '';
    document.querySelector(`[aria-controls="${input.id}"]`).setAttribute('aria-expanded', String(open));
  }
  document.querySelectorAll('.todo-add').forEach(button => {
    const input = document.getElementById(button.getAttribute('aria-controls'));
    const status = document.createElement('small');
    status.className = 'entry-status'; status.setAttribute('role', 'status');
    button.before(status); indicators.set(input, status);
    button.addEventListener('click', () => {
      if (composingInput) return;
      for (const field of document.querySelectorAll('.bare-input:not([hidden])')) finish(field, field !== input);
      if (typeof todoHub !== 'undefined') todoHub.showForElement(input, false);
      show(input, true); input.focus();
    });
  });

  function session(input) {
    if (active.has(input)) return active.get(input);
    const previousWeek = state.selWeek, following = state.followNow;
    syncClock();
    const week = resolveWeekTarget(input.dataset.week, previousWeek, following, state.selWeek);
    const day = state.today, id = uid();
    function listFor(snapshot, previous) {
      if (input.id === 'todoTodayAdd') return todoDay(snapshot, day).items;
      if (input.id === 'todoLongAdd') return snapshot.todosLong;
      if (input.id !== 'todoWeekAdd') return mutableWeekGoals(snapshot, week);
      // An unfinished week todo may have rolled into the new week since the last pause.
      if (previous) return todoArray(snapshot, id, false);
      return (snapshot.todosWeek[week] ||= []);
    }
    const entry = { id, timer: null, save: serialSaver('', (text, previous) => changeData(snapshot => {
      const list = listFor(snapshot, previous);
      const index = list.findIndex(t => t.id === id);
      assertUnchanged(list[index]?.text, previous || undefined);
      if (!text) list.splice(index, 1);
      else if (index >= 0) list[index].text = text;
      else {
        const item = { id, text, done: false };
        if (input.id === 'todoTodayAdd' || input.id === 'todoWeekAdd') list.unshift(item);
        else list.push(item);
      }
    })) };
    active.set(input, entry); latest.set(input, entry);
    return entry;
  }

  function finish(input, hide = true) {
    if (composingInput === input) { flushAfterComposition = true; return Promise.resolve(false); }
    const raw = input.value;
    const status = indicators.get(input);
    if (status) status.textContent = '';
    if (!active.has(input) && !raw.trim()) {
      if (hide) show(input, false);
      return Promise.resolve(true);
    }
    const entry = session(input);
    clearTimeout(entry.timer); active.delete(input);
    input.value = '';
    if (hide) show(input, false);
    const save = async () => {
      const ok = await entry.save(raw.trim());
      if (ok) {
        failedAdds.delete(entry.id);
        if (active.get(input) === entry && input.value === raw) {
          active.delete(input); input.value = ''; show(input, false);
        }
        clearError();
      } else {
        if (latest.get(input) === entry && !input.value && input.isConnected) {
          input.value = raw; active.set(input, entry); show(input, true);
        }
        failedAdds.set(entry.id, () => active.get(input) === entry ? finish(input) : save());
        reportAddFailures();
      }
      return ok;
    };
    const work = save();
    finishing.add(work);
    work.finally(() => { finishing.delete(work); renderAll(); });
    return work;
  }
  function schedule(e) {
    const input = e.target;
    if (!input.matches(selector)) return;
    const entry = session(input);
    clearTimeout(entry.timer);
    const status = indicators.get(input);
    if (status) status.textContent = '';
    if (e.isComposing || composingInput === input) return;
    entry.timer = setTimeout(async () => {
      if (active.get(input) !== entry || composingInput === input) return;
      const value = input.value.trim();
      if (await entry.save(value)) {
        if (failedAdds.delete(entry.id)) clearError();
        if (status && value && active.get(input) === entry && input.value.trim() === value) status.textContent = '已保存';
      } else if (active.get(input) === entry) {
        failedAdds.set(entry.id, () => finish(input)); reportAddFailures();
      }
    }, SAVE_PAUSE);
  }
  document.addEventListener('input', schedule);
  document.addEventListener('compositionend', e => {
    if (document.activeElement === e.target && e.target.value) schedule(e);
  });
  document.addEventListener('focusout', e => {
    if (e.target.matches(selector) && (active.has(e.target) || e.target.value)) finish(e.target);
  });
  document.addEventListener('keydown', e => {
    if (!e.target.matches(selector) || isComposing(e)) return;
    if (e.key === 'Enter') { e.preventDefault(); finish(e.target, false); }
  });
  return {
    get busy() { return !!(active.size || finishing.size); },
    async flush() {
      const writes = [...active.keys()].map(input => finish(input));
      return (await Promise.all([...finishing, ...writes])).every(Boolean);
    },
  };
}
