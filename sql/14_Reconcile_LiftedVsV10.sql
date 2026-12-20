/* =====================================================================
   14 - Reconciliation: lifted copy vs migrated v10 (bulk report)
   Run on [v10] (the migrated database). The lifted copy (9.2.2 upgraded
   to 10.0) must be on the same SQL server.

   Set only the two parameters below and run the whole script. The tables
   of every recipe are built in (same lists as the mirror templates), so
   nothing has to be typed per table.
     @Lifted  = name of the lifted copy database
     @Recipes = 'ALL' (every recipe) or a list, e.g. '1,2,3'
                (the recipes that have been run so far)

   Result 1 - summary: one line per recipe and table with the rows in the
              lifted copy and in v10, and how many are missing or extra
              in v10. Tables with differences come first.
   Result 2 - details: every missing or extra row (up to @MaxRowsPerTable
              per table, direction and kind) with its key and a readable name.
   Both results can be copied to Excel for the report to the customer.

   Rows are compared with the same basic filters as the recipes:
     not deleted (XMarkedForDeletion & 1 = 0), customer rows only (UID
     not starting with a module prefix, or CCC-), direct rows only
     (XOrigin & 1 = 1, where the column exists). Matching by primary key
     (one column) or XObjectKey (link tables).
   Expected differences: rows a recipe leaves out on purpose (e.g. the
   outstanding departments) and objects v10 or the mirror creates itself
   are recognised and counted separately (columns ...Expected, column
   Reason in the details). Only the columns ...Unexpected need a decision
   by the customer. The lifted copy is a snapshot: objects changed in
   9.2.2 after it was taken also show up.
   ===================================================================== */

-- clear result tables left over from an earlier run in the same session
-- (otherwise the next batch is checked against their old columns)
IF OBJECT_ID('tempdb..#sum') IS NOT NULL DROP TABLE #sum;
IF OBJECT_ID('tempdb..#det') IS NOT NULL DROP TABLE #det;
GO


DECLARE @Lifted          sysname       = N'OneIM_Lifted';
DECLARE @Recipes         nvarchar(100) = N'ALL';
DECLARE @MaxRowsPerTable int           = 500;

SET NOCOUNT ON;

DECLARE @map TABLE (Recipe varchar(3), Pattern nvarchar(128));
INSERT @map VALUES
 ('1','FirmPartner'),('1','AccCostElement'),('1','FunctionalArea'),('1','CHSConnectorRoot'),('1','OrgType'),
 ('1','OrgRoot'),('1','OrgRootAssign'),('1','ESetType'),('1','QERResourceType'),('1','TSBBehavior'),
 ('1','Locality'),('1','ProfitCenter'),('1','Department'),
 ('2','Person'),
 ('3','AERole'),('3','Org'),('3','QERTermsOfUse'),('3','AccProductParamCategory'),('3','AccProductParameter'),
 ('3','AccProductGroup'),('3','AccProduct'),('3','AccProductInAccProduct'),('3','AccProductDependencies'),
 ('3','ESet'),('3','ESetExcludesESet'),
 ('4','PWOState'),('4','PWODecisionRule'),('4','PWODecisionRuleRulerDetect'),('4','PWODecisionSubMethod'),
 ('4','PWODecisionStep'),('4','PWODecisionMethod'),('4','QERResource'),('4','QERReuse'),('4','QERReuseUS'),
 ('4','QERAssign'),('4','ITShopSrc'),('4','ITShopOrg'),
 ('5','DPRNameSpace'),('5','ADSForest'),('5','ADSDomain'),('5','ADSContainer'),('5','UNSRootB'),('5','UNSContainerB'),
 ('5','AADOrganization'),('5','AADSubSku'),('5','TSBAccountDef'),('5','TSBAccountDefHasBehavior'),
 ('5','TSBITData'),('5','TSBITDataMapping'),
 ('6a','ADSGroup'),('6a','ADSGroupInADSGroup'),('6a','ADSAccount'),('6a','ADSAccountInADSGroup'),
 ('6a','ADSContact'),('6a','ADSMachine'),('6a','ADSContactInADSGroup'),('6a','ADSMachineInADSGroup'),
 ('6b','UNSItemB'),('6b','UNSGroupB'),('6b','UNSGroupBInUNSGroupB'),('6b','UNSAccountB'),
 ('6b','UNSAccountBInUNSGroupB'),('6b','UNSAccountBHasUNSItemB'),('6b','UNSGroupBHasUnsItemB'),
 ('6c','AAD%'),
 ('7','DynamicGroup'),('7','PersonInDepartment'),('7','PersonInLocality'),('7','PersonInProfitCenter'),
 ('7','PersonInOrg'),('7','PersonInAERole'),('7','PersonInITShopOrg'),
 ('7','PersonHasESet'),('7','PersonHasQERResource'),('7','PersonHasQERReuse'),('7','PersonHasQERReuseUS'),
 ('7','PersonHasQERAssign'),('7','PersonHasTSBAccountDef'),
 ('7','OrgHas%'),('7','DepartmentHas%'),('7','LocalityHas%'),('7','ProfitCenterHas%'),('7','AERoleHas%'),
 ('7','ITShopOrgHas%'),('7','ITShopSrcHas%'),('7','ESetHasEntitlement'),
 ('8','QERPickCategory'),('8','QERPickedItem'),('8','AttestationType'),('8','AttestationObject'),
 ('8','AttestationObjectHasPWODM'),('8','AttestationWizardParm'),('8','AttestationWizardParmOpt'),
 ('8','AttestationPolicyGroup'),('8','AttestationPolicy'),('8','AttestationPolicyHasApprover');

-- recipes to check
DECLARE @sel TABLE (Recipe varchar(3));
IF UPPER(LTRIM(RTRIM(@Recipes))) = 'ALL'
  INSERT @sel SELECT DISTINCT Recipe FROM @map;
ELSE
  INSERT @sel SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Recipes, ',') WHERE LTRIM(RTRIM(value)) <> '';

-- known, expected differences (same rules as the mirror templates)
-- Direction M = missing in v10 (condition on the lifted row x),
--           E = extra in v10   (condition on the v10 row x)
DECLARE @exp TABLE (TableName sysname, Direction char(1), Cond nvarchar(max), Reason nvarchar(200));
INSERT @exp VALUES
 ('Department',       'M', N'x.XMarkedForDeletion = 2',
                           N'Outstanding in 9.2.2 - not copied on purpose (its identities come without department)'),
 ('ADSGroup',         'M', N'LEN(x.cn) > 64', N'Name longer than 64 characters (v10 limit)'),
 ('UNSGroupB',        'M', N'NOT (TRY_CONVERT(uniqueidentifier, x.UID_UNSGroupB) IS NOT NULL OR x.UID_UNSGroupB LIKE ''[A-Z][A-Z0-9][A-Z0-9]-%'')',
                           N'UID is the group name (not valid in v10)'),
 ('AADScopedRLAsgn',  'M', N'x.ObjectKeyAppScope IS NOT NULL', N'App-scoped role assignment (comes with the first Entra ID synchronization)'),
 ('DPRNameSpace',     'M', N'x.Ident_DPRNameSpace IN (SELECT s.Ident_DPRNameSpace FROM dbo.DPRNameSpace s WHERE s.UID_DPRNameSpace LIKE ''[A-Z][A-Z0-9][A-Z0-9]-%'' AND s.UID_DPRNameSpace NOT LIKE ''CCC-%'')',
                           N'Identifier taken by a shipped target system type'),
 ('PersonInITShopOrg','M', N'1 = 1', N'Request-based membership (IT Shop requests are not migrated)'),
 ('AERole',           'E', N'x.FullPath LIKE ''Custom\Synchronization\OIM mirror%''', N'Owner role of a mirror synchronization project (created by v10)'),
 ('DPRNameSpace',     'E', N'x.Ident_DPRNameSpace = ''OIMMIRROR''', N'Placeholder of the mirror projects'),
 ('UNSRootB',         'E', N'x.UID_DPRNameSpace IN (SELECT n.UID_DPRNameSpace FROM dbo.DPRNameSpace n WHERE n.Ident_DPRNameSpace = ''OIMMIRROR'')',
                           N'Placeholder root of the mirror projects');

IF OBJECT_ID('tempdb..#sum') IS NOT NULL DROP TABLE #sum;
IF OBJECT_ID('tempdb..#det') IS NOT NULL DROP TABLE #det;
CREATE TABLE #sum (Recipe varchar(3), TableName sysname, RowsLifted int, RowsV10 int, MissingInV10 int, MissingExpected int,
                   ExtraInV10 int, ExtraExpected int, Note nvarchar(300));
CREATE TABLE #det (Recipe varchar(3), TableName sysname, Difference varchar(20), ObjectKey nvarchar(400), DisplayValue nvarchar(400),
                   Reason nvarchar(200));

DECLARE @rec varchar(3), @tbl sysname, @pk nvarchar(max), @pkCount int, @flt nvarchar(max), @join nvarchar(max),
        @sql nvarchar(max), @nL int, @nV int, @nM int, @nE int, @xM int, @xE int, @src nvarchar(300), @key nvarchar(max), @disp nvarchar(max),
        @condM nvarchar(max), @condE nvarchar(max), @caseM nvarchar(max), @caseE nvarchar(max);

DECLARE c CURSOR LOCAL FAST_FORWARD FOR
  SELECT DISTINCT m.Recipe, dt.TableName
  FROM @map m
  JOIN @sel s ON s.Recipe = m.Recipe
  JOIN DialogTable dt ON dt.TableName LIKE m.Pattern
  WHERE dt.TableName <> 'AADUserIdentity'
    AND OBJECT_ID(QUOTENAME(dt.TableName)) IS NOT NULL;
OPEN c; FETCH NEXT FROM c INTO @rec, @tbl;
WHILE @@FETCH_STATUS = 0
BEGIN
  SET @src = QUOTENAME(@Lifted) + N'.dbo.' + QUOTENAME(@tbl);
  SELECT @pk = NULL, @join = NULL, @key = NULL, @disp = NULL, @condM = NULL, @condE = NULL, @caseM = NULL, @caseE = NULL, @xM = NULL, @xE = NULL;

  IF OBJECT_ID(@src) IS NULL
  BEGIN
    INSERT #sum VALUES (@rec, @tbl, NULL, NULL, NULL, NULL, NULL, NULL, N'not in the lifted copy');
    FETCH NEXT FROM c INTO @rec, @tbl; CONTINUE;
  END;

  SELECT @pkCount = COUNT(*) FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
  WHERE d.TableName = @tbl AND dc.IsPKMember = 1;

  -- filter (same on both sides, alias x)
  SET @flt = N' WHERE 1 = 1';
  IF COL_LENGTH(@tbl, 'XMarkedForDeletion') IS NOT NULL SET @flt += N' AND x.XMarkedForDeletion & 1 = 0';
  IF COL_LENGTH(@tbl, 'XOrigin') IS NOT NULL            SET @flt += N' AND x.XOrigin & 1 = 1';
  SELECT @pk = STRING_AGG(N'(x.' + QUOTENAME(dc.ColumnName) + N' NOT LIKE ''[A-Z][A-Z0-9][A-Z0-9]-%'' OR x.'
                          + QUOTENAME(dc.ColumnName) + N' LIKE ''CCC-%'')', N' OR ')
  FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
  WHERE d.TableName = @tbl AND dc.IsPKMember = 1;
  IF @pk IS NOT NULL SET @flt += N' AND (' + @pk + N')';

  -- key to match rows, and the key shown in the details
  IF @pkCount = 1
    SELECT @join = N'y.' + QUOTENAME(dc.ColumnName) + N' = x.' + QUOTENAME(dc.ColumnName),
           @key  = N'CAST(x.' + QUOTENAME(dc.ColumnName) + N' AS nvarchar(400))'
    FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
    WHERE d.TableName = @tbl AND dc.IsPKMember = 1;
  ELSE IF COL_LENGTH(@tbl, 'XObjectKey') IS NOT NULL
    SELECT @join = N'y.XObjectKey = x.XObjectKey', @key = N'CAST(x.XObjectKey AS nvarchar(400))';
  ELSE
    SELECT @join = STRING_AGG(N'y.' + QUOTENAME(dc.ColumnName) + N' = x.' + QUOTENAME(dc.ColumnName), N' AND '),
           @key  = STRING_AGG(N'CAST(x.' + QUOTENAME(dc.ColumnName) + N' AS nvarchar(200))', N' + N''|'' + ')
    FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
    WHERE d.TableName = @tbl AND dc.IsPKMember = 1;

  IF @join IS NULL
  BEGIN
    INSERT #sum VALUES (@rec, @tbl, NULL, NULL, NULL, NULL, NULL, NULL, N'no primary key in DialogColumn');
    FETCH NEXT FROM c INTO @rec, @tbl; CONTINUE;
  END;

  -- readable name: first existing of the usual name columns
  SELECT TOP 1 @disp = N'CAST(x.' + QUOTENAME(v.col) + N' AS nvarchar(400))'
  FROM (VALUES (1, N'FullPath'), (2, N'DisplayName'), (3, N'Ident_' + @tbl), (4, N'InternalName'),
               (5, N'CN'), (6, N'Name'), (7, N'CentralAccount'), (8, N'DepartmentName')) v(o, col)
  WHERE COL_LENGTH(@tbl, v.col) IS NOT NULL
  ORDER BY v.o;
  IF @disp IS NULL SET @disp = N'CAST(NULL AS nvarchar(400))';

  -- expected-difference conditions for this table
  SELECT @condM = STRING_AGG(N'(' + Cond + N')', N' OR '),
         @caseM = N'CASE' + STRING_AGG(N' WHEN ' + Cond + N' THEN N''' + REPLACE(Reason, '''', '''''') + N'''', N'') + N' END'
  FROM @exp WHERE TableName = @tbl AND Direction = 'M';
  SELECT @condE = STRING_AGG(N'(' + Cond + N')', N' OR '),
         @caseE = N'CASE' + STRING_AGG(N' WHEN ' + Cond + N' THEN N''' + REPLACE(Reason, '''', '''''') + N'''', N'') + N' END'
  FROM @exp WHERE TableName = @tbl AND Direction = 'E';
  IF @condM IS NULL SELECT @condM = N'1 = 0', @caseM = N'CAST(NULL AS nvarchar(200))';
  IF @condE IS NULL SELECT @condE = N'1 = 0', @caseE = N'CAST(NULL AS nvarchar(200))';

  SET @sql = N'SELECT @nL = COUNT(*) FROM ' + @src + N' x' + @flt + N';'
           + N'SELECT @nV = COUNT(*) FROM dbo.' + QUOTENAME(@tbl) + N' x' + @flt + N';'
           + N'SELECT @nM = COUNT(*) FROM ' + @src + N' x' + @flt
           + N' AND NOT EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@tbl) + N' y WHERE ' + @join + N');'
           + N'SELECT @xM = COUNT(*) FROM ' + @src + N' x' + @flt + N' AND (' + @condM + N')'
           + N' AND NOT EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@tbl) + N' y WHERE ' + @join + N');'
           + N'SELECT @nE = COUNT(*) FROM dbo.' + QUOTENAME(@tbl) + N' x' + @flt
           + N' AND NOT EXISTS (SELECT 1 FROM ' + @src + N' y WHERE ' + @join + N');'
           + N'SELECT @xE = COUNT(*) FROM dbo.' + QUOTENAME(@tbl) + N' x' + @flt + N' AND (' + @condE + N')'
           + N' AND NOT EXISTS (SELECT 1 FROM ' + @src + N' y WHERE ' + @join + N');';
  BEGIN TRY
    EXEC sp_executesql @sql, N'@nL int OUTPUT, @nV int OUTPUT, @nM int OUTPUT, @nE int OUTPUT, @xM int OUTPUT, @xE int OUTPUT',
         @nL OUTPUT, @nV OUTPUT, @nM OUTPUT, @nE OUTPUT, @xM OUTPUT, @xE OUTPUT;
    INSERT #sum VALUES (@rec, @tbl, @nL, @nV, @nM, @xM, @nE, @xE, NULL);

    -- details: unexpected rows first (no reason), then the expected ones
    IF @nM > @xM
    BEGIN
      SET @sql = N'INSERT #det SELECT TOP (@max) @rec, @tbl, ''Missing in v10'', ' + @key + N', ' + @disp + N', NULL'
               + N' FROM ' + @src + N' x' + @flt + N' AND NOT (' + @condM + N')'
               + N' AND NOT EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@tbl) + N' y WHERE ' + @join + N');';
      EXEC sp_executesql @sql, N'@max int, @rec varchar(3), @tbl sysname', @MaxRowsPerTable, @rec, @tbl;
    END;
    IF @xM > 0
    BEGIN
      SET @sql = N'INSERT #det SELECT TOP (@max) @rec, @tbl, ''Missing in v10'', ' + @key + N', ' + @disp + N', ' + @caseM
               + N' FROM ' + @src + N' x' + @flt + N' AND (' + @condM + N')'
               + N' AND NOT EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@tbl) + N' y WHERE ' + @join + N');';
      EXEC sp_executesql @sql, N'@max int, @rec varchar(3), @tbl sysname', @MaxRowsPerTable, @rec, @tbl;
    END;
    IF @nE > @xE
    BEGIN
      SET @sql = N'INSERT #det SELECT TOP (@max) @rec, @tbl, ''Extra in v10'', ' + @key + N', ' + @disp + N', NULL'
               + N' FROM dbo.' + QUOTENAME(@tbl) + N' x' + @flt + N' AND NOT (' + @condE + N')'
               + N' AND NOT EXISTS (SELECT 1 FROM ' + @src + N' y WHERE ' + @join + N');';
      EXEC sp_executesql @sql, N'@max int, @rec varchar(3), @tbl sysname', @MaxRowsPerTable, @rec, @tbl;
    END;
    IF @xE > 0
    BEGIN
      SET @sql = N'INSERT #det SELECT TOP (@max) @rec, @tbl, ''Extra in v10'', ' + @key + N', ' + @disp + N', ' + @caseE
               + N' FROM dbo.' + QUOTENAME(@tbl) + N' x' + @flt + N' AND (' + @condE + N')'
               + N' AND NOT EXISTS (SELECT 1 FROM ' + @src + N' y WHERE ' + @join + N');';
      EXEC sp_executesql @sql, N'@max int, @rec varchar(3), @tbl sysname', @MaxRowsPerTable, @rec, @tbl;
    END;
  END TRY
  BEGIN CATCH
    INSERT #sum VALUES (@rec, @tbl, NULL, NULL, NULL, NULL, NULL, NULL, LEFT(ERROR_MESSAGE(), 300));
  END CATCH;
  FETCH NEXT FROM c INTO @rec, @tbl;
END;
CLOSE c; DEALLOCATE c;

-- Result 1: summary (only ...Unexpected needs a decision)
SELECT Recipe, TableName, RowsLifted, RowsV10,
       MissingInV10, MissingExpected, MissingInV10 - MissingExpected AS MissingUnexpected,
       ExtraInV10,   ExtraExpected,   ExtraInV10 - ExtraExpected     AS ExtraUnexpected,
       Note
FROM #sum
ORDER BY CASE WHEN ISNULL(MissingInV10 - MissingExpected, 0) + ISNULL(ExtraInV10 - ExtraExpected, 0) > 0 OR Note IS NOT NULL THEN 0
              WHEN ISNULL(MissingInV10, 0) + ISNULL(ExtraInV10, 0) > 0 THEN 1 ELSE 2 END,
         Recipe, TableName;

-- Result 2: details (rows without Reason need a decision)
SELECT Recipe, TableName, Difference, ObjectKey, DisplayValue, ISNULL(Reason, N'') AS Reason
FROM #det
ORDER BY CASE WHEN Reason IS NULL THEN 0 ELSE 1 END, Recipe, TableName, Difference, DisplayValue, ObjectKey;

DROP TABLE #sum;
DROP TABLE #det;
