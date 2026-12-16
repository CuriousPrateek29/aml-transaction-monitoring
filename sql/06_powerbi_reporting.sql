--======================================
-- Create the transaction reporting view
--======================================

CREATE OR REPLACE VIEW vw_pbi_transactions AS
WITH flagged_summary AS (
    SELECT
        transaction_id,
        MAX(case_id) AS case_id,
        MAX(transaction_score) AS transaction_score,
        COUNT(*) AS exception_count

    FROM vw_v2_exception_register
    GROUP BY transaction_id
)
SELECT
    t.transaction_id,
    t.transaction_date,
    t.source_account_key,
    t.destination_account_key,
    t.amount_paid,
    t.payment_currency,
    t.payment_format,
    t.is_laundering,
    f.case_id,
    COALESCE(f.transaction_score, 0)
        AS risk_score,
    COALESCE(f.exception_count, 0)
        AS exception_count,
    (f.transaction_id IS NOT NULL)
        AS is_flagged,
    CASE
        WHEN f.transaction_score >= 3 THEN 'Very High'
        WHEN f.transaction_score = 2 THEN 'High'
        WHEN f.transaction_score = 1 THEN 'Medium'
        ELSE 'Not Flagged'
    
	END AS transaction_priority
FROM transactions t
LEFT JOIN flagged_summary f
    ON t.transaction_id = f.transaction_id;

--====================================
-- Create the exception reporting view
--====================================
CREATE OR REPLACE VIEW vw_pbi_exceptions AS
SELECT
    transaction_id,
    rule_id

FROM vw_v2_exception_register;

--================================
--  Create the case reporting view
--================================
CREATE OR REPLACE VIEW vw_pbi_cases AS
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
    MAX(transaction_score) AS case_score,
    CASE
        WHEN MAX(transaction_score) >= 3 THEN 'Very High'
        WHEN MAX(transaction_score) = 2 THEN 'High'
        ELSE 'Medium'
    END AS case_priority

FROM vw_v2_exception_register
GROUP BY
    case_id,
    source_account_key,
    transaction_date;

--===========================
--  Create the rule dimension
--===========================
CREATE OR REPLACE VIEW vw_pbi_rules AS
SELECT *
FROM (
    VALUES
    (
        'R01',
        'High-Value Transaction',
        'Transaction',
        'Amount paid > currency-specific P99',
        'Transaction Value'
    ),
    (
        'R02',
        'High Daily Transaction Frequency',
        'Account-Day',
        'Outgoing transactions > 24',
        'Account Activity'
    ),
    (
        'R05',
        'Repeated ACH Payments',
        'Account-Beneficiary-Day',
        'Non-self ACH payments to same beneficiary > 2',
        'Repeated Beneficiary Activity'
    ),
    (
        'R06',
        'High ACH Frequency',
        'Account-Day',
        'Non-self ACH transactions > 5',
        'Account Activity'
    )
) AS rules (
    rule_id,
    rule_name,
    rule_grain,
    threshold_description,
    evidence_dimension
);


--===============================
--  Validate the reporting layer
--===============================

-- Transaction reconciliation
SELECT
    COUNT(*) AS total_transactions,
    COUNT(DISTINCT transaction_id)
        AS unique_transactions,
    COUNT(*) FILTER (
        WHERE is_flagged
    ) AS flagged_transactions,
    SUM(exception_count)
        AS total_exceptions,
    COUNT(*) FILTER (
        WHERE is_laundering = 1
    ) AS total_labels,
    COUNT(*) FILTER (
        WHERE is_flagged
          AND is_laundering = 1
    ) AS captured_labels

FROM vw_pbi_transactions;

-- Exception reconciliation
SELECT
    COUNT(*) AS exception_records,
    COUNT(DISTINCT transaction_id)
        AS flagged_transactions,
    COUNT(DISTINCT (
        transaction_id,
        rule_id
    )) AS unique_transaction_rule_pairs

FROM vw_pbi_exceptions;

-- Case reconciliation
SELECT
    COUNT(*) AS total_cases,
    COUNT(DISTINCT case_id)
        AS unique_cases,
    COUNT(DISTINCT source_account_key)
        AS flagged_accounts,
    SUM(flagged_transactions)
        AS flagged_transactions,
    SUM(exception_count)
        AS exception_records,
    COUNT(*) FILTER (
        WHERE case_priority = 'High'
    ) AS high_priority_cases,
    COUNT(*) FILTER (
        WHERE case_priority = 'Medium'
    ) AS medium_priority_cases

FROM vw_pbi_cases;

-- Rule dimension
SELECT *
FROM vw_pbi_rules
ORDER BY rule_id;

