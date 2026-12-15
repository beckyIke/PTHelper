import type { NextConfig } from 'next';
const config:NextConfig={
  output:'standalone', poweredByHeader:false,
  serverExternalPackages:['@electric-sql/pglite','pg'],
  async headers(){return [{source:'/(.*)',headers:[
    {key:'Cache-Control',value:'no-store, private'},
    {key:'Referrer-Policy',value:'no-referrer'},
    {key:'X-Content-Type-Options',value:'nosniff'},
    {key:'Permissions-Policy',value:'camera=(), microphone=(), geolocation=()'},
    {key:'X-Frame-Options',value:'DENY'},
    {key:'Strict-Transport-Security',value:'max-age=31536000; includeSubDomains'},
  ]}];},
};
export default config;
