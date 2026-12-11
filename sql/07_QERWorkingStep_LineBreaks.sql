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
--    Customer steps only (shipped steps are not copied).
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
--    Shows whether v10 still holds an older condition.
-- ---------------------------------------------------------------------
DECLARE @Uid varchar(38) = '';   -- UID_QERWorkingStep from section 2
SELECT s.UID_QERWorkingStep, s.Ident_PWODecisionStep, LEN(s.WhereClause) AS Len,
       s.WhereClause, s.XDateUpdated, s.XUserUpdated
FROM QERWorkingStep s
WHERE s.UID_QERWorkingStep = @Uid;
