# CertiK submission checklist — EWB Vault Protocol

Recorded from the owner's two-page document “EWB Vault Protocol — From Frozen Commit to Live
Contract” (Wayne Fyffe / Exposed Walls Banksy, June 2026). It is the submission sequence the
owner supplied; it does not claim any document has been delivered, signed, countersigned or
submitted, and it does not change the roadmap.

## Documents required from each entity

| Entity | Document | Purpose | Status |
| --- | --- | --- | --- |
| EWB | Audit Performance Assurance Instrument | Core underwriting instrument — Performance Standard and Trigger Event | HAVE |
| EWB | Frozen Codebase — verified commit hash | Fixed risk object the underwriter prices | HAVE |
| EWB | SAST Scoping Document (Escode / NCC Group) | Third-party technical scope confirmation | HAVE |
| EWB | Threat Model | Formally maps the risk, required for E&O underwriting | HAVE |
| EWB | Pre-Audit Checklist (24 findings resolved) | Due diligence before professional engagement | HAVE |
| EWB | 666 Automated Tests — passing | Code quality and pre-audit stability | HAVE |
| CertiK | Signed Formal Engagement Contract | Insurable instrument — 7 obligations binding | NEED |
| CertiK | Professional Indemnity Certificate | CertiK carries its own E&O cover | NEED |
| CertiK | Audit Commencement Confirmation | Written confirmation the 4-day clock started | NEED |
| CertiK | Final Audit Report | Completion: Performance Standard met or Trigger Event recorded | NEED |
| Assurance Party | Countersigned Assurance Instrument | Bilateral obligation the underwriter relies on | NEED |
| Assurance Party | Deployment Approval | Final gate confirming process | NEED |
| Underwriter | Cover Note | Interim confirmation — coverage begins before policy issued | NEED |
| Underwriter | Policy Schedule | Names insured, professional, coverage period, trigger, limit | NEED |

## Submission sequence — exact order

| Step | Action | Document | From |
| --- | --- | --- | --- |
| 1 | Engage a specialist broker | Broker instruction letter | EWB |
| 2 | Submit underwriting pack | Assurance Instrument + Frozen Commit + Threat Model + SAST Doc + Pre-Audit Checklist | EWB |
| 3 | Broker obtains CertiK E&O certificate | CertiK Professional Indemnity Certificate | CertiK |
| 4 | CertiK signs formal engagement contract | Signed Engagement Contract (7 binding obligations) | CertiK |
| 5 | Assurance Party countersigns instrument | Signed Audit Performance Assurance Instrument | Assurance Party |
| 6 | Underwriter issues cover note | Cover Note — coverage period begins | Underwriter |
| 7 | CertiK confirms commencement | Audit Commencement Confirmation (KPI K1) | CertiK |
| 8 | CertiK delivers final report | Final Audit Report — zero Critical/High confirmed | CertiK |
| 9 | Assurance Party countersigns deployment | Deployment Approval Countersignature (KPI K9) | Assurance Party |
| 10 | Protocol deploys to Mainnet | Process complete — coverage period closes | EWB |

Status at recording: EWB items are marked **HAVE**; CertiK, Assurance Party and Underwriter
items are marked **NEED**. No submission step has been performed from this repository.
