CREATE OR ALTER PROCEDURE dbo.SP_ANALYZE_PRODUCT_PRICES
    @Agg VARCHAR(10),
    @CostList VARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;

    SET @Agg = LOWER(LTRIM(RTRIM(@Agg)));

    IF @Agg NOT IN ('avg', 'min', 'max')
    BEGIN
        THROW 50001, 'Ошибочный @Agg. Валидные параметры: avg, min, max.', 1;
    END;

    CREATE TABLE #Costs
    (
        CostValue NUMERIC(18, 2) NOT NULL PRIMARY KEY
    );

    INSERT INTO #Costs (CostValue)
    SELECT DISTINCT
        TRY_CONVERT(NUMERIC(18, 2), LTRIM(RTRIM(value)))
    FROM STRING_SPLIT(@CostList, ',')
    WHERE TRY_CONVERT(NUMERIC(18, 2), LTRIM(RTRIM(value))) IS NOT NULL;


    IF NOT EXISTS (SELECT 1 FROM #Costs)
    BEGIN
        THROW 50002, '@CostList не содержит валидных значений.', 1;
    END;

    CREATE TABLE #Ranges
    (
        RangeId INT NOT NULL PRIMARY KEY,
        RangeName VARCHAR(100) NOT NULL,
        MinCost NUMERIC(18, 2) NULL,
        MaxCost NUMERIC(18, 2) NULL
    );


    INSERT INTO #Ranges (RangeId, RangeName, MinCost, MaxCost)

	SELECT
		1,
		'< ' + CONVERT(VARCHAR(50), MIN(CostValue)),
		NULL,
		MIN(CostValue)
	FROM #Costs

	UNION ALL

	SELECT
		ROW_NUMBER() OVER (ORDER BY CostValue) + 1,
		'>= ' + CONVERT(VARCHAR(50), CostValue)
			+ ' - < '
			+ CONVERT(VARCHAR(50), NextBound),
		CostValue,
		NextBound
	FROM
	(
		SELECT
			CostValue,
			LEAD(CostValue) OVER (ORDER BY CostValue) AS NextBound
		FROM #Costs
	) B
	WHERE NextBound IS NOT NULL

	UNION ALL

	SELECT
		COUNT(*) + 1,
		'>= ' + CONVERT(VARCHAR(50), MAX(CostValue)),
		MAX(CostValue),
		NULL
	FROM #Costs;

    DECLARE @Columns NVARCHAR(MAX);
    DECLARE @SQL NVARCHAR(MAX);

    SELECT
        @Columns =
            STRING_AGG(
                QUOTENAME(RangeName),
                ','
            ) WITHIN GROUP (ORDER BY RangeId)
    FROM #Ranges;


    SET @SQL = N'
        SELECT ' + @Columns + N'
        FROM
        (
            SELECT
                R.RangeName,
                P.COST
            FROM PRODUCTS P
            INNER JOIN #Ranges R
                ON (R.MinCost IS NULL OR P.COST >= R.MinCost)
               AND (R.MaxCost IS NULL OR P.COST < R.MaxCost)
        ) AS SourceData
        PIVOT
        (
            ' + UPPER(@Agg) + N'(COST)
            FOR RangeName IN (' + @Columns + N')
        ) AS P;
    ';

    EXEC sp_executesql @SQL;
END;
GO