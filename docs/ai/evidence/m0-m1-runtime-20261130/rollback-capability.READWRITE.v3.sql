-- v3 supplement: private alias isolation and old saved snapshot versus changed private source.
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
 IF EXISTS(SELECT 1 FROM public.user_food_aliases WHERE alias_text='TEST_ONLY_NOURA_V3_ALIAS_4e35feb18e7e402b9e969c609311328f') OR EXISTS(SELECT 1 FROM public.user_foods WHERE display_name='TEST_ONLY_NOURA_V3_FOOD_fbb01d96131449faad96d0d5d699899a') OR EXISTS(SELECT 1 FROM public.food_mutation_receipts WHERE idempotency_key IN('b884812b-c8f3-4f0c-a11d-a8e71d17cf89'::uuid,'942dfc30-2f06-44d6-8c15-7da0304671fa'::uuid,'2d907950-4092-4260-92f6-050ae0f75f96'::uuid,'dbb9d588-667e-43ac-95ad-8fc867984154'::uuid)) THEN RAISE EXCEPTION 'Fresh probe identifiers required';END IF;
 PERFORM set_config('noura.cap_meta','{"name":"TEST_ONLY_NOURA_V3_FOOD_fbb01d96131449faad96d0d5d699899a","alias":"TEST_ONLY_NOURA_V3_ALIAS_4e35feb18e7e402b9e969c609311328f","f":"b884812b-c8f3-4f0c-a11d-a8e71d17cf89","l":"942dfc30-2f06-44d6-8c15-7da0304671fa","u":"2d907950-4092-4260-92f6-050ae0f75f96","r":"dbb9d588-667e-43ac-95ad-8fc867984154"}',true);PERFORM set_config('noura.cap_date',d::text,true);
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
DO $b$ DECLARE j jsonb:=current_setting('noura.cap_meta')::jsonb;d date:=current_setting('noura.cap_date')::date;f uuid;l uuid;r record;BEGIN
 IF auth.uid() IS DISTINCT FROM current_setting('noura.cap_bo')::uuid THEN RAISE EXCEPTION 'B claims';END IF;
 SELECT * INTO r FROM public.save_user_food(NULL,NULL,j->>'name',NULL,'per_100g',100,20,10,1,NULL,NULL,NULL,NULL,ARRAY[j->>'alias'],(j->>'f')::uuid);f:=r.resource_id;
 IF f IS NULL OR r.result_version IS DISTINCT FROM 1 OR r.replayed IS NOT FALSE OR(SELECT count(*) FROM public.search_foods(j->>'alias',20,0) WHERE source_kind='user' AND food_id=f AND match_rank=3)<>1 THEN RAISE EXCEPTION 'Positive private alias match';END IF;
 SELECT * INTO r FROM public.log_food_entry(NULL,NULL,f,NULL,75,d,'meal',1,NULL,(j->>'l')::uuid);l:=r.resource_id;
 IF l IS NULL OR l IN(current_setting('noura.cap_ai')::uuid,current_setting('noura.cap_bi')::uuid) OR r.result_version IS DISTINCT FROM 1 OR(SELECT count(*) FROM public.food_log_entries WHERE id=l AND user_id=auth.uid() AND user_food_id=f AND source_version_snapshot='1' AND calories_snapshot=75 AND carbohydrate_snapshot=15 AND protein_snapshot=7.5 AND fat_snapshot=0.75)<>1 THEN RAISE EXCEPTION 'Initial saved private snapshot';END IF;
 PERFORM set_config('noura.cap_oldlog',(SELECT to_jsonb(e)::text FROM public.food_log_entries e WHERE id=l),true);
 SELECT * INTO r FROM public.save_user_food(f,1,j->>'name',NULL,'per_100g',200,40,20,2,NULL,NULL,NULL,NULL,ARRAY[j->>'alias'],(j->>'u')::uuid);
 IF r.resource_id IS DISTINCT FROM f OR r.result_version IS DISTINCT FROM 2 OR(SELECT count(*) FROM public.user_foods WHERE id=f AND version=2 AND calories_per_100g=200 AND carbohydrate_per_100g=40 AND protein_per_100g=20 AND fat_per_100g=2)<>1 OR(SELECT to_jsonb(e)::text FROM public.food_log_entries e WHERE id=l) IS DISTINCT FROM current_setting('noura.cap_oldlog') THEN RAISE EXCEPTION 'Old snapshot changed with source';END IF;
 PERFORM set_config('noura.cap_old_verified','PASS',true);
 SELECT * INTO r FROM public.update_food_log_entry(l,1,NULL,NULL,f,NULL,75,d,'meal',1,NULL,(j->>'r')::uuid);
 IF r.resource_id IS DISTINCT FROM l OR r.result_version IS DISTINCT FROM 2 OR(SELECT count(*) FROM public.food_log_entries WHERE id=l AND version=2 AND source_version_snapshot='2' AND calories_snapshot=150 AND carbohydrate_snapshot=30 AND protein_snapshot=15 AND fat_snapshot=1.5)<>1 THEN RAISE EXCEPTION 'Explicit edit did not resnapshot current source';END IF;
 PERFORM set_config('noura.cap_food',f::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('noura.cap_ao'),'role','authenticated')::text,true);
END;$b$;
DO $a$ DECLARE j jsonb:=current_setting('noura.cap_meta')::jsonb;BEGIN
 IF auth.uid() IS DISTINCT FROM current_setting('noura.cap_ao')::uuid OR EXISTS(SELECT 1 FROM public.search_foods(j->>'alias',20,0) WHERE source_kind='user' AND food_id=current_setting('noura.cap_food')::uuid) OR EXISTS(SELECT 1 FROM public.user_food_aliases WHERE user_food_id=current_setting('noura.cap_food')::uuid) THEN RAISE EXCEPTION 'A private alias visibility';END IF;
END;$a$;
RESET ROLE;
DO $v$ DECLARE j jsonb:=current_setting('noura.cap_meta')::jsonb;BEGIN
 IF(SELECT jsonb_agg(to_jsonb(e) ORDER BY id)::text FROM public.food_log_entries e WHERE id IN(current_setting('noura.cap_ai')::uuid,current_setting('noura.cap_bi')::uuid)) IS DISTINCT FROM current_setting('noura.cap_before') OR(SELECT jsonb_agg(to_jsonb(f) ORDER BY id)::text FROM public.catalog_foods f) IS DISTINCT FROM current_setting('noura.cap_catalog') OR(SELECT count(*) FROM public.catalog_food_aliases)<>0 OR(SELECT count(*) FROM public.catalog_food_portions)<>0 THEN RAISE EXCEPTION 'Persisted data/catalog changed';END IF;
 IF(SELECT count(*) FROM public.food_mutation_receipts WHERE idempotency_key IN((j->>'f')::uuid,(j->>'l')::uuid,(j->>'u')::uuid,(j->>'r')::uuid) AND user_id=current_setting('noura.cap_bo')::uuid)<>4 OR current_setting('noura.cap_old_verified')<>'PASS' THEN RAISE EXCEPTION 'Receipts/snapshot invariant';END IF;
END;$v$;
SELECT true AS b_private_alias_found,true AS a_private_alias_hidden,true AS private_source_changed_v1_to_v2,true AS entire_old_log_unchanged_until_explicit_edit,true AS old_snapshot_retained_v1_values,true AS explicit_edit_resnapshots_v2_source,true AS native_fixtures_catalog_unchanged,true AS four_expected_receipts,false AS actual_jwt_rest_test;
ROLLBACK;
