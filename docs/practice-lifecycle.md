# AI question and practice lifecycle

## Separate eligibility levels

1. AI candidate: ai_run_id/source evidence/structural validation, DRAFT with semantic correctness
   UNKNOWN. Neither operational practice nor official assessment.
2. Practice: OPERATIONAL, exact APPROVED/VALID content, ACTIVE grounded sources, valid AI run
   and explicit expert semantic release attestation.
3. Assessment: additionally all calibrated/active parameter, scale, validation/review, coverage,
   exposure and configuration requirements enforced by Assessment.

Practice release creates no IRT and promotes no research data. Muse remains RESEARCH/UNREVIEWED
without parameters. Structural/AI self-review/hash validation is not expert approval.

```mermaid
stateDiagram-v2
    [*] --> Candidate: AI GENERATE
    Candidate --> Review: expert submits
    Review --> Candidate: revise/reject under authoring workflow
    Review --> Approved: expert approves exact revision
    Approved --> PracticeEligible: exact semantic release + ACTIVE sources
    PracticeEligible --> Unavailable: source/question withdrawn
    PracticeEligible --> Issued: active task + unseen family
    Issued --> Answered: accepted backend-scored answer
    Issued --> Void: expiry, withdrawal or parent superseded
```

## Exact identity and review

Existing approval freezes content. Release therefore records an additional immutable
question_reviews PRACTICE_RELEASE_V1 attestation, **not an UPDATE of frozen VALID to
PRACTICE_READY**. The readiness predicate accepts VALID with this release, preserving the
freeze. Attestation binds question/revision/content_hash/expert and actual ACTIVE chunk/hash/
locator pins. Historical structural-only validation remains truthful; semantic evidence is
separate. Expected revision/hash rejects stale review. Original expert approval alone is
insufficient for AI practice. Source/evidence fences serialize release/issuance/scoring with
withdrawal; retirement never rewrites content/likelihood.

## Operational practice

Only an owned PRACTICE task on an ACTIVE plan with all prior tasks complete can issue. Scope
matches skill/level/technology/goal. All previously exposed families (INITIAL, PRACTICE,
SOLUTION) are excluded. Candidate families of ACTIVE/PAUSED assessments are excluded too, so
practice cannot disclose an in-flight assessment bank. AI is preferred; eligible expert
content can be an explicit fallback. Neither available means pending review/unavailable bank.

```mermaid
sequenceDiagram
    actor Learner
    participant Practice
    participant DB
    Learner->>Practice: issue(task) + key
    Practice->>DB: fences/owner locks; validate scope and exact evidence
    Practice->>DB: snapshot + item + PRACTICE exposure + receipt + audit
    Practice-->>Learner: stem/options, no key
    Learner->>Practice: answer(option_id) + key
    Practice->>DB: locks; recheck source/content/expiry
    Practice->>DB: backend scoring + SOLUTION exposure + receipt + audit
    Practice-->>Learner: feedback and practice progress
```

One ISSUED item per managed task, no extra exposure on replay. Expired items are voided before
another selection. Correct option/explanation appear only after a valid answer commits.
Accepted feedback is immutable history; GET separately marks current evidence validity.
Hints are bounded excerpts from pinned ACTIVE chunks and count as assistance. Reports require
an owned exposure. Audit failure rolls back all changes. Withdrawal-first blocks answer;
answer-first preserves historical feedback and blocks future use. Native tests control both.

Practice never writes assessment state/Bayes/results/theta. Task completion reads actual
answer rows, not learner counts/accuracy. Expert review is the MVP semantic gate, not a claim
of universal correctness. Exact hashes cannot detect all near-duplicate families/hallucinations.
No live generation/real expert review/Cloud change/UI is part of synthetic verification.
