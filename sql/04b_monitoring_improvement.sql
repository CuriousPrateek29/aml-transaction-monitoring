--=========================================
-- A. Compare alternative rule combinations
--=========================================

-- A1. Rule combination evaluation
WITH scenario_flags AS (
    SELECT
        m.transaction_id,
        t.is_laundering,
        s.scenario,
        s.is_flagged
    FROM transaction_monitoring m
    JOIN transactions t
        ON m.transaction_id = t.transaction_id
    CROSS JOIN LATERAL (
        VALUES
        ('V1 - Baseline',
            m.rules_triggered > 0),
        ('A - R01 + R02',
            m.r01_flag + m.r02_flag > 0),
        ('B - R01 + R03',
            m.r01_flag + m.r03_flag > 0),
        ('C - R01 + R04',
            m.r01_flag + m.r04_flag > 0),
        ('D - R01 + R02 + R03',
            m.r01_flag + m.r02_flag +
            m.r03_flag > 0),
        ('E - R01 + R02 + R04',
            m.r01_flag + m.r02_flag +
            m.r04_flag > 0),
        ('F - R01 Only',
            m.r01_flag = 1),
        ('G - R02 Only',
            m.r02_flag = 1)
    ) AS s (scenario, is_flagged)
),
scenario_summary AS (
    SELECT
        scenario,
        COUNT(*) AS total_transactions,
        COUNT(*) FILTER (
            WHERE is_laundering = 1
        ) AS total_labels,
        COUNT(*) FILTER (
            WHERE is_flagged
        ) AS flagged_transactions,
        COUNT(*) FILTER (
            WHERE is_flagged
              AND is_laundering = 1
        ) AS captured_labels,
        COUNT(*) FILTER (
            WHERE is_flagged
              AND is_laundering = 0
        ) AS flagged_non_labels
    FROM scenario_flags
    GROUP BY scenario
)
SELECT
    scenario,
    flagged_transactions,
    captured_labels,
    total_labels - captured_labels
        AS missed_labels,

    flagged_non_labels,
    ROUND(
        100.0 * captured_labels /
        NULLIF(total_labels, 0),
        4
    ) AS capture_rate_pct,
    ROUND(
        100.0 * captured_labels /
        NULLIF(flagged_transactions, 0),
        4
    ) AS precision_pct,
    ROUND(
        100.0 * flagged_transactions /
        NULLIF(total_transactions, 0),
        4
    ) AS alert_rate_pct

FROM scenario_summary
ORDER BY scenario;

--=====================================================
-- B. Measure the operational benefit of removing rules
--=====================================================

-- B1. Workload comparison
WITH scenario_flags AS (
    SELECT
        m.transaction_id,
        m.source_account_key,
        m.transaction_date,
        s.scenario,
        s.rule_hits
    FROM transaction_monitoring m
    CROSS JOIN LATERAL (
        VALUES
        ('V1 - Baseline',
            m.rules_triggered),
        ('A - R01 + R02',
            m.r01_flag + m.r02_flag),
        ('B - R01 + R03',
            m.r01_flag + m.r03_flag),
        ('C - R01 + R04',
            m.r01_flag + m.r04_flag),
        ('D - R01 + R02 + R03',
            m.r01_flag + m.r02_flag +
            m.r03_flag),
        ('E - R01 + R02 + R04',
            m.r01_flag + m.r02_flag +
            m.r04_flag)
    ) AS s (scenario, rule_hits)
    WHERE m.is_flagged
      AND s.rule_hits > 0
),
scenario_workload AS (
    SELECT
        scenario,
        COUNT(*) AS flagged_transactions,
        SUM(rule_hits) AS exception_records,
        COUNT(
            DISTINCT (
                source_account_key,
                transaction_date
            )
        ) AS investigation_cases,
        COUNT(DISTINCT source_account_key)
            AS flagged_accounts
    FROM scenario_flags
    GROUP BY scenario
),
baseline AS (
    SELECT *
    FROM scenario_workload
    WHERE scenario = 'V1 - Baseline'
)
SELECT
    s.scenario,
    s.flagged_transactions,
    s.exception_records,
    s.investigation_cases,
    s.flagged_accounts,
    ROUND(
        100.0 *
        (b.flagged_transactions -
         s.flagged_transactions) /
        NULLIF(b.flagged_transactions, 0),
        2
    ) AS transaction_reduction_pct,
    ROUND(
        100.0 *
        (b.exception_records -
         s.exception_records) /
        NULLIF(b.exception_records, 0),
        2
    ) AS exception_reduction_pct,
    ROUND(
        100.0 *
        (b.investigation_cases -
         s.investigation_cases) /
        NULLIF(b.investigation_cases, 0),
        2
    ) AS case_reduction_pct

FROM scenario_workload s
CROSS JOIN baseline b
ORDER BY s.scenario;

--===================================
-- C. Profile ACH monitoring outcomes
--===================================

-- C1. ACH population breakdown
SELECT
    CASE
        WHEN t.is_laundering = 1
         AND m.is_flagged
            THEN 'Captured Label'
        WHEN t.is_laundering = 1
         AND NOT m.is_flagged
            THEN 'Missed Label'
        WHEN t.is_laundering = 0
         AND m.is_flagged
            THEN 'Flagged Non-Label'
        ELSE 'Unflagged Non-Label'
    END AS monitoring_outcome,
    COUNT(*) AS transaction_count,
    COUNT(DISTINCT t.source_account_key)
        AS distinct_source_accounts,
    COUNT(DISTINCT t.destination_account_key)
        AS distinct_destination_accounts,
    COUNT(DISTINCT t.payment_currency)
        AS distinct_currencies

FROM transactions t
JOIN transaction_monitoring m
    ON t.transaction_id = m.transaction_id
WHERE t.payment_format = 'ACH'
GROUP BY 1
ORDER BY transaction_count DESC;

--===================================
-- D. Compare ACH amount behaviour
--===================================

-- D1. Normalised ACH amount distribution
WITH ach_amounts AS (
    SELECT
        CASE
            WHEN t.is_laundering = 1
             AND m.is_flagged
                THEN 'Captured Label'
            WHEN t.is_laundering = 1
             AND NOT m.is_flagged
                THEN 'Missed Label'
            WHEN t.is_laundering = 0
             AND m.is_flagged
                THEN 'Flagged Non-Label'
            ELSE 'Unflagged Non-Label'
        END AS monitoring_outcome,
        t.amount_paid /
        NULLIF(c.amount_threshold, 0)
            AS amount_ratio
    FROM transactions t
    JOIN transaction_monitoring m
        ON t.transaction_id = m.transaction_id
    JOIN currency_thresholds c
        ON t.payment_currency = c.payment_currency
    WHERE t.payment_format = 'ACH'
)
SELECT
    monitoring_outcome,
    COUNT(*) AS transaction_count,
    ROUND(AVG(amount_ratio)::NUMERIC, 6)
        AS avg_amount_ratio,
    ROUND(
        PERCENTILE_CONT(0.50)
        WITHIN GROUP (ORDER BY amount_ratio)
        ::NUMERIC, 6
    ) AS p50,
    ROUND(
        PERCENTILE_CONT(0.95)
        WITHIN GROUP (ORDER BY amount_ratio)
        ::NUMERIC, 6
    ) AS p95,
    ROUND(
        PERCENTILE_CONT(0.99)
        WITHIN GROUP (ORDER BY amount_ratio)
        ::NUMERIC, 6
    ) AS p99,
    ROUND(MAX(amount_ratio)::NUMERIC, 6)
        AS max_amount_ratio

FROM ach_amounts
GROUP BY monitoring_outcome
ORDER BY monitoring_outcome;

--=====================================
-- E. Compare ACH account-day behaviour
--=====================================

-- E1. Behavioural characteristics
WITH ach_behaviour AS (

    SELECT

        CASE

            WHEN t.is_laundering = 1
             AND m.is_flagged
                THEN 'Captured Label'

            WHEN t.is_laundering = 1
             AND NOT m.is_flagged
                THEN 'Missed Label'

            WHEN t.is_laundering = 0
             AND m.is_flagged
                THEN 'Flagged Non-Label'

            ELSE 'Unflagged Non-Label'

        END AS monitoring_outcome,

        a.outgoing_transactions,
        a.unique_beneficiaries,
        a.unique_other_banks

    FROM transactions t

    JOIN transaction_monitoring m
        ON t.transaction_id = m.transaction_id

    JOIN account_daily_activity a
        ON t.source_account_key = a.source_account_key
       AND t.transaction_date = a.transaction_date

    WHERE t.payment_format = 'ACH'

)

SELECT

    monitoring_outcome,

    COUNT(*) AS transaction_count,

    PERCENTILE_DISC(0.50)
        WITHIN GROUP (
            ORDER BY outgoing_transactions
        ) AS frequency_p50,

    PERCENTILE_DISC(0.95)
        WITHIN GROUP (
            ORDER BY outgoing_transactions
        ) AS frequency_p95,
    PERCENTILE_DISC(0.50)
        WITHIN GROUP (
            ORDER BY unique_beneficiaries
        ) AS beneficiaries_p50,
    PERCENTILE_DISC(0.95)
        WITHIN GROUP (
            ORDER BY unique_beneficiaries
        ) AS beneficiaries_p95,
    PERCENTILE_DISC(0.50)
        WITHIN GROUP (
            ORDER BY unique_other_banks
        ) AS other_banks_p50,
    PERCENTILE_DISC(0.95)
        WITHIN GROUP (
            ORDER BY unique_other_banks
        ) AS other_banks_p95

FROM ach_behaviour
GROUP BY monitoring_outcome
ORDER BY monitoring_outcome;

