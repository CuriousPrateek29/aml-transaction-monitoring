# **Analytical Findings & Business Implications**

## **Executive Summary**

The transaction monitoring framework analysed 5,078,345 synthetic financial transactions and generated 534,456 exception records across 529,396 flagged transactions.

These exceptions were consolidated into 32,215 account-day investigation cases.

The refined monitoring configuration improved synthetic laundering-label capture while substantially reducing exception records relative to the baseline. However, absolute detection effectiveness remains limited, and the results should not be interpreted as evidence of production-ready AML performance.

## **Finding 01 \- Improved Monitoring Coverage**

### **Evidence**

| Metric | V1 | V2-A |
| :---- | :---- | :---- |
| Captured labels | 740 | 978 |
| Label capture rate | 14.29% | 18.89% |
| Missed labels | 4,437 | 4,199 |

### **Interpretation**

The refined configuration captured 238 additional laundering-labelled transactions, representing a relative improvement of 32.16%.

Label capture rate increased by approximately 4.60 percentage points.

### **Business Implication**

Monitoring rules should be evaluated and refined using measurable detection outcomes rather than relying exclusively on broad transaction thresholds.

### **Limitation**

The improvement was measured on the same synthetic dataset used for rule refinement. Independent validation is required before generalising the results.

## **Finding 02 \- Reduced Exception Volume Does Not Equal Reduced Investigation Workload**

### **Evidence**

| Metric | V1 | V2-A | Reduction |
| :---- | :---- | :---- | :---- |
| Exception records | 1,471,408 | 534,456 | 63.68% |
| Flagged transactions | 541,277 | 529,396 | 2.20% |
| Investigation cases | 32,547 | 32,215 | 1.02% |

### **Interpretation**

Removing overlapping monitoring rules substantially reduced transaction-rule exception records.

However, the number of distinct investigation cases declined only marginally.

### **Business Implication**

Monitoring efficiency must be measured at multiple analytical grains:

* Transaction-rule exceptions  
* Distinct flagged transactions  
* Investigation cases  
* Flagged accounts

A reduction in technical alert duplication does not necessarily produce an equivalent reduction in analyst workload.

## **Finding 03 \- Broad Frequency Monitoring Dominates Exception Generation**

### **Evidence**

R02 generated 482,200 exception records, representing approximately 90.22% of all final exceptions.

Its individual precision was approximately 0.1346%.

### **Interpretation**

Broad account-day frequency thresholds identify substantial transaction activity but provide limited discrimination between labelled and non-labelled transactions.

### **Business Implication**

Future monitoring improvements could investigate customer segmentation, historical account behaviour and differentiated frequency thresholds.

Such improvements would require additional data and independent validation.

## **Finding 04 \- Targeted ACH Rules Demonstrate Higher Individual Precision**

### **Evidence**

| Rule | Flagged transactions | Captured labels | Precision |
| :---- | :---- | :---- | :---- |
| R01 | 50,762 | 100 | 0.1970% |
| R02 | 482,200 | 649 | 0.1346% |
| R05 | 538 | 63 | 11.7100% |
| R06 | 956 | 185 | 19.3515% |

### **Interpretation**

The ACH-specific monitoring rules concentrated laundering-labelled transactions more effectively than the broader monitoring rules within this dataset.

However, they captured fewer labelled transactions in absolute terms than R02.

### **Business Implication**

Targeted behavioural rules may complement broad monitoring controls by identifying specific transaction patterns with comparatively higher label concentration.

They should not automatically replace broader rules without evaluating the resulting loss of detection coverage.

## **Finding 05 \- Coverage and Operational Workload Require Trade-Offs**

### **Evidence**

| Metric | V2-A | V2-B |
| :---- | :---- | :---- |
| ACH frequency threshold | \>5 | \>3 |
| Captured labels | 978 | 1,306 |
| Label capture rate | 18.89% | 25.23% |
| Investigation cases | 32,215 | 33,801 |
| Precision | 0.1847% | 0.2433% |

### **Interpretation**

Reducing the ACH frequency threshold increased detection coverage and precision but also increased the investigation case count.

V2-B captured 328 additional labels while generating 1,586 additional investigation cases relative to V2-A.

### **Business Implication**

Monitoring configuration decisions should consider investigation capacity alongside detection effectiveness.

V2-A was selected for this demonstration as the lower-workload configuration, not because it was proven statistically or operationally optimal.

## **Finding 06 \- Absolute Detection Effectiveness Remains Limited**

### **Evidence**

| Metric | V2-A |
| :---- | :---- |
| Total laundering labels | 5,177 |
| Captured labels | 978 |
| Missed labels | 4,199 |
| Flagged non-labelled transactions | 528,418 |
| Label capture rate | 18.89% |
| Alert precision | 0.1847% |
| Baseline label prevalence | 0.1019% |

### **Interpretation**

Approximately 81.11% of laundering-labelled transactions remain uncaptured.

The flagged population has approximately 1.81 times the laundering-label prevalence of the overall dataset, but absolute precision remains low.

### **Business Implication**

Relative improvements alone are insufficient to establish effective transaction monitoring.

Future evaluation should consider independent test data, alternative monitoring features, investigation costs and detection coverage.

## **Finding 07 \- Risk Prioritisation Has Limited Discriminatory Strength**

### **Evidence**

| Transaction score | Transactions | Captured labels | Label prevalence |
| :---- | :---- | :---- | :---- |
| 0 | 4,548,949 | 4,199 | 0.0923% |
| 1 | 524,750 | 966 | 0.1841% |
| 2 | 4,646 | 12 | 0.2583% |

### **Interpretation**

Higher transaction scores corresponded to higher synthetic label prevalence.

However, the majority of captured labels occurred within the Medium-priority transaction population.

The score is therefore a limited prioritisation mechanism rather than a reliable measure of laundering probability.

### **Business Implication**

Lower-priority alerts should not be dismissed solely because they receive a lower automated score.

Risk prioritisation should incorporate additional contextual evidence when available.

## **Finding 08 \- Monitoring Workload Is Concentrated**

### **Evidence**

| Case priority | Cases | Share |
| :---- | :---- | :---- |
| High | 334 | 1.04% |
| Medium | 31,881 | 98.96% |

The two accounts with the largest flagged transaction volumes generated 168,672 and 103,018 flagged transactions respectively.

Together, they accounted for approximately 51.32% of all flagged transactions.

### **Interpretation**

Monitoring workload is concentrated within a relatively small number of high-volume accounts.

### **Business Implication**

Account-level aggregation and contextual review may help analysts understand concentrated alert volumes.

High transaction volume alone does not establish suspicious activity or customer criminality.

## **Finding 09 \- Temporal Imbalance Limits Trend Analysis**

### **Evidence**

| Date | Total transactions |
| :---- | :---- |
| 1 September 2022 | 1,114,921 |
| 10 September 2022 | 208,325 |
| 11 September 2022 | 396 |
| 18 September 2022 | 11 |

Approximately 99.98% of transactions occurred during the first ten days of the observation period.

### **Interpretation**

The sharp reduction in transaction activity after 10 September was verified directly against PostgreSQL and is a characteristic of the dataset.

### **Business Implication**

The dataset does not provide a balanced observation period suitable for establishing sustained changes in transaction behaviour.

No economic or operational explanation for the decline can be established from the available evidence.

## **Finding 10 \- Structured Investigation Documentation Supports Review Accountability**

### **Evidence**

Five simulated investigation cases were documented.

| Outcome | Cases |
| :---- | :---- |
| Escalate | 2 |
| Under Review | 3 |
| Closed | 0 |
| Documentation exceptions | 0 |
| Reconciliation controls passed | 7/7 |

### **Interpretation**

The Excel workflow demonstrates structured recording of analyst observations, review statuses, follow-up actions and review dates.

### **Business Implication**

Exception management should extend beyond alert generation to include documented review decisions and appropriate follow-up actions.

Automated documentation controls can support completeness but do not establish investigation quality or correctness.

## **Recommendations for Future Development**

1. Evaluate monitoring rules on independent datasets.  
2. Incorporate historical account behaviour and customer segmentation.  
3. Examine additional transaction network and beneficiary relationship features.  
4. Evaluate prioritisation using detection coverage and investigation cost.  
5. Establish version-controlled monitoring thresholds and independent validation procedures.  
6. Replace manual review storage with a persistent case-management database if the project is extended.

These recommendations are proposed future improvements and are not implemented capabilities.

## **Overall Conclusion**

The project demonstrates that transparent rule-based monitoring can be improved through systematic data analysis, rule evaluation, exception consolidation and structured investigation documentation.

The strongest demonstrated outcome is the reduction of overlapping exception records while improving synthetic label capture.

Nevertheless, low absolute precision, incomplete detection coverage and in-sample evaluation prevent conclusions about real-world AML effectiveness.