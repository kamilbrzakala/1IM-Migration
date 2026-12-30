/* =====================================================================
   19 - Recipe 9: active IT Shop requests 9.2.2 -> v10
   RUN ON v10, after recipe 7 (identities, product nodes, shelves and
   the ordered objects must already be in v10). Re-runnable.

   Why SQL and not a Synchronization Editor recipe:
   v10 does not let any client write PersonWantsOrg.OrderState or a
   membership in a product node (ITShopInfo = 'PR'); only the IT Shop
   logic itself may do that while it runs a request. A synchronization
   writes through that same logic, so it is refused (810025 "Write
   permission denied for value OrderState", 2133295 "Identities can only
   be assigned to customer nodes"). This script loads the rows directly,
   with the same UIDs and dates as in 9.2.2, and lets v10 recalculate
   the resulting access (DBQueue task QER-K-AllForPersonInBaseTree).

   What it loads (requests whose state is still active in 9.2.2):
     ShoppingCartOrder   carts of these requests
     PersonWantsOrg      the requests, state Assigned (pending renewals
                         and pending unsubscriptions are loaded as Assigned,
                         their open approval is not migrated)
     PersonInITShopOrg   the membership of the identity in the product node
   Not loaded: approval history (PWODecisionHistory), requests that are
   still waiting for approval, ended requests.

   Re-run (daily mirror until go-live):
     new active requests are inserted, validity dates are updated,
     requests that ended in 9.2.2 are removed from v10 together with
     their product node membership (@RemoveEnded = 1).
   Do NOT run after go-live: from then on v10 owns its requests.

   Parameters
     @Source       9.2.2 database: N'[D1IM]' (same SQL server) or
                   N'[LinkedServer].[D1IM]' when 9.2.2 is on another SQL
                   server; create the linked server first with sql/21.
                   Careful: a database named D1IM on the v10 server is
                   the lifted copy, not 9.2.2.
     @Apply        0 = report only (nothing is changed), 1 = load
     @RemoveEnded  1 = remove requests in v10 that ended in 9.2.2

   Results
     1  summary per table and action
     2  requests that are not loaded, with the reason
   ===================================================================== */

DECLARE @Source      nvarchar(300) = N'[D1IM]';
DECLARE @Apply       bit           = 0;
DECLARE @RemoveEnded bit           = 1;

SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @sql nvarchar(max), @cols nvarchar(max), @t sysname, @c sysname;
DECLARE @now datetime = GETUTCDATE(), @user nvarchar(64) = N'Migration';
DECLARE @active TABLE (OrderState nvarchar(64) COLLATE DATABASE_DEFAULT PRIMARY KEY);
INSERT @active VALUES (N'Assigned'), (N'OrderProlongate'), (N'OrderUnsubscribe');

IF OBJECT_ID('tempdb..#pwo')  IS NOT NULL DROP TABLE #pwo;
IF OBJECT_ID('tempdb..#cart') IS NOT NULL DROP TABLE #cart;
IF OBJECT_ID('tempdb..#pio')  IS NOT NULL DROP TABLE #pio;
IF OBJECT_ID('tempdb..#res')  IS NOT NULL DROP TABLE #res;
IF OBJECT_ID('tempdb..#srcAll') IS NOT NULL DROP TABLE #srcAll;
IF OBJECT_ID('tempdb..#sum')  IS NOT NULL DROP TABLE #sum;

-- staging tables with the v10 structure, every column nullable
SELECT TOP 0 * INTO #pwo  FROM dbo.PersonWantsOrg;
SELECT TOP 0 * INTO #cart FROM dbo.ShoppingCartOrder;
SELECT TOP 0 * INTO #pio  FROM dbo.PersonInBaseTree;
CREATE TABLE #res (UID_PersonWantsOrg varchar(38) COLLATE DATABASE_DEFAULT PRIMARY KEY, Action varchar(10) COLLATE DATABASE_DEFAULT, Reason nvarchar(400) COLLATE DATABASE_DEFAULT);
CREATE TABLE #srcAll (UID_PersonWantsOrg varchar(38) COLLATE DATABASE_DEFAULT PRIMARY KEY, OrderState nvarchar(64) COLLATE DATABASE_DEFAULT);
CREATE TABLE #sum (TableName nvarchar(128) COLLATE DATABASE_DEFAULT, Action varchar(20) COLLATE DATABASE_DEFAULT, Rows int);

DECLARE @stage TABLE (Stage nvarchar(128) COLLATE DATABASE_DEFAULT, Src nvarchar(128) COLLATE DATABASE_DEFAULT);
INSERT @stage VALUES ('#pwo', 'PersonWantsOrg'), ('#cart', 'ShoppingCartOrder'), ('#pio', 'PersonInBaseTree');

DECLARE cs CURSOR LOCAL FAST_FORWARD FOR SELECT Stage, Src FROM @stage;
OPEN cs; FETCH NEXT FROM cs INTO @t, @c;
WHILE @@FETCH_STATUS = 0
BEGIN
  -- make all staging columns nullable
  SET @sql = N'';
  SELECT @sql += N'ALTER TABLE ' + @t + N' ALTER COLUMN ' + QUOTENAME(c.name) + N' '
               + CASE WHEN ty.name IN ('varchar','nvarchar','char','nchar','varbinary')
                      THEN ty.name + N'(' + CASE WHEN c.max_length = -1 THEN N'max'
                                                 WHEN ty.name IN ('nvarchar','nchar') THEN CAST(c.max_length / 2 AS nvarchar(10))
                                                 ELSE CAST(c.max_length AS nvarchar(10)) END + N')'
                      WHEN ty.name IN ('decimal','numeric') THEN ty.name + N'(' + CAST(c.precision AS nvarchar(5)) + N',' + CAST(c.scale AS nvarchar(5)) + N')'
                      ELSE ty.name END
               + CASE WHEN c.collation_name IS NOT NULL THEN N' COLLATE ' + c.collation_name ELSE N'' END + N' NULL;'
    FROM tempdb.sys.columns c JOIN tempdb.sys.types ty ON ty.user_type_id = c.user_type_id
   WHERE c.object_id = OBJECT_ID('tempdb..' + @t) AND c.is_nullable = 0;
  EXEC (@sql);
  FETCH NEXT FROM cs INTO @t, @c;
END
CLOSE cs; DEALLOCATE cs;

-- columns present in both databases
DECLARE @common TABLE (TableName nvarchar(128) COLLATE DATABASE_DEFAULT, ColumnName nvarchar(128) COLLATE DATABASE_DEFAULT);
SET @sql = N'SELECT t.name COLLATE DATABASE_DEFAULT, c.name COLLATE DATABASE_DEFAULT FROM ' + @Source + N'.sys.columns c JOIN ' + @Source + N'.sys.tables t ON t.object_id = c.object_id
             WHERE t.name IN (''PersonWantsOrg'', ''ShoppingCartOrder'', ''PersonInBaseTree'')';
DECLARE @srcCols TABLE (TableName nvarchar(128) COLLATE DATABASE_DEFAULT, ColumnName nvarchar(128) COLLATE DATABASE_DEFAULT);
INSERT @srcCols EXEC (@sql);
INSERT @common
SELECT s.TableName, s.ColumnName FROM @srcCols s
 WHERE EXISTS (SELECT 1 FROM sys.columns c WHERE c.object_id = OBJECT_ID('dbo.' + s.TableName) AND c.name COLLATE DATABASE_DEFAULT = s.ColumnName AND c.is_computed = 0);

-- 1 all requests of the source (any state) and the active ones with all columns
SET @sql = N'INSERT #srcAll SELECT UID_PersonWantsOrg, OrderState FROM ' + @Source + N'.dbo.PersonWantsOrg';
EXEC (@sql);

SELECT @cols = STRING_AGG(CAST(QUOTENAME(ColumnName) AS nvarchar(max)), N',') FROM @common WHERE TableName = 'PersonWantsOrg';
SET @sql = N'INSERT #pwo (' + @cols + N') SELECT ' + @cols + N' FROM ' + @Source + N'.dbo.PersonWantsOrg
              WHERE OrderState IN (N''Assigned'', N''OrderProlongate'', N''OrderUnsubscribe'') AND XMarkedForDeletion & 1 = 0';
EXEC (@sql);

-- 2 checks: what must exist in v10, otherwise the request is skipped
INSERT #res (UID_PersonWantsOrg, Action, Reason)
SELECT p.UID_PersonWantsOrg,
       CASE WHEN r.Reason IS NOT NULL THEN 'skip'
            WHEN EXISTS (SELECT 1 FROM dbo.PersonWantsOrg v WHERE v.UID_PersonWantsOrg = p.UID_PersonWantsOrg) THEN 'update'
            ELSE 'insert' END,
       r.Reason
  FROM #pwo p
 CROSS APPLY (SELECT CASE
        WHEN NOT EXISTS (SELECT 1 FROM dbo.Person x WHERE x.UID_Person = p.UID_PersonOrdered)     THEN N'identity not in v10 (see runbook 3.1)'
        WHEN NOT EXISTS (SELECT 1 FROM dbo.ITShopOrg x WHERE x.UID_ITShopOrg = p.UID_Org)          THEN N'product node not in v10'
        WHEN p.UID_OrgParent IS NOT NULL
         AND NOT EXISTS (SELECT 1 FROM dbo.ITShopOrg x WHERE x.UID_ITShopOrg = p.UID_OrgParent)    THEN N'shelf not in v10'
        END AS Reason) r;

-- ordered object (dynamic key) must exist in v10; other dynamic keys are cleared when their object is missing
DECLARE @dyn TABLE (ColumnName nvarchar(128) COLLATE DATABASE_DEFAULT, TableName nvarchar(128) COLLATE DATABASE_DEFAULT);
INSERT @dyn
SELECT DISTINCT k.ColumnName, SUBSTRING(k.KeyValue, CHARINDEX('<T>', k.KeyValue) + 3, CHARINDEX('</T>', k.KeyValue) - CHARINDEX('<T>', k.KeyValue) - 3)
  FROM #pwo p
 CROSS APPLY (VALUES ('ObjectKeyOrdered', p.ObjectKeyOrdered), ('ObjectKeyAssignment', p.ObjectKeyAssignment), ('ObjectKeyFinal', p.ObjectKeyFinal),
                     ('ObjectKeyElementUsedInAssign', p.ObjectKeyElementUsedInAssign), ('ObjectKeyOrgUsedInAssign', p.ObjectKeyOrgUsedInAssign)) k(ColumnName, KeyValue)
 WHERE k.KeyValue LIKE '<Key><T>%</T>%';

DECLARE cd CURSOR LOCAL FAST_FORWARD FOR SELECT ColumnName, TableName FROM @dyn;
OPEN cd; FETCH NEXT FROM cd INTO @c, @t;
WHILE @@FETCH_STATUS = 0
BEGIN
  IF OBJECT_ID('dbo.' + @t) IS NULL
    SET @sql = N'1 = 1';
  ELSE
    SET @sql = N'NOT EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@t) + N' x WHERE x.XObjectKey = p.' + QUOTENAME(@c) + N')';
  IF @c = 'ObjectKeyOrdered'
    SET @sql = N'UPDATE r SET Action = ''skip'', Reason = N''ordered object not in v10 (' + @t + N')''
                   FROM #res r JOIN #pwo p ON p.UID_PersonWantsOrg = r.UID_PersonWantsOrg
                  WHERE r.Action <> ''skip'' AND p.ObjectKeyOrdered LIKE ''<Key><T>' + @t + N'</T>%'' AND ' + @sql;
  ELSE
    SET @sql = N'UPDATE p SET ' + QUOTENAME(@c) + N' = NULL FROM #pwo p
                  WHERE p.' + QUOTENAME(@c) + N' LIKE ''<Key><T>' + @t + N'</T>%'' AND ' + @sql;
  EXEC (@sql);
  FETCH NEXT FROM cd INTO @c, @t;
END
CLOSE cd; DEALLOCATE cd;

-- other references: cleared when the object is not in v10
UPDATE p SET UID_QERWorkingMethod = NULL, GenProcID = NULL FROM #pwo p;   -- working copies and process IDs are not migrated
UPDATE p SET UID_PersonWantsOrgParent = NULL FROM #pwo p
 WHERE p.UID_PersonWantsOrgParent IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM dbo.PersonWantsOrg x WHERE x.UID_PersonWantsOrg = p.UID_PersonWantsOrgParent)
   AND NOT EXISTS (SELECT 1 FROM #res x WHERE x.UID_PersonWantsOrg = p.UID_PersonWantsOrgParent AND x.Action <> 'skip');
UPDATE p SET UID_PersonHead = NULL     FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.Person x WHERE x.UID_Person = p.UID_PersonHead);
UPDATE p SET UID_PersonInserted = NULL FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.Person x WHERE x.UID_Person = p.UID_PersonInserted);
UPDATE p SET UID_Department = NULL     FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.Department x WHERE x.UID_Department = p.UID_Department);
UPDATE p SET UID_ProfitCenter = NULL   FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.ProfitCenter x WHERE x.UID_ProfitCenter = p.UID_ProfitCenter);
UPDATE p SET UID_ITShopOrgFinal = UID_Org FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.ITShopOrg x WHERE x.UID_ITShopOrg = p.UID_ITShopOrgFinal);
UPDATE p SET UID_OrgParentOfParent = NULL FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.ITShopOrg x WHERE x.UID_ITShopOrg = p.UID_OrgParentOfParent);
UPDATE p SET UID_PWOState = NULL       FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.PWOState x WHERE x.UID_PWOState = p.UID_PWOState);
UPDATE p SET UID_QERJustification = NULL      FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.QERJustification x WHERE x.UID_QERJustification = p.UID_QERJustification);
UPDATE p SET UID_QERJustificationOrder = NULL FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.QERJustification x WHERE x.UID_QERJustification = p.UID_QERJustificationOrder);
UPDATE p SET UID_QERResourceType = NULL       FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.QERResourceType x WHERE x.UID_QERResourceType = p.UID_QERResourceType);
UPDATE p SET UID_WorkDeskOrdered = NULL       FROM #pwo p WHERE NOT EXISTS (SELECT 1 FROM dbo.WorkDesk x WHERE x.UID_WorkDesk = p.UID_WorkDeskOrdered);
-- open renewal / unsubscription: loaded as assigned (the open approval is not migrated)
UPDATE p SET OrderState = N'Assigned' FROM #pwo p WHERE p.OrderState IN (N'OrderProlongate', N'OrderUnsubscribe');
UPDATE p SET DecisionLevel = ISNULL(DecisionLevel, 0), XMarkedForDeletion = 0, XTouched = NULL FROM #pwo p;

-- 3 carts of the requests that are loaded
SELECT @cols = STRING_AGG(CAST(QUOTENAME(ColumnName) AS nvarchar(max)), N',') FROM @common WHERE TableName = 'ShoppingCartOrder';
SET @sql = N'INSERT #cart (' + @cols + N') SELECT ' + @cols + N' FROM ' + @Source + N'.dbo.ShoppingCartOrder s
              WHERE s.UID_ShoppingCartOrder IN (SELECT p.UID_ShoppingCartOrder FROM #pwo p JOIN #res r ON r.UID_PersonWantsOrg = p.UID_PersonWantsOrg WHERE r.Action = ''insert'')
                AND NOT EXISTS (SELECT 1 FROM dbo.ShoppingCartOrder v WHERE v.UID_ShoppingCartOrder = s.UID_ShoppingCartOrder)';
EXEC (@sql);
UPDATE c SET UID_Person = NULL FROM #cart c WHERE NOT EXISTS (SELECT 1 FROM dbo.Person x WHERE x.UID_Person = c.UID_Person);
UPDATE c SET XMarkedForDeletion = 0, XTouched = NULL FROM #cart c;
UPDATE p SET UID_ShoppingCartOrder = NULL FROM #pwo p
 WHERE p.UID_ShoppingCartOrder IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM #cart c WHERE c.UID_ShoppingCartOrder = p.UID_ShoppingCartOrder)
   AND NOT EXISTS (SELECT 1 FROM dbo.ShoppingCartOrder v WHERE v.UID_ShoppingCartOrder = p.UID_ShoppingCartOrder);

-- 4 membership in the product node (as in 9.2.2)
SELECT @cols = STRING_AGG(CAST(QUOTENAME(ColumnName) AS nvarchar(max)), N',') FROM @common WHERE TableName = 'PersonInBaseTree';
SET @sql = N'INSERT #pio (' + @cols + N') SELECT ' + REPLACE(@cols, N'[', N's.[') + N' FROM ' + @Source + N'.dbo.PersonInBaseTree s
              JOIN #pwo p ON p.UID_Org = s.UID_Org AND p.UID_PersonOrdered = s.UID_Person
              JOIN #res r ON r.UID_PersonWantsOrg = p.UID_PersonWantsOrg AND r.Action IN (''insert'', ''update'')
             WHERE s.XOrigin & 1 = 1
               AND NOT EXISTS (SELECT 1 FROM dbo.PersonInBaseTree v WHERE v.UID_Org = s.UID_Org AND v.UID_Person = s.UID_Person)';
EXEC (@sql);
-- requests without a membership row in 9.2.2 (e.g. copied before the membership was written): build it
INSERT #pio (UID_Org, UID_Person, XOrigin, XObjectKey, XDateInserted, XDateUpdated, XUserInserted, XUserUpdated)
SELECT DISTINCT p.UID_Org, p.UID_PersonOrdered, 1,
       '<Key><T>PersonInITShopOrg</T><P>' + p.UID_Org + '</P><P>' + p.UID_PersonOrdered + '</P></Key>', @now, @now, @user, @user
  FROM #pwo p JOIN #res r ON r.UID_PersonWantsOrg = p.UID_PersonWantsOrg AND r.Action IN ('insert', 'update')
 WHERE NOT EXISTS (SELECT 1 FROM #pio x WHERE x.UID_Org = p.UID_Org AND x.UID_Person = p.UID_PersonOrdered)
   AND NOT EXISTS (SELECT 1 FROM dbo.PersonInBaseTree v WHERE v.UID_Org = p.UID_Org AND v.UID_Person = p.UID_PersonOrdered);
UPDATE x SET UID_PersonDecisionMade = NULL FROM #pio x WHERE NOT EXISTS (SELECT 1 FROM dbo.Person v WHERE v.UID_Person = x.UID_PersonDecisionMade);
UPDATE x SET UID_QERJustification = NULL   FROM #pio x WHERE NOT EXISTS (SELECT 1 FROM dbo.QERJustification v WHERE v.UID_QERJustification = x.UID_QERJustification);
UPDATE x SET XMarkedForDeletion = 0, XTouched = NULL, XOrigin = 1, RiskIndexCalculated = NULL FROM #pio x;

-- 5 requests that ended in 9.2.2 (still in v10, no longer active in 9.2.2)
DECLARE @ended TABLE (UID_PersonWantsOrg varchar(38) COLLATE DATABASE_DEFAULT PRIMARY KEY, UID_Org varchar(38) COLLATE DATABASE_DEFAULT, UID_Person varchar(38) COLLATE DATABASE_DEFAULT);
INSERT @ended
SELECT v.UID_PersonWantsOrg, v.UID_Org, v.UID_PersonOrdered
  FROM dbo.PersonWantsOrg v
  JOIN #srcAll s ON s.UID_PersonWantsOrg = v.UID_PersonWantsOrg            -- only requests that came from 9.2.2
 WHERE s.OrderState NOT IN (SELECT OrderState FROM @active)
   AND @RemoveEnded = 1;

-- summary (before changes)
INSERT #sum SELECT 'PersonWantsOrg', Action, COUNT(*) FROM #res GROUP BY Action;
INSERT #sum SELECT 'PersonWantsOrg', 'remove (ended)', COUNT(*) FROM @ended HAVING COUNT(*) > 0;
INSERT #sum SELECT 'ShoppingCartOrder', 'insert', COUNT(*) FROM #cart HAVING COUNT(*) > 0;
INSERT #sum SELECT 'PersonInITShopOrg', 'insert', COUNT(*) FROM #pio HAVING COUNT(*) > 0;
INSERT #sum SELECT 'PersonInITShopOrg', 'remove (ended)', COUNT(*) FROM @ended e
 WHERE EXISTS (SELECT 1 FROM dbo.PersonInBaseTree b WHERE b.UID_Org = e.UID_Org AND b.UID_Person = e.UID_Person) HAVING COUNT(*) > 0;

-- 6 apply
IF @Apply = 1
BEGIN
  BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @gen varchar(38) = CAST(NEWID() AS varchar(38));
    EXEC QBM_PSessionContextSet 'GenProcID', @gen;
    EXEC QBM_PSessionContextSet 'XUser', @user;

    SELECT @cols = STRING_AGG(CAST(QUOTENAME(ColumnName) AS nvarchar(max)), N',') FROM @common WHERE TableName = 'ShoppingCartOrder';
    SET @sql = N'INSERT dbo.ShoppingCartOrder (' + @cols + N') SELECT ' + @cols + N' FROM #cart';
    EXEC (@sql);

    SELECT @cols = STRING_AGG(CAST(QUOTENAME(ColumnName) AS nvarchar(max)), N',') FROM @common WHERE TableName = 'PersonWantsOrg';
    SET @sql = N'INSERT dbo.PersonWantsOrg (' + @cols + N') SELECT ' + REPLACE(@cols, N'[', N'p.[') + N' FROM #pwo p
                  JOIN #res r ON r.UID_PersonWantsOrg = p.UID_PersonWantsOrg WHERE r.Action = ''insert''';
    EXEC (@sql);

    -- existing requests: validity and reasons follow 9.2.2
    UPDATE v SET ValidFrom = p.ValidFrom, ValidUntil = p.ValidUntil, ValidUntilProlongation = p.ValidUntilProlongation,
                 ValidUntilUnsubscribe = p.ValidUntilUnsubscribe, ExceptionValidUntil = p.ExceptionValidUntil,
                 XDateUpdated = @now, XUserUpdated = @user
      FROM dbo.PersonWantsOrg v JOIN #pwo p ON p.UID_PersonWantsOrg = v.UID_PersonWantsOrg
      JOIN #res r ON r.UID_PersonWantsOrg = p.UID_PersonWantsOrg AND r.Action = 'update'
     WHERE ISNULL(v.ValidFrom, 0) <> ISNULL(p.ValidFrom, 0) OR ISNULL(v.ValidUntil, 0) <> ISNULL(p.ValidUntil, 0)
        OR ISNULL(v.ValidUntilProlongation, 0) <> ISNULL(p.ValidUntilProlongation, 0)
        OR ISNULL(v.ValidUntilUnsubscribe, 0) <> ISNULL(p.ValidUntilUnsubscribe, 0)
        OR ISNULL(v.ExceptionValidUntil, 0) <> ISNULL(p.ExceptionValidUntil, 0);
    DECLARE @n int = @@ROWCOUNT;
    IF @n > 0 INSERT #sum VALUES ('PersonWantsOrg', 'validity updated', @n);

    SELECT @cols = STRING_AGG(CAST(QUOTENAME(ColumnName) AS nvarchar(max)), N',') FROM @common WHERE TableName = 'PersonInBaseTree';
    SET @sql = N'INSERT dbo.PersonInBaseTree (' + @cols + N') SELECT ' + @cols + N' FROM #pio';
    EXEC (@sql);

    -- ended requests: membership first (v10 deletes a membership only when XOrigin = 0:
    -- clear the direct bit, then delete what is left at 0), then the request
    DECLARE @drop TABLE (UID_Org varchar(38) COLLATE DATABASE_DEFAULT, UID_Person varchar(38) COLLATE DATABASE_DEFAULT);
    INSERT @drop
    SELECT DISTINCT e.UID_Org, e.UID_Person FROM @ended e
     WHERE NOT EXISTS (SELECT 1 FROM dbo.PersonWantsOrg o WHERE o.UID_Org = e.UID_Org AND o.UID_PersonOrdered = e.UID_Person
                         AND o.OrderState = N'Assigned' AND o.UID_PersonWantsOrg NOT IN (SELECT UID_PersonWantsOrg FROM @ended));
    UPDATE b SET XOrigin = b.XOrigin & ~1, XDateUpdated = @now, XUserUpdated = @user
      FROM dbo.PersonInBaseTree b JOIN @drop d ON d.UID_Org = b.UID_Org AND d.UID_Person = b.UID_Person
     WHERE b.XOrigin & 1 = 1;
    DELETE b FROM dbo.PersonInBaseTree b JOIN @drop d ON d.UID_Org = b.UID_Org AND d.UID_Person = b.UID_Person
     WHERE b.XOrigin = 0;
    DELETE v FROM dbo.PersonWantsOrg v JOIN @ended e ON e.UID_PersonWantsOrg = v.UID_PersonWantsOrg;

    COMMIT TRANSACTION;
    INSERT #sum VALUES ('(all)', 'applied', NULL);
  END TRY
  BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    INSERT #sum VALUES ('(all)', 'ROLLED BACK', NULL);
    SELECT ERROR_NUMBER() AS ErrorNumber, ERROR_MESSAGE() AS ErrorMessage;
  END CATCH
END
ELSE
  INSERT #sum VALUES ('(all)', 'report only', NULL);

-- results
SELECT TableName, Action, Rows FROM #sum ORDER BY CASE TableName WHEN '(all)' THEN 1 ELSE 0 END, TableName, Action;

SELECT r.Reason, p.DisplayOrg AS Product, p.DisplayPersonOrdered AS Identity_, p.ObjectKeyOrdered, r.UID_PersonWantsOrg
  FROM #res r JOIN #pwo p ON p.UID_PersonWantsOrg = r.UID_PersonWantsOrg
 WHERE r.Action = 'skip'
 ORDER BY r.Reason, p.DisplayOrg, p.DisplayPersonOrdered;

DROP TABLE #pwo; DROP TABLE #cart; DROP TABLE #pio; DROP TABLE #res; DROP TABLE #srcAll; DROP TABLE #sum;
