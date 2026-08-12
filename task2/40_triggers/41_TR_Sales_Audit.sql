CREATE OR ALTER TRIGGER dbo.TR_Sales_Audit
ON dbo.Sales
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    SELECT *
    INTO #InsertedChanges
    FROM inserted;

    SELECT *
    INTO #DeletedChanges
    FROM deleted;

    DECLARE @ColumnQueries NVARCHAR(MAX);
    DECLARE @SQL NVARCHAR(MAX);


    SELECT
        @ColumnQueries =
            STRING_AGG(
                CAST(
                    N'
                    SELECT
                        i.Id,
                        ' + CONVERT(NVARCHAR(10), c.column_id) + N' AS ColumnId,
                        ''' + STRING_ESCAPE(c.name, 'json') + N''' AS ColumnName,
                        CONVERT(NVARCHAR(MAX), i.' + QUOTENAME(c.name) + N') AS NewValue,
                        CONVERT(NVARCHAR(MAX), d.' + QUOTENAME(c.name) + N') AS OldValue
                    FROM #InsertedChanges i
                    INNER JOIN #DeletedChanges d
                        ON d.Id = i.Id
                    WHERE
                        CONVERT(NVARCHAR(MAX), i.' + QUOTENAME(c.name) + N')
                            <> CONVERT(NVARCHAR(MAX), d.' + QUOTENAME(c.name) + N')
                        OR (
                            i.' + QUOTENAME(c.name) + N' IS NULL
                            AND d.' + QUOTENAME(c.name) + N' IS NOT NULL
                        )
                        OR (
                            i.' + QUOTENAME(c.name) + N' IS NOT NULL
                            AND d.' + QUOTENAME(c.name) + N' IS NULL
                        )
                    '
                    AS NVARCHAR(MAX)
                ),
                N' UNION ALL '
            )
            WITHIN GROUP (ORDER BY c.column_id)
    FROM sys.columns c
    WHERE c.object_id = OBJECT_ID('dbo.Sales')
      AND c.name <> 'Id'
      AND c.is_computed = 0;

    SET @SQL = N'

        ;WITH Changes AS
        (
            ' + @ColumnQueries + N'
        ),

        JsonParts AS
        (
            SELECT
                Id,
                ColumnId,
                ColumnName,

                JSON_QUERY
                (
                    (
                        SELECT
                            NewValue AS [New],
                            OldValue AS [Old]
                        FOR JSON PATH,
                            WITHOUT_ARRAY_WRAPPER,
                            INCLUDE_NULL_VALUES
                    )
                ) AS JsonValue

            FROM Changes
        )

        INSERT INTO dbo.SalesLog
        (
            Id,
            Changes
        )
        SELECT
            Id,

            ''{'' +
            STRING_AGG
            (
                CAST(
                    ''"'' +
                    STRING_ESCAPE(ColumnName, ''json'') +
                    ''":'' +
                    JsonValue
                    AS NVARCHAR(MAX)
                ),
                '',''
            ) WITHIN GROUP (ORDER BY ColumnId)
            +
            ''}''

        FROM JsonParts
        GROUP BY Id;
    ';

    EXEC sys.sp_executesql @SQL;
END;
GO