-- v2: exact current CRLF body digests; no server-side normalization or wildcard acceptance.
-- Simulated SQL claims. Verify actual noura-dev/wuhxwgbhioooibquvbrt. Roll back on any error.
BEGIN ISOLATION LEVEL REPEATABLE READ READ WRITE;
DO $p$ DECLARE ao uuid;bo uuid;ai uuid;bi uuid;n int;r record;d date:='2026-11-30';t timestamptz:='2026-11-30T14:36:48.0126405Z';BEGIN
 IF current_setting('transaction_read_only')<>'off' OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=current_user AND(rolsuper OR rolbypassrls)) OR t>transaction_timestamp() OR transaction_timestamp()-t>=interval '24 hours' THEN RAISE EXCEPTION 'Admin/runtime guard';END IF;
 FOR r IN SELECT * FROM(VALUES ('search_foods','38eafdc36912536965908d83c9dc38da'),('save_user_food','1d8e7d2fb048d2e784bf002c88014d8a'),('log_food_entry','4d3f51f1946832a0a03c35614353449c'),('update_food_log_entry','c5f5d4f289a4abc9390b8cb1e7164378'),('delete_food_log_entry','f78e63a1992794695355ca96da8a18a1'))x(name,digest) LOOP
 IF(SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname=r.name)<>1 OR NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname=r.name AND md5(p.prosrc)=r.digest AND p.prosecdef AND p.proowner='postgres'::regrole AND cardinality(p.proconfig)=1 AND p.proconfig[1] IN('search_path=""','search_path=')) THEN RAISE EXCEPTION 'RPC contract changed';END IF;
 END LOOP;
 SELECT count(*),min(e.user_id::text)::uuid,min(e.id::text)::uuid INTO n,ao,ai FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=123.4567 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 IF n<>1 THEN RAISE EXCEPTION 'A fixture ambiguous';END IF;
 SELECT count(*),min(e.user_id::text)::uuid,min(e.id::text)::uuid INTO n,bo,bi FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=234.5678 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 IF n<>1 OR ao IS NULL OR bo IS NULL OR ao=bo OR ai=bi THEN RAISE EXCEPTION 'B/distinct fixture guard';END IF;
 IF EXISTS(SELECT 1 FROM public.user_foods WHERE display_name='TEST_ONLY_NOURA_ROLLBACK_e593e55dd9f142608e44dfed504445bb') OR EXISTS(SELECT 1 FROM public.food_mutation_receipts WHERE idempotency_key IN('866f9c55-b190-4cd5-9932-82c9a97aabcb'::uuid,'01967298-3d7f-459d-a0f7-8088a62ecdc8'::uuid,'ac5bb4e6-b0ee-4ebc-98ae-0446296169f8'::uuid,'0c99a382-b3bd-44a1-8be0-cb54f4266010'::uuid,'bad35f6b-cf48-4c23-a84e-aca48f2a00f6'::uuid,'94c729df-a862-489f-8c20-099169d20a66'::uuid)) THEN RAISE EXCEPTION 'Fresh probe identifiers required';END IF;
 PERFORM set_config('noura.cap_meta','{"name":"TEST_ONLY_NOURA_ROLLBACK_e593e55dd9f142608e44dfed504445bb","f":"866f9c55-b190-4cd5-9932-82c9a97aabcb","c":"01967298-3d7f-459d-a0f7-8088a62ecdc8","l":"ac5bb4e6-b0ee-4ebc-98ae-0446296169f8","u":"0c99a382-b3bd-44a1-8be0-cb54f4266010","s":"bad35f6b-cf48-4c23-a84e-aca48f2a00f6","d":"94c729df-a862-489f-8c20-099169d20a66"}',true);PERFORM set_config('noura.cap_date',d::text,true);
 PERFORM set_config('noura.cap_ao',ao::text,true);PERFORM set_config('noura.cap_bo',bo::text,true);
 PERFORM set_config('noura.cap_ai',ai::text,true);PERFORM set_config('noura.cap_bi',bi::text,true);
 PERFORM set_config('noura.cap_before',(SELECT jsonb_agg(to_jsonb(e) ORDER BY id)::text FROM public.food_log_entries e WHERE id IN(ai,bi)),true);
 PERFORM set_config('noura.cap_catalog',(SELECT jsonb_agg(to_jsonb(f) ORDER BY id)::text FROM public.catalog_foods f),true);
 PERFORM set_config('noura.cap_cid',(SELECT id::text FROM public.catalog_foods WHERE catalog_key='starter-v1-c01' AND review_status='published' AND retired_at IS NULL),true);
 IF nullif(current_setting('noura.cap_cid',true),'') IS NULL THEN RAISE EXCEPTION 'Catalog unavailable';END IF;
 PERFORM set_config('request.jwt.claim.sub','',true);PERFORM set_config('request.jwt.claim.role','',true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',bo,'role','authenticated')::text,true);
END;$p$;
SET LOCAL ROLE authenticated;
DO $b$ DECLARE j jsonb:=current_setting('noura.cap_meta')::jsonb;r record;BEGIN
 IF auth.uid() IS DISTINCT FROM current_setting('noura.cap_bo')::uuid THEN RAISE EXCEPTION 'B claims';END IF;
 SELECT * INTO r FROM public.save_user_food(NULL,NULL,j->>'name',NULL,'per_100g',100,20,10,1,NULL,NULL,NULL,NULL,ARRAY[]::text[],(j->>'f')::uuid);
 IF r.resource_id IS NULL OR r.result_version IS DISTINCT FROM 1 OR r.replayed IS NOT FALSE OR(SELECT count(*) FROM public.search_foods(j->>'name',20,0) WHERE source_kind='user' AND food_id=r.resource_id)<>1 THEN RAISE EXCEPTION 'B private creation/search';END IF;
 PERFORM set_config('noura.cap_food',r.resource_id::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('noura.cap_ao'),'role','authenticated')::text,true);
END;$b$;
DO $a$ DECLARE j jsonb:=current_setting('noura.cap_meta')::jsonb;f uuid:=current_setting('noura.cap_food')::uuid;c uuid:=current_setting('noura.cap_cid')::uuid;d date:=current_setting('noura.cap_date')::date;l uuid;r record;BEGIN
 IF auth.uid() IS DISTINCT FROM current_setting('noura.cap_ao')::uuid OR EXISTS(SELECT 1 FROM public.search_foods(j->>'name',20,0) WHERE source_kind='user' AND food_id=f) OR EXISTS(SELECT 1 FROM public.user_foods WHERE id=f) THEN RAISE EXCEPTION 'A private visibility';END IF;
 BEGIN PERFORM 1 FROM public.log_food_entry(NULL,NULL,f,NULL,11,d,'meal',1,NULL,(j->>'c')::uuid);RAISE EXCEPTION 'Cross-owner log succeeded';EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL;END;
 SELECT * INTO r FROM public.log_food_entry(c,NULL,NULL,NULL,321.0987,d,'meal',1,NULL,(j->>'l')::uuid);l:=r.resource_id;
 IF l IS NULL OR l IN(current_setting('noura.cap_ai')::uuid,current_setting('noura.cap_bi')::uuid) OR r.result_version IS DISTINCT FROM 1 OR r.replayed IS NOT FALSE OR(SELECT count(*) FROM public.food_log_entries WHERE id=l AND quantity_grams=321.0987)<>1 THEN RAISE EXCEPTION 'Fresh log';END IF;
 SELECT * INTO r FROM public.log_food_entry(c,NULL,NULL,NULL,321.0987,d,'meal',1,NULL,(j->>'l')::uuid);
 IF r.resource_id IS DISTINCT FROM l OR r.result_version IS DISTINCT FROM 1 OR r.replayed IS NOT TRUE OR(SELECT count(*) FROM public.food_log_entries WHERE id=l)<>1 THEN RAISE EXCEPTION 'Replay';END IF;
 BEGIN PERFORM 1 FROM public.log_food_entry(c,NULL,NULL,NULL,321.0988,d,'meal',1,NULL,(j->>'l')::uuid);RAISE EXCEPTION 'Conflict accepted';EXCEPTION WHEN unique_violation THEN NULL;END;
 SELECT * INTO r FROM public.update_food_log_entry(l,1,c,NULL,NULL,NULL,321.0988,d,'meal',1,NULL,(j->>'u')::uuid);
 IF r.resource_id IS DISTINCT FROM l OR r.result_version IS DISTINCT FROM 2 OR(SELECT count(*) FROM public.food_log_entries WHERE id=l AND version=2 AND quantity_grams=321.0988)<>1 THEN RAISE EXCEPTION 'Probe update';END IF;
 BEGIN PERFORM 1 FROM public.update_food_log_entry(l,1,c,NULL,NULL,NULL,321.0989,d,'meal',1,NULL,(j->>'s')::uuid);RAISE EXCEPTION 'Stale accepted';EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;END;
 SELECT * INTO r FROM public.delete_food_log_entry(l,2,(j->>'d')::uuid);
 IF r.resource_id IS DISTINCT FROM l OR r.result_version IS NOT NULL OR r.replayed IS NOT FALSE OR EXISTS(SELECT 1 FROM public.food_log_entries WHERE id=l) THEN RAISE EXCEPTION 'Probe delete';END IF;
 SELECT * INTO r FROM public.delete_food_log_entry(l,2,(j->>'d')::uuid);
 IF r.resource_id IS DISTINCT FROM l OR r.replayed IS NOT TRUE THEN RAISE EXCEPTION 'Delete replay';END IF;
END;$a$;
RESET ROLE;
DO $v$ DECLARE j jsonb:=current_setting('noura.cap_meta')::jsonb;BEGIN
 IF(SELECT jsonb_agg(to_jsonb(e) ORDER BY id)::text FROM public.food_log_entries e WHERE id IN(current_setting('noura.cap_ai')::uuid,current_setting('noura.cap_bi')::uuid)) IS DISTINCT FROM current_setting('noura.cap_before') OR(SELECT jsonb_agg(to_jsonb(f) ORDER BY id)::text FROM public.catalog_foods f) IS DISTINCT FROM current_setting('noura.cap_catalog') THEN RAISE EXCEPTION 'Persisted fixtures/catalog changed';END IF;
 IF(SELECT count(*) FROM public.food_mutation_receipts WHERE idempotency_key IN((j->>'f')::uuid,(j->>'l')::uuid,(j->>'u')::uuid,(j->>'d')::uuid))<>4 OR EXISTS(SELECT 1 FROM public.food_mutation_receipts WHERE idempotency_key IN((j->>'c')::uuid,(j->>'s')::uuid)) OR(SELECT count(*) FROM public.user_foods WHERE id=current_setting('noura.cap_food')::uuid AND user_id=current_setting('noura.cap_bo')::uuid)<>1 THEN RAISE EXCEPTION 'Receipt/owner invariant';END IF;
END;$v$;
SELECT true AS simulated_claims_probe_pass,true AS private_search_isolated,true AS cross_owner_log_rejected,true AS same_payload_replay,true AS changed_payload_rejected,true AS stale_update_rejected,true AS only_new_row_updated_deleted,true AS persisted_fixtures_catalog_unchanged,false AS actual_jwt_rest_test;
ROLLBACK;
