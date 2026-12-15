# OIM 9.2.2 -> 10 migration: analysis and check queries

Each query is marked with the database it runs on: [9.2.2] (source) or [v10] (target).

| File | Content |
|---|---|
| 01_ImportSource_LimitedValues.sql | Step 0e: import sources in use, copy of customer limited values, check in v10 |
| 02_Departments_Outstanding.sql | Outstanding vs. deleted departments, identities in outstanding departments |
| 03_Mirror_SyncLog_Review.sql | Mirror run errors and counts from the DPRJournal tables |
| 04_MirrorPhase_AccountAutomation.sql | Step 0d check, accounts created/changed by v10, job queue cleanup |
| 05_TargetSystems_DataChecks.sql | Target system data that v10 rejects or the mirror skips |
| 09_DialogTable_ChangedScripts.sql | Step 0c: customer-changed table scripts (OnSaving etc.) found by comparing with a clean v10 |
| 10_Attestation_CustomerConfig.sql | Recipe 8: customer attestation configuration in 9.2.2 vs. v10, what is not copied |
