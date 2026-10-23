import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { createClient, type Session } from '@supabase/supabase-js';
import { z } from 'zod';
import { localDemo, type Principal } from './database';
import { ApiError } from './service';
import { DEMO_USERS } from './fixtures';

type WebSession={accessToken:string;refreshToken:string;created:number;seen:number;demo?:'therapist'|'patient'};
const COOKIE='pt_clinical_session';
const DEMO_KEY=randomBytes(32);
function key() {
  if(localDemo()) return DEMO_KEY;
  if(!/^[a-fA-F0-9]{64}$/.test(process.env.SESSION_ENCRYPTION_KEY??'')) throw new Error('Configure a random 256-bit SESSION_ENCRYPTION_KEY');
  return Buffer.from(process.env.SESSION_ENCRYPTION_KEY!,'hex');
}
export function seal(value:WebSession) {
  const iv=randomBytes(12),cipher=createCipheriv('aes-256-gcm',key(),iv);
  const encrypted=Buffer.concat([cipher.update(JSON.stringify(value),'utf8'),cipher.final()]);
  return Buffer.concat([iv,cipher.getAuthTag(),encrypted]).toString('base64url');
}
export function unseal(value:string):WebSession {
  try {
    const raw=Buffer.from(value,'base64url'),cipher=createDecipheriv('aes-256-gcm',key(),raw.subarray(0,12));
    cipher.setAuthTag(raw.subarray(12,28));
    const s=JSON.parse(Buffer.concat([cipher.update(raw.subarray(28)),cipher.final()]).toString('utf8')) as WebSession;
    if(!s.created||!s.seen||Date.now()-s.created>8*3600000||Date.now()-s.seen>30*60000) throw new Error();
    return s;
  }catch{throw new ApiError(401,'Sign in again');}
}
export function sessionCookie(session:WebSession|null) {
  return `${COOKIE}=${session?seal(session):''}; HttpOnly; SameSite=Strict; Path=/; Max-Age=${session?1800:0}${localDemo()?'':'; Secure'}`;
}
function cookie(req:Request) {return (req.headers.get('cookie')??'').split(';').map(x=>x.trim()).find(x=>x.startsWith(COOKIE+'='))?.slice(COOKIE.length+1);}
export function identityClient() {
  if(!process.env.SUPABASE_URL||!process.env.SUPABASE_ANON_KEY) throw new Error('Approved clinical identity provider is not configured');
  return createClient(process.env.SUPABASE_URL,process.env.SUPABASE_ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
}
async function verify(token:string):Promise<Principal> {
  const client=identityClient();
  const {data,error}=await client.auth.getUser(token);
  if(error||!data.user||!data.user.email_confirmed_at||!data.user.email) throw new ApiError(401,'Sign in again');
  // getUser validates this token with the identity server; claims are read only after that validation.
  const claims=JSON.parse(Buffer.from(token.split('.')[1],'base64url').toString('utf8'));
  if(claims.sub!==data.user.id||claims.exp*1000<=Date.now()) throw new ApiError(401,'Sign in again');
  return {id:data.user.id,email:data.user.email.toLowerCase(),aal:claims.aal==='aal2'?'aal2':'aal1'};
}
export async function authenticate(req:Request):Promise<{user:Principal;session?:WebSession}> {
  const bearer=req.headers.get('authorization');
  if(bearer?.startsWith('Bearer ')) return {user:await verify(bearer.slice(7))};
  const raw=cookie(req);if(!raw) throw new ApiError(401,'Sign in');
  const session=unseal(raw);
  if(session.demo) {
    if(!localDemo()||!isLoopback(new URL(req.url))) throw new ApiError(401,'Sign in');
    session.seen=Date.now();return {user:DEMO_USERS[session.demo],session};
  }
  const user=await verify(session.accessToken);
  session.seen=Date.now();return {user,session};
}
export function isLoopback(url:URL) {return ['127.0.0.1','localhost','[::1]'].includes(url.hostname);}
export function checkOrigin(req:Request) {
  if(['GET','HEAD','OPTIONS'].includes(req.method)) return;
  // Native API callers use a verified bearer token; web mutations require a same-origin request.
  if(req.headers.get('authorization')?.startsWith('Bearer ')) return;
  const origin=req.headers.get('origin');
  const host=req.headers.get('host');
  const expected=localDemo()&&host&&isLoopback(new URL('http://'+host))?'http://'+host:process.env.APP_ORIGIN;
  if(!origin||origin!==expected) throw new ApiError(403,'Access denied');
}
function fromSession(s:Session):WebSession {return {accessToken:s.access_token,refreshToken:s.refresh_token,created:Date.now(),seen:Date.now()};}
export async function authRoute(req:Request,parts:string[],body:unknown) {
  if(req.method!=='POST') throw new ApiError(405,'Method not allowed');
  if(parts[1]==='demo') {
    if(!localDemo()||!isLoopback(new URL(req.url))) throw new ApiError(404,'Not found');
    const {role}=z.object({role:z.enum(['therapist','patient'])}).strict().parse(body);
    return {body:{ok:true},cookie:sessionCookie({accessToken:'',refreshToken:'',created:Date.now(),seen:Date.now(),demo:role})};
  }
  if(parts[1]==='signout') {
    const raw=cookie(req);
    if(raw) {
      const current=unseal(raw);
      if(!current.demo) await identityClient().auth.admin.signOut(current.accessToken,'local');
    }
    return {body:{ok:true},cookie:sessionCookie(null)};
  }
  const client=identityClient();
  if(parts[1]==='signin') {
    const b=z.object({email:z.email(),password:z.string().min(1).max(256)}).strict().parse(body);
    const {data,error}=await client.auth.signInWithPassword(b);
    if(error||!data.session) throw new ApiError(401,'Check your sign-in details');
    return {body:{ok:true},cookie:sessionCookie(fromSession(data.session))};
  }
  const {session}=await authenticate(req);
  if(!session||session.demo) throw new ApiError(401,'Sign in');
  const {error}=await client.auth.setSession({access_token:session.accessToken,refresh_token:session.refreshToken});
  if(error) throw new ApiError(401,'Sign in again');
  if(parts[1]==='mfa'&&parts[2]==='enroll') {
    const {data:existing,error:listError}=await client.auth.mfa.listFactors();
    if(listError) throw new ApiError(401,'Sign in again');
    const verified=existing.totp.find(f=>f.status==='verified');
    if(verified) return {body:{factorId:verified.id},cookie:sessionCookie(session)};
    const {data,error}=await client.auth.mfa.enroll({factorType:'totp',friendlyName:'PTHelper therapist'});
    if(error||!data) throw new ApiError(400,'Could not enroll MFA');
    return {body:{factorId:data.id,qrCode:data.totp.qr_code,secret:data.totp.secret},cookie:sessionCookie(session)};
  }
  if(parts[1]==='mfa'&&parts[2]==='verify') {
    const b=z.object({factorId:z.uuid(),code:z.string().regex(/^\d{6}$/)}).strict().parse(body);
    const {data,error}=await client.auth.mfa.challengeAndVerify(b);
    if(error||!data) throw new ApiError(401,'Check the authentication code');
    return {body:{ok:true},cookie:sessionCookie({...fromSession(data as Session),created:session.created})};
  }
  throw new ApiError(404,'Not found');
}
