import { Pool } from 'pg';
import { readFile, readdir } from 'node:fs/promises';
import path from 'node:path';
const pool = new Pool({ connectionString: process.env.MIGRATION_DATABASE_URL,
  ssl: process.env.DATABASE_SSL === 'disable' ? false : { rejectUnauthorized: true } });
if (!process.env.MIGRATION_DATABASE_URL) throw new Error('Set MIGRATION_DATABASE_URL to a separate migration-owner login');
const client = await pool.connect();
try {
  await client.query('BEGIN');
  await client.query('CREATE TABLE IF NOT EXISTS public.clinical_migrations(name text PRIMARY KEY)');
  await client.query('LOCK TABLE public.clinical_migrations IN EXCLUSIVE MODE');
  const directory = path.resolve('../../db/migrations');
  for (const name of (await readdir(directory)).filter(n => n.endsWith('.sql')).sort()) {
    if ((await client.query('SELECT 1 FROM public.clinical_migrations WHERE name=$1',[name])).rowCount) continue;
    await client.query(await readFile(path.join(directory,name),'utf8'));
    await client.query('INSERT INTO public.clinical_migrations VALUES($1)',[name]);
  }
  await client.query('COMMIT');
  process.stdout.write('Clinical migrations applied.\n');
} catch (error) { await client.query('ROLLBACK'); throw error; }
finally { client.release(); await pool.end(); }
