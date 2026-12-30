-- PROPOSAL ONLY: CP03; not executed; explicit clock-probe approval required.
SELECT jsonb_build_object(
  'protocol', 'noura-m3-clock-sample-v1',
  'sample_id', 'CP03',
  'sample_nonce', 'fbdca235-ef98-43c6-86fd-7df672696f28',
  'server_utc', to_char(clock_timestamp() AT TIME ZONE 'UTC',
    'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
) AS clock_probe;
