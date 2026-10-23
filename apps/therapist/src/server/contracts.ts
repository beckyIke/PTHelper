import { z } from 'zod';
export const uuid = z.uuid();
const text = (max: number) => z.string().trim().min(1).max(max);
export const itemSchema = z.object({
  exerciseId:text(100), name:text(100), instructions:text(1500),
  animationKey:z.string().max(100).nullable(), sets:z.number().int().min(1).max(10),
  reps:z.number().int().min(0).max(100), seconds:z.number().int().min(0).max(600),
  perSide:z.boolean(), rest:z.number().int().min(0).max(300), notes:z.string().max(500),
}).strict().refine(i => (i.reps===0) !== (i.seconds===0),'Choose repetitions or a timed hold');
export const routineSchema = z.object({
  id:uuid, expectedRevision:z.number().int().nonnegative(), publish:z.boolean(),
  snapshot:z.object({ name:text(100),items:z.array(itemSchema).min(1).max(30) }).strict(),
}).strict();
export const patientSchema = z.object({name:text(100),email:z.email().max(150)}).strict();
export const assignmentSchema = z.object({
  patientId:uuid, versionId:uuid, start:z.iso.date(), end:z.iso.date(),
  days:z.array(z.number().int().min(0).max(6)).min(1).max(7), time:z.string().regex(/^\d{2}:\d{2}$/),
  timeZone:text(100), notes:z.string().max(500),
}).strict().refine(a => a.end>=a.start && (Date.parse(a.end)-Date.parse(a.start))/86400000<=365,'Choose a range of at most one year');
const resultItem = z.object({
  outcome:z.enum(['Completed','Partial','Skipped','Not attempted']),
  completedSteps:z.number().int().min(0).max(20), activeSeconds:z.number().int().min(0).max(86400),
  pain:z.number().int().min(0).max(10).nullable(),notes:z.string().max(1500),reason:z.string().max(500),
  history:z.array(z.object({ action:text(50),reason:z.string().max(500),completedSteps:z.number().int().min(0).max(20),activeSeconds:z.number().int().min(0).max(86400) }).strict()).max(200),
}).strict();
export const resultSchema = z.object({
  id:uuid, patientId:uuid, assignmentId:uuid, versionId:uuid, occurrenceId:uuid.nullable(),
  source:z.enum(['manual','scheduled']), performedAt:z.iso.datetime({offset:true}),
  revision:z.number().int().min(1),result:z.object({items:z.array(resultItem).min(1).max(30)}).strict(),
}).strict();
export type PrescriptionItem = z.infer<typeof itemSchema>;
export type Prescription = z.infer<typeof routineSchema>['snapshot'];
export type ResultSubmission = z.infer<typeof resultSchema>;
export type Clinic = {id:string;name:string;time_zone:string};
export type Patient = {id:string;name:string;email:string;status:string};
export type Exercise = {id:string;name:string;instructions:string;body_area:string;category:string;animation_key:string|null;targets:{sets:number;reps:number;seconds:number;perSide:boolean;rest:number}};
export type Routine = {id:string;revision:number;published_version:number;snapshot:Prescription;version_id:string|null};
export type Assignment = {id:string;patient_id:string;version_id:string;status:string;revision:number;time_zone:string;notes:string;snapshot:Prescription;start_date:string;end_date:string};
export type Occurrence = {id:string;assignment_id:string;patient_id:string;local_date:string;due_at:string;cancelled:boolean};
export type Report = {id:string;patient_id:string;assignment_id:string;occurrence_id:string|null;source:string;performed_at:string;revision:number;result:ResultSubmission['result'];reviewed_at:string|null;needs_review:boolean};
