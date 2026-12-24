begin;
-- Mobile reports only fresh sign-ins. The backend supplies the verified user/session;
-- each session keeps its first server timestamp. This is client-reported channel
-- attribution, not device attestation, and never grants application permissions.
create table app_private.mobile_login_receipts (
  user_id uuid not null references public.profiles(id),
  session_id uuid not null,
  recorded_at timestamptz not null default statement_timestamp(),
  primary key(user_id,session_id)
);
create index mobile_login_receipts_user_recorded_idx
  on app_private.mobile_login_receipts(user_id,recorded_at desc);
alter table app_private.mobile_login_receipts enable row level security;
revoke all on app_private.mobile_login_receipts from public,anon,authenticated,service_role;
grant insert(user_id,session_id),select(user_id,session_id,recorded_at)
  on app_private.mobile_login_receipts to tn_identity;
create policy mobile_login_read_self on app_private.mobile_login_receipts
  for select to tn_identity using (
    user_id=(select app_private.current_user_id()) and exists (
      select 1 from public.profiles p where p.id=mobile_login_receipts.user_id and p.account_status='ACTIVE'
    )
  );
create policy mobile_login_insert_self on app_private.mobile_login_receipts
  for insert to tn_identity with check (
    user_id=(select app_private.current_user_id()) and exists (
      select 1 from public.profiles p where p.id=mobile_login_receipts.user_id and p.account_status='ACTIVE'
    )
  );
-- Existing Admin-only capability checks, owner and EXECUTE ACL are preserved.
-- No session IDs or Auth internals are projected to Admin or other users.
create or replace function app_private.console_read(section text, after_id uuid default null,
 page_size integer default 30, state_filter text default null, search_text text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare items jsonb; actor uuid:=app_private.current_user_id(); cap text:=current_setting('role');
begin
 if actor is null or page_size is null or page_size not between 1 and 100
 or length(coalesce(state_filter,''))>40 or length(coalesce(search_text,''))>160 then raise exception 'console_invalid' using errcode='22023';end if;
 if section in ('sources','reports') then
   if cap<>'tn_content' or not app_private.has_app_role('expert') then
     raise exception 'console_forbidden' using errcode='42501';end if;
 elsif section in ('overview','accounts','audit','imports') then
   if cap<>'tn_operations' or not app_private.has_app_role('admin') then
     raise exception 'console_forbidden' using errcode='42501';end if;
 else raise exception 'console_invalid' using errcode='22023';end if;
 if section='overview' then
   return jsonb_build_object('observed_at',statement_timestamp(),
     'accounts',(select count(*) from public.profiles),
     'locked_accounts',(select count(*) from public.profiles where account_status='LOCKED'),
     'assessments',(select coalesce(jsonb_object_agg(status,n),'{}') from
       (select status,count(*) n from app_private.assessments group by status) t),
     'questions',(select coalesce(jsonb_object_agg(review_status,n),'{}') from
       (select review_status,count(*) n from app_private.question_versions group by review_status) t),
     'sources',(select coalesce(jsonb_object_agg(status,n),'{}') from
       (select status,count(*) n from app_private.source_versions group by status) t),
     'ai_jobs',(select coalesce(jsonb_object_agg(status,n),'{}') from
       (select status,count(*) n from app_private.ai_runs group by status) t),
     'open_reports',(select count(*) from app_private.question_reports where status in ('OPEN','IN_REVIEW')),
     'ai_cost',null,'cost_status','UNAVAILABLE',
     'ai_average_duration_seconds',(select avg(extract(epoch from finished_at-created_at))
       from app_private.ai_runs where finished_at is not null),
     'expired_ai_jobs',(select count(*) from app_private.ai_runs where status in ('QUEUED','RUNNING') and deadline_at<now()));
 elsif section='accounts' then
   select coalesce(jsonb_agg(to_jsonb(t) order by t.id),'[]') into items from (
     select p.id,p.display_name,p.account_status,p.updated_at,
       (select m.recorded_at from app_private.mobile_login_receipts m
        where m.user_id=p.id order by m.recorded_at desc limit 1) last_mobile_login_at,
       (select v.url from auth.users u
         cross join lateral (values (0,u.raw_user_meta_data->>'avatar_url'),
                                    (1,u.raw_user_meta_data->>'picture')) v(priority,url)
         where u.id=p.id and length(v.url)<=2048
           and v.url ~ '^https://lh[0-9]+[.]googleusercontent[.]com/[^[:space:][:cntrl:]]+$'
         order by v.priority limit 1) avatar_url,
       array(select r.role_code from app_private.user_roles r where r.user_id=p.id order by r.role_code) roles
     from public.profiles p where (after_id is null or p.id>after_id)
       and (state_filter is null or p.account_status=state_filter)
       and (search_text is null or p.display_name ilike '%'||search_text||'%' or p.id::text=search_text)
     order by p.id limit page_size+1) t;
 elsif section='reports' then
   select coalesce(jsonb_agg(to_jsonb(t) order by t.id),'[]') into items from (
     select r.id,r.reason,r.status,r.resolution,r.resolved_by,r.resolved_at,r.created_at,
       e.question_version_id,e.created_at exposure_at
     from app_private.question_reports r join app_private.question_exposures e on e.id=r.exposure_id
     where (after_id is null or r.id>after_id) and (state_filter is null or r.status=state_filter)
     order by r.id limit page_size+1) t;
 elsif section='sources' then
   select coalesce(jsonb_agg(to_jsonb(t) order by t.id),'[]') into items from (
     select s.id,s.source_key,s.version,s.title,s.status,s.checksum,s.license_note,s.created_at,s.activated_at,
       (select count(*) from app_private.source_chunks c where c.source_version_id=s.id) chunk_count,
       (select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'state',i.state,'expected_count',r.expected_count)),'[]')
         from app_private.rag_index_sources r join app_private.rag_indexes i on i.id=r.index_id
         where r.source_version_id=s.id) indexes
     from app_private.source_versions s where (not(s.processing_meta ? 'private_media_id') or s.created_by=actor) and (after_id is null or s.id>after_id)
       and (state_filter is null or s.status=state_filter)
       and (search_text is null or s.title ilike '%'||search_text||'%')
     order by s.id limit page_size+1) t;
 elsif section='imports' then
   select coalesce(jsonb_agg(to_jsonb(t) order by t.id),'[]') into items from (
     select b.id,b.package_name,b.package_version,b.artifact_sha256,b.data_class,b.created_at,
       (select count(*) from app_private.question_import_items i where i.batch_id=b.id) item_count
     from app_private.question_import_batches b where (after_id is null or b.id>after_id)
     order by b.id limit page_size+1) t;
 else
   select coalesce(jsonb_agg(to_jsonb(t) order by t.id),'[]') into items from (
     -- Never project arbitrary audit details, processors or upstream text.
     select a.id,a.actor_user_id,a.action,a.entity_type,a.entity_id,a.outcome,a.created_at,
       case when a.details->>'reason_code' in ('ADMINISTRATIVE','SECURITY','USER_REQUEST','QUALITY','OUTDATED')
         then a.details->>'reason_code' end reason_code
     from app_private.audit_events a where (after_id is null or a.id>after_id)
       and (search_text is null or a.action ilike '%'||search_text||'%')
     order by a.id limit page_size+1) t;
 end if;
 return jsonb_build_object('items',case when jsonb_array_length(items)>page_size then items-(page_size) else items end,
   'next_cursor',case when jsonb_array_length(items)>page_size then items->(page_size-1)->>'id' end);
end $$;

commit;
