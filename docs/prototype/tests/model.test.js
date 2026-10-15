const test = require('node:test');
const assert = require('node:assert/strict');
const { createStore, scheduleDates, datePlus, TODAY } = require('../model.js');

const prescription = (overrides = {}) => ({ patientId: 'p1', routineId: 'r1', start: TODAY, end: datePlus(TODAY, 28), days: [1, 3, 5], time: '09:00', notes: '', ...overrides });

test('clinic records and clinic-owned exercises remain separate', () => {
  const store = createStore();
  assert.equal(store.list('patients', 'evergreen').length, 6);
  assert.equal(store.list('patients', 'coastal').length, 3);
  assert.throws(() => store.get('patients', 'coastal', 'p1'));
  assert.throws(() => store.assignRoutine('coastal', prescription()));
  const exercise = store.addExercise('evergreen', { name: 'Custom movement', instructions: 'Example instructions' });
  assert.equal(store.exercises('coastal').some(ex => ex.id === exercise.id), false);
  assert.throws(() => store.exercise('coastal', exercise.id));
});

test('returned values cannot mutate store records or clinic membership', () => {
  const store = createStore();
  const p = store.get('patients', 'evergreen', 'p1');
  p.clinicId = 'coastal'; p.name = 'Changed';
  assert.equal(store.get('patients', 'evergreen', 'p1').name, 'Jordan Lee');
  assert.throws(() => store.get('patients', 'coastal', 'p1'));
});

test('patient creation validates and normalizes duplicate invitations within a clinic', () => {
  const store = createStore();
  const p = store.addPatient('evergreen', { name: ' Cameron Davis ', email: ' CAMERON@EXAMPLE.COM ' });
  assert.equal(p.name, 'Cameron Davis');
  assert.equal(p.email, 'cameron@example.com');
  assert.equal(p.status, 'Invited');
  assert.throws(() => store.addPatient('evergreen', { name: 'Cameron Davis', email: 'cameron@example.com' }));
  assert.throws(() => store.addPatient('evergreen', { name: 'Test', email: 'not-an-email' }));
  assert.equal(store.addPatient('coastal', { name: 'Cameron Davis', email: 'cameron@example.com' }).status, 'Invited');
});

test('revoked invitations cannot be accepted until renewed, and actions are clinic-scoped', () => {
  const store = createStore();
  assert.throws(() => store.invitation('coastal', 'p6', 'accept'));
  store.invitation('evergreen', 'p6', 'revoke');
  assert.throws(() => store.invitation('evergreen', 'p6', 'accept'));
  store.invitation('evergreen', 'p6', 'resend');
  store.invitation('evergreen', 'p6', 'accept');
  assert.equal(store.get('patients', 'evergreen', 'p6').status, 'Active');
  assert.throws(() => store.invitation('evergreen', 'p6', 'accept'));
});

test('draft routines cannot be assigned and invalid prescriptions do not save', () => {
  const store = createStore();
  const draft = store.get('routines', 'evergreen', 'r1');
  delete draft.id;
  const routine = store.saveRoutine('evergreen', draft, false);
  assert.throws(() => store.assignRoutine('evergreen', prescription({ routineId: routine.id })));
  draft.items[0].sets = 0;
  assert.throws(() => store.saveRoutine('evergreen', draft, true));
  draft.items[0].sets = 3;
  draft.items[0].seconds = 30;
  assert.throws(() => store.saveRoutine('evergreen', draft, true));
});

test('assignments preserve a published prescription after subsequent routine edits', () => {
  const store = createStore();
  const assigned = store.assignRoutine('evergreen', prescription());
  const changed = store.get('routines', 'evergreen', 'r1');
  changed.name = 'New knee prescription'; changed.items[0].sets = 4;
  const version2 = store.saveRoutine('evergreen', changed, true);
  assert.equal(version2.version, 2);
  const original = store.get('assignments', 'evergreen', assigned.id);
  assert.equal(original.snapshot.version, 1);
  assert.equal(original.snapshot.items[0].sets, 3);
  assert.equal(original.snapshot.name, 'Knee mobility & strength');
});

test('editing a draft retains its version until publication', () => {
  const store = createStore();
  const published = store.get('routines', 'evergreen', 'r1');
  const draft = store.saveRoutine('evergreen', published, false);
  assert.equal(draft.version, 2);
  const result = store.saveRoutine('evergreen', draft, true);
  assert.equal(result.version, 2);
});

test('assignment schedule validates calendar dates, weekdays and duration bounds', () => {
  assert.deepEqual(scheduleDates('2026-10-08', '2026-10-14', [1, 3, 5]), ['2026-10-09', '2026-10-12', '2026-10-14']);
  assert.throws(() => scheduleDates('2026-02-30', '2026-03-10', [1]));
  assert.throws(() => scheduleDates('2026-10-08', '2026-10-01', [1]));
  assert.throws(() => scheduleDates(TODAY, '2028-01-01', [1]));
  assert.throws(() => scheduleDates(TODAY, '2026-11-01', []));
  assert.throws(() => scheduleDates(TODAY, '2026-11-01', [8]));
});

test('future assignments generate occurrences without affecting adherence', () => {
  const store = createStore();
  const before = store.stats('evergreen', 'p1');
  const assignment = store.assignRoutine('evergreen', prescription());
  const dates = scheduleDates(assignment.start, assignment.end, assignment.days);
  const occurrences = store.list('sessions', 'evergreen').filter(s => s.assignmentId === assignment.id);
  assert.equal(occurrences.length, dates.length);
  assert.ok(occurrences.every(s => s.outcome === 'Upcoming' && s.pain === null));
  assert.deepEqual(store.stats('evergreen', 'p1'), before);
});

test('pausing an assignment cancels only its upcoming occurrences', () => {
  const store = createStore();
  const assignment = store.assignRoutine('evergreen', prescription());
  store.toggleAssignment('evergreen', assignment.id);
  assert.ok(store.list('sessions', 'evergreen').filter(s => s.assignmentId === assignment.id).every(s => s.cancelled));
  assert.equal(store.get('assignments', 'evergreen', assignment.id).status, 'Paused');
  store.toggleAssignment('evergreen', assignment.id);
  assert.ok(store.list('sessions', 'evergreen').filter(s => s.assignmentId === assignment.id).every(s => !s.cancelled));
});

test('manual workouts are visible but excluded from prescribed adherence', () => {
  const store = createStore();
  const stats = store.stats('evergreen', 'p1');
  const scheduled = stats.rows.filter(s => s.source === 'Scheduled');
  assert.equal(stats.due, scheduled.length);
  assert.equal(stats.completed, scheduled.filter(s => s.outcome === 'Completed').length);
  assert.equal(stats.manual, 1);
  assert.equal(stats.rate, Math.round(stats.completed / stats.due * 100));
});

test('unreported pain differs from explicit zero and patients without activity have no rates', () => {
  const store = createStore();
  const stats = store.stats('evergreen');
  const reported = stats.rows.filter(s => s.pain !== null);
  assert.ok(reported.some(s => s.pain === 0));
  assert.equal(stats.painCount, reported.length);
  assert.equal(stats.pain, reported.reduce((sum, s) => sum + s.pain, 0) / reported.length);
  assert.equal(store.stats('evergreen', 'p6').rate, null);
  assert.equal(store.stats('evergreen', 'p6').pain, null);
});

test('reviewing a report updates the queue only for its clinic and records demo activity', () => {
  const store = createStore();
  const report = store.list('sessions', 'evergreen').find(s => s.concern);
  assert.throws(() => store.review('coastal', report.id));
  store.review('evergreen', report.id);
  assert.equal(store.get('sessions', 'evergreen', report.id).reviewed, true);
  assert.equal(store.list('audit', 'evergreen')[0].action, 'Patient report reviewed');
  assert.equal(store.list('audit', 'coastal').length, 0);
});

test('reset and a new tab restore fixtures without retaining entered data or media', () => {
  const store = createStore();
  store.addExercise('evergreen', { name: 'Temporary', instructions: 'Example', media: { url: 'blob:example', kind: 'image' } });
  store.addPatient('coastal', { name: 'Example Person', email: 'test@example.com' });
  store.reset();
  assert.deepEqual(store.exercises('evergreen'), createStore().exercises('evergreen'));
  assert.equal(store.list('patients', 'coastal').length, 3);
  assert.equal(store.list('audit', 'evergreen').length, 0);
});
