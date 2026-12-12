-- PROPOSAL ONLY: CP01; not executed; explicit clock-probe approval required.
SELECT jsonb_build_object(
  'protocol', 'noura-m3-clock-sample-v1',
  'sample_id', 'CP01',
  'sample_nonce', '97ff0053-249a-4589-a7f6-8cb988b9d213',
  'server_utc', to_char(clock_timestamp() AT TIME ZONE 'UTC',
    'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
) AS clock_probe;
