# Standards and regulation map

What applies to a crane that would use this controller, and what this
repository does about it. It does not replace the machine builder's
conformity assessment.

| Document | Relevance | In this project |
|---|---|---|
| Machinery Regulation (EU) 2023/1230 | replaces Directive 2006/42/EC; applies from 20 January 2027, with no parallel period | design input only; conformity is the machine builder's |
| EN ISO 12100 | risk assessment and risk reduction method | [risk assessment excerpt](risk-assessment.md) |
| EN ISO 13849-1:2023 | performance level of safety functions | no safety function implemented, no PL claimed ([safety concept](safety-concept.md)) |
| EN 60204-1 | electrical equipment of machines, stop categories 0 / 1 / 2 | fault reaction is category 0 today; category 1 planned |
| EN IEC 60204-32:2025 (IEC 60204-32:2023) | electrical equipment of hoisting machines, including overhead travelling cranes, with requirements on STO of power drive systems and on emergency stop | the STO and emergency-stop chain is outside this design |
| IEC 61800-5-2 | safety functions of power drive systems: STO, SS1, SLS | STO assumed in the drive; SLS would be the safety-rated form of the overspeed check |

Development practices borrowed from functional-safety work where they are
cheap and useful here: requirement IDs traced to tests, static analysis,
strict compiler warnings, coverage of both test layers, fault injection,
mutation check of the testbench. They are habits, not a compliance claim.
