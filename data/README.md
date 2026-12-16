# **Dataset Documentation**

## **1\. Dataset Source**

This project uses the **IBM Synthetic AML Transactions Dataset**, designed to support research and experimentation in anti-money laundering transaction monitoring.

* **Dataset:** IBM Transactions for Anti Money Laundering (AML)  
* **Source:** [Kaggle \- IBM Transactions for Anti Money Laundering](https://www.kaggle.com/datasets/ealtman2019/ibm-transactions-for-anti-money-laundering-aml)  
* **File used:** `HI-Small_Trans.csv`  
* **Data type:** Synthetic financial transaction records

## **2\. Dataset Overview**

| Attribute | Value |
| ----- | ----- |
| Total transactions | 5,078,345 |
| Laundering-labelled transactions | 5,177 |
| Non-laundering-labelled transactions | 5,073,168 |
| Positive label prevalence | 0.1019% |
| Observation period | 1–18 September 2022 |
| Unique currencies | 15 |
| Payment formats | 7 |

## **3\. Dataset Schema**

| Source Column | Description |
| ----- | ----- |
| Timestamp | Transaction date and time |
| From Bank | Source financial institution identifier |
| Account | Source account identifier |
| To Bank | Destination financial institution identifier |
| Account | Destination account identifier |
| Amount Received | Amount received by the destination account |
| Receiving Currency | Currency of the received amount |
| Amount Paid | Amount paid by the source account |
| Payment Currency | Currency of the paid amount |
| Payment Format | Transaction payment method |
| Is Laundering | Binary synthetic laundering label |

The original dataset contains two columns named `Account`. These are mapped to separate source and destination account fields during database import.

## **4\. Data Acquisition**

The raw dataset is not included in this repository due to its size.

To reproduce the project:

1. Download the dataset from the Kaggle source linked above.  
2. Extract `HI-Small_Trans.csv`.  
3. Create the `raw` directory inside the `data` directory.  
4. Place the CSV file inside `data/raw/`.  
5. Follow the database setup and SQL execution instructions in the main project README.

## **5\. Directory Structure**

```
data/
├── README.md
├── raw/
│   └── HI-Small_Trans.csv
└── processed/
    ├── v2_exception_detail.csv
    └── v2_case_register.csv
```

The `raw/` and `processed/` directories are excluded from version control through `.gitignore`.

## **6\. Data Preparation**

The following preparation and validation procedures were performed using PostgreSQL:

* Transaction count reconciliation.  
* Missing-value and duplicate assessment.  
* Timestamp and date validation.  
* Currency and payment-format distribution analysis.  
* Preservation of financial institution identifiers as text.  
* Generation of surrogate transaction identifiers.  
* Creation of composite account identifiers using bank and account identifiers.  
* Identification of self-transfers.  
* Synthetic label distribution analysis.

Nine exact duplicate groups containing 18 records were identified and retained because the original dataset does not contain a unique transaction identifier that establishes whether these records are erroneous duplicates.

## **7\. Processed Data Outputs**

| Output | Analytical Grain | Records |
| ----- | ----- | ----- |
| `v2_exception_detail.csv` | One record per triggered transaction-rule combination | 534,456 |
| `v2_case_register.csv` | One record per flagged source account-day | 32,215 |

The exception register contains 529,396 distinct flagged transactions across 15,908 source accounts.

Processed datasets can be regenerated using the SQL scripts provided in the repository.

## **8\. Treatment of Synthetic Labels**

The `Is Laundering` field is used exclusively for retrospective monitoring effectiveness evaluation and label-informed rule refinement.

It is not used as an input to transaction flagging or risk-score calculation.

The synthetic labels were also excluded from the evidence presented during simulated case reviews to reduce investigation bias.

## **9\. Dataset Limitations**

* The transactions and laundering labels are synthetic.  
* The dataset exhibits substantial class imbalance.  
* Approximately 99.98% of transactions occur within the first ten days of the observation period.  
* Customer profiles, KYC records and supporting transaction documentation are unavailable.  
* Transaction amounts cannot be meaningfully aggregated across different currencies without conversion.  
* Monitoring rule refinement and evaluation were performed on the same dataset.  
* No independent out-of-sample validation was conducted.

Consequently, the dataset supports educational monitoring analysis but does not establish real-world AML detection effectiveness.

## **10\. Attribution and Usage**

All credit for the original dataset belongs to its creators and publishers.

This project uses the dataset for educational and analytical portfolio purposes. Users should consult the original dataset's licensing and usage terms before downloading, redistributing or using it commercially.

The monitoring thresholds, analytical methodology, SQL implementation, dashboards and simulated investigation workflow are project-specific implementations.

They do not represent official IBM monitoring recommendations or regulatory requirements.

