import { defineConfig } from '@playwright/test';
export default defineConfig({
  testDir:'./tests/browser',fullyParallel:false,workers:1,timeout:45000,
  use:{channel:'msedge',baseURL:'http://127.0.0.1:3000',headless:true,trace:'retain-on-failure'},
  reporter:'list',
  projects:[{name:'desktop',use:{viewport:{width:1440,height:1000}}},{name:'tablet',use:{viewport:{width:820,height:1180}}}],
});
