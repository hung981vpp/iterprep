begin;
-- Bounded metadata projection and commands; no grants on private traces, credentials or keys.
create function app_private.console_read(section text, after_id uuid default null,
 page_size integer default 30, state_filter text default null, search_text text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare items jsonb; actor uuid:=auth.uid(); cap text:=current_setting('role');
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
revoke all on function app_private.console_read(text,uuid,integer,text,text) from public,anon,authenticated,service_role;
grant execute on function app_private.console_read(text,uuid,integer,text,text) to tn_operations,tn_content;

create function app_private.console_command(action text, target uuid, payload jsonb, request_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cap text:=current_setting('role'); op text:='console.'||action;
 fingerprint text; old_receipt app_private.request_receipts; result jsonb; before_state jsonb;
 actual_status text; expected_roles text[]; actual_roles text[]; role_name text;
begin
 if actor is null or target is null or request_key is null or payload is null
 or jsonb_typeof(payload)<>'object' or octet_length(payload::text)>16384 then raise exception 'console_invalid' using errcode='22023';end if;
 -- Identity admission precedes receipt, withdrawal and row locks. Shared Expert commands
 -- may run concurrently, but must commit/rollback before exclusive lock/revoke takes effect.
 -- Recheck CURRENT authorization under this transaction-held fence, including replay.
 if action in ('account_status','account_role') then
   perform pg_advisory_xact_lock(247,2);
 else
   perform pg_advisory_xact_lock_shared(247,2);
 end if;
 perform pg_advisory_xact_lock(hashtextextended('console:'||actor||':'||request_key,0));
 if action in ('account_status','account_role') then
   if cap<>'tn_operations' or not app_private.has_app_role('admin') then
     raise exception 'console_forbidden' using errcode='42501';end if;
 elsif action in ('report_resolve','source_retire') then
   if cap<>'tn_content' or not app_private.has_app_role('expert') then
     raise exception 'console_forbidden' using errcode='42501';end if;
 else raise exception 'console_invalid' using errcode='22023';end if;
 -- All command fields are bounded and allowlisted even for direct SQL callers.
 if payload->>'reason_code' is null or payload->>'reason_code' not in
   ('ADMINISTRATIVE','SECURITY','USER_REQUEST','QUALITY','OUTDATED') then
   raise exception 'console_invalid' using errcode='22023';end if;
 if (payload - (case action
   when 'account_status' then array['reason_code','expected_status','status']
   when 'account_role' then array['reason_code','expected_status','expected_roles','role','grant']
   when 'report_resolve' then array['reason_code','expected_status','status','resolution']
   else array['reason_code','expected_status','expected_checksum'] end)) <> '{}'::jsonb then
   raise exception 'console_invalid' using errcode='22023';end if;
 fingerprint:=encode(sha256(convert_to(jsonb_build_object('target',target,'body',payload)::text,'UTF8')),'hex');
 select * into old_receipt from app_private.request_receipts
 where user_id=actor and operation=op and idempotency_key=request_key;
 if found then
   if old_receipt.request_hash<>fingerprint then raise exception 'idempotency_conflict' using errcode='P9409';end if;
   return old_receipt.response_meta;
 end if;
 if action in ('account_status','account_role') then
   select account_status into actual_status from public.profiles where id=target for update;
   if not found then raise exception 'console_not_found' using errcode='P9404';end if;
   select coalesce(array_agg(role_code order by role_code),'{}') into actual_roles
     from app_private.user_roles where user_id=target;
   before_state:=jsonb_build_object('status',actual_status,'roles',actual_roles);
   if payload->>'expected_status' is distinct from actual_status then
     raise exception 'console_stale' using errcode='P9409';end if;
   if action='account_status' then
     if payload->>'status' is null or payload->>'status' not in ('ACTIVE','LOCKED') then
       raise exception 'console_invalid' using errcode='22023';end if;
     update public.profiles set account_status=payload->>'status' where id=target;
   else
     if jsonb_typeof(payload->'expected_roles') is distinct from 'array'
       or payload->>'role' is null or payload->>'role' not in ('learner','expert','admin')
       or jsonb_typeof(payload->'grant') is distinct from 'boolean' then
       raise exception 'console_invalid' using errcode='22023';end if;
     select coalesce(array_agg(v order by v),'{}') into expected_roles
       from jsonb_array_elements_text(payload->'expected_roles') v;
     if expected_roles is distinct from actual_roles then raise exception 'console_stale' using errcode='P9409';end if;
     role_name:=payload->>'role';
     if (payload->>'grant')::boolean then
       insert into app_private.user_roles(user_id,role_code,granted_by)
         values(target,role_name,actor) on conflict do nothing;
     else delete from app_private.user_roles where user_id=target and role_code=role_name;end if;
   end if;
   result:=jsonb_build_object('id',target,'status','APPLIED');
 elsif action='report_resolve' then
   select status into actual_status from app_private.question_reports where id=target for update;
   if not found then raise exception 'console_not_found' using errcode='P9404';end if;
   if actual_status not in ('OPEN','IN_REVIEW') or payload->>'expected_status' is distinct from actual_status then
     raise exception 'console_stale' using errcode='P9409';end if;
   if payload->>'status' is null or payload->>'status' not in ('IN_REVIEW','RESOLVED','REJECTED')
     or jsonb_typeof(payload->'resolution') is distinct from 'string'
     or length(btrim(coalesce(payload->>'resolution',''))) not between 1 and 2000 then
     raise exception 'console_invalid' using errcode='22023';end if;
   before_state:=jsonb_build_object('status',actual_status);
   update app_private.question_reports set status=payload->>'status',
     resolution=payload->>'resolution',resolved_by=case when payload->>'status'<>'IN_REVIEW' then actor end,
     resolved_at=case when payload->>'status'<>'IN_REVIEW' then clock_timestamp() end where id=target;
   result:=jsonb_build_object('id',target,'status',payload->>'status');
 else
   -- Acquire the accepted withdrawal fence BEFORE the source row lock.
   perform pg_advisory_xact_lock(247,8);
   select status into actual_status from app_private.source_versions where id=target
     and (not(processing_meta ? 'private_media_id') or created_by=actor) for update;
   if not found then raise exception 'console_not_found' using errcode='P9404';end if;
   if actual_status<>'ACTIVE' or payload->>'expected_status' is distinct from actual_status
     or not exists(select 1 from app_private.source_versions where id=target and checksum=payload->>'expected_checksum') then
     raise exception 'console_stale' using errcode='P9409';end if;
   before_state:=jsonb_build_object('status',actual_status,'checksum',payload->>'expected_checksum');
   update app_private.source_versions set status='RETIRED' where id=target;
   result:=jsonb_build_object('id',target,'status','RETIRED');
 end if;
 insert into app_private.audit_events(actor_user_id,action,entity_type,entity_id,outcome,details)
 values(actor,op,case when action like 'account_%' then 'profiles' when action='source_retire' then 'source_versions'
   else 'question_reports' end,target,'SUCCESS',jsonb_build_object('reason_code',payload->>'reason_code','before',before_state,'after',result));
 insert into app_private.request_receipts(user_id,operation,idempotency_key,request_hash,resource_id,response_meta)
 values(actor,op,request_key,fingerprint,target,result);
 return result;
end $$;
revoke all on function app_private.console_command(text,uuid,jsonb,uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.console_command(text,uuid,jsonb,uuid) to tn_operations,tn_content;
commit;
