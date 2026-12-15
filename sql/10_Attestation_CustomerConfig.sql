/* =====================================================================
   10 - Recipe 8 (Attestation): customer attestation configuration
   [9.2.2] run on the source before the first run of recipe 8,
   [v10]   run on the target after it - the counts should match.

   Recipe 8 copies: QERPickCategory, QERPickedItem, AttestationType,
   AttestationObject, AttestationObjectHasPWODM, AttestationWizardParm(Opt),
   AttestationPolicyGroup, AttestationPolicy, AttestationPolicyHasApprover.
   Not copied: runs/cases/history (runtime), AttestationPolicyInArea and
   AttestationPolicyHasMControl (compliance areas / mitigating controls
   are not mirrored). Attestation schedules must come with layer 0.
   ===================================================================== */
SELECT 'AttestationPolicy' AS T, COUNT(*) AS Customer FROM AttestationPolicy WHERE (UID_AttestationPolicy NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_AttestationPolicy LIKE 'CCC-%') AND XMarkedForDeletion = 0
UNION ALL SELECT 'AttestationPolicyGroup', COUNT(*) FROM AttestationPolicyGroup WHERE (UID_AttestationPolicyGroup NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_AttestationPolicyGroup LIKE 'CCC-%') AND XMarkedForDeletion = 0
UNION ALL SELECT 'AttestationObject', COUNT(*) FROM AttestationObject WHERE (UID_AttestationObject NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_AttestationObject LIKE 'CCC-%') AND XMarkedForDeletion = 0
UNION ALL SELECT 'AttestationType', COUNT(*) FROM AttestationType WHERE (UID_AttestationType NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_AttestationType LIKE 'CCC-%') AND XMarkedForDeletion = 0
UNION ALL SELECT 'AttestationWizardParm', COUNT(*) FROM AttestationWizardParm WHERE (UID_AttestationWizardParm NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_AttestationWizardParm LIKE 'CCC-%') AND XMarkedForDeletion = 0
UNION ALL SELECT 'QERPickCategory', COUNT(*) FROM QERPickCategory WHERE (UID_QERPickCategory NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_QERPickCategory LIKE 'CCC-%') AND XMarkedForDeletion = 0
UNION ALL SELECT 'AttestationPolicyInArea (customer policy, not copied)', COUNT(*) FROM AttestationPolicyInArea WHERE UID_AttestationPolicy NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_AttestationPolicy LIKE 'CCC-%'
UNION ALL SELECT 'AttestationPolicyHasMControl (customer policy, not copied)', COUNT(*) FROM AttestationPolicyHasMControl WHERE UID_AttestationPolicy NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR UID_AttestationPolicy LIKE 'CCC-%'
UNION ALL SELECT 'AttestationRun (runtime, not copied)', COUNT(*) FROM AttestationRun
UNION ALL SELECT 'AttestationCase (runtime, not copied)', COUNT(*) FROM AttestationCase
UNION ALL SELECT 'Customer schedules used by attestation policies (layer 0)', COUNT(*) FROM DialogSchedule s WHERE (s.UID_DialogSchedule NOT LIKE '[A-Z][A-Z0-9][A-Z0-9]-%' OR s.UID_DialogSchedule LIKE 'CCC-%') AND EXISTS (SELECT 1 FROM AttestationPolicy p WHERE p.UID_DialogSchedule = s.UID_DialogSchedule);
