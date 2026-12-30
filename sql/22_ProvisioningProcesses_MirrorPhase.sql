/* =====================================================================
   22 - Provisioning processes of the target systems in the mirror phase
   RUN ON v10.

   Why: in the mirror phase v10 has no sync server for the target systems
   (by design: v10 must not provision before go-live). Every change of a
   membership or account that v10 calculates itself (recipe 7, recipe 9,
   dynamic roles) fires events such as "Assign" for UNSAccountBInUNSGroupB.
   The generated processes (e.g. VI_UnsAccountInGroup_Generic_Add) then
   freeze with "[810112] There is no server that can fulfill server mask
   and/or server selection script input".

   Fix: disable the event-driven processes of the target system tables
   (ADS*, AAD*, UNS*) for the mirror phase, delete the frozen jobs, and
   enable the processes again at go-live (section 5). The memberships
   themselves are already in the target systems (they come from 9.2.2),
   so nothing is lost by deleting these jobs.

   1  frozen jobs by process and cause
   2  enabled processes on target system tables (what section 3 disables)
   3  disable them (mark: XUserUpdated = 'MirrorPhaseProvisioning')
   4  delete the frozen jobs caused by the missing sync server
   5  go-live: enable exactly these processes again
   ===================================================================== */

SET NOCOUNT ON;

-- 1 frozen jobs by process and cause
SELECT j.JobChainName, j.TaskName,
       CASE WHEN j.ErrorMessages LIKE '%no server that can fulfill server mask%' THEN 'no sync server for the target system (expected in the mirror phase)'
            ELSE LEFT(j.ErrorMessages, 200) END AS Cause,
       COUNT(*) AS Jobs, MIN(j.XDateInserted) AS FirstJob, MAX(j.XDateInserted) AS LastJob
  FROM JobQueue j
 WHERE j.Ready2EXE = 'FROZEN'
 GROUP BY j.JobChainName, j.TaskName,
          CASE WHEN j.ErrorMessages LIKE '%no server that can fulfill server mask%' THEN 'no sync server for the target system (expected in the mirror phase)'
               ELSE LEFT(j.ErrorMessages, 200) END
 ORDER BY Jobs DESC;

-- 2 enabled event-driven processes on target system tables
SELECT DISTINCT t.TableName, e.EventName, c.Name AS Process, c.UID_JobChain
  FROM JobChain c
  JOIN JobEventGen g ON g.UID_JobChain = c.UID_JobChain
  JOIN QBMEvent e    ON e.UID_QBMEvent = g.UID_QBMEvent
  JOIN DialogTable t ON t.UID_DialogTable = e.UID_DialogTable
 WHERE (t.TableName LIKE 'ADS%' OR t.TableName LIKE 'AAD%' OR t.TableName LIKE 'UNS%')
   AND c.NoGenerate = 0
 ORDER BY t.TableName, e.EventName, c.Name;

-- 3 disable them for the mirror phase (run once, right after Step 0b / chapter 5)
UPDATE c SET NoGenerate = 1, XDateUpdated = GETUTCDATE(), XUserUpdated = 'MirrorPhaseProvisioning'
  FROM JobChain c
 WHERE c.NoGenerate = 0
   AND EXISTS (SELECT 1 FROM JobEventGen g
                 JOIN QBMEvent e    ON e.UID_QBMEvent = g.UID_QBMEvent
                 JOIN DialogTable t ON t.UID_DialogTable = e.UID_DialogTable
                WHERE g.UID_JobChain = c.UID_JobChain
                  AND (t.TableName LIKE 'ADS%' OR t.TableName LIKE 'AAD%' OR t.TableName LIKE 'UNS%'));
SELECT @@ROWCOUNT AS ProcessesDisabled;

-- 4 delete the frozen jobs caused by the missing sync server (after section 3)
--   (or in Job Queue Info: select the frozen jobs, right-click, Delete)
-- DELETE FROM JobQueue
--  WHERE Ready2EXE = 'FROZEN'
--    AND ErrorMessages LIKE '%no server that can fulfill server mask%';

-- 5 go-live (runbook 12.2): enable exactly the processes of section 3 again
-- UPDATE JobChain SET NoGenerate = 0, XDateUpdated = GETUTCDATE(), XUserUpdated = 'GoLive'
--  WHERE XUserUpdated = 'MirrorPhaseProvisioning' AND NoGenerate = 1;
