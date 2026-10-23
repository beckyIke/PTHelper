import type { PGlite } from '@electric-sql/pglite';
import type { Principal } from './database';
import { createHash } from 'node:crypto';
export const IDS = {
  evergreen: '10000000-0000-4000-8000-000000000001', coastal: '10000000-0000-4000-8000-000000000002',
  alex: '20000000-0000-4000-8000-000000000001', blair: '20000000-0000-4000-8000-000000000002',
  admin: '20000000-0000-4000-8000-000000000003', patient: '20000000-0000-4000-8000-000000000004',
  wrongPatient: '20000000-0000-4000-8000-000000000005',
};
export const DEMO_USERS: Record<string, Principal> = {
  therapist: { id:IDS.alex,email:'alex@example.com',aal:'aal2' },
  patient: { id:IDS.patient,email:'cameron@example.com',aal:'aal1' },
};
export const hashToken = (token: string) => createHash('sha256').update(token).digest('hex');
export const EXERCISES = [
  ['quad-sets','Quad Sets','Tighten the thigh with the leg straight. Hold, then relax.','Knee','Strength',0,5],
  ['straight-leg-raises','Straight Leg Raises','Lie on your back, bend one knee, and lift the straight leg slowly.','Knee','Strength',10,0],
  ['clamshells','Clamshells','Lie on your side with knees bent. Keep feet together and open the top knee.','Hip','Strength',10,0],
  ['glute-bridges','Glute Bridges','Lie on your back with knees bent. Raise your hips while keeping your back comfortable.','Hip','Strength',10,0],
  ['bird-dog','Bird Dog','On hands and knees, extend the opposite arm and leg while keeping your trunk steady.','Core','Stability',10,0],
  ['dead-bug','Dead Bug','Lie on your back. Extend opposite arm and leg slowly while keeping your back supported.','Core','Stability',10,0],
  ['heel-raises','Heel Raises','Stand with support, raise both heels, and lower slowly.','Ankle','Strength',10,0],
  ['shoulder-pendulum','Shoulder Pendulum','Lean forward with support. Relax the arm and let it swing gently.','Shoulder','Mobility',0,30],
  ['shoulder-rows','Shoulder Rows','Pull a resistance band back while keeping your shoulders relaxed.','Shoulder','Strength',10,0],
] as const;
export async function seedCatalog(db: PGlite) {
  for (const [id,name,instructions,area,category,reps,seconds] of EXERCISES) await db.query(
    'INSERT INTO clinical.exercise_definitions(id,name,instructions,body_area,category,animation_key,targets) VALUES($1,$2,$3,$4,$5,$1,$6)',
    [id,name,instructions,area,category,JSON.stringify({sets:3,reps,seconds,perSide:false,rest:10})]);
}
export async function seedDemo(db: PGlite) {
  await db.query('INSERT INTO clinical.clinics(id,name,time_zone) VALUES($1,$2,$3),($4,$5,$3)',
    [IDS.evergreen,'Evergreen Physical Therapy','America/Los_Angeles',IDS.coastal,'Coastal Movement Clinic']);
  await db.query("INSERT INTO clinical.memberships(clinic_id,user_id,role) VALUES($1,$2,'therapist'),($3,$2,'therapist'),($1,$4,'therapist'),($1,$5,'administrator')",[IDS.evergreen,IDS.alex,IDS.coastal,IDS.blair,IDS.admin]);
  await seedCatalog(db);
}
