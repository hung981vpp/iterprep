# Reassessment and compatible comparison

REASSESS extends Assessment Service using the accepted Rasch/EAP, Bayes, GACAT, selection,
stopping, boundary, withdrawal and publication paths unchanged. INITIAL and legacy snapshots
retain their original behavior.

## Baseline and independence

Start requires an owned completed usable baseline, same current goal/framework/version,
exact target/weight scope, compatible scale_key and target-scale version link. Both use
CALIBRATED provenance. Configuration version may differ only when those measurement meanings
remain compatible; each exact config is frozen independently.

The snapshot pins baseline ID/measurement hash, UNSEEN_EVER independence and prior_reset=true.
Restore validates baseline pins/current evidence. States start from configured prior, never
practice answers or baseline posterior. An INSERT-only baseline DB guard adds defense without
backfilling history or converting scales.

All prior exposed versions/families are excluded, including INITIAL/PRACTICE/SOLUTION.
Variants in the same family are not independent evidence. Active assessment candidates cannot
be practiced. Existing hard eligibility/calibration/scale/coverage feasibility/budget gates
remain; depleted bank returns readiness failure without reducing standards. Owner/exposure
locks serialize practice and assessment issuance; withdrawal and frozen-selector semantics stay.

```mermaid
sequenceDiagram
    actor Learner
    participant Assessment
    participant DB
    Learner->>Assessment: REASSESS(goal, baseline) + key
    Assessment->>DB: fences/owner locks; verify baseline/config/scale
    Assessment->>DB: exclude exposed families; check coverage
    Assessment->>DB: session + fresh states + first item + receipt/audit
    loop valid answers
        Learner->>Assessment: option + key
        Assessment->>DB: original atomic measurement/diagnosis path
    end
    Assessment->>DB: original completion/publication gate
    Learner->>Assessment: GET comparison
    Assessment->>DB: consistent read; recheck evidence/scale/targets
    Assessment-->>Learner: safe estimates/uncertainty/delta/limits
```

## Comparison and adjustment

Only a completed REASSESS and its pinned completed baseline can compare. Both snapshots must
hash correctly, evidence remain usable, skill/target/scale links match, parameters be CALIBRATED,
and results contain measured theta/SD/positive evidence and MET/BELOW under accepted policy.
Withdrawal/boundary/insufficient evidence withholds comparison. No history is overwritten.

Response includes before/after theta, SD, delta, target, remaining gap, counts and statuses.
statistical_significance_claimed=false is explicit. Positive delta alone does not prove
meaningful improvement; no percentage or cross-scale conversion is defined. Different compatible
item/config versions and uncertainty limit causal interpretation.

Compatible comparison against the active plan's baseline enables ADJUST. Graph context includes
parent, comparison, real progress, eligible diagnosis and current RAG evidence. Output remains
DRAFT until learner confirms. Exact carry rules prevent inferred completed tasks.

Synthetic tests cover invalid/withdrawn baseline, wrong scope/scale/targets, provisional parameters,
independent-pool exhaustion, GACAT restore, publication, practice exclusion and the full loop.
Controlled native PostgreSQL tests complement existing concurrency regressions. Fixtures are not
real calibration, validated production thresholds or evidence of actual learner improvement.

## Learning milestone temporal contract

An independent completed REASSESS can remain valid for measurement/history while not usable
for a learning milestone. The learning-use assessment must start strictly after confirmation
and all mandatory STUDY/PRACTICE completion times; the exact plan/baseline/assessment/evidence
is pinned. ADJUST must use that completed pin. Assessment itself is unchanged.
See [final review](phase9a-final-review.md).
