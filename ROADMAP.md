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
- Maintain a global upper bound U and the best feasible score L for maximization. On exact completion, prove equality or dominance using certified comparisons; report numerical enclosures honestly. On budget exhaustion report the remaining bound, not a fictional optimum.
- Report L, U, absolute gap U - L, the documented relative-gap definition, feasibility, seed, termination reason, elapsed time and search statistics. Use the reference relative-gap convention from section 2.3. Numerical tolerances must not invalidate the certificate.

### 3.1 Node state and notation

The following derivations are for BCC v1 (section 2.2) with nonnegative weights, fixed final team sizes and disjoint assignments. They apply to the baseline and remain admissible if additional constraints are relaxed, provided candidate sets never exclude a person who could legally complete that team.

A search node has teams t=1..K with fixed final sizes m_t >= 2, current assigned sets A_t, and unassigned people W. Let a_t=|A_t|, r_t=m_t-a_t, B_t=binom(m_t,2), and require sum_t r_t=|W|. Let X_t be the unknown completion, X_t subset W, |X_t|=r_t; the X_t partition W. Define p(i,j)=sim(i,j) in [0,1], contribution q(i,d) in [0,1], c=0.80, s=0.60, D=8. All sums over empty collections are zero, and the maximum over an empty assigned set is defined as zero for these nonnegative features.

Let Top_k(S) be the sum of the k largest entries of a multiset S, with Top_0=0. Where a selection of up to k nonnegative entries is required, use all entries if fewer than k exist. Invalid node capacity, duplicate assignments or proven impossibility may be pruned; a relaxed bound alone does not prove that a feasible completion exists.

Write C_sum(P)=sum_t C(T_t), V_sum(P)=sum_t V(T_t), and R_sum(P)=sum_t R(T_t). For every feasible completion P of the node, find C_sum(P)<=UC, V_sum(P)<=UV and R_sum(P)>=LR. Then:

```text
U_node = 0.50 * UC + 0.30 * UV - 0.20 * LR
BCC(P) <= U_node
```

The inequality follows by multiplying by nonnegative weights, reversing the inequality for the negative penalty, and adding. The relaxed optima need not arise from the same partition. This is an upper bound, not an estimate of achievable BCC.

### 3.2 Compatibility upper bounds

**C0 — fixed pairs plus maximum possible new pairs.** Let F_t=sum_{i<j in A_t} p(i,j). Exactly B_t-binom(a_t,2) pairs are still unresolved. Since p<=1, every completion satisfies:

```text
UC0_t = [F_t + B_t - binom(a_t,2)] / B_t
UC0 = sum_t UC0_t
```

This is cheap and exact on a complete team.

**C1 — top-k pair relaxation.** Split the final pair sum into assigned/assigned, assigned/new and new/new pairs. For u in W let h_t(u)=sum_{i in A_t} p(i,u). For the selected X_t, its assigned/new contribution is sum_{u in X_t} h_t(u), hence at most Top_{r_t} of the h_t values. Its new/new contribution contains exactly binom(r_t,2) distinct edges from W, so it is at most the sum of that many largest edges:

```text
H_t = Top_{r_t}({h_t(u) : u in W})
J_t = Top_{binom(r_t,2)}({p(u,v) : u<v, u,v in W})
UC1_t = (F_t + H_t + J_t) / B_t
UC1 = sum_t min(UC0_t, UC1_t)
```

The top-k selections ignore whether the best edges can coexist on the same r_t vertices, and whether different teams select the same person. This enlarges the feasible set; it cannot reduce the upper bound. J_t can be calculated once for each distinct residual capacity at a node using the same W edge list. For r_t=0 both added terms are zero.

**C2 — global degree-capacity relaxation.** For a person i who is assigned to team t, all other assigned members are mandatory neighbors. Their final weighted incident contribution is bounded by:

```text
D_i = [sum_{j in A_t, j!=i} p(i,j)
       + Top_{r_t}({p(i,u): u in W})] / B_t
```

For an unassigned person u, any possible destination team has r_t>=1. Conditional on joining that team it obtains all currently assigned members plus r_t-1 other unassigned neighbors. Relax destination feasibility and set:

```text
D_u = max_{t:r_t>=1} {
    [h_t(u) + Top_{r_t-1}({p(u,v): v in W, v!=u})] / B_t
}
UC2 = (sum_{i assigned} D_i + sum_{u in W} D_u) / 2
UC = min(UC0, UC1, UC2)
```

Here the denominator B_t in D_u is inside the maximization, so the expression also covers unequal final team sizes. Proof: each person's weighted incident sum in a feasible completion is bounded by its D value. Every final pair is counted twice with the same reciprocal B_t; halving therefore bounds the sum of team-average compatibilities. This enforces per-person degree capacity without solving a combinatorial graph problem. With fixed complete teams, all assigned terms are exact. Cache or skip C2 if too expensive; using any subset of correctly computed bounds remains admissible.

Optional equal-size strengthening: unfinished assigned/new edges and new/new edges are globally distinct. With common B=binom(m,2), bound their total by the top sum of the appropriate *total* number of candidate edges across the node (rather than counting the same edges separately per team). Combine with UC using min only if that relaxation has its own proof.

### 3.3 Capped coverage upper bounds

Let b_td=min(c, max_{i in A_t} q(i,d)), and define w_ud=min(c,q(u,d)). The completed capped maximum is max(b_td, max_{u in X_t} w_ud). Thus for an open team (r_t>0):

```text
UV0_td = max(b_td, max_{u in W} w_ud)
```

For r_t=0 use exactly b_td. The independently best person for each dimension need not be the same individual. This makes UV0 admissible but potentially loose.

**V1 — residual-slot marginal bound.** Define the normalized total gain of adding one candidate to the current partial team:

```text
g_t(u) = sum_d max(0, w_ud - b_td)/(D*c)
V_base_t = sum_d b_td/(D*c)
UV1_t = min(sum_d UV0_td/(D*c),
            V_base_t + Top_{r_t}({g_t(u): u in W}))
UV1 = sum_t UV1_t
```

For each dimension the gain of adding a set X_t is the maximum individual positive gain, at most the sum of those gains. Summing over dimensions and choosing at most r_t candidates proves the inequality. Use UV0_td directly for completed teams; no candidate may alter them.

**V2 — global distinct-winner relaxation.** For each dimension d let O be the set of open teams, and for each u in W let e_ud=max_{t in O} max(0,w_ud-b_td), taking zero if O is empty. In any completion, each open team with a strictly positive improvement has a winning unassigned person for that dimension. These winners are distinct across teams because membership is disjoint. There are at most |O| winners, and each improvement is at most that person's e_ud:

```text
UV2 = sum_d [sum_t b_td + Top_{|O|}({e_ud : u in W})] / (D*c)
UV = min(K, UV1, UV2)
```

Discarding destination uniqueness in Top_{|O|} only relaxes the true assignment. It is safe to restrict to candidate sets known to include every feasible destination. An optional tighter refinement is a maximum-weight one-to-one partial matching between open teams and remaining people for each dimension, with weight max(0,w_ud-b_td), allowing unmatched vertices; every actual set of improving winners is a feasible matching. A certified upper bound on the matching optimum is required (not a heuristic matching score).

### 3.4 Redundancy lower bounds (convex relaxation)

Because redundancy is subtracted, an upper bound on BCC needs a **lower** bound on the unavoidable penalty. For each dimension independently, define:

```text
z_td = sum_{i in A_t} q(i,d)
x_td = z_td + sum_{u in X_t} q(u,d)
Q_d = sum_{all i} q(i,d) = sum_t x_td

f_t(x) = (max(0, x - s*m_t)/(m_t*(1-s)))^2
R_sum(P) = (1/D) * sum_d sum_t f_t(x_td)
```

f_t is convex, nondecreasing: it is zero up to s*m_t and quadratic beyond. Its derivative is continuous and nondecreasing. Any feasible completion has x_td in the following interval:

```text
l_td = z_td + sum of the r_t smallest {q(u,d): u in W}
u_td = z_td + sum of the r_t largest  {q(u,d): u in W}
```

For r_t=0 these endpoints both equal z_td. If sorting is skipped, the wider interval [z_td, z_td+r_t] is also valid. The sorted bounds may permit the same people to be used in several teams, which is safe as a relaxation.

**R0 — independent mandatory load.** Since f_t is nondecreasing, LR0=(1/D)*sum_d sum_t f_t(l_td) is a valid lower bound.

**R1 — Jensen for the equal-size benchmarks.** With common m, let K=N/m, Q_d/N be the fixed global mean. Applying Jensen to convex phi(y)=(max(0,y-s)/(1-s))^2 over team averages:

```text
sum_t f_t(x_td) >= K * phi(Q_d/N)
LR1 = (K/D) * sum_d phi(Q_d/N)
```

Do not use this unweighted Jensen expression for unequal sizes. Equal spreading may be impossible with discrete assignments, which only makes the true penalty higher. The bound can be zero if global load is below saturation; R0 and R2 can still detect forced local redundancy.

**R2 — box-constrained convex load allocation.** For each dimension solve the continuous relaxation

```text
rho_d = min sum_t f_t(x_t)
        subject to l_td <= x_t <= u_td, sum_t x_t = Q_d
LR2 = sum_d rho_d / D
```

Every discrete completion induces one feasible continuous allocation. Independent allocation across dimensions discards coupling between a person's eight contributions; minimizing over this larger set yields rho_d no greater than the true per-dimension penalty.

Derivation by water-filling: define b_t=clamp(s*m_t,l_td,u_td), where clamp(y,l,u)=min(u,max(l,y)). If Q_d<=sum_t b_t, distribute load from l_td up to b_t; all such increments leave f_t unchanged. The minimum is sum_t f_t(l_td). (A valid node satisfies sum_t l_td<=Q_d<=sum_t u_td.) Otherwise minimize the strictly increasing region using a common positive marginal cost lambda. For an interior x_t above saturation,

```text
f'_t(x_t) = 2*(x_t-s*m_t)/(m_t^2*(1-s)^2) = lambda
x_t(lambda) = clamp(s*m_t + lambda*m_t^2*(1-s)^2/2,
                    l_td, u_td)
```

The sum of x_t(lambda) is continuous and nondecreasing for lambda>=0. Find a lambda satisfying sum_t x_t(lambda)=Q_d by bisection (with an upper bracket that reaches all upper endpoints) or exact piecewise breakpoint arithmetic. The KKT equal-marginal condition, with clamping at bounds, proves optimality of this relaxed allocation by convexity. This works for unequal m_t as well.

**Safe implementation without needing an exact primal optimum.** An approximate feasible allocation produces an *upper* bound on a minimum, so do not use its penalty as LR2. Instead any chosen lambda>=0 gives the Lagrangian dual lower bound

```text
dual_d(lambda) = lambda*Q_d
                  + sum_t min_{l_td<=x<=u_td}(f_t(x)-lambda*x)
                = lambda*Q_d
                  + sum_t [f_t(x_t(lambda))-lambda*x_t(lambda)]
```

For lambda=0 use any minimizer of f_t on the interval (the clamped threshold is one). The equality follows from the derivative/clamping formula. For any feasible allocation, replacing each term by its interval minimum can only decrease the sum; the lambda terms cancel using sum x=Q_d. Therefore every dual value is a lower bound on rho_d, even before bisection converges. Evaluate candidates conservatively, keep the maximum valid dual value (including lambda=0), and use it in place of rho_d. Never claim a numerical primal estimate is a certified lower bound.

Use LR=max(LR0, LR1 when applicable, LR2_dual, 0). Taking a maximum of valid lower bounds remains valid; subtracting it tightens the BCC upper bound. In exact arithmetic with all teams full, the intervals are singletons, so this relaxation equals the real redundancy.

### 3.5 Combined node bound and pruning

```text
UC = min(UC0, UC1, UC2)          # use any available valid terms
UV = min(K, UV1, UV2)            # coverage upper bounds
LR = max(0, LR0, LR1*, LR2_dual) # *only for equal team sizes
U_node = min(0.80*K, 0.50*UC + 0.30*UV - 0.20*LR)
U_child = min(U_parent, independently computed U_child)
```

The simple ceiling 0.80*K follows from C,V<=1 and R>=0; inheriting the parent bound is valid because the child's completions are a subset of the parent's. Always keep bounds at the BCC-sum scale, not the per-team scale. In exact arithmetic a complete feasible node has its true BCC as the component-bound result. Use cheap C0/V0/R0 (and cached Jensen) first; compute stronger C1/C2/V1/V2/R2 only if useful, stopping bound evaluation early when an already certified upper bound is dominated.

Maintain L as the largest certified lower score of a feasible incumbent. Prune only if the outward-safe node upper bound is <= L; otherwise branch or preserve the node on the frontier. If a node expansion is interrupted, retain the parent's valid bound until all children are accounted for. Maintain the global U as the maximum of L, the incumbent's score upper enclosure, all live node upper bounds and any completed but not provably dominated leaf upper enclosures. Dominated nodes can be discarded. On exhaustion, prove the optimal partition by certified comparisons or report the remaining numeric enclosure/gap; do not assert literal zero from a tolerance-only comparison. Seeded annealing may improve L but does not justify reducing U. Report section 2.3's actual gap and termination reason.

### 3.6 Sound numerics, efficient implementation and test obligations

- Use interval or directed-rounding arithmetic (or fixed-point BigInt rational enclosures) for certificate calculations. For the integer benchmark responses, q=(16+sum r over the block)/32 exactly; c=4/5, s=3/5 and weights 1/2, 3/10, 1/5 are rational. Cosine uses integer dot products and square roots of integer norm products; enclose the square root and quotient with sign-aware outward rounding. Precompute lower/upper pair scores. A fixed absolute epsilon chosen without an error proof is not a sound correction.
- For positive components use upward bounds on every relevant input and intermediate operation; for the redundancy lower bound use exact rational arithmetic or downward interval evaluations of the dual (including its negative terms). Choose a representable rational lambda, evaluate the clamped minimizer exactly when using rational arithmetic, and round the final penalty lower bound downward. Use downward-scored feasible incumbents and upward-rounded combined upper bounds, including the reported gap. Keep the numerical certificate's enclosure and tolerance separate from regression test tolerances. For the generic vector domain specify an input representation and interval contract before claiming a certificate.
- Cache pairwise similarities, partial fixed sums, current capped maxima, dimension loads, residual candidate counts and reusable top-k rankings. Maintain them on assign/unassign and verify against recomputation. Node-level sorted weights, global Jensen and top-k sums can be cached as applicable. Do not substitute empirical/sample averages for maxima.
- Exhaustively enumerate tiny feasible completions for every reachable partial node in chosen oracle fixtures. Assert separately C_upper >= true C_sum, V_upper >= true V_sum, R_lower <= true R_sum, and combined U_node >= best true BCC for the node. Test empty teams, single remaining slot, full teams, saturation exactly at 0.60, coverage exactly at 0.80, ties, different team sizes, candidate conflicts and a case where independent component optima are incompatible. Verify exact complete-node equality in exact arithmetic or enclosure containment in certified floating-point mode. Check bound strength relative to the cheap version and global U >= OPT >= L under early cancellation.
- Numerical tests supplement the mathematical proof; they cannot establish universal admissibility. Record time per bound, node counts/pruning, actual root and final gap and the improvement from each bound on the fixed 24/100/500 fixtures. Do not claim that these bounds alone guarantee the target gaps. More advanced relaxations may be necessary, particularly at 500 people.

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

- [x] Document the mathematical derivation of capacity-aware compatibility and capped coverage upper bounds (C0–C2, V0–V2).
- [x] Document the convex redundancy penalty lower bounds (R0–R2), including a safe dual evaluation and proof.
- [ ] Implement the documented bounds with conservative arithmetic and validate them against the oracle.
- [ ] Combine these bounds and compare their tightness against the baseline; improve coupling or branching where materially useful.
- [ ] Validate the bound on partial partitions against exhaustive feasible completions; report violations as defects.

### Session 4 — Incremental scoring and seeded annealing

- [x] Define the mathematical incremental swap delta, sufficient statistics, reference PRNG, Metropolis acceptance and fixed cooling/work budgets (sections 9–10).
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
- Commit the generated vectors or a canonical serialization hash, generator version, parameters and expected score fixtures. Freeze the benchmark datasets before optimization tuning. Record deterministic node/move budgets, time limits, machine/runtime versions and termination reason in every report. The reference annealing move budgets are fixed in section 10.3; branch-and-bound node/time budgets remain tuning decisions to be justified and frozen before comparative runs.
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

## 9. Incremental scoring contract (BCC v1)

This is the reference design for Session 4. It preserves exactly the objective from section 2.2 and the fixed-size partition constraints. It does not change the mathematical certificate in section 3. Implementation and numerical certification are still pending.

### 9.1 Sufficient statistics

For each team t with final size m_t and member set T_t, store:

| State | Definition / invariant |
| --- | --- |
| members | Fixed-size array of stable integer person IDs; one entry per slot; reverse map person -> team/slot |
| F_t | Sum of p(i,j)=sim(i,j) over unordered pairs i<j in T_t |
| S_td | Sum of q(i,d) over T_t for dimension d |
| H_td[b] | Count of members whose contribution is b/32, for b=0..32 |
| M_td | Largest occupied histogram bin divided by 32 (zero if empty) |
| score_t | 0.50*C_t + 0.30*V_t - 0.20*R_t |

For v1 synthetic inputs, q(i,d)=(16+sum of the eight raw integer responses)/32, so q is exactly representable using its integer numerator b in [0,32]. Store S_td as an integer sum of these numerators internally (divide by 32 only when scoring); histograms have exactly 33 bins. The histogram counts sum to m_t, and the weighted bin sums equal the stored load. For other input domains, use a multiset with multiplicities, or scan the small team's members; do not quantize existing scores or silently change the objective.

Compute from the statistics (D=8, c=0.80 and s=0.60):

```text
B_t = binom(m_t, 2)
C_t = F_t / B_t
V_t = sum_d min(c,M_td)/(D*c)
R_t = sum_d [max(0,S_td/m_t-s)/(1-s)]^2 / D
score_t = 0.50*C_t + 0.30*V_t - 0.20*R_t
score_total = sum_t score_t
```

Precompute contributions and the symmetric pairwise similarity matrix once from the fixed vectors. Set the diagonal of the search cache to zero for incident-sum bookkeeping only. The authoritative cosine definition is unchanged for distinct people. Keep a pure full-recomputation scorer independent of these caches.

### 9.2 Constant-locality swap delta

Baseline teams have exact capacities, so a legal move is a swap of two different people i in team a and j in team b, a!=b. Define the incident sum for any person u:

```text
h_t(u) = sum_{v in T_t, v!=u} p(u,v)
```

For a swap i<->j, only the two involved teams change. Subtract i's old incident pairs and add j's incident pairs with the members left behind. Since h_a(j) includes p(i,j), remove that term; the symmetric argument applies to b:

```text
deltaF_a = -h_a(i) + h_a(j) - p(i,j)
deltaF_b = -h_b(j) + h_b(i) - p(i,j)
F'_a = F_a + deltaF_a
F'_b = F_b + deltaF_b

S'_ad = S_ad - q(i,d) + q(j,d)
S'_bd = S_bd - q(j,d) + q(i,d)

H'_ad = H_ad with one count removed at bin(i,d) and one added at bin(j,d)
H'_bd = H_bd with one count removed at bin(j,d) and one added at bin(i,d)
M'_td = largest occupied bin of H'_td / 32
```

All other pairs, loads, maxima and team sizes are unchanged. Update the histogram even if the outgoing person was the unique maximum; if the former maximum bin becomes empty and the incoming bin is smaller, scan downward to the next occupied bin. Tied maxima are preserved by their counts; equal incoming/outgoing bins have no net change. Do not replace the maximum with zero merely because its previous owner is removed.

Define phi(y)=[max(0,y-s)/(1-s)]^2. The exact BCC delta is

```text
deltaC = deltaF_a/B_a + deltaF_b/B_b
deltaV = sum_{t in {a,b},d} [min(c,M'_td)-min(c,M_td)]/(D*c)
deltaR = sum_{t in {a,b},d} [phi(S'_td/m_t)-phi(S_td/m_t)]/D

deltaBCC = 0.50*deltaC + 0.30*deltaV - 0.20*deltaR
BCC(P') = BCC(P) + deltaBCC
```

Proof: BCC is a sum over teams, so all unaffected terms cancel. Compatibility changes only on pairs incident to removed/inserted members; coverage and redundancy depend solely on the updated maxima and loads. These statistics therefore determine the exact change without rescoring the other teams. Keep the normalization by the final size of each affected team (B_a and B_b may differ).

Worked example: if m=4, outgoing contribution in a dimension is 0.875 (bin 28), incoming contribution is 0.50 (bin 16) and other contributions are 0.75, 0.625, 0.25, the old maximum is 0.875, new maximum is 0.75, normalized capped coverage in that dimension changes from 1 to 0.9375 before dividing by D, and load falls from 2.50 to 2.125. Average load falls from 0.625 to 0.53125, so the redundancy penalty for that dimension falls from (0.025/0.40)^2 to zero before dividing by D. This illustrates why removing a unique maximum must be handled correctly.

### 9.3 Preview, commit, rollback, and complexity

- Propose a swap by slot IDs; validate membership, capacities and any configured constraints before evaluating. For baseline fixtures every cross-team swap is feasible. Additional constraints may reject swaps; no invalid move may update statistics or the incumbent.
- Build a local delta preview for the two teams with staged pair sums, integer loads and bin count changes. Calculate new maxima from the staged counts and compute prospective scores. Preview is pure: rejected swaps must leave all partition and score state unchanged, including maps and caches.
- On acceptance atomically swap slot IDs, update reverse map, pair sums, loads, counts and maxima, replace the two cached scores and update total by the delta. If an in-place implementation is later used, keep exact pre-move state (including old floating values) for rollback; do not undo by subtracting a rounded delta.
- Directly compute the four h sums from the two small member arrays; this avoids an O(N) cache update on every accepted swap. Time per preview/commit is O(m_a + m_b + D*BINS) worst case (BINS=33), normally O(m_a + m_b + D) if maximum bins do not vanish. With m=4 or 5 and D=8, this is independent of pool size after preprocessing. Pair cache precomputation costs O(N^2*64) time and O(N^2) memory; team statistics cost O(K*D*33+N), e.g. 125,250 triangular entries including the zero diagonal for N=500. A full scorer costs O(sum_t m_t^2 + N*D) given the cached pairs.
- An optional incident-sum cache for every (team, person) can be considered only after profiling; after removing i and inserting j update h_t(u) by subtracting p(u,i) and adding p(u,j), with zero diagonal. This makes queries constant-time but costs O(N) per changed team, unnecessary for the reference sizes.
- For branch-and-bound assign/unassign, reuse the same pair sum, histogram and integer-load invariants for partial teams: adding u increases F_t by h_t(u), increases S and counts; removal reverses the update. Partial statistics are inputs to the bounds in section 3, not a feasible BCC score. Use final capacities for bound denominators, not the current partial team size.
- Recompute the full ordinary score and statistics at initialization, every 1,024 attempted proposals, and at termination. Rebase ordinary caches from this reference on the fixed schedule; deviations beyond the documented regression tolerance are defects (stop and diagnose). Recompute apparent record candidates independently before retaining them. Treat the ordinary incremental score as a heuristic search score; derive certified L from conservative evaluation of the actual feasible partition, not an accumulated floating-point delta. Never use the annealing score as an upper bound.

## 10. Reproducible simulated annealing (reference strategy v1)

The purpose of annealing is to find better feasible incumbents quickly, particularly at N=100 and N=500, and warm-start branch-and-bound at N=24. The annealer cannot certify optimality. This is a deterministic reference policy for the fixed benchmark fixtures, not a claim that its parameters are optimally tuned.

### 10.1 PRNG and initialization

- Use a separate xorshift32 run state initialized to the unsigned nonzero search seed 20270101; reject a zero seed. Implement exact 32-bit semantics in TypeScript:

```ts
let state = seed >>> 0;
if (state === 0) throw new Error("seed must be nonzero");
function nextU32(): number {
  state = (state ^ (state << 13)) >>> 0;
  state = (state ^ (state >>> 17)) >>> 0;
  state = (state ^ (state << 5)) >>> 0;
  return state;
}
```

- Use rejection sampling for integer indices. Xorshift32 cycles through the 2^32-1 nonzero outputs, so map u=nextU32()-1 into [0,2^32-2]. Let M=2^32-1, limit=M-(M mod n); redraw until u<limit, then return u mod n for randBelow(n). Require positive integer n<=M; perform the limit calculation in Number arithmetic (not signed 32-bit bitwise arithmetic). For Metropolis decisions use open-interval u=nextU32()/2^32 in (0,1). These choices and draw order are part of the versioned policy.
- Start with stable person IDs sorted numerically, then seeded Fisher-Yates (for k=N-1 down to 1, swap positions k and randBelow(k+1)). Slice the shuffled array into consecutive fixed-size team slots, in configured capacity order. This produces a feasible baseline partition without a retry loop. Keep slots in stable order throughout the run; do not sort or reorder during annealing.
- For optional role or assignment constraints, require a validated feasible initial partition supplied by a documented deterministic constructor or caller. If construction fails, report that no initial feasible solution was found; do not infer global infeasibility without proof. Swaps may be insufficient to connect a constrained search space; future feasible cycles or other neighborhoods require separate tests.

### 10.2 Neighborhood and acceptance

At proposal k, use the PRNG to pick first slot i=randBelow(N), then a uniformly chosen slot outside i's team. For a contiguous team interval [start,start+m), choose z=randBelow(N-m); second slot j=z if z<start, otherwise z+m. The two draw steps always choose a cross-team swap and preserve capacities; the resulting swap proposal is symmetric between a state and its reverse. If there is only one team, no cross-team neighborhood exists; return the initial feasible partition.

Draw one Metropolis uniform u for every attempted proposal, including improving, equal-score and constraint-rejected proposals, after drawing its two indices. This makes RNG consumption explicit and reproducible. Use the local scorer to calculate delta=score_after-score_before for a feasible swap.

```text
Accept if delta >= 0.
Otherwise accept if log(u) < delta/T(k).
Reject if not feasible, or if neither acceptance condition holds.
```

This is the standard maximization Metropolis probability exp(delta/T) for downhill moves, expressed in logarithmic form to avoid underflow. Always keep T>0. In particular, acceptance uses the global BCC sum delta, not divided by K. Accepted neutral moves allow exploration; downhill moves help escape local maxima. The best incumbent is tracked separately from the current (possibly worse) state.

### 10.3 Cooling schedule and deterministic work budgets

Use a geometric cooling schedule, independent of elapsed time and acceptance rate:

```text
T0 = 0.08
Tend = 0.0005
T(k) = T0 * exp(log(Tend/T0) * k/(B-1)), k=0..B-1
```

| Benchmark | Team size | Attempted proposals B | Initial T | Final T | Search seed |
| --- | ---: | ---: | ---: | ---: | ---: |
| 24 people | 4 | 20,000 | 0.08 | 0.0005 | 20270101 |
| 100 people | 5 | 100,000 | 0.08 | 0.0005 | 20270101 |
| 500 people | 5 | 500,000 | 0.08 | 0.0005 | 20270101 |

These are initial fixed engineering budgets, not performance guarantees. One attempted proposal counts even if invalid or rejected. Advance the cooling index for every attempt. No adaptive cooling, random reheating, early convergence cutoff, time-driven schedule or hidden restart in the reference run. The same absolute temperature is appropriate as an initial policy because each swap changes only two normalized team scores. For example a loss of 0.04 is accepted with probability exp(-0.04/0.08), about 0.607 at the start; uphill moves are always accepted. Time-limit/cancellation may interrupt a run; report the completed proposal count and partial result, not the result of a full budget.

Optional tuning experiments (alternate temperatures, larger budgets, restart seeds) must use explicit versioned settings and be reported separately; do not silently replace the reference result or cherry-pick the best seed. A new objective requires a new benchmark version.

### 10.4 Best solution, hybrid integration and outputs

- Independently score the initial feasible partition and retain a copy. After each accepted move, compare the ordinary incremental score against the best verified score; if it appears to improve or is within the regression tolerance, recompute the candidate using the independent full scorer before updating the retained best. At exact ordinary-score ties choose the lexicographically smallest canonical partition (sort members, then sort equal-capacity teams; for unequal sizes sort by capacity then members). Do not reorder the working slots or consume RNG in tie-breaking. Record the best among independently evaluated candidates, not a claim that the estimated run finds the globally optimal partition.
- Re-evaluate every candidate proposed as a certified incumbent with the conservative numeric method in section 3.6. Keep the strongest validated lower bound L and its feasible partition; an approximate score alone does not justify pruning. For N=24, after annealing run exact branch-and-bound using this L. For N=100/500, use it as a warm start to a budgeted certified branch-and-bound or valid root/frontier bound process. On interruption retain the incumbent and active bounds. Report the actual gap (not merely heuristic improvement).
- Export objective version, fixture hash, N, capacities, constraints, seed, PRNG version, initial/current/best ordinary scores, certified incumbent interval, proposal budget, attempts, feasible proposals, accepted/rejected/downhill counts, final temperature, termination reason, canonical partition and elapsed time. Also publish the separate certified global upper bound U, L and gap when available. A heuristic-only run without a valid U must report the gap as unavailable; never infer gap from acceptance rate or score convergence.

### 10.5 Pseudocode and reproducibility checks

```text
rng = xorshift32(search_seed)
P = initialize_feasible_partition(rng)
stats = build_stats(P)
best = independently_scored_copy(P)

for k = 0..B-1:
    i = rng.randBelow(N)
    j = slot_outside_team(i, rng.randBelow(N-size(team(i))))
    u = rng.nextU32() / 2^32
    T = T0 * exp(log(Tend/T0) * k/(B-1))

    if swap_is_feasible(P,i,j):
        preview = incremental_swap_preview(P,stats,i,j)
        if preview.delta >= 0 or log(u) < preview.delta/T:
            commit(preview)
            if current_score appears >= best.score within tolerance:
                compare_independent_full_score_and_keep_best(P)
    if (k+1) mod 1024 == 0:
        verify_and_rebase_stats_against_full_recomputation(P)

verify_final_stats()
return best, run_statistics
```

Determinism contract: with the same fixture bytes, ordered IDs, parameters, seed, budgets and pinned Node/runtime version, the canonical best partition, scores, proposal counts, termination reason and RNG state (or trace hash) must repeat exactly; exclude wall-clock timing from equality. Do not claim cross-version bitwise equality for Math.log/exp or floating-point reductions without establishing it. Maintain fixed iteration and summation order; no parallel nondeterministic reductions, ambient randomness or system time in search decisions.

Test obligations:
- Compare incremental deltas and committed scores to the independent full scorer for every swap on tiny fixtures and long seeded random swap sequences. Include unequal sizes, unique/tied maxima, same bins, near-cap/saturation transitions and swaps that leave score unchanged.
- Verify rejected or invalid proposals leave partition and statistics identical, including reverse maps; verify swap-back returns exact integer state and scores within regression tolerance. Assert pair sums, histogram counts, maxima and loads after each checked operation.
- Check xorshift32 outputs and unbiased-range/index logic with fixed test vectors; ensure no zero seed; compare two complete runs (including proposal/acceptance trace or hash) at each reference size. Test the one-team case, budget completion, cancellation and constraints separately.
- Confirm that the best verified feasible score does not decrease across record updates, that all proposed/accepted move counters reconcile, and that the incumbent supplied to branch-and-bound is independently certified.
- Measure incremental versus full scorer speed, cache memory, annealing quality at the fixed budgets and the resulting effect on branch-and-bound node counts and certified gaps. Publish failures as well as successes; the target gaps remain goals until measured.

