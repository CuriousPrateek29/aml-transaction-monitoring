--==============================================
-- A. Create the monitoring rule reference table
--==============================================

-- A1. Create rule table
CREATE TABLE monitoring_rules (
    rule_id VARCHAR(3) PRIMARY KEY,
    rule_name TEXT NOT NULL,
    rule_grain TEXT NOT NULL,
    threshold_description TEXT NOT NULL,
    rule_priority TEXT NOT NULL,
    risk_points SMALLINT NOT NULL
        CHECK (risk_points >= 0)
);

-- A2. Populate rule definitions
INSERT INTO monitoring_rules
VALUES
(
    'R01',
    'High-Value Transaction',
    'Transaction',
    'Amount paid > currency-specific P99',
    'Medium',
    1
),
(
    'R02',
    'High Daily Transaction Frequency',
    'Account-Day',
    'Outgoing transactions > 24',
    'Medium',
    1
),
(
    'R03',
    'High Beneficiary Diversity',
    'Account-Day',
    'Unique non-self beneficiaries > 11',
    'High',
    2
),
(
    'R04',
    'High Cross-Bank Distribution',
    'Account-Day',
    'Unique other destination banks > 10',
    'High',
    2
);

--======================================
-- B. Store currency-specific thresholds
--======================================

-- B1. Create currency thresholds
CREATE TABLE currency_thresholds AS

SELECT
    payment_currency,
    COUNT(*) AS calibration_transactions,
    0.99::NUMERIC AS percentile_used,
    PERCENTILE_CONT(0.99)
    WITHIN GROUP (
        ORDER BY amount_paid
    ) AS amount_threshold

FROM transactions
GROUP BY payment_currency;
--
ALTER TABLE currency_thresholds
ADD PRIMARY KEY (payment_currency);

-- B2. Validation
SELECT *
FROM currency_thresholds
ORDER BY calibration_transactions DESC;


--===========================================
-- C. Build the transaction monitoring engine
--===========================================

-- C1. Generate monitoring flags
CREATE TABLE transaction_monitoring AS
WITH rule_flags AS (
    SELECT
        t.transaction_id,
        t.source_account_key,
        t.transaction_date,
        CASE
            WHEN t.amount_paid > c.amount_threshold
            THEN 1 ELSE 0
        END AS r01_flag,
        CASE
            WHEN a.outgoing_transactions > 24
            THEN 1 ELSE 0
        END AS r02_flag,
        CASE
            WHEN a.unique_beneficiaries > 11
             AND NOT t.is_self_transfer
            THEN 1 ELSE 0
        END AS r03_flag,

        CASE
            WHEN a.unique_other_banks > 10
             AND t.from_bank <> t.to_bank
            THEN 1 ELSE 0
        END AS r04_flag
    FROM transactions t
    JOIN currency_thresholds c
        ON t.payment_currency = c.payment_currency
    JOIN account_daily_activity a
        ON t.source_account_key = a.source_account_key
       AND t.transaction_date = a.transaction_date
),
scored_transactions AS (
    SELECT
        *,
        r01_flag +
        r02_flag +
        r03_flag +
        r04_flag AS rules_triggered,
        r01_flag +
        r02_flag +
        (r03_flag * 2) +
        (r04_flag * 2) AS risk_score
    FROM rule_flags)
SELECT
    *,
    CASE
        WHEN rules_triggered > 0
        THEN TRUE ELSE FALSE
    END AS is_flagged,
    CASE
        WHEN rules_triggered >= 2
        THEN TRUE ELSE FALSE
    END AS multiple_rule_trigger,
    CASE
        WHEN risk_score = 0 THEN 'Not Flagged'
        WHEN risk_score = 1 THEN 'Medium'
        WHEN risk_score BETWEEN 2 AND 3 THEN 'High'
        WHEN risk_score >= 4 THEN 'Very High'
    END AS review_priority

FROM scored_transactions;
--
ALTER TABLE transaction_monitoring
ADD PRIMARY KEY (transaction_id);

ANALYZE transaction_monitoring;

--==================================
-- D. Validate the monitoring engine
--==================================

-- D1. Inspect flagged transactions
SELECT *
FROM transaction_monitoring
WHERE is_flagged = TRUE
ORDER BY risk_score DESC, transaction_id
LIMIT 20;

-- D2. Monitoring population reconciliation
SELECT
    COUNT(*) AS monitored_transactions,
    COUNT(DISTINCT transaction_id)
        AS unique_transaction_ids,
    COUNT(*) FILTER (
        WHERE is_flagged
    ) AS flagged_transactions,
    COUNT(*) FILTER (
        WHERE NOT is_flagged
    ) AS unflagged_transactions,
    COUNT(*) FILTER (
        WHERE multiple_rule_trigger
    ) AS multiple_rule_transactions,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE is_flagged
        ) / NULLIF(COUNT(*), 0),
        4
    ) AS flag_rate_pct

FROM transaction_monitoring;

-- D3. Individual rule reconciliation
SELECT
    SUM(r01_flag) AS r01_transactions,
    SUM(r02_flag) AS r02_transactions,
    SUM(r03_flag) AS r03_transactions,
    SUM(r04_flag) AS r04_transactions,
    SUM(rules_triggered) AS total_rule_hits

FROM transaction_monitoring;

-- D4. Review-priority distribution
SELECT
    review_priority,
    COUNT(*) AS transaction_count,
    ROUND(
        100.0 * COUNT(*) /
        SUM(COUNT(*)) OVER (),
        4
    ) AS percentage_of_transactions

FROM transaction_monitoring
GROUP BY review_priority
ORDER BY MIN(risk_score) DESC;

-- D5. Rule combination analysis
SELECT
    r01_flag,
    r02_flag,
    r03_flag,
    r04_flag,
    rules_triggered,
    risk_score,
    COUNT(*) AS transaction_count

FROM transaction_monitoring
GROUP BY
    r01_flag,
    r02_flag,
    r03_flag,
    r04_flag,
    rules_triggered,
    risk_score
ORDER BY
    risk_score DESC,
    transaction_count DESC;

-- D6. Logical consistency checks
SELECT
    COUNT(*) FILTER (
        WHERE risk_score NOT BETWEEN 0 AND 6
    ) AS invalid_scores,
    COUNT(*) FILTER (
        WHERE rules_triggered NOT BETWEEN 0 AND 4
    ) AS invalid_rule_counts,
    COUNT(*) FILTER (
        WHERE is_flagged <> (rules_triggered > 0)
    ) AS inconsistent_flag_status,
    COUNT(*) FILTER (
        WHERE multiple_rule_trigger <>
              (rules_triggered >= 2)
    ) AS inconsistent_multiple_rule_status,
    COUNT(*) FILTER (
        WHERE rules_triggered <>
              r01_flag + r02_flag +
              r03_flag + r04_flag
    ) AS inconsistent_rule_totals,
    COUNT(*) FILTER (
        WHERE risk_score <>
              r01_flag + r02_flag +
              2 * r03_flag + 2 * r04_flag
    ) AS inconsistent_scores

FROM transaction_monitoring;

-- D7. Validate behavioural rule attribution
SELECT
    COUNT(*) FILTER (
        WHERE m.r03_flag = 1
          AND t.is_self_transfer
    ) AS invalid_r03_flags,
    COUNT(*) FILTER (
        WHERE m.r04_flag = 1
          AND t.from_bank = t.to_bank
    ) AS invalid_r04_flags

FROM transaction_monitoring m
JOIN transactions t
    ON m.transaction_id = t.transaction_id;

--==============================
-- E. Create investigation cases
--==============================

-- E1. Create case table
CREATE TABLE investigation_cases (
    case_id BIGINT
        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_account_key TEXT NOT NULL,
    transaction_date DATE NOT NULL,
    total_daily_transactions BIGINT NOT NULL,
    flagged_transactions BIGINT NOT NULL,
    exception_count BIGINT NOT NULL,
    distinct_rules_triggered INTEGER NOT NULL,
    multiple_rule_transactions BIGINT NOT NULL,
    max_transaction_risk_score INTEGER NOT NULL,
    case_priority TEXT NOT NULL,
    UNIQUE (
        source_account_key,
        transaction_date)
);

--================================
-- F. Populate investigation cases
--================================

-- F1. Aggregate flagged account-days
WITH case_summary AS (
    SELECT
        source_account_key,
        transaction_date,
        COUNT(*) AS flagged_transactions,
        SUM(rules_triggered) AS exception_count,
        MAX(r01_flag) +
        MAX(r02_flag) +
        MAX(r03_flag) +
        MAX(r04_flag) AS distinct_rules_triggered,
        COUNT(*) FILTER (
            WHERE multiple_rule_trigger
        ) AS multiple_rule_transactions,
        MAX(risk_score) AS max_transaction_risk_score
    FROM transaction_monitoring
    WHERE is_flagged
    GROUP BY
        source_account_key,
        transaction_date)
INSERT INTO investigation_cases (
    source_account_key,
    transaction_date,
    total_daily_transactions,
    flagged_transactions,
    exception_count,
    distinct_rules_triggered,
    multiple_rule_transactions,
    max_transaction_risk_score,
    case_priority)
SELECT
    c.source_account_key,
    c.transaction_date,
    a.outgoing_transactions,
    c.flagged_transactions,
    c.exception_count,
    c.distinct_rules_triggered,
    c.multiple_rule_transactions,
    c.max_transaction_risk_score,
    CASE
        WHEN c.max_transaction_risk_score >= 4
            THEN 'Very High'

        WHEN c.max_transaction_risk_score >= 2
            THEN 'High'

        ELSE 'Medium'
    END

FROM case_summary c
JOIN account_daily_activity a
    ON c.source_account_key = a.source_account_key
   AND c.transaction_date = a.transaction_date
ORDER BY
    c.source_account_key,
    c.transaction_date;

--==============================
-- G. Create the exception table
--==============================

-- G1. Exception table structure
CREATE TABLE exceptions (
    exception_id BIGINT
        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    case_id BIGINT NOT NULL
        REFERENCES investigation_cases(case_id),
    transaction_id BIGINT NOT NULL
        REFERENCES transactions(transaction_id),
    rule_id VARCHAR(3) NOT NULL
        REFERENCES monitoring_rules(rule_id),
    observed_value NUMERIC NOT NULL,
    threshold_value NUMERIC NOT NULL,
    measurement_unit TEXT NOT NULL,
    UNIQUE (
        transaction_id,
        rule_id)
);

--==================================
-- H. Generate the exception records
--==================================

-- H1. Convert rule flags into exception rows
INSERT INTO exceptions (
    case_id,
    transaction_id,
    rule_id,
    observed_value,
    threshold_value,
    measurement_unit
)
SELECT
    ic.case_id,
    m.transaction_id,
    r.rule_id,
    r.observed_value,
    r.threshold_value,
    r.measurement_unit
FROM transaction_monitoring m
JOIN transactions t
    ON m.transaction_id = t.transaction_id
JOIN investigation_cases ic
    ON m.source_account_key = ic.source_account_key
   AND m.transaction_date = ic.transaction_date
JOIN account_daily_activity a
    ON m.source_account_key = a.source_account_key
   AND m.transaction_date = a.transaction_date
JOIN currency_thresholds c
    ON t.payment_currency = c.payment_currency

CROSS JOIN LATERAL (
    VALUES
    (
        'R01',
        m.r01_flag,
        t.amount_paid,
        c.amount_threshold::NUMERIC,
        t.payment_currency
    ),
    (
        'R02',
        m.r02_flag,
        a.outgoing_transactions::NUMERIC,
        24::NUMERIC,
        'Transactions/day'
    ),
    (
        'R03',
        m.r03_flag,
        a.unique_beneficiaries::NUMERIC,
        11::NUMERIC,
        'Beneficiaries/day'
    ),
    (
        'R04',
        m.r04_flag,
        a.unique_other_banks::NUMERIC,
        10::NUMERIC,
        'Other banks/day'
	)
	) 
AS r (
    rule_id,
    rule_flag,
    observed_value,
    threshold_value,
    measurement_unit
	)
WHERE m.is_flagged
  AND r.rule_flag = 1;

--H2. Add useful indexes
CREATE INDEX idx_exceptions_case_id
ON exceptions(case_id);
CREATE INDEX idx_exceptions_rule_id
ON exceptions(rule_id);

ANALYZE exceptions;
ANALYZE investigation_cases;

--==================================
-- I. Reconciliation and validation
--==================================

-- I1. Overall exception reconciliation
SELECT
    (SELECT SUM(rules_triggered)
     FROM transaction_monitoring)
        AS expected_exceptions,
    (SELECT COUNT(*)
     FROM exceptions)
        AS actual_exceptions,
    (SELECT COUNT(DISTINCT transaction_id)
     FROM exceptions)
        AS distinct_flagged_transactions,
    (SELECT COUNT(*)
     FROM investigation_cases)
        AS investigation_cases,
    (SELECT COUNT(DISTINCT case_id)
     FROM exceptions)
        AS cases_with_exceptions;

--I2. Exception counts by rule
SELECT
    e.rule_id,
    r.rule_name,
    COUNT(*) AS exception_count
FROM exceptions e
JOIN monitoring_rules r
    ON e.rule_id = r.rule_id
GROUP BY
    e.rule_id,
    r.rule_name
ORDER BY e.rule_id;

--I3. Investigation case reconciliation
SELECT
    COUNT(*) AS total_cases,
    COUNT(DISTINCT source_account_key)
        AS flagged_accounts,
    SUM(flagged_transactions)
        AS total_flagged_transactions,
    SUM(exception_count)
        AS total_exceptions,
    SUM(multiple_rule_transactions)
        AS multiple_rule_transactions,
    COUNT(*) FILTER (
        WHERE flagged_transactions >
              total_daily_transactions
    ) AS inconsistent_cases

FROM investigation_cases;

--I4. Case priority distribution
SELECT
    case_priority,
    COUNT(*) AS case_count,
    SUM(flagged_transactions)
        AS flagged_transactions,
    SUM(exception_count)
        AS exception_count,

    ROUND(
        100.0 * COUNT(*) /
        SUM(COUNT(*)) OVER (),
        2
    ) AS case_share_pct

FROM investigation_cases
GROUP BY case_priority
ORDER BY MAX(max_transaction_risk_score) DESC;

--I5. Top 20 investigation cases
SELECT
    case_id,
    source_account_key,
    transaction_date,
    total_daily_transactions,
    flagged_transactions,
    exception_count,
    distinct_rules_triggered,
    multiple_rule_transactions,
    max_transaction_risk_score,
    case_priority
FROM investigation_cases
ORDER BY
    max_transaction_risk_score DESC,
    distinct_rules_triggered DESC,
    flagged_transactions DESC,
    case_id
LIMIT 20;

--============================
-- J. Internal control testing
--============================

-- J1. Full-population exception completeness test
WITH exception_summary AS (
    SELECT
        transaction_id,
        COUNT(*) AS actual_exception_count,
        COUNT(*) FILTER (
            WHERE rule_id = 'R01'
        ) AS actual_r01,
        COUNT(*) FILTER (
            WHERE rule_id = 'R02'
        ) AS actual_r02,
        COUNT(*) FILTER (
            WHERE rule_id = 'R03'
        ) AS actual_r03,
        COUNT(*) FILTER (
            WHERE rule_id = 'R04'
        ) AS actual_r04
    FROM exceptions
    GROUP BY transaction_id
)

SELECT
    COUNT(*) FILTER (
        WHERE m.rules_triggered <>
              COALESCE(e.actual_exception_count, 0)
    ) AS exception_count_mismatches,
    COUNT(*) FILTER (
        WHERE m.r01_flag <> COALESCE(e.actual_r01, 0)
    ) AS r01_mismatches,
    COUNT(*) FILTER (
        WHERE m.r02_flag <> COALESCE(e.actual_r02, 0)
    ) AS r02_mismatches,
    COUNT(*) FILTER (
        WHERE m.r03_flag <> COALESCE(e.actual_r03, 0)
    ) AS r03_mismatches,
    COUNT(*) FILTER (
        WHERE m.r04_flag <> COALESCE(e.actual_r04, 0)
    ) AS r04_mismatches

FROM transaction_monitoring m
LEFT JOIN exception_summary e
    ON m.transaction_id = e.transaction_id;

-- J2. Threshold breach validation
SELECT
    COUNT(*) AS tested_exceptions,
    COUNT(*) FILTER (
        WHERE observed_value <= threshold_value
    ) AS invalid_threshold_breaches,
    CASE
        WHEN COUNT(*) FILTER (
            WHERE observed_value <= threshold_value
        ) = 0
        THEN 'Pass'
        ELSE 'Exception'
    END AS control_test_result

FROM exceptions;

-- J3. Case attribution validation
SELECT
    COUNT(*) AS tested_exceptions,
    COUNT(*) FILTER (
        WHERE t.source_account_key <>
              ic.source_account_key
           OR t.transaction_date <>
              ic.transaction_date
    ) AS incorrect_case_assignments
FROM exceptions e
JOIN transactions t
    ON e.transaction_id = t.transaction_id
JOIN investigation_cases ic
    ON e.case_id = ic.case_id;

--===========================================
-- K. Prepare the investigation evidence view
--===========================================

-- K1. Create exception detail view
CREATE VIEW vw_exception_details AS
SELECT
    e.exception_id,
    e.case_id,
    e.transaction_id,
    t.transaction_timestamp,
    t.transaction_date,
    t.source_account_key,
    t.destination_account_key,
    t.from_bank,
    t.to_bank,
    t.amount_paid,
    t.payment_currency,
    t.payment_format,
    e.rule_id,
    r.rule_name,
    r.threshold_description,
    e.observed_value,
    e.threshold_value,
    e.measurement_unit,
    r.risk_points AS rule_points,
    m.rules_triggered,
    m.risk_score,
    m.review_priority AS transaction_priority,
    ic.case_priority

FROM exceptions e
JOIN transactions t
    ON e.transaction_id = t.transaction_id
JOIN monitoring_rules r
    ON e.rule_id = r.rule_id
JOIN transaction_monitoring m
   	ON e.transaction_id = m.transaction_id
JOIN investigation_cases ic
    ON e.case_id = ic.case_id;

--K2. Inspect the view
SELECT *
FROM vw_exception_details
WHERE transaction_id = 302
ORDER BY rule_id;






