/* =====================================================================
   20 - Recipe 9 check: requests in v10
   RUN ON v10. Read only.
   Recipe 9 (sql/19) keeps the dates of 9.2.2: XDateInserted, OrderDate
   and XUserInserted are the original values, so loaded requests do not
   show today's date. Only rows changed by a re-run get a new XDateUpdated.
   ===================================================================== */

SELECT COUNT(*) AS Requests, MIN(XDateInserted) AS FirstInserted, MAX(XDateInserted) AS LastInserted, MAX(XDateUpdated) AS LastUpdated
  FROM PersonWantsOrg;

SELECT DisplayPersonOrdered, DisplayOrg, OrderState, OrderDate, XDateInserted, XUserInserted, XDateUpdated, XUserUpdated
  FROM PersonWantsOrg
 ORDER BY XDateUpdated DESC;
