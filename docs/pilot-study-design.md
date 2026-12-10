# Pilot response collection design v0.3

This phase delivers the protocol and data/API design. No pilot endpoint, recruitment,
consent or real participant response has been executed. No IRT parameter is required
merely to collect calibration responses. Expert-reviewed content is required.

## Data separation

| Class | Storage and use | Classification |
| --- | --- | --- |
| Software fixtures | Disposable tests only | TEST_FIXTURE |
| Simulated responses | Research simulation outputs, separate namespace | SYNTHETIC |
| Consenting participant responses | Proposed private pilot schema/capability | PILOT_OBSERVED |
| Formal assessment | Existing assessments/skill_results only | OPERATIONAL |

Class is determined by the server/study configuration, never accepted from a client
checkbox. Pilot results must not enter `skill_results`, competency charts, learner
assessment history or official pass/fail decisions. Research AI questions remain
`RESEARCH`, even after content review; the assessment candidate trigger rejects them.

## Proposed records (future migration, not applied in this phase)

- `pilot_protocol_versions`: immutable protocol hash, inclusion criteria, consent
  version, content-review requirements, sampling design and planned analysis.
- `pilot_forms` / `pilot_form_items`: frozen, expert-approved question version IDs,
  family IDs, content hashes and server-only answer keys; no parameter FK or b required.
- `pilot_participants`: random study pseudonym; identity-to-pseudonym linkage stored
  separately with restricted study-coordinator access. Do not use email as a study ID.
- `pilot_consents`: pseudonym, version, recorded agreement, date, withdrawal status.
  No synthetic participant may be marked as observed or substituted for consent.
- `pilot_sessions`: pseudonym/form, randomized option order snapshot, timestamps,
  status ACTIVE/COMPLETED/WITHDRAWN, no theta or proficiency label.
- `pilot_responses`: session/item/selected option, presented/answered timestamps,
  response duration and omission; one response per issued item. Append-only final
  responses with idempotent receipts; wrong-skill or unissued IDs rejected.

A dedicated restricted `tn_pilot` capability would own issuance/response writes;
Content manages approved versions, Assessment owns formal scoring. RLS must isolate
participant sessions; exports require an explicit coordinator capability and audit.
Data-retention and withdrawal procedures need actual institutional/participant agreement.
No login/role has been provisioned by this design document.

## Proposed API boundary

1. `GET /pilot/invitations/{opaque-token}`: validate study invitation; no answer keys.
2. `POST /pilot/consents`: record explicit agreement/version, idempotent, not auto-filled.
3. `POST /pilot/sessions`: freeze eligible form; verify live consent and study access.
4. `GET /pilot/sessions/{id}/items/current`: only stem, code, shuffled options and opaque
   response slot; exclude key, explanations, misconception labels, b and technical hashes
   that could reveal the answer. No content-based hints in response headers/errors.
5. `POST /pilot/sessions/{id}/responses`: check ownership, presented slot, allowed
   option and terminal state. Idempotent retries return an acknowledgement only.
6. `POST /pilot/sessions/{id}/withdraw`: preserve required audit according to agreement;
   block new responses and apply the approved withdrawal/export exclusion procedure.
7. Completion shows participation acknowledgement, not MET/BELOW or readiness scores.

## Form construction and leakage

The private v0.3 bank has 72 candidates with eight family identifiers per skill.
After expert review and family/independence checks, one item per family can support
up to 48 items across six skills. Identifier counts alone do not establish statistical
independence or content validity. If an item is rejected and its family has no usable
alternative, report the gap instead of substituting an unreviewed item.

Do not reuse practice/pilot families in an allegedly independent post-test. This bank
alone does not provide two disjoint 48-family forms. Before any improvement claim,
prepare additional independent families and justify linking each skill's scale.
Do not return answers or feedback until the protocol's exposure policy permits it.

## Calibration export and gates

Export pseudonymous response rows plus item/version/family/form identifiers, actual
missingness and exposure. Correctness may be computed in a restricted analysis export
from the frozen key, without writing official ability results. The analysis manifest
records consent exclusions, source hash, software versions, actual sample sizes and
unanswered responses. Do not replace missing observations with simulated data.

Before Rasch interpretation: check dimensionality, local dependence, item fit,
parameter uncertainty and scale linkage; document limitations of small samples.
Expert importance ratings, JD frequencies and Angoff judgements are separate evidence.
No JD frequency or placeholder number becomes theta. No observed participant count,
expert review, calibration or threshold is claimed by this implementation.
