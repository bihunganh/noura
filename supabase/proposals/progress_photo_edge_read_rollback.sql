-- Safe rollback stops the Edge reader without reinstating the known-bad CDN
-- user-GET allow. Does not erase cache, photo/intent rows, pending or images.
BEGIN;
UPDATE noura_progress_private.sdk_photo_runtime SET enabled=false,edge_read_attested_at=NULL WHERE singleton;
UPDATE noura_media_private.runtime_config SET enabled=false WHERE singleton;
REVOKE EXECUTE ON FUNCTION noura_progress_api.edge_photo_inspect(uuid) FROM authenticated;
COMMIT;
