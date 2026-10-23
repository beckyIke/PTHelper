import { PGlite } from '@electric-sql/pglite';
import { Pool, PoolClient } from 'pg';
import { readFile, mkdir } from 'node:fs/promises';
import path from 'node:path';

export type Principal = { id: string; email: string; aal: 'aal1' | 'aal2' };
export interface Query { query<T = Record<string, unknown>>(sql: string, params?: unknown[]): Promise<{ rows: T[] }> }
export interface Database {
  as<T>(user: Principal, work: (query: Query) => Promise<T>): Promise<T>;
}
const migrationDirectory = path.resolve(process.cwd(), '../../db/migrations');
export class EmbeddedDatabase implements Database {
  constructor(readonly engine: PGlite) {}
  async as<T>(user: Principal, work: (query: Query) => Promise<T>): Promise<T> {
    return this.engine.transaction(async tx => {
      await tx.exec('SET LOCAL ROLE pt_api');
      await tx.query("SELECT set_config('clinical.actor',$1,true),set_config('clinical.email',$2,true),set_config('clinical.aal',$3,true)", [user.id,user.email,user.aal]);
      return work(tx as unknown as Query);
    });
  }
}
export class PostgresDatabase implements Database {
  constructor(readonly pool: Pool) {}
  async as<T>(user: Principal, work: (query: Query) => Promise<T>): Promise<T> {
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN ISOLATION LEVEL REPEATABLE READ');
      const roles = await client.query('SELECT rolsuper,rolbypassrls FROM pg_roles WHERE rolname=current_user');
      if (roles.rows[0]?.rolsuper || roles.rows[0]?.rolbypassrls) throw new Error('Runtime database login must not bypass RLS');
      await client.query('SET LOCAL ROLE pt_api');
      await client.query("SELECT set_config('clinical.actor',$1,true),set_config('clinical.email',$2,true),set_config('clinical.aal',$3,true)", [user.id,user.email,user.aal]);
      const result = await work(client as PoolClient as Query);
      await client.query('COMMIT');
      return result;
    } catch (error) { await client.query('ROLLBACK'); throw error; }
    finally { client.release(); }
  }
}
declare global { var clinicalDatabase: Promise<Database> | undefined }
export function localDemo() { return process.env.CLINICAL_LOCAL_DEMO === '1' && process.env.NODE_ENV !== 'production'; }
export async function database(): Promise<Database> {
  if (!global.clinicalDatabase) global.clinicalDatabase = (async () => {
    if (localDemo()) {
      await mkdir(path.resolve('.local'),{recursive:true});
      const db = new PGlite(path.resolve('.local/clinical-v1'));
      const result = await db.query("SELECT to_regclass('clinical.clinics') AS name");
      if (!(result.rows[0] as {name: string}).name) {
        // Explicit local-only bootstrap; production migration is a separate command.
        const { seedDemo } = await import('./fixtures');
        const sql=await readFile(path.join(migrationDirectory,'001_clinical.sql'),'utf8');
        await db.transaction(async tx=>{await tx.exec(sql);await seedDemo(tx as unknown as PGlite);});
      }
      return new EmbeddedDatabase(db);
    }
    if (!process.env.DATABASE_URL) throw new Error('Clinical database is not configured');
    return new PostgresDatabase(new Pool({ connectionString: process.env.DATABASE_URL, max: 10,
      ssl: process.env.DATABASE_SSL === 'disable' ? false : { rejectUnauthorized: true } }));
  })();
  try{return await global.clinicalDatabase;}catch(error){global.clinicalDatabase=undefined;throw error;}
}
