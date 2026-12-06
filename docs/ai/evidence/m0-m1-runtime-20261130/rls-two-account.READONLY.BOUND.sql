-- READ ONLY: SQL claims, not JWT/REST or mutation proof.
-- Verify actual noura-dev/wuhxwgbhioooibquvbrt project.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
DO $pre$
DECLARE d date;t timestamptz;ao uuid;bo uuid;ai uuid;bi uuid;n integer;r text;
BEGIN
 IF current_setting('transaction_read_only')<>'on' OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=current_user AND(rolsuper OR rolbypassrls)) THEN RAISE EXCEPTION 'Read-only trusted admin required';END IF;
 PERFORM set_config('noura.rls_date','2026-11-30',true);
 PERFORM set_config('noura.rls_start','2026-11-30T14:36:48.0126405Z',true);
 IF current_setting('noura.rls_date')!~'^\d{4}-\d{2}-\d{2}$' OR current_setting('noura.rls_start')!~'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}([.]\d{1,9})?Z$' THEN RAISE EXCEPTION 'PENDING_EXACT_RUNTIME_DATE_START_BINDING';END IF;
 d:=current_setting('noura.rls_date')::date;t:=current_setting('noura.rls_start')::timestamptz;
 IF NOT isfinite(t) OR t>transaction_timestamp() OR t<transaction_timestamp()-interval '24 hours' THEN RAISE EXCEPTION 'Fresh runtime start required';END IF;
 IF(SELECT count(*) FROM public.catalog_foods)<>6 OR(SELECT count(*) FROM public.catalog_foods WHERE catalog_key IN('starter-v1-c01','starter-v1-c02','starter-v1-c04','starter-v1-c16','starter-v1-c26','starter-v1-c39') AND review_status='published' AND retired_at IS NULL)<>6 THEN RAISE EXCEPTION 'Approved catalog fixture mismatch';END IF;
 SELECT count(*) INTO n FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=123.4567 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 IF n<>1 THEN RAISE EXCEPTION 'A runtime fixture not unique';END IF;
 SELECT e.user_id,e.id INTO ao,ai FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=123.4567 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 SELECT count(*) INTO n FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=234.5678 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 IF n<>1 THEN RAISE EXCEPTION 'B runtime fixture not unique';END IF;
 SELECT e.user_id,e.id INTO bo,bi FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=234.5678 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 IF ao IS NULL OR bo IS NULL OR ai IS NULL OR bi IS NULL OR ao=bo OR ai=bi THEN RAISE EXCEPTION 'Distinct app owners and rows required';END IF;
 PERFORM set_config('noura.rls_ao',ao::text,true);PERFORM set_config('noura.rls_bo',bo::text,true);
 PERFORM set_config('noura.rls_ai',ai::text,true);PERFORM set_config('noura.rls_bi',bi::text,true);
 FOREACH r IN ARRAY ARRAY['catalog_foods','catalog_food_aliases','catalog_food_portions','user_foods','user_food_aliases','user_food_portions','food_log_entries','food_mutation_receipts'] LOOP
  IF has_table_privilege('authenticated','public.'||r,'INSERT,UPDATE,DELETE') OR has_any_column_privilege('authenticated','public.'||r,'INSERT,UPDATE') THEN RAISE EXCEPTION 'Unexpected authenticated direct-write grant';END IF;
 END LOOP;
 IF has_table_privilege('authenticated','public.food_mutation_receipts','SELECT') OR has_any_column_privilege('authenticated','public.food_mutation_receipts','SELECT') THEN RAISE EXCEPTION 'Unexpected receipt read grant';END IF;
 PERFORM set_config('request.jwt.claim.sub','',true);PERFORM set_config('request.jwt.claim.role','',true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',ao,'role','authenticated')::text,true);
END;$pre$;
SET LOCAL ROLE authenticated;
DO $a$ BEGIN
 IF auth.uid() IS DISTINCT FROM current_setting('noura.rls_ao')::uuid OR(SELECT count(*) FROM public.food_log_entries WHERE id=current_setting('noura.rls_ai')::uuid)<>1 OR EXISTS(SELECT 1 FROM public.food_log_entries WHERE id=current_setting('noura.rls_bi')::uuid) OR(SELECT count(*) FROM public.profiles WHERE id=current_setting('noura.rls_ao')::uuid)<>1 OR EXISTS(SELECT 1 FROM public.profiles WHERE id=current_setting('noura.rls_bo')::uuid) OR(SELECT count(*) FROM public.catalog_foods)<>6 THEN RAISE EXCEPTION 'A row/profile/catalog isolation failed';END IF;
 PERFORM set_config('noura.rls_a','PASS',true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('noura.rls_bo'),'role','authenticated')::text,true);
END;$a$;
DO $b$ BEGIN
 IF auth.uid() IS DISTINCT FROM current_setting('noura.rls_bo')::uuid OR(SELECT count(*) FROM public.food_log_entries WHERE id=current_setting('noura.rls_bi')::uuid)<>1 OR EXISTS(SELECT 1 FROM public.food_log_entries WHERE id=current_setting('noura.rls_ai')::uuid) OR(SELECT count(*) FROM public.profiles WHERE id=current_setting('noura.rls_bo')::uuid)<>1 OR EXISTS(SELECT 1 FROM public.profiles WHERE id=current_setting('noura.rls_ao')::uuid) OR(SELECT count(*) FROM public.catalog_foods)<>6 THEN RAISE EXCEPTION 'B row/profile/catalog isolation failed';END IF;
 PERFORM set_config('noura.rls_b','PASS',true);
 PERFORM set_config('request.jwt.claims','{}',true);
 IF auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Empty claims required';END IF;
 BEGIN PERFORM 1 FROM public.search_foods('',1,0);RAISE EXCEPTION 'Expected missing-auth rejection';EXCEPTION WHEN SQLSTATE '28000' THEN PERFORM set_config('noura.rls_empty_auth','PASS',true);END;
END;$b$;
SET LOCAL ROLE anon;
DO $anon$ BEGIN
 IF auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Anon empty claims required';END IF;
 BEGIN PERFORM 1 FROM public.food_log_entries LIMIT 1;RAISE EXCEPTION 'Expected private row SELECT denial';EXCEPTION WHEN insufficient_privilege THEN PERFORM set_config('noura.rls_anon_rows','PASS',true);END;
 BEGIN PERFORM 1 FROM public.profiles LIMIT 1;RAISE EXCEPTION 'Expected profile SELECT denial';EXCEPTION WHEN insufficient_privilege THEN PERFORM set_config('noura.rls_anon_profile','PASS',true);END;
 BEGIN PERFORM 1 FROM public.search_foods('',1,0);RAISE EXCEPTION 'Expected anon RPC EXECUTE denial';EXCEPTION WHEN insufficient_privilege THEN PERFORM set_config('noura.rls_anon_rpc','PASS',true);END;
END;$anon$;
RESET ROLE;
SELECT current_setting('noura.rls_a',true)='PASS' AS simulated_a_isolated,
current_setting('noura.rls_b',true)='PASS' AS simulated_b_isolated,
current_setting('noura.rls_empty_auth',true)='PASS' AS authenticated_empty_claims_28000,
current_setting('noura.rls_anon_rows',true)='PASS' AS anon_diary_42501,
current_setting('noura.rls_anon_profile',true)='PASS' AS anon_profile_42501,
current_setting('noura.rls_anon_rpc',true)='PASS' AS anon_rpc_42501,
true AS no_direct_food_write_or_ledger_read_grants,true AS catalog_visible_to_both,
true AS simulated_sql_claims_only,false AS actual_b_jwt_rest_proof,false AS mutating_rpc_tested;
ROLLBACK;
