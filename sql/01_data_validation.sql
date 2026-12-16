----------------------
-- 1. Inspect Records
----------------------

SELECT *
FROM transactions_raw
LIMIT 10;

------------------------------
-- 2. Total Transaction Count
------------------------------

SELECT
	COUNT(*) AS total_transactions
FROM transactions_raw;

-----------------------------------
-- 3. Laundering-Label Distribution
-----------------------------------

SELECT is_laundering,
    COUNT(*) AS transaction_count
FROM transactions_raw
GROUP BY is_laundering
ORDER BY is_laundering;

----------------------
-- 4. Label Prevalence
----------------------

SELECT
    COUNT(*) AS total_transactions,
    COUNT(*) FILTER (
        WHERE is_laundering = '1') 
		AS labelled_transactions,
    ROUND(100.0 * COUNT(*) FILTER (
            WHERE is_laundering = '1'
        ) / NULLIF(COUNT(*), 0),
        4) 
		AS laundering_label_pct
FROM transactions_raw;

------------------------------
-- 5. Missing and Blank Values
------------------------------

SELECT
    COUNT(*) AS total_rows,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(transaction_timestamp), '') IS NULL
    ) AS missing_timestamp,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(from_bank), '') IS NULL
    ) AS missing_from_bank,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(source_account), '') IS NULL
    ) AS missing_source_account,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(to_bank), '') IS NULL
    ) AS missing_to_bank,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(destination_account), '') IS NULL
    ) AS missing_destination_account,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(amount_paid), '') IS NULL
    ) AS missing_amount_paid,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(amount_received), '') IS NULL
    ) AS missing_amount_received,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(payment_currency), '') IS NULL
    ) AS missing_payment_currency,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(receiving_currency), '') IS NULL
    ) AS missing_receiving_currency,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(payment_format), '') IS NULL
    ) AS missing_payment_format,

    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(is_laundering), '') IS NULL
    ) AS missing_label

FROM transactions_raw;

-------------------------------------------
-- 6. Timestam and Amount Format Validation
-------------------------------------------

SELECT
    COUNT(*) FILTER (
        WHERE transaction_timestamp !~
        '^[0-9]{4}/[0-9]{2}/[0-9]{2} [0-9]{2}:[0-9]{2}$'
    ) AS invalid_timestamp_format,

    COUNT(*) FILTER (
        WHERE amount_paid !~
        '^-?[0-9]+(\.[0-9]+)?$'
    ) AS invalid_amount_paid_format,

    COUNT(*) FILTER (
        WHERE amount_received !~
        '^-?[0-9]+(\.[0-9]+)?$'
    ) AS invalid_amount_received_format,

    COUNT(*) FILTER (
        WHERE is_laundering NOT IN ('0', '1')
    ) AS invalid_label

FROM transactions_raw;

----------------------------
-- 7. Transaction Date Range
----------------------------

SELECT
    MIN(transaction_timestamp::TIMESTAMP)
        AS earliest_transaction,

    MAX(transaction_timestamp::TIMESTAMP)
        AS latest_transaction,

    COUNT(
        DISTINCT transaction_timestamp::TIMESTAMP::DATE
    ) AS distinct_transaction_days

FROM transactions_raw;

---------------------------
-- 8. Currency Distribution
---------------------------

SELECT
    payment_currency,
    COUNT(*) AS transaction_count
FROM transactions_raw
GROUP BY payment_currency
ORDER BY transaction_count DESC;

---------------------------------
-- 9. Payment Format Distribution
---------------------------------

SELECT
    payment_format,
    COUNT(*) AS transaction_count
FROM transactions_raw
GROUP BY payment_format
ORDER BY transaction_count DESC;

---------------------------------
-- 10. Potential Exact Duplicates
---------------------------------

WITH duplicate_groups AS (
    SELECT
        transaction_timestamp,
        from_bank,
        source_account,
        to_bank,
        destination_account,
        amount_received,
        receiving_currency,
        amount_paid,
        payment_currency,
        payment_format,
        is_laundering,
        COUNT(*) AS occurrences
    FROM transactions_raw
    GROUP BY
        transaction_timestamp,
        from_bank,
        source_account,
        to_bank,
        destination_account,
        amount_received,
        receiving_currency,
        amount_paid,
        payment_currency,
        payment_format,
        is_laundering
    HAVING COUNT(*) > 1
)

SELECT
    COUNT(*) AS duplicate_groups,
    COALESCE(SUM(occurrences), 0) AS rows_in_duplicate_groups,
    COALESCE(SUM(occurrences - 1), 0) AS potential_excess_rows
FROM duplicate_groups;

-------------------------------------------------
-- 11. Account identifier uniqueness across banks
-------------------------------------------------

WITH account_bank_pairs AS (
    SELECT
        source_account AS account_id,
        from_bank AS bank_id
    FROM transactions_raw
    UNION
    SELECT
        destination_account AS account_id,
        to_bank AS bank_id
    FROM transactions_raw),
	account_bank_counts AS (
    SELECT
        account_id,
        COUNT(DISTINCT bank_id) AS bank_count
    FROM account_bank_pairs
    GROUP BY account_id)

SELECT
    COUNT(*) AS distinct_account_identifiers,
    COUNT(*) FILTER (
        WHERE bank_count > 1
    ) AS accounts_associated_with_multiple_banks,
    MAX(bank_count) AS maximum_banks_per_account
FROM account_bank_counts;

------------------------
-- 12. Self-transactions
------------------------

SELECT
    payment_format,
    COUNT(*) AS self_transaction_count
FROM transactions_raw
WHERE from_bank = to_bank
  AND source_account = destination_account
GROUP BY payment_format
ORDER BY self_transaction_count DESC;

------------------------------------------
-- 13. CREATE ANALYTICAL TRANSACTION TABLE
------------------------------------------

CREATE TABLE transactions (
    transaction_id BIGINT
        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transaction_timestamp TIMESTAMP NOT NULL,
    transaction_date DATE NOT NULL,
    from_bank TEXT NOT NULL,
    source_account TEXT NOT NULL,
    source_account_key TEXT NOT NULL,
    to_bank TEXT NOT NULL,
    destination_account TEXT NOT NULL,
    destination_account_key TEXT NOT NULL,
    amount_received NUMERIC NOT NULL,
    receiving_currency TEXT NOT NULL,
    amount_paid NUMERIC NOT NULL,
    payment_currency TEXT NOT NULL,
    payment_format TEXT NOT NULL,
    is_self_transfer BOOLEAN NOT NULL,
    is_laundering SMALLINT NOT NULL
        CHECK (is_laundering IN (0, 1))
);

--------------------------------------------
-- 14. POPULATE ANALYTICAL TRANSACTION TABLE
--------------------------------------------

INSERT INTO transactions (
    transaction_timestamp,
    transaction_date,
    from_bank,
    source_account,
    source_account_key,
    to_bank,
    destination_account,
    destination_account_key,
    amount_received,
    receiving_currency,
    amount_paid,
    payment_currency,
    payment_format,
    is_self_transfer,
    is_laundering)

SELECT
    transaction_timestamp::TIMESTAMP,
    transaction_timestamp::TIMESTAMP::DATE,
    TRIM(from_bank),
    TRIM(source_account),
    TRIM(from_bank) || ':' || TRIM(source_account),
    TRIM(to_bank),
    TRIM(destination_account),
    TRIM(to_bank) || ':' || TRIM(destination_account),
    amount_received::NUMERIC,
    TRIM(receiving_currency),
    amount_paid::NUMERIC,
    TRIM(payment_currency),
    TRIM(payment_format),
    (TRIM(from_bank) = TRIM(to_bank) AND
     TRIM(source_account) = TRIM(destination_account)),
    is_laundering::SMALLINT
FROM transactions_raw;

--------------------------------------
-- 15. Inspect the transformed records
--------------------------------------

SELECT *
FROM transactions
ORDER BY transaction_id
LIMIT 10;

------------------------------------
-- 16. Raw vs cleaned reconciliation
------------------------------------

SELECT
    (SELECT COUNT(*) FROM transactions_raw)
        AS raw_rows,
    (SELECT COUNT(*) FROM transactions)
        AS cleaned_rows,
    (SELECT COUNT(*) FROM transactions_raw) -
    (SELECT COUNT(*) FROM transactions)
        AS row_difference;

--------------------------------
-- 17. Transaction ID uniqueness
--------------------------------

SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT transaction_id)
        AS unique_transaction_ids,
    COUNT(*) - COUNT(DISTINCT transaction_id)
        AS duplicate_transaction_ids
FROM transactions;

-------------------------
-- 18. Label preservation
-------------------------

SELECT
    is_laundering,
    COUNT(*) AS transaction_count
FROM transactions
GROUP BY is_laundering
ORDER BY is_laundering;

----------------------
-- 19. Amount validity
----------------------

SELECT

    COUNT(*) FILTER (
        WHERE amount_paid < 0
    ) AS negative_paid_amounts,

    COUNT(*) FILTER (
        WHERE amount_paid = 0
    ) AS zero_paid_amounts,

    COUNT(*) FILTER (
        WHERE amount_received < 0
    ) AS negative_received_amounts,

    COUNT(*) FILTER (
        WHERE amount_received = 0
    ) AS zero_received_amounts

FROM transactions;

----------------------------------
-- 20. Distinct composite accounts
----------------------------------

WITH all_accounts AS (
    SELECT source_account_key AS account_key
    FROM transactions
    UNION
    SELECT destination_account_key AS account_key
    FROM transactions)
SELECT
    COUNT(*) AS distinct_composite_accounts
FROM all_accounts;

-----------------------------------
-- 21. Self-transfer reconciliation
------------------------------------

SELECT
    is_self_transfer,
    COUNT(*) AS transaction_count
FROM transactions
GROUP BY is_self_transfer
ORDER BY is_self_transfer;

-------------------------------------
--22. Amount preservation by currency
-------------------------------------

WITH raw_totals AS (
    SELECT
        TRIM(payment_currency) AS currency,
        SUM(amount_paid::NUMERIC) AS total_paid
    FROM transactions_raw
    GROUP BY TRIM(payment_currency)),
cleaned_totals AS (
    SELECT
        payment_currency AS currency,
        SUM(amount_paid) AS total_paid
    FROM transactions
    GROUP BY payment_currency)
SELECT
    r.currency,
    r.total_paid AS raw_total,
    c.total_paid AS cleaned_total,
    r.total_paid - c.total_paid AS difference
FROM raw_totals r
FULL OUTER JOIN cleaned_totals c
    ON r.currency = c.currency
ORDER BY r.currency;



ANALYZE transactions;