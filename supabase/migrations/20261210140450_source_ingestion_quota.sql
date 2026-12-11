begin;
-- Serialize source mutation before PostgreSQL obtains row locks, including direct retirement.
-- Keep the existing row fence as defense in depth; no runtime privilege expansion.
create trigger source_write_statement_fence before update or delete on app_private.source_versions
    for each statement execute function app_private.ai_source_fence();
-- Separate ledger is necessary: source.processing_meta retains only the latest lease,
-- while rolling-window charging must preserve every external attempt, including crashes.
create table app_private.source_ingestion_reservations (
    id uuid primary key,
    source_id uuid not null,
    media_id uuid not null references app_private.media_objects(id),
    owner_id uuid not null references public.profiles(id),
    config_id uuid not null references app_private.operation_configs(id),
    policy jsonb not null check(jsonb_typeof(policy)='object'),
    reserved_units app_private.finite_float not null check(reserved_units>0),
    byte_size integer not null check(byte_size>0),
    chunk_count integer not null check(chunk_count>0),
    status text not null default 'RUNNING' check(status in ('RUNNING','SUCCEEDED','FAILED','EXPIRED')),
    lease_until timestamptz not null,
    created_at timestamptz not null default clock_timestamp(),
    finished_at timestamptz,
    usage_data jsonb not null default '{}' check(jsonb_typeof(usage_data)='object'),
    check((status='RUNNING')=(finished_at is null))
);
alter table app_private.source_ingestion_reservations enable row level security;
create unique index ingestion_one_live_source on app_private.source_ingestion_reservations(source_id) where status='RUNNING';
create index ingestion_owner_window on app_private.source_ingestion_reservations(owner_id,created_at);
create index ingestion_config_reference on app_private.source_ingestion_reservations(config_id);
create index ingestion_media_reference on app_private.source_ingestion_reservations(media_id);
create index ingestion_expiration on app_private.source_ingestion_reservations(lease_until,id) where status='RUNNING';
create index ingestion_source_attempt_history on app_private.source_ingestion_reservations(source_id,created_at);
create index ingestion_window on app_private.source_ingestion_reservations(created_at,owner_id);
grant select,insert,update(status,finished_at,usage_data) on app_private.source_ingestion_reservations to tn_rag;
create policy ingestion_expert_owner on app_private.source_ingestion_reservations for all to tn_rag
    using(owner_id=(select auth.uid()) and app_private.has_app_role('expert'))
    with check(owner_id=(select auth.uid()) and app_private.has_app_role('expert'));
create function app_private.guard_ingestion_reservation() returns trigger
language plpgsql security definer set search_path='' as $$
declare p jsonb; units double precision; n integer;
begin
    if tg_op='UPDATE' then
        if old.status<>'RUNNING' or new.status='RUNNING' or
            (to_jsonb(new)-array['status','finished_at','usage_data']) is distinct from
            (to_jsonb(old)-array['status','finished_at','usage_data']) then
            raise exception 'Ingestion reservation is immutable or terminal' using errcode='23514'; end if;
        return new;
    end if;
    perform pg_advisory_xact_lock(247,10);
    select settings->'source_ingestion' into p from app_private.operation_configs where id=new.config_id and status='ACTIVE';
    if p is null or p<>new.policy or p->>'version'<>'ingestion-v1'
       or p->'accepted' is distinct from 'true'::jsonb
       or nullif(btrim(p->>'evidence_ref'),'') is null
       or new.reserved_units<>(p->>'reservation_units')::double precision
       or new.owner_id is distinct from auth.uid() or not app_private.has_app_role('expert')
       or not exists(select 1 from app_private.media_objects where id=new.media_id and owner_id=new.owner_id
           and purpose='SOURCE' and byte_size=new.byte_size)
       or not exists(select 1 from app_private.request_receipts where resource_id=new.source_id
           and operation='rag.ingest' and user_id=new.owner_id and response_meta->>'media_id'=new.media_id::text)
       or new.status<>'RUNNING' or new.byte_size>(p->>'max_bytes')::integer
       or new.chunk_count>(p->>'max_chunks')::integer
       or new.lease_until<=clock_timestamp()
       or new.lease_until>clock_timestamp()+make_interval(secs=>(p->>'lease_seconds')::integer) then
        raise exception 'Invalid ingestion reservation/policy' using errcode='23514'; end if;
    select coalesce(sum(reserved_units),0) into units from app_private.source_ingestion_reservations
        where created_at>=clock_timestamp()-make_interval(secs=>(p->>'window_seconds')::integer);
    if units+new.reserved_units>(p->>'global_window_units')::double precision then
        raise exception 'Ingestion global quota' using errcode='23514'; end if;
    select coalesce(sum(reserved_units),0) into units from app_private.source_ingestion_reservations
        where owner_id=new.owner_id and created_at>=clock_timestamp()-make_interval(secs=>(p->>'window_seconds')::integer);
    if units+new.reserved_units>(p->>'owner_window_units')::double precision then
        raise exception 'Ingestion owner quota' using errcode='23514'; end if;
    select count(*) into n from app_private.source_ingestion_reservations where status='RUNNING';
    if n>=(p->>'global_concurrency')::integer then raise exception 'Ingestion concurrent reservation' using errcode='23514'; end if;
    select count(*) into n from app_private.source_ingestion_reservations where status='RUNNING' and owner_id=new.owner_id;
    if n>=(p->>'owner_concurrency')::integer then raise exception 'Ingestion owner concurrent reservation' using errcode='23514'; end if;
    select count(*) into n from app_private.source_ingestion_reservations where source_id=new.source_id;
    if n>=(p->>'max_attempts')::integer then raise exception 'Ingestion attempt limit' using errcode='23514'; end if;
    return new;
end $$;
create trigger ingestion_reservation_guard before insert or update on app_private.source_ingestion_reservations
    for each row execute function app_private.guard_ingestion_reservation();
revoke all on function app_private.guard_ingestion_reservation() from public,anon,authenticated,service_role;
create function app_private.maintain_ingestion(batch_size integer) returns integer
language plpgsql security definer set search_path='' as $$
declare r record; n integer:=0;
begin
    if batch_size is null or batch_size<1 or batch_size>100 then raise exception 'Invalid maintenance batch' using errcode='22023'; end if;
    perform pg_advisory_xact_lock_shared(247,9);
    -- Maintenance must not wait behind a live worker holding the shared source fence.
    if not pg_try_advisory_xact_lock(247,8) then return 0; end if;
    perform pg_advisory_xact_lock(247,10);
    for r in select x.id,x.source_id from app_private.source_ingestion_reservations x
        where x.status='RUNNING' and (x.lease_until<=clock_timestamp() or not exists(
            select 1 from public.profiles p join app_private.user_roles ur on ur.user_id=p.id
            where p.id=x.owner_id and p.account_status='ACTIVE' and ur.role_code='expert'))
        order by x.created_at,x.id limit batch_size for update skip locked
    loop
        update app_private.source_ingestion_reservations set status='EXPIRED',finished_at=clock_timestamp(),
            usage_data=jsonb_build_object('unknown_after_crash_or_owner_revocation',true,'actual_cost_known',false) where id=r.id;
        update app_private.source_versions set status='FAILED' where id=r.source_id and status='PROCESSING'
            and processing_meta->>'token'=r.id::text;
        insert into app_private.audit_events(processor,action,entity_type,entity_id,details,outcome)
            values('ai-maintenance-v1','ingestion.cleanup','source_ingestion',r.id,'{}','SUCCESS');
        n:=n+1;
    end loop;
    return n;
end $$;
revoke all on function app_private.maintain_ingestion(integer) from public,anon,authenticated,service_role;
grant execute on function app_private.maintain_ingestion(integer) to tn_ai_maintenance;
commit;
