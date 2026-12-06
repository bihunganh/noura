-- READ ONLY synthetic fixture snapshots; verify actual noura-dev/wuhxwgbhioooibquvbrt project.
-- This is NOT a whole-day aggregate, real-JWT or mutating-RPC probe.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
DO $pre$
DECLARE d date;t timestamptz;n integer;a public.food_log_entries%ROWTYPE;b public.food_log_entries%ROWTYPE;r public.food_log_entries%ROWTYPE;
BEGIN
 IF current_setting('transaction_read_only')<>'on' OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=current_user AND(rolsuper OR rolbypassrls)) THEN RAISE EXCEPTION 'Read-only trusted admin required';END IF;
 PERFORM set_config('noura.snap_date','2026-11-30',true);PERFORM set_config('noura.snap_start','2026-11-30T14:36:48.0126405Z',true);
 d:=current_setting('noura.snap_date')::date;t:=current_setting('noura.snap_start')::timestamptz;
 IF NOT isfinite(t) OR t>transaction_timestamp() OR transaction_timestamp()-t>=interval '24 hours' THEN RAISE EXCEPTION 'Fresh bounded runtime start required';END IF;
 IF(SELECT count(*) FROM public.catalog_foods WHERE catalog_key='starter-v1-c01' AND review_status='published' AND retired_at IS NULL AND source_type='usda_fdc' AND source_reference='fdc:2646170' AND source_version='Foundation Foods, April 2026' AND calories_per_100g=112 AND protein_per_100g=22.5 AND carbohydrate_per_100g=0.000 AND fat_per_100g=1.93)<>1 THEN RAISE EXCEPTION 'Approved c01 source mismatch';END IF;
 SELECT count(*) INTO n FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=123.4567 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 IF n<>1 THEN RAISE EXCEPTION 'A synthetic fixture not unique';END IF;
 SELECT e.* INTO a FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=123.4567 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 SELECT count(*) INTO n FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=234.5678 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 IF n<>1 THEN RAISE EXCEPTION 'B synthetic fixture not unique';END IF;
 SELECT e.* INTO b FROM public.food_log_entries e JOIN public.catalog_foods f ON f.id=e.catalog_food_id WHERE f.catalog_key='starter-v1-c01' AND e.diary_date=d AND e.quantity_grams=234.5678 AND e.logged_at>=t AND e.logged_at<=transaction_timestamp();
 IF a.user_id IS NULL OR b.user_id IS NULL OR a.id IS NULL OR b.id IS NULL OR a.user_id=b.user_id OR a.id=b.id THEN RAISE EXCEPTION 'Distinct owners and fixtures required';END IF;
 FOR r IN SELECT * FROM public.food_log_entries WHERE id IN(a.id,b.id) LOOP
  IF r.source_kind_snapshot<>'catalog' OR r.source_reference_snapshot<>'fdc:2646170' OR r.source_version_snapshot<>'Foundation Foods, April 2026' OR r.calories_per_100g_snapshot<>112 OR r.protein_per_100g_snapshot<>22.5 OR r.carbohydrate_per_100g_snapshot<>0.000 OR r.fat_per_100g_snapshot<>1.93 OR r.calories_snapshot<>round(112::numeric*r.quantity_grams/100,4) OR r.protein_snapshot<>round(22.5::numeric*r.quantity_grams/100,4) OR r.carbohydrate_snapshot<>round(0.000::numeric*r.quantity_grams/100,4) OR r.fat_snapshot<>round(1.93::numeric*r.quantity_grams/100,4) OR((r.meal_kind='meal' AND r.meal_number BETWEEN 1 AND 8) OR(r.meal_kind='snack' AND r.meal_number IS NULL)) IS NOT TRUE THEN RAISE EXCEPTION 'Synthetic snapshot equality failed';END IF;
 END LOOP;
 PERFORM set_config('noura.snap_a',a.id::text,true);PERFORM set_config('noura.snap_b',b.id::text,true);
END;$pre$;
WITH fixtures AS(
 SELECT 'A'::text AS label,123.4567::numeric AS expected_grams,current_setting('noura.snap_a')::uuid AS log_id
 UNION ALL SELECT 'B',234.5678::numeric,current_setting('noura.snap_b')::uuid
)
SELECT f.label,e.diary_date,e.meal_kind,e.meal_number,
 e.quantity_grams::text AS grams,e.calories_snapshot::text AS kcal,
 e.protein_snapshot::text AS protein,e.carbohydrate_snapshot::text AS carb,e.fat_snapshot::text AS fat,
 round(112::numeric*f.expected_grams/100,4)::text AS expected_kcal,
 round(22.5::numeric*f.expected_grams/100,4)::text AS expected_protein,
 round(0.000::numeric*f.expected_grams/100,4)::text AS expected_carb,
 round(1.93::numeric*f.expected_grams/100,4)::text AS expected_fat,
 e.diary_date=current_setting('noura.snap_date')::date AS date_matches,
 e.quantity_grams=f.expected_grams AS grams_match,
 e.calories_snapshot=round(112::numeric*f.expected_grams/100,4) AS kcal_match,
 e.protein_snapshot=round(22.5::numeric*f.expected_grams/100,4) AS protein_match,
 e.carbohydrate_snapshot=round(0.000::numeric*f.expected_grams/100,4) AS carb_match,
 e.fat_snapshot=round(1.93::numeric*f.expected_grams/100,4) AS fat_match,
 e.calories_per_100g_snapshot=112 AND e.protein_per_100g_snapshot=22.5 AND e.carbohydrate_per_100g_snapshot=0.000 AND e.fat_per_100g_snapshot=1.93 AS source_basis_matches,
 ((e.meal_kind='meal' AND e.meal_number BETWEEN 1 AND 8) OR(e.meal_kind='snack' AND e.meal_number IS NULL)) IS TRUE AS meal_valid,
 true AS distinct_owners_verified
FROM fixtures f JOIN public.food_log_entries e ON e.id=f.log_id ORDER BY f.label;
ROLLBACK;
