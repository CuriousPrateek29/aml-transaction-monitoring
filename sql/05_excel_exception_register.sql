
--=======================================
-- Create the V2 Exception Register View
--=======================================

CREATE OR REPLACE VIEW vw_v2_exception_register AS
WITH ach_account_days AS (
    SELECT
        source_account_key,
        transaction_date,
        COUNT(*) AS ach_daily_transactions
    FROM transactions
    WHERE payment_format = 'ACH'
      AND NOT is_self_transfer
    GROUP BY
        source_account_key,
        transaction_date
),
transaction_flags AS (
    SELECT
        t.transaction_id,
        t.source_account_key,
        t.destination_account_key,
        t.transaction_timestamp,
        t.transaction_date,
        t.amount_paid,
        t.payment_currency,
        t.payment_format,
        t.is_laundering,
        m.r01_flag,
        m.r02_flag,
        CASE
            WHEN t.payment_format = 'ACH'
             AND NOT t.is_self_transfer
             AND p.pair_daily_transactions > 2
            THEN 1 ELSE 0
        END AS r05_flag,
        CASE
            WHEN t.payment_format = 'ACH'
             AND NOT t.is_self_transfer
             AND a.ach_daily_transactions > 5
            THEN 1 ELSE 0
        END AS r06_flag
    FROM transactions t
    JOIN transaction_monitoring m
        ON t.transaction_id = m.transaction_id
    LEFT JOIN ach_account_days a
        ON t.source_account_key = a.source_account_key
       AND t.transaction_date = a.transaction_date
    LEFT JOIN vw_ach_pair_daily_activity p
        ON t.source_account_key = p.source_account_key
       AND t.destination_account_key = p.destination_account_key
       AND t.transaction_date = p.transaction_date
),
scored_transactions AS (
    SELECT
        *,
        r01_flag
        + GREATEST(r02_flag, r06_flag)
        + r05_flag AS transaction_score
    FROM transaction_flags
),
flagged_transactions AS (
    SELECT *
    FROM scored_transactions
    WHERE r01_flag = 1
       OR r02_flag = 1
       OR r05_flag = 1
       OR r06_flag = 1
),
case_mapping AS (
    SELECT
        source_account_key,
        transaction_date,
        'CASE-' ||
        LPAD(
            DENSE_RANK() OVER (
                ORDER BY
                    source_account_key,
                    transaction_date
            )::TEXT,
            6,
            '0'
        ) AS case_id
    FROM (
        SELECT DISTINCT
            source_account_key,
            transaction_date
        FROM flagged_transactions
    ) cases
),
case_summary AS (
    SELECT
        source_account_key,
        transaction_date,
        MAX(transaction_score) AS case_score
    FROM flagged_transactions
    GROUP BY
        source_account_key,
        transaction_date
),
exception_rows AS (
    SELECT
        f.*,
        c.case_id,
        cs.case_score,
        r.rule_id,
        r.rule_name,
        r.rule_description
    FROM flagged_transactions f
    JOIN case_mapping c
        ON f.source_account_key = c.source_account_key
       AND f.transaction_date = c.transaction_date
    JOIN case_summary cs
        ON f.source_account_key = cs.source_account_key
       AND f.transaction_date = cs.transaction_date
    CROSS JOIN LATERAL (
        VALUES
        (
            'R01',
            'High-Value Transaction',
            'Transaction breached its currency-specific monitoring threshold.',
            f.r01_flag
        ),
        (
            'R02',
            'High Daily Transaction Frequency',
            'Account exceeded the existing daily transaction-frequency threshold.',
            f.r02_flag
        ),
        (
            'R05',
            'Repeated ACH Payments',
            'More than two ACH payments were made to the same beneficiary within the account-day.',
            f.r05_flag
        ),
        (
            'R06',
            'High ACH Frequency',
            'Account exceeded five non-self ACH transactions within the account-day.',
            f.r06_flag
        )
    ) AS r(
        rule_id,
        rule_name,
        rule_description,
        rule_triggered
    )
    WHERE r.rule_triggered = 1
)
SELECT
    case_id,
    transaction_id,
    source_account_key,
    destination_account_key,
    transaction_date,
    transaction_timestamp,
    amount_paid,
    payment_currency,
    payment_format,
    rule_id,
    rule_name,
    rule_description,
    transaction_score,

    CASE
        WHEN transaction_score = 2
            THEN 'High'
        WHEN transaction_score = 1
            THEN 'Medium'
        ELSE 'Not Flagged'
    END AS transaction_priority,
    case_score,
    CASE
        WHEN case_score = 2
            THEN 'High'
        WHEN case_score = 1
            THEN 'Medium'
        ELSE 'Not Flagged'
    END AS case_priority,
    is_laundering AS known_dataset_label,
    NULL::TEXT AS analyst_observation,
    'New'::TEXT AS review_status,
    NULL::TEXT AS follow_up_action
FROM exception_rows;

--=============
-- Validation:
--=============

-- Total Exception Records
SELECT COUNT(*) AS total_exception_records
FROM vw_v2_exception_register;

-- Distinct Transactions
SELECT
    COUNT(DISTINCT transaction_id)
        AS distinct_flagged_transactions,
    COUNT(DISTINCT case_id)
        AS investigation_cases,
    COUNT(DISTINCT source_account_key)
        AS flagged_accounts
FROM vw_v2_exception_register;

-- Exceptions by rule
SELECT
    rule_id,
    rule_name,
    COUNT(*) AS exception_records,
    COUNT(DISTINCT transaction_id)
        AS distinct_transactions
FROM vw_v2_exception_register
GROUP BY
    rule_id,
    rule_name
ORDER BY rule_id;

--============================
-- 1. Export exception details

-- Exception detail export
--============================
SELECT
    case_id,
    transaction_id,
    source_account_key,
    destination_account_key,
    transaction_date,
    transaction_timestamp,
    amount_paid,
    payment_currency,
    payment_format,
    rule_id,
    rule_name,
    rule_description,
    transaction_score,
    transaction_priority,
    case_score,
    case_priority,
    known_dataset_label
FROM vw_v2_exception_register
ORDER BY
    case_id,
    transaction_id,
    rule_id;

--====================================
-- 2. Create the case register dataset

-- Case register export
--=====================================
SELECT
    case_id,
    source_account_key,
    transaction_date,
    COUNT(DISTINCT transaction_id)
        AS flagged_transactions,
    COUNT(*) AS exception_count,
    COUNT(DISTINCT rule_id)
        AS distinct_rules_triggered,
    STRING_AGG(
        DISTINCT rule_id,
        ', ' ORDER BY rule_id
    ) AS triggered_rules,
    MAX(transaction_score)
        AS case_score,
    CASE
        WHEN MAX(transaction_score) >= 3
            THEN 'Very High'
        WHEN MAX(transaction_score) = 2
            THEN 'High'
        ELSE 'Medium'
    END AS case_priority,
    NULL::TEXT AS analyst_observation,
    'New'::TEXT AS review_status,
    NULL::TEXT AS follow_up_action,
    NULL::DATE AS review_date
FROM vw_v2_exception_register
GROUP BY
    case_id,
    source_account_key,
    transaction_date
ORDER BY
    case_score DESC,
    flagged_transactions DESC,
    case_id;

--========================================
-- 3. Validate the case-level aggregation

-- Case register reconciliation
--========================================
WITH case_summary AS (
    SELECT
        case_id,
        source_account_key,
        COUNT(DISTINCT transaction_id)
            AS flagged_transactions,
        COUNT(*) AS exception_count,
        MAX(transaction_score)
            AS case_score
    FROM vw_v2_exception_register
    GROUP BY
        case_id,
        source_account_key
)
SELECT
    COUNT(*) AS total_cases,
    COUNT(DISTINCT source_account_key)
        AS flagged_accounts,
    SUM(flagged_transactions)
        AS total_flagged_transactions,
    SUM(exception_count)
        AS total_exceptions,
    COUNT(*) FILTER (
        WHERE case_score = 2
    ) AS high_priority_cases,
    COUNT(*) FILTER (
        WHERE case_score = 1
    ) AS medium_priority_cases,
    COUNT(*) FILTER (
        WHERE case_score = 3
    ) AS very_high_priority_cases

FROM case_summary;



