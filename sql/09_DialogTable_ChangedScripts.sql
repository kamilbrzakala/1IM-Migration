/* =====================================================================
   09 - Step 0c: table scripts changed by the customer
   [v10] run where both the lifted copy (9.2.2 upgraded to v10) and a
   clean v10 database are reachable; adjust the database names.

   DialogTable has no "script changed" flag and XDateUpdated/XUserUpdated
   change on any edit, so changed OnLoaded/OnSaving/OnSaved/OnDiscarding/
   OnDiscarded scripts are found by comparing with a clean v10 database.
   A change present in both databases is not reported.
   Transport: object transport of the DialogTable rows found here.
   ===================================================================== */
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
