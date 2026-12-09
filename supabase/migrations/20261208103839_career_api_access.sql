begin;
create role tn_learning_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant connect on database postgres to tn_learning_api;
grant tn_learning to tn_learning_api with inherit false, set true;
comment on role tn_learning_api is 'Career catalog/goals API; LOGIN/password provisioned outside migration.';
commit;
