/* =====================================================================
   11 - Customer processes that fire during the mirror load
   After the full delta transport, all customer processes (CCC_*) are in
   v10 and enabled. Inserts and updates by the mirror recipes raise the
   same events as in 9.2.2 (e.g. INSERT on Person), so processes such as
   CCC_Person_Create_SubIdentities, CCC_Person_Get_Headshot or the
   CCC_Workday_* processes are generated although their result already
   comes from 9.2.2 with the mirror. Run on [v10].
   ===================================================================== */

-- 1. Customer processes: base table, events, disabled flag, queued jobs
SELECT j.Name AS Process, t.TableName, j.NoGenerate,
       STRING_AGG(e.EventName, ', ') AS Events,
       (SELECT COUNT(*) FROM JobQueue q WHERE q.JobChainName = j.Name) AS QueuedJobs
FROM JobChain j
JOIN DialogTable t ON t.UID_DialogTable = j.UID_DialogTable
LEFT JOIN JobEventGen g ON g.UID_JobChain = j.UID_JobChain
LEFT JOIN QBMEvent e ON e.UID_QBMEvent = g.UID_QBMEvent
WHERE (j.UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR j.UID_JobChain LIKE 'CCC-%' OR j.Name LIKE 'CCC[_]%')
GROUP BY j.Name, t.TableName, j.NoGenerate, j.UID_JobChain
ORDER BY t.TableName, j.Name;

-- 2. Queued jobs per process (what is waiting now)
SELECT q.JobChainName, q.Ready2EXE, COUNT(*) AS Jobs, MIN(q.XDateInserted) AS FirstQueued
FROM JobQueue q
GROUP BY q.JobChainName, q.Ready2EXE
ORDER BY Jobs DESC;

-- 3. Identities by creator and type: rows not inserted by "Synchronization"
--    were created in v10 itself (e.g. sub-identities from a customer process)
SELECT p.XUserInserted, p.IdentityType, COUNT(*) AS N,
       MIN(p.XDateInserted) AS FirstInserted, MAX(p.XDateInserted) AS LastInserted
FROM Person p
GROUP BY p.XUserInserted, p.IdentityType
ORDER BY N DESC;

-- 4. Remove the queued jobs of the customer processes (test database only,
--    Job Service stopped; disable the processes first, see Step 0b)
-- DELETE FROM JobQueue
-- WHERE JobChainName IN ('CCC_Person_Create_SubIdentities', 'CCC_Person_Create_SubIdentity_PROD_Redo',
--                        'CCC_Person_Get_Headshot', 'CCC_Workday_Person_Department_Role_Assignment',
--                        'CCC_Workday_Person_Provision_AdditionalAccounts', 'CCC_Workday_Person_Provision_Phone');
