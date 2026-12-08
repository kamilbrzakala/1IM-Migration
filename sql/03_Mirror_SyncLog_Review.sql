/*
  [v10] Review a mirror run without opening the report
  (the report renders every logged change and can run out of memory).
*/

-------------------------------------------------------------------
-- 1. Last runs
-------------------------------------------------------------------
SELECT TOP 20 UID_DPRJournal, ProjectionConfigDisplay, ProjectionStartInfoDisplay, ProjectionState,
       CreationTime, CompletionTime
FROM DPRJournal
ORDER BY CreationTime DESC;

-------------------------------------------------------------------
-- 2. Errors grouped by cause (set the run)
-------------------------------------------------------------------
DECLARE @j varchar(38) = '<UID_DPRJournal>';

SELECT ProjectionStepDisplay, LEFT(Reason, 300) AS Reason, COUNT(*) AS N
FROM DPRJournalFailure
WHERE UID_DPRJournal = @j
GROUP BY ProjectionStepDisplay, LEFT(Reason, 300)
ORDER BY N DESC;

-- all failed objects
SELECT ProjectionStepDisplay, ObjectState, ObjectDisplay, Reason
FROM DPRJournalFailure
WHERE UID_DPRJournal = @j
ORDER BY ProjectionStepDisplay, ObjectDisplay;

-- objects per step and run messages
SELECT SchemaTypeName, Method, ObjectState, COUNT(*) AS N
FROM DPRJournalObject
WHERE UID_DPRJournal = @j
GROUP BY SchemaTypeName, Method, ObjectState;

SELECT SequenceNumber, MessageType, MessageContext, MessageString
FROM DPRJournalMessage
WHERE UID_DPRJournal = @j
ORDER BY SequenceNumber;

-------------------------------------------------------------------
-- 3. Errors of the last run of one recipe (here: 1 Base data)
-------------------------------------------------------------------
SELECT f.ProjectionStepDisplay, LEFT(f.Reason, 300) AS Reason, COUNT(*) AS N
FROM DPRJournalFailure f
WHERE f.UID_DPRJournal = (SELECT TOP 1 UID_DPRJournal FROM DPRJournal
                          WHERE ProjectionConfigDisplay LIKE '%1 Base data%' ORDER BY CreationTime DESC)
GROUP BY f.ProjectionStepDisplay, LEFT(f.Reason, 300)
ORDER BY N DESC;

-------------------------------------------------------------------
-- 4. Full error text (Reason is nvarchar(max) - nothing is cut in the table)
--    Grids cut long values; these variants show the whole text.
-------------------------------------------------------------------
-- length of each reason
SELECT ObjectDisplay, LEN(Reason) AS ReasonLength
FROM DPRJournalFailure
WHERE UID_DPRJournal = @j
ORDER BY ReasonLength DESC;

-- SSMS: click the XML cell to open the whole text in a new tab
SELECT ObjectDisplay,
       CAST('<r><![CDATA[' + REPLACE(Reason, ']]>', ']] >') + ']]></r>' AS xml) AS ReasonFull
FROM DPRJournalFailure
WHERE UID_DPRJournal = @j;

-- any grid: the text in pieces of 250 characters, one row per piece
SELECT f.ObjectDisplay, n.Part, SUBSTRING(f.Reason, (n.Part - 1) * 250 + 1, 250) AS ReasonPart
FROM DPRJournalFailure f
CROSS APPLY (SELECT TOP (CEILING(LEN(f.Reason) / 250.0)) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS Part
             FROM sys.all_objects) n
WHERE f.UID_DPRJournal = @j
ORDER BY f.ObjectDisplay, n.Part;
