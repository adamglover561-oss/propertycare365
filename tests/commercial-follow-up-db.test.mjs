// Local-only PostgreSQL fixture. Run with node --test after installing @electric-sql/pglite.
import test from 'node:test';
import assert from 'node:assert/strict';
import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
const migration=readFileSync(new URL('../supabase/migrations/20261215141300_commercial_follow_up_repairs.sql',import.meta.url),'utf8');
test('follow-up links enforce role, evidence, chronology, property, isolation and reversibility',async t=>{
 const db=new PGlite();t.after(()=>db.close());
 const id=i=>'10000000-0000-4000-9000-'+String(i).padStart(12,'0');
 await db.exec(`
 create role anon; create role authenticated;
 create schema auth; grant usage on schema auth to authenticated;
 create function auth.uid() returns uuid language sql stable as $$ select current_setting('test.uid',true)::uuid $$;
 create schema pc360_self_service;
 create function pc360_self_service.verified_email() returns text language plpgsql as $$begin
 if auth.uid() is null or auth.uid()='${id(9)}' then raise insufficient_privilege;end if;return 'local@example.invalid';end$$;
 create table pc360_business_jobs(id uuid primary key,org_id uuid,property_id uuid,status text,completion_outcome text,completed_at timestamptz,completion_summary text);
 create table pc360_business_operators(user_id uuid);
 create table pc360_business_members(org_id uuid,user_id uuid,role text);
 create table pc360_business_job_assignments(job_id uuid,engineer_user_id uuid);
 insert into pc360_business_operators values ('${id(1)}'),('${id(9)}');
 insert into pc360_business_members values ('${id(10)}','${id(2)}','manager'),('${id(11)}','${id(4)}','manager'),('${id(10)}','${id(5)}','viewer');
 insert into pc360_business_job_assignments values ('${id(20)}','${id(3)}');
 alter table pc360_business_jobs enable row level security;
 create policy visible on pc360_business_jobs for select to authenticated using (
 exists(select 1 from pc360_business_operators where user_id=auth.uid())
 or exists(select 1 from pc360_business_members m where m.org_id=pc360_business_jobs.org_id and m.user_id=auth.uid())
 or exists(select 1 from pc360_business_job_assignments a where job_id=id and engineer_user_id=auth.uid()));
 grant select on all tables in schema public to authenticated;
 `);
 await db.exec(migration);
 const job=async (n,outcome,day,org=10,property=12,status='Completed',note='Recorded')=>db.query('insert into pc360_business_jobs values($1,$2,$3,$4,$5,$6,$7)',[id(n),id(org),id(property),status,outcome,'2026-11-'+day+'T10:00:00Z',note]);
 await job(20,'follow_up_required',12);await job(21,'resolved',13);await job(22,'resolved',14,11);await job(23,'resolved',14,10,13);
 await job(24,'resolved',12);await job(25,'resolved',11);await job(26,'assessment_only',13);await job(27,'resolved',14,10,12,'Cancelled');
 await job(28,'resolved',15,10,12,'Completed','  ');await job(29,'made_safe',12);await job(30,'resolved',15);await job(31,'resolved',15,10,12,'Planned');
 const before=(await db.query('select * from pc360_business_jobs order by id')).rows;
 const role=n=>db.exec("set role authenticated; set test.uid='"+id(n)+"'");
 const record=(a=20,b=21,reverse=null)=>db.query('select public.pc360_record_follow_up($1,$2,$3) as link',[id(a),id(b),reverse]).then(x=>x.rows[0].link);
 const read=()=>db.query("select * from public.pc360_follow_up_links(array['"+id(20)+"'::uuid])").then(x=>x.rows);
 await db.exec('set role anon');await assert.rejects(read(),{code:'42501'});await assert.rejects(record(),{code:'42501'});
 for(const n of [2,3,4,5,6,9]){await role(n);await assert.rejects(record(),{code:'42501'});}
 await role(1);assert.deepEqual(await read(),[]);
 await assert.rejects(db.query('select * from pc360_followup.links'),{code:'42501'});
 for(const n of [22,23,24,25,26,27,28,31,32])await assert.rejects(record(20,n),{code:'23514'});
 await assert.rejects(record(20,20),{code:'22023'});await assert.rejects(record(21,30),{code:'23514'});
 const saved=await record();assert.equal(saved,await record());assert.equal((await read())[0].link_id,saved);
 await assert.rejects(record(20,30),{code:'23505'});await assert.rejects(record(29,21),{code:'23505'});
 for(const n of [2,5]){await role(n);const [visible]=await read();assert.equal(visible.repair,id(21));assert.equal(visible.link_id,null);await assert.rejects(record(20,21,saved),{code:'42501'});}
 await role(3);const [eng]=await read();assert.ok(eng.linked_at);assert.equal(eng.repair,null);assert.equal(eng.link_id,null);
 for(const n of [4,6]){await role(n);assert.deepEqual(await read(),[]);}
 await role(1);await record(20,21,saved);assert.deepEqual(await read(),[]);
 const second=await record();assert.notEqual(saved,second);await assert.rejects(record(20,21,saved),{code:'40001'});
 await record(20,21,second);await record(29,21);await record(26,30);
 await db.exec('reset role');
 assert.deepEqual((await db.query('select * from pc360_business_jobs order by id')).rows,before);
 assert.deepEqual((await db.query('select count(*)::int as total,count(reversed_by)::int as undone from pc360_followup.links')).rows,[{total:4,undone:2}]);
});
