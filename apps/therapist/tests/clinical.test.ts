import { before, after, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import { EmbeddedDatabase, type Principal } from '../src/server/database';
import { ClinicalService, ApiError } from '../src/server/service';
import { DEMO_USERS, IDS, seedDemo, hashToken } from '../src/server/fixtures';
import type { PrescriptionItem } from '../src/server/contracts';

const engine=new PGlite(),db=new EmbeddedDatabase(engine),service=new ClinicalService(db);
const therapist=DEMO_USERS.therapist,patient=DEMO_USERS.patient;
const blair:Principal={id:IDS.blair,email:'blair@example.com',aal:'aal2'};
const admin:Principal={id:IDS.admin,email:'admin@example.com',aal:'aal2'};
const call=(user:Principal,method:string,endpoint:string,body?:unknown)=>service.request(user,method,endpoint.split('/'),body,new URL('http://localhost/api/'+endpoint));
const clinic=(resource:string,c=IDS.evergreen)=>`clinics/${c}/${resource}`;
const item:PrescriptionItem={exerciseId:'quad-sets',name:'Quad Sets',instructions:'Server replaces these instructions',animationKey:'quad-sets',sets:3,reps:0,seconds:5,perSide:false,rest:10,notes:''};
let p:string,token:string,routineId:string,version:string,assignment:string;
const date=new Date().toISOString().slice(0,10);
const payload=(id=randomUUID())=>({id,patientId:p,assignmentId:assignment,versionId:version,occurrenceId:null,source:'manual',performedAt:date+'T12:00:00Z',revision:1,
  result:{items:[{outcome:'Completed',completedSteps:3,activeSeconds:15,pain:null,notes:'',reason:'',history:[]}]}});
before(async()=>{try{await engine.exec(await readFile('../../db/migrations/001_clinical.sql','utf8'));await seedDemo(engine);}catch(e){const x=e as {message:string;position:string};throw new Error(x.message+' at SQL position '+x.position);}});
after(async()=>{await engine.close();});
test('therapist creates a patient; another care team and administrator cannot read it',async()=>{
  const created=await call(therapist,'POST',clinic('patients'),{name:'Cameron Demo',email:'cameron@example.com'}) as {id:string};p=created.id;
  assert.equal((await call(therapist,'GET',clinic('patients')) as {patients:unknown[]}).patients.length,1);
  assert.equal((await call(blair,'GET',clinic('patients')) as {patients:unknown[]}).patients.length,0);
  assert.equal((await call(admin,'GET',clinic('patients')) as {patients:unknown[]}).patients.length,0);
  assert.equal((await call(therapist,'GET',clinic('patients',IDS.coastal)) as {patients:unknown[]}).patients.length,0);
});
test('staff access requires MFA even with an active membership',async()=>{
  await assert.rejects(call({...therapist,aal:'aal1'},'POST',clinic('patients'),{name:'Blocked',email:'blocked@example.com'}),e=>e instanceof ApiError&&e.status===403);
});
test('invitation cannot be accepted by a wrong identity and creates no implicit enrollment',async()=>{
  const invite=await call(therapist,'POST',clinic(`patients/${p}/invitation`),{}) as {token:string};token=invite.token;
  const wrong={id:IDS.wrongPatient,email:'other@example.com',aal:'aal1' as const};
  await assert.rejects(call(wrong,'POST','invitations/accept',{token}),e=>e instanceof ApiError&&e.status===403);
  assert.equal((await engine.query<{user_id:string}>('SELECT user_id FROM clinical.patients WHERE id=$1',[p])).rows[0].user_id,null);
});
test('resend invalidates old tokens; revoked and expired invitations fail',async()=>{
  const old=token;token=(await call(therapist,'POST',clinic(`patients/${p}/invitation`),{}) as {token:string}).token;
  await assert.rejects(call(patient,'POST','invitations/accept',{token:old}));
  await call(therapist,'DELETE',clinic(`patients/${p}/invitation`),{});
  await assert.rejects(call(patient,'POST','invitations/accept',{token}));
  token=(await call(therapist,'POST',clinic(`patients/${p}/invitation`),{}) as {token:string}).token;
  await engine.query("UPDATE clinical.invitations SET expires_at=now()-interval '1 second' WHERE token_hash=$1",[hashToken(token)]);
  await assert.rejects(call(patient,'POST','invitations/accept',{token}));
  token=(await call(therapist,'POST',clinic(`patients/${p}/invitation`),{}) as {token:string}).token;
});
test('verified intended patient can accept exactly once',async()=>{
  const accepted=await call(patient,'POST','invitations/accept',{token}) as {patientId:string};assert.equal(accepted.patientId,p);
  await assert.rejects(call(patient,'POST','invitations/accept',{token}));
});
test('publishing snapshots server definitions and prevents stale concurrent edits',async()=>{
  routineId=randomUUID();
  const r=await call(therapist,'POST',clinic('routines'),{id:routineId,expectedRevision:0,publish:true,snapshot:{name:'Demo knee routine',items:[item]}}) as {versionId:string};version=r.versionId;
  const stored=(await engine.query<{snapshot:{items:PrescriptionItem[]}}>('SELECT snapshot FROM clinical.routine_versions WHERE id=$1',[version])).rows[0];
  assert.notEqual(stored.snapshot.items[0].instructions,item.instructions);
  await assert.rejects(call(therapist,'POST',clinic('routines'),{id:routineId,expectedRevision:0,publish:true,snapshot:{name:'Stale',items:[item]}}),e=>e instanceof ApiError&&e.status===409);
});
test('assignment rejects cross-clinic patient/version references and patient prescription writes',async()=>{
  const input={patientId:p,versionId:version,start:date,end:date,days:[0,1,2,3,4,5,6],time:'09:00',timeZone:'America/Los_Angeles',notes:''};
  await assert.rejects(call(therapist,'POST',clinic('assignments',IDS.coastal),input));
  await assert.rejects(call(patient,'POST',clinic('assignments'),input));
  const result=await call(therapist,'POST',clinic('assignments'),input) as {id:string};assignment=result.id;
});
test('editing published template preserves assigned version and prescription',async()=>{
  await call(therapist,'POST',clinic('routines'),{id:routineId,expectedRevision:1,publish:true,snapshot:{name:'New prescription',items:[{...item,sets:4}]}});
  const a=(await call(therapist,'GET',clinic('assignments')) as {assignments:{version_id:string;snapshot:{items:PrescriptionItem[]}}[]}).assignments[0];
  assert.equal(a.version_id,version);assert.equal(a.snapshot.items[0].sets,3);
});
test('manual completion fulfills one occurrence; retries do not inflate results; extra runs stay manual',async()=>{
  const body=payload();const first=await call(patient,'POST',clinic('results'),body) as {occurrenceId:string};assert.ok(first.occurrenceId);
  const retry=await call(patient,'POST',clinic('results'),body) as {duplicate:boolean};assert.equal(retry.duplicate,true);
  const extra=await call(patient,'POST',clinic('results'),payload()) as {occurrenceId:string|null};assert.equal(extra.occurrenceId,null);
  const results=(await call(therapist,'GET',clinic('results')) as {results:unknown[]}).results;assert.equal(results.length,2);
});
test('a second device cannot fulfill an already completed occurrence',async()=>{
  const o=(await engine.query<{id:string}>('SELECT id FROM clinical.occurrences WHERE assignment_id=$1',[assignment])).rows[0].id;
  await assert.rejects(call(patient,'POST',clinic('results'),{...payload(),occurrenceId:o,source:'scheduled'}),e=>e instanceof ApiError&&e.status===409);
});
test('report revisions retain originals and distinguish untouched pain from reported zero',async()=>{
  const body=payload();await call(patient,'POST',clinic('results'),body);
  const corrected={...body,revision:2,result:{items:[{...body.result.items[0],pain:0}]}};await call(patient,'POST',clinic('results'),corrected);
  await assert.rejects(call(patient,'POST',clinic('results'),{...corrected,revision:1}),e=>e instanceof ApiError&&e.status===409);
  const rows=(await engine.query<{result:{items:{pain:number|null}[]}}>('SELECT result FROM clinical.result_revisions WHERE session_id=$1 ORDER BY revision',[body.id])).rows;
  assert.equal(rows.length,2);assert.equal(rows[0].result.items[0].pain,null);assert.equal(rows[1].result.items[0].pain,0);
});
test('submitted work cannot exceed prescribed sets or claim completion with missing sets',async()=>{
  const r=payload();r.result.items[0].completedSteps=4;await assert.rejects(call(patient,'POST',clinic('results'),r));
  r.result.items[0].completedSteps=2;await assert.rejects(call(patient,'POST',clinic('results'),r));
});
test('patient sync is scoped; former memberships lose access immediately',async()=>{
  const sync=await call(patient,'GET',clinic(`sync?patientId=${p}`).split('?')[0],undefined).catch(()=>null);
  assert.equal(sync,null); // missing patient scope is rejected
  const actual=await service.request(patient,'GET',clinic('sync').split('/'),undefined,new URL(`http://localhost/api/${clinic('sync')}?patientId=${p}`)) as {patientId:string;assignments:unknown[];cursor:string};
  assert.equal(actual.patientId,p);assert.equal(actual.assignments.length,1);assert.ok(Number(actual.cursor)>0);
  await engine.query('UPDATE clinical.memberships SET active=false WHERE clinic_id=$1 AND user_id=$2',[IDS.evergreen,IDS.alex]);
  await assert.rejects(call(therapist,'GET',clinic('patients')),e=>e instanceof ApiError&&e.status===403);
  await engine.query('UPDATE clinical.memberships SET active=true WHERE clinic_id=$1 AND user_id=$2',[IDS.evergreen,IDS.alex]);
});
test('runtime role cannot change patient links, prescriptions, audit records, or read raw invitation hashes',async()=>{
  for(const sql of ["UPDATE clinical.patients SET user_id=NULL",'DELETE FROM clinical.audit_events',"UPDATE clinical.routine_versions SET snapshot='{}'",'SELECT * FROM clinical.invitations']) await assert.rejects(db.as(therapist,q=>q.query(sql)));
  const before=(await engine.query<{count:number}>('SELECT count(*)::int FROM clinical.audit_events')).rows[0].count;
  await call(therapist,'GET',clinic('patients'));
  const after=(await engine.query<{count:number}>('SELECT count(*)::int FROM clinical.audit_events')).rows[0].count;assert.ok(after>before);
});
test('audit failure rolls back protected writes',async()=>{
  await engine.exec("CREATE FUNCTION clinical.fail_audit() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'audit unavailable'; END $$; CREATE TRIGGER audit_failure BEFORE INSERT ON clinical.audit_events FOR EACH ROW EXECUTE FUNCTION clinical.fail_audit();");
  await assert.rejects(call(therapist,'POST',clinic('patients'),{name:'Rollback',email:'rollback@example.com'}));
  assert.equal((await engine.query("SELECT 1 FROM clinical.patients WHERE email='rollback@example.com'")).rows.length,0);
  await engine.exec('DROP TRIGGER audit_failure ON clinical.audit_events');
});
test('assignment schedule preserves local due time across daylight saving',async()=>{
  const a=await call(therapist,'POST',clinic('assignments'),{patientId:p,versionId:version,start:'2026-10-31',end:'2026-11-02',days:[0,1,2,3,4,5,6],time:'09:00',timeZone:'America/Los_Angeles',notes:''}) as {id:string};
  const rows=(await engine.query<{due:string}>('SELECT due_at::text AS due FROM clinical.occurrences WHERE assignment_id=$1 ORDER BY local_date',[a.id])).rows;
  assert.match(rows[0].due,/16:00:00/);assert.match(rows[1].due,/17:00:00/);
});
test('paused offline completion retains old version and is flagged for review',async()=>{
  await call(therapist,'PATCH',clinic(`assignments/${assignment}`),{expectedRevision:1,status:'paused'});
  const body=payload();await call(patient,'POST',clinic('results'),body);
  const r=(await engine.query<{needs_review:boolean;version_id:string}>('SELECT needs_review,version_id FROM clinical.workout_sessions WHERE id=$1',[body.id])).rows[0];
  assert.equal(r.needs_review,true);assert.equal(r.version_id,version);
});
