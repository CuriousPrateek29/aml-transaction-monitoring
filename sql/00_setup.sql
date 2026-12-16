CREATE TABLE transactions_raw (
    transaction_timestamp VARCHAR(50),
    from_bank VARCHAR(50),
    source_account VARCHAR(100),
    to_bank VARCHAR(50),
    destination_account VARCHAR(100),
    amount_received VARCHAR(50),
    receiving_currency VARCHAR(50),
    amount_paid VARCHAR(50),
    payment_currency VARCHAR(50),
    payment_format VARCHAR(50),
    is_laundering VARCHAR(10)
);
