/* =====================================================================
   08 - Recipe 4 errors: approval steps (PWODecisionStep)
   "[810025] PWODecisionStep: Write permission denied for value 'CountApprover'"

   In v10 the number of approvers of a step depends on its approval
   procedure (QER.Customizer reads FK(UID_PWODecisionRule).MaxCountApprover).
   For procedures without a human approver (CD calculated, EX external,
   CR, SB) v10 keeps CountApprover = 0 and does not let it be written.
   A 9.2.2 step of such a procedure with another value fails on insert.
   ===================================================================== */

-- ---------------------------------------------------------------------
-- 1. v10: CountApprover per approval procedure (shows which ones are 0)
-- ---------------------------------------------------------------------
SELECT r.DecisionRule, r.MaxCountApprover, s.CountApprover, COUNT(*) AS Steps
FROM PWODecisionStep s
JOIN PWODecisionRule r ON r.UID_PWODecisionRule = s.UID_PWODecisionRule
GROUP BY r.DecisionRule, r.MaxCountApprover, s.CountApprover
ORDER BY r.DecisionRule, s.CountApprover;

-- ---------------------------------------------------------------------
-- 2. 9.2.2 (run on the SOURCE): steps that will fail - procedure without
--    a human approver and CountApprover <> 0
-- ---------------------------------------------------------------------
SELECT m.Ident_PWODecisionSubMethod AS Workflow, s.Ident_PWODecisionStep AS Step, s.UID_PWODecisionStep,
       r.DecisionRule, r.MaxCountApprover, s.CountApprover
FROM PWODecisionStep s
JOIN PWODecisionRule r ON r.UID_PWODecisionRule = s.UID_PWODecisionRule
LEFT JOIN PWODecisionSubMethod m ON m.UID_PWODecisionSubMethod = s.UID_PWODecisionSubMethod
WHERE r.DecisionRule IN ('CD', 'EX', 'CR', 'SB')
  AND ISNULL(s.CountApprover, 0) <> 0
ORDER BY Workflow, Step;

-- ---------------------------------------------------------------------
-- 3. v10 after the fix: the failed steps are present
--    (paste the UIDs from section 2)
-- ---------------------------------------------------------------------
-- SELECT s.UID_PWODecisionStep, s.Ident_PWODecisionStep, s.CountApprover
-- FROM PWODecisionStep s
-- WHERE s.UID_PWODecisionStep IN ( /* UIDs from section 2 */ );
