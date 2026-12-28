-- Keep setup foreign-key lookups indexed without changing workflow data or permissions.
create index ai_connection_setup_provider on app_private.ai_connection_setups(provider_id);
create index ai_connection_setup_active_config on app_private.ai_connection_setups(active_config_id);
