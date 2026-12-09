begin;
-- A locked user may still be identified by the backend to return ACCOUNT_LOCKED.
-- Client policy remains unchanged: clients can only read their own ACTIVE profile.
alter policy identity_read_self on public.profiles
    using(id=(select app_private.current_user_id()));

create role tn_identity_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant connect on database postgres to tn_identity_api;
grant tn_identity to tn_identity_api with inherit false, set true;
comment on role tn_identity_api is 'FastAPI Identity login capability; password/LOGIN provisioned outside migration, never used by Flutter.';
commit;
