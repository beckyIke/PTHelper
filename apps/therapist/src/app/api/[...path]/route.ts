import { NextResponse } from 'next/server';
import { z } from 'zod';
import { authenticate, authRoute, checkOrigin, sessionCookie } from '@/server/auth';
import { database, localDemo } from '@/server/database';
import { ApiError, ClinicalService } from '@/server/service';

export const dynamic='force-dynamic';
export const runtime='nodejs';
const headers={'Cache-Control':'no-store, private','Pragma':'no-cache','Vary':'Cookie, Authorization'};
async function readBody(req:Request) {
  if(!req.body) return {};
  if(!req.headers.get('content-type')?.startsWith('application/json')) throw new ApiError(415,'Use JSON');
  const reader=req.body.getReader();let bytes=0;const chunks:Uint8Array[]=[];
  while(true) {const {done,value}=await reader.read();if(done)break;bytes+=value.length;if(bytes>128*1024){await reader.cancel();throw new ApiError(413,'Request too large');}chunks.push(value);}
  try{return JSON.parse(Buffer.concat(chunks).toString('utf8'));}catch{throw new ApiError(400,'Invalid JSON');}
}
async function handle(req:Request,{params}:{params:Promise<{path:string[]}>}) {
  try {
    const {path}=await params;
    if(path[0]==='configuration'&&req.method==='GET') return NextResponse.json({localDemo:localDemo()},{headers});
    checkOrigin(req);
    const body=req.method==='GET'?undefined:await readBody(req);
    if(path[0]==='auth') {
      const result=await authRoute(req,path,body);
      return NextResponse.json(result.body,{headers:{...headers,'Set-Cookie':result.cookie}});
    }
    const {user,session}=await authenticate(req);
    const result=await new ClinicalService(await database()).request(user,req.method,path,body,new URL(req.url));
    return NextResponse.json(result,{headers:{...headers,...(session?{'Set-Cookie':sessionCookie(session)}:{})}});
  }catch(error) {
    if(localDemo()&&!(error instanceof ApiError)) console.error('Local clinical initialization:',(error as Error).message);
    const e=error instanceof ApiError?error:error instanceof z.ZodError?new ApiError(400,'Check the supplied values'):new ApiError(503,'The clinical service is unavailable. Please try again.');
    return NextResponse.json({error:e.message},{status:e.status,headers});
  }
}
export {handle as GET,handle as POST,handle as PATCH,handle as DELETE};
