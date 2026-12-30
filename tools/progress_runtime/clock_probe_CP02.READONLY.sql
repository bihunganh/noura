-- PROPOSAL ONLY: CP02; not executed; explicit clock-probe approval required.
SELECT jsonb_build_object(
  'protocol', 'noura-m3-clock-sample-v1',
  'sample_id', 'CP02',
  'sample_nonce', '9ae5bcc6-b4af-46f8-a629-561ada86d383',
  'server_utc', to_char(clock_timestamp() AT TIME ZONE 'UTC',
    'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
) AS clock_probe;
