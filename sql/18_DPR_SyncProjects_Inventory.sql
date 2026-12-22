/* =====================================================================
   18 - Synchronization projects inventory (sizing of the DPR cut-over)
   RUN ON 9.2.2 (or the lifted copy). Read only.

   One row per synchronization project: target system type, version,
   number of start-up configurations, mappings, workflows (projection
   configs), variable sets, connected root objects and sync servers,
   plus where the project is in use (scheduled / target system bound).
   ===================================================================== */

SET NOCOUNT ON;

SELECT s.DisplayName                                     AS SyncProject,
       sc.SystemType, sc.SystemSubType, sc.SystemVersion,
       (SELECT COUNT(*) FROM DPRProjectionConfig pc WHERE pc.UID_DPRShell = s.UID_DPRShell)   AS StartupConfigs,
       (SELECT COUNT(*) FROM DPRSystemVariableSet v WHERE v.UID_DPRShell = s.UID_DPRShell)    AS VariableSets,
       (SELECT COUNT(*) FROM DPRSystemConnection c WHERE c.UID_DPRShell = s.UID_DPRShell)     AS Connections,
       (SELECT COUNT(DISTINCT r.ObjectKeyRoot)
          FROM DPRRootObjConnectionInfo r
          JOIN DPRSystemConnection c ON c.UID_DPRSystemConnection = r.UID_DPRSystemConnection
         WHERE c.UID_DPRShell = s.UID_DPRShell)                                               AS RootObjects,
       (SELECT STRING_AGG(q.Ident_Server, ', ')
          FROM (SELECT DISTINCT srv.Ident_Server
                  FROM DPRRootObjConnectionInfo r
                  JOIN DPRSystemConnection c ON c.UID_DPRSystemConnection = r.UID_DPRSystemConnection
                  JOIN QBMServer srv ON srv.UID_QBMServer = r.UID_QBMServer
                 WHERE c.UID_DPRShell = s.UID_DPRShell) q)                                    AS SyncServers,
       s.IsFinalized, s.MigrationState, s.ScriptLanguage, s.XDateUpdated AS LastChanged
  FROM DPRShell s
  OUTER APPLY (SELECT TOP 1 x.SystemType, x.SystemSubType, x.SystemVersion
                 FROM DPRSchema x
                WHERE x.UID_DPRShell = s.UID_DPRShell
                  AND x.SystemType NOT LIKE '%OneIdentityManager%' AND x.SystemType NOT LIKE '%Dialog%'
                ORDER BY x.SystemType) sc
 ORDER BY sc.SystemType, s.DisplayName;
