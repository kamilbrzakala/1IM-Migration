/* =====================================================================
   07 - Recipe 4 errors: approval steps (QERWorkingStep)
   "[810206] The value 'Condition' must not contain line breaks."

   In v10 the column QERWorkingStep.WhereClause (caption "Condition") is
   defined as single-line (DialogColumn.isMultilineContent = 0). The
   check runs only when a row is saved, so existing rows with line
   breaks stay as they are, but the mirror cannot insert or update them.
   PWODecisionStep.WhereClause is multi-line and is not affected.
   ===================================================================== */

-- ---------------------------------------------------------------------
-- 1. v10: confirm the column definition
-- ---------------------------------------------------------------------
SELECT t.TableName, c.ColumnName, c.Caption, c.isMultilineContent
FROM DialogColumn c
JOIN DialogTable t ON t.UID_DialogTable = c.UID_DialogTable
WHERE c.ColumnName = 'WhereClause'
  AND t.TableName IN ('QERWorkingStep', 'PWODecisionStep');

-- ---------------------------------------------------------------------
-- 2. 9.2.2 (run on the SOURCE): approval steps whose condition has line
--    breaks. HasLineComment = 1 means the condition contains "--": joining
--    the lines would turn the rest of the condition into a comment, so
--    such a condition must be rewritten by hand, not just joined.
--    Customer steps only (approximate: some shipped steps have plain GUIDs).
-- ---------------------------------------------------------------------
SELECT m.Ident_PWODecisionSubMethod AS Workflow,
       s.Ident_PWODecisionStep      AS Step,
       s.LevelNumber,
       s.UID_QERWorkingStep,
       LEN(s.WhereClause) - LEN(REPLACE(REPLACE(s.WhereClause, CHAR(13), ''), CHAR(10), '')) AS LineBreakChars,
       CASE WHEN s.WhereClause LIKE '%--%' THEN 1 ELSE 0 END AS HasLineComment,
       REPLACE(REPLACE(REPLACE(s.WhereClause, CHAR(13) + CHAR(10), ' '), CHAR(10), ' '), CHAR(13), ' ') AS SingleLinePreview
FROM QERWorkingStep s
LEFT JOIN QERWorkingMethod m ON m.UID_QERWorkingMethod = s.UID_QERWorkingMethod
WHERE (s.WhereClause LIKE '%' + CHAR(10) + '%' OR s.WhereClause LIKE '%' + CHAR(13) + '%')
  AND (s.UID_QERWorkingStep NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR s.UID_QERWorkingStep LIKE 'CCC-%')
ORDER BY Workflow, s.LevelNumber;

-- ---------------------------------------------------------------------
-- 3. Compare one step in both databases (run on each; set the UID).
--    The text can look the same in the editor and still differ in
--    invisible characters (CR/LF line endings, tabs, trailing spaces).
--    Same Hash on both sides = identical condition.
-- ---------------------------------------------------------------------
DECLARE @Uid varchar(38) = '';   -- UID_QERWorkingStep from section 2
SELECT s.UID_QERWorkingStep, s.Ident_PWODecisionStep,
       LEN(s.WhereClause)        AS Len,
       DATALENGTH(s.WhereClause) AS Bytes,
       LEN(s.WhereClause) - LEN(REPLACE(s.WhereClause, CHAR(13), '')) AS CR,
       LEN(s.WhereClause) - LEN(REPLACE(s.WhereClause, CHAR(10), '')) AS LF,
       LEN(s.WhereClause) - LEN(REPLACE(s.WhereClause, CHAR(9), ''))  AS Tabs,
       CONVERT(varchar(64), HASHBYTES('SHA2_256', s.WhereClause), 2)  AS Hash,
       s.WhereClause
FROM QERWorkingStep s
WHERE s.UID_QERWorkingStep = @Uid;

-- ---------------------------------------------------------------------
-- 4. Steps with the same name: one workflow with parallel steps, or
--    several workflows with the same name? (run on 9.2.2 and v10)
-- ---------------------------------------------------------------------
SELECT m.UID_QERWorkingMethod, m.Ident_PWODecisionSubMethod AS Workflow,
       s.LevelNumber, s.SubLevelNumber, s.Ident_PWODecisionStep AS Step, s.UID_QERWorkingStep
FROM QERWorkingStep s
JOIN QERWorkingMethod m ON m.UID_QERWorkingMethod = s.UID_QERWorkingMethod
WHERE s.Ident_PWODecisionStep = N'Future Approvers Exists'
ORDER BY m.UID_QERWorkingMethod, s.LevelNumber, s.SubLevelNumber;

-- ---------------------------------------------------------------------
-- 5. One step by name, with line breaks and hash (run on 9.2.2 and v10)
-- ---------------------------------------------------------------------
SELECT s.UID_QERWorkingStep, s.UID_QERWorkingMethod, m.Ident_PWODecisionSubMethod AS Workflow,
       s.LevelNumber, s.SubLevelNumber,
       LEN(s.WhereClause) AS Len,
       LEN(s.WhereClause) - LEN(REPLACE(s.WhereClause, CHAR(13), '')) AS CR,
       LEN(s.WhereClause) - LEN(REPLACE(s.WhereClause, CHAR(10), '')) AS LF,
       CONVERT(varchar(64), HASHBYTES('SHA2_256', s.WhereClause), 2) AS Hash
FROM QERWorkingStep s
LEFT JOIN QERWorkingMethod m ON m.UID_QERWorkingMethod = s.UID_QERWorkingMethod
WHERE s.Ident_PWODecisionStep = N'Future Approvers Exists'
ORDER BY Workflow, s.LevelNumber, s.SubLevelNumber;

-- ---------------------------------------------------------------------
-- 6. All steps of a workflow, name in brackets to show stray spaces
--    (run on 9.2.2 and v10 and compare level by level)
-- ---------------------------------------------------------------------
SELECT m.UID_QERWorkingMethod, m.Ident_PWODecisionSubMethod AS Workflow, s.UID_QERWorkingStep,
       '[' + s.Ident_PWODecisionStep + ']' AS Step, s.LevelNumber, s.SubLevelNumber, s.UID_PWODecisionStep,
       LEN(s.WhereClause) AS Len,
       LEN(s.WhereClause) - LEN(REPLACE(s.WhereClause, CHAR(10), '')) AS LF
FROM QERWorkingMethod m
LEFT JOIN QERWorkingStep s ON s.UID_QERWorkingMethod = m.UID_QERWorkingMethod
WHERE m.Ident_PWODecisionSubMethod LIKE N'Business Role Membership%'
   OR s.Ident_PWODecisionStep LIKE N'%Approvers%'
ORDER BY Workflow, m.UID_QERWorkingMethod, s.LevelNumber, s.SubLevelNumber;

-- ---------------------------------------------------------------------
-- 7. v10: did the sync ever write this step? (needs the sync log)
-- ---------------------------------------------------------------------
SELECT j.CreationTime, o.Method, o.ObjectDisplay, o.SchemaTypeName
FROM DPRJournalObject o
JOIN DPRJournal j ON j.UID_DPRJournal = o.UID_DPRJournal
WHERE o.SchemaUid = '5A05B6AC-B44E-4774-8A4D-F7EBBF62F6DB'
   OR o.ObjectIdentifier LIKE '%5A05B6AC-B44E-4774-8A4D-F7EBBF62F6DB%'
ORDER BY j.CreationTime;

-- ---------------------------------------------------------------------
-- 8. Workflows with the same name: steps, first level, which approval
--    policies use them, how many requests point to them.
--    FirstLevel > 0 in v10 = the first levels failed to load (line breaks).
--    Run on 9.2.2 and v10.
-- ---------------------------------------------------------------------
SELECT m.UID_QERWorkingMethod, m.Ident_PWODecisionSubMethod AS Workflow,
       (SELECT COUNT(*)          FROM QERWorkingStep s WHERE s.UID_QERWorkingMethod = m.UID_QERWorkingMethod) AS Steps,
       (SELECT MIN(s.LevelNumber) FROM QERWorkingStep s WHERE s.UID_QERWorkingMethod = m.UID_QERWorkingMethod) AS FirstLevel,
       (SELECT STRING_AGG(p.Ident_PWODecisionMethod, ', ') FROM PWODecisionMethod p
         WHERE m.UID_QERWorkingMethod IN (p.UID_SubMethodOrderProduct, p.UID_SubMethodOrderProlongate, p.UID_SubMethodOrderUnsubscribe)) AS UsedByPolicies,
       (SELECT COUNT(*) FROM PersonWantsOrg w WHERE w.UID_QERWorkingMethod = m.UID_QERWorkingMethod) AS Requests
FROM QERWorkingMethod m
WHERE m.Ident_PWODecisionSubMethod LIKE N'Business Role Membership%'
ORDER BY Workflow, m.UID_QERWorkingMethod;

-- =====================================================================
-- FINDING (11 Dec 2026): QERWorkingMethod / QERWorkingStep are NOT the
-- approval workflow the Manager shows. The workflow and its steps are
-- PWODecisionSubMethod / PWODecisionStep (PWODecisionStep.WhereClause is
-- multi-line, so line breaks are allowed there). QERWorkingMethod /
-- QERWorkingStep is a working copy per RevisionNumber, created by the
-- procedure QER_PGIQERWorkingMethod when a request needs it (direct
-- INSERT, no object-layer checks). Five "Business Role Membership V3"
-- rows = five revisions of one workflow. Only runtime tables point to
-- them (PersonWantsOrg, AttestationCase, PWOHelperPWO, AttestationHelper).
-- =====================================================================

-- 9. Workflow definition vs its working copies (run on 9.2.2 and v10)
SELECT d.UID_PWODecisionSubMethod, d.Ident_PWODecisionSubMethod AS Workflow, d.RevisionNumber AS CurrentRevision,
       w.UID_QERWorkingMethod, w.RevisionNumber AS WorkingCopyRevision,
       (SELECT COUNT(*) FROM QERWorkingStep s  WHERE s.UID_QERWorkingMethod    = w.UID_QERWorkingMethod)    AS WorkingSteps,
       (SELECT COUNT(*) FROM PWODecisionStep p WHERE p.UID_PWODecisionSubMethod = d.UID_PWODecisionSubMethod) AS DefinedSteps
FROM PWODecisionSubMethod d
LEFT JOIN QERWorkingMethod w ON w.UID_PWODecisionSubMethod = d.UID_PWODecisionSubMethod
WHERE d.Ident_PWODecisionSubMethod LIKE N'Business Role Membership%'
ORDER BY Workflow, w.RevisionNumber;

-- 10. Tables that reference the working copy (v10; runtime data only)
SELECT pt.TableName AS ParentTable, t.TableName AS ChildTable, c.ColumnName
FROM QBMRelation r
JOIN DialogColumn c  ON c.UID_DialogColumn  = r.UID_ChildColumn
JOIN DialogTable t   ON t.UID_DialogTable   = c.UID_DialogTable
JOIN DialogColumn pc ON pc.UID_DialogColumn = r.UID_ParentColumn
JOIN DialogTable pt  ON pt.UID_DialogTable  = pc.UID_DialogTable
WHERE pt.TableName IN ('QERWorkingMethod', 'QERWorkingStep')
ORDER BY pt.TableName, t.TableName;
