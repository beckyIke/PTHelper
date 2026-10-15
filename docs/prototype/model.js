/* Fictional, in-memory prototype state. There is no authentication or clinical backend. */
(function (root) {
  'use strict';
  const TODAY = '2026-10-08';
  const DEMO_THERAPIST = 'alex-morgan';
  const taxonomySeeds = { area: ['Knee', 'Hip', 'Shoulder', 'Core', 'Ankle', 'General'], category: ['Strength', 'Mobility', 'Stability'] };
  const taxonomyId = (kind, name) => `${kind}-${name.toLowerCase()}`;
  const copy = value => JSON.parse(JSON.stringify(value));
  const datePlus = (date, days) => {
    const value = new Date(`${date}T12:00:00Z`);
    value.setUTCDate(value.getUTCDate() + days);
    return value.toISOString().slice(0, 10);
  };
  function validDate(value) {
    return /^\d{4}-\d{2}-\d{2}$/.test(value) && !Number.isNaN(Date.parse(value)) && new Date(value).toISOString().slice(0, 10) === value;
  }
  function scheduleDates(start, end, weekdays) {
    if (!validDate(start) || !validDate(end) || end < start) throw Error('Choose a valid start and end date.');
    if ((Date.parse(end) - Date.parse(start)) / 86400000 > 365) throw Error('Choose a schedule of one year or less.');
    if (!weekdays.length || weekdays.some(day => !Number.isInteger(day) || day < 0 || day > 6)) throw Error('Choose at least one day of the week.');
    const dates = [];
    for (let date = start; date <= end; date = datePlus(date, 1)) {
      if (weekdays.includes(new Date(`${date}T12:00:00Z`).getUTCDay())) dates.push(date);
    }
    return dates;
  }
  function shiftMonth(month, offset) {
    if (!/^\d{4}-\d{2}$/.test(month) || !validDate(`${month}-01`) || !Number.isInteger(offset)) throw Error('Choose a valid calendar month.');
    const date = new Date(`${month}-01T12:00:00Z`);
    date.setUTCMonth(date.getUTCMonth() + offset);
    return date.toISOString().slice(0, 7);
  }
  function calendarActivity(rows, month, today = TODAY) {
    const nextMonth = shiftMonth(month, 1);
    const start = `${month}-01`, end = datePlus(`${nextMonth}-01`, -1);
    const buckets = new Map();
    for (const row of rows) {
      if (row.cancelled || row.date < start || row.date > end) continue;
      if (!buckets.has(row.date)) buckets.set(row.date, []);
      buckets.get(row.date).push(row);
    }
    const days = [];
    for (let date = start; date <= end; date = datePlus(date, 1)) {
      const sessions = buckets.get(date) || [];
      // A plan or absent report is not evidence of work. Extra manual sessions are activity too.
      const reported = date <= today ? sessions.filter(s => !['No report', 'Upcoming'].includes(s.outcome)) : [];
      const completed = reported.filter(s => s.outcome === 'Completed').length;
      const partial = reported.filter(s => s.outcome !== 'Completed' && (s.completed > 0 || s.minutes > 0)).length;
      days.push({ date, sessions: copy(sessions), completed, partial,
        manual: reported.filter(s => s.source === 'Manual' && (s.outcome === 'Completed' || s.completed > 0 || s.minutes > 0)).length,
        status: completed && partial ? 'mixed' : completed ? 'completed' : partial ? 'partial' : 'none' });
    }
    return { month, offset: (new Date(`${start}T12:00:00Z`).getUTCDay() + 6) % 7, days,
      activeDays: days.filter(day => day.completed || day.partial).length,
      completed: days.reduce((sum, day) => sum + day.completed, 0),
      partial: days.reduce((sum, day) => sum + day.partial, 0),
      manual: days.reduce((sum, day) => sum + day.manual, 0) };
  }
  const baseExercises = [
    ['quad-sets', 'Quad Sets', 'Knee', 'Strength', 'Sit with your leg straight. Tighten the front of your thigh and gently press the back of your knee toward the surface. Hold, then relax.', 3, 10, 0],
    ['straight-leg-raises', 'Straight Leg Raises', 'Knee', 'Strength', 'Lie on your back with one knee bent. Keep the other leg straight, tighten your thigh, and lift it slowly. Lower with control.', 3, 10, 0],
    ['glute-bridges', 'Glute Bridges', 'Hip', 'Strength', 'Lie on your back with knees bent and feet flat. Squeeze your glutes and lift your hips. Keep your trunk aligned, then lower slowly.', 3, 12, 0],
    ['heel-raises', 'Heel Raises', 'Ankle', 'Strength', 'Stand with support nearby. Rise onto the balls of both feet, pause, and lower your heels with control.', 3, 12, 0],
    ['clamshells', 'Clamshells', 'Hip', 'Strength', 'Lie on your side with knees bent and feet together. Keep your pelvis still as you open your top knee, then slowly lower it.', 3, 10, 0],
    ['bird-dog', 'Bird Dog', 'Core', 'Stability', 'Start on hands and knees. Extend the opposite arm and leg while keeping your back steady. Return to the start and alternate sides.', 2, 8, 0],
    ['shoulder-pendulum', 'Shoulder Pendulum', 'Shoulder', 'Mobility', 'Support yourself with one hand and let the other arm hang. Gently shift your body to move the relaxed arm in small circles.', 2, 0, 30],
    ['shoulder-rows', 'Shoulder Rows', 'Shoulder', 'Strength', 'With the band secured in front of you, draw your elbows back and gently squeeze your shoulder blades. Return with control.', 3, 10, 0],
    ['dead-bug', 'Dead Bug', 'Core', 'Stability', 'Lie on your back with arms raised and hips and knees bent. Slowly lower opposite arm and leg while keeping your trunk steady, then alternate.', 2, 8, 0]
  ].map(([id, name, area, category, instructions, sets, reps, seconds]) => ({ id, name, area, category, areaId: taxonomyId('area', area), categoryId: taxonomyId('category', category), instructions, sets, reps, seconds, clinicId: null, media: null, builtIn: true }));

  function seed() {
    const clinics = [
      { id: 'evergreen', name: 'Evergreen Physical Therapy', short: 'Evergreen PT', location: 'Seattle, Washington', initials: 'EP', zone: 'America/Los_Angeles' },
      { id: 'coastal', name: 'Coastal Movement Clinic', short: 'Coastal Movement', location: 'Portland, Oregon', initials: 'CM', zone: 'America/Los_Angeles' }
    ];
    const patients = [
      ['p1', 'evergreen', 'Jordan Lee', 'Knee rehabilitation', 'Active', '2026-09-07', 'AM'],
      ['p2', 'evergreen', 'Avery Chen', 'Hip stability', 'Active', '2026-09-12', 'AM'],
      ['p3', 'evergreen', 'Sam Rivera', 'Shoulder mobility', 'Active', '2026-08-28', 'AM'],
      ['p4', 'evergreen', 'Taylor Brooks', 'Knee rehabilitation', 'Active', '2026-09-21', 'AM'],
      ['p5', 'evergreen', 'Morgan Patel', 'Hip stability', 'Active', '2026-09-25', 'AM'],
      ['p6', 'evergreen', 'Jamie Wilson', 'Shoulder mobility', 'Invited', '2026-10-07', 'AM'],
      ['p7', 'coastal', 'Casey Ellis', 'Hip stability', 'Active', '2026-09-08', 'AM'],
      ['p8', 'coastal', 'Riley Bennett', 'Shoulder mobility', 'Active', '2026-09-14', 'AM'],
      ['p9', 'coastal', 'Drew Parker', 'Knee rehabilitation', 'Invited', '2026-10-06', 'AM']
    ].map(([id, clinicId, name, focus, status, joined, therapist]) => ({ id, clinicId, name, focus, status, joined, therapist, email: `${name.toLowerCase().replaceAll(' ', '.')}@example.com`, invitation: status === 'Invited' ? 'Pending' : 'Accepted' }));
    const makeItems = ids => ids.map(id => {
      const exercise = baseExercises.find(e => e.id === id);
      return { exerciseId: id, name: exercise.name, sets: exercise.sets, reps: exercise.reps, seconds: exercise.seconds, perSide: id === 'clamshells', rest: 20, notes: '' };
    });
    const routines = [
      ['r1', 'evergreen', 'Knee mobility & strength', 'Knee', 'Build confidence with gentle movement and controlled strengthening.', ['quad-sets', 'straight-leg-raises', 'glute-bridges', 'heel-raises']],
      ['r2', 'evergreen', 'Hip stability foundations', 'Hip', 'A steady foundation for everyday movement.', ['clamshells', 'glute-bridges', 'bird-dog']],
      ['r3', 'evergreen', 'Shoulder recovery', 'Shoulder', 'Restore comfortable motion and build shoulder control.', ['shoulder-pendulum', 'shoulder-rows', 'bird-dog']],
      ['r4', 'coastal', 'Everyday core stability', 'Core', 'Controlled movements to support a strong and stable core.', ['dead-bug', 'bird-dog', 'glute-bridges']],
      ['r5', 'coastal', 'Shoulder movement essentials', 'Shoulder', 'A simple progression for shoulder mobility and strength.', ['shoulder-pendulum', 'shoulder-rows']]
    ].map(([id, clinicId, name, focus, description, ids]) => ({ id, clinicId, name, focus, description, items: makeItems(ids), status: 'Published', version: 1, updated: TODAY }));
    const assignments = patients.filter(p => p.status === 'Active').map((p, index) => {
      const routineId = { p1: 'r1', p2: 'r2', p3: 'r3', p4: 'r1', p5: 'r2', p7: 'r4', p8: 'r5' }[p.id];
      return { id: `a${index + 1}`, clinicId: p.clinicId, patientId: p.id, routineId, snapshot: copy(routines.find(r => r.id === routineId)), start: p.joined, end: '2026-11-05', days: [1, 3, 5], time: '09:00', zone: 'America/Los_Angeles', status: 'Active', notes: '' };
    });
    const sessions = [];
    assignments.forEach((a, index) => {
      const dates = scheduleDates(a.start, TODAY, a.days).slice(-9);
      dates.forEach((date, j) => {
        const latest = j === dates.length - 1;
        const flagged = latest && ['p1', 'p4', 'p7'].includes(a.patientId);
        const outcome = flagged ? 'Partial' : (j + index) % 7 === 1 ? 'No report' : (j + index) % 6 === 2 ? 'Skipped' : 'Completed';
        const pain = outcome === 'No report' ? null : flagged ? 6 : j % 3 === 0 ? null : Math.max(0, 4 - Math.floor(j / 3));
        sessions.push({ id: `s-${a.id}-${j}`, clinicId: a.clinicId, patientId: a.patientId, assignmentId: a.id, routineName: a.snapshot.name, version: 1, date, outcome, pain, completed: outcome === 'Completed' ? a.snapshot.items.length : outcome === 'Partial' ? 2 : 0, total: a.snapshot.items.length, minutes: outcome === 'Completed' ? 14 : outcome === 'Partial' ? 6 : 0, source: 'Scheduled', reviewed: !flagged, concern: flagged, reason: flagged ? 'Pain or discomfort' : outcome === 'Skipped' ? 'Short on time' : '', notes: flagged ? 'I noticed some discomfort during the last exercise, so I stopped early.' : '', cancelled: false });
      });
      sessions.push({ id: `manual-${a.id}`, clinicId: a.clinicId, patientId: a.patientId, assignmentId: a.id, routineName: a.snapshot.name, version: 1, date: '2026-10-06', outcome: 'Completed', pain: 0, completed: a.snapshot.items.length, total: a.snapshot.items.length, minutes: 12, source: 'Manual', reviewed: true, concern: false, reason: '', notes: 'An extra session at home.', cancelled: false });
    });
    const taxonomy = Object.entries(taxonomySeeds).flatMap(([kind, names]) => names.map(name => ({ id: taxonomyId(kind, name), kind, name, visibility: 'public', clinicId: null, creatorId: null, builtIn: true })));
    return { clinics, patients, routines, exercises: copy(baseExercises), taxonomy, assignments, sessions, audit: [] };
  }

  function createStore() {
    let state = seed(), serial = 100;
    const id = prefix => `${prefix}-${++serial}`;
    const clinic = clinicId => {
      const value = state.clinics.find(c => c.id === clinicId);
      if (!value) throw Error('This clinic is unavailable.');
      return value;
    };
    const own = (type, clinicId, objectId) => {
      clinic(clinicId);
      if (!['patients', 'routines', 'assignments', 'sessions', 'audit'].includes(type)) throw Error('Unknown record type.');
      const value = state[type].find(v => v.id === objectId && v.clinicId === clinicId);
      if (!value) throw Error('This record is not available in the selected clinic.');
      return value;
    };
    const audit = (clinicId, action, detail) => state.audit.unshift({ id: id('event'), clinicId, action, detail, actor: 'Alex Morgan, PT', date: new Date().toISOString() });
    const visibleTaxonomy = (term, clinicId, therapistId) => term.visibility === 'public' || (term.clinicId === clinicId && term.creatorId === therapistId);
    const taxonomy = (clinicId, kind, therapistId = DEMO_THERAPIST) => {
      clinic(clinicId);
      if (!Object.hasOwn(taxonomySeeds, kind)) throw Error('Choose body areas or categories.');
      return state.taxonomy.filter(t => t.kind === kind && visibleTaxonomy(t, clinicId, therapistId));
    };
    // A private label must not be exposed through a clinic exercise that uses it.
    const exercises = (clinicId, therapistId = DEMO_THERAPIST) => {
      clinic(clinicId);
      return state.exercises.filter(e => e.clinicId === null || e.clinicId === clinicId).map(e => {
        const value = copy(e);
        for (const kind of ['area', 'category']) {
          const term = state.taxonomy.find(t => t.id === e[`${kind}Id`]);
          if (term && !visibleTaxonomy(term, clinicId, therapistId)) {
            value[kind] = kind === 'area' ? 'Private body area' : 'Private category';
            value[`${kind}Id`] = null;
          }
        }
        return value;
      });
    };
    const exercise = (clinicId, exerciseId, therapistId = DEMO_THERAPIST) => {
      const value = exercises(clinicId, therapistId).find(e => e.id === exerciseId);
      if (!value) throw Error('Choose an exercise available to this clinic.');
      return value;
    };
    const clean = (value, max = 200) => String(value || '').trim().slice(0, max);
    const termKey = value => String(value ?? '').normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase();
    function validateTaxonomy(clinicId, data, therapistId, excludeId = null) {
      const name = String(data.name ?? '').normalize('NFKC').trim().replace(/\s+/g, ' ');
      const available = taxonomy(clinicId, data.kind, therapistId);
      if (!name || name.length > 40) throw Error('Enter a name between 1 and 40 characters.');
      if (!['public', 'private'].includes(data.visibility)) throw Error('Choose public or private visibility.');
      if (available.some(t => t.id !== excludeId && termKey(t.name) === termKey(name))) throw Error('That name is already available. Use the existing entry.');
      return name;
    }
    function addTaxonomy(clinicId, data, therapistId = DEMO_THERAPIST) {
      const name = validateTaxonomy(clinicId, data, therapistId);
      const value = { id: id('term'), clinicId, creatorId: therapistId, kind: data.kind, name, visibility: data.visibility, builtIn: false };
      state.taxonomy.push(value);
      audit(clinicId, `${data.kind === 'area' ? 'Body area' : 'Category'} created`, `${data.visibility === 'public' ? 'Public' : 'Private'} library entry`);
      return copy(value);
    }
    function setTaxonomyVisibility(clinicId, termId, visibility, therapistId = DEMO_THERAPIST) {
      clinic(clinicId);
      const term = state.taxonomy.find(t => t.id === termId && !t.builtIn && t.clinicId === clinicId && t.creatorId === therapistId);
      if (!term) throw Error('Only the creator can change visibility in the original clinic.');
      if (term.visibility === visibility) return copy(term);
      // Another public entry may have been added since this private entry was created.
      validateTaxonomy(clinicId, { ...term, visibility }, therapistId, termId);
      term.visibility = visibility;
      audit(clinicId, `${term.kind === 'area' ? 'Body area' : 'Category'} visibility changed`, `${visibility === 'public' ? 'Public' : 'Private'} library entry`);
      return copy(term);
    }
    function resolveTaxonomy(clinicId, kind, data, therapistId) {
      const available = taxonomy(clinicId, kind, therapistId);
      const termId = data[`${kind}Id`];
      const term = termId ? available.find(t => t.id === termId) : available.find(t => termKey(t.name) === termKey(data[kind] || (kind === 'area' ? 'General' : 'Strength')));
      if (!term) throw Error(`Choose an available ${kind === 'area' ? 'body area' : 'category'}.`);
      return term;
    }
    function saveRoutine(clinicId, draft, publish) {
      clinic(clinicId);
      const name = clean(draft.name, 100);
      if (!name) throw Error('Give this routine a name.');
      if (!draft.items?.length) throw Error('Add at least one exercise to the routine.');
      const items = draft.items.map(item => {
        const ex = exercise(clinicId, item.exerciseId);
        const sets = Number(item.sets), reps = Number(item.reps), seconds = Number(item.seconds), rest = Number(item.rest);
        if (!Number.isInteger(sets) || sets < 1 || sets > 20 || !Number.isInteger(reps) || reps < 0 || reps > 100 || !Number.isInteger(seconds) || seconds < 0 || seconds > 600 || (reps === 0) === (seconds === 0) || !Number.isInteger(rest) || rest < 0 || rest > 300) throw Error(`Check the sets, repetitions, duration, and rest for ${ex.name}.`);
        return { exerciseId: ex.id, name: ex.name, sets, reps, seconds, rest, perSide: Boolean(item.perSide), notes: clean(item.notes, 500) };
      });
      const previous = draft.id ? own('routines', clinicId, draft.id) : null;
      const routine = { id: previous?.id || id('routine'), clinicId, name, focus: clean(draft.focus, 40) || 'General', description: clean(draft.description, 500), items, status: publish ? 'Published' : 'Draft', version: previous ? previous.version + (previous.status === 'Published' ? 1 : 0) : 1, updated: TODAY };
      if (previous) state.routines[state.routines.indexOf(previous)] = routine;
      else state.routines.push(routine);
      audit(clinicId, publish ? 'Routine published' : 'Draft saved', `${name} · version ${routine.version}`);
      return copy(routine);
    }
    function addPatient(clinicId, data) {
      clinic(clinicId);
      const name = clean(data.name, 100), email = clean(data.email, 150).toLowerCase();
      if (name.length < 2 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw Error('Enter a name and valid email address.');
      if (state.patients.some(p => p.clinicId === clinicId && p.email === email)) throw Error('A patient with this email already exists in this clinic.');
      const patient = { id: id('patient'), clinicId, name, email, focus: clean(data.focus, 80) || 'Not yet specified', status: 'Invited', invitation: 'Pending', joined: TODAY, therapist: 'AM' };
      state.patients.push(patient);
      audit(clinicId, 'Demo invitation created', name);
      return copy(patient);
    }
    function invitation(clinicId, patientId, action) {
      const patient = own('patients', clinicId, patientId);
      if (patient.status === 'Active' || patient.status === 'Archived') throw Error('This patient has no pending invitation.');
      if (!['accept', 'resend', 'revoke'].includes(action)) throw Error('Invalid invitation action.');
      if (action === 'accept' && patient.invitation !== 'Pending') throw Error('Create a new invitation before simulating acceptance.');
      patient.invitation = { accept: 'Accepted', resend: 'Pending', revoke: 'Revoked' }[action];
      if (action === 'accept') patient.status = 'Active';
      audit(clinicId, { accept: 'Demo invitation accepted', resend: 'Demo invitation renewed', revoke: 'Demo invitation revoked' }[action], patient.name);
    }
    function assignRoutine(clinicId, data) {
      const patient = own('patients', clinicId, data.patientId), routine = own('routines', clinicId, data.routineId);
      if (patient.status === 'Archived') throw Error('Choose an active or invited patient.');
      if (routine.status !== 'Published') throw Error('Publish this routine before assigning it.');
      if (data.start < TODAY) throw Error('Choose today or a future start date.');
      const days = [...new Set(data.days.map(Number))].sort();
      const dates = scheduleDates(data.start, data.end, days);
      if (!dates.length) throw Error('The selected dates contain no scheduled days.');
      if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(data.time)) throw Error('Choose a valid session time.');
      const assignment = { id: id('assignment'), clinicId, patientId: patient.id, routineId: routine.id, snapshot: copy(routine), start: data.start, end: data.end, days, time: data.time, zone: clinic(clinicId).zone, status: 'Active', notes: clean(data.notes, 500) };
      state.assignments.push(assignment);
      dates.forEach(date => state.sessions.push({ id: id('session'), clinicId, patientId: patient.id, assignmentId: assignment.id, routineName: routine.name, version: routine.version, date, outcome: 'Upcoming', pain: null, completed: 0, total: routine.items.length, minutes: 0, source: 'Scheduled', concern: false, reviewed: true, cancelled: false, notes: '', reason: '' }));
      audit(clinicId, 'Routine assigned', `${routine.name} v${routine.version} → ${patient.name}`);
      return copy(assignment);
    }
    function toggleAssignment(clinicId, assignmentId) {
      const assignment = own('assignments', clinicId, assignmentId);
      assignment.status = assignment.status === 'Active' ? 'Paused' : 'Active';
      state.sessions.filter(s => s.assignmentId === assignmentId && s.outcome === 'Upcoming').forEach(s => { s.cancelled = assignment.status === 'Paused'; });
      audit(clinicId, `Assignment ${assignment.status.toLowerCase()}`, assignment.snapshot.name);
    }
    function addExercise(clinicId, data, therapistId = DEMO_THERAPIST) {
      clinic(clinicId);
      const name = clean(data.name, 100), instructions = clean(data.instructions, 1500);
      if (!name || !instructions) throw Error('Enter an exercise name and instructions.');
      const area = resolveTaxonomy(clinicId, 'area', data, therapistId), category = resolveTaxonomy(clinicId, 'category', data, therapistId);
      const value = { id: id('exercise'), clinicId, name, instructions, area: area.name, areaId: area.id, category: category.name, categoryId: category.id, sets: 3, reps: 10, seconds: 0, builtIn: false, media: data.media ? copy(data.media) : null };
      state.exercises.push(value);
      audit(clinicId, 'Clinic exercise created', name);
      return copy(value);
    }
    function stats(clinicId, patientId = null, days = 30) {
      clinic(clinicId);
      if (patientId) own('patients', clinicId, patientId);
      const start = datePlus(TODAY, 1 - days);
      const rows = state.sessions.filter(s => s.clinicId === clinicId && (!patientId || s.patientId === patientId) && s.date >= start && s.date <= TODAY && !s.cancelled && s.outcome !== 'Upcoming');
      const scheduled = rows.filter(s => s.source === 'Scheduled');
      const completed = scheduled.filter(s => s.outcome === 'Completed').length;
      const performed = rows.filter(s => ['Completed', 'Partial'].includes(s.outcome));
      const pain = rows.filter(s => s.pain !== null).map(s => s.pain);
      return { rows: copy(rows), due: scheduled.length, completed, rate: scheduled.length ? Math.round(completed / scheduled.length * 100) : null, partial: scheduled.filter(s => s.outcome === 'Partial').length, unreported: scheduled.filter(s => s.outcome === 'No report').length, skipped: scheduled.filter(s => s.outcome === 'Skipped').length, manual: rows.filter(s => s.source === 'Manual').length, minutes: performed.reduce((sum, s) => sum + s.minutes, 0), pain: pain.length ? pain.reduce((sum, value) => sum + value, 0) / pain.length : null, painCount: pain.length };
    }
    return {
      today: TODAY, clinics: () => copy(state.clinics), clinic: clinicId => copy(clinic(clinicId)),
      list: (type, clinicId) => { clinic(clinicId); if (!['patients', 'routines', 'assignments', 'sessions', 'audit'].includes(type)) throw Error('Unknown record type.'); return copy(state[type].filter(row => row.clinicId === clinicId)); },
      get: (type, clinicId, objectId) => copy(own(type, clinicId, objectId)), exercises: (clinicId, therapistId) => copy(exercises(clinicId, therapistId)), exercise: (clinicId, exerciseId, therapistId) => copy(exercise(clinicId, exerciseId, therapistId)),
      taxonomy: (clinicId, kind, therapistId) => copy(taxonomy(clinicId, kind, therapistId)), addTaxonomy, setTaxonomyVisibility,
      addPatient, invitation, saveRoutine, assignRoutine, toggleAssignment, addExercise, stats,
      calendar: (clinicId, patientId, month) => {
        clinic(clinicId);
        if (patientId) own('patients', clinicId, patientId);
        return calendarActivity(state.sessions.filter(s => s.clinicId === clinicId && (!patientId || s.patientId === patientId)), month);
      },
      review: (clinicId, sessionId) => { const session = own('sessions', clinicId, sessionId); session.reviewed = true; audit(clinicId, 'Patient report reviewed', `${own('patients', clinicId, session.patientId).name} · ${session.date}`); },
      reset: () => { state = seed(); serial = 100; }
    };
  }
  const api = { createStore, scheduleDates, datePlus, shiftMonth, calendarActivity, TODAY };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.PTDemo = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
