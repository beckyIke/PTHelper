(function () {
  'use strict';
  const { createStore, scheduleDates, datePlus, shiftMonth, TODAY } = window.PTDemo;
  const store = createStore();
  const ui = { clinic: 'evergreen', page: 'overview', patient: null, patientTab: 'Overview', search: '', filter: 'All patients', routineFilter: 'All routines', area: '', category: '', period: 30, progressFilter: 'all', progressPatient: '', menu: false, draft: null, dirty: false };
  const app = document.getElementById('app'), dialog = document.getElementById('dialog');
  let toastTimer, pendingMedia = null, dialogFocus = null;
  const mediaURLs = new Set();
  ui.calendarMonth = TODAY.slice(0, 7);
  const esc = value => String(value ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const paths = {
    home: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
    people: '<circle cx="9" cy="7" r="3"/><path d="M3 21v-3a6 6 0 0 1 12 0v3M16 4a3 3 0 0 1 0 6m3 11v-3a6 6 0 0 0-2-4"/>',
    routine: '<rect x="5" y="4" width="15" height="17" rx="2"/><path d="M9 4V2m7 2V2M9 10h7m-7 4h7m-7 4h4"/>',
    exercise: '<path d="m4 7 3-3m10 16 3-3M3 10l7-7m4 18 7-7M7 10l7 7m-4-10 7 7"/>',
    chart: '<path d="M4 3v17h17M8 15l4-5 4 3 5-7"/>',
    clinic: '<path d="M4 21V5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v16M2 21h20M9 21v-5h6v5M9 7h6m-3-3v6M8 13h1m6 0h1"/>',
    arrow: '<path d="M4 12h15m-5-5 5 5-5 5"/>',
    back: '<path d="M20 12H5m5-5-5 5 5 5"/>',
    chevron: '<path d="m9 5 7 7-7 7"/>',
    down: '<path d="m6 9 6 6 6-6"/>',
    up: '<path d="m6 15 6-6 6 6"/>',
    search: '<circle cx="10.5" cy="10.5" r="6.5"/><path d="m16 16 5 5"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    close: '<path d="m6 6 12 12M6 18 18 6"/>',
    check: '<path d="m5 12 4 4L19 6"/>',
    clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    bell: '<path d="M18 8a6 6 0 0 0-12 0v7l-2 3h16l-2-3Zm-8 13h4"/>',
    calendar: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M7 3v4m10-4v4M3 11h18m-14 4h2m4 0h2"/>',
    shield: '<path d="m12 2 8 3v6c0 5-8 11-8 11S4 16 4 11V5Zm-4 9 3 3 5-6"/>',
    info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v6m0-10v1"/>',
    heart: '<path d="M20.8 4.6a5.5 5.5 0 0 0-7.8 0l-1 1-1-1a5.5 5.5 0 0 0-7.8 7.8L12 21l8.8-8.6a5.5 5.5 0 0 0 0-7.8Z"/>',
    checkCircle: '<circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/>',
    edit: '<path d="m15 4 5 5M4 20l4-1L21 6l-4-4L4 15Z"/>',
    play: '<path d="m8 4 12 8-12 8Z"/>',
    stop: '<rect x="6" y="6" width="12" height="12" rx="1"/>',
    trash: '<path d="M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7"/>',
    mail: '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 6 9 7 9-7"/>',
    photo: '<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="8" cy="8" r="1.5"/><path d="m3 17 6-5 4 3 4-5 4 4"/>',
    video: '<rect x="2" y="5" width="14" height="14" rx="2"/><path d="m16 9 6-4v14l-6-4"/>',
    lock: '<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V6a4 4 0 0 1 8 0v4m-4 5v2"/>',
    menu: '<path d="M4 6h16M4 12h16M4 18h16"/>',
    reset: '<path d="M3 10a9 9 0 1 1 1 8M3 4v6h6"/>',
    leaf: '<path d="M20 3C7 2 2 8 5 15s14 6 15-12ZM5 20l10-10"/>',
    settings: '<path d="M5 3v18m7-18v18m7-18v18M2 8h6m1 8h6m1-10h6"/>'
  };
  const icon = name => `<svg class="icon" viewBox="0 0 24 24" aria-hidden="true">${paths[name] || paths.info}</svg>`;
  const attrs = data => Object.entries(data).map(([key, value]) => `data-${key}="${esc(value)}"`).join(' ');
  function btn(label, action, data = {}, style = '', glyph = '') {
    return `<button type="button" class="btn ${style}" data-act="${action}" ${attrs(data)}>${glyph ? icon(glyph) : ''}${esc(label)}</button>`;
  }
  function textBtn(label, action, data = {}, glyph = 'arrow') {
    return `<button type="button" class="text-btn" data-act="${action}" ${attrs(data)}>${esc(label)}${glyph ? icon(glyph) : ''}</button>`;
  }
  const iconBtn = (label, action, data, glyph, disabled = false) => `<button type="button" class="icon-btn" aria-label="${esc(label)}" title="${esc(label)}" data-act="${action}" ${attrs(data)} ${disabled ? 'disabled' : ''}>${icon(glyph)}</button>`;
  const dateLabel = (value, options = { month: 'short', day: 'numeric' }) => new Date(`${value}T12:00:00Z`).toLocaleDateString('en-US', { ...options, timeZone: 'UTC' });
  const initials = name => name.split(/\s+/).map(p => p[0]).slice(0, 2).join('');
  const avatar = (p, size = '') => `<span class="avatar tone-${p.name.charCodeAt(0) % 5} ${size}" aria-hidden="true">${esc(initials(p.name))}</span>`;
  const tag = (text, tone = '') => `<span class="tag ${tone}">${esc(text)}</span>`;
  const stateTag = value => tag(value, { Active: 'green dot', Completed: 'green', Published: 'green', Invited: 'amber dot', Partial: 'amber', Pending: 'amber', Skipped: 'red', Paused: 'amber', Draft: '', Upcoming: 'blue', Manual: 'blue', 'No report': '' }[value] || '');
  const patients = () => store.list('patients', ui.clinic);
  const routines = () => store.list('routines', ui.clinic);
  const sessions = () => store.list('sessions', ui.clinic);
  const assignments = () => store.list('assignments', ui.clinic);
  const person = id => store.get('patients', ui.clinic, id);
  const concerns = () => sessions().filter(s => s.concern && !s.reviewed).sort((a, b) => b.date.localeCompare(a.date));
  const imagePath = (id, animated = false) => `assets/exercises/${esc(id)}.${animated ? 'gif' : 'png'}`;
  function exerciseImage(ex, className = '', decorative = false) {
    if (ex.builtIn) return `<img class="${className}" src="${imagePath(ex.id)}" alt="${decorative ? '' : esc(ex.name + ' demonstration')}" loading="lazy">`;
    if (ex.media?.kind === 'image') return `<img class="${className}" src="${esc(ex.media.url)}" alt="${decorative ? '' : esc(ex.name + ' demonstration')}" loading="lazy">`;
    return `<span class="placeholder-icon">${icon(ex.media?.kind === 'video' ? 'video' : 'exercise')}</span>`;
  }
  function toast(message) {
    const el = document.getElementById('toast');
    el.textContent = message; el.classList.add('visible');
    clearTimeout(toastTimer); toastTimer = setTimeout(() => el.classList.remove('visible'), 4200);
  }
  function titleBlock(title, subtitle, actions = '') {
    return `<div class="page-heading"><div><h1 tabindex="-1">${esc(title)}</h1><p>${esc(subtitle)}</p></div><div class="heading-actions">${actions}</div></div>`;
  }
  const empty = (title, description, action = '', glyph = 'search') => `<div class="empty">${icon(glyph)}<h3>${esc(title)}</h3><p>${esc(description)}</p>${action}</div>`;
  function stat(label, value, foot, glyph, unit = '') {
    return `<div class="stat-card"><div class="stat-label">${esc(label)}${icon(glyph)}</div><div class="stat-number">${esc(value)}${unit ? `<span class="unit">${esc(unit)}</span>` : ''}</div><div class="stat-foot">${esc(foot)}</div></div>`;
  }
  function completion(rate) {
    return rate === null ? '<span class="muted small">No reports yet</span>' : `<span class="completion-cell"><svg viewBox="0 0 52 6" aria-hidden="true"><rect width="52" height="6" rx="3" fill="#eaf0f3"/><rect width="${52 * rate / 100}" height="6" rx="3" fill="${rate >= 75 ? '#78a88e' : '#78a6cb'}"/></svg>${rate}%</span>`;
  }
  function render() {
    const activeId = document.activeElement?.id;
    const selection = ['text', 'search'].includes(document.activeElement?.type) ? document.activeElement.selectionStart : null;
    const pageNames = { overview: 'Overview', patients: 'Patients', patient: 'Patient workspace', routines: 'Routines', builder: 'Routine builder', exercises: 'Exercise library', progress: 'Progress', clinic: 'Clinic settings' };
    const nav = [['overview', 'Overview', 'home'], ['patients', 'Patients', 'people'], ['routines', 'Routines', 'routine'], ['exercises', 'Exercise library', 'exercise'], ['progress', 'Progress', 'chart']];
    const navActive = ui.page === 'patient' ? 'patients' : ui.page === 'builder' ? 'routines' : ui.page;
    app.innerHTML = `<button class="scrim ${ui.menu ? 'shown' : ''}" data-act="menu" aria-label="Close navigation" ${ui.menu ? '' : 'tabindex="-1"'}></button>
      <aside class="sidebar ${ui.menu ? 'open' : ''}" aria-label="Main navigation">
        <a href="#overview" class="brand" data-act="nav" data-page="overview"><img src="assets/mark.svg" alt=""><div><div class="brand-name">PT<span>Helper</span></div><div class="brand-sub">For clinicians</div></div></a>
        <div class="clinic-switch"><div class="clinic-icon">${icon('clinic')}</div><div><label for="clinic-select">Your clinic</label><select id="clinic-select">${store.clinics().map(c => `<option value="${c.id}" ${c.id === ui.clinic ? 'selected' : ''}>${esc(c.short)}</option>`).join('')}</select></div></div>
        <p class="nav-caption">Workspace</p><nav class="nav-list">${nav.map(([page, label, glyph]) => `<button class="nav-item ${navActive === page ? 'active' : ''}" data-act="nav" data-page="${page}" ${navActive === page ? 'aria-current="page"' : ''}>${icon(glyph)}<span>${label}</span>${page === 'patients' ? `<span class="count">${patients().length}</span>` : page === 'progress' && concerns().length ? `<span class="count">${concerns().length}</span>` : ''}</button>`).join('')}</nav>
        <div class="nav-separator"></div><p class="nav-caption">Administration</p><button class="nav-item ${ui.page === 'clinic' ? 'active' : ''}" data-act="nav" data-page="clinic" ${ui.page === 'clinic' ? 'aria-current="page"' : ''}>${icon('settings')}Clinic settings</button>
        <div class="sidebar-bottom"><div class="demo-note">${icon('leaf')}<strong>A space to explore.</strong><p>Interactive prototype.<br>Fictional patient data only.</p><button data-act="guide">Explore the demo ${icon('arrow')}</button></div><div class="user">${avatar({ name: 'Alex Morgan' })}<div><strong>Alex Morgan, PT</strong><span>Demo clinician & administrator</span></div></div></div>
      </aside>
      <div class="workspace"><header class="topbar"><button type="button" class="icon-btn mobile-menu" data-act="menu" aria-label="Open navigation" aria-expanded="${ui.menu}">${icon('menu')}</button><div class="breadcrumb"><span>Workspace</span>${icon('chevron')}<strong>${pageNames[ui.page]}</strong></div><div class="top-actions"><button class="search-trigger" data-act="search">${icon('search')}<span>Find a patient or routine</span><kbd>⌘ K</kbd></button><span class="demo-badge">DEMO WORKSPACE</span>${iconBtn('Reports needing review', 'review-queue', {}, 'bell')}</div></header>
        <main class="main" id="main">${({ overview: overviewPage, patients: patientsPage, patient: patientPage, routines: routinesPage, builder: builderPage, exercises: exercisesPage, progress: progressPage, clinic: clinicPage }[ui.page])()}<footer class="page-footer"><span>${icon('clinic')}${esc(store.clinic(ui.clinic).name)} · Fictional data</span><span>Changes reset when this page is reloaded. ${textBtn('About this prototype', 'guide', {}, '')}</span></footer></main>
      </div>`;
    syncNavigationAccessibility();
    if (activeId) {
      const next = document.getElementById(activeId);
      if (next) { next.focus({ preventScroll: true }); if (selection !== null && next.setSelectionRange) next.setSelectionRange(selection, selection); }
    }
  }
  function chart(patientId = null) {
    const data = store.stats(ui.clinic, patientId, ui.period);
    const buckets = ui.period === 7 ? [datePlus(TODAY, -6), datePlus(TODAY, -4), datePlus(TODAY, -2), TODAY] : ['2026-09-11', '2026-09-18', '2026-09-25', '2026-10-02'];
    const labels = buckets.map((start, index) => {
      const end = index + 1 < buckets.length ? datePlus(buckets[index + 1], -1) : TODAY;
      const rows = data.rows.filter(s => s.date >= start && s.date <= end && s.source === 'Scheduled');
      return { date: start, end, completed: rows.filter(s => s.outcome === 'Completed').length, partial: rows.filter(s => s.outcome === 'Partial').length, other: rows.filter(s => ['Skipped', 'No report'].includes(s.outcome)).length };
    });
    const ceiling = Math.max(4, ...labels.map(b => b.completed + b.partial + b.other));
    const chartId = `chart-table-${patientId || 'clinic'}`;
    const bars = labels.map((b, i) => {
      let y = 152;
      const parts = [[b.completed, '#6c9fc7'], [b.partial, '#dfb583'], [b.other, '#e3eaef']].map(([count, color]) => { const height = count / ceiling * 119; y -= height; return `<rect x="${75 + i * 113}" y="${y}" width="35" height="${height}" rx="3" fill="${color}"/>`; }).join('');
      return `${parts}<text x="${92.5 + i * 113}" y="175" text-anchor="middle">${dateLabel(b.date)}</text>`;
    }).join('');
    return `<svg class="chart" viewBox="0 0 505 190" role="img" aria-label="Scheduled session outcomes from ${dateLabel(labels[0].date)} to ${dateLabel(TODAY)}. ${data.completed} completed, ${data.partial} partial, ${data.skipped} skipped and ${data.unreported} with no report.">${[0, 1, 2, 3].map(i => `<line class="gridline" x1="40" x2="490" y1="${33 + i * 39.67}" y2="${33 + i * 39.67}"/><text x="27" y="${37 + i * 39.67}" text-anchor="end">${Math.round(ceiling * (1 - i / 3))}</text>`).join('')}${bars}</svg>
      <div class="chart-caption"><span>Scheduled sessions · extra manual sessions excluded</span><button type="button" class="text-btn" data-act="chart-table" data-id="${chartId}" aria-expanded="false">View data table</button></div><div id="${chartId}" class="table-wrap chart-table" hidden><table><caption class="sr-only">Session outcomes by reporting period</caption><thead><tr><th>Period</th><th>Completed</th><th>Partial</th><th>Skipped / no report</th></tr></thead><tbody>${labels.map(b => `<tr><td>${dateLabel(b.date)}–${dateLabel(b.end)}</td><td>${b.completed}</td><td>${b.partial}</td><td>${b.other}</td></tr>`).join('')}</tbody></table></div>`;
  }
  function chartPanel(patientId = null) {
    return `<section class="panel"><div class="panel-head"><div><h2>Consistency over time</h2><p>Every completed session is a step forward.</p></div><div class="legend"><span>Completed</span><span class="partial">Partial</span><span class="unreported">Other due</span></div></div><div class="panel-body">${chart(patientId)}</div></section>`;
  }
  function calendarDaySummary(day) {
    const counts = [];
    if (day.completed) counts.push(`${day.completed} routine${day.completed === 1 ? '' : 's'} completed`);
    if (day.partial) counts.push(`${day.partial} routine${day.partial === 1 ? '' : 's'} with partial work`);
    if (!counts.length) counts.push('No recorded work');
    if (day.manual) counts.push(`${day.manual} manually started`);
    const missing = day.sessions.filter(s => s.outcome === 'No report').length;
    const skipped = day.sessions.filter(s => s.outcome === 'Skipped' && !s.completed && !s.minutes).length;
    const upcoming = day.sessions.filter(s => s.outcome === 'Upcoming').length;
    if (missing) counts.push(`${missing} with no report`);
    if (skipped) counts.push(`${skipped} skipped`);
    if (upcoming) counts.push(`${upcoming} scheduled`);
    return counts.join('; ');
  }
  function activityCalendarPanel(patientId = null) {
    const calendar = store.calendar(ui.clinic, patientId, ui.calendarMonth);
    const monthLabel = dateLabel(`${calendar.month}-01`, { month: 'long', year: 'numeric' });
    const scope = patientId ? person(patientId).name : 'All patients in this clinic';
    const cells = Array(calendar.offset).fill(null).concat(calendar.days);
    while (cells.length % 7) cells.push(null);
    const weeks = [];
    for (let index = 0; index < cells.length; index += 7) {
      weeks.push(`<tr>${cells.slice(index, index + 7).map(day => {
        if (!day) return '<td class="calendar-padding"></td>';
        const summary = calendarDaySummary(day), number = Number(day.date.slice(-2));
        const label = `${dateLabel(day.date, { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric' })}. ${summary}.`;
        const onlyUpcoming = day.sessions.length && day.sessions.every(s => s.outcome === 'Upcoming');
        const other = day.sessions.length - day.completed - day.partial;
        return `<td><button type="button" id="calendar-day-${day.date}" class="calendar-day ${day.status} ${day.date === TODAY ? 'calendar-today' : ''}" data-act="calendar-day" data-date="${day.date}" data-patient="${patientId || ''}" aria-label="${esc(label)}" title="${esc(summary)}" ${day.date === TODAY ? 'aria-current="date"' : ''} ${day.sessions.length ? '' : 'disabled'}><span class="calendar-date">${number}${day.date === TODAY ? '<span class="calendar-today-label">Today</span>' : ''}</span><span class="calendar-markers">${day.completed ? `<span class="calendar-marker complete">${icon('check')}<span>${day.completed}<span class="calendar-word"> complete</span></span></span>` : ''}${day.partial ? `<span class="calendar-marker partial">${icon('exercise')}<span>${day.partial}<span class="calendar-word"> partial</span></span></span>` : ''}${other ? `<span class="calendar-other">${onlyUpcoming ? icon('calendar') : icon('info')}<span>${other}<span class="calendar-word"> ${onlyUpcoming ? 'scheduled' : 'other report' + (other === 1 ? '' : 's')}</span></span></span>` : ''}</span>${day.manual ? '<span class="calendar-manual" aria-hidden="true">M</span>' : ''}</button></td>`;
      }).join('')}</tr>`);
    }
    return `<section class="panel activity-calendar" aria-labelledby="activity-calendar-title"><div class="panel-head"><div><h2 id="activity-calendar-title">Routine activity calendar</h2><p>${esc(scope)} · scheduled and manual workouts</p></div><div class="calendar-navigation">${iconBtn('Previous month', 'calendar-month', { direction: -1 }, 'back')}<h3 id="calendar-month-label" aria-live="polite">${esc(monthLabel)}</h3>${iconBtn('Next month', 'calendar-month', { direction: 1 }, 'arrow')}${btn('This month', 'calendar-current', {}, 'compact')}</div></div><div class="panel-body"><div class="calendar-summary"><span><strong>${calendar.activeDays}</strong> day${calendar.activeDays === 1 ? '' : 's'} with activity</span><span><strong>${calendar.completed}</strong> routine${calendar.completed === 1 ? '' : 's'} completed</span><span><strong>${calendar.partial}</strong> with partial work</span></div><table class="calendar-grid"><caption class="sr-only">${esc(monthLabel)} routine activity for ${esc(scope)}. Select a day with reports to view its sessions.</caption><thead><tr>${['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'].map(day => `<th scope="col"><abbr title="${day}">${day.slice(0, 3)}</abbr></th>`).join('')}</tr></thead><tbody>${weeks.join('')}</tbody></table><div class="calendar-legend"><span class="calendar-legend-complete">${icon('check')}Completed routine</span><span class="calendar-legend-partial">${icon('exercise')}Partial work</span><span><b class="calendar-manual-key">M</b>Includes manual activity</span></div><p class="calendar-footnote">Select a day to view its sessions. Both markers appear when a day includes completed and partial routines. The calendar shows the full month, independently of report filters; an unmarked day does not confirm a missed workout.</p></div></section>`;
  }
  function showCalendarDay(date, patientId) {
    if (patientId) person(patientId);
    const day = store.calendar(ui.clinic, patientId || null, ui.calendarMonth).days.find(day => day.date === date);
    if (!day?.sessions.length) return;
    showDialog(dateLabel(date, { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric' }), patientId ? `${person(patientId).name} · routine activity` : 'All patients in this clinic', `<p class="calendar-day-summary">${esc(calendarDaySummary(day))}.</p><div class="calendar-session-list">${day.sessions.map(session => `<article class="calendar-session"><div class="calendar-session-heading"><div><h3>${esc(session.routineName)}</h3><p>${patientId ? '' : `${esc(person(session.patientId).name)} · `}Version ${session.version} · ${session.source === 'Manual' ? 'Manually started' : 'Scheduled'}</p></div>${stateTag(session.outcome)}</div><p>${['No report', 'Upcoming'].includes(session.outcome) ? session.outcome === 'Upcoming' ? 'Scheduled session; no work has been reported.' : 'No report received. Activity may not have synced yet.' : `${session.completed} of ${session.total} exercises completed · ${session.minutes} active minutes`}</p>${textBtn(session.outcome === 'Upcoming' ? 'View prescription' : 'View session report', session.outcome === 'Upcoming' ? 'assignment-preview' : 'report', { id: session.outcome === 'Upcoming' ? session.assignmentId : session.id })}</article>`).join('')}</div>`, btn('Back to calendar', 'close'));
  }
  function overviewPage() {
    const data = store.stats(ui.clinic), all = patients(), queue = concerns();
    return `${titleBlock('Good morning, Alex.', "Here's how your patients are moving forward.", btn('Add patient', 'add-patient', {}, 'primary', 'plus'))}
      <section class="hero"><div class="hero-copy"><span class="eyebrow">Care that carries beyond the clinic</span><h2>Small steps.<br>Meaningful progress.</h2><p>A clearer picture of your patients' progress, so you can focus on what comes next.</p><div class="intro-caption">${icon('calendar')}Thursday, October 8, 2026 · Demo date</div></div><div class="hero-right"><span class="eyebrow">Today's focus</span><h3>${queue.length ? `${queue.length} patient reports to review` : 'Your review queue is clear'}</h3><p>${queue.length ? 'A little guidance can make a difference.' : 'Take a look at your patients’ recent activity.'}</p>${textBtn(queue.length ? 'Review patient reports' : 'See patient progress', 'review-queue')}<div class="week-dots">${['M', 'T', 'W', 'T', 'F', 'S', 'S'].map((d, i) => `<div class="day-dot ${i === 3 ? 'current' : i > 3 ? 'future' : ''}"><span>${d}</span><b>${i < 3 ? icon('check') : i + 5}</b></div>`).join('')}</div></div></section>
      <div class="stats-grid">${stat('Active patients', all.filter(p => p.status === 'Active').length, `${all.filter(p => p.status === 'Invited').length} invitation${all.filter(p => p.status === 'Invited').length === 1 ? '' : 's'} pending`, 'people')}${stat('Prescribed completion', data.rate ?? '—', `${data.completed} of ${data.due} due sessions · last 30 days`, 'chart', data.rate === null ? '' : '%')}${stat('Reported activity', data.rows.filter(s => ['Completed', 'Partial'].includes(s.outcome)).length, `${data.manual} additional manual sessions`, 'checkCircle')}${stat('Needs your review', queue.length, 'Patient-reported discomfort', 'heart')}</div>
      <div class="two-col">${chartPanel()}<section class="panel"><div class="panel-head"><div><h2>A moment of attention</h2><p>Patient reports awaiting your review</p></div><span class="count-badge">${queue.length}</span></div><div class="review-list">${queue.length ? queue.slice(0, 3).map(s => { const p = person(s.patientId); return `<div class="review-row">${avatar(p)}<div class="review-content"><strong>${esc(p.name)}</strong><p>${esc(p.focus)} · Pain ${s.pain}/10</p>${textBtn('Review report', 'report', { id: s.id })}</div>${tag('Partial', 'amber')}</div>`; }).join('') : '<div class="reviewed-message">' + icon('checkCircle') + 'All reports have been reviewed.</div>'}</div><div class="review-footer">Reported by patients · not monitored for emergencies</div></section></div>
      <section class="panel"><div class="panel-head"><div><h2>Your patients</h2><p>A quick look at the people in your care</p></div>${textBtn('View all patients', 'nav', { page: 'patients' })}</div>${patientTable(all.slice(0, 4))}<div class="table-footer"><span>Showing ${Math.min(all.length, 4)} of ${all.length} patients</span><span>Last 30 days · fictional records</span></div></section>`;
  }
  function patientTable(list) {
    if (!list.length) return empty('No patients found', 'Try a different name or filter, or add a fictional patient.', btn('Add patient', 'add-patient', {}, 'soft', 'plus'), 'people');
    return `<div class="table-wrap"><table><caption class="sr-only">Patients in ${esc(store.clinic(ui.clinic).name)}</caption><thead><tr><th>Patient</th><th>Care focus</th><th>Completion</th><th>Last reported activity</th><th>Status</th><th><span class="sr-only">Open patient</span></th></tr></thead><tbody>${list.map(p => {
      const stats = store.stats(ui.clinic, p.id), reports = stats.rows.filter(s => !['No report', 'Upcoming'].includes(s.outcome)).sort((a, b) => b.date.localeCompare(a.date));
      return `<tr><td><div class="patient-cell">${avatar(p)}<button class="patient-name" data-act="patient" data-id="${esc(p.id)}"><strong>${esc(p.name)}</strong><small>${esc(p.email)}</small></button></div></td><td>${esc(p.focus)}</td><td>${completion(stats.rate)}</td><td class="muted">${reports[0] ? dateLabel(reports[0].date) : 'No reports yet'}</td><td>${stateTag(p.status)}</td><td>${iconBtn(`Open ${p.name}`, 'patient', { id: p.id }, 'chevron')}</td></tr>`;
    }).join('')}</tbody></table></div>`;
  }
  function patientsPage() {
    const list = patients(), reviewIds = new Set(concerns().map(s => s.patientId));
    const filtered = list.filter(p => (ui.filter === 'All patients' || ui.filter === p.status || ui.filter === 'Needs review' && reviewIds.has(p.id)) && `${p.name} ${p.email} ${p.focus}`.toLowerCase().includes(ui.search.toLowerCase()));
    return `${titleBlock('Patients', 'Good care begins with knowing the person.', btn('Add patient', 'add-patient', {}, 'primary', 'plus'))}<div class="toolbar"><div class="chips">${['All patients', 'Active', 'Invited', 'Needs review'].map(filter => `<button class="chip ${ui.filter === filter ? 'active' : ''}" data-act="patient-filter" data-value="${filter}" aria-pressed="${ui.filter === filter}">${filter}<span>${filter === 'All patients' ? list.length : filter === 'Needs review' ? reviewIds.size : list.filter(p => p.status === filter).length}</span></button>`).join('')}</div><label class="search-field">${icon('search')}<input id="patient-search" type="search" placeholder="Search patients" aria-label="Search patients" value="${esc(ui.search)}"></label></div><section class="panel">${patientTable(filtered)}<div class="table-footer"><span>${filtered.length} patient${filtered.length === 1 ? '' : 's'}</span><span>Only this clinic's demo records</span></div></section>`;
  }
  function patientPage() {
    const p = person(ui.patient), data = store.stats(ui.clinic, p.id), plans = assignments().filter(a => a.patientId === p.id);
    return `<button class="text-btn back" data-act="nav" data-page="patients">${icon('back')}All patients</button><div class="page-heading"><div class="patient-heading">${avatar(p, 'large')}<div><h1 tabindex="-1">${esc(p.name)}</h1><p>${esc(p.focus)} · Patient since ${dateLabel(p.joined)}</p>${stateTag(p.status)}</div></div><div class="heading-actions">${p.status === 'Invited' ? btn('View invitation', 'invitation', { id: p.id }, '', 'mail') : ''}${btn('Assign routine', 'assign', { patient: p.id }, 'primary', 'plus')}</div></div>
      ${p.status === 'Invited' ? `<div class="notice">${icon('mail')}<div class="notice-copy"><strong>${p.invitation === 'Revoked' ? 'Invitation revoked' : 'Waiting for account activation'}</strong><p>This is a simulated invitation. No email was sent and no account was created.</p></div>${textBtn('Preview invitation', 'invitation', { id: p.id })}</div>` : ''}
      <nav class="tabs" aria-label="Patient sections">${['Overview', 'Session history', 'Assigned routines'].map(tab => `<button class="tab ${ui.patientTab === tab ? 'active' : ''}" data-act="patient-tab" data-value="${tab}" aria-pressed="${ui.patientTab === tab}">${tab}${tab === 'Assigned routines' ? ` (${plans.length})` : ''}</button>`).join('')}</nav>
      ${ui.patientTab === 'Assigned routines' ? assignmentList(plans) : ui.patientTab === 'Session history' ? `${activityCalendarPanel(p.id)}<section class="panel"><div class="panel-head"><div><h2>Session history</h2><p>Scheduled and manually started workouts · last 30 days</p></div></div>${sessionTable(data.rows, false)}</section>` : `<div class="stats-grid">${stat('Prescribed completion', data.rate ?? '—', `${data.completed} of ${data.due} due sessions`, 'chart', data.rate === null ? '' : '%')}${stat('Active routines', plans.filter(a => a.status === 'Active').length, 'Published prescriptions', 'routine')}${stat('Reported pain', data.pain === null ? '—' : data.pain.toFixed(1), `${data.painCount} reports · last 30 days`, 'heart', data.pain === null ? '' : '/10')}${stat('Extra manual sessions', data.manual, 'Counted separately from the schedule', 'checkCircle')}</div>${activityCalendarPanel(p.id)}<div class="two-col">${chartPanel(p.id)}<section class="panel"><div class="panel-head"><h2>In your care</h2></div><div class="panel-body"><dl class="details-list"><div><dt>Therapist</dt><dd>Alex Morgan, PT</dd></div><div><dt>Clinic</dt><dd>${esc(store.clinic(ui.clinic).short)}</dd></div><div><dt>Email</dt><dd>${esc(p.email)}</dd></div><div><dt>Time zone</dt><dd>Pacific time</dd></div><div><dt>Enrollment</dt><dd>${esc(p.invitation)}</dd></div></dl><p class="small muted section-space">Activity is patient-reported. A missing report does not confirm a missed workout.</p></div></section></div><section class="panel"><div class="panel-head"><div><h2>Recent sessions</h2><p>Reported work, with the details that matter</p></div>${textBtn('View all sessions', 'patient-tab', { value: 'Session history' })}</div>${sessionTable(data.rows.slice().sort((a, b) => b.date.localeCompare(a.date)).slice(0, 5), false)}</section>`}`;
  }
  function assignmentList(plans) {
    return `<section class="panel">${plans.length ? plans.map(a => `<div class="assignment-row"><div>${stateTag(a.status)}<h3>${esc(a.snapshot.name)}</h3><p>Version ${a.snapshot.version} · ${a.days.map(d => ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d]).join(', ')} · ${esc(a.time)} Pacific</p><p>${dateLabel(a.start)} – ${dateLabel(a.end)} · ${a.snapshot.items.length} exercises</p>${a.notes ? `<p>${esc(a.notes)}</p>` : ''}</div><div class="actions">${btn('View prescription', 'assignment-preview', { id: a.id }, 'compact')}${btn(a.status === 'Active' ? 'Pause' : 'Resume', 'assignment-toggle', { id: a.id }, 'compact soft', a.status === 'Active' ? 'stop' : 'play')}</div></div>`).join('') : empty('A plan starts here', 'Assign a published routine to give this patient a clear next step.', btn('Assign routine', 'assign', { patient: ui.patient }, 'primary', 'plus'), 'routine')}</section>`;
  }
  function routineCard(r) {
    const active = assignments().filter(a => a.routineId === r.id && a.status === 'Active');
    const people = [...new Set(active.map(a => a.patientId))].map(person);
    return `<article class="routine-card"><div class="routine-cover ${esc(r.focus.toLowerCase())}">${r.items.slice(0, 2).map(item => exerciseImage(store.exercise(ui.clinic, item.exerciseId), '', true)).join('')}${stateTag(r.status)}</div><div class="routine-content"><span class="eyebrow">${esc(r.focus)} · Version ${r.version}</span><h2>${esc(r.name)}</h2><p>${esc(r.description)}</p><div class="routine-meta"><span>${icon('exercise')}${r.items.length} exercises</span><span>${icon('calendar')}Updated ${dateLabel(r.updated)}</span></div><div class="routine-patients"><div class="avatar-stack">${people.slice(0, 3).map(p => avatar(p, 'small-avatar')).join('')}</div>${people.length ? `Assigned to ${people.length} patient${people.length === 1 ? '' : 's'}` : 'Ready for your next care plan'}</div><div class="routine-buttons">${btn('Edit routine', 'edit-routine', { id: r.id }, 'compact', 'edit')}${r.status === 'Published' ? btn('Assign', 'assign', { routine: r.id }, 'compact soft', 'plus') : btn('Preview', 'routine-preview', { id: r.id }, 'compact soft', 'play')}</div></div></article>`;
  }
  function routinesPage() {
    const list = routines().filter(r => (ui.routineFilter === 'All routines' || r.status === ui.routineFilter) && `${r.name} ${r.focus}`.toLowerCase().includes(ui.search.toLowerCase()));
    return `${titleBlock('Routines', 'Thoughtful plans for movement that lasts.', btn('Create routine', 'new-routine', {}, 'primary', 'plus'))}<div class="toolbar"><div class="chips">${['All routines', 'Published', 'Draft'].map(f => `<button class="chip ${ui.routineFilter === f ? 'active' : ''}" data-act="routine-filter" data-value="${f}" aria-pressed="${ui.routineFilter === f}">${f === 'Draft' ? 'Drafts' : f}</button>`).join('')}</div><label class="search-field">${icon('search')}<input type="search" id="routine-search" value="${esc(ui.search)}" aria-label="Search routines" placeholder="Search routines"></label></div><div class="routine-grid">${list.map(routineCard).join('')}<button class="new-routine-card" data-act="new-routine">${icon('plus')}<strong>A new path forward</strong><p>Build a routine around your patient's needs.</p></button></div>${!list.length && ui.search ? '<p class="filter-note section-space">No routines match your search.</p>' : ''}`;
  }
  function builderPage() {
    const d = ui.draft;
    return `${titleBlock(d.id ? 'Refine your routine' : 'Create a routine', 'A clear plan, one movement at a time.', btn('Back to routines', 'nav', { page: 'routines' }, '', 'back'))}<div id="builder-error" class="form-error" role="alert"></div><div class="builder-layout"><div><form id="routine-form" class="panel builder-info"><div class="form-grid"><div class="field full"><label for="routine-name">Routine name</label><input id="routine-name" name="name" maxlength="100" placeholder="e.g. Knee mobility & strength" value="${esc(d.name)}" required></div><div class="field"><label for="routine-focus">Care focus</label><select id="routine-focus" name="focus">${['General', 'Knee', 'Hip', 'Shoulder', 'Core', 'Ankle'].map(f => `<option ${f === d.focus ? 'selected' : ''}>${f}</option>`).join('')}</select></div><div class="field"><label>Publication</label><span class="tag blue">${d.id ? 'Changes create a new version' : 'Start with a draft'}</span></div><div class="field full"><label for="routine-description">Description</label><textarea id="routine-description" name="description" maxlength="500" placeholder="What will this routine help your patient work toward?">${esc(d.description)}</textarea></div></div></form><div class="builder-section-title"><h2>Exercise sequence <span class="muted small">(${d.items.length})</span></h2><span class="small muted">Use arrows to change the order</span></div>${d.items.map((item, index) => {
      const ex = store.exercise(ui.clinic, item.exerciseId), timed = item.reps === 0;
      return `<section class="builder-card"><div class="builder-card-head"><span class="order">${String(index + 1).padStart(2, '0')}</span>${exerciseImage(ex, '', true)}<div class="name">${esc(ex.name)}</div><div class="actions">${iconBtn('Move up', 'move-item', { index, direction: -1 }, 'up', index === 0)}${iconBtn('Move down', 'move-item', { index, direction: 1 }, 'down', index === d.items.length - 1)}${iconBtn(`Remove ${ex.name}`, 'remove-item', { index }, 'trash')}</div></div><div class="prescription-fields"><div class="field"><label for="sets-${index}">Sets</label><input id="sets-${index}" data-item="${index}" data-field="sets" type="number" min="1" max="20" value="${item.sets}"></div><div class="field"><label for="type-${index}">Target type</label><select id="type-${index}" data-item="${index}" data-field="type"><option value="reps" ${!timed ? 'selected' : ''}>Repetitions</option><option value="seconds" ${timed ? 'selected' : ''}>Timed hold</option></select></div><div class="field"><label for="target-${index}">${timed ? 'Seconds' : 'Repetitions'}</label><input id="target-${index}" data-item="${index}" data-field="${timed ? 'seconds' : 'reps'}" type="number" min="1" max="${timed ? 600 : 100}" value="${timed ? item.seconds : item.reps}"></div><div class="field"><label for="rest-${index}">Rest (seconds)</label><input id="rest-${index}" data-item="${index}" data-field="rest" type="number" min="0" max="300" value="${item.rest}"></div></div><label class="check-label"><input type="checkbox" data-item="${index}" data-field="perSide" ${item.perSide ? 'checked' : ''}>Perform on each side</label></section>`;
    }).join('')}${!d.items.length ? empty('Start with one movement', 'Choose an exercise, then tailor the targets to your patient.', '', 'exercise') : ''}<button class="add-exercise-btn" data-act="exercise-picker">${icon('plus')}Add exercise</button></div><aside class="builder-sidebar"><div class="panel builder-summary"><h2>Your routine at a glance</h2><div><div class="summary-number">${d.items.length}</div><p>exercises in sequence</p><dl class="details-list"><div><dt>Total sets</dt><dd id="builder-total-sets">${d.items.reduce((sum, i) => sum + (Number(i.sets) || 0) * (i.perSide ? 2 : 1), 0)}</dd></div><div><dt>Care focus</dt><dd>${esc(d.focus)}</dd></div></dl></div><div><p class="section-space">Published prescriptions keep their own version. Existing patient assignments stay as prescribed.</p>${btn('Preview patient plan', 'draft-preview', {}, '', 'play')}${btn('Save draft', 'save-routine', { publish: 'false' })}${btn('Publish routine', 'save-routine', { publish: 'true' }, 'primary', 'check')}</div></div><p class="draft-note">Demo changes stay in this tab.</p></aside></div>`;
  }
  function exercisesPage() {
    const areas = store.taxonomy(ui.clinic, 'area'), categories = store.taxonomy(ui.clinic, 'category');
    if (!areas.some(t => t.id === ui.area)) ui.area = '';
    if (!categories.some(t => t.id === ui.category)) ui.category = '';
    const list = store.exercises(ui.clinic).filter(ex => (!ui.area || ex.areaId === ui.area) && (!ui.category || ex.categoryId === ui.category) && `${ex.name} ${ex.area} ${ex.category}`.toLowerCase().includes(ui.search.toLowerCase()));
    return `${titleBlock('Exercise library', 'The building blocks of better movement.', `${btn('Body areas & categories', 'manage-taxonomy', {}, '', 'settings')}${btn('Create exercise', 'add-exercise', {}, 'primary', 'plus')}`)}<div class="toolbar exercise-toolbar"><div class="chips" aria-label="Filter by body area">${[{ id: '', name: 'All exercises' }, ...areas].map(a => `<button class="chip ${ui.area === a.id ? 'active' : ''}" data-act="exercise-filter" data-value="${esc(a.id)}" aria-pressed="${ui.area === a.id}" aria-label="${esc(a.name + (a.visibility === 'private' ? ' (private)' : ''))}">${esc(a.name)}${a.visibility === 'private' ? icon('lock') : ''}</button>`).join('')}</div><div class="exercise-search-tools"><label class="category-filter" for="exercise-category-filter">Category<select id="exercise-category-filter" class="select-small"><option value="">All categories</option>${taxonomyOptions('category', ui.category)}</select></label><label class="search-field">${icon('search')}<input id="exercise-search" type="search" aria-label="Search exercises" placeholder="Search exercises" value="${esc(ui.search)}"></label></div></div><div class="exercise-grid">${list.map(ex => `<article class="exercise-card"><div class="exercise-image">${exerciseImage(ex)}${tag(ex.builtIn ? 'PTHelper library' : 'This clinic', ex.builtIn ? '' : 'green')}</div><div class="exercise-info"><span class="eyebrow">${esc(ex.area)} · ${esc(ex.category)}</span><h3>${esc(ex.name)}</h3><p>${ex.sets} sets × ${ex.reps || ex.seconds} ${ex.reps ? 'reps' : 'seconds'}</p><div class="actions">${textBtn('View exercise', 'exercise', { id: ex.id })}${tag(ex.media ? ex.media.kind === 'image' ? 'Photo' : 'Video' : ex.builtIn ? 'Animation' : 'Instructions')}</div></div></article>`).join('')}</div>${!list.length ? empty('No exercises found', 'Try another body area, category, or search term.', '', 'exercise') : ''}`;
  }
  function sessionTable(rows, showPatient = true) {
    if (!rows.length) return empty('No reports in this view', 'Reports will appear here when a patient records a session. Try another filter.', '', 'chart');
    return `<div class="table-wrap"><table><caption class="sr-only">Patient-reported workout sessions</caption><thead><tr>${showPatient ? '<th>Patient</th>' : ''}<th>Session</th><th>Date</th><th>Outcome</th><th>Pain</th><th>Source</th><th><span class="sr-only">View report</span></th></tr></thead><tbody>${rows.slice().sort((a, b) => b.date.localeCompare(a.date)).map(s => { const p = person(s.patientId); return `<tr>${showPatient ? `<td><div class="patient-cell">${avatar(p)}<button class="patient-name" data-act="patient" data-id="${p.id}"><strong>${esc(p.name)}</strong><small>${esc(p.focus)}</small></button></div></td>` : ''}<td><strong class="small">${esc(s.routineName)}</strong><div class="small muted">${s.outcome === 'No report' ? 'Awaiting a report' : `${s.completed} of ${s.total} exercises`} · v${s.version}</div></td><td class="muted">${dateLabel(s.date)}</td><td>${stateTag(s.outcome)}</td><td>${s.pain === null ? '<span class="muted small">Not reported</span>' : tag(`${s.pain}/10`, s.pain >= 5 ? 'amber' : 'green')}</td><td>${s.source === 'Manual' ? tag('Manual', 'blue') : '<span class="small muted">Scheduled</span>'}</td><td>${textBtn(s.concern && !s.reviewed ? 'Review' : 'Details', 'report', { id: s.id })}</td></tr>`; }).join('')}</tbody></table></div>`;
  }
  function progressPage() {
    const data = store.stats(ui.clinic, ui.progressPatient || null, ui.period);
    const rows = data.rows.filter(s => ui.progressFilter === 'all' || ui.progressFilter === 'review' && s.concern && !s.reviewed || ui.progressFilter === 'manual' && s.source === 'Manual' || ui.progressFilter === 'unreported' && s.outcome === 'No report');
    return `${titleBlock('Patient progress', 'Look beyond the numbers. See the next step.', `<label class="sr-only" for="period">Reporting period</label><select id="period" class="select-small"><option value="30" ${ui.period === 30 ? 'selected' : ''}>Last 30 days</option><option value="7" ${ui.period === 7 ? 'selected' : ''}>Last 7 days</option></select>`)}<div class="stats-grid">${stat('Prescribed completion', data.rate ?? '—', `${data.completed} of ${data.due} due sessions`, 'chart', data.rate === null ? '' : '%')}${stat('Partially completed', data.partial, 'Some prescribed work was reported', 'routine')}${stat('No report received', data.unreported, 'May include unsynced activity', 'clock')}${stat('Average reported pain', data.pain === null ? '—' : data.pain.toFixed(1), `From ${data.painCount} explicit pain reports`, 'heart', data.pain === null ? '' : '/10')}</div><div class="toolbar"><div class="chips">${[['all', 'All reports'], ['review', 'Needs review'], ['manual', 'Manual sessions'], ['unreported', 'No report']].map(([id, title]) => `<button class="chip ${ui.progressFilter === id ? 'active' : ''}" data-act="progress-filter" data-value="${id}" aria-pressed="${ui.progressFilter === id}">${title}</button>`).join('')}</div><label class="sr-only" for="progress-patient">Filter by patient</label><select class="select-small" id="progress-patient"><option value="">All patients</option>${patients().map(p => `<option value="${p.id}" ${ui.progressPatient === p.id ? 'selected' : ''}>${esc(p.name)}</option>`).join('')}</select></div>${activityCalendarPanel(ui.progressPatient || null)}<section class="panel">${sessionTable(rows)}<div class="table-footer"><span>${rows.length} session${rows.length === 1 ? '' : 's'} · ${dateLabel(datePlus(TODAY, 1 - ui.period))}–${dateLabel(TODAY)}</span><span>Patient-reported activity</span></div></section><div class="notice section-space">${icon('info')}<div class="notice-copy"><strong>A complete picture takes context.</strong><p>Extra manual sessions are tracked separately from prescribed adherence. “No report” does not confirm a missed workout. Blank pain responses are not treated as zero.</p></div></div>`;
  }
  function clinicPage() {
    const clinic = store.clinic(ui.clinic), audit = store.list('audit', ui.clinic);
    return `${titleBlock('Clinic settings', 'Your team, your workspace, your responsibilities.', btn('Reset demo', 'reset-confirm', {}, '', 'reset'))}<div class="settings-grid"><section class="panel settings-panel"><span class="eyebrow">Clinic workspace</span><h2 class="section-space">${esc(clinic.name)}</h2><p>${esc(clinic.location)}</p><dl class="details-list"><div><dt>Default time zone</dt><dd>${esc(clinic.zone)}</dd></div><div><dt>Patient access</dt><dd>iOS app · planned</dd></div><div><dt>Workspace mode</dt><dd>${tag('Interactive prototype', 'blue')}</dd></div></dl></section><section class="panel settings-panel"><h2>Demo care team</h2><p>Role examples for the planned clinical service</p><div class="staff-row">${avatar({ name: 'Alex Morgan' })}<div><strong>Alex Morgan, PT</strong><p>Demo clinician · your workspace</p></div>${tag('Therapist', 'blue')}</div><div class="staff-row">${avatar({ name: 'Dana Kim' })}<div><strong>Dana Kim</strong><p>Clinic administration</p></div>${tag('Administrator')}</div></section><section class="panel settings-panel full-width"><h2>Before this becomes a clinical workspace</h2><p>This prototype has no real authentication, clinical data storage, or HIPAA compliance controls. The production plan includes:</p><div class="settings-grid"><div><div class="settings-check">${icon('lock')}<div><strong>Verified access</strong>Staff MFA, care-team permissions, server-enforced clinic boundaries, and session controls.</div></div><div class="settings-check">${icon('shield')}<div><strong>Approved infrastructure</strong>Executed BAAs, eligible services, encryption, protected media, and reviewed data flows.</div></div></div><div><div class="settings-check">${icon('routine')}<div><strong>Accountable operations</strong>Protected audit trails, patient-rights procedures, workforce training, and retention policies.</div></div><div class="settings-check">${icon('reset')}<div><strong>Tested recovery</strong>Independent security review, backup restoration, incident response, and a controlled pilot.</div></div></div></div></section></div><section class="panel section-space"><div class="panel-head"><div><h2>Demo activity log</h2><p>Actions in this clinic during this browser session · not a production audit trail</p></div></div>${audit.length ? `<div class="table-wrap"><table><thead><tr><th>Action</th><th>Details</th><th>Performed by</th><th>Time</th></tr></thead><tbody>${audit.map(event => `<tr><td>${esc(event.action)}</td><td>${esc(event.detail)}</td><td>${esc(event.actor)}</td><td>${new Date(event.date).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}</td></tr>`).join('')}</tbody></table></div>` : empty('Your demo activity will appear here', 'Create an invitation, publish a routine, assign a plan, or review a report.', btn('Explore patients', 'nav', { page: 'patients' }, 'soft'), 'routine')}</section>`;
  }
  function showDialog(title, subtitle, body, footer = '') {
    if (!dialog.open) dialogFocus = document.activeElement;
    dialog.innerHTML = `<div class="dialog-head"><div><h2 id="dialog-title">${esc(title)}</h2>${subtitle ? `<p>${esc(subtitle)}</p>` : ''}</div>${iconBtn('Close dialog', 'close', {}, 'close')}</div><div class="dialog-body"><div id="dialog-error" class="form-error" role="alert"></div>${body}</div>${footer ? `<div class="dialog-footer">${footer}</div>` : ''}`;
    if (!dialog.open) dialog.showModal();
    const first = dialog.querySelector('input:not([type=checkbox]):not([type=radio]):not([type=hidden]), textarea, select') || dialog.querySelector('input[type=radio]:checked') || dialog.querySelector('.dialog-body [aria-pressed=true]') || dialog.querySelector('.dialog-footer button');
    if (first) first.focus();
  }
  function clearStagedMedia() {
    if (pendingMedia) { URL.revokeObjectURL(pendingMedia.url); mediaURLs.delete(pendingMedia.url); pendingMedia = null; }
  }
  function closeDialog() { if (dialog.open) { dialog.querySelectorAll('video').forEach(video => video.pause()); clearStagedMedia(); dialog.close(); } }
  dialog.addEventListener('close', () => {
    if (dialog.open) return;
    dialog.querySelectorAll('video').forEach(video => video.pause());
    clearStagedMedia(); dialog.innerHTML = '';
    if (dialogFocus?.isConnected) dialogFocus.focus({ preventScroll: true });
  });
  function formSubmit(label, form, glyph = 'check') {
    return `<button type="submit" form="${form}" class="btn primary">${icon(glyph)}${esc(label)}</button>`;
  }
  const demoFormNote = message => `<div class="demo-form-note">${icon('info')}<span>${esc(message)}</span></div>`;
  function showAddPatient() {
    showDialog('Welcome someone new', 'Create a fictional patient and explore the invitation flow.', `${demoFormNote('Fictional details only. This prototype does not send email or create real patient accounts.')}<form id="patient-form"><div class="form-grid"><div class="field full"><label for="patient-name">Full name</label><input id="patient-name" name="name" placeholder="e.g. Cameron Davis" maxlength="100" required autocomplete="off"></div><div class="field full"><label for="patient-email">Email address</label><input id="patient-email" name="email" type="email" placeholder="cameron@example.com" maxlength="150" required autocomplete="off"><small>Use an example.com address for the demo.</small></div><div class="field"><label for="patient-focus">Care focus</label><select id="patient-focus" name="focus"><option>Knee rehabilitation</option><option>Hip stability</option><option>Shoulder mobility</option><option>Core stability</option><option>Ankle rehabilitation</option><option>General movement</option></select></div><div class="field"><label>Care team</label><span class="small">Alex Morgan, PT<br><span class="muted">${esc(store.clinic(ui.clinic).short)}</span></span></div></div></form>`, `${btn('Cancel', 'close')}${formSubmit('Create demo invitation', 'patient-form', 'mail')}`);
  }
  function showInvitation(patientId) {
    const p = person(patientId);
    showDialog('Patient invitation', `${p.name} · ${store.clinic(ui.clinic).short}`, `${demoFormNote('This invitation is simulated. No email is sent and no real account is created.')}<dl class="details-list"><div><dt>Recipient</dt><dd>${esc(p.email)}</dd></div><div><dt>Invitation status</dt><dd>${stateTag(p.invitation)}</dd></div><div><dt>Patient</dt><dd>${esc(p.name)}</dd></div></dl><div class="notice section-space"><div><strong>In the clinical website</strong><p>The patient receives an expiring invitation, verifies their identity, and creates their own credentials. Therapists never set or see the patient's password.</p></div></div>`, `${p.invitation === 'Pending' ? `${btn('Revoke', 'invite-action', { id: p.id, action: 'revoke' }, 'danger')}${btn('Simulate acceptance', 'invite-action', { id: p.id, action: 'accept' }, 'primary', 'check')}` : p.invitation === 'Revoked' ? btn('Create new demo invitation', 'invite-action', { id: p.id, action: 'resend' }, 'primary', 'mail') : btn('Done', 'close')}`);
  }
  function showAssign(data = {}) {
    const available = routines().filter(r => r.status === 'Published'), people = patients().filter(p => p.status !== 'Archived');
    if (!available.length || !people.length) {
      showDialog('Assign a routine', '', empty('A patient and a published plan come first', 'Create a fictional patient and publish a routine before assigning it.', '', 'routine'), btn('Got it', 'close'));
      return;
    }
    if (data.patient) person(data.patient);
    if (data.routine) store.get('routines', ui.clinic, data.routine);
    showDialog('A plan for what comes next', 'Assign a published routine and shape the weekly schedule.', `<form id="assignment-form"><div class="form-grid"><div class="field full"><label for="assignment-patient">Patient</label><select name="patientId" id="assignment-patient">${people.map(p => `<option value="${p.id}" ${p.id === data.patient ? 'selected' : ''}>${esc(p.name)}${p.status === 'Invited' ? ' · invitation pending' : ''}</option>`).join('')}</select></div><div class="field full"><label for="assignment-routine">Published routine</label><select name="routineId" id="assignment-routine">${available.map(r => `<option value="${r.id}" ${r.id === data.routine ? 'selected' : ''}>${esc(r.name)} · v${r.version}</option>`).join('')}</select></div><div class="field"><label for="assignment-start">Start date</label><input type="date" id="assignment-start" name="start" min="${TODAY}" value="${TODAY}" required></div><div class="field"><label for="assignment-end">End date</label><input type="date" id="assignment-end" name="end" min="${TODAY}" value="${datePlus(TODAY, 28)}" required></div><fieldset class="field full"><legend class="field-label">Days of the week</legend><div class="day-selector">${[[1, 'Mon'], [2, 'Tue'], [3, 'Wed'], [4, 'Thu'], [5, 'Fri'], [6, 'Sat'], [0, 'Sun']].map(([value, label]) => `<label><input type="checkbox" name="days" value="${value}" ${[1, 3, 5].includes(value) ? 'checked' : ''}><span>${label}</span></label>`).join('')}</div></fieldset><div class="field"><label for="assignment-time">Preferred time</label><input type="time" id="assignment-time" name="time" value="09:00" required></div><div class="field"><label>Time zone</label><span class="small">Pacific time<br><span class="muted">${esc(store.clinic(ui.clinic).zone)}</span></span></div><div class="field full"><label for="assignment-notes">Patient instructions <span class="muted">(optional)</span></label><textarea id="assignment-notes" name="notes" maxlength="500" placeholder="Add a personal note for this plan."></textarea></div></div><div id="schedule-preview" class="schedule-preview" aria-live="polite"></div></form>`, `${btn('Cancel', 'close')}${formSubmit('Assign routine', 'assignment-form', 'plus')}`);
    updateSchedulePreview();
  }
  function assignmentFormData() {
    const data = new FormData(document.getElementById('assignment-form'));
    return { ...Object.fromEntries(data), days: data.getAll('days').map(Number) };
  }
  function updateSchedulePreview() {
    const preview = document.getElementById('schedule-preview');
    if (!preview) return;
    try {
      const data = assignmentFormData(), dates = scheduleDates(data.start, data.end, data.days);
      preview.innerHTML = `<strong>${dates.length} scheduled sessions</strong>${dates.length ? `First session: ${dateLabel(dates[0], { weekday: 'long', month: 'short', day: 'numeric' })} at ${esc(data.time)} Pacific.<br>Each session keeps a copy of the published prescription.` : 'Choose dates and weekdays that include at least one session.'}`;
    } catch (error) { preview.textContent = error.message; }
  }
  function prescriptionPreview(routine, extra = '') {
    const items = routine.items || [];
    showDialog(routine.name || 'Untitled routine', `${items.length} exercises${routine.version ? ` · prescription version ${routine.version}` : ' · draft preview'}`, `${routine.description ? `<p class="instructions">${esc(routine.description)}</p>` : ''}${extra}${items.length ? items.map((item, index) => `<div class="preview-item"><span class="item-index">${String(index + 1).padStart(2, '0')}</span>${exerciseImage(store.exercise(ui.clinic, item.exerciseId), '', true)}<div><strong>${esc(item.name || store.exercise(ui.clinic, item.exerciseId).name)}</strong><p>${item.sets} sets × ${item.reps || item.seconds} ${item.reps ? 'reps' : 'seconds'}${item.perSide ? ' · each side' : ''} · ${item.rest}s rest</p>${item.notes ? `<p>${esc(item.notes)}</p>` : ''}</div></div>`).join('') : empty('Add your first exercise', 'The patient plan will show the exercises you choose.', '', 'exercise')}`, btn('Close preview', 'close'));
  }
  function showPicker() {
    showDialog('Choose your next movement', 'Add an exercise from the library to your routine.', `<label class="search-field">${icon('search')}<input type="search" id="picker-search" placeholder="Find an exercise" aria-label="Find an exercise"></label><div id="picker-list" class="picker-list"></div>`, btn('Done', 'close'));
    updatePicker('');
  }
  function updatePicker(query) {
    const list = store.exercises(ui.clinic).filter(ex => `${ex.name} ${ex.area}`.toLowerCase().includes(query.toLowerCase()));
    document.getElementById('picker-list').innerHTML = list.length ? list.map(ex => `<div class="picker-row">${exerciseImage(ex, '', true)}<div><h3>${esc(ex.name)}</h3><p>${esc(ex.area)} · ${esc(ex.category)}${ui.draft.items.some(i => i.exerciseId === ex.id) ? ' · already in this routine' : ''}</p></div>${btn('Add', 'pick-exercise', { id: ex.id }, 'compact soft', 'plus')}</div>`).join('') : empty('No matching exercises', 'Try another name or body area.');
  }
  function showExercise(id) {
    const ex = store.exercise(ui.clinic, id);
    const stage = ex.builtIn ? `<img id="demonstration-image" data-exercise="${esc(ex.id)}" src="${imagePath(ex.id)}" alt="${esc(ex.name)} demonstration">` : ex.media?.kind === 'video' ? `<video src="${esc(ex.media.url)}" controls playsinline preload="metadata" aria-label="${esc(ex.name)} demonstration"></video>` : exerciseImage(ex);
    showDialog(ex.name, `${ex.area} · ${ex.category} · ${ex.builtIn ? 'PTHelper library' : 'This clinic'}`, `<div class="preview-stage">${stage}</div>${ex.builtIn ? `<div class="preview-controls">${btn('Play demonstration', 'play-demo', { id: ex.id }, 'soft', 'play')}</div>` : ''}<div class="actions">${tag(`${ex.sets} sets × ${ex.reps || ex.seconds} ${ex.reps ? 'reps' : 'seconds'}`, 'blue')}${tag(ex.builtIn ? 'Original app demonstration' : 'Clinic exercise', 'green')}</div><p class="instructions">${esc(ex.instructions)}</p>`, btn('Done', 'close'));
  }
  const taxonomyLabel = kind => kind === 'area' ? 'body area' : 'category';
  function taxonomyOptions(kind, selected = '') {
    return store.taxonomy(ui.clinic, kind).map(t => `<option value="${esc(t.id)}" ${selected === t.id ? 'selected' : ''}>${esc(t.name)}${t.builtIn ? '' : t.visibility === 'private' ? ' · Private' : ' · Public'}</option>`).join('');
  }
  function showTaxonomyManager(kind = 'area') {
    const terms = store.taxonomy(ui.clinic, kind);
    showDialog('Body areas & categories', 'Organize the exercise library with the terms you need.', `<div class="taxonomy-explanation"><p><strong>Private:</strong> only you, within this clinic. <strong>Public:</strong> available to therapists across clinics.</p><p>Sharing a label does not share exercises, demonstrations, or patient records.</p></div><div class="tabs taxonomy-tabs" aria-label="Library labels">${[['area', 'Body areas'], ['category', 'Categories']].map(([value, label]) => `<button type="button" class="tab ${kind === value ? 'active' : ''}" data-act="manage-taxonomy" data-kind="${value}" aria-pressed="${kind === value}">${label}</button>`).join('')}</div><ul class="taxonomy-list">${terms.map(t => `<li class="taxonomy-row"><div><strong>${esc(t.name)}</strong><small>${t.builtIn ? 'PTHelper library' : t.creatorId === 'alex-morgan' && t.clinicId === ui.clinic ? 'Created by you in this clinic' : 'Shared library entry'}</small></div>${tag(t.visibility === 'public' ? 'Public' : 'Private', t.visibility === 'public' ? 'blue' : '')}${!t.builtIn && t.creatorId === 'alex-morgan' && t.clinicId === ui.clinic ? btn('Change visibility', 'edit-taxonomy', { kind, id: t.id }, 'compact') : ''}</li>`).join('')}</ul>`, `${btn('Done', 'close')}${btn(`Add ${taxonomyLabel(kind)}`, 'add-taxonomy', { kind }, 'primary', 'plus')}`);
  }
  function visibilityChoices(selected = 'private') {
    return `<fieldset class="field full taxonomy-visibility"><legend class="field-label">Visibility</legend><label class="visibility-choice"><input type="radio" name="visibility" value="private" ${selected === 'private' ? 'checked' : ''} required><span><strong>${icon('lock')}Private</strong><small>Only you, within this clinic.</small></span></label><label class="visibility-choice"><input type="radio" name="visibility" value="public" ${selected === 'public' ? 'checked' : ''}><span><strong>${icon('people')}Public</strong><small>Available to therapists across clinics.</small></span></label></fieldset>`;
  }
  function showTaxonomyForm(kind, termId = '') {
    const term = termId ? store.taxonomy(ui.clinic, kind).find(t => t.id === termId) : null;
    if (termId && !term) throw Error('This entry is unavailable.');
    const label = taxonomyLabel(kind);
    showDialog(term ? `Change ${label} visibility` : `Add ${label}`, term ? term.name : 'Create a label for the exercise library.', `<form id="taxonomy-form"><input type="hidden" name="kind" value="${esc(kind)}"><input type="hidden" name="id" value="${esc(termId)}"><div class="form-grid">${term ? '' : `<div class="field full"><label for="taxonomy-name">${kind === 'area' ? 'Body area' : 'Category'} name</label><input id="taxonomy-name" name="name" required maxlength="40" placeholder="${kind === 'area' ? 'e.g. Wrist & hand' : 'e.g. Balance'}" autocomplete="off"></div>`}${visibilityChoices(term?.visibility)}</div><p class="taxonomy-form-note">Visibility applies to this label. Exercises and patient information keep their existing access settings.</p></form>`, `${btn('Cancel', 'manage-taxonomy', { kind })}${formSubmit(term ? 'Save visibility' : `Add ${label}`, 'taxonomy-form', term ? 'check' : 'plus')}`);
  }
  function inlineTaxonomy(kind) {
    const label = taxonomyLabel(kind);
    return `<details class="taxonomy-inline" id="new-${kind}"><summary>Add ${label}</summary><label for="new-${kind}-name">New ${label} name</label><input id="new-${kind}-name" maxlength="40" placeholder="${kind === 'area' ? 'e.g. Wrist & hand' : 'e.g. Balance'}" autocomplete="off"><label for="new-${kind}-visibility">Visibility</label><select id="new-${kind}-visibility"><option value="private">Private — only you in this clinic</option><option value="public">Public — all clinics</option></select>${btn(`Add ${label}`, 'inline-taxonomy', { kind }, 'compact soft', 'plus')}</details>`;
  }
  function showAddExercise() {
    clearStagedMedia();
    showDialog('Create a clinic exercise', 'A movement and demonstration for this clinic’s library.', `${demoFormNote('Use example content only. Images and videos remain in this tab and disappear on reload.')}<form id="exercise-form"><div class="form-grid"><div class="field full"><label for="exercise-name">Exercise name</label><input id="exercise-name" name="name" required maxlength="100" placeholder="e.g. Supported step-down"></div><div class="field"><label for="exercise-area">Body area</label><select id="exercise-area" name="areaId">${taxonomyOptions('area')}</select>${inlineTaxonomy('area')}</div><div class="field"><label for="exercise-category">Category</label><select id="exercise-category" name="categoryId">${taxonomyOptions('category')}</select>${inlineTaxonomy('category')}</div><div class="field full"><label for="exercise-instructions">Instructions</label><textarea id="exercise-instructions" name="instructions" required maxlength="1500" placeholder="Describe the setup and movement."></textarea></div><div class="field full"><label class="upload-area" for="exercise-media">${icon('photo')} Add a demonstration <span class="muted">(optional)</span><input id="exercise-media" type="file" accept="image/png,image/jpeg,image/webp,video/mp4,video/webm,video/quicktime"><p>PNG, JPEG, WebP, MP4, WebM, or MOV · up to 25 MB</p><div id="media-file-name" class="media-file-name"></div></label></div></div></form>`, `${btn('Cancel', 'close')}${formSubmit('Create exercise', 'exercise-form', 'plus')}`);
  }
  function showReport(id) {
    const s = store.get('sessions', ui.clinic, id), p = person(s.patientId);
    showDialog(`${p.name}'s session`, `${s.routineName} · v${s.version} · ${dateLabel(s.date, { month: 'long', day: 'numeric', year: 'numeric' })}`, `<div class="actions">${stateTag(s.outcome)}${tag(`${s.source} session`, s.source === 'Manual' ? 'blue' : '')}${s.concern && s.reviewed ? tag('Reviewed', 'green') : ''}</div><div class="report-grid"><div><strong>${s.outcome === 'No report' ? '—' : `${s.completed}/${s.total}`}</strong><span>Exercises completed</span></div><div><strong>${s.outcome === 'No report' ? '—' : `${s.minutes} min`}</strong><span>Reported active time</span></div><div><strong>${s.pain === null ? '—' : `${s.pain}/10`}</strong><span>${s.pain === null ? 'Pain not reported' : 'Reported pain'}</span></div></div>${s.reason || s.notes ? `<div class="report-note"><strong>${esc(s.reason || 'Patient note')}</strong><p>${esc(s.notes || 'No additional note.')}</p></div>` : ''}${s.outcome === 'No report' ? '<div class="notice"><div><strong>No report has been received.</strong><p>This may include activity that has not synced. It does not confirm the patient missed this session.</p></div></div>' : '<p class="small muted">This is a fictional patient report. Sets are confirmed by the patient; repetitions are based on the prescribed target, not measured movement.</p>'}${s.source === 'Manual' ? '<p class="small muted section-space">This additional manual workout is recorded separately and does not increase the prescribed adherence total.</p>' : ''}`, `${btn('Close', 'close')}${s.concern && !s.reviewed ? btn('Mark reviewed', 'review-report', { id: s.id }, 'primary', 'check') : ''}`);
  }
  function showGuide() {
    showDialog('Welcome to PTHelper for clinicians', 'A working preview of a more connected care experience.', `<div class="guide-copy"><p><strong>Explore with fictional data only.</strong> Everything runs in this browser tab. There is no real authentication, email delivery, Supabase connection, or clinical data storage. Reloading resets your changes.</p><div class="guide-steps"><div class="guide-step"><b>01</b><span>Add a patient and simulate accepting their invitation.</span></div><div class="guide-step"><b>02</b><span>Create a routine, customize its exercises, and publish it.</span></div><div class="guide-step"><b>03</b><span>Assign the routine with a weekly schedule and view the saved prescription.</span></div><div class="guide-step"><b>04</b><span>Review progress, including partial work, pain, and manually started sessions.</span></div><div class="guide-step"><b>05</b><span>Switch clinics to explore a separate set of demo patients and routines.</span></div></div><p class="section-space">This prototype is <strong>not a HIPAA-compliant clinical service</strong>. The production plan covers server authorization, BAAs, encryption, audit controls, workforce procedures, and independent verification before use with real patient information.</p></div>`, btn('Explore the workspace', 'close', {}, 'primary', 'arrow'));
  }
  function showSearch() {
    showDialog('Find your next step', `Search within ${store.clinic(ui.clinic).short}.`, `<label class="search-field">${icon('search')}<input id="global-search" type="search" placeholder="Patient name or routine" aria-label="Search patients and routines"></label><div id="search-results" class="search-results"></div>`, btn('Close', 'close'));
    updateSearch('');
  }
  function updateSearch(query) {
    const needle = query.toLowerCase();
    const people = patients().filter(p => `${p.name} ${p.focus}`.toLowerCase().includes(needle));
    const plans = routines().filter(r => `${r.name} ${r.focus}`.toLowerCase().includes(needle));
    document.getElementById('search-results').innerHTML = people.map(p => `<button class="search-result" data-act="patient" data-id="${p.id}">${avatar(p)}<div><strong>${esc(p.name)}</strong><small>Patient · ${esc(p.focus)}</small></div>${icon('chevron')}</button>`).join('') + plans.map(r => `<button class="search-result" data-act="routine-preview" data-id="${r.id}">${icon('routine')}<div><strong>${esc(r.name)}</strong><small>Routine · ${r.items.length} exercises · v${r.version}</small></div>${icon('chevron')}</button>`).join('') || empty('No matches', 'Try a different patient name or routine.');
  }
  function go(page, patientId = null) {
    ui.calendarMonth = TODAY.slice(0, 7);
    ui.page = page; ui.patient = patientId; ui.patientTab = 'Overview'; ui.search = ''; ui.filter = 'All patients'; ui.routineFilter = 'All routines'; ui.area = ''; ui.category = ''; ui.menu = false; ui.period = 30; ui.progressFilter = 'all'; ui.progressPatient = '';
    if (page !== 'builder') { ui.draft = null; ui.dirty = false; }
    render(); document.querySelector('h1')?.focus({ preventScroll: true }); window.scrollTo(0, 0);
  }
  function leaveBuilder(callback) {
    if (ui.page === 'builder' && ui.dirty) {
      ui.afterDiscard = callback;
      showDialog('Leave your draft?', 'Your unsaved routine changes will be discarded.', '<p class="small muted">Keep editing to save or publish your changes first.</p>', `${btn('Keep editing', 'close')}${btn('Discard changes', 'discard-draft', {}, 'danger')}`);
    } else callback();
  }
  function navigate(page, patientId = null) {
    if (dialog.open) closeDialog();
    leaveBuilder(() => go(page, patientId));
  }
  function startBuilder(routineId = null) {
    const draft = routineId ? store.get('routines', ui.clinic, routineId) : { name: '', focus: 'General', description: '', items: [] };
    if (dialog.open) closeDialog();
    ui.draft = draft; ui.dirty = false; go('builder');
  }
  function switchClinic(id) {
    store.clinic(id);
    if (dialog.open) closeDialog();
    ui.clinic = id; go('overview'); toast(`Switched to ${store.clinic(id).short}.`);
  }
  function handleAction(element) {
    const data = element.dataset;
    switch (data.act) {
      case 'nav': return navigate(data.page);
      case 'menu': ui.menu = !ui.menu; render(); return;
      case 'close': return closeDialog();
      case 'guide': return showGuide();
      case 'search': return showSearch();
      case 'patient': person(data.id); return navigate('patient', data.id);
      case 'patient-filter': ui.filter = data.value; render(); return;
      case 'patient-tab': ui.patientTab = data.value; render(); return;
      case 'calendar-month': {
        ui.calendarMonth = shiftMonth(ui.calendarMonth, Number(data.direction));
        render();
        document.querySelector(`[data-act="calendar-month"][data-direction="${data.direction}"]`)?.focus({ preventScroll: true });
        return;
      }
      case 'calendar-current': ui.calendarMonth = TODAY.slice(0, 7); render(); document.querySelector('[data-act="calendar-current"]')?.focus({ preventScroll: true }); return;
      case 'calendar-day': return showCalendarDay(data.date, data.patient);
      case 'add-patient': return showAddPatient();
      case 'invitation': return showInvitation(data.id);
      case 'invite-action': store.invitation(ui.clinic, data.id, data.action); render(); showInvitation(data.id); toast(data.action === 'accept' ? 'Demo acceptance simulated. No real account was created.' : data.action === 'resend' ? 'Demo invitation renewed. No email was sent.' : 'Demo invitation revoked.'); return;
      case 'new-routine': return leaveBuilder(() => startBuilder());
      case 'edit-routine': return leaveBuilder(() => startBuilder(data.id));
      case 'routine-filter': ui.routineFilter = data.value; render(); return;
      case 'routine-preview': return prescriptionPreview(store.get('routines', ui.clinic, data.id));
      case 'draft-preview': return prescriptionPreview(ui.draft);
      case 'assignment-preview': { const a = store.get('assignments', ui.clinic, data.id); return prescriptionPreview(a.snapshot, `<div class="notice section-space"><p>Saved prescription for ${esc(person(a.patientId).name)}. Later routine edits do not change this version.</p></div>`); }
      case 'assign': return showAssign(data);
      case 'assignment-toggle': store.toggleAssignment(ui.clinic, data.id); render(); toast(`Assignment ${store.get('assignments', ui.clinic, data.id).status.toLowerCase()}.`); return;
      case 'exercise-picker': return showPicker();
      case 'pick-exercise': {
        const ex = store.exercise(ui.clinic, data.id);
        ui.draft.items.push({ exerciseId: ex.id, name: ex.name, sets: ex.sets, reps: ex.reps, seconds: ex.seconds, rest: 20, perSide: false, notes: '' });
        ui.dirty = true; closeDialog(); render(); toast(`${ex.name} added.`); return;
      }
      case 'move-item': { const index = Number(data.index), next = index + Number(data.direction); if (next >= 0 && next < ui.draft.items.length) { [ui.draft.items[index], ui.draft.items[next]] = [ui.draft.items[next], ui.draft.items[index]]; ui.dirty = true; render(); document.querySelector(`[data-act="move-item"][data-index="${next}"]:not(:disabled)`)?.focus(); } return; }
      case 'remove-item': ui.draft.items.splice(Number(data.index), 1); ui.dirty = true; render(); return;
      case 'save-routine': {
        if (!document.getElementById('routine-form').reportValidity()) return;
        const result = store.saveRoutine(ui.clinic, ui.draft, data.publish === 'true');
        ui.dirty = false; go('routines'); toast(`${result.name} ${result.status === 'Published' ? `published as version ${result.version}` : 'saved as a draft'}.`); return;
      }
      case 'discard-draft': { const action = ui.afterDiscard; ui.afterDiscard = null; ui.dirty = false; closeDialog(); action(); return; }
      case 'exercise-filter': ui.area = data.value; render(); return;
      case 'exercise': return showExercise(data.id);
      case 'add-exercise': return showAddExercise();
      case 'manage-taxonomy': return showTaxonomyManager(data.kind || 'area');
      case 'add-taxonomy': return showTaxonomyForm(data.kind);
      case 'edit-taxonomy': return showTaxonomyForm(data.kind, data.id);
      case 'inline-taxonomy': {
        const nameInput = document.getElementById(`new-${data.kind}-name`);
        const visibility = document.getElementById(`new-${data.kind}-visibility`).value;
        const term = store.addTaxonomy(ui.clinic, { kind: data.kind, name: nameInput.value, visibility });
        const select = document.getElementById(`exercise-${data.kind}`);
        select.innerHTML = taxonomyOptions(data.kind, term.id);
        nameInput.value = ''; document.getElementById(`new-${data.kind}-visibility`).value = 'private'; document.getElementById(`new-${data.kind}`).open = false;
        document.getElementById('dialog-error').textContent = ''; render(); select.focus();
        toast(`${term.name} added as ${visibility}.`); return;
      }
      case 'play-demo': {
        const img = document.getElementById('demonstration-image');
        const playing = img.dataset.playing === 'true';
        img.src = imagePath(data.id, !playing); img.dataset.playing = String(!playing);
        element.innerHTML = icon(playing ? 'play' : 'stop') + (playing ? 'Play demonstration' : 'Stop demonstration'); return;
      }
      case 'report': return showReport(data.id);
      case 'review-report': store.review(ui.clinic, data.id); closeDialog(); render(); toast('Patient report marked reviewed.'); return;
      case 'review-queue': return leaveBuilder(() => { go('progress'); ui.progressFilter = concerns().length ? 'review' : 'all'; render(); });
      case 'progress-filter': ui.progressFilter = data.value; render(); return;
      case 'chart-table': { const table = document.getElementById(data.id); table.hidden = !table.hidden; element.setAttribute('aria-expanded', String(!table.hidden)); element.textContent = table.hidden ? 'View data table' : 'Hide data table'; return; }
      case 'reset-confirm': return showDialog('Start fresh?', 'Reset both clinics to their original fictional records.', '<p class="small muted">This clears changes and attached demonstrations from this prototype tab.</p>', `${btn('Keep exploring', 'close')}${btn('Reset demo', 'reset-demo', {}, 'danger', 'reset')}`);
      case 'reset-demo': closeDialog(); for (const url of mediaURLs) URL.revokeObjectURL(url); mediaURLs.clear(); store.reset(); ui.clinic = 'evergreen'; go('overview'); toast('Both demo clinics have been reset.'); return;
    }
  }
  function showError(error) {
    const target = dialog.open ? document.getElementById('dialog-error') : document.getElementById('builder-error');
    if (target) { target.textContent = error.message; target.scrollIntoView({ block: 'nearest' }); }
    else toast(error.message || 'Something went wrong. Please try again.');
  }
  document.addEventListener('click', event => {
    const element = event.target.closest('[data-act]');
    if (!element || element.disabled) return;
    event.preventDefault();
    try { handleAction(element); } catch (error) { showError(error); }
  });
  document.addEventListener('submit', event => {
    event.preventDefault();
    const form = event.target;
    if (!form.reportValidity()) return;
    try {
      const data = Object.fromEntries(new FormData(form));
      if (form.id === 'patient-form') {
        const p = store.addPatient(ui.clinic, data); render(); showInvitation(p.id); toast('Demo patient added. No email was sent.');
      } else if (form.id === 'assignment-form') {
        const a = store.assignRoutine(ui.clinic, assignmentFormData()); closeDialog(); go('patient', a.patientId); ui.patientTab = 'Assigned routines'; render(); toast('Routine assigned in this demo workspace.');
      } else if (form.id === 'exercise-form') {
        store.addExercise(ui.clinic, { ...data, media: pendingMedia }); pendingMedia = null; closeDialog(); go('exercises'); toast('Exercise added to this clinic’s demo library.');
      } else if (form.id === 'taxonomy-form') {
        const term = data.id ? store.setTaxonomyVisibility(ui.clinic, data.id, data.visibility) : store.addTaxonomy(ui.clinic, data);
        render(); showTaxonomyManager(data.kind);
        toast(`${term.name} ${data.id ? 'is now' : 'added as'} ${term.visibility}.`);
      }
    } catch (error) { showError(error); }
  });
  document.addEventListener('input', event => {
    const el = event.target;
    if (['patient-search', 'routine-search', 'exercise-search'].includes(el.id)) { ui.search = el.value; render(); }
    else if (el.id === 'picker-search') updatePicker(el.value);
    else if (el.id === 'global-search') updateSearch(el.value);
    else if (ui.page === 'builder' && el.closest('#routine-form')) { ui.draft[el.name] = el.value; ui.dirty = true; }
    else if (ui.page === 'builder' && el.dataset.item !== undefined && el.dataset.field !== 'type') {
      ui.draft.items[Number(el.dataset.item)][el.dataset.field] = el.type === 'checkbox' ? el.checked : Number(el.value); ui.dirty = true;
    }
    if (el.closest('#assignment-form')) updateSchedulePreview();
  });
  document.addEventListener('change', event => {
    const el = event.target;
    try {
      if (el.id === 'clinic-select') { const next = el.value; el.value = ui.clinic; leaveBuilder(() => switchClinic(next)); }
      else if (el.id === 'period') { ui.period = Number(el.value); render(); }
      else if (el.id === 'progress-patient') { ui.progressPatient = el.value; render(); }
      else if (el.id === 'exercise-category-filter') { ui.category = el.value; render(); }
      else if (el.id === 'routine-focus') { ui.draft.focus = el.value; ui.dirty = true; render(); }
      else if (el.dataset.item !== undefined) {
        const item = ui.draft.items[Number(el.dataset.item)];
        if (el.dataset.field === 'type') { item.reps = el.value === 'reps' ? 10 : 0; item.seconds = el.value === 'seconds' ? 30 : 0; ui.dirty = true; render(); }
        else {
          item[el.dataset.field] = el.type === 'checkbox' ? el.checked : Number(el.value);
          ui.dirty = true;
          document.getElementById('builder-total-sets').textContent = ui.draft.items.reduce((sum, item) => sum + (Number(item.sets) || 0) * (item.perSide ? 2 : 1), 0);
        }
      } else if (el.id === 'exercise-media') {
        clearStagedMedia();
        document.getElementById('media-file-name').textContent = '';
        const file = el.files[0];
        if (!file) return;
        if (!['image/png', 'image/jpeg', 'image/webp', 'video/mp4', 'video/webm', 'video/quicktime'].includes(file.type) || file.size > 25 * 1024 * 1024) { el.value = ''; throw Error('Choose a supported image or video smaller than 25 MB.'); }
        const url = URL.createObjectURL(file); mediaURLs.add(url);
        pendingMedia = { url, kind: file.type.startsWith('image/') ? 'image' : 'video', name: file.name };
        document.getElementById('media-file-name').textContent = `${file.name} · ready to preview after saving`;
        document.getElementById('dialog-error').textContent = '';
      }
      if (el.closest('#assignment-form')) updateSchedulePreview();
    } catch (error) { showError(error); }
  });
  document.addEventListener('keydown', event => {
    if (event.key === 'Enter' && !event.isComposing && ['new-area-name', 'new-category-name'].includes(event.target.id)) {
      event.preventDefault();
      event.target.closest('details').querySelector('[data-act="inline-taxonomy"]').click();
      return;
    }
    if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') { event.preventDefault(); if (!dialog.open) showSearch(); }
    if (event.key === 'Escape' && !dialog.open && ui.menu) { ui.menu = false; render(); }
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      dialog.querySelectorAll('video').forEach(video => video.pause());
      const img = document.getElementById('demonstration-image');
      if (img?.dataset.playing === 'true') { img.src = imagePath(img.dataset.exercise); img.dataset.playing = 'false'; const button = dialog.querySelector('[data-act="play-demo"]'); if (button) button.innerHTML = icon('play') + 'Play demonstration'; }
    }
  });
  function syncNavigationAccessibility() {
    const mobile = window.matchMedia('(max-width: 760px)').matches;
    const sidebar = document.querySelector('.sidebar');
    if (sidebar) sidebar.inert = mobile && !ui.menu;
  }
  window.addEventListener('resize', syncNavigationAccessibility);
  render();
})();
