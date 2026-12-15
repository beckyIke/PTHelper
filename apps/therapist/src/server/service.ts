import { randomBytes, randomUUID } from 'node:crypto';
import { z } from 'zod';
import type { Database, Principal, Query } from './database';
import { assignmentSchema, patientSchema, routineSchema, resultSchema, uuid } from './contracts';
import { hashToken } from './fixtures';

export class ApiError extends Error { constructor(readonly status:number,message:string) {super(message);} }
const one = async (db:Query, sql:string, args:unknown[]) => (await db.query<{value:unknown}>(sql,args)).rows[0]?.value;
const validId = (id:string|undefined) => uuid.parse(id);
export class ClinicalService {
  constructor(readonly db: Database) {}
  async request(user:Principal, method:string, parts:string[], body:unknown, url:URL) {
    try {
      return await this.db.as(user, async q => {
        if (parts[0]==='me' && method==='GET') {
          return {user:{id:user.id,email:user.email,aal:user.aal},
            clinics:(await q.query('SELECT * FROM clinical.clinics ORDER BY name')).rows};
        }
        if (parts[0]==='invitations' && parts[1]==='accept' && method==='POST') {
          const {token}=z.object({token:z.string().min(40).max(100)}).strict().parse(body);
          return one(q,'SELECT clinical.accept_invitation($1) AS value',[hashToken(token)]);
        }
        if(parts[0]!=='clinics') throw new ApiError(404,'Not found');
        const c=validId(parts[1]);
        const scope=(await q.query('SELECT id FROM clinical.clinics WHERE id=$1',[c])).rows;
        if (!scope.length) throw new ApiError(403,'Access denied');
        const resource=parts[2];
        if(method==='GET') await q.query('SELECT clinical.audit_read($1,$2)',[c,resource]);
        if (resource==='patients') {
          if(method==='GET') return {patients:(await q.query('SELECT id,name,email,status FROM clinical.patients WHERE clinic_id=$1 ORDER BY name',[c])).rows};
          if(method==='POST' && parts.length===3) {
            const input=patientSchema.parse(body), p=randomUUID();
            await q.query('SELECT clinical.create_patient($1,$2,$3,$4)',[c,p,input.name,input.email]);
            return {id:p};
          }
          const p=validId(parts[3]);
          if(parts[4]==='invitation' && method==='POST') {
            const token=randomBytes(32).toString('base64url'), id=randomUUID();
            await q.query('SELECT clinical.invite($1,$2,$3,$4)',[c,p,id,hashToken(token)]);
            // Delivery requires an approved vendor. Returned once for the local synthetic walkthrough.
            return {id,token,expiresInHours:48};
          }
          if(parts[4]==='invitation' && method==='DELETE') {
            await q.query('SELECT clinical.revoke_invitation($1,$2)',[c,p]);return {ok:true};
          }
        }
        if(resource==='exercises') {
          if(method==='GET') return {exercises:(await q.query('SELECT * FROM clinical.exercise_definitions WHERE clinic_id IS NULL OR clinic_id=$1 ORDER BY name',[c])).rows};
          if(method==='POST') {
            const x=z.object({name:z.string().trim().min(1).max(100),instructions:z.string().trim().min(1).max(1500),bodyArea:z.string().min(1).max(50),category:z.string().min(1).max(50)}).strict().parse(body);
            const id=randomUUID();await q.query('SELECT clinical.add_exercise($1,$2,$3,$4,$5,$6,$7)',[c,id,x.name,x.instructions,x.bodyArea,x.category,JSON.stringify({sets:3,reps:10,seconds:0,perSide:false,rest:10})]);return {id};
          }
        }
        if(resource==='routines') {
          if(method==='GET') return {routines:(await q.query(`SELECT t.*,v.id AS version_id FROM clinical.routine_templates t
            LEFT JOIN clinical.routine_versions v ON v.template_id=t.id AND v.version=t.published_version WHERE t.clinic_id=$1 ORDER BY t.snapshot->>'name'`,[c])).rows};
          if(method==='POST') {
            const r=routineSchema.parse(body);
            // Snapshot authoritative definitions, rather than trusting a browser's demonstration or instructions.
            for(const item of r.snapshot.items) {
              const exercise=(await q.query<{name:string;instructions:string;animation_key:string|null}>('SELECT name,instructions,animation_key FROM clinical.exercise_definitions WHERE id=$1 AND (clinic_id IS NULL OR clinic_id=$2)',[item.exerciseId,c])).rows[0];
              if(!exercise) throw new ApiError(403,'Access denied');
              item.name=exercise.name;item.instructions=exercise.instructions;item.animationKey=exercise.animation_key;
            }
            return one(q,'SELECT clinical.save_routine($1,$2,$3,$4,$5) AS value',[c,r.id,r.expectedRevision,JSON.stringify(r.snapshot),r.publish]);
          }
        }
        if(resource==='assignments') {
          if(method==='GET') return {assignments:(await q.query(`SELECT a.*,v.snapshot FROM clinical.assignments a JOIN clinical.routine_versions v ON a.version_id=v.id WHERE a.clinic_id=$1 ORDER BY a.created_at DESC`,[c])).rows};
          if(method==='POST') {
            const a=assignmentSchema.parse(body),id=randomUUID();
            await q.query('SELECT clinical.assign($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)',[c,a.patientId,id,a.versionId,a.start,a.end,[...new Set(a.days)],a.time,a.timeZone,a.notes]);return {id};
          }
          if(method==='PATCH') {
            const a=z.object({expectedRevision:z.number().int().positive(),status:z.enum(['active','paused','ended'])}).strict().parse(body);
            await q.query('SELECT clinical.assignment_status($1,$2,$3,$4)',[c,validId(parts[3]),a.expectedRevision,a.status]);return {ok:true};
          }
        }
        if(resource==='occurrences' && method==='GET') return {occurrences:(await q.query('SELECT * FROM clinical.occurrences WHERE clinic_id=$1 ORDER BY due_at',[c])).rows};
        if(resource==='results') {
          if(method==='GET') return {results:(await q.query('SELECT * FROM clinical.workout_sessions WHERE clinic_id=$1 ORDER BY performed_at DESC',[c])).rows};
          if(method==='POST' && parts.length===3) {
            const r=resultSchema.parse(body);
            if(Date.parse(r.performedAt)>Date.now()+5*60000) throw new ApiError(400,'Performed time is in the future');
            return one(q,'SELECT clinical.submit_result($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) AS value',
              [c,r.patientId,r.assignmentId,r.id,r.versionId,r.occurrenceId,r.source,r.performedAt,r.revision,JSON.stringify(r.result)]);
          }
          if(method==='POST' && parts[4]==='review') {
            await q.query('SELECT clinical.review_result($1,$2)',[c,validId(parts[3])]);return {ok:true};
          }
        }
        if(resource==='sync' && method==='GET') {
          const p=validId(url.searchParams.get('patientId')??undefined);
          const permitted=(await q.query<{allowed:boolean}>('SELECT clinical.owns_patient($1,$2) AS allowed',[c,p])).rows[0]?.allowed;
          if(!permitted) throw new ApiError(403,'Access denied');
          // A consistent full snapshot is the first protocol version; the cursor enables later incremental delivery.
          const cursor=(await q.query<{cursor:string}>('SELECT coalesce(max(cursor),0)::text AS cursor FROM clinical.sync_changes WHERE clinic_id=$1 AND patient_id=$2',[c,p])).rows[0].cursor;
          return {cursor,patientId:p,clinicId:c,
            assignments:(await q.query(`SELECT a.*,v.snapshot FROM clinical.assignments a JOIN clinical.routine_versions v ON a.version_id=v.id WHERE a.clinic_id=$1 AND a.patient_id=$2`,[c,p])).rows,
            occurrences:(await q.query('SELECT * FROM clinical.occurrences WHERE clinic_id=$1 AND patient_id=$2',[c,p])).rows,
            results:(await q.query('SELECT * FROM clinical.workout_sessions WHERE clinic_id=$1 AND patient_id=$2',[c,p])).rows,
            serverTime:new Date().toISOString()};
        }
        if(resource==='audit' && method==='GET') return {events:(await q.query('SELECT * FROM clinical.audit_events WHERE clinic_id=$1 ORDER BY id DESC LIMIT 100',[c])).rows};
        throw new ApiError(404,'Not found');
      });
    } catch(error) {
      const e=error as {code?:string};
      if(e.code==='42501'||error instanceof ApiError && error.status===403) {
        // A denial log survives the failed operation. If audit persistence fails the request still fails.
        await this.db.as(user,async q=>{await q.query('SELECT clinical.audit_denial()');});
        throw new ApiError(403,'Access denied');
      }
      if(e.code==='40001'||e.code==='23505') throw new ApiError(409,'This record changed or already exists. Refresh and review it.');
      if(error instanceof z.ZodError || ['22023','23514','22007','22008'].includes(e.code??'')) throw new ApiError(400,'Check the supplied values');
      throw error;
    }
  }
}
