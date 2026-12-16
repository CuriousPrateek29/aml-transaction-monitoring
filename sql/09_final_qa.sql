-- Test 1: Transaction and monitoring integrity
SELECT
    COUNT(*) AS total_transactions,
    COUNT(DISTINCT transaction_id) AS unique_transactions,
    COUNT(*) FILTER (
        WHERE is_flagged
    ) AS flagged_transactions,
    SUM(exception_count) AS total_exceptions,
    COUNT(*) FILTER (
        WHERE is_flagged <> (risk_score > 0)
    ) AS flag_score_mismatches,
    COUNT(*) FILTER (
        WHERE is_flagged AND case_id IS NULL
    ) AS missing_case_ids,
    COUNT(*) FILTER (
        WHERE NOT is_flagged AND case_id IS NOT NULL
    ) AS unexpected_case_ids,
    COUNT(*) FILTER (
        WHERE risk_score IS NULL
           OR risk_score NOT BETWEEN 0 AND 3
    ) AS invalid_scores

FROM vw_pbi_transactions;

-- Test 2: Exception referential integrity
SELECT
    COUNT(*) AS total_exceptions,
    COUNT(DISTINCT (
        e.transaction_id, e.rule_id
    )) AS unique_exception_pairs,
    COUNT(*) FILTER (
        WHERE t.transaction_id IS NULL
    ) AS orphan_transactions,
    COUNT(*) FILTER (
        WHERE r.rule_id IS NULL
    ) AS invalid_rule_ids,
    COUNT(*) FILTER (
        WHERE t.is_flagged = FALSE
    ) AS unflagged_exceptions

FROM vw_pbi_exceptions e
LEFT JOIN vw_pbi_transactions t
    ON e.transaction_id = t.transaction_id
LEFT JOIN vw_pbi_rules r
    ON e.rule_id = r.rule_id;

-- Test 3: Case reconciliation
WITH transaction_summary AS (
    SELECT
        case_id,
        COUNT(*) AS flagged_transactions,
        SUM(exception_count) AS exception_count,
        MAX(risk_score) AS case_score

    FROM vw_pbi_transactions
    WHERE is_flagged
    GROUP BY case_id
)
SELECT
    COUNT(*) AS compared_cases,
    COUNT(*) FILTER (
        WHERE c.case_id IS NULL
           OR t.case_id IS NULL
    ) AS missing_cases,
    COUNT(*) FILTER (
        WHERE c.flagged_transactions
            IS DISTINCT FROM t.flagged_transactions
    ) AS transaction_count_mismatches,
    COUNT(*) FILTER (
        WHERE c.exception_count
            IS DISTINCT FROM t.exception_count
    ) AS exception_count_mismatches,
    COUNT(*) FILTER (
        WHERE c.case_score
            IS DISTINCT FROM t.case_score
    ) AS score_mismatches

FROM vw_pbi_cases c
FULL OUTER JOIN transaction_summary t
    ON c.case_id = t.case_id;

-- Test 4: Daily transaction distribution
SELECT
    transaction_date,
    COUNT(*) AS total_transactions,

    COUNT(*) FILTER (
        WHERE is_flagged
    ) AS flagged_transactions,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE is_flagged
        ) / COUNT(*),
        4
    ) AS alert_rate_pct

FROM vw_pbi_transactions
GROUP BY transaction_date
ORDER BY transaction_date;

