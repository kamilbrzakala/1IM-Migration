/* =====================================================================
   17 - Application roles in the lifted copy that are not in v10
   RUN ON v10 (the lifted copy must be on the same SQL server).
   Read only.

   Recipe 3 reads 9.2.2, not the lifted copy. A role that exists only
   in the lifted copy (created there after the copy was taken, e.g. by
   the upgrade or by tests) can never arrive in v10.

   1  Missing roles with parent, insert date and user
   2  Summary by insert date / user / parent
   3  Generates a query to run on 9.2.2: which of these roles exist there
   ===================================================================== */

DECLARE @Lifted sysname = N'OneIM_Lifted';   -- name of the lifted copy

SET NOCOUNT ON;
IF OBJECT_ID('tempdb..#miss') IS NOT NULL DROP TABLE #miss;
CREATE TABLE #miss (UID_AERole varchar(38), Ident_AERole nvarchar(400), FullPath nvarchar(1000), Parent nvarchar(400),
                    XDateInserted datetime, XUserInserted nvarchar(64), XMarkedForDeletion int);

DECLARE @sql nvarchar(max) = N'
INSERT #miss
SELECT l.UID_AERole, l.Ident_AERole, l.FullPath, p.Ident_AERole, l.XDateInserted, l.XUserInserted, l.XMarkedForDeletion
  FROM ' + QUOTENAME(@Lifted) + N'.dbo.AERole l
  LEFT JOIN ' + QUOTENAME(@Lifted) + N'.dbo.AERole p ON p.UID_AERole = l.UID_ParentAERole
 WHERE NOT EXISTS (SELECT 1 FROM dbo.AERole v WHERE v.UID_AERole = l.UID_AERole)
   AND l.XMarkedForDeletion & 1 = 0;';
EXEC sp_executesql @sql;

-- 1  Missing roles
SELECT Ident_AERole, Parent, FullPath, XDateInserted, XUserInserted, UID_AERole
  FROM #miss ORDER BY XDateInserted, Parent, Ident_AERole;

-- 2  Summary
SELECT CAST(XDateInserted AS date) AS InsertedOn, XUserInserted, Parent, COUNT(*) AS Roles
  FROM #miss GROUP BY CAST(XDateInserted AS date), XUserInserted, Parent ORDER BY 1, 4 DESC;

-- 3  Copy the result and run it on 9.2.2: rows returned exist in 9.2.2 (then the recipe should have loaded them)
SELECT N'SELECT UID_AERole, Ident_AERole, XDateInserted FROM AERole WHERE UID_AERole IN ('
       + STUFF((SELECT N',''' + UID_AERole + N'''' FROM #miss FOR XML PATH('')), 1, 1, N'') + N');' AS RunOn922;

DROP TABLE #miss;
