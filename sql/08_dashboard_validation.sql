-- Overall monitoring effectiveness

SELECT
    COUNT(*) AS total_transactions,
    COUNT(*) FILTER (
        WHERE is_flagged
    ) AS flagged_transactions,
    COUNT(*) FILTER (
        WHERE NOT is_flagged
    ) AS unflagged_transactions,
    COUNT(DISTINCT source_account_key) FILTER (
        WHERE is_flagged
    ) AS flagged_accounts,
    SUM(exception_count) AS total_exceptions,
    COUNT(*) FILTER (
        WHERE is_laundering = 1
    ) AS total_labels,
    COUNT(*) FILTER (
        WHERE is_flagged
          AND is_laundering = 1
    ) AS captured_labels,
    COUNT(*) FILTER (
        WHERE NOT is_flagged
          AND is_laundering = 1
    ) AS missed_labels,
    COUNT(*) FILTER (
        WHERE is_flagged
          AND is_laundering = 0
    ) AS flagged_non_labelled

FROM vw_pbi_transactions;

-- Rule-level effectiveness
SELECT
    e.rule_id,
    COUNT(*) AS exception_records,
    COUNT(DISTINCT e.transaction_id)
        AS flagged_transactions,
    COUNT(DISTINCT e.transaction_id) FILTER (
        WHERE t.is_laundering = 1
    ) AS captured_labels,
    ROUND(
        100.0 *
        COUNT(DISTINCT e.transaction_id) FILTER (
            WHERE t.is_laundering = 1
        )
        / NULLIF(
            COUNT(DISTINCT e.transaction_id), 0
        ),
        4
    ) AS precision_pct

FROM vw_pbi_exceptions e
JOIN vw_pbi_transactions t
    ON e.transaction_id = t.transaction_id
GROUP BY e.rule_id
ORDER BY e.rule_id;

-- Case priority validation
SELECT
    case_priority,
    COUNT(*) AS total_cases,
    COUNT(DISTINCT source_account_key)
        AS distinct_accounts,
    SUM(flagged_transactions)
        AS flagged_transactions,
    SUM(exception_count)
        AS exception_records

FROM vw_pbi_cases
GROUP BY case_priority
ORDER BY case_priority;

