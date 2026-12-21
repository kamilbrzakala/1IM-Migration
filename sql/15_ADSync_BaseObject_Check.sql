/*
  [v10] AD synchronization project moved with the Database Transporter:
  does the domain object exist, and does the project point to it?
  The transport moves the project (DPR* tables), not the ADSDomain object.
*/

-- 1. AD domains in this database, with the number of loaded objects
SELECT d.UID_ADSDomain, d.Ident_Domain, d.ADSDomainName, d.DistinguishedName,
       d.UID_ADSForest, f.Name AS Forest, d.XUserInserted, d.XDateInserted,
       (SELECT COUNT(*) FROM ADSContainer c WHERE c.UID_ADSDomain = d.UID_ADSDomain) AS Containers,
       (SELECT COUNT(*) FROM ADSAccount a WHERE a.UID_ADSDomain = d.UID_ADSDomain) AS Accounts,
       (SELECT COUNT(*) FROM ADSGroup g WHERE g.UID_ADSDomain = d.UID_ADSDomain) AS Groups
FROM ADSDomain d
LEFT JOIN ADSForest f ON f.UID_ADSForest = d.UID_ADSForest
ORDER BY d.ADSDomainName;

-- 2. AD projects: root DN from the variable set vs. domain object vs. base object
SELECT s.DisplayName AS Project, vs.DisplayName AS VariableSet, v.Value AS RootDN,
       d.ADSDomainName AS DomainInDb, r.ObjectKeyRoot, srv.Ident_Server AS SyncServer,
       CASE WHEN d.UID_ADSDomain IS NULL THEN 'domain object missing'
            WHEN r.UID_DPRRootObjConnectionInfo IS NULL THEN 'no base object'
            WHEN r.ObjectKeyRoot <> d.XObjectKey THEN 'base object is not this domain'
            ELSE 'OK' END AS Result
FROM DPRSystemVariable v
JOIN DPRSystemVariableSet vs ON vs.UID_DPRSystemVariableSet = v.UID_DPRSystemVariableSet
JOIN DPRShell s ON s.UID_DPRShell = vs.UID_DPRShell
LEFT JOIN ADSDomain d ON d.DistinguishedName = v.Value
LEFT JOIN DPRRootObjConnectionInfo r ON r.UID_DPRSystemVariableSet = vs.UID_DPRSystemVariableSet
LEFT JOIN QBMServer srv ON srv.UID_QBMServer = r.UID_QBMServer
WHERE v.Name = 'CP_ADRootdn'
ORDER BY s.DisplayName;