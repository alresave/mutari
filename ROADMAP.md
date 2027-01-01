# Mutari BCC — Partition Solver Roadmap

Status: planned (evaluation-approved direction, December 2026). This document records the agreed engineering scope and proposed implementation milestones; it does not claim that the solver or benchmark targets have been delivered.

[Back to the application README](readme.md)

## 1. Goal and scope

Build a standalone, deterministic-by-seed team partition solver in `solver/`, alongside the existing Angular/Supabase application. Its differentiator is a certified optimality gap for a genuinely non-pairwise objective: BCC. The core challenge is valid, sufficiently tight upper bounds and efficient incremental scoring.

- Partition a pool of people into feasible teams, maximizing BCC across the partition.
- Support small exact cases and larger approximate cases (24–500 people).
- Reuse the conceptual eight-block questionnaire (64 questions) and rewrite cosine similarity in TypeScript; do not require the existing PL/pgSQL implementation at runtime.
- Keep the solver separate from web UI, authentication, API and database deployment. It must work offline with plain Node.js and TypeScript, the Node built-in test runner, and no Docker, Deno, PostgreSQL, Supabase, pgvector or external runtime dependencies.
- Use synthetic, non-identifying fixtures. Similarity and coverage scores are descriptive optimization inputs, not validated predictions of job performance or hiring suitability.

## 2. BCC objective (maximize)

For a feasible partition P into teams T, the agreed objective structure is:

```text
BCC(P) = sum over T in P [
    alpha * Compatibility(T)
  + beta  * Coverage(T)
  - gamma * Redundancy(T)
]
```

- **Compatibility:** average pairwise cosine similarity within each team, computed from fixed questionnaire-derived vectors.
- **Coverage:** for each of the eight dimensions, take the maximum contribution in the team, capped at a configurable target; sum the per-dimension coverage.
- **Redundancy:** a quadratic penalty for aggregate per-dimension load above a configurable saturation threshold; evaluate the entire team, not pairs.
- **Constraints:** each person belongs to exactly one team; enforce configured team sizes and any configured role/assignment constraints. A solution must be feasible before its score can be an incumbent.

Coverage and redundancy make this a non-pairwise objective. The following BCC v1 reference configuration is a new design decision (January 2027), not a claim that these numerical values were agreed in the December evaluation. Freeze the configuration for comparisons; a changed objective requires a new benchmark version.

### 2.1 Reference parameters

| Parameter | BCC v1 value | Purpose |
| --- | ---: | --- |
| alpha | 0.50 | Pairwise compatibility |
| beta | 0.30 | Per-dimension coverage |
| gamma | 0.20 | Redundancy penalty |
| Dimensions | 8 | Equal-weight questionnaire blocks |
| Questions per block | 8 | 64 standardized responses per person |
| Coverage cap c | 0.80 | Per-dimension maximum target |
| Saturation s | 0.60 | Average team dimension-load threshold |

The weights are initial engineering assumptions, not learned or psychologically validated values. Compatibility is weighted most heavily, while coverage and redundancy remain material. All three component scores are normalized to [0, 1] so their weights have comparable meaning. Use the same parameters for all three benchmarks.

### 2.2 Exact scoring contract

For the synthetic benchmarks, person i has a 64-element vector x_i in [-1, 1]. Generate it from integer responses r in {-2, -1, 0, 1, 2} using x = r / 2. Index blocks d = 0..7 and questions j = 0..7. Define the contribution q(i,d) = (1 + mean(x_i[8d..8d+7])) / 2 in [0, 1]. This is a synthetic mathematical feature, not a validated ability or personality measurement. Any later mapping of real questionnaire responses requires a separate explicit calibration.

For a team T of size m (m >= 2):

```text
cos(i,j) = dot(x_i,x_j) / (norm(x_i) * norm(x_j))
sim(i,j) = (1 + cos(i,j)) / 2

C(T) = sum_{i<j in T} sim(i,j) / binom(m,2)

M(T,d) = max_{i in T} q(i,d)
V(T) = (1/8) * sum_d min(M(T,d), 0.80) / 0.80

A(T,d) = (1/m) * sum_{i in T} q(i,d)
R(T) = (1/8) * sum_d (max(0, A(T,d) - 0.60) / 0.40)^2

BCC(P) = sum_{T in P} [0.50*C(T) + 0.30*V(T) - 0.20*R(T)]
```

Here C = Compatibility, V = Coverage and R = Redundancy. Raw cosine is still available in [-1, 1]; the affine transform is part of BCC v1 so the reference gap is tied to this objective scale. Do not compare gaps computed on a differently shifted or scaled objective. BCC is summed across teams, not averaged; optional per-team scores are descriptive only. Each team score lies in [-0.20, 0.80]. Clamp cosine only for tiny roundoff outside its mathematical range; define a numerical error budget for certification.

Accept only finite response values in the documented domain and vectors with nonzero norm; reject missing, invalid or zero vectors explicitly. In the reference benchmarks all teams are nonempty and have fixed size >= 2, so empty/singleton scoring is not needed. Infeasible requests fail explicitly. Keep the objective version and parameters in exported benchmark results.

### 2.3 Certified gap convention

For maximization, a feasible incumbent gives L and an admissible global bound gives U, with U >= OPT >= L. Compute the absolute gap as U - L and, when L is nonzero, the relative gap as 100 * (U - L) / abs(L). If L = U = 0 the gap is 0%; if L = 0 < U report an infinite/undefined relative gap and the absolute gap, not a finite percentage. Never round a positive gap to a claimed proof of optimality. Define comparison tolerances (initial regression tolerance: 1e-10 absolute + 1e-10 relative); this tolerance alone is not a mathematical certificate. For certification, account conservatively for floating-point error in both bounds; do not claim exact equality unless justified. An epsilon-certified result must report its actual residual gap.

## 3. Certified gap and search strategy

- Exact branch-and-bound for small pools: eliminate symmetric team label permutations, use deterministic branching, maintain a feasible incumbent and retain valid upper bounds for all unexplored branches.
- Seeded simulated annealing for larger pools: valid moves/swaps, incremental score updates, deterministic PRNG, fixed seed and operation budget. Use its best feasible solution as a lower bound, not a proof of optimality.
- Derive admissible component bounds for compatibility, capped coverage and the negative redundancy term. For redundancy, the convex relaxation can exploit the fixed total load in each dimension: optimally spreading remaining load across legal capacities gives a lower bound on the penalty under a valid relaxation. Account for partially assigned loads. Never treat an infeasible or heuristic estimate as an admissible bound.
- Combining separate component bounds is valid when each is independently admissible, but the resulting bound may be loose. Tighten it where justified (e.g., capacity-aware relaxations, joint accounting of remaining contributions, stronger branching and symmetry handling). Document proofs and assumptions.
- Maintain a global upper bound U and the best feasible score L for maximization. On exact completion U = L (within a documented numerical tolerance). On budget exhaustion report the remaining bound, not a fictional optimum.
- Report L, U, absolute gap U - L, the documented relative-gap definition, feasibility, seed, termination reason, elapsed time and search statistics. Use the reference relative-gap convention from section 2.3. Numerical tolerances must not invalidate the certificate.

## 4. Implementation sessions

The six-session structure below organizes the agreed work into testable milestones. Specific algorithms and interfaces may be refined as evidence requires.

### Session 1 — Objective and data contract

- [ ] Create standalone TypeScript package in `solver/`, with an offline build/test workflow on Node.
- [ ] Implement synthetic questionnaire/vector fixtures, cosine similarity, deterministic input validation and feasible partition representation.
- [x] Define the BCC v1 reference weights, scaling, edge cases and benchmark configuration in this roadmap.
- [ ] Implement and test the full recomputation reference scorer exactly against the documented contract.
- [ ] Unit-test all three terms, including examples showing why coverage and redundancy cannot be represented as independent pairwise fit.

### Session 2 — Oracle and exact branch-and-bound

- [ ] Implement exhaustive enumeration for tiny pools, canonicalizing team symmetry.
- [ ] Implement branch-and-bound with a simple, provably admissible initial bound.
- [ ] Compare exact scores with the brute-force oracle on tiny deterministic cases, including infeasible and constrained inputs.
- [ ] Record the bound derivation and test that every sampled exact completion is no greater than its upper bound.

### Session 3 — Stronger certified upper bounds

- [ ] Derive capacity-aware compatibility and capped coverage upper bounds.
- [ ] Derive a convex redundancy penalty lower bound under a relaxation of the remaining assignments.
- [ ] Combine these bounds and compare their tightness against the baseline; improve coupling or branching where materially useful.
- [ ] Validate the bound on partial partitions against exhaustive feasible completions; report violations as defects.

### Session 4 — Incremental scoring and seeded annealing

- [ ] Maintain sufficient statistics for team compatibility, per-dimension maxima and redundancy loads.
- [ ] Implement feasible swaps or moves and fast incremental scoring, including removal of a unique maximum and rollback.
- [ ] Implement seeded annealing, deterministic tie-breaking and reproducible stopping budgets.
- [ ] Test incremental score and state against full recomputation after random sequences of accepted/rejected moves; prove or empirically check invariants as appropriate.

### Session 5 — Hybrid solver and benchmark harness

- [ ] Use seeded feasible solutions to warm-start exact/certified search, preserving admissibility of every bound.
- [ ] Create reproducible synthetic benchmark cases for 24, 100 and 500 people with fixed input, seed, objective parameters and explicitly documented team sizes/constraints.
- [ ] Record objective, lower/upper bound, certified gap, runtime, iteration/node counts and termination reason.
- [ ] Profile scoring and bound evaluation; improve the measured bottlenecks without sacrificing correctness.

### Session 6 — Verification, documentation and evidence

- [ ] Run the complete Node test suite and the reproducible benchmark suite.
- [ ] Verify exact agreement with the brute-force oracle, feasibility, bound validity, incremental/full-score equality and seeded reproducibility.
- [ ] Document the objective, bound proofs and assumptions, API/CLI usage, input/output schema, examples, tests and limitations.
- [ ] Publish measured results, including any missed targets; no claim of certification without a valid mathematical bound.

## 5. Benchmark acceptance targets

| Pool size | Teams | Members per team | Certified relative gap target | Expected evidence |
| ---: | ---: | ---: | ---: | --- |
| 24 | 6 | 4 | 0% (provably optimal) | Exact branch-and-bound completion and justified equality of lower/upper bounds |
| 100 | 20 | 5 | < 5% | Best feasible partition and valid remaining upper bound |
| 500 | 100 | 5 | < 10% | Best feasible partition and valid remaining upper bound |

### Reference benchmark configuration v1

- Baseline constraints: each synthetic integer ID 0..N-1 appears exactly once; all teams have exactly the specified size; teams are unlabeled (canonicalize members and teams). No role quotas, pair exclusions, or fixed assignments in the baseline. Constrained cases remain separate correctness/regression tests and future benchmarks.
- Dataset PRNG: xorshift32 with unsigned 32-bit state, shifts 13, 17, 5 (left, unsigned right, left, respectively); use nonzero seed and unsigned state after each step. Dataset seeds: 24001, 100001, 500001 for N=24, 100, 500, respectively. Use a distinct search RNG seeded with 20270101; record any other seeds as independent runs. Do not reuse dataset RNG state for optimization.
- Generate fixtures in increasing person ID, then increasing block, then question order. For each person and block, draw a block base b = (next_u32 mod 5) - 2; for each of its eight questions draw e = (next_u32 mod 3) - 1 and set r = clamp(b + e, -2, 2). If a generated 64-response vector is all zero, set its first response to 1 without consuming another random number. This creates deterministic correlated synthetic block responses that can exercise both coverage and redundancy, without selecting cases to flatter a solver.
- Commit the generated vectors or a canonical serialization hash, generator version, parameters and expected score fixtures. Freeze the benchmark datasets before optimization tuning. Record the deterministic node/move budgets, time limits, machine/runtime versions and termination reason in every report; specific production budgets are tuning decisions to be justified and frozen before comparative runs.
- Build separate tiny oracle fixtures (e.g., 4 people in teams of 2, 8 in teams of 4 and 12 in teams of 4) with brute-force enumeration, edge cases, constrained or infeasible inputs and deliberately redundant teams. The 24-person exact case is much larger than the tiny oracle and may be computationally demanding; use bounds, symmetry reduction and a feasible warm start. Exactness is a target, not a runtime promise.
- Record target versus actual certified gap even when the solver misses the target. These are goals, not guaranteed results or deadlines.

## 6. Definition of done

- [ ] Every reported partition satisfies all configured constraints.
- [ ] Branch-and-bound matches the brute-force oracle on tiny instances.
- [ ] Every certified bound remains admissible across tested partial assignments, with a documented derivation.
- [ ] Incremental scoring equals full recomputation within a specified numerical tolerance.
- [ ] The same input, parameters, seed and deterministic operation budget produce identical results.
- [ ] Benchmark reports contain the actual certified gaps at 24, 100 and 500 people, whether or not targets are met.
- [ ] Tests and benchmark commands run on plain Node without Docker, Deno, databases or network access.
- [ ] Existing Angular/Supabase application remains unaffected; any future integration is a separate, explicit decision.

## 7. Out of scope until the core is validated

UI redesign, application/database migrations, cloud deployment, LLM-driven team assignment or externally hosted optimization services. The solver itself owns the objective, search and certification. Do not introduce real personal data into evaluation artifacts or remove mandatory third-party license notices.

## 8. Working method from the evaluation

Complete a session only when the implementation and tests are reviewed and working. Provide detailed requirements and rationale, run the output, explain errors or design disagreements, ask for clarification where necessary and require the coding assistant to test its work. Iterate before moving to the next milestone; do not equate a single successful generation with acceptance.
