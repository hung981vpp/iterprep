-- Additive setup workflow. Existing provider tests, proofs and activation guards stay authoritative.
create table app_private.ai_connection_setups (
 id uuid primary key default gen_random_uuid(),
 actor_id uuid not null references auth.users(id),
 session_id uuid not null,
 provider_id uuid not null references app_private.ai_provider_versions(id),
 environment text not null,
 idempotency_key uuid not null,
 operation_epoch bigint not null,
 status text not null default 'QUEUED' check(status in ('QUEUED','RUNNING','SUCCEEDED','FAILED')),
 phase text not null default 'PREPARING' check(phase in ('PREPARING','TESTING','VERIFYING','ACTIVATING','DONE')),
 result_code text check(result_code ~ '^[a-z_]{1,80}$'),
 active_config_id uuid references app_private.operation_configs(id),
 lease_token uuid,
 created_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),
 deadline_at timestamptz not null default clock_timestamp()+interval '5 minutes',
 unique(actor_id,idempotency_key)
);
alter table app_private.ai_connection_setups owner to tn_ai_config_owner;
alter table app_private.ai_connection_setups enable row level security;
alter table app_private.ai_connection_setups force row level security;
create policy setup_owner on app_private.ai_connection_setups to tn_ai_config_owner
 using(true) with check(true);
revoke all on app_private.ai_connection_setups from public,anon,authenticated,service_role;
create index ai_connection_setup_pending on app_private.ai_connection_setups(environment,created_at)
 where status in ('QUEUED','RUNNING');

create function app_private.ai_connection_setup(command text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r app_private.ai_connection_setups;v app_private.ai_provider_versions;
 epoch bigint;cid uuid;
begin
 if current_setting('role',true)='tn_operations' then
  if not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
  if command='START' then
   perform pg_advisory_xact_lock(247,9);
   select * into r from app_private.ai_connection_setups where actor_id=auth.uid()
    and idempotency_key=(p->>'key')::uuid;
   if r.id is not null then
    if r.provider_id is distinct from (p->>'provider_id')::uuid or r.environment is distinct from p->>'environment'
     or r.session_id is distinct from (p->>'session_id')::uuid then
     raise exception 'Setup conflict' using errcode='23505';end if;
   else
    select * into v from app_private.ai_provider_versions where id=(p->>'provider_id')::uuid;
    if v.id is null or v.environment is distinct from p->>'environment' or v.state not in ('DRAFT','VERIFIED') then
     raise exception 'Provider unavailable' using errcode='23514';end if;
    select * into r from app_private.ai_connection_setups where actor_id=auth.uid() and provider_id=v.id
     and status in ('QUEUED','RUNNING') and deadline_at>clock_timestamp() order by created_at desc limit 1;
    if r.id is not null and r.session_id is distinct from (p->>'session_id')::uuid then
     raise exception 'Another session is configuring this provider' using errcode='23505';end if;
    if r.id is null then
     select operation_epoch into epoch from app_private.ai_operator_policy_heads where environment='_catalog';
     insert into app_private.ai_connection_setups(actor_id,session_id,provider_id,environment,idempotency_key,operation_epoch)
      values(auth.uid(),(p->>'session_id')::uuid,v.id,v.environment,(p->>'key')::uuid,epoch) returning * into r;
     insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
      values(auth.uid(),'tn_operations_api','ai_setup.requested','ai_setup',r.id,
       jsonb_build_object('reason_code','ADMIN_CHECK_AND_ENABLE','provider_id',v.id,'maximum_probe_calls',2),'SUCCEEDED');
    end if;
   end if;
  elsif command='READ' then
   select * into r from app_private.ai_connection_setups where id=(p->>'id')::uuid
    and actor_id=auth.uid() and session_id=(p->>'session_id')::uuid and environment=p->>'environment';
  else raise exception 'Forbidden setup command' using errcode='42501';end if;
  if r.id is null then return null;end if;
  return jsonb_build_object('id',r.id,'provider_id',r.provider_id,'status',
   case when r.status in ('QUEUED','RUNNING') and r.deadline_at<=clock_timestamp() then 'FAILED' else r.status end,
   'phase',r.phase,'result_code',case when r.status in ('QUEUED','RUNNING') and r.deadline_at<=clock_timestamp()
    then 'setup_expired' else r.result_code end,'active_config_id',r.active_config_id);
 end if;
 if session_user<>'tn_ai_policy_operator_api' or current_setting('role',true)<>'tn_ai_policy_operator' then
  raise exception 'Setup operator required' using errcode='42501';end if;
 if command='CLAIM' then
  update app_private.ai_connection_setups set status='FAILED',result_code='setup_expired',updated_at=clock_timestamp()
   where environment=p->>'environment' and status in ('QUEUED','RUNNING') and deadline_at<=clock_timestamp();
  select * into r from app_private.ai_connection_setups where environment=p->>'environment' and status='QUEUED'
   and deadline_at>clock_timestamp() order by created_at for update skip locked limit 1;
  if r.id is null then return null;end if;
  update app_private.ai_connection_setups set status='RUNNING',lease_token=gen_random_uuid(),updated_at=clock_timestamp()
   where id=r.id returning * into r;
 elsif command in ('CHECKPOINT','FINISH') then
  select * into r from app_private.ai_connection_setups where id=(p->>'id')::uuid
   and environment=p->>'environment' for update;
  if r.id is null or r.status<>'RUNNING' or r.lease_token is distinct from (p->>'lease_token')::uuid
   or r.deadline_at<=clock_timestamp() then raise exception 'Stale setup lease' using errcode='PT409';end if;
 else raise exception 'Unknown setup command' using errcode='23514';end if;
 perform set_config('request.jwt.claim.sub',r.actor_id::text,true);
 if not app_private.has_app_role('admin') and not
  (command='FINISH' and p->>'status'='FAILED') then
  raise exception 'Admin authorization changed' using errcode='42501';end if;
 if command='CHECKPOINT' then
  select operation_epoch into epoch from app_private.ai_operator_policy_heads where environment='_catalog';
  if epoch<>r.operation_epoch then raise exception 'Operation head changed' using errcode='PT409';end if;
  update app_private.ai_connection_setups set phase=p->>'phase',updated_at=clock_timestamp() where id=r.id returning * into r;
 elsif command='FINISH' then
  if p->>'status' not in ('SUCCEEDED','FAILED') then raise exception 'Invalid setup result' using errcode='23514';end if;
  cid:=(p->>'active_config_id')::uuid;
  if p->>'status'='SUCCEEDED' then
   perform pg_advisory_xact_lock(247,9);
   if not exists(select 1 from app_private.operation_configs c where c.id=cid and c.status='ACTIVE'
    and c.ai_environment=r.environment and r.provider_id in (c.ai_generation_provider_id,c.ai_embedding_provider_id)) then
    raise exception 'Active configuration required' using errcode='23514';end if;
   perform app_private.ai_activation_scope(cid);
  elsif cid is not null then raise exception 'Failed setup cannot claim activation' using errcode='23514';end if;
  update app_private.ai_connection_setups set status=p->>'status',phase='DONE',result_code=p->>'result_code',
   active_config_id=cid,updated_at=clock_timestamp() where id=r.id returning * into r;
  insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
   values(r.actor_id,'tn_ai_policy_operator_api','ai_setup.finished','ai_setup',r.id,
    jsonb_build_object('reason_code',r.result_code,'provider_id',r.provider_id,'active_config_id',cid),r.status);
 end if;
 return to_jsonb(r);
end $$;
alter function app_private.ai_connection_setup(text,jsonb) owner to tn_ai_config_owner;
revoke all on function app_private.ai_connection_setup(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_connection_setup(text,jsonb) to tn_operations,tn_ai_policy_operator;

-- Claim only the probe selected by the coordinator, never an unrelated FIFO job.
-- Authorization, network ledger and finalization still use ai_provider_worker.
create function app_private.ai_claim_connection_probe(job_id uuid,env text,duration integer) returns jsonb
language plpgsql security definer set search_path='' as $$
declare j app_private.ai_admin_jobs;reason text;now_at timestamptz:=clock_timestamp();
begin
 if current_setting('role',true)<>'tn_provider_admin_worker' or auth.uid() is null then
  raise exception 'Worker required' using errcode='42501';end if;
 if duration is null or duration not between 1 and 300 then
  raise exception 'Invalid lease' using errcode='22023';end if;
 perform pg_advisory_xact_lock_shared(247,9);
 perform pg_advisory_xact_lock_shared(247,10);
 select * into j from app_private.ai_admin_jobs where id=job_id and kind='PROVIDER_TEST'
  and actor_id=auth.uid() and environment=env and
  (status='QUEUED' or status='RUNNING' and lease_until<=now_at) for update skip locked;
 if j.id is null then return null;end if;
 reason:=app_private.ai_provider_job_reason(j);
 if reason is null and j.provider_calls>0 then reason:='outcome_unknown';end if;
 if reason is null and j.attempt_count>=3 then reason:='attempt_limit';end if;
 if reason is not null then
  update app_private.ai_admin_jobs set status=case when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,
   finished_at=now_at,result_code=reason,usage_known=provider_calls=0 where id=j.id;
  perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.claim_rejected',jsonb_build_object('reason_code',reason));
  return null;
 end if;
 update app_private.ai_admin_jobs set status='RUNNING',lease_token=gen_random_uuid(),
  lease_until=least(deadline_at,now_at+make_interval(secs=>duration)),attempt_count=attempt_count+1
  where id=j.id returning * into j;
 perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.claim',jsonb_build_object('attempt',j.attempt_count));
 return to_jsonb(j)-array['result_report','usage_data'];
end $$;
alter function app_private.ai_claim_connection_probe(uuid,text,integer) owner to tn_provider_runtime_owner;
revoke all on function app_private.ai_claim_connection_probe(uuid,text,integer) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_claim_connection_probe(uuid,text,integer) to tn_provider_admin_worker;
