--========================================
-- 1. High-value transaction distribution

-- Amount percentiles by payment currency
---========================================

SELECT
    payment_currency,
    COUNT(*) AS transaction_count,
    ROUND(MIN(amount_paid), 2) AS min_amount,
    ROUND(AVG(amount_paid), 2) AS avg_amount,
    ROUND(
        PERCENTILE_CONT(0.50) WITHIN GROUP (
            ORDER BY amount_paid
        )::NUMERIC, 2
    ) AS p50,
    ROUND(
        PERCENTILE_CONT(0.95) WITHIN GROUP (
            ORDER BY amount_paid
        )::NUMERIC, 2
    ) AS p95,
    ROUND(
        PERCENTILE_CONT(0.99) WITHIN GROUP (
            ORDER BY amount_paid
        )::NUMERIC, 2
    ) AS p99,
    ROUND(
        PERCENTILE_CONT(0.999) WITHIN GROUP (
            ORDER BY amount_paid
        )::NUMERIC, 2
    ) AS p999,
    ROUND(MAX(amount_paid), 2) AS max_amount
FROM transactions
GROUP BY payment_currency
ORDER BY transaction_count DESC;

--==============================================
-- 2. Create an account-day behavioural summary

-- Account-day summary
---=============================================

CREATE TABLE account_daily_activity AS
SELECT
    source_account_key,
    transaction_date,
    COUNT(*) AS outgoing_transactions,
    COUNT(*) FILTER (
        WHERE NOT is_self_transfer
    ) AS external_transactions,
    COUNT(*) FILTER (
        WHERE is_self_transfer
    ) AS self_transactions,
    COUNT(DISTINCT destination_account_key) FILTER (
        WHERE NOT is_self_transfer
    ) AS unique_beneficiaries,
    COUNT(DISTINCT to_bank) FILTER (
        WHERE NOT is_self_transfer
    ) AS unique_destination_banks,
    COUNT(DISTINCT to_bank) FILTER (
        WHERE from_bank <> to_bank
    ) AS unique_other_banks
FROM transactions
GROUP BY
    source_account_key,
    transaction_date;
---
ALTER TABLE account_daily_activity
ADD PRIMARY KEY (
    source_account_key,
    transaction_date
);

ANALYZE account_daily_activity;

--- Validation Query
SELECT
    COUNT(*) AS account_day_groups,
    SUM(outgoing_transactions)
        AS total_transactions,
    SUM(external_transactions)
        AS external_transactions,
    SUM(self_transactions)
        AS self_transactions,
    COUNT(*) FILTER (
        WHERE outgoing_transactions <>
              external_transactions + self_transactions
    ) AS inconsistent_groups
FROM account_daily_activity;

--==============================================
-- 3. Daily transaction frequency distribution

-- Frequency percentiles
---=============================================

SELECT
    COUNT(*) AS account_day_groups,
    ROUND(AVG(outgoing_transactions), 2)
        AS avg_daily_transactions,
    PERCENTILE_DISC(0.50) WITHIN GROUP (
        ORDER BY outgoing_transactions
    ) AS p50,
    PERCENTILE_DISC(0.95) WITHIN GROUP (
        ORDER BY outgoing_transactions
    ) AS p95,
    PERCENTILE_DISC(0.99) WITHIN GROUP (
        ORDER BY outgoing_transactions
    ) AS p99,
    PERCENTILE_DISC(0.999) WITHIN GROUP (
        ORDER BY outgoing_transactions
    ) AS p999,
    MAX(outgoing_transactions)
        AS max_daily_transactions

FROM account_daily_activity
WHERE transaction_date < DATE '2022-09-18';

--===================================
-- 4. Unique beneficiary distribution

-- Beneficiary percentiles
---==================================

SELECT
    COUNT(*) AS eligible_account_days,
    ROUND(AVG(unique_beneficiaries), 2)
        AS avg_beneficiaries,
    PERCENTILE_DISC(0.50) WITHIN GROUP (
        ORDER BY unique_beneficiaries
    ) AS p50,
    PERCENTILE_DISC(0.95) WITHIN GROUP (
        ORDER BY unique_beneficiaries
    ) AS p95,

    PERCENTILE_DISC(0.99) WITHIN GROUP (
        ORDER BY unique_beneficiaries
    ) AS p99,
    PERCENTILE_DISC(0.999) WITHIN GROUP (
        ORDER BY unique_beneficiaries
    ) AS p999,
    MAX(unique_beneficiaries)
        AS max_beneficiaries

FROM account_daily_activity
WHERE external_transactions > 0
  AND transaction_date < DATE '2022-09-18';

--=================================
-- 5. Destination-bank distribution

-- Other-bank percentiles
---================================

SELECT
    COUNT(*) AS eligible_account_days,
    ROUND(AVG(unique_other_banks), 2)
        AS avg_other_banks,
    PERCENTILE_DISC(0.50) WITHIN GROUP (
        ORDER BY unique_other_banks
    ) AS p50,
    PERCENTILE_DISC(0.95) WITHIN GROUP (
        ORDER BY unique_other_banks
    ) AS p95,
    PERCENTILE_DISC(0.99) WITHIN GROUP (
        ORDER BY unique_other_banks
    ) AS p99,
    PERCENTILE_DISC(0.999) WITHIN GROUP (
        ORDER BY unique_other_banks
    ) AS p999,
    MAX(unique_other_banks)
        AS max_other_banks

FROM account_daily_activity
WHERE external_transactions > 0
  AND transaction_date < DATE '2022-09-18';

--==============================================
-- 6. Inspect the highest-activity account-days

-- Top 20 account-days
---=============================================

SELECT
    source_account_key,
    transaction_date,
    outgoing_transactions,
    external_transactions,
    self_transactions,
    unique_beneficiaries,
    unique_destination_banks,
    unique_other_banks

FROM account_daily_activity
WHERE transaction_date < DATE '2022-09-18'
ORDER BY outgoing_transactions DESC,
         source_account_key,
         transaction_date
LIMIT 20;

--====================================
-- 7. Validate the behavioural summary

-- Logical consistency checks
---====================================

SELECT
    COUNT(*) FILTER (
        WHERE unique_beneficiaries >
              external_transactions
    ) AS invalid_beneficiary_counts,
    COUNT(*) FILTER (
        WHERE unique_destination_banks >
              unique_beneficiaries
    ) AS invalid_bank_counts,
    COUNT(*) FILTER (
        WHERE unique_other_banks >
              unique_destination_banks
    ) AS invalid_other_bank_counts,
    COUNT(*) FILTER (
        WHERE external_transactions >
              outgoing_transactions
    ) AS invalid_transaction_counts

FROM account_daily_activity;

-------------------------------------
-- 8. High-value threshold comparison
-------------------------------------

WITH currency_thresholds AS (
    SELECT
        payment_currency,
        PERCENTILE_CONT(0.99)
        WITHIN GROUP (
            ORDER BY amount_paid
        ) AS p99,
        PERCENTILE_CONT(0.995)
        WITHIN GROUP (
            ORDER BY amount_paid
        ) AS p995,
        PERCENTILE_CONT(0.999)
        WITHIN GROUP (
            ORDER BY amount_paid
        ) AS p999
    FROM transactions
    GROUP BY payment_currency)
	
SELECT
    COUNT(*) AS total_transactions,
    COUNT(*) FILTER (
        WHERE t.amount_paid > c.p99
    ) AS flagged_at_p99,
    COUNT(*) FILTER (
        WHERE t.amount_paid > c.p995
    ) AS flagged_at_p995,
    COUNT(*) FILTER (
        WHERE t.amount_paid > c.p999
    ) AS flagged_at_p999

FROM transactions t
JOIN currency_thresholds c
    ON t.payment_currency = c.payment_currency;

--------------------------------------
-- 9. Behavioural threshold comparison
--------------------------------------

SELECT
    COUNT(*) FILTER (
        WHERE outgoing_transactions > 15
    ) AS r02_p99_account_days,
    COUNT(*) FILTER (
        WHERE outgoing_transactions > 24
    ) AS r02_p999_account_days,
    COUNT(*) FILTER (
        WHERE unique_beneficiaries > 7
    ) AS r03_p99_account_days,
    COUNT(*) FILTER (
        WHERE unique_beneficiaries > 11
    ) AS r03_p999_account_days,
    COUNT(*) FILTER (
        WHERE unique_other_banks > 6
    ) AS r04_p99_account_days,
    COUNT(*) FILTER (
        WHERE unique_other_banks > 10
    ) AS r04_p999_account_days

FROM account_daily_activity
WHERE transaction_date < DATE '2022-09-18';

---------------------------------
-- 10. Transaction-level workload
---------------------------------

SELECT
    COUNT(*) FILTER (
        WHERE outgoing_transactions > 24
    ) AS r02_flagged_account_days,
    SUM(outgoing_transactions) FILTER (
        WHERE outgoing_transactions > 24
    ) AS r02_affected_transactions,
    COUNT(*) FILTER (
        WHERE unique_beneficiaries > 11
    ) AS r03_flagged_account_days,
    SUM(external_transactions) FILTER (
        WHERE unique_beneficiaries > 11
    ) AS r03_affected_transactions,
    COUNT(*) FILTER (
        WHERE unique_other_banks > 10
    ) AS r04_flagged_account_days,
    SUM(external_transactions) FILTER (
        WHERE unique_other_banks > 10
    ) AS r04_potential_affected_transactions

FROM account_daily_activity;

-------------------------------
-- 11. Behavioural rule overlap
-------------------------------

WITH rule_flags AS (
    SELECT
        source_account_key,
        transaction_date,
        CASE
            WHEN outgoing_transactions > 24
            THEN 1 ELSE 0
        END AS r02,
        CASE
            WHEN unique_beneficiaries > 11
            THEN 1 ELSE 0
        END AS r03,
        CASE
            WHEN unique_other_banks > 10
            THEN 1 ELSE 0
        END AS r04
    FROM account_daily_activity)

SELECT
    r02,
    r03,
    r04,
    r02 + r03 + r04 AS rules_triggered,
    COUNT(*) AS account_day_count
	
FROM rule_flags
GROUP BY
    r02,
    r03,
    r04
ORDER BY
    rules_triggered DESC,
    account_day_count DESC;

------------------------------------------------
-- 12. Concentration of high-frequency activity
------------------------------------------------

SELECT
    source_account_key,
    COUNT(*) AS flagged_days,
    SUM(outgoing_transactions)
        AS affected_transactions,
    MAX(outgoing_transactions)
        AS peak_daily_transactions,
    MAX(unique_beneficiaries)
        AS peak_daily_beneficiaries,
    MAX(unique_other_banks)
        AS peak_daily_other_banks

FROM account_daily_activity
WHERE outgoing_transactions > 24
GROUP BY source_account_key
ORDER BY affected_transactions DESC
LIMIT 10;







