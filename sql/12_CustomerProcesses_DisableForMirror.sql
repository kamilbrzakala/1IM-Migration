/* =====================================================================
   12 - Step 0b: disable ALL customer processes for the mirror phase
   After the full delta transport v10 has every customer process (CCC_*)
   enabled. Until go-live v10 must not act on its own (no sub-identities,
   Workday provisioning, imports, tickets, mails ...). Instead of choosing
   processes one by one, all customer processes are disabled
   (JobChain.NoGenerate = 1). The original state stays in 9.2.2 and is
   restored from there at go-live (sql/13).

   RUN ON v10 ONLY.

   When: right after the full delta transport, BEFORE the first recipe.
   Run section 1 (count), section 2 (disable), section 3 (check: no rows),
   then start the recipes.
   The shipped processes from Step 0b (account automation, ITShopOwner)
   are disabled separately (sql/04, section 1).
   ===================================================================== */

-- 1. [v10] Overview: how many customer processes, how many enabled
SELECT COUNT(*) AS CustomerProcesses,
       SUM(CASE WHEN NoGenerate = 0 THEN 1 ELSE 0 END) AS Enabled,
       SUM(CASE WHEN NoGenerate = 1 THEN 1 ELSE 0 END) AS AlreadyDisabled
FROM JobChain
WHERE UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_JobChain LIKE 'CCC-%' OR Name LIKE 'CCC[_]%';

-- 2. [v10] Disable them
UPDATE JobChain
   SET NoGenerate = 1, XDateUpdated = GETUTCDATE(), XUserUpdated = 'MirrorPhase'
 WHERE (UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_JobChain LIKE 'CCC-%' OR Name LIKE 'CCC[_]%')
   AND NoGenerate = 0;

-- 3. [v10] Check: no customer process left enabled (expected: 0 rows)
SELECT Name, NoGenerate
FROM JobChain
WHERE (UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_JobChain LIKE 'CCC-%' OR Name LIKE 'CCC[_]%')
  AND NoGenerate = 0
ORDER BY Name;

-- 4. [v10] Only if a recipe already ran while the customer processes were
--    enabled: remove their queued jobs
-- DELETE q FROM JobQueue q
-- JOIN JobChain j ON j.Name = q.JobChainName
-- WHERE j.UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR j.UID_JobChain LIKE 'CCC-%' OR j.Name LIKE 'CCC[_]%';
