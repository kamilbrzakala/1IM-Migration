/* =====================================================================
   12 - Step 0b: disable ALL customer processes for the mirror phase
   After the full delta transport v10 has every customer process (CCC_*)
   enabled. Until go-live v10 must not act on its own (no sub-identities,
   Workday provisioning, imports, tickets, mails ...). Instead of choosing
   processes one by one, all customer processes are disabled
   (JobChain.NoGenerate = 1). The original state stays in 9.2.2 and is
   restored from there at go-live (section 5).

   Order: Job Service on all v10 servers stopped -> sections 1-4 on v10
   -> start the Job Service again -> run the recipes.
   The shipped processes from Step 0b (account automation, ITShopOwner)
   are disabled separately (sql/04, section 1).
   ===================================================================== */

-- 1. [v10] Overview: how many customer processes, how many enabled
SELECT COUNT(*) AS CustomerProcesses,
       SUM(CASE WHEN NoGenerate = 0 THEN 1 ELSE 0 END) AS Enabled,
       SUM(CASE WHEN NoGenerate = 1 THEN 1 ELSE 0 END) AS AlreadyDisabled
FROM JobChain
WHERE UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_JobChain LIKE 'CCC-%' OR Name LIKE 'CCC[_]%';

-- 2. [v10] Disable them (test the count of section 1 first)
-- BEGIN TRAN;
-- UPDATE JobChain
--    SET NoGenerate = 1, XDateUpdated = GETUTCDATE(), XUserUpdated = 'MirrorPhase'
--  WHERE (UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_JobChain LIKE 'CCC-%' OR Name LIKE 'CCC[_]%')
--    AND NoGenerate = 0;
-- -- rows affected must equal "Enabled" from section 1
-- COMMIT;   -- or ROLLBACK

-- 3. [v10] Check: no customer process left enabled (expected: 0 rows)
SELECT Name, NoGenerate
FROM JobChain
WHERE (UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_JobChain LIKE 'CCC-%' OR Name LIKE 'CCC[_]%')
  AND NoGenerate = 0
ORDER BY Name;

-- 4. [v10] Remove jobs of customer processes still in the queue
--    (after a restore there should be none; Job Service stopped)
-- DELETE q FROM JobQueue q
-- JOIN JobChain j ON j.Name = q.JobChainName
-- WHERE j.UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR j.UID_JobChain LIKE 'CCC-%' OR j.Name LIKE 'CCC[_]%';

-- 5. GO-LIVE [9.2.2]: generate statements that put every customer process
--    back to its 9.2.2 state; copy the column Stmt and run it on v10.
SELECT 'UPDATE JobChain SET NoGenerate = ' + CASE WHEN NoGenerate = 1 THEN '1' ELSE '0' END
       + ' WHERE UID_JobChain = ''' + UID_JobChain + ''';  -- ' + Name AS Stmt
FROM JobChain
WHERE UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_JobChain LIKE 'CCC-%' OR Name LIKE 'CCC[_]%'
ORDER BY Name;
