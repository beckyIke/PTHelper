const test = require('node:test');
const assert = require('node:assert/strict');
const { createStore } = require('../model.js');

const entry = (kind, overrides = {}) => ({ kind, name: kind === 'area' ? 'Wrist & hand' : 'Balance', visibility: 'private', ...overrides });
const exercise = overrides => ({ name: 'Example movement', instructions: 'Fictional instructions.', ...overrides });

test('existing body areas and categories are public and preserve built-in exercise references', () => {
  const store = createStore();
  for (const kind of ['area', 'category']) {
    const terms = store.taxonomy('evergreen', kind);
    assert.ok(terms.every(t => t.builtIn && t.visibility === 'public'));
    assert.deepEqual(terms, store.taxonomy('coastal', kind, 'another-therapist'));
    for (const ex of store.exercises('evergreen')) {
      assert.equal(terms.find(t => t.id === ex[`${kind}Id`]).name, ex[kind]);
    }
  }
});

test('private entries are available only to their creator within the originating clinic', () => {
  const store = createStore();
  for (const kind of ['area', 'category']) {
    const term = store.addTaxonomy('evergreen', entry(kind));
    assert.ok(store.taxonomy('evergreen', kind).some(t => t.id === term.id));
    assert.ok(!store.taxonomy('evergreen', kind, 'another-therapist').some(t => t.id === term.id));
    assert.ok(!store.taxonomy('coastal', kind).some(t => t.id === term.id));
    assert.throws(() => store.get('taxonomy', 'evergreen', term.id));
    assert.throws(() => store.list('taxonomy', 'evergreen'));
  }
});

test('public labels are usable across clinics without sharing their exercises or demonstrations', () => {
  const store = createStore();
  const area = store.addTaxonomy('evergreen', entry('area', { visibility: 'public' }));
  const category = store.addTaxonomy('evergreen', entry('category', { visibility: 'public' }));
  const data = exercise({ areaId: area.id, categoryId: category.id, media: { url: 'blob:example', kind: 'image' } });
  const original = store.addExercise('evergreen', data);
  const other = store.addExercise('coastal', data, 'another-therapist');
  assert.equal(other.area, area.name);
  assert.equal(other.category, category.name);
  assert.ok(store.taxonomy('coastal', 'area', 'another-therapist').some(t => t.id === area.id));
  assert.ok(!store.exercises('coastal').some(ex => ex.id === original.id));
  assert.throws(() => store.exercise('coastal', original.id));
});

test('exercise creation rejects hidden, nonexistent, and incorrectly typed labels', () => {
  const store = createStore();
  const area = store.addTaxonomy('evergreen', entry('area'));
  assert.throws(() => store.addExercise('coastal', exercise({ areaId: area.id })));
  assert.throws(() => store.addExercise('evergreen', exercise({ areaId: area.id }), 'another-therapist'));
  assert.throws(() => store.addExercise('evergreen', exercise({ categoryId: area.id })));
  assert.throws(() => store.addExercise('evergreen', exercise({ areaId: 'missing' })));
  assert.throws(() => store.addExercise('evergreen', exercise({ area: 'Unknown area' })));
  assert.equal(store.addExercise('evergreen', exercise({ areaId: area.id })).areaId, area.id);
});

test('private labels are concealed when another therapist views a clinic exercise', () => {
  const store = createStore();
  const area = store.addTaxonomy('evergreen', entry('area'));
  const category = store.addTaxonomy('evergreen', entry('category'));
  const ex = store.addExercise('evergreen', exercise({ areaId: area.id, categoryId: category.id }));
  const shared = store.exercise('evergreen', ex.id, 'another-therapist');
  assert.equal(shared.area, 'Private body area');
  assert.equal(shared.category, 'Private category');
  assert.equal(shared.areaId, null);
  assert.equal(shared.categoryId, null);
  assert.equal(store.exercises('evergreen', 'another-therapist').find(e => e.id === ex.id).areaId, null);
  assert.throws(() => store.get('exercises', 'evergreen', ex.id));
  assert.equal(store.exercise('evergreen', ex.id).areaId, area.id);
  assert.ok(!JSON.stringify(store.list('audit', 'evergreen')).includes(area.name));
});

test('changing visibility updates cross-clinic access without deleting exercises or their references', () => {
  const store = createStore();
  const area = store.addTaxonomy('evergreen', entry('area'));
  store.setTaxonomyVisibility('evergreen', area.id, 'public');
  const ex = store.addExercise('coastal', exercise({ areaId: area.id }));
  assert.equal(store.exercise('coastal', ex.id).area, area.name);
  store.setTaxonomyVisibility('evergreen', area.id, 'private');
  assert.ok(!store.taxonomy('coastal', 'area').some(t => t.id === area.id));
  assert.equal(store.exercise('coastal', ex.id).area, 'Private body area');
  assert.throws(() => store.addExercise('coastal', exercise({ areaId: area.id })));
  store.setTaxonomyVisibility('evergreen', area.id, 'public');
  assert.equal(store.exercise('coastal', ex.id).areaId, area.id);
  assert.equal(store.exercise('coastal', ex.id).area, area.name);
});

test('only creators in the originating clinic can change custom label visibility', () => {
  const store = createStore();
  const term = store.addTaxonomy('evergreen', entry('category', { visibility: 'public' }));
  assert.throws(() => store.setTaxonomyVisibility('evergreen', term.id, 'private', 'another-therapist'));
  assert.throws(() => store.setTaxonomyVisibility('coastal', term.id, 'private'));
  assert.throws(() => store.setTaxonomyVisibility('evergreen', 'area-knee', 'private'));
  assert.throws(() => store.setTaxonomyVisibility('evergreen', term.id, 'invalid'));
  assert.equal(store.taxonomy('coastal', 'category').find(t => t.id === term.id).visibility, 'public');
});

test('names are normalized and duplicates are rejected without revealing another therapist’s private entries', () => {
  const store = createStore();
  const term = store.addTaxonomy('evergreen', entry('area', { name: '  Wrist   & hand  ' }));
  assert.equal(term.name, 'Wrist & hand');
  assert.throws(() => store.addTaxonomy('evergreen', entry('area', { name: 'WRIST & HAND' })));
  assert.throws(() => store.addTaxonomy('coastal', entry('area', { name: ' knee ' })));
  const other = store.addTaxonomy('evergreen', entry('area', { name: 'Wrist & hand' }), 'another-therapist');
  assert.notEqual(other.id, term.id);
  // Public entries can coexist with someone else's hidden private label.
  store.setTaxonomyVisibility('evergreen', other.id, 'public', 'another-therapist');
  assert.equal(store.setTaxonomyVisibility('evergreen', term.id, 'private').visibility, 'private');
  assert.throws(() => store.setTaxonomyVisibility('evergreen', term.id, 'public'));
});

test('invalid entries do not change the library or activity log', () => {
  const store = createStore();
  const before = store.taxonomy('evergreen', 'area');
  for (const change of [{ name: '   ' }, { name: 'x'.repeat(41) }, { kind: 'invalid' }, { visibility: 'clinic' }]) {
    assert.throws(() => store.addTaxonomy('evergreen', entry('area', change)));
  }
  assert.throws(() => store.addTaxonomy('unknown', entry('area')));
  assert.deepEqual(store.taxonomy('evergreen', 'area'), before);
  assert.equal(store.list('audit', 'evergreen').length, 0);
});

test('taxonomy results are defensive copies and resetting clears all custom entries', () => {
  const store = createStore();
  const term = store.addTaxonomy('evergreen', entry('area'));
  term.visibility = 'public';
  store.taxonomy('evergreen', 'area').find(t => t.id === term.id).visibility = 'public';
  assert.ok(!store.taxonomy('coastal', 'area').some(t => t.id === term.id));
  store.addTaxonomy('coastal', entry('category', { visibility: 'public' }));
  store.reset();
  for (const kind of ['area', 'category']) {
    assert.deepEqual(store.taxonomy('evergreen', kind), createStore().taxonomy('evergreen', kind));
  }
});
