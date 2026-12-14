CREATE OR ALTER PROC [dbo].[RSP_KioskSalesByHour]
--DECLARE
@Date1 Date = '1 JAN 1900',
@Date2 Date = '1 JAN 1900',
@DIV VARCHAR(3)='%',
@MGROUP VARCHAR(100) = ''
AS
--SET @Date1 ='1 MAR 2026' ; SET @Date2 ='5 APR 2026' ; SET @DIV = '%'; set @MGROUP = 'KFC'
SET NOCOUNT ON;

IF @DATE1 < '1 JAN 2000'
BEGIN
    SET @DATE2 = GETDATE()
    SET @DATE1 = GETDATE()
END

-- Calculate previous period date range (same duration, immediately before @Date1)
DECLARE @DAYEND   INT
DECLARE @DayDiff  INT = DATEDIFF(DAY, @Date1, @Date2)   -- range length in days
DECLARE @PrevDate1 DATE = DATEADD(DAY, -(@DayDiff + 1), @Date1)  -- prev period start
DECLARE @PrevDate2 DATE = DATEADD(DAY, -1, @Date1)               -- prev period end

SELECT @DAYEND = ENABLECOMPULSORYDAYEND FROM SETTING

IF OBJECT_ID('TEMPDB..#DATA')   IS NOT NULL DROP TABLE #DATA
IF OBJECT_ID('TEMPDB..#RESULT') IS NOT NULL DROP TABLE #RESULT

-- Pull both current and previous period in one shot
SELECT 
    IIF(@DAYEND = 0, M.TRNDATE, M.TRN_DATE) TRNDATE,
    M.TRNTIME,
    P.NETAMOUNT * IIF(M.VoucherType IN ('RE','CN'), -1, 1) NETAMNT,
    CASE 
        WHEN IIF(@DAYEND = 0, M.TRNDATE, M.TRN_DATE) BETWEEN @Date1  AND @Date2  THEN 'Current'
        WHEN IIF(@DAYEND = 0, M.TRNDATE, M.TRN_DATE) BETWEEN @PrevDate1 AND @PrevDate2 THEN 'Previous'
    END AS Period
INTO #DATA
FROM SALES_TRNMAIN M WITH (NOLOCK) 
JOIN SALES_TRNPROD P WITH (NOLOCK) ON M.VCHRNO = P.VCHRNO
JOIN vwItemHeirarchy H ON P.MCODE=H.MCODE
WHERE M.DIVISION LIKE @DIV
  AND IIF(@DAYEND = 0, M.TRNDATE, M.TRN_DATE) BETWEEN @PrevDate1 AND @Date2  -- covers both periods
  AND (ISNULL(@MGroup,'') = '' OR H.[Main Group] = @MGROUP)

SELECT 
    TRNDATE, TRNTIME, Period,
    NETAMNT  overallsales
INTO #RESULT
FROM #DATA

;WITH Bucketed AS
(
    SELECT
        CASE 
            WHEN TRNTIME BETWEEN '00:00' AND '02:00' THEN '00-02'
            WHEN TRNTIME BETWEEN '02:00' AND '04:00' THEN '02-04'
            WHEN TRNTIME BETWEEN '04:00' AND '06:00' THEN '04-06'
            WHEN TRNTIME BETWEEN '06:00' AND '08:00' THEN '06-08'
            WHEN TRNTIME BETWEEN '08:00' AND '10:00' THEN '08-10'
            WHEN TRNTIME BETWEEN '10:00' AND '12:00' THEN '10-12'
            WHEN TRNTIME BETWEEN '12:00' AND '14:00' THEN '12-14'
            WHEN TRNTIME BETWEEN '14:00' AND '16:00' THEN '14-16'
            WHEN TRNTIME BETWEEN '16:00' AND '18:00' THEN '16-18'
            WHEN TRNTIME BETWEEN '18:00' AND '20:00' THEN '18-20'
            WHEN TRNTIME BETWEEN '20:00' AND '22:00' THEN '20-22'
            WHEN TRNTIME BETWEEN '22:00' AND '24:00' THEN '22-24'
        END hr,
        Period, overallsales
    FROM #RESULT
)
SELECT
    hr                                                          [hour],

    -- Current period
    CONVERT(DECIMAL(18,2),
        SUM(IIF(Period = 'Current',  overallsales,  0)))       curSales,

    -- Previous period
    CONVERT(DECIMAL(18,2),
        SUM(IIF(Period = 'Previous', overallsales, 0)))        prevSales,

    -- Variance
    CONVERT(DECIMAL(18,2),
        SUM(IIF(Period = 'Current',  overallsales, 0))
        - SUM(IIF(Period = 'Previous', overallsales, 0)))      salesVariance,

    -- % Change (null-safe)
    CONVERT(DECIMAL(18,2),
        CASE WHEN SUM(IIF(Period = 'Previous', overallsales, 0)) = 0 THEN NULL
             ELSE (SUM(IIF(Period = 'Current',  overallsales, 0))
                 - SUM(IIF(Period = 'Previous', overallsales, 0)))
                 / SUM(IIF(Period = 'Previous', overallsales, 0)) * 100
        END)                                                   salesPctChange

FROM Bucketed
GROUP BY hr
ORDER BY CAST(SUBSTRING(hr, 1, CHARINDEX('-', hr) - 1) AS INT)

IF OBJECT_ID('TEMPDB..#DATA')   IS NOT NULL DROP TABLE #DATA
IF OBJECT_ID('TEMPDB..#RESULT') IS NOT NULL DROP TABLE #RESULT