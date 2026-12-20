/* =====================================================================
   14 - Reconciliation after each recipe: lifted copy vs migrated v10
   Run on [v10] (the migrated database). The lifted copy (9.2.2 upgraded
   to 10.0) must be on the same SQL server; set @Lifted to its name.

   Both databases have the v10 schema, so every table of the recipe is
   compared by primary key (single-column PK) or XObjectKey (link tables).
   Rows are counted with the same basic filters as the recipes:
     - not deleted          (XMarkedForDeletion & 1 = 0)
     - customer rows only   (UID not starting with a module prefix, or CCC-)
     - direct rows only     (XOrigin & 1 = 1, where the column exists)
   Rows that a recipe leaves out on purpose (e.g. AD groups with names
   over 64 characters, invalid custom target system UIDs) show up as
   "missing" here: compare with the expected messages of the recipe and
   report the rest.

   Note: the recipes read the 9.2.2 source, the lifted copy is a snapshot.
   Objects changed in 9.2.2 after the copy was taken also show up here.

   Section 1: one line per table (counts, missing, extra).
   Section 2: the missing rows of one table, with all their columns.
   ===================================================================== */

-- ---------------------------------------------------------------------
-- 1. Summary per table for one recipe
-- ---------------------------------------------------------------------
DECLARE @Lifted sysname   = N'OneIM_Lifted';   -- lifted copy on this server
DECLARE @Recipe varchar(3) = '1';              -- 1, 2, 3, 4, 5, 6a, 6b, 6c, 7, 8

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

IF OBJECT_ID('tempdb..#r') IS NOT NULL DROP TABLE #r;
CREATE TABLE #r (TableName sysname, RowsLifted int, RowsV10 int, MissingInV10 int, ExtraInV10 int, Note nvarchar(200));

DECLARE @tbl sysname, @pk nvarchar(max), @pkCount int, @flt nvarchar(max), @join nvarchar(max), @sql nvarchar(max),
        @nL int, @nV int, @nM int, @nE int, @src nvarchar(300);

DECLARE c CURSOR LOCAL FAST_FORWARD FOR
  SELECT DISTINCT dt.TableName
  FROM @map m
  JOIN DialogTable dt ON dt.TableName LIKE m.Pattern
  WHERE m.Recipe = @Recipe
    AND dt.TableName <> 'AADUserIdentity'
    AND OBJECT_ID(QUOTENAME(dt.TableName)) IS NOT NULL;
OPEN c; FETCH NEXT FROM c INTO @tbl;
WHILE @@FETCH_STATUS = 0
BEGIN
  SET @src = QUOTENAME(@Lifted) + N'.dbo.' + QUOTENAME(@tbl);
  IF OBJECT_ID(@src) IS NULL
  BEGIN
    INSERT #r VALUES (@tbl, NULL, NULL, NULL, NULL, N'not in the lifted copy');
    FETCH NEXT FROM c INTO @tbl; CONTINUE;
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

  -- key to match rows
  IF @pkCount = 1
    SELECT @join = N'y.' + QUOTENAME(dc.ColumnName) + N' = x.' + QUOTENAME(dc.ColumnName)
    FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
    WHERE d.TableName = @tbl AND dc.IsPKMember = 1;
  ELSE IF COL_LENGTH(@tbl, 'XObjectKey') IS NOT NULL
    SET @join = N'y.XObjectKey = x.XObjectKey';
  ELSE
    SELECT @join = STRING_AGG(N'y.' + QUOTENAME(dc.ColumnName) + N' = x.' + QUOTENAME(dc.ColumnName), N' AND ')
    FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
    WHERE d.TableName = @tbl AND dc.IsPKMember = 1;

  IF @join IS NULL
  BEGIN
    INSERT #r VALUES (@tbl, NULL, NULL, NULL, NULL, N'no primary key in DialogColumn');
    FETCH NEXT FROM c INTO @tbl; CONTINUE;
  END;

  SET @sql = N'SELECT @nL = COUNT(*) FROM ' + @src + N' x' + @flt + N';'
           + N'SELECT @nV = COUNT(*) FROM dbo.' + QUOTENAME(@tbl) + N' x' + @flt + N';'
           + N'SELECT @nM = COUNT(*) FROM ' + @src + N' x' + @flt
           + N' AND NOT EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@tbl) + N' y WHERE ' + @join + N');'
           + N'SELECT @nE = COUNT(*) FROM dbo.' + QUOTENAME(@tbl) + N' x' + @flt
           + N' AND NOT EXISTS (SELECT 1 FROM ' + @src + N' y WHERE ' + @join + N');';
  BEGIN TRY
    EXEC sp_executesql @sql, N'@nL int OUTPUT, @nV int OUTPUT, @nM int OUTPUT, @nE int OUTPUT',
         @nL OUTPUT, @nV OUTPUT, @nM OUTPUT, @nE OUTPUT;
    INSERT #r VALUES (@tbl, @nL, @nV, @nM, @nE, NULL);
  END TRY
  BEGIN CATCH
    INSERT #r VALUES (@tbl, NULL, NULL, NULL, NULL, LEFT(ERROR_MESSAGE(), 200));
  END CATCH;
  SET @pk = NULL; SET @join = NULL;
  FETCH NEXT FROM c INTO @tbl;
END;
CLOSE c; DEALLOCATE c;

SELECT @Recipe AS Recipe, TableName, RowsLifted, RowsV10, MissingInV10, ExtraInV10, Note
FROM #r
ORDER BY CASE WHEN ISNULL(MissingInV10, 0) + ISNULL(ExtraInV10, 0) > 0 OR Note IS NOT NULL THEN 0 ELSE 1 END, TableName;
GO

-- ---------------------------------------------------------------------
-- 2. Missing rows of one table (in the lifted copy, not in v10)
--    Set @Lifted and @Table; shows up to 1000 rows with all columns.
-- ---------------------------------------------------------------------
DECLARE @Lifted sysname = N'OneIM_Lifted';
DECLARE @Table  sysname = N'Department';

DECLARE @pk nvarchar(max), @pkCount int, @flt nvarchar(max), @join nvarchar(max), @sql nvarchar(max);
SELECT @pkCount = COUNT(*) FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
WHERE d.TableName = @Table AND dc.IsPKMember = 1;
SET @flt = N' WHERE 1 = 1';
IF COL_LENGTH(@Table, 'XMarkedForDeletion') IS NOT NULL SET @flt += N' AND x.XMarkedForDeletion & 1 = 0';
IF COL_LENGTH(@Table, 'XOrigin') IS NOT NULL            SET @flt += N' AND x.XOrigin & 1 = 1';
SELECT @pk = STRING_AGG(N'(x.' + QUOTENAME(dc.ColumnName) + N' NOT LIKE ''[A-Z][A-Z0-9][A-Z0-9]-%'' OR x.'
                        + QUOTENAME(dc.ColumnName) + N' LIKE ''CCC-%'')', N' OR ')
FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
WHERE d.TableName = @Table AND dc.IsPKMember = 1;
IF @pk IS NOT NULL SET @flt += N' AND (' + @pk + N')';
IF @pkCount = 1
  SELECT @join = N'y.' + QUOTENAME(dc.ColumnName) + N' = x.' + QUOTENAME(dc.ColumnName)
  FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
  WHERE d.TableName = @Table AND dc.IsPKMember = 1;
ELSE IF COL_LENGTH(@Table, 'XObjectKey') IS NOT NULL
  SET @join = N'y.XObjectKey = x.XObjectKey';
ELSE
  SELECT @join = STRING_AGG(N'y.' + QUOTENAME(dc.ColumnName) + N' = x.' + QUOTENAME(dc.ColumnName), N' AND ')
  FROM DialogColumn dc JOIN DialogTable d ON d.UID_DialogTable = dc.UID_DialogTable
  WHERE d.TableName = @Table AND dc.IsPKMember = 1;

SET @sql = N'SELECT TOP 1000 x.* FROM ' + QUOTENAME(@Lifted) + N'.dbo.' + QUOTENAME(@Table) + N' x' + @flt
         + N' AND NOT EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@Table) + N' y WHERE ' + @join + N');';
EXEC sp_executesql @sql;
