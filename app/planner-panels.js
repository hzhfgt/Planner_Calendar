'use strict';

function setupGoalOverview() {
  const box = $('.overview');
  const track = box.querySelector('.goal-pages');
  const tabsWrap = box.querySelector('.period-tabs');
  const tabs = [...tabsWrap.querySelectorAll('button')];
  let selected = 0, programmaticTarget = null, programmaticTimer = null;

  function select(index) {
    selected = index;
    tabsWrap.style.setProperty('--page', index);
    tabs.forEach((tab, i) => {
      tab.setAttribute('aria-selected', String(i === index));
      tab.tabIndex = i === index ? 0 : -1;
      track.children[i].setAttribute('aria-hidden', String(i !== index));
    });
    if (document.activeElement && track.contains(document.activeElement) &&
        !track.children[index].contains(document.activeElement)) {
      document.activeElement.blur();
    }
  }
  function clearProgrammatic() {
    programmaticTarget = null;
    clearTimeout(programmaticTimer);
    programmaticTimer = null;
  }
  function navigate(index) {
    select(index);
    const width = track.clientWidth;
    if (!width) return;
    const targetLeft = index * width;
    if (Math.abs(track.scrollLeft - targetLeft) <= 1) { clearProgrammatic(); return; }
    const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (reduced) {
      clearProgrammatic();
      track.scrollLeft = targetLeft;
    } else {
      programmaticTarget = index;
      clearTimeout(programmaticTimer);
      programmaticTimer = setTimeout(clearProgrammatic, 500);
      track.scrollTo({ left: targetLeft, behavior: 'smooth' });
    }
  }
  tabs.forEach((tab, i) => {
    tab.addEventListener('click', () => navigate(i));
    tab.addEventListener('keydown', event => {
      const dest = { ArrowLeft: (i + 2) % 3, ArrowRight: (i + 1) % 3, Home: 0, End: 2 }[event.key];
      if (dest === undefined) return;
      event.preventDefault(); tabs[dest].focus({ preventScroll: true }); navigate(dest);
    });
  });
  track.addEventListener('pointerdown', clearProgrammatic, { passive: true });
  track.addEventListener('touchstart', clearProgrammatic, { passive: true });
  track.addEventListener('wheel', clearProgrammatic, { passive: true });
  track.addEventListener('scroll', () => {
    const width = track.clientWidth;
    if (!width) return;
    if (programmaticTarget !== null) {
      if (Math.abs(track.scrollLeft - programmaticTarget * width) <= 2) clearProgrammatic();
      return;
    }
    const index = Math.max(0, Math.min(2, Math.round(track.scrollLeft / width)));
    if (index !== selected) select(index);
  }, { passive: true });
  track.addEventListener('scrollend', () => {
    const width = track.clientWidth;
    if (!width) { clearProgrammatic(); return; }
    if (programmaticTarget !== null) {
      if (Math.abs(track.scrollLeft - programmaticTarget * width) <= 2) clearProgrammatic();
      return;
    }
    const index = Math.max(0, Math.min(2, Math.round(track.scrollLeft / width)));
    if (index !== selected) select(index);
  });
  let lastWidth = track.clientWidth;
  new ResizeObserver(() => {
    if (track.clientWidth && track.clientWidth !== lastWidth) {
      lastWidth = track.clientWidth;
      clearProgrammatic();
      track.scrollLeft = selected * track.clientWidth;
    }
  }).observe(track);

  $('#overviewToday').addEventListener('click', async event => {
    const button = event.target.closest('.period-mit-btn');
    if (!button) return;
    if (!await finishEditing()) return;
    syncClock();
    const date = state.today;
    const previous = data.days[date]?.mit || '';
    inlineEdit(button, previous, (value, retry, saved) => changeData(snapshot => {
      assertUnchanged(snapshot.days[date]?.mit || '', saved);
      if (value) snapshot.days[date] = { mit: value }; else delete snapshot.days[date];
    }, { retry }), true);
  });

  function listPage(label, items, empty) {
    const rows = items.slice(0, 3).map(item => `<li class="${item.done ? 'done' : ''}" aria-label="${item.done ? '已完成' : '未完成'}：${esc(item.text)}" title="${esc(item.text)}">${esc(item.text)}</li>`).join('');
    return `<div class="period-label">${label}</div>` + (rows ?
      `<ul class="period-list">${rows}</ul><div class="period-foot">${items.filter(item => item.done).length}/${items.length}${items.length > 3 ? ' · 另有 ' + (items.length - 3) + ' 项' : ''}</div>` :
      `<p class="period-empty">${empty}</p>`);
  }
  return function render(now) {
    const todayKey = dkey(now);
    const today = data.days[todayKey]?.mit || '';
    $('#overviewToday').innerHTML =
      `<div class="period-head">` +
        `<div class="period-label">${now.getMonth() + 1}月${now.getDate()}日 · 周${DOW[(now.getDay() + 6) % 7]}</div>` +
      `</div>` +
      `<button type="button" class="period-mit-btn${today ? '' : ' is-empty'}" data-date="${todayKey}" ${focusAttr('overview-mit:' + todayKey)} aria-label="编辑今日目标" title="${today ? esc(today) : '点击填写今日目标'}">${today ? esc(today) : '＋ 填写今日目标'}</button>`;
    const mon = mondayOf(now), sun = addDays(mon, 6);
    $('#overviewWeek').innerHTML = listPage(`第 ${isoWeek(now).week} 周 · ${mon.getMonth() + 1}/${mon.getDate()}–${sun.getMonth() + 1}/${sun.getDate()}`,
      weekGoals(weekKeyOf(now)), '本周暂无目标');
    const half = now.getMonth() >= 6 ? 1 : 0, year = now.getFullYear();
    $('#overviewHalf').innerHTML = listPage(`${year} · ${half ? '下' : '上'}半年`, data.goals
      .filter(goal => goal.hy === year && goal.hh === half).map(goal => ({ text: goal.title, done: halfGoalDone(goal) })), '本半年暂无目标');
  };
}

function setupTodoHub() {
  const hub = $('#todoHub');
  const track = $('#todoPages');
  const tabsWrap = hub.querySelector('.todo-tabs');
  const tabs = [...tabsWrap.querySelectorAll('button')];
  const pages = [...track.children];
  const mq = matchMedia('(max-width: 900px)');
  let selected = 0, programmaticTarget = null, programmaticTimer = null;

  function clearProgrammatic() {
    programmaticTarget = null;
    clearTimeout(programmaticTimer);
    programmaticTimer = null;
  }

  function applySelection(index, blurOther = true) {
    selected = index;
    tabsWrap.style.setProperty('--page', index);
    tabs.forEach((tab, i) => {
      tab.setAttribute('aria-selected', String(i === index));
      tab.tabIndex = i === index ? 0 : -1;
    });
    if (mq.matches) {
      pages.forEach((page, i) => page.setAttribute('aria-hidden', String(i !== index)));
      if (blurOther && document.activeElement && track.contains(document.activeElement) &&
          !pages[index].contains(document.activeElement)) {
        document.activeElement.blur();
      }
    } else {
      pages.forEach(page => page.removeAttribute('aria-hidden'));
    }
  }

  function show(index, smooth = true) {
    applySelection(index, true);
    if (!mq.matches) return;
    const width = track.clientWidth;
    if (!width) return;
    const targetLeft = index * width;
    if (Math.abs(track.scrollLeft - targetLeft) <= 1) { clearProgrammatic(); return; }
    if (smooth && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
      programmaticTarget = index;
      clearTimeout(programmaticTimer);
      programmaticTimer = setTimeout(clearProgrammatic, 500);
      track.scrollTo({ left: targetLeft, behavior: 'smooth' });
    } else {
      clearProgrammatic();
      track.scrollLeft = targetLeft;
    }
  }

  function showForElement(element, smooth = false) {
    const index = pages.findIndex(page => page.contains(element));
    if (index >= 0 && (index !== selected || (mq.matches && Math.abs(track.scrollLeft - index * track.clientWidth) > 1))) {
      show(index, smooth);
    }
  }

  tabs.forEach((tab, i) => {
    tab.addEventListener('click', () => show(i, true));
    tab.addEventListener('keydown', event => {
      const dest = { ArrowLeft: (i + 2) % 3, ArrowRight: (i + 1) % 3, Home: 0, End: 2 }[event.key];
      if (dest === undefined) return;
      event.preventDefault(); tabs[dest].focus({ preventScroll: true }); show(dest, true);
    });
  });

  track.addEventListener('pointerdown', clearProgrammatic, { passive: true });
  track.addEventListener('touchstart', clearProgrammatic, { passive: true });
  track.addEventListener('wheel', clearProgrammatic, { passive: true });
  track.addEventListener('scroll', () => {
    const width = track.clientWidth;
    if (!mq.matches || !width) return;
    if (programmaticTarget !== null) {
      if (Math.abs(track.scrollLeft - programmaticTarget * width) <= 2) clearProgrammatic();
      return;
    }
    const index = Math.max(0, Math.min(pages.length - 1, Math.round(track.scrollLeft / width)));
    if (index !== selected) applySelection(index, true);
  }, { passive: true });

  track.addEventListener('scrollend', () => {
    const width = track.clientWidth;
    if (!mq.matches || !width) { clearProgrammatic(); return; }
    if (programmaticTarget !== null) {
      if (Math.abs(track.scrollLeft - programmaticTarget * width) <= 2) clearProgrammatic();
      return;
    }
    const index = Math.max(0, Math.min(pages.length - 1, Math.round(track.scrollLeft / width)));
    if (index !== selected) applySelection(index, true);
  });

  let lastTrackWidth = track.clientWidth;
  new ResizeObserver(() => {
    if (!mq.matches) { lastTrackWidth = 0; clearProgrammatic(); return; }
    if (track.clientWidth && track.clientWidth !== lastTrackWidth) {
      lastTrackWidth = track.clientWidth;
      clearProgrammatic();
      track.scrollLeft = selected * track.clientWidth;
    }
  }).observe(track);

  mq.addEventListener('change', () => {
    clearProgrammatic();
    if (mq.matches) {
      lastTrackWidth = track.clientWidth;
      applySelection(selected, false);
      track.scrollLeft = selected * track.clientWidth;
    } else {
      applySelection(selected, false);
    }
  });

  applySelection(0, false);
  return { show, showForElement, get selected() { return selected; } };
}

function setupRecurrenceEditor() {
  const form = $('.repeat-form'), name = $('#ruleText'), start = $('#ruleStart'), frequency = $('#ruleFrequency');
  const interval = $('#ruleInterval'), settings = $('#intervalSettings'), phases = $('#rulePhases');
  let editing = null, working = null, dirty = false, defaultDay = '';
  function syncIntervals() {
    settings.hidden = settings.disabled = frequency.value !== 'interval';
    let previous = start.value;
    for (const date of phases.querySelectorAll('.phase-start')) {
      date.min = previous && previous < '9999-12-31' ? dkey(addDays(new Date(previous + 'T12:00:00'), 1)) : '1000-01-01';
      date.setCustomValidity(date.value && date.value <= previous ? '阶段开始日期必须晚于上一阶段。' : '');
      previous = date.value;
    }
  }
  function appendPhase(phase) {
    const row = $('#phaseTemplate').content.firstElementChild.cloneNode(true);
    row.querySelector('.phase-start').value = phase.start;
    row.querySelector('.phase-days').value = phase.intervalDays;
    phases.append(row);
    return row;
  }
  frequency.addEventListener('change', syncIntervals);
  form.addEventListener('change', () => { dirty = true; });
  form.addEventListener('input', e => {
    dirty = true;
    if (e.target === start || e.target.matches('.phase-start')) syncIntervals();
  });
  $('#addPhase').addEventListener('click', () => {
    dirty = true;
    const days = phases.lastElementChild?.querySelector('.phase-days') || interval;
    const row = appendPhase({ start: '', intervalDays: days.value });
    syncIntervals(); row.querySelector('.phase-start').focus();
  });
  phases.addEventListener('click', e => {
    const remove = e.target.closest('.phase-remove');
    if (!remove) return;
    dirty = true;
    remove.closest('.phase-row').remove(); syncIntervals(); $('#addPhase').focus();
  });
  function reset() {
    dirty = false; editing = null; form.reset(); phases.replaceChildren();
    defaultDay = start.value = state.today;
    syncIntervals();
    $('#ruleCancel').hidden = true; $('#ruleSave').textContent = '添加周期事件';
  }
  function frequencyLabel(rule) {
    if (rule.frequency === 'interval') return '每 ' + rule.intervalDays + ' 天';
    if (rule.frequency === 'daily') return '每天';
    if (rule.frequency === 'weekdays') return '每周一至周五';
    if (rule.frequency === 'weekly') return '每周' + DOW[(new Date(rule.start + 'T12:00:00').getDay() + 6) % 7];
    const day = Number(rule.start.slice(-2));
    return '每月 ' + day + ' 日' + (day > 28 ? '（短月取月末）' : '');
  }
  function render() {
    if (!editing && !name.value && start.value === defaultDay) defaultDay = start.value = state.today;
    $('#ruleCount').textContent = data.recurringTodos.length ? '· ' + data.recurringTodos.length : '';
    $('.repeat-list').innerHTML = data.recurringTodos.map(rule => `<li data-id="${esc(rule.id)}">
      <button class="rule-edit" ${focusAttr('rule-edit:' + rule.id)} aria-label="编辑周期事件：${esc(rule.text)}">${esc(rule.text)}
        <small>${frequencyLabel(rule)} · ${esc(rule.start)} 起</small>
        ${(rule.phases || []).map(phase => `<small>每 ${phase.intervalDays} 天 · ${esc(phase.start)} 起</small>`).join('')}</button>
      <button class="rule-stop" ${focusAttr('rule-stop:' + rule.id)} aria-label="停止重复：${esc(rule.text)}">停止重复</button>
    </li>`).join('');
  }
  function apply(mutator, onSuccess, retry = () => apply(mutator, onSuccess)) {
    if (working) return working;
    form.inert = true;
    working = (async () => {
      if (!await finishEditing() || !await changeData(mutator, { retry })) return false;
      onSuccess(); return true;
    })().finally(() => { working = null; form.inert = false; });
    return working;
  }
  function save(explicit) {
    if (working) return working;
    syncIntervals();
    if (composingInput || !name.value.trim() || !(explicit ? form.reportValidity() : form.checkValidity())) return false;
    const expected = editing, rule = { id: expected?.id || uid(), text: name.value.trim(), frequency: frequency.value, start: start.value };
    if (rule.frequency === 'interval') {
      rule.intervalDays = interval.valueAsNumber;
      if (phases.children.length) rule.phases = [...phases.children].map(row => ({
        start: row.querySelector('.phase-start').value,
        intervalDays: row.querySelector('.phase-days').valueAsNumber,
      }));
    }
    return apply(snapshot => {
      if (expected) {
        const index = snapshot.recurringTodos.findIndex(r => r.id === expected.id);
        assertUnchanged(snapshot.recurringTodos[index], expected);
        snapshot.recurringTodos[index] = rule;
      } else snapshot.recurringTodos.push(rule);
    }, () => { reset(); toast('周期事件已保存'); }, () => form.requestSubmit());
  }
  const flush = () => working || !dirty || save(false);
  form.addEventListener('submit', event => { event.preventDefault(); save(true); });
  form.addEventListener('focusout', () => setTimeout(() => {
    if (!form.contains(document.activeElement)) flush();
  }, 0));
  $('.repeat-settings').addEventListener('toggle', e => { if (!e.target.open) flush(); });
  $('#ruleCancel').addEventListener('click', reset);
  $('.repeat-list').addEventListener('click', async event => {
    const button = event.target.closest('button');
    if (!button || ((dirty || working) && !await flush())) return;
    const rule = data.recurringTodos.find(item => item.id === button.closest('li').dataset.id);
    if (!rule) return;
    if (button.matches('.rule-edit')) {
      editing = clone(rule); name.value = rule.text; start.value = rule.start; frequency.value = rule.frequency;
      interval.value = rule.intervalDays ?? interval.defaultValue; phases.replaceChildren();
      (rule.phases || []).forEach(appendPhase); syncIntervals();
      $('#ruleCancel').hidden = false; $('#ruleSave').textContent = '保存修改'; name.focus();
    } else if (confirm('停止这个周期事件？已加入待办的事项会保留。')) {
      apply(snapshot => {
        const index = snapshot.recurringTodos.findIndex(item => item.id === rule.id);
        assertUnchanged(snapshot.recurringTodos[index], rule); snapshot.recurringTodos.splice(index, 1);
      }, () => { if (editing?.id === rule.id) reset(); toast('已停止重复'); });
    }
  });
  reset();
  return { render, reset, flush };
}
