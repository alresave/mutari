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

Coverage and redundancy make this a non-pairwise objective. Numeric weights, coverage caps, saturation thresholds, the exact vector normalization and per-dimension contribution mapping must be specified and frozen in the objective contract before implementing or comparing bounds. Do not imply that these values were finalized during evaluation. Define ordinary empty/singleton and zero-vector behavior explicitly; reject invalid inputs and report infeasibility rather than silently violating constraints.

## 3. Certified gap and search strategy

- Exact branch-and-bound for small pools: eliminate symmetric team label permutations, use deterministic branching, maintain a feasible incumbent and retain valid upper bounds for all unexplored branches.
- Seeded simulated annealing for larger pools: valid moves/swaps, incremental score updates, deterministic PRNG, fixed seed and operation budget. Use its best feasible solution as a lower bound, not a proof of optimality.
- Derive admissible component bounds for compatibility, capped coverage and the negative redundancy term. For redundancy, the convex relaxation can exploit the fixed total load in each dimension: optimally spreading remaining load across legal capacities gives a lower bound on the penalty under a valid relaxation. Account for partially assigned loads. Never treat an infeasible or heuristic estimate as an admissible bound.
- Combining separate component bounds is valid when each is independently admissible, but the resulting bound may be loose. Tighten it where justified (e.g., capacity-aware relaxations, joint accounting of remaining contributions, stronger branching and symmetry handling). Document proofs and assumptions.
- Maintain a global upper bound U and the best feasible score L for maximization. On exact completion U = L (within a documented numerical tolerance). On budget exhaustion report the remaining bound, not a fictional optimum.
- Report L, U, absolute gap U - L, the documented relative-gap definition, feasibility, seed, termination reason, elapsed time and search statistics. Define relative-gap normalization for zero or negative objectives before running benchmarks. Numerical tolerances must not invalidate the certificate.

## 4. Implementation sessions

The six-session structure below organizes the agreed work into testable milestones. Specific algorithms and interfaces may be refined as evidence requires.

### Session 1 — Objective and data contract

- [ ] Create standalone TypeScript package in `solver/`, with an offline build/test workflow on Node.
- [ ] Implement synthetic questionnaire/vector fixtures, cosine similarity, deterministic input validation and feasible partition representation.
- [ ] Specify BCC mathematically, including scaling and edge cases; implement a full recomputation reference scorer.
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

| Pool size | Certified relative gap target | Expected evidence |
| ---: | ---: | --- |
| 24 | 0% (provably optimal) | Exact branch-and-bound completion and equal lower/upper bounds |
| 100 | < 5% | Best feasible partition and valid remaining upper bound |
| 500 | < 10% | Best feasible partition and valid remaining upper bound |

Small oracle fixtures should be deliberately tiny enough for exhaustive enumeration. The 24-person case is the first exact benchmark; teams of four were discussed as an example. The 100- and 500-person team configurations and any additional role constraints must be pinned in checked-in fixtures (the evaluation discussed four/five configurations, but the exact size/count interpretation should be confirmed). Record target versus actual gap even when the solver misses the target. These are goals, not guaranteed results or deadlines.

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
