BEGIN READ ONLY;
DO $g$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=current_user AND(rolsuper OR rolbypassrls)) THEN RAISE EXCEPTION 'Trusted admin required';END IF;END;$g$;
SELECT NOT EXISTS(SELECT 1 FROM public.user_foods WHERE display_name='TEST_ONLY_NOURA_V3_FOOD_fbb01d96131449faad96d0d5d699899a') AS food_absent,NOT EXISTS(SELECT 1 FROM public.user_food_aliases WHERE alias_text='TEST_ONLY_NOURA_V3_ALIAS_4e35feb18e7e402b9e969c609311328f') AS alias_absent,NOT EXISTS(SELECT 1 FROM public.food_mutation_receipts WHERE idempotency_key IN('b884812b-c8f3-4f0c-a11d-a8e71d17cf89'::uuid,'942dfc30-2f06-44d6-8c15-7da0304671fa'::uuid,'2d907950-4092-4260-92f6-050ae0f75f96'::uuid,'dbb9d588-667e-43ac-95ad-8fc867984154'::uuid)) AS receipts_absent;
ROLLBACK;
