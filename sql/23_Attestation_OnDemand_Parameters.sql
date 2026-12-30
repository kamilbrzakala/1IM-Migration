/* =====================================================================
   23 - On Demand attestation: what the case parameter sets hold and
        where they are used
   RUN ON 9.2.2 (or the lifted copy). Read only.

   Background: the customer process CCC_Attestationcase_Create_DialogParameter
   (AttestationCase, Insert, only for the policy "On Demand ...") calls
   CCC_ATT_Copy_ParameterSet_From_Parent. It gives every new case its own
   parameter set, copied from the parameter set of the policy (mandatory
   parameters only), and replaces <AttestationCase.XObjectKey> in the
   QueryWhereClause with the key of the case.

   1  parameters defined on the policy (the template)
   2  the parameter values of the latest cases of this policy
   3  scripts that read or write these parameters
   4  process steps that read these parameters, or start/handle the policy
   ===================================================================== */

DECLARE @Policy nvarchar(256) = N'On Demand Access Attestation';
SET NOCOUNT ON;

-- 1 parameters defined on the policy
SELECT s.DisplayName AS ParameterSet, p.ParameterName, p.DisplayName, p.IsMandatory, p.DataType, p.ParameterType,
       p.DataSourceType, t.TableName + '.' + c.ColumnName AS ValueListFrom, p.QueryWhereClause,
       p.ParameterValue, p.DefaultValue, p.LimitedValues, LEFT(p.ValueScript, 300) AS ValueScript,
       LEFT(p.ValidationScript, 300) AS ValidationScript
  FROM AttestationPolicy ap
  JOIN DialogParameterSet s ON s.ObjectKeyUsedBy = ap.XObjectKey
  JOIN DialogParameter p    ON p.UID_DialogParameterSet = s.UID_DialogParameterSet
  LEFT JOIN DialogColumn c  ON c.UID_DialogColumn = p.UID_DialogColumnQuery
  LEFT JOIN DialogTable t   ON t.UID_DialogTable = c.UID_DialogTable
 WHERE ap.Ident_AttestationPolicy = @Policy
 ORDER BY p.SortOrder, p.ParameterName;

-- 2 parameter values of the latest 50 cases of this policy
SELECT TOP 50 ac.DisplayName AS AttestationCase, ac.XDateInserted, ac.IsClosed, ac.IsGranted,
       p.ParameterName, p.ParameterValue, p.DisplayForParameterValue, p.QueryWhereClause
  FROM AttestationPolicy ap
  JOIN AttestationCase ac   ON ac.UID_AttestationPolicy = ap.UID_AttestationPolicy
  JOIN DialogParameterSet s ON s.ObjectKeyUsedBy = ac.XObjectKey
  JOIN DialogParameter p    ON p.UID_DialogParameterSet = s.UID_DialogParameterSet
 WHERE ap.Ident_AttestationPolicy = @Policy
 ORDER BY ac.XDateInserted DESC, p.ParameterName;

-- how many cases of the policy have / do not have a parameter set
SELECT CASE WHEN s.UID_DialogParameterSet IS NULL THEN 'no parameter set' ELSE 'with parameter set' END AS CaseState,
       COUNT(*) AS Cases, MIN(ac.XDateInserted) AS FirstCase, MAX(ac.XDateInserted) AS LastCase
  FROM AttestationPolicy ap
  JOIN AttestationCase ac        ON ac.UID_AttestationPolicy = ap.UID_AttestationPolicy
  LEFT JOIN DialogParameterSet s ON s.ObjectKeyUsedBy = ac.XObjectKey
 WHERE ap.Ident_AttestationPolicy = @Policy
 GROUP BY CASE WHEN s.UID_DialogParameterSet IS NULL THEN 'no parameter set' ELSE 'with parameter set' END;

-- 3 scripts that use the parameters
SELECT ScriptName, Description,
       CASE WHEN ScriptCode LIKE '%CCC_ATT_Get_Parameter_From_Parent%' THEN 'reads a case parameter' ELSE '' END AS ReadsParameter,
       CASE WHEN ScriptCode LIKE '%DialogParameter%' THEN 'uses DialogParameter' ELSE '' END AS UsesParameterTables
  FROM DialogScript
 WHERE ScriptCode LIKE '%CCC_ATT_Get_Parameter_From_Parent%'
    OR (ScriptCode LIKE '%DialogParameter%' AND ScriptName LIKE 'CCC%')
 ORDER BY ScriptName;

-- 4 process steps that read the parameters or handle the On Demand attestation
SELECT DISTINCT jc.Name AS Process, jc.NoGenerate AS ProcessDisabled, j.Name AS ProcessStep, rp.Name AS StepParameter,
       LEFT(COALESCE(rp.ValueTemplate, ''), 300) AS ValueTemplate
  FROM Job j
  JOIN JobChain jc ON jc.UID_JobChain = j.UID_JobChain
  LEFT JOIN JobRunParameter rp ON rp.UID_Job = j.UID_Job
 WHERE rp.ValueTemplate LIKE '%CCC_ATT_Get_Parameter_From_Parent%'
    OR rp.ValueTemplate LIKE '%DialogParameter%'
    OR rp.ValueTemplate LIKE '%' + @Policy + '%'
    OR j.PreCode LIKE '%CCC_ATT_Get_Parameter_From_Parent%'
    OR j.GenCondition LIKE '%' + @Policy + '%'
    OR jc.Name LIKE 'CCC[_]ATT%'
 ORDER BY jc.Name, j.Name, rp.Name;
