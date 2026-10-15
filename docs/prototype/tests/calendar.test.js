const test = require('node:test');
const assert = require('node:assert/strict');
const { createStore, calendarActivity, shiftMonth, TODAY } = require('../model.js');

const session = (overrides = {}) => ({ id: 'session', date: '2026-10-06', outcome: 'Completed', completed: 4, minutes: 12, source: 'Scheduled', cancelled: false, ...overrides });

test('one day can show completed and partial routines, including manual activity', () => {
  const rows = [session({ id: 'complete' }), session({ id: 'manual', source: 'Manual' }), session({ id: 'partial', outcome: 'Partial', completed: 1, minutes: 3 })];
  const calendar = calendarActivity(rows, '2026-10');
  const day = calendar.days.find(day => day.date === '2026-10-06');
  assert.equal(day.status, 'mixed');
  assert.equal(day.completed, 2);
  assert.equal(day.partial, 1);
  assert.equal(day.manual, 1);
  assert.equal(calendar.activeDays, 1);
  assert.equal(calendar.completed, 2);
  assert.equal(calendar.partial, 1);
  assert.equal(day.sessions.length, 3);
});

test('absent reports, skipped work, cancelled sessions, and future dates are not activity', () => {
  const calendar = calendarActivity([
    session({ id: 'missing', outcome: 'No report' }),
    session({ id: 'scheduled', outcome: 'Upcoming' }),
    session({ id: 'skipped', outcome: 'Skipped', completed: 0, minutes: 0 }),
    session({ id: 'empty-partial', outcome: 'Partial', completed: 0, minutes: 0 }),
    session({ id: 'cancelled', cancelled: true }),
    session({ id: 'future', date: '2026-10-09' })
  ], '2026-10', TODAY);
  assert.equal(calendar.activeDays, 0);
  assert.equal(calendar.completed, 0);
  assert.equal(calendar.partial, 0);
  assert.equal(calendar.days.find(day => day.date === '2026-10-06').sessions.length, 4);
  assert.equal(calendar.days.find(day => day.date === '2026-10-09').status, 'none');
});

test('recorded active time counts as partial work before an exercise is completed', () => {
  const calendar = calendarActivity([session({ outcome: 'In progress', completed: 0, minutes: 2, source: 'Manual' })], '2026-10');
  assert.equal(calendar.activeDays, 1);
  assert.equal(calendar.completed, 0);
  assert.equal(calendar.partial, 1);
  assert.equal(calendar.manual, 1);
});

test('calendar navigation handles leap days, month boundaries, and Monday-first columns', () => {
  const february = calendarActivity([session({ date: '2024-02-29' })], '2024-02');
  assert.equal(february.days.length, 29);
  assert.equal(february.days.at(-1).date, '2024-02-29');
  assert.equal(february.offset, 3);
  assert.equal(february.completed, 1);
  assert.equal(calendarActivity([], '2026-02').days.length, 28);
  assert.equal(calendarActivity([], '2026-11').days.length, 30);
  assert.equal(shiftMonth('2026-12', 1), '2027-01');
  assert.equal(shiftMonth('2027-01', -1), '2026-12');
  assert.throws(() => shiftMonth('2026-13', 1));
  assert.throws(() => calendarActivity([], 'not-a-month'));
});

test('each calendar includes its full month independently of recent-report date filters', () => {
  const calendar = calendarActivity([
    session({ date: '2026-08-31' }),
    session({ date: '2026-09-01' }),
    session({ date: '2026-09-30' }),
    session({ date: '2026-10-01' })
  ], '2026-09');
  assert.equal(calendar.completed, 2);
  assert.equal(calendar.activeDays, 2);
  assert.equal(calendar.days[0].completed, 1);
  assert.equal(calendar.days.at(-1).completed, 1);
});

test('store calendars and day reports retain clinic and patient boundaries', () => {
  const store = createStore();
  const calendar = store.calendar('evergreen', 'p1', '2026-10');
  assert.ok(calendar.days.flatMap(day => day.sessions).every(s => s.clinicId === 'evergreen' && s.patientId === 'p1'));
  assert.equal(calendar.days.find(day => day.date === '2026-10-06').manual, 1);
  assert.throws(() => store.calendar('coastal', 'p1', '2026-10'));
  assert.ok(store.calendar('coastal', null, '2026-10').days.flatMap(day => day.sessions).every(s => s.clinicId === 'coastal'));
  calendar.days.find(day => day.sessions.length).sessions[0].outcome = 'Changed';
  assert.ok(store.calendar('evergreen', 'p1', '2026-10').days.flatMap(day => day.sessions).every(s => s.outcome !== 'Changed'));
});

test('new and paused schedules never create false activity in a patient calendar', () => {
  const store = createStore();
  const assignment = store.assignRoutine('evergreen', { patientId: 'p6', routineId: 'r1', start: TODAY, end: '2026-10-30', days: [1, 3, 5], time: '09:00' });
  const scheduled = store.calendar('evergreen', 'p6', '2026-10');
  assert.ok(scheduled.days.some(day => day.sessions.length));
  assert.equal(scheduled.activeDays, 0);
  store.toggleAssignment('evergreen', assignment.id);
  const paused = store.calendar('evergreen', 'p6', '2026-10');
  assert.equal(paused.activeDays, 0);
  assert.ok(paused.days.every(day => day.sessions.length === 0));
});
