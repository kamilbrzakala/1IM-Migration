/* =====================================================================
   16 - Identities: data checks before recipe 2
   RUN ON 9.2.2 (source). Read only.
   Each section lists the rows that recipe 2 rejects on v10.
   Fix them on 9.2.2 (or agree with the customer to skip them)
   before the recipe runs.

   1  Central user account used more than once      (810076)
   2  Personnel number used more than once           (810076)
   3  Manager loops: A -> B -> ... -> A              ([0] circular nesting, 810091)
   4  Main identity missing or deleted               (810143 UID_PersonMasterIdentity)
   5  Import data source values in use               (810149)
   ===================================================================== */

SET NOCOUNT ON;

-- 1  Central user account used more than once (case insensitive, trimmed)
SELECT UPPER(LTRIM(RTRIM(p.CentralAccount))) AS CentralAccount,
       p.UID_Person, p.InternalName, p.PersonnelNumber, p.IsInActive, p.XMarkedForDeletion, p.XDateInserted
  FROM Person p
 WHERE UPPER(LTRIM(RTRIM(p.CentralAccount))) IN (
        SELECT UPPER(LTRIM(RTRIM(CentralAccount))) FROM Person
         WHERE ISNULL(CentralAccount, '') <> ''
         GROUP BY UPPER(LTRIM(RTRIM(CentralAccount))) HAVING COUNT(*) > 1)
 ORDER BY 1, p.XDateInserted;

-- 2  Personnel number used more than once
SELECT LTRIM(RTRIM(p.PersonnelNumber)) AS PersonnelNumber,
       p.UID_Person, p.InternalName, p.CentralAccount, p.IsInActive, p.XMarkedForDeletion, p.XDateInserted
  FROM Person p
 WHERE LTRIM(RTRIM(p.PersonnelNumber)) IN (
        SELECT LTRIM(RTRIM(PersonnelNumber)) FROM Person
         WHERE ISNULL(PersonnelNumber, '') <> ''
         GROUP BY LTRIM(RTRIM(PersonnelNumber)) HAVING COUNT(*) > 1)
 ORDER BY 1, p.XDateInserted;

-- 3  Manager loops (self as manager, or a chain that comes back to the start)
;WITH chain AS (
    SELECT p.UID_Person AS StartUID, p.UID_PersonHead AS NextUID, 1 AS Depth,
           CAST(p.InternalName AS nvarchar(4000)) AS Path
      FROM Person p
     WHERE p.UID_PersonHead IS NOT NULL
    UNION ALL
    SELECT c.StartUID, h.UID_PersonHead, c.Depth + 1,
           CAST(c.Path + N'  ->  ' + h.InternalName AS nvarchar(4000))
      FROM chain c JOIN Person h ON h.UID_Person = c.NextUID
     WHERE c.NextUID <> c.StartUID AND c.Depth < 30 AND h.UID_PersonHead IS NOT NULL
)
SELECT s.InternalName AS Identity_, s.CentralAccount, c.Depth AS LoopLength,
       c.Path + N'  ->  ' + s.InternalName AS ManagerChain
  FROM chain c JOIN Person s ON s.UID_Person = c.StartUID
 WHERE c.NextUID = c.StartUID
 ORDER BY c.Depth, s.InternalName
OPTION (MAXRECURSION 32);

-- 4  Sub identities whose main identity is missing, deleted, or itself a sub identity
SELECT p.InternalName, p.CentralAccount, p.IdentityType, p.UID_PersonMasterIdentity,
       m.InternalName AS MainIdentity, m.CentralAccount AS MainCentralAccount, m.XMarkedForDeletion AS MainMarkedForDeletion,
       CASE WHEN m.UID_Person IS NULL THEN 'main identity does not exist'
            WHEN m.XMarkedForDeletion <> 0 THEN 'main identity marked for deletion'
            WHEN m.UID_PersonMasterIdentity IS NOT NULL THEN 'main identity is itself a sub identity'
            ELSE 'main identity fails another check (see 1-3)' END AS Reason
  FROM Person p
  LEFT JOIN Person m ON m.UID_Person = p.UID_PersonMasterIdentity
 WHERE p.UID_PersonMasterIdentity IS NOT NULL
   AND (m.UID_Person IS NULL OR m.XMarkedForDeletion <> 0 OR m.UID_PersonMasterIdentity IS NOT NULL
        OR UPPER(LTRIM(RTRIM(m.CentralAccount))) IN (
               SELECT UPPER(LTRIM(RTRIM(CentralAccount))) FROM Person WHERE ISNULL(CentralAccount, '') <> ''
                GROUP BY UPPER(LTRIM(RTRIM(CentralAccount))) HAVING COUNT(*) > 1))
 ORDER BY Reason, p.InternalName;

-- 5  Import data source values in use (compare with the value list on v10:
--    Designer > Person > ImportSource; 'Active Directory' is not a valid value there, ADS is)
SELECT ISNULL(ImportSource, '<empty>') AS ImportSource, COUNT(*) AS Identities
  FROM Person
 GROUP BY ImportSource
 ORDER BY 2 DESC;
