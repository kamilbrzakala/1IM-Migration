/* =====================================================================
   06 - Recipe 3 errors: service categories (AccProductGroup)
   "Value in field Full name must be unique. Object X already has this value (X)"

   Meaning: v10 already has a service category with the same Full name
   as the 9.2.2 row, but with a different UID. The insert fails.
   Run section 1-2 on v10, section 3 on 9.2.2.
   ===================================================================== */

-- ---------------------------------------------------------------------
-- 1. v10: who created the rows that block the insert?
--    Expected after a clean run: only Synchronization (recipe 3).
-- ---------------------------------------------------------------------
SELECT XUserInserted,
       COUNT(*)            AS N,
       MIN(XDateInserted)  AS FirstInserted,
       MAX(XDateInserted)  AS LastInserted
FROM AccProductGroup
GROUP BY XUserInserted
ORDER BY N DESC;

-- ---------------------------------------------------------------------
-- 1b. v10: the rows created by something other than Synchronization
--     (e.g. QBM_PBufferT_ProcessInsert). Check whether any of them has
--     the same FullPath as a 9.2.2 row.
-- ---------------------------------------------------------------------
SELECT UID_AccProductGroup, FullPath, XMarkedForDeletion, XUserInserted, XDateInserted,
       (SELECT COUNT(*) FROM AccProduct p WHERE p.UID_AccProductGroup = g.UID_AccProductGroup) AS ProductsPointingHere
FROM AccProductGroup g
WHERE g.XUserInserted <> 'Synchronization'
ORDER BY g.XDateInserted;

-- ---------------------------------------------------------------------
-- 2. v10: duplicate Full names inside v10 itself (should be 0 rows)
-- ---------------------------------------------------------------------
SELECT FullPath,
       COUNT(*)                                  AS N,
       STRING_AGG(UID_AccProductGroup, ', ')     AS UIDs
FROM AccProductGroup
GROUP BY FullPath
HAVING COUNT(*) > 1
ORDER BY FullPath;

-- ---------------------------------------------------------------------
-- 3. 9.2.2 (run on the SOURCE): UID of every service category.
--    Copy the result (or the UID / FullPath columns) and compare with
--    section 4 on v10.
-- ---------------------------------------------------------------------
SELECT UID_AccProductGroup, FullPath, XMarkedForDeletion
FROM AccProductGroup
ORDER BY FullPath;

-- ---------------------------------------------------------------------
-- 4. v10: the rows that block the insert, with their UID and creator.
--    Replace the list with the FullPaths from the error (or paste the
--    result of section 3 in a temp table and join it).
-- ---------------------------------------------------------------------
SELECT g.UID_AccProductGroup, g.FullPath, g.XMarkedForDeletion,
       g.XUserInserted, g.XDateInserted,
       (SELECT COUNT(*) FROM AccProduct p WHERE p.UID_AccProductGroup = g.UID_AccProductGroup) AS ProductsPointingHere
FROM AccProductGroup g
WHERE g.FullPath IN ('AAAP', 'Accounts', 'ACH', 'AHP', 'ALM', 'Alteryx', 'Ansible', 'App',
                     'Appworx', 'ARC', 'AWS', 'Azure', 'AzureDevOps', 'Billing', 'Blackberry')
ORDER BY g.FullPath;
-- Full list of names from the error log: see the comment at the end of this file.

-- ---------------------------------------------------------------------
-- 5. v10: service categories with a UID that is not in 9.2.2
--    (run section 3 on 9.2.2 first and paste its UIDs into the VALUES list)
-- ---------------------------------------------------------------------
-- SELECT g.UID_AccProductGroup, g.FullPath, g.XUserInserted
-- FROM AccProductGroup g
-- WHERE g.UID_AccProductGroup NOT IN ( /* UIDs from 9.2.2 section 3 */ );

-- ---------------------------------------------------------------------
-- 6. v10: how often each service category appears in the DPR journal
--    of the last run of recipe 3. Set @Project to the project name.
--    The sync log must be enabled, otherwise DPRJournalObject is empty.
-- ---------------------------------------------------------------------
-- 6a. objects written more than once in the same run
DECLARE @Project nvarchar(200) = N'%3 Roles%';
WITH j AS (
  SELECT TOP 1 j.UID_DPRJournal
  FROM DPRJournal j
  JOIN DPRProjectionConfig c ON c.UID_DPRProjectionConfig = j.UID_DPRProjectionConfig
  JOIN DPRShell s           ON s.UID_DPRShell = c.UID_DPRShell
  WHERE s.DisplayName LIKE @Project
  ORDER BY j.CreationTime DESC)
SELECT o.SchemaTypeName, o.ObjectDisplay, o.ObjectIdentifier,
       COUNT(*)                                                            AS Entries,
       SUM(CASE WHEN o.Method = 'Insert' THEN 1 ELSE 0 END)                AS Inserts,
       SUM(CASE WHEN o.Method = 'Update' THEN 1 ELSE 0 END)                AS Updates,
       SUM(CASE WHEN o.UID_DPRJournalFailure IS NOT NULL THEN 1 ELSE 0 END) AS Failed,
       STRING_AGG(o.Method, ',')                                           AS Methods
FROM j JOIN DPRJournalObject o ON o.UID_DPRJournal = j.UID_DPRJournal
WHERE o.SchemaTypeName LIKE 'AccProductGroup%'
GROUP BY o.SchemaTypeName, o.ObjectDisplay, o.ObjectIdentifier
HAVING COUNT(*) > 1
ORDER BY Entries DESC, o.ObjectDisplay;

-- 6b. failures per service category and step (which step fails: main or _Refs)
WITH j AS (
  SELECT TOP 1 j.UID_DPRJournal
  FROM DPRJournal j
  JOIN DPRProjectionConfig c ON c.UID_DPRProjectionConfig = j.UID_DPRProjectionConfig
  JOIN DPRShell s           ON s.UID_DPRShell = c.UID_DPRShell
  WHERE s.DisplayName LIKE @Project
  ORDER BY j.CreationTime DESC)
SELECT f.ProjectionStepDisplay, f.ObjectDisplay, f.ObjectIdentifier,
       COUNT(*)                 AS Failures,
       MIN(LEFT(f.Reason, 200)) AS FirstReason
FROM j JOIN DPRJournalFailure f ON f.UID_DPRJournal = j.UID_DPRJournal
WHERE f.SchemaTypeName LIKE 'AccProductGroup%'
GROUP BY f.ProjectionStepDisplay, f.ObjectDisplay, f.ObjectIdentifier
ORDER BY f.ObjectDisplay, f.ProjectionStepDisplay;

-- ---------------------------------------------------------------------
-- 7. CAUSE CHECK - run on 9.2.2.
--    The parent column of a hierarchy (UID_AccProductGroupParent etc.)
--    points to the same table, so the template sets it in the _Refs step
--    at the end of the run. On insert every row is created at the top
--    level, so its FullPath is only its own name (e.g. "AWS"). FullPath
--    must be unique: the first "AWS" goes in, every other "AWS" fails
--    with 810076, and its _Refs update then fails with 810029.
--    7a: per hierarchy table, names used more than once (the rows that
--        fail). MaxSameName = runs needed until all rows are in.
-- ---------------------------------------------------------------------
WITH x AS (
  SELECT 'AccProductGroup' AS TableName, Ident_AccProductGroup AS Name FROM AccProductGroup WHERE XMarkedForDeletion & 1 = 0
  UNION ALL SELECT 'AERole',     Ident_AERole   FROM AERole     WHERE XMarkedForDeletion & 1 = 0
  UNION ALL SELECT 'Org',        Ident_Org      FROM Org        WHERE XMarkedForDeletion & 1 = 0
  UNION ALL SELECT 'Department', DepartmentName FROM Department WHERE XMarkedForDeletion & 1 = 0
  UNION ALL SELECT 'Locality',   Ident_Locality FROM Locality   WHERE XMarkedForDeletion & 1 = 0)
SELECT TableName,
       COUNT(*) AS NamesUsedMoreThanOnce,
       SUM(N)   AS RowsWithSuchName,
       MAX(N)   AS MaxSameName
FROM (SELECT TableName, Name, COUNT(*) AS N FROM x GROUP BY TableName, Name HAVING COUNT(*) > 1) g
GROUP BY TableName
ORDER BY TableName;

-- 7b: service categories that share a name, with their full path in 9.2.2
SELECT g.Ident_AccProductGroup, g.FullPath, g.UID_AccProductGroup
FROM AccProductGroup g
WHERE g.XMarkedForDeletion & 1 = 0
  AND g.Ident_AccProductGroup IN (SELECT Ident_AccProductGroup FROM AccProductGroup
                                  WHERE XMarkedForDeletion & 1 = 0
                                  GROUP BY Ident_AccProductGroup HAVING COUNT(*) > 1)
ORDER BY g.Ident_AccProductGroup, g.FullPath;

-- 7c: v10 after a run - rows still at the top level although they have a
--     parent in 9.2.2 show FullPath = Ident (parent not set yet)
SELECT UID_AccProductGroup, Ident_AccProductGroup, FullPath, UID_AccProductGroupParent
FROM AccProductGroup
WHERE UID_AccProductGroupParent IS NULL
  AND UID_AccProductGroup NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%'
ORDER BY Ident_AccProductGroup;

-- ---------------------------------------------------------------------
-- 8. Errors that stay after several runs. Run on BOTH databases.
--    If 9.2.2 has a top-level category X and also a deeper one named X,
--    the deeper one is always inserted at the top level and always hits
--    the real top-level X - rerunning never helps.
--    Also shows a v10 row stuck at the top because its parent is not copied.
-- ---------------------------------------------------------------------
SELECT g.UID_AccProductGroup, g.Ident_AccProductGroup, g.FullPath, g.XMarkedForDeletion,
       g.UID_AccProductGroupParent, p.FullPath AS ParentPath, p.XMarkedForDeletion AS ParentDeleted
FROM AccProductGroup g
LEFT JOIN AccProductGroup p ON p.UID_AccProductGroup = g.UID_AccProductGroupParent
WHERE g.Ident_AccProductGroup IN (N'Person Accounts', N'Prod/Files/MPFprovider/Mod')
   OR g.FullPath IN (N'Person Accounts', N'Prod/Files/MPFprovider/Mod')
ORDER BY g.Ident_AccProductGroup, g.FullPath;

/* Full list of names in the 810076 errors (recipe 3 run, 10 Dec 2026):
   AAAP, Accounts, ACH, AHP, alm, Alteryx, Ansible, App, Appworx, ARC, AWS, Azure,
   AzureDevOps, Billing, Blackberry, BlackLine, brcsystems, Budget, CAMP, CCRS,
   Certification, Checkmarx, CIS, Citrix, CMS, Collateral, Control-M, corel5, CRM,
   CRS, Crystal Ent - BVR, Crystal Ent - Purchasing, CSAP, DataBricks, dbAnalytix,
   dbbr, Dev/App/Databricks/AIMLInternal, Dev/Server/FHCAPSNOWMD21/Remote, Docebo,
   Docebo Test, Docker, DocuSign, eBanking, eMPF, eMPFLOS, eNegotiated, EUC,
   EventViewer, Evolv, ExtranetApps, FAS, Files, GFX, Good, HAUS, HRA, ICSS,
   ImageNow, iManage, IWSD, KnowBe4, Lawson, LCS, LMSLend, LOC, MemberDashboard,
   MetricStream7, MicrosoftPowerBI, Misc, MPF, MPFlas, MPFM, MRA, MTAP, N2WS,
   NetApp, NetBox, NICE, OnlineLOC, Otti, Person Accounts, PlyTlk, PolyPaths ALM,
   PolyPaths, PolyTalk, Prod/App/Azure/WorkdayIntune, Prod/Files/MPFprovider/Mod,
   Prod/Server/FHCAPMMPAMP01/Remote, QRM, RBC, Recredit, Rubik, Safe, Salesforce,
   SBPA, SCOM, SCSM, Server, ServiceNow, Sharepoint, SiteFinity, Sitefinity Cloud,
   SonarQube, SP, Splunk, Starling, STOC, Summit, System Roles\Dev\Server, Tableau,
   Tpo, Tripwire, TwistLock, WAF, WebSenseExplorer, Workday, xMatters
*/
