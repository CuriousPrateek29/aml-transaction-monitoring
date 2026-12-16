-- Select candidate cases
WITH scenarios AS (
    SELECT
        c.*,
        CASE
            WHEN case_priority = 'High'
                THEN '01 - High Priority'
            WHEN triggered_rules = 'R01'
                THEN '02 - High Value'
            WHEN triggered_rules = 'R02'
                THEN '03 - High Frequency'
            WHEN triggered_rules = 'R05'
                THEN '04 - Repeated ACH'
            WHEN triggered_rules = 'R06'
                THEN '05 - High ACH Frequency'
        END AS investigation_scenario
    FROM vw_pbi_cases c
),
ranked AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY investigation_scenario
            ORDER BY flagged_transactions DESC, case_id
        ) AS case_rank
    FROM scenarios
    WHERE investigation_scenario IS NOT NULL
)
SELECT
    investigation_scenario,
    case_id,
    source_account_key,
    transaction_date,
    flagged_transactions,
    exception_count,
    distinct_rules_triggered,
    triggered_rules,
    case_score,
    case_priority

FROM ranked
WHERE case_rank = 1
ORDER BY investigation_scenario;

-- Retrieve evidence for all five cases
WITH selected_cases AS (
    SELECT *
    FROM vw_pbi_cases
    WHERE (source_account_key, transaction_date) IN (
        ('070:100428660', DATE '2022-09-02'),
        ('00513:800BAE2F0', DATE '2022-09-02'),
        ('070:100428A08', DATE '2022-09-03'),
        ('002824:80736A3D1', DATE '2022-09-01'),
        ('0011030:80CB65920', DATE '2022-09-07')
    )
)
SELECT
    c.case_id,
    c.source_account_key,
    c.transaction_date,
    c.case_priority,
    c.triggered_rules,
    t.payment_currency,
    t.payment_format,
    COUNT(*) AS total_daily_transactions,
    COUNT(*) FILTER (
        WHERE t.is_flagged
    ) AS flagged_transactions,
    COUNT(DISTINCT t.destination_account_key)
        AS unique_beneficiaries,
    MIN(t.amount_paid) AS minimum_amount,
    ROUND(AVG(t.amount_paid)::numeric, 2)
        AS average_amount,
    MAX(t.amount_paid) AS maximum_amount,
    SUM(t.amount_paid) AS total_amount

FROM selected_cases c
JOIN vw_pbi_transactions t
    ON c.source_account_key = t.source_account_key
    AND c.transaction_date = t.transaction_date
GROUP BY
    c.case_id,
    c.source_account_key,
    c.transaction_date,
    c.case_priority,
    c.triggered_rules,
    t.payment_currency,
    t.payment_format
ORDER BY
    c.case_id,
    flagged_transactions DESC;
