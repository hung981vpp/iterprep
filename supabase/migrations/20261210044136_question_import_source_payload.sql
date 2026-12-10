begin;

-- Existing receipts have no recoverable raw JSON: leave them NULL, never fabricate history.
-- New imports save exact supplied JSON fields (including absence) in an append-only receipt.
alter table app_private.question_import_items
    add column source_payload jsonb,
    add constraint question_import_source_payload_shape check (
        source_payload is null or (
            jsonb_typeof(source_payload)='object'
            and source_payload @> jsonb_build_object(
                'question_id',external_id,'data_class','AI_AUTHORED_CANDIDATE')
            and (not source_payload ? 'content_version'
                or jsonb_typeof(source_payload->'content_version') in ('string','null'))
            and (not source_payload ? 'revision_history'
                or jsonb_typeof(source_payload->'revision_history') in ('array','null'))
        )
    );
comment on column app_private.question_import_items.source_payload is
    'Original externally authored item JSON. Missing content_version/history remain absent; NULL only for legacy receipts. Not a backend revision or expert approval.';

-- Existing RLS, private-schema grants and append-only trigger still apply to the new column.
commit;
