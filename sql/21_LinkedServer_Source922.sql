/* =====================================================================
   21 - Linked server to the 9.2.2 SQL server (source for recipe 9)
   RUN ON the v10 SQL server, as a login with sysadmin rights
   (or ALTER ANY LINKED SERVER + ALTER ANY LOGIN).

   Needed when the 9.2.2 database is on another SQL server than v10.
   sql/19 then uses  @Source = N'[<LinkedServerName>].[D1IM]'.

   Login: by default the linked server uses the Windows login of the
   person who runs the query (@useself = TRUE). This works when you run
   SSMS on the v10 server itself. From a workstation it needs Kerberos
   delegation ("double hop"); without it the test in section 2 fails with
   "Login failed for user 'NT AUTHORITY\ANONYMOUS LOGON'". Then either run
   SSMS on the v10 server (remote desktop), or map a read-only SQL login
   (section 1b) that the customer DBA creates on the 9.2.2 server.

   Remove the linked server after go-live (section 3).
   ===================================================================== */

DECLARE @LinkedServer sysname       = N'fhcdbidmmp01';   -- name used in @Source of sql/19
DECLARE @DataSource   nvarchar(256) = N'fhcdbidmmp01';   -- 9.2.2 SQL server (host or host\instance)

-- 1 create the linked server (read only use, Windows login of the caller)
IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = @LinkedServer)
BEGIN
  EXEC master.dbo.sp_addlinkedserver
       @server     = @LinkedServer,
       @srvproduct = N'',
       @provider   = N'MSOLEDBSQL',
       @datasrc    = @DataSource,
       @provstr    = N'TrustServerCertificate=Yes;';
  EXEC master.dbo.sp_addlinkedsrvlogin @rmtsrvname = @LinkedServer, @useself = N'TRUE';
  EXEC master.dbo.sp_serveroption @server = @LinkedServer, @optname = N'data access', @optvalue = N'true';
  EXEC master.dbo.sp_serveroption @server = @LinkedServer, @optname = N'rpc out',     @optvalue = N'false';
END

-- 1b (only if section 2 fails with ANONYMOUS LOGON and SSMS cannot run on the v10 server)
--    map all local logins to a read-only SQL login on the 9.2.2 server; the DBA types the password
-- EXEC master.dbo.sp_addlinkedsrvlogin @rmtsrvname = N'fhcdbidmmp01', @useself = N'FALSE',
--      @locallogin = NULL, @rmtuser = N'<readonly login>', @rmtpassword = N'<password>';

-- 2 test: must return the number of requests in 9.2.2
DECLARE @sql nvarchar(max) = N'SELECT OrderState, COUNT(*) AS Requests FROM ' + QUOTENAME(@LinkedServer)
                           + N'.[D1IM].dbo.PersonWantsOrg GROUP BY OrderState ORDER BY 2 DESC';
EXEC (@sql);

-- 3 remove after go-live
-- EXEC master.dbo.sp_dropserver @server = N'fhcdbidmmp01', @droplogins = 'droplogins';
