--=================================
-- A. Overall monitoring evaluation
--=================================

-- A1. Confusion matrix
SELECT
    COUNT(*) AS total_transactions,
    COUNT(*) FILTER (
        WHERE m.is_flagged
          AND t.is_laundering = 1
    ) AS true_positives,
    COUNT(*) FILTER (
        WHERE m.is_flagged
          AND t.is_laundering = 0
    ) AS false_positives,
    COUNT(*) FILTER (
        WHERE NOT m.is_flagged
          AND t.is_laundering = 1
    ) AS false_negatives,
    COUNT(*) FILTER (
        WHERE NOT m.is_flagged
          AND t.is_laundering = 0
    ) AS true_negatives

FROM transaction_monitoring m
JOIN transactions t
    ON m.transaction_id = t.transaction_id;

--=========================================
-- B. Calculate monitoring performance KPIs
--=========================================

-- B1. Overall evaluation metrics
WITH evaluation AS (
    SELECT
        COUNT(*) AS total_transactions,
        COUNT(*) FILTER (
            WHERE m.is_flagged
              AND t.is_laundering = 1
        ) AS tp,
        COUNT(*) FILTER (
            WHERE m.is_flagged
              AND t.is_laundering = 0
        ) AS fp,
        COUNT(*) FILTER (
            WHERE NOT m.is_flagged
              AND t.is_laundering = 1
        ) AS fn,
        COUNT(*) FILTER (
            WHERE NOT m.is_flagged
              AND t.is_laundering = 0
        ) AS tn
    FROM transaction_monitoring m
    JOIN transactions t
        ON m.transaction_id = t.transaction_id
)

SELECT
    total_transactions,
    tp + fn AS labelled_transactions,
    tp + fp AS flagged_transactions,
    tp AS captured_labelled_transactions,
    fn AS missed_labelled_transactions,
    fp AS flagged_non_labelled_transactions,
    ROUND(
        100.0 * tp / NULLIF(tp + fn, 0),
        4
    ) AS capture_rate_pct,
    ROUND(
        100.0 * tp / NULLIF(tp + fp, 0),
        4
    ) AS precision_pct,
    ROUND(
        100.0 * fp / NULLIF(fp + tn, 0),
        4
    ) AS false_positive_rate_pct,
    ROUND(
        100.0 * fp / NULLIF(tp + fp, 0),
        4
    ) AS non_labelled_alert_share_pct,
    ROUND(
        100.0 * (tp + fp) /
        NULLIF(total_transactions, 0),
        4
    ) AS alert_rate_pct

FROM evaluation;

--===============================================
-- C. Evaluate each monitoring rule independently
--===============================================

-- C1. Individual rule performance
WITH rule_evaluation AS (
    SELECT
        e.rule_id,
        COUNT(*) AS flagged_transactions,
        COUNT(*) FILTER (
            WHERE t.is_laundering = 1
        ) AS captured_labelled_transactions,
        COUNT(*) FILTER (
            WHERE t.is_laundering = 0
        ) AS flagged_non_labelled_transactions
    FROM exceptions e
    JOIN transactions t
        ON e.transaction_id = t.transaction_id
    GROUP BY e.rule_id
),
population AS (
    SELECT
        COUNT(*) AS total_transactions,
        COUNT(*) FILTER (
            WHERE is_laundering = 1
        ) AS total_labelled_transactions
    FROM transactions
)
SELECT
    r.rule_id,
    r.rule_name,
    e.flagged_transactions,
    e.captured_labelled_transactions,
    e.flagged_non_labelled_transactions,
    ROUND(
        100.0 * e.captured_labelled_transactions /
        NULLIF(p.total_labelled_transactions, 0),
        4
    ) AS capture_rate_pct,
    ROUND(
        100.0 * e.captured_labelled_transactions /
        NULLIF(e.flagged_transactions, 0),
        4
    ) AS precision_pct,
    ROUND(
        100.0 * e.flagged_transactions /
        NULLIF(p.total_transactions, 0),
        4
    ) AS alert_rate_pct
FROM rule_evaluation e
JOIN monitoring_rules r
	ON e.rule_id = r.rule_id
CROSS JOIN population p
ORDER BY r.rule_id;

--====================================
-- D. Measure unique rule contribution
--====================================

-- D1. Exclusive rule contribution
SELECT
    e.rule_id,
    r.rule_name,

    COUNT(*) AS exclusively_flagged_transactions,
    COUNT(*) FILTER (
        WHERE t.is_laundering = 1
    ) AS exclusively_captured_labels,
    COUNT(*) FILTER (
        WHERE t.is_laundering = 0
    ) AS exclusively_flagged_non_labels

FROM exceptions e
JOIN transactions t
    ON e.transaction_id = t.transaction_id
JOIN transaction_monitoring m
    ON e.transaction_id = m.transaction_id
JOIN monitoring_rules r
 	ON e.rule_id = r.rule_id
	 
WHERE m.rules_triggered = 1
GROUP BY
    e.rule_id,
    r.rule_name
ORDER BY e.rule_id;

--==========================================
-- E. Evaluate review-priority effectiveness
--==========================================

-- E1. Performance by review priority
SELECT
    m.review_priority,
    COUNT(*) AS transaction_count,
    COUNT(*) FILTER (
        WHERE t.is_laundering = 1
    ) AS labelled_transactions,
    COUNT(*) FILTER (
        WHERE t.is_laundering = 0
    ) AS non_labelled_transactions,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE t.is_laundering = 1
        ) / NULLIF(COUNT(*), 0),
        4
    ) AS label_prevalence_pct

FROM transaction_monitoring m
JOIN transactions t
    ON m.transaction_id = t.transaction_id
GROUP BY m.review_priority
ORDER BY MAX(m.risk_score) DESC;

--====================================================
-- F. Evaluate performance at investigation-case level
--====================================================

-- F1. Create retrospective case evaluation view
CREATE VIEW vw_case_evaluation AS
SELECT
    ic.case_id,
    ic.source_account_key,
    ic.transaction_date,
    ic.case_priority,
    ic.total_daily_transactions,
    ic.flagged_transactions,
    ic.exception_count,

    COUNT(*) FILTER (
        WHERE t.is_laundering = 1
    ) AS total_labelled_transactions,
    COUNT(*) FILTER (
        WHERE t.is_laundering = 1
          AND m.is_flagged
    ) AS captured_labelled_transactions,
    COUNT(*) FILTER (
        WHERE t.is_laundering = 1
          AND NOT m.is_flagged
    ) AS missed_labelled_transactions

FROM investigation_cases ic
JOIN transactions t
    ON ic.source_account_key = t.source_account_key
   AND ic.transaction_date = t.transaction_date
JOIN transaction_monitoring m
    ON t.transaction_id = m.transaction_id
GROUP BY
    ic.case_id,
    ic.source_account_key,
    ic.transaction_date,
    ic.case_priority,
    ic.total_daily_transactions,
    ic.flagged_transactions,
    ic.exception_count;

-- F2. Case evaluation by priority
SELECT
    case_priority,

    COUNT(*) AS total_cases,
    COUNT(*) FILTER (
        WHERE total_labelled_transactions > 0
    ) AS cases_containing_labels,
    COUNT(*) FILTER (
        WHERE captured_labelled_transactions > 0
    ) AS cases_with_captured_labels,
    SUM(captured_labelled_transactions)
        AS captured_labelled_transactions,
    SUM(missed_labelled_transactions)
        AS missed_labels_within_cases,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE total_labelled_transactions > 0
        ) / NULLIF(COUNT(*), 0),
        4
    ) AS cases_containing_labels_pct

FROM vw_case_evaluation
GROUP BY case_priority
ORDER BY
    CASE case_priority
        WHEN 'Very High' THEN 1
        WHEN 'High' THEN 2
        WHEN 'Medium' THEN 3
    END;





