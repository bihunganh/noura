# Native checkpoint oracle — model only

`progress_native_checkpoints.py` independently checks the fixed native harness
protocol. It never invokes ADB, creates an AVD, starts a process on Android,
installs an APK, connects to Auth/DEV, opens a product queue or creates Storage.

Expected sequence: 28 app checkpoints plus six observed process-end barriers and
one orderly reboot barrier, across eight process instances. Checks include exact
synthetic canonical row SHA256, action/window ordering, instance/PID/sequence,
strictly increasing host capture ticks, boot boundaries, FULL/schema marker,
lookup/accepted-synthetic-execute counters, partition hashes and the closed gate.
`instance_id` comes from the Activity; a changed Activity alone is not process
death. External capture must separately demonstrate old PID absence. Boot IDs
and host ticks are added by the future capture driver, not emitted by the APK.

Default invocation validates a generated, explicitly synthetic model. The only
accepted kind is `SYNTHETIC_NATIVE_CHECKPOINT_MODEL`; a fake live label is rejected.
The output is always `MODEL_VALIDATED_NOT_NATIVE_PASS`, with NP01–NP08 NOT_RUN.
It cannot finalize or award native PASS, even for perfect fabricated events.

The actual ADB capture/install runner is still a later step. It must enforce
source/APK/target pins, one-shot authorization, package-only actions, serial,
process absence/boot provenance, bounded polling, failure stop and no cleanup.
Do not infer native persistence or real receipt behavior from this pure model.

The target proposal uses an already installed API35 Google APIs x86_64 image.
No AVD or runtime target has been created or selected. Creating/starting the AVD,
installing/launching the APK and process/reboot actions need separate approval.
