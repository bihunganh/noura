BEGIN READ ONLY;
DO $guard$ BEGIN IF current_setting('transaction_read_only')<>'on' OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=current_user AND(rolsuper OR rolbypassrls)) THEN RAISE EXCEPTION 'Read-only trusted admin required';END IF;END;$guard$;
SELECT NOT EXISTS(SELECT 1 FROM public.user_foods WHERE display_name='TEST_ONLY_NOURA_ROLLBACK_e593e55dd9f142608e44dfed504445bb') AS synthetic_food_absent,NOT EXISTS(SELECT 1 FROM public.food_mutation_receipts WHERE idempotency_key IN('866f9c55-b190-4cd5-9932-82c9a97aabcb'::uuid,'01967298-3d7f-459d-a0f7-8088a62ecdc8'::uuid,'ac5bb4e6-b0ee-4ebc-98ae-0446296169f8'::uuid,'0c99a382-b3bd-44a1-8be0-cb54f4266010'::uuid,'bad35f6b-cf48-4c23-a84e-aca48f2a00f6'::uuid,'94c729df-a862-489f-8c20-099169d20a66'::uuid)) AS probe_receipts_absent;
ROLLBACK;
