/* =====================================================================
   09 - Step 0a (full delta transport): table scripts changed by the customer
   [v10] run where both the lifted copy (9.2.2 upgraded to v10) and a
   clean v10 database are reachable; adjust the database names.

   DialogTable has no "script changed" flag and XDateUpdated/XUserUpdated
   change on any edit, so changed OnLoaded/OnSaving/OnSaved/OnDiscarding/
   OnDiscarded scripts are found by comparing with a clean v10 database.
   A change present in both databases is not reported.
   Transport: object transport of the DialogTable rows found here.
   ===================================================================== */
-- 1. Tables whose scripts differ
SELECT a.TableName, v.Script
FROM OneIM.dbo.DialogTable a
JOIN OneIM_migration.dbo.DialogTable b ON b.TableName = a.TableName
CROSS APPLY (VALUES
 ('OnLoaded',     CAST(a.OnLoadedScript AS nvarchar(max)),     CAST(b.OnLoadedScript AS nvarchar(max))),
 ('OnSaving',     CAST(a.OnSavingScript AS nvarchar(max)),     CAST(b.OnSavingScript AS nvarchar(max))),
 ('OnSaved',      CAST(a.OnSavedScript AS nvarchar(max)),      CAST(b.OnSavedScript AS nvarchar(max))),
 ('OnDiscarding', CAST(a.OnDiscardingScript AS nvarchar(max)), CAST(b.OnDiscardingScript AS nvarchar(max))),
 ('OnDiscarded',  CAST(a.OnDiscardedScript AS nvarchar(max)),  CAST(b.OnDiscardedScript AS nvarchar(max)))
) v(Script, Src, Ref)
WHERE ISNULL(v.Src,'') <> ISNULL(v.Ref,'')
ORDER BY a.TableName, v.Script;

-- 2. Both versions of the scripts of one table, side by side.
--    Note: the Designer lists tables by display name, e.g. DialogParameterSet
--    is shown as "Parameter sets" (module QBM, usage type CONFIGURATION).
DECLARE @Table nvarchar(128) = N'DialogParameterSet';
SELECT a.TableName, a.DisplayName, v.Script,
       LEN(v.Src) AS LenSource, LEN(v.Ref) AS LenReference,
       v.Src AS SourceScript, v.Ref AS ReferenceScript
FROM OneIM.dbo.DialogTable a
JOIN OneIM_migration.dbo.DialogTable b ON b.TableName = a.TableName
CROSS APPLY (VALUES
 ('OnLoaded',     CAST(a.OnLoadedScript AS nvarchar(max)),     CAST(b.OnLoadedScript AS nvarchar(max))),
 ('OnSaving',     CAST(a.OnSavingScript AS nvarchar(max)),     CAST(b.OnSavingScript AS nvarchar(max))),
 ('OnSaved',      CAST(a.OnSavedScript AS nvarchar(max)),      CAST(b.OnSavedScript AS nvarchar(max))),
 ('OnDiscarding', CAST(a.OnDiscardingScript AS nvarchar(max)), CAST(b.OnDiscardingScript AS nvarchar(max))),
 ('OnDiscarded',  CAST(a.OnDiscardedScript AS nvarchar(max)),  CAST(b.OnDiscardedScript AS nvarchar(max)))
) v(Script, Src, Ref)
WHERE a.TableName = @Table
  AND ISNULL(v.Src,'') <> ISNULL(v.Ref,'');

-- 3. Parameter sets by the object type that uses them (ObjectKeyUsedBy),
--    with and without a parent set. Shipped pattern: a report definition
--    (DialogReport) owns the parent set, a subscribable report (RPSReport)
--    owns a child set. Rows for AttestationCase show where the customer
--    OnSaved script of DialogParameterSet (CCC_ATT_Copy_Parameter_From_Parent) acts.
SELECT SUBSTRING(ObjectKeyUsedBy, CHARINDEX('<T>', ObjectKeyUsedBy) + 3,
                 CHARINDEX('</T>', ObjectKeyUsedBy) - CHARINDEX('<T>', ObjectKeyUsedBy) - 3) AS UsedByTable,
       COUNT(*) AS Sets,
       SUM(CASE WHEN UID_DialogParameterSetParent IS NOT NULL THEN 1 ELSE 0 END) AS WithParent
FROM DialogParameterSet
WHERE ObjectKeyUsedBy LIKE '<Key><T>%'
GROUP BY SUBSTRING(ObjectKeyUsedBy, CHARINDEX('<T>', ObjectKeyUsedBy) + 3,
                   CHARINDEX('</T>', ObjectKeyUsedBy) - CHARINDEX('<T>', ObjectKeyUsedBy) - 3)
ORDER BY Sets DESC;
