/* =====================================================================
   13 - Go-live: put the customer processes back to their 9.2.2 state
   RUN ON 9.2.2 (read-only). It generates one UPDATE per customer process;
   copy the column Stmt and run it on v10. Processes that are disabled in
   9.2.2 stay disabled in v10.
   ===================================================================== */

SELECT 'UPDATE JobChain SET NoGenerate = ' + CASE WHEN NoGenerate = 1 THEN '1' ELSE '0' END
       + ' WHERE UID_JobChain = ''' + UID_JobChain + ''';  -- ' + Name AS Stmt
FROM JobChain
WHERE UID_JobChain NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_JobChain LIKE 'CCC-%' OR Name LIKE 'CCC[_]%'
ORDER BY Name;
