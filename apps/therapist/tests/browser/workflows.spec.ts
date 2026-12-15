import { test,expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

test('offline prototype enrollment, publication, assignment, review, and clinic isolation',async({page})=>{
  const problems:string[]=[];page.on('pageerror',e=>problems.push(e.message));
  await page.goto(pathToFileURL(path.resolve('../../docs/prototype/index.html')).href);
  await page.locator('nav [data-act="nav"][data-page="patients"]').click();
  await page.getByRole('button',{name:'Add patient',exact:true}).click();
  await page.getByLabel('Full name').fill('Browser Example');await page.getByLabel('Email address').fill('browser@example.com');
  await page.getByRole('button',{name:'Create demo invitation',exact:true}).click();
  await page.getByRole('button',{name:'Simulate acceptance',exact:true}).click();await page.keyboard.press('Escape');
  await page.locator('nav [data-act="nav"][data-page="routines"]').click();await page.getByRole('button',{name:'Create routine',exact:true}).click();
  await page.locator('#routine-name').fill('Browser routine');
  await page.getByRole('button',{name:'Add exercise',exact:true}).click();await page.locator('[data-act="pick-exercise"]').first().click();await page.keyboard.press('Escape');
  await page.getByRole('button',{name:'Publish routine',exact:true}).click();
  await page.locator('[data-act="assign"]').first().click();await page.locator('#assignment-patient').selectOption({label:'Browser Example'});await page.getByRole('button',{name:'Assign routine',exact:true}).click();
  await page.locator('nav [data-act="nav"][data-page="progress"]').click();
  await page.locator('[data-act="report"]').first().click();await expect(page.getByRole('dialog')).toBeVisible();await page.keyboard.press('Escape');
  await page.locator('#clinic-select').selectOption('coastal');await page.locator('nav [data-act="nav"][data-page="patients"]').click();
  await expect(page.getByText('Browser Example',{exact:true})).toHaveCount(0);
  await page.locator('.main').evaluate(el=>Promise.all(el.getAnimations().map(a=>a.finished)));
  const audit=await new AxeBuilder({page}).analyze();expect(audit.violations.map(v=>({id:v.id,nodes:v.nodes.map(n=>({target:n.target,reason:n.failureSummary}))}))).toEqual([]);expect(problems).toEqual([]);
  await page.screenshot({path:`test-results/prototype-${test.info().project.name}.png`,fullPage:true});
});

test('connected therapist workflow persists prescription and isolates clinics',async({page})=>{
  const problems:string[]=[];page.on('pageerror',e=>problems.push(e.message));
  await page.goto('/');await page.getByRole('button',{name:'Open therapist demo'}).click();
  await expect(page.getByRole('heading',{name:'Patients',exact:true})).toBeVisible();
  await page.getByLabel('Active clinic',{exact:true}).selectOption({label:'Evergreen Physical Therapy'});
  await expect(page.getByRole('heading',{name:'Your care team’s patients'})).toBeVisible();
  const suffix=Date.now().toString();
  await page.getByLabel('Name',{exact:true}).fill('Connected '+suffix);await page.getByLabel('Email',{exact:true}).fill('connected'+suffix+'@example.com');
  await page.getByRole('button',{name:'Create patient & invitation'}).click();await expect(page.getByLabel('Invitation link')).toBeVisible();
  await page.getByRole('button',{name:'Routines',exact:true}).click();await page.getByLabel('Routine name').fill('Connected routine '+suffix);
  await page.getByLabel('Add exercise').selectOption('quad-sets');await page.getByRole('button',{name:'Publish routine',exact:true}).click();await expect(page.getByRole('status')).toContainText('Published');
  await page.getByRole('button',{name:'Assignments',exact:true}).click();await page.getByLabel('Patient',{exact:true}).selectOption({label:'Connected '+suffix});
  await page.getByLabel('Published routine').selectOption({label:'Connected routine '+suffix+' · v1'});await page.getByRole('button',{name:'Assign routine',exact:true}).click();await expect(page.getByRole('status')).toContainText('Routine assigned');
  await page.reload();await expect(page.getByRole('heading',{name:'Patients',exact:true})).toBeVisible();await expect(page.getByText('Connected '+suffix,{exact:true})).toBeVisible();
  await page.getByLabel('Active clinic',{exact:true}).selectOption({label:'Coastal Movement Clinic'});await expect(page.getByText('Connected '+suffix,{exact:true})).toHaveCount(0);
  const audit=await new AxeBuilder({page}).analyze();expect(audit.violations.map(v=>({id:v.id,nodes:v.nodes.map(n=>({target:n.target,reason:n.failureSummary}))}))).toEqual([]);expect(problems).toEqual([]);
  await page.keyboard.press('Tab');await expect(page.locator(':focus')).toBeVisible();
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
  await page.screenshot({path:`test-results/connected-${test.info().project.name}.png`,fullPage:true});
});
